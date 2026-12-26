from datetime import datetime, timedelta
import hmac
import json
import random
import re
import secrets
from typing import Optional
import uuid
import httpx
from fastapi import APIRouter, Depends, Header, HTTPException, Request
from fastapi.responses import FileResponse, JSONResponse
from pydantic import BaseModel, Field
from sqlalchemy import func
from sqlalchemy.orm import Session

from app.auth import create_access_token, hash_password, require_superadmin
from app.config import settings
from app.database import get_db
from app.models import (
    AuditLog,
    BackupConfig,
    BarCategory,
    BarItem,
    BilliardTable,
    CashExpense,
    CashShift,
    Club,
    Debtor,
    DebtTransaction,
    GameSession,
    PublicLead,
    ReceiptConfig,
    RelayLog,
    Reservation,
    SaaSPayment,
    SaaSPlan,
    SessionBarOrder,
    StandaloneBarSale,
    StockMovement,
    Tariff,
    TuyaConfig,
    User,
)
from app.routers.auth import serialize_user
from app.security import SlidingWindowLimiter, get_client_ip, lookup_limiter

router = APIRouter(prefix="/api/clubs", tags=["SaaS Klublar (SuperAdmin)"])
register_ip_limiter = SlidingWindowLimiter(max_attempts=3, window_seconds=86400)


def _norm_phone(phone: Optional[str]) -> str:
    digits = re.sub(r"\D", "", phone or "")
    return digits[-9:] if len(digits) >= 9 else digits


class ClubCreate(BaseModel):
    name: str
    owner_phone: Optional[str] = None
    address: Optional[str] = None
    plan_id: Optional[int] = None
    tables_count: int = Field(default=6, ge=1, le=50)
    subscription_days: int = Field(default=30, ge=1)
    admin_username: str = "admin"
    admin_password: str = "admin123"
    cashier_username: str = "kassir"
    cashier_password: str = "kassir123"


class PublicClubRegister(BaseModel):
    club_name: str = Field(min_length=2, max_length=120)
    owner_phone: str = Field(min_length=7, max_length=32)
    tables_count: int = Field(default=4, ge=1, le=50)
    admin_username: str = Field(default="admin", min_length=3, max_length=40)
    admin_password: str = Field(min_length=4, max_length=64)
    cashier_pin: str = Field(default="2222", min_length=4, max_length=4)
    accept_terms: bool = False


class ClubUpdate(BaseModel):
    club_code: Optional[str] = None
    name: Optional[str] = None
    owner_phone: Optional[str] = None
    address: Optional[str] = None
    plan_id: Optional[int] = None
    is_active: Optional[bool] = None
    extend_days: Optional[int] = Field(default=None, ge=1)
    set_days: Optional[int] = Field(default=None, ge=0)
    reset_admin_password: Optional[str] = Field(default=None, min_length=4)


def generate_5digit_code(db: Session) -> str:
    for _ in range(100):
        code = str(random.randint(10000, 99999))
        if code != "00000" and not db.query(Club).filter(Club.club_code == code).first():
            return code
    raise HTTPException(status_code=500, detail="Bo'sh 5 xonali ID topilmadi")


@router.get("/lookup/{club_code}")
def lookup_club(club_code: str, request: Request, db: Session = Depends(get_db)):
    lookup_limiter.check(get_client_ip(request), "Juda ko'p so'rov. 1 daqiqadan keyin urinib ko'ring")
    code = club_code.strip()
    if code.lower() == "samar":
        if not settings.enable_superadmin_login:
            raise HTTPException(status_code=404, detail="Bunday 5 xonali ID li klub topilmadi")
        return {"club_code": "samar", "name": "SuperAdmin Boshqaruv", "is_master": True}
    if len(code) != 5 or not code.isdigit():
        raise HTTPException(status_code=400, detail="Klub ID raqami 5 xonali son bo'lishi kerak")

    club = db.query(Club).filter(Club.club_code == code).first()
    if not club:
        raise HTTPException(status_code=404, detail="Bunday 5 xonali ID li klub topilmadi")
    if not club.is_active:
        raise HTTPException(status_code=403, detail="Ushbu klub bloklangan. Administratorga murojaat qiling")

    return {
        "club_code": club.club_code,
        "name": club.name,
        "subscription_until": club.subscription_until.isoformat(),
        "expired": club.subscription_until < datetime.now(),
        "is_master": False,
    }


