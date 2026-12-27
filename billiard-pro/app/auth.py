import base64
from datetime import datetime, timedelta
import hashlib
import hmac
import json
import time
from typing import Optional
from fastapi import Depends, HTTPException, Header, status
from passlib.context import CryptContext
from sqlalchemy.orm import Session, joinedload

from app.config import settings
from app.database import get_db
from app.models import User

pwd_context = CryptContext(schemes=["bcrypt"], deprecated="auto")


def hash_password(password: str) -> str:
    return pwd_context.hash(password)


def verify_password(plain_password: str, password_hash: str) -> bool:
    return pwd_context.verify(plain_password, password_hash)


def password_version(password_hash: str) -> str:
    return hashlib.sha256(password_hash.encode("utf-8")).hexdigest()[:8]


def create_access_token(
    user_id: int,
    username: str,
    role: str,
    club_id: Optional[int] = None,
    expires_hours: int = 72,
    pwd_ver: Optional[str] = None,
) -> str:
    payload = {
        "uid": user_id,
        "sub": username,
        "role": role,
        "cid": club_id,
        "exp": int(time.time()) + expires_hours * 3600,
    }
    if pwd_ver:
        payload["pv"] = pwd_ver
    raw = json.dumps(payload, separators=(",", ":")).encode("utf-8")
    b64 = base64.urlsafe_b64encode(raw).decode("utf-8").rstrip("=")
    sig = hmac.new(settings.secret_key.encode("utf-8"), b64.encode("utf-8"), hashlib.sha256).hexdigest()
    return f"{b64}.{sig}"


def decode_access_token(token: str) -> Optional[dict]:
    try:
        b64, sig = token.split(".", 1)
        expected = hmac.new(settings.secret_key.encode("utf-8"), b64.encode("utf-8"), hashlib.sha256).hexdigest()
        if not hmac.compare_digest(sig, expected):
            return None
        padded = b64 + "=" * (-len(b64) % 4)
        payload = json.loads(base64.urlsafe_b64decode(padded).decode("utf-8"))
        if payload.get("exp", 0) < int(time.time()):
            return None
        return payload
    except Exception:
        return None


def _load_and_verify_user(authorization: Optional[str], db: Session, allow_expired: bool = False) -> User:
    if not authorization or not authorization.startswith("Bearer "):
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail="Avtorizatsiya talab qilinadi",
        )
    token = authorization.split(" ", 1)[1].strip()
    payload = decode_access_token(token)
    if not payload:
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail="Token yaroqsiz yoki muddati tugagan",
        )
    user = (
        db.query(User)
        .options(joinedload(User.club))
        .filter(User.id == payload["uid"], User.is_active == True)
        .first()
    )
    if not user:
        raise HTTPException(status_code=status.HTTP_401_UNAUTHORIZED, detail="Foydalanuvchi topilmadi")
    if payload.get("pv") and not hmac.compare_digest(payload["pv"], password_version(user.password_hash)):
        raise HTTPException(status_code=status.HTTP_401_UNAUTHORIZED, detail="Parol o'zgargan, qayta kiring")

    if user.role != "superadmin":
        if not user.club or not user.club.is_active:
            raise HTTPException(
                status_code=status.HTTP_403_FORBIDDEN,
                detail="Ushbu klub bloklangan. Administratorga murojaat qiling",
            )
        if not allow_expired and (user.club.subscription_until + timedelta(days=3)) < datetime.now():
            raise HTTPException(
                status_code=status.HTTP_403_FORBIDDEN,
                detail="Klubning obuna muddati tugagan. To'lov qiling",
            )
    return user


def get_current_user(
    authorization: Optional[str] = Header(default=None),
    db: Session = Depends(get_db),
) -> User:
    return _load_and_verify_user(authorization, db, allow_expired=False)


def get_current_user_allow_expired(
    authorization: Optional[str] = Header(default=None),
    db: Session = Depends(get_db),
) -> User:
    return _load_and_verify_user(authorization, db, allow_expired=True)


def require_admin(current_user: User = Depends(get_current_user)) -> User:
    if current_user.role != "admin" or current_user.club_id is None:
        raise HTTPException(
            status_code=status.HTTP_403_FORBIDDEN,
            detail="Bu amal faqat klub administratori uchun ruxsat etilgan",
        )
    return current_user


def require_admin_allow_expired(current_user: User = Depends(get_current_user_allow_expired)) -> User:
    if current_user.role != "admin" or current_user.club_id is None:
        raise HTTPException(
            status_code=status.HTTP_403_FORBIDDEN,
            detail="Bu amal faqat klub administratori uchun ruxsat etilgan",
        )
    return current_user


def require_club_user(current_user: User = Depends(get_current_user)) -> User:
    if current_user.club_id is None or current_user.role == "superadmin":
        raise HTTPException(
            status_code=status.HTTP_403_FORBIDDEN,
            detail="Bu amal faqat klub xodimlari uchun",
        )
    return current_user


def require_club_user_allow_expired(current_user: User = Depends(get_current_user_allow_expired)) -> User:
    if current_user.club_id is None or current_user.role == "superadmin":
        raise HTTPException(
            status_code=status.HTTP_403_FORBIDDEN,
            detail="Bu amal faqat klub xodimlari uchun",
        )
    return current_user


def require_superadmin(current_user: User = Depends(get_current_user)) -> User:
    if not settings.enable_superadmin_login:
        raise HTTPException(
            status_code=status.HTTP_403_FORBIDDEN,
            detail="SuperAdmin API bu serverda o'chirilgan",
        )
    if current_user.role != "superadmin":
        raise HTTPException(
            status_code=status.HTTP_403_FORBIDDEN,
            detail="Bu amal faqat SuperAdmin uchun",
        )
    return current_user
