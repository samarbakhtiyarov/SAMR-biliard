from datetime import datetime, timedelta
from typing import List, Optional
from fastapi import APIRouter, Depends, HTTPException, Request, status
from pydantic import BaseModel, Field
from sqlalchemy.orm import Session

from app.auth import (
    create_access_token,
    get_current_user,
    get_current_user_allow_expired,
    hash_password,
    require_admin,
    verify_password,
)
from app.config import settings
from app.database import get_db
from app.models import Club, User
from app.schemas import LoginRequest, PinLoginRequest, UserCreate, UserOut
from app.security import get_client_ip, login_limiter
from app.services.audit import log_action

router = APIRouter(prefix="/api/auth", tags=["Avtorizatsiya"])


class UserUpdate(BaseModel):
    username: Optional[str] = None
    full_name: Optional[str] = None
    role: Optional[str] = None
    is_active: Optional[bool] = None
    password: Optional[str] = None
    pin: Optional[str] = None
    clear_pin: bool = False


class ChangePasswordRequest(BaseModel):
    old_password: str
    new_password: str = Field(min_length=6)


class SetPinRequest(BaseModel):
    pin: str = Field(min_length=4, max_length=6)


def serialize_user(user: User) -> dict:
    return {
        "id": user.id,
        "club_id": user.club_id,
        "club_code": user.club.club_code if user.club else "samar",
        "club_name": user.club.name if user.club else "SuperAdmin Boshqaruv",
        "username": user.username,
        "full_name": user.full_name,
        "role": user.role,
        "is_active": user.is_active,
        "has_pin": bool(user.pin_hash),
        "subscription_until": user.club.subscription_until.isoformat() if user.club else None,
        "subscription_expired": bool(user.club and user.club.subscription_until < datetime.now()),
        "subscription_days_left": (
            max(0, (user.club.subscription_until - datetime.now()).days)
            if user.club
            else None
        ),
    }


@router.post("/login")
def login(data: LoginRequest, request: Request, db: Session = Depends(get_db)):
    ip = get_client_ip(request)
    login_limiter.check(ip, "Juda ko'p noto'g'ri urinish. 5 daqiqadan keyin urinib ko'ring")

    code = data.club_code.strip()
    if code.lower() == "samar":
        if not settings.enable_superadmin_login:
            raise HTTPException(status_code=403, detail="SuperAdmin kirishi bu serverda o'chirilgan")
        user = (
            db.query(User)
            .filter(User.club_id.is_(None), User.username == data.username.strip(), User.role == "superadmin", User.is_active == True)
            .first()
        )
    else:
        club = db.query(Club).filter(Club.club_code == code).first()
        if not club:
            raise HTTPException(status_code=404, detail="Bunday 5 xonali ID li klub topilmadi")
        if not club.is_active:
            raise HTTPException(status_code=403, detail="Ushbu klub bloklangan")
        user = (
            db.query(User)
            .filter(User.club_id == club.id, User.username == data.username.strip(), User.is_active == True)
            .first()
        )
        if (club.subscription_until + timedelta(days=3)) < datetime.now() and (not user or user.role != "admin"):
            raise HTTPException(status_code=403, detail="Ushbu klubning obuna muddati tugagan. Administrator to'lov qilishi kerak")

    if not user or not verify_password(data.password, user.password_hash):
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail="Login yoki parol noto'g'ri",
        )
    login_limiter.reset(ip)
    if user.club_id:
        log_action(db, user, "Tizimga kirish", f"IP: {ip}")
    token = create_access_token(user.id, user.username, user.role, user.club_id)
    return {
        "access_token": token,
        "token_type": "bearer",
        "user": serialize_user(user),
    }


def _validate_unique_pin(db: Session, club_id: Optional[int], pin: str, exclude_user_id: Optional[int] = None):
    if not pin.isdigit() or not (4 <= len(pin) <= 6):
        raise HTTPException(status_code=400, detail="PIN kod 4–6 ta raqamdan iborat bo'lishi kerak")
    q = db.query(User).filter(User.club_id == club_id, User.pin_hash.isnot(None))
    if exclude_user_id:
        q = q.filter(User.id != exclude_user_id)
    for u in q.all():
        if verify_password(pin, u.pin_hash):
            raise HTTPException(status_code=400, detail="Bu PIN kod boshqa xodimda band")


@router.post("/pin-login")
def pin_login(data: PinLoginRequest, request: Request, db: Session = Depends(get_db)):
    ip = get_client_ip(request)
    login_limiter.check(ip, "Juda ko'p noto'g'ri urinish. 5 daqiqadan keyin urinib ko'ring")

    code = data.club_code.strip()
    pin = data.pin.strip()
    if not pin.isdigit():
        raise HTTPException(status_code=400, detail="PIN kod faqat raqamlardan iborat bo'lishi kerak")

    if code.lower() == "samar":
        raise HTTPException(
            status_code=403,
            detail="Admin va SuperAdmin xavfsizlik uchun faqat Login va Parol orqali kiradi",
        )
    else:
        club = db.query(Club).filter(Club.club_code == code).first()
        if not club:
            raise HTTPException(status_code=404, detail="Bunday 5 xonali ID li klub topilmadi")
        if not club.is_active:
            raise HTTPException(status_code=403, detail="Ushbu klub bloklangan")
        if (club.subscription_until + timedelta(days=3)) < datetime.now():
            raise HTTPException(status_code=403, detail="Ushbu klubning obuna muddati tugagan")
        candidates = (
            db.query(User)
            .filter(
                User.club_id == club.id,
                User.role == "cashier",
                User.is_active == True,
                User.pin_hash.isnot(None),
            )
            .all()
        )

    matched = next((u for u in candidates if verify_password(pin, u.pin_hash)), None)
    if not matched:
        raise HTTPException(status_code=status.HTTP_401_UNAUTHORIZED, detail="PIN kod noto'g'ri")

    login_limiter.reset(ip)
    if matched.club_id:
        log_action(db, matched, "PIN orqali kirish", f"IP: {ip}")
    token = create_access_token(matched.id, matched.username, matched.role, matched.club_id)
    return {
        "access_token": token,
        "token_type": "bearer",
        "user": serialize_user(matched),
    }