class BackupConfigUpdate(BaseModel):
    telegram_bot_token: str = ""
    telegram_chat_id: str = ""
    auto_backup_enabled: bool = False
    regenerate_sync_key: bool = False


def _get_or_create_backup_cfg(db: Session) -> BackupConfig:
    cfg = db.query(BackupConfig).first()
    if not cfg:
        cfg = BackupConfig(backup_sync_key=secrets.token_hex(24))
        db.add(cfg)
        db.commit()
        db.refresh(cfg)
    elif not cfg.backup_sync_key:
        cfg.backup_sync_key = secrets.token_hex(24)
        db.commit()
        db.refresh(cfg)
    return cfg


def _build_json_snapshot(db: Session) -> dict:
    def _dump(model):
        rows = db.query(model).all()
        return [
            {
                c.name: (
                    getattr(r, c.name).isoformat()
                    if hasattr(getattr(r, c.name), "isoformat")
                    else getattr(r, c.name)
                )
                for c in model.__table__.columns
                if c.name
                not in (
                    "password_hash",
                    "pin_hash",
                    "click_secret_key",
                    "payme_key",
                    "tezcheck_token",
                    "tezcheck_webhook_secret",
                    "telegram_bot_token",
                    "backup_sync_key",
                )
            }
            for r in rows
        ]

    return {
        "exported_at": datetime.now().isoformat(),
        "saas_plans": _dump(SaaSPlan),
        "clubs": _dump(Club),
        "users": _dump(User),
        "saas_payments": _dump(SaaSPayment),
        "tariffs": _dump(Tariff),
        "billiard_tables": _dump(BilliardTable),
        "debtors": _dump(Debtor),
    }


def send_backup_to_telegram(db: Session) -> tuple[bool, str]:
    cfg = _get_or_create_backup_cfg(db)
    if not cfg.telegram_bot_token or not cfg.telegram_chat_id:
        return False, "Telegram Bot Token va Chat ID kiritilmagan"

    from app.config import settings
    from pathlib import Path

    ts = datetime.now().strftime("%Y%m%d_%H%M")
    if settings.database_url.startswith("sqlite") and Path("billiard_pro.db").exists():
        filename = f"billiard_pro_backup_{ts}.db"
        file_bytes = Path("billiard_pro.db").read_bytes()
    else:
        filename = f"billiard_pro_backup_{ts}.json"
        file_bytes = json.dumps(_build_json_snapshot(db), ensure_ascii=False, indent=2).encode("utf-8")

    try:
        resp = httpx.post(
            f"https://api.telegram.org/bot{cfg.telegram_bot_token}/sendDocument",
            data={
                "chat_id": cfg.telegram_chat_id,
                "caption": f"🛡 SAMR Biliard Zaxira nusxa\n📅 {datetime.now().strftime('%d.%m.%Y %H:%M')}",
            },
            files={"document": (filename, file_bytes)},
            timeout=15.0,
        )
        ok = resp.status_code == 200 and resp.json().get("ok", False)
        msg = "Yuborildi" if ok else f"Telegram xatosi ({resp.status_code})"
    except Exception as exc:
        ok = False
        msg = str(exc)[:200]

    cfg.last_backup_at = datetime.now()
    cfg.last_backup_status = msg
    db.commit()
    return ok, msg


