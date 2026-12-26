from datetime import datetime, timedelta, timezone
import os
from pathlib import Path
import secrets
from pydantic import BaseModel


UZ_TZ = timezone(timedelta(hours=5))


def uz_now() -> datetime:
    """Return current naive datetime in Asia/Tashkent (UTC+5) regardless of server OS timezone."""
    return datetime.now(UZ_TZ).replace(tzinfo=None)


def _load_or_create_secret_key() -> str:
    env_key = os.getenv("SECRET_KEY")
    if env_key:
        return env_key
    key_file = Path(__file__).resolve().parent.parent / ".secret_key"
    if key_file.exists():
        val = key_file.read_text(encoding="utf-8").strip()
        if len(val) >= 32:
            return val
    val = secrets.token_hex(32)
    key_file.write_text(val, encoding="utf-8")
    return val


class Settings(BaseModel):
    app_name: str = "SAMR Biliard — Avtomatlashtirish Tizimi"
    database_url: str = os.getenv("DATABASE_URL", "sqlite:///./billiard_pro.db")
    secret_key: str = _load_or_create_secret_key()
    currency: str = "so'm"
    relay_timeout_seconds: float = 2.0
    enable_superadmin_login: bool = os.getenv("ENABLE_SUPERADMIN_LOGIN", "true").lower() in ("1", "true", "yes")


settings = Settings()