@router.post("/set-pin")
def set_own_pin(
    data: SetPinRequest,
    db: Session = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    raise HTTPException(
        status_code=403,
        detail="PIN kodni faqat Administrator 'Xodimlar' bo'limi orqali o'zgartira oladi",
    )


@router.get("/me", response_model=UserOut)
def get_me(current_user: User = Depends(get_current_user_allow_expired)):
    return serialize_user(current_user)


@router.post("/change-password")
def change_password(
    data: ChangePasswordRequest,
    db: Session = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    if current_user.role == "cashier":
        raise HTTPException(
            status_code=403,
            detail="Parolni faqat Administrator 'Xodimlar' bo'limi orqali o'zgartira oladi",
        )
    if not verify_password(data.old_password, current_user.password_hash):
        raise HTTPException(status_code=400, detail="Eski parol noto'g'ri")
    current_user.password_hash = hash_password(data.new_password)
    db.commit()
    if current_user.club_id:
        log_action(db, current_user, "Parol o'zgartirildi", current_user.username)
    return {"ok": True}


@router.get("/users", response_model=List[UserOut])
def list_users(
    db: Session = Depends(get_db),
    current_admin: User = Depends(require_admin),
):
    users = db.query(User).filter(User.club_id == current_admin.club_id).order_by(User.id).all()
    return [serialize_user(u) for u in users]


@router.post("/users", response_model=UserOut, status_code=201)
def create_user(
    data: UserCreate,
    db: Session = Depends(get_db),
    current_admin: User = Depends(require_admin),
):
    club = current_admin.club
    if club and club.plan:
        cur_users = db.query(User).filter(User.club_id == club.id).count()
        if cur_users >= club.plan.max_users:
            raise HTTPException(
                status_code=403,
                detail=f"Sizning '{club.plan.name}' tarifingizda maksimal {club.plan.max_users} ta xodim qo'shish mumkin!",
            )
    existing = (
        db.query(User)
        .filter(User.club_id == current_admin.club_id, User.username == data.username.strip())
        .first()
    )
    if existing:
        raise HTTPException(status_code=400, detail="Bu login band")
    role = data.role if data.role in ("admin", "cashier") else "cashier"
    if role == "admin" and data.pin:
        raise HTTPException(status_code=400, detail="Admin uchun PIN kod o'rnatish xavfsizlik sababli taqiqlangan")
    if data.pin:
        _validate_unique_pin(db, current_admin.club_id, data.pin.strip())
    user = User(
        club_id=current_admin.club_id,
        username=data.username.strip(),
        full_name=data.full_name.strip(),
        password_hash=hash_password(data.password),
        pin_hash=hash_password(data.pin.strip()) if (data.pin and role == "cashier") else None,
        role=role,
    )
    db.add(user)
    db.commit()
    db.refresh(user)
    log_action(db, current_admin, "Yangi xodim", f"{user.full_name} ({user.username}, {user.role})")
    return serialize_user(user)


@router.put("/users/{user_id}", response_model=UserOut)
def update_user(
    user_id: int,
    data: UserUpdate,
    db: Session = Depends(get_db),
    current_admin: User = Depends(require_admin),
):
    user = (
        db.query(User)
        .filter(User.id == user_id, User.club_id == current_admin.club_id)
        .first()
    )
    if not user:
        raise HTTPException(status_code=404, detail="Foydalanuvchi topilmadi")
    if data.username is not None:
        new_username = data.username.strip()
        if not new_username:
            raise HTTPException(status_code=400, detail="Login bo'sh bo'lishi mumkin emas")
        if new_username != user.username:
            dup = (
                db.query(User)
                .filter(User.club_id == current_admin.club_id, User.username == new_username, User.id != user.id)
                .first()
            )
            if dup:
                raise HTTPException(status_code=400, detail="Bu login boshqa xodimda band")
            user.username = new_username
    if data.full_name is not None:
        user.full_name = data.full_name.strip()
    if data.role is not None and data.role in ("admin", "cashier"):
        if user.id == current_admin.id and data.role != "admin":
            raise HTTPException(status_code=400, detail="O'zingizning admin rolingizni olib tashlay olmaysiz")
        user.role = data.role
        if user.role == "admin":
            user.pin_hash = None
    if data.is_active is not None:
        if user.id == current_admin.id and not data.is_active:
            raise HTTPException(status_code=400, detail="O'zingizni bloklay olmaysiz")
        user.is_active = data.is_active
    if data.password:
        user.password_hash = hash_password(data.password)
    if data.clear_pin:
        user.pin_hash = None
    elif data.pin:
        if user.role != "cashier":
            raise HTTPException(status_code=400, detail="Admin uchun PIN kod o'rnatish xavfsizlik sababli taqiqlangan")
        _validate_unique_pin(db, current_admin.club_id, data.pin.strip(), exclude_user_id=user.id)
        user.pin_hash = hash_password(data.pin.strip())
    db.commit()
    db.refresh(user)
    log_action(db, current_admin, "Xodim tahrirlandi", f"{user.full_name} ({user.username}, {user.role}, active={user.is_active})")
    return serialize_user(user)