@router.get("/backup-config")
def get_backup_config(
    db: Session = Depends(get_db),
    _: User = Depends(require_superadmin),
):
    cfg = _get_or_create_backup_cfg(db)
    return {
        "has_bot_token": bool(cfg.telegram_bot_token),
        "telegram_chat_id": cfg.telegram_chat_id,
        "auto_backup_enabled": cfg.auto_backup_enabled,
        "backup_sync_key": cfg.backup_sync_key,
        "last_backup_at": cfg.last_backup_at.isoformat() if cfg.last_backup_at else None,
        "last_backup_status": cfg.last_backup_status,
    }


@router.put("/backup-config")
def update_backup_config(
    data: BackupConfigUpdate,
    db: Session = Depends(get_db),
    _: User = Depends(require_superadmin),
):
    cfg = _get_or_create_backup_cfg(db)
    if data.telegram_bot_token.strip():
        cfg.telegram_bot_token = data.telegram_bot_token.strip()
    cfg.telegram_chat_id = data.telegram_chat_id.strip()
    cfg.auto_backup_enabled = data.auto_backup_enabled
    if data.regenerate_sync_key:
        cfg.backup_sync_key = secrets.token_hex(24)
    db.commit()
    return {"ok": True, "backup_sync_key": cfg.backup_sync_key}


@router.post("/backup/send-telegram")
def trigger_telegram_backup(
    db: Session = Depends(get_db),
    _: User = Depends(require_superadmin),
):
    ok, msg = send_backup_to_telegram(db)
    if not ok:
        raise HTTPException(status_code=400, detail=msg)
    return {"ok": True, "message": msg}


@router.get("/backup-sync")
def sync_backup_pull(
    x_backup_key: Optional[str] = Header(default=None),
    db: Session = Depends(get_db),
):
    cfg = _get_or_create_backup_cfg(db)
    if not x_backup_key or not hmac.compare_digest(x_backup_key.strip(), cfg.backup_sync_key):
        raise HTTPException(status_code=403, detail="Noto'g'ri X-Backup-Key")
    return JSONResponse(content=_build_json_snapshot(db))


@router.get("/backup")
def download_backup(
    db: Session = Depends(get_db),
    _: User = Depends(require_superadmin),
):
    from app.config import settings
    from pathlib import Path
    if settings.database_url.startswith("sqlite"):
        db_path = Path("billiard_pro.db")
        if db_path.exists():
            return FileResponse(
                path=str(db_path),
                filename=f"billiard_pro_backup_{datetime.now().strftime('%Y%m%d_%H%M')}.db",
                media_type="application/octet-stream",
            )
    return JSONResponse(
        content=_build_json_snapshot(db),
        headers={"Content-Disposition": f'attachment; filename="billiard_pro_backup_{datetime.now().strftime("%Y%m%d_%H%M")}.json"'},
    )


@router.get("/leads")
def list_public_leads(
    db: Session = Depends(get_db),
    _: User = Depends(require_superadmin),
):
    rows = db.query(PublicLead).order_by(PublicLead.id.desc()).limit(200).all()
    return [
        {
            "id": r.id,
            "product": r.product,
            "name": r.name,
            "phone": r.phone,
            "tables_count": r.tables_count,
            "status": r.status,
            "created_at": r.created_at.isoformat() if r.created_at else None,
        }
        for r in rows
    ]


class LeadStatusUpdate(BaseModel):
    status: str = Field(pattern="^(new|contacted|connected)$")


@router.put("/leads/{lead_id}")
def update_public_lead(
    lead_id: int,
    data: LeadStatusUpdate,
    db: Session = Depends(get_db),
    _: User = Depends(require_superadmin),
):
    lead = db.query(PublicLead).filter(PublicLead.id == lead_id).first()
    if not lead:
        raise HTTPException(status_code=404, detail="Ariza topilmadi")
    lead.status = data.status
    db.commit()
    return {"ok": True, "status": lead.status}


@router.delete("/leads/{lead_id}")
def delete_public_lead(
    lead_id: int,
    db: Session = Depends(get_db),
    _: User = Depends(require_superadmin),
):
    lead = db.query(PublicLead).filter(PublicLead.id == lead_id).first()
    if not lead:
        raise HTTPException(status_code=404, detail="Ariza topilmadi")
    db.delete(lead)
    db.commit()
    return {"ok": True}


@router.get("")
def list_clubs(
    db: Session = Depends(get_db),
    _: User = Depends(require_superadmin),
):
    clubs = db.query(Club).order_by(Club.id.desc()).all()
    table_counts = dict(
        db.query(BilliardTable.club_id, func.count(BilliardTable.id))
        .group_by(BilliardTable.club_id)
        .all()
    )
    user_counts = dict(
        db.query(User.club_id, func.count(User.id))
        .filter(User.club_id.isnot(None))
        .group_by(User.club_id)
        .all()
    )
    active_table_counts = dict(
        db.query(BilliardTable.club_id, func.count(BilliardTable.id))
        .filter(BilliardTable.status == "occupied")
        .group_by(BilliardTable.club_id)
        .all()
    )
    plans_map = {p.id: p for p in db.query(SaaSPlan).all()}
    now = datetime.now()
    result = []
    for c in clubs:
        expired = c.subscription_until < now
        days_left = max(0, (c.subscription_until - now).days) if not expired else 0
        plan = plans_map.get(c.plan_id) if c.plan_id else None
        t_cnt = table_counts.get(c.id, 0)
        calc_price = (plan.monthly_price + (t_cnt * plan.price_per_table)) if plan else 0
        result.append(
            {
                "id": c.id,
                "club_code": c.club_code,
                "name": c.name,
                "owner_phone": c.owner_phone,
                "address": c.address,
                "plan_id": c.plan_id,
                "plan_name": plan.name if plan else "Maxsus",
                "price_per_table": plan.price_per_table if plan else 0,
                "plan_price": calc_price,
                "max_tables": plan.max_tables if plan else 50,
                "max_users": plan.max_users if plan else 50,
                "is_active": c.is_active,
                "expired": expired,
                "days_left": days_left,
                "subscription_until": c.subscription_until.isoformat(),
                "tables_count": t_cnt,
                "active_tables_count": active_table_counts.get(c.id, 0),
                "users_count": user_counts.get(c.id, 0),
                "created_at": c.created_at.isoformat(),
            }
        )
    return result


def _provision_club(
    db: Session,
    *,
    name: str,
    owner_phone: Optional[str],
    address: Optional[str],
    plan_id: Optional[int],
    tables_count: int,
    subscription_days: int,
    admin_username: str,
    admin_password: str,
    cashier_username: str,
    cashier_password: str,
    cashier_pin: str = "2222",
):
    if plan_id:
        plan = db.query(SaaSPlan).filter(SaaSPlan.id == plan_id).first()
        if not plan:
            raise HTTPException(status_code=404, detail="Tanlangan SaaS tarifi topilmadi")
    else:
        plan = db.query(SaaSPlan).order_by(SaaSPlan.monthly_price.asc()).first()

    tables_cnt = min(tables_count, plan.max_tables) if plan else tables_count
    code = generate_5digit_code(db)
    club = Club(
        club_code=code,
        name=name.strip(),
        owner_phone=owner_phone,
        address=address,
        plan_id=plan.id if plan else None,
        is_active=True,
        subscription_until=datetime.now() + timedelta(days=subscription_days),
    )
    db.add(club)
    db.flush()

    admin_user = User(
        club_id=club.id,
        username=admin_username.strip(),
        full_name="Administrator",
        password_hash=hash_password(admin_password),
        pin_hash=None,
        role="admin",
    )
    cashier_user = User(
        club_id=club.id,
        username=cashier_username.strip(),
        full_name="Kassir",
        password_hash=hash_password(cashier_password),
        pin_hash=hash_password(cashier_pin),
        role="cashier",
    )
    db.add_all([admin_user, cashier_user])

    t_std = Tariff(
        club_id=club.id,
        name="Oddiy Stol",
        day_rate=50000,
        night_rate=70000,
        day_start_hour=8,
        night_start_hour=18,
        min_minutes=0,
    )
    db.add(t_std)
    db.flush()

    for idx in range(1, tables_cnt + 1):
        db.add(
            BilliardTable(
                club_id=club.id,
                name=f"Stol #{idx}",
                table_type="russian",
                tariff_id=t_std.id,
                relay_channel=idx,
                sort_order=idx,
            )
        )

    db.add_all(
        [
            BarCategory(club_id=club.id, name="Salqin ichimliklar"),
            BarCategory(club_id=club.id, name="Choy va Kofe"),
        ]
    )

    db.commit()
    db.refresh(club)
    db.refresh(admin_user)
    return club, admin_user


def _notify_new_club_telegram(db: Session, club: Club, tables_count: int) -> None:
    import threading
    import urllib.parse
    import urllib.request

    cfg = db.query(BackupConfig).first()
    if not cfg or not cfg.telegram_bot_token or not cfg.telegram_chat_id:
        return
    msg = (
        f"🚀 Yangi klub o'zi ro'yxatdan o'tdi!\n"
        f"🎱 Klub: {club.name} (#{club.club_code})\n"
        f"📞 Telefon: {club.owner_phone}\n"
        f"🪑 Stollar: {tables_count} ta\n"
        f"🎁 7 kunlik bepul sinov yoqildi"
    )
    url = f"https://api.telegram.org/bot{cfg.telegram_bot_token}/sendMessage"
    payload = urllib.parse.urlencode({"chat_id": cfg.telegram_chat_id, "text": msg}).encode()

    def _post():
        try:
            urllib.request.urlopen(urllib.request.Request(url, data=payload), timeout=4)
        except Exception:
            pass

    threading.Thread(target=_post, daemon=True).start()


@router.post("/register", status_code=201)
def register_club_self_service(
    data: PublicClubRegister,
    request: Request,
    db: Session = Depends(get_db),
):
    lookup_limiter.check(get_client_ip(request), "Juda ko'p urinish. 1 daqiqadan keyin urinib ko'ring")
    register_ip_limiter.check(get_client_ip(request), "Bir qurilmadan kuniga ko'pi bilan 3 ta klub ochish mumkin")
    if not data.accept_terms:
        raise HTTPException(status_code=400, detail="Ommaviy oferta shartlariga rozilik bildiring")
    if len(data.cashier_pin) != 4 or not data.cashier_pin.isdigit():
        raise HTTPException(status_code=400, detail="Kassir PIN-kodi 4 xonali raqam bo'lishi kerak")

    norm_p = _norm_phone(data.owner_phone)
    if len(norm_p) < 7:
        raise HTTPException(status_code=400, detail="To'g'ri telefon raqamini kiriting")
    existing_clubs = db.query(Club).all()
    for ec in existing_clubs:
        if ec.owner_phone and _norm_phone(ec.owner_phone) == norm_p:
            raise HTTPException(
                status_code=400,
                detail=f"Bu telefon raqami bilan klub (#{ec.club_code}) allaqachon ro'yxatdan o'tgan. Obunani mavjud klubingizdan uzaytiring!",
            )
        if ec.name.strip().lower() == data.club_name.strip().lower():
            raise HTTPException(
                status_code=400,
                detail="Bunday nomli klub allaqachon ro'yxatdan o'tgan",
            )

    club, admin_user = _provision_club(
        db,
        name=data.club_name,
        owner_phone=data.owner_phone.strip(),
        address=None,
        plan_id=None,
        tables_count=data.tables_count,
        subscription_days=7,
        admin_username=data.admin_username,
        admin_password=data.admin_password,
        cashier_username="kassir",
        cashier_password=data.admin_password,
        cashier_pin=data.cashier_pin,
    )
    _notify_new_club_telegram(db, club, data.tables_count)
    token = create_access_token(admin_user.id, admin_user.username, admin_user.role, club.id)
    return {
        "club_code": club.club_code,
        "club_name": club.name,
        "cashier_pin": data.cashier_pin,
        "access_token": token,
        "user": {
            "id": admin_user.id,
            "username": admin_user.username,
            "full_name": admin_user.full_name,
            "role": admin_user.role,
            "club_id": club.id,
            "club_code": club.club_code,
            "club_name": club.name,
        },
    }


@router.post("", status_code=201)
def create_club(
    data: ClubCreate,
    db: Session = Depends(get_db),
    _: User = Depends(require_superadmin),
):
    club, _admin = _provision_club(
        db,
        name=data.name,
        owner_phone=data.owner_phone,
        address=data.address,
        plan_id=data.plan_id,
        tables_count=data.tables_count,
        subscription_days=data.subscription_days,
        admin_username=data.admin_username,
        admin_password=data.admin_password,
        cashier_username=data.cashier_username,
        cashier_password=data.cashier_password,
    )
    return {
        "id": club.id,
        "club_code": club.club_code,
        "name": club.name,
        "subscription_until": club.subscription_until.isoformat(),
    }


@router.put("/{club_id}")
def update_club(
    club_id: int,
    data: ClubUpdate,
    db: Session = Depends(get_db),
    _: User = Depends(require_superadmin),
):
    club = db.query(Club).filter(Club.id == club_id).first()
    if not club:
        raise HTTPException(status_code=404, detail="Klub topilmadi")
    if data.club_code is not None:
        nc = data.club_code.strip()
        if len(nc) != 5 or not nc.isdigit() or nc == "00000":
            raise HTTPException(status_code=400, detail="Klub ID 5 xonali raqam (00000 dan tashqari) bo'lishi kerak")
        if nc != club.club_code:
            if db.query(Club).filter(Club.club_code == nc, Club.id != club.id).first():
                raise HTTPException(status_code=400, detail="Bu 5 xonali ID boshqa klubda band")
            club.club_code = nc
    if data.name is not None:
        club.name = data.name.strip()
    if data.owner_phone is not None:
        club.owner_phone = data.owner_phone
    if data.address is not None:
        club.address = data.address
    if data.plan_id is not None:
        if data.plan_id == 0:
            club.plan_id = None
        else:
            plan = db.query(SaaSPlan).filter(SaaSPlan.id == data.plan_id).first()
            if not plan:
                raise HTTPException(status_code=404, detail="Tarif topilmadi")
            club.plan_id = plan.id
    if data.is_active is not None:
        club.is_active = data.is_active
    if data.set_days is not None:
        club.subscription_until = datetime.now() + timedelta(days=data.set_days)
    elif data.extend_days:
        base = max(datetime.now(), club.subscription_until)
        club.subscription_until = base + timedelta(days=data.extend_days)
        t_cnt = db.query(BilliardTable).filter(BilliardTable.club_id == club.id).count()
        unit = club.plan.price_per_table if club.plan else 100000
        base_p = club.plan.monthly_price if club.plan else 0
        amt = float(base_p + t_cnt * unit) * max(1, round(data.extend_days / 30))
        db.add(
            SaaSPayment(
                club_id=club.id,
                invoice_code=f"MAN-{club.club_code}-{uuid.uuid4().hex[:6].upper()}",
                amount=amt,
                months=max(1, round(data.extend_days / 30)),
                days_added=data.extend_days,
                provider="manual",
                status="paid",
                paid_at=datetime.now(),
            )
        )
    if data.reset_admin_password:
        adm = (
            db.query(User)
            .filter(User.club_id == club.id, User.role == "admin")
            .order_by(User.id)
            .first()
        )
        if adm:
            adm.password_hash = hash_password(data.reset_admin_password)
    db.commit()
    db.refresh(club)
    return {"ok": True, "subscription_until": club.subscription_until.isoformat(), "is_active": club.is_active}


@router.get("/{club_id}/details")
def get_club_details(
    club_id: int,
    db: Session = Depends(get_db),
    _: User = Depends(require_superadmin),
):
    club = db.query(Club).filter(Club.id == club_id).first()
    if not club:
        raise HTTPException(status_code=404, detail="Klub topilmadi")

    sessions_q = db.query(GameSession).filter(GameSession.club_id == club.id, GameSession.status == "completed")
    sessions_count = sessions_q.count()
    sessions_revenue = float(
        db.query(func.coalesce(func.sum(GameSession.total_amount), 0))
        .filter(GameSession.club_id == club.id, GameSession.status == "completed")
        .scalar()
        or 0
    )
    bar_revenue = float(
        db.query(func.coalesce(func.sum(StandaloneBarSale.total_amount), 0))
        .filter(StandaloneBarSale.club_id == club.id)
        .scalar()
        or 0
    )
    total_debt = float(
        db.query(func.coalesce(func.sum(Debtor.total_debt), 0))
        .filter(Debtor.club_id == club.id, Debtor.total_debt > 0)
        .scalar()
        or 0
    )
    users = db.query(User).filter(User.club_id == club.id).order_by(User.id).all()
    audits = (
        db.query(AuditLog)
        .filter(AuditLog.club_id == club.id)
        .order_by(AuditLog.id.desc())
        .limit(8)
        .all()
    )
    return {
        "club": {
            "id": club.id,
            "club_code": club.club_code,
            "name": club.name,
            "owner_phone": club.owner_phone,
            "address": club.address,
            "is_active": club.is_active,
            "subscription_until": club.subscription_until.isoformat(),
        },
        "stats": {
            "sessions_count": sessions_count,
            "total_revenue": sessions_revenue + bar_revenue,
            "total_debt": total_debt,
        },
        "users": [serialize_user(u) for u in users],
        "recent_audits": [
            {
                "action": a.action,
                "username": a.user_name,
                "details": a.details,
                "created_at": a.created_at.isoformat(),
            }
            for a in audits
        ],
    }


@router.post("/{club_id}/impersonate")
def impersonate_club_admin(
    club_id: int,
    db: Session = Depends(get_db),
    _: User = Depends(require_superadmin),
):
    club = db.query(Club).filter(Club.id == club_id).first()
    if not club:
        raise HTTPException(status_code=404, detail="Klub topilmadi")
    adm = (
        db.query(User)
        .filter(User.club_id == club.id, User.role == "admin", User.is_active == True)
        .order_by(User.id)
        .first()
    )
    if not adm:
        raise HTTPException(status_code=404, detail="Bu klubda faol Administrator topilmadi")
    token = create_access_token(adm.id, adm.username, adm.role, adm.club_id)
    return {"access_token": token, "user": serialize_user(adm)}


@router.delete("/{club_id}")
def delete_club(
    club_id: int,
    db: Session = Depends(get_db),
    _: User = Depends(require_superadmin),
):
    club = db.query(Club).filter(Club.id == club_id).first()
    if not club:
        raise HTTPException(status_code=404, detail="Klub topilmadi")

    session_ids = [s.id for s in db.query(GameSession.id).filter(GameSession.club_id == club.id).all()]
    if session_ids:
        db.query(SessionBarOrder).filter(SessionBarOrder.session_id.in_(session_ids)).delete(synchronize_session=False)

    for model in (
        AuditLog,
        RelayLog,
        Reservation,
        StandaloneBarSale,
        StockMovement,
        BarItem,
        BarCategory,
        DebtTransaction,
        Debtor,
        GameSession,
        CashExpense,
        CashShift,
        BilliardTable,
        Tariff,
        TuyaConfig,
        ReceiptConfig,
        SaaSPayment,
        User,
    ):
        db.query(model).filter(model.club_id == club.id).delete(synchronize_session=False)

    db.delete(club)
    db.commit()
    return {"ok": True}
