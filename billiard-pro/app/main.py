import asyncio
import logging
from contextlib import asynccontextmanager

logger = logging.getLogger("samr.main")
from datetime import datetime, timedelta
from pathlib import Path
from fastapi import Depends, FastAPI, File, Form, HTTPException, Request, UploadFile
from fastapi.responses import JSONResponse
from fastapi.middleware.cors import CORSMiddleware
from fastapi.middleware.gzip import GZipMiddleware
from fastapi.responses import FileResponse
from fastapi.staticfiles import StaticFiles
from pydantic import BaseModel, Field

from app.auth import hash_password, require_superadmin
from app.config import settings
from app.database import Base, SessionLocal, engine
from app.models import (
    BarCategory,
    BarItem,
    BilliardTable,
    Club,
    SaaSPlan,
    Tariff,
    User,
)
from app.routers import archive, auth, bar, billing, clubs, debtors, plans, receipts, relays, reservations, shifts, tables, tariffs, vip


def seed_initial_data():
    db = SessionLocal()
    try:
        # 1. SuperAdmin (Master ID: 00000)
        if not db.query(User).filter(User.role == "superadmin").first():
            db.add(
                User(
                    club_id=None,
                    username="superadmin",
                    full_name="SuperAdmin",
                    password_hash=hash_password("super123"),
                    role="superadmin",
                )
            )
            db.commit()

        # 1b. Seed single all-inclusive SaaS plan (100,000 UZS / table / month)
        if db.query(SaaSPlan).count() == 0:
            db.add(
                SaaSPlan(
                    name="SAMR Biliard Standart",
                    monthly_price=0,
                    price_per_table=100000,
                    max_tables=200,
                    max_users=100,
                    allow_tuya=True,
                    allow_export=True,
                    description="Barcha funksiyalar ochiq: har bir stol uchun oyiga 100 000 so'm",
                )
            )
            db.commit()

        # 2. Demo Club (5-digit ID: 10001)
        if db.query(Club).count() == 0:
            std_plan = db.query(SaaSPlan).first()
            demo_club = Club(
                club_code="10001",
                name="Champion Billiard",
                owner_phone="+998901234567",
                address="Toshkent sh.",
                plan_id=std_plan.id if std_plan else None,
                is_active=True,
                subscription_until=datetime.now() + timedelta(days=365),
            )
            db.add(demo_club)
            db.commit()
            db.refresh(demo_club)
            cid = demo_club.id

            db.add_all(
                [
                    User(
                        club_id=cid,
                        username="admin",
                        full_name="Administrator",
                        password_hash=hash_password("admin123"),
                        pin_hash=None,
                        role="admin",
                    ),
                    User(
                        club_id=cid,
                        username="kassir",
                        full_name="Kassir Operator",
                        password_hash=hash_password("kassir123"),
                        pin_hash=hash_password("2222"),
                        role="cashier",
                    ),
                ]
            )
            db.commit()

            t_std = Tariff(
                club_id=cid,
                name="Oddiy Stol (Rus/Pul)",
                day_rate=50000,
                night_rate=70000,
                day_start_hour=8,
                night_start_hour=18,
                min_minutes=0,
            )
            t_vip = Tariff(
                club_id=cid,
                name="VIP Kabina",
                day_rate=90000,
                night_rate=120000,
                day_start_hour=8,
                night_start_hour=18,
                min_minutes=0,
            )
            t_snooker = Tariff(
                club_id=cid,
                name="Snuker",
                day_rate=70000,
                night_rate=95000,
                day_start_hour=8,
                night_start_hour=18,
                min_minutes=0,
            )
            db.add_all([t_std, t_vip, t_snooker])
            db.commit()
            db.refresh(t_std)
            db.refresh(t_vip)
            db.refresh(t_snooker)

            db.add_all(
                [
                    BilliardTable(club_id=cid, name="Stol #1", table_type="russian", tariff_id=t_std.id, relay_channel=1, sort_order=1),
                    BilliardTable(club_id=cid, name="Stol #2", table_type="russian", tariff_id=t_std.id, relay_channel=2, sort_order=2),
                    BilliardTable(club_id=cid, name="Stol #3", table_type="pool", tariff_id=t_std.id, relay_channel=3, sort_order=3),
                    BilliardTable(club_id=cid, name="Stol #4", table_type="pool", tariff_id=t_std.id, relay_channel=4, sort_order=4),
                    BilliardTable(club_id=cid, name="Snuker #1", table_type="snooker", tariff_id=t_snooker.id, relay_channel=5, sort_order=5),
                    BilliardTable(club_id=cid, name="VIP #1", table_type="vip", tariff_id=t_vip.id, relay_channel=6, sort_order=6),
                ]
            )
            db.commit()

            c1 = BarCategory(club_id=cid, name="Salqin ichimliklar")
            c2 = BarCategory(club_id=cid, name="Choy va Kofe")
            c3 = BarCategory(club_id=cid, name="Yegulik va Gazaklar")
            db.add_all([c1, c2, c3])
            db.commit()
            db.refresh(c1)
            db.refresh(c2)
            db.refresh(c3)

            db.add_all(
                [
                    BarItem(club_id=cid, category_id=c1.id, name="Coca-Cola 0.5L", cost_price=8000, price=12000, stock_qty=48, min_stock=12),
                    BarItem(club_id=cid, category_id=c1.id, name="Red Bull 0.25L", cost_price=19000, price=28000, stock_qty=8, min_stock=10),
                    BarItem(club_id=cid, category_id=c1.id, name="Mineral suv 0.5L", cost_price=3000, price=6000, stock_qty=60, min_stock=15),
                    BarItem(club_id=cid, category_id=c2.id, name="Ko'k choy (choynak)", cost_price=4000, price=15000, stock_qty=100, min_stock=10),
                    BarItem(club_id=cid, category_id=c2.id, name="Amerikano kofe", cost_price=6000, price=18000, stock_qty=100, min_stock=10),
                    BarItem(club_id=cid, category_id=c3.id, name="Kartoshka fri", cost_price=12000, price=25000, stock_qty=30, min_stock=5),
                    BarItem(club_id=cid, category_id=c3.id, name="Club Sendvich", cost_price=24000, price=42000, stock_qty=20, min_stock=5),
                    BarItem(club_id=cid, category_id=c3.id, name="Pistachki", cost_price=14000, price=22000, stock_qty=40, min_stock=8),
                ]
            )
            db.commit()
    finally:
        db.close()


async def _daily_telegram_backup_loop():
    from app.models import BackupConfig
    from app.routers.clubs import send_backup_to_telegram
    while True:
        await asyncio.sleep(3600)
        db = SessionLocal()
        try:
            cfg = db.query(BackupConfig).first()
            if cfg and cfg.auto_backup_enabled and cfg.telegram_bot_token and cfg.telegram_chat_id:
                due = not cfg.last_backup_at or (datetime.now() - cfg.last_backup_at) >= timedelta(hours=23)
                if due:
                    send_backup_to_telegram(db)
        except Exception as exc:
            logger.warning("Auto-backup loop failed: %s", exc)
        finally:
            db.close()


async def _anti_theft_heartbeat_loop():
    from app.services.relay import run_anti_theft_heartbeat
    while True:
        await asyncio.sleep(20)
        def _tick():
            db = SessionLocal()
            try:
                run_anti_theft_heartbeat(db)
            except Exception as exc:
                logger.warning("Anti-theft heartbeat failed: %s", exc)
            finally:
                db.close()
        await asyncio.to_thread(_tick)


def _ensure_schema_columns():
    from sqlalchemy import text
    alters = [
        "ALTER TABLE tariffs ADD COLUMN weekend_rate FLOAT",
        "ALTER TABLE billiard_tables ADD COLUMN tuya_local_ip VARCHAR(64)",
        "ALTER TABLE billiard_tables ADD COLUMN tuya_local_key VARCHAR(64)",
        "ALTER TABLE billiard_tables ADD COLUMN pir_sensor_id VARCHAR(80)",
        "ALTER TABLE tuya_config ADD COLUMN heartbeat_enabled BOOLEAN DEFAULT TRUE",
        "ALTER TABLE tuya_config ADD COLUMN owner_telegram_bot_token VARCHAR(255)",
        "ALTER TABLE tuya_config ADD COLUMN owner_telegram_chat_id VARCHAR(64)",
        "ALTER TABLE standalone_bar_sales ADD COLUMN bar_items_json TEXT",
        "ALTER TABLE bar_items ADD COLUMN barcode VARCHAR(64)",
    ]
    for stmt in alters:
        try:
            with engine.begin() as conn:
                conn.execute(text(stmt))
        except Exception as exc:
            logger.debug("Schema column check skipped (%s): %s", stmt, exc)


def _acquire_bg_lock() -> bool:
    """Ensure background loops run in only one worker process on Linux/POSIX."""
    try:
        import fcntl
        lock_file = open("/tmp/samr_bg_loops.lock", "w")
        fcntl.flock(lock_file, fcntl.LOCK_EX | fcntl.LOCK_NB)
        _acquire_bg_lock._fh = lock_file  # keep reference open for process lifetime
        return True
    except ImportError:
        return True
    except OSError:
        return False


@asynccontextmanager
async def lifespan(app: FastAPI):
    Base.metadata.create_all(bind=engine)
    _ensure_schema_columns()
    seed_initial_data()
    bg_tasks = []
    if _acquire_bg_lock():
        bg_tasks.append(asyncio.create_task(_daily_telegram_backup_loop()))
        bg_tasks.append(asyncio.create_task(_anti_theft_heartbeat_loop()))
    try:
        yield
    finally:
        for t in bg_tasks:
            t.cancel()


app = FastAPI(title=settings.app_name, lifespan=lifespan)


@app.get("/health")
def healthcheck():
    from sqlalchemy import text
    try:
        with engine.connect() as conn:
            conn.execute(text("SELECT 1"))
        return {"status": "ok"}
    except Exception as exc:
        logger.error("Healthcheck failed: %s", exc)
        return JSONResponse(status_code=503, content={"status": "error"})


@app.exception_handler(Exception)
async def global_exception_handler(request: Request, exc: Exception):
    logger.exception("Unhandled error on %s %s: %s", request.method, request.url.path, exc)
    return JSONResponse(status_code=500, content={"detail": "Ichki server xatosi"})

app.add_middleware(GZipMiddleware, minimum_size=500)
app.add_middleware(
    CORSMiddleware,
    allow_origin_regex=r"^https?://(localhost|127\.0\.0\.1|192\.168\.\d+\.\d+|([a-z0-9-]+\.)*samr\.uz)(:\d+)?$",
    allow_credentials=True,
    allow_methods=["*"],
    allow_headers=["*"],
)


@app.middleware("http")
async def add_security_headers(request: Request, call_next):
    response = await call_next(request)
    response.headers["X-Content-Type-Options"] = "nosniff"
    response.headers["X-Frame-Options"] = "DENY"
    response.headers["Referrer-Policy"] = "strict-origin-when-cross-origin"
    if request.url.path.startswith("/static/"):
        response.headers["Cache-Control"] = "public, max-age=86400"
    return response

app.include_router(clubs.router)
app.include_router(plans.router)
app.include_router(billing.router)
app.include_router(archive.router)
app.include_router(receipts.router)
app.include_router(auth.router)
app.include_router(tariffs.router)
app.include_router(tables.router)
app.include_router(bar.router)
app.include_router(debtors.router)
app.include_router(reservations.router)
app.include_router(shifts.router)
app.include_router(relays.router)
app.include_router(vip.router)

BASE_DIR = Path(__file__).resolve().parent.parent
STATIC_DIR = BASE_DIR / "static"

if STATIC_DIR.exists():
    app.mount("/static", StaticFiles(directory=str(STATIC_DIR)), name="static")


@app.get("/")
def serve_index():
    return FileResponse(str(STATIC_DIR / "index.html"))


@app.get("/api/health")
def health():
    return {"status": "ok", "app": settings.app_name}


@app.get("/api/app/version")
def app_version():
    import os
    from app.models import CashierRelease

    db = SessionLocal()
    try:
        rel = db.query(CashierRelease).order_by(CashierRelease.id.desc()).first()
        if rel:
            return {
                "version": rel.version,
                "min_version": rel.min_version,
                "notes": rel.notes,
                "download_url": rel.download_url,
                "sha256": rel.sha256,
                "updated_at": rel.updated_at.isoformat() if rel.updated_at else None,
            }
    finally:
        db.close()

    return {
        "version": os.getenv("CASHIER_APP_VERSION", "1.1.0"),
        "min_version": os.getenv("CASHIER_MIN_VERSION", "1.0.0"),
        "notes": os.getenv(
            "CASHIER_UPDATE_NOTES",
            "Z-hisobot cheki, stol taymeri, bron amallari, qarz cheki/tarixi, partiyalar va avtomatik yangilash",
        ),
        "download_url": os.getenv(
            "CASHIER_DOWNLOAD_URL",
            "https://github.com/samarbakhtiyarov/SAMR-biliard/releases/latest/download/billiard_cashier_win.zip",
        ),
        "sha256": os.getenv("CASHIER_UPDATE_SHA256", ""),
    }


class CashierReleaseIn(BaseModel):
    version: str = Field(min_length=1, max_length=32)
    min_version: str = Field(default="1.0.0", max_length=32)
    notes: str = Field(default="", max_length=2000)
    download_url: str = Field(default="", max_length=500)
    sha256: str = Field(default="", max_length=128)


def _serialize_release(rel) -> dict:
    return {
        "id": rel.id,
        "version": rel.version,
        "min_version": rel.min_version,
        "notes": rel.notes,
        "download_url": rel.download_url,
        "sha256": rel.sha256,
        "updated_at": rel.updated_at.isoformat() if rel.updated_at else None,
    }


@app.get("/api/app/releases")
def app_releases():
    from app.models import CashierRelease

    db = SessionLocal()
    try:
        rows = db.query(CashierRelease).order_by(CashierRelease.id.desc()).all()
        return [_serialize_release(r) for r in rows]
    finally:
        db.close()


@app.get("/api/superadmin/cashier-release")
def get_superadmin_cashier_release(_: object = Depends(require_superadmin)):
    return {
        **app_version(),
        "releases": app_releases(),
    }


@app.put("/api/superadmin/cashier-release")
def update_superadmin_cashier_release(data: CashierReleaseIn, _: object = Depends(require_superadmin)):
    from app.models import CashierRelease

    db = SessionLocal()
    try:
        ver = data.version.strip()
        rel = db.query(CashierRelease).filter(CashierRelease.version == ver).first()
        if not rel:
            rel = CashierRelease(version=ver)
            db.add(rel)
        rel.min_version = data.min_version.strip() or "1.0.0"
        rel.notes = data.notes.strip()
        rel.download_url = data.download_url.strip()
        rel.sha256 = data.sha256.strip()
        db.commit()
        db.refresh(rel)
        return _serialize_release(rel)
    finally:
        db.close()


@app.delete("/api/superadmin/cashier-release/{release_id}")
def delete_superadmin_cashier_release(release_id: int, _: object = Depends(require_superadmin)):
    from app.models import CashierRelease

    db = SessionLocal()
    try:
        rel = db.query(CashierRelease).filter(CashierRelease.id == release_id).first()
        if not rel:
            raise HTTPException(status_code=404, detail="Versiya topilmadi")
        db.delete(rel)
        db.commit()
        return {"ok": True}
    finally:
        db.close()


@app.post("/api/superadmin/cashier-release/upload")
async def upload_superadmin_cashier_release(
    file: UploadFile = File(...),
    version: str = Form("1.1.0"),
    notes: str = Form(""),
    _: object = Depends(require_superadmin),
):
    import hashlib
    import os
    import httpx
    from app.models import CashierRelease

    orig = (file.filename or "billiard_cashier_win.zip").lower()
    if not (orig.endswith(".zip") or orig.endswith(".exe") or orig.endswith(".apk")):
        raise HTTPException(status_code=400, detail="Faqat .zip, .exe yoki .apk fayl yuklang")

    homelab_url = os.getenv("HOMELAB_RELEASE_URL", "").strip().rstrip("/")
    homelab_pub = os.getenv("HOMELAB_RELEASE_PUBLIC_URL", "https://yangi-versiya.samr.uz").strip().rstrip("/")
    homelab_pwd = os.getenv("HOMELAB_RELEASE_PASSWORD", "@Samar18")

    if homelab_url:
        content = await file.read()
        async with httpx.AsyncClient(timeout=120.0) as client:
            resp = await client.post(
                f"{homelab_url}/api/upload",
                headers={"X-Admin-Password": homelab_pwd},
                data={"version": version.strip(), "notes": notes.strip()},
                files={"file": (file.filename or "billiard_cashier.zip", content, file.content_type or "application/octet-stream")},
            )
        if resp.status_code >= 400:
            raise HTTPException(status_code=resp.status_code, detail=f"Homelab yuklash xatosi: {resp.text}")
        data = resp.json()
        return {
            "download_url": f"{homelab_pub}{data['download_path']}",
            "sha256": data.get("sha256", ""),
            "filename": data.get("filename", ""),
        }

    ext = ".apk" if orig.endswith(".apk") else (".exe" if orig.endswith(".exe") else ".zip")
    safe_ver = "".join(c for c in version.strip() if c.isalnum() or c in "._-") or "latest"
    rel_dir = STATIC_DIR / "uploads" / "releases"
    rel_dir.mkdir(parents=True, exist_ok=True)
    filename = f"billiard_cashier_{safe_ver}{ext}"
    dest = rel_dir / filename

    h = hashlib.sha256()
    with open(dest, "wb") as out:
        while True:
            chunk = await file.read(1024 * 1024)
            if not chunk:
                break
            h.update(chunk)
            out.write(chunk)
    digest = h.hexdigest()
    url_path = f"/static/uploads/releases/{filename}"

    db = SessionLocal()
    try:
        rel = db.query(CashierRelease).filter(CashierRelease.version == version.strip()).first()
        if not rel:
            rel = CashierRelease(version=version.strip())
            db.add(rel)
        rel.download_url = url_path
        rel.sha256 = digest
        db.commit()
    finally:
        db.close()

    return {"download_url": url_path, "sha256": digest, "filename": filename}


class PublicLeadIn(BaseModel):
    name: str = Field(min_length=2, max_length=100)
    phone: str = Field(min_length=7, max_length=40)
    tables_count: int = Field(default=4, ge=1, le=200)
    product: str = Field(default="SAMR Biliard", max_length=60)


@app.post("/api/public/lead")
def submit_public_lead(data: PublicLeadIn):
    """Save samr.uz lead to DB and forward to Telegram if configured."""
    import urllib.request
    import urllib.parse
    from app.models import BackupConfig, PublicLead

    msg = (
        f"🆕 Yangi ariza (samr.uz)\n"
        f"📦 Yo'nalish: {data.product}\n"
        f"👤 Ism: {data.name}\n"
        f"📞 Telefon: {data.phone}\n"
        f"🎱 Stollar soni: {data.tables_count} ta"
    )
    db = SessionLocal()
    try:
        lead = PublicLead(
            product=data.product.strip(),
            name=data.name.strip(),
            phone=data.phone.strip(),
            tables_count=data.tables_count,
            status="new",
        )
        db.add(lead)
        db.commit()
        cfg = db.query(BackupConfig).first()
        if cfg and cfg.telegram_bot_token and cfg.telegram_chat_id:
            url = f"https://api.telegram.org/bot{cfg.telegram_bot_token}/sendMessage"
            payload = urllib.parse.urlencode({"chat_id": cfg.telegram_chat_id, "text": msg}).encode()
            try:
                urllib.request.urlopen(urllib.request.Request(url, data=payload), timeout=4)
            except Exception:
                pass
    finally:
        db.close()
    return {"ok": True, "message": "Ariza qabul qilindi"}


@app.post("/api/public/telegram-webhook/{club_code}")
async def club_telegram_bot_webhook(club_code: str, request: Request):
    """Telegram bot webhook for club customers: check free tables and book a table."""
    import json
    import urllib.parse
    import urllib.request
    from app.models import Reservation, TuyaConfig

    payload = await request.json()
    msg = payload.get("message") or payload.get("callback_query", {}).get("message") or {}
    chat_id = str((msg.get("chat") or {}).get("id") or "")
    text = (payload.get("callback_query", {}).get("data") or msg.get("text") or "").strip()
    if not chat_id:
        return {"ok": True}

    db = SessionLocal()
    try:
        club = db.query(Club).filter(Club.club_code == club_code.strip()).first()
        if not club:
            return {"ok": False}
        cfg = db.query(TuyaConfig).filter(TuyaConfig.club_id == club.id).first()
        bot_token = (cfg.owner_telegram_bot_token if cfg else None) or ""
        tables = db.query(BilliardTable).filter(BilliardTable.club_id == club.id).order_by(BilliardTable.sort_order, BilliardTable.id).all()

        reply = ""
        if text in ("/start", "/stollar", "stollar"):
            free_list = [t for t in tables if t.status == "free"]
            lines = [f"🎱 {club.name} — Stollar holati:"]
            for t in tables:
                st_icon = "🟢 Bo'sh" if t.status == "free" else "🔴 Band"
                lines.append(f"• {t.name} — {st_icon}")
            if free_list:
                lines.append("\nBron qilish uchun yozing:\nbron <Stol raqami> <Ism> <Telefon>\nMasalan: bron 1 Javlon +998901234567")
            reply = "\n".join(lines)
        elif text.lower().startswith("bron "):
            parts = text.split(maxsplit=3)
            if len(parts) < 4:
                reply = "Format: bron <Stol raqami> <Ism> <Telefon>\nMasalan: bron 1 Javlon +998901234567"
            else:
                _, t_num, cname, phone = parts
                target = next((t for t in tables if t_num in t.name or str(t.id) == t_num), None)
                if not target:
                    reply = "Bunday stol topilmadi."
                else:
                    res = Reservation(
                        club_id=club.id,
                        table_id=target.id,
                        customer_name=cname.strip(),
                        phone=phone.strip(),
                        reserved_for=datetime.now() + timedelta(minutes=30),
                        duration_minutes=60,
                        status="confirmed",
                        notes="Telegram bot orqali bron",
                    )
                    db.add(res)
                    db.commit()
                    reply = f"✅ {target.name} {cname} nomiga band qilindi! (30 daqiqa ichida kutamiz)"
        else:
            reply = f"🎱 {club.name} botiga xush kelibsiz!\nBo'sh stollarni ko'rish: /stollar\nBron qilish: bron 1 Ism +998901234567"

        if bot_token and reply:
            url = f"https://api.telegram.org/bot{bot_token}/sendMessage"
            data_enc = urllib.parse.urlencode({"chat_id": chat_id, "text": reply}).encode()
            try:
                urllib.request.urlopen(urllib.request.Request(url, data=data_enc), timeout=4)
            except Exception:
                pass
        return {"ok": True, "reply": reply}
    finally:
        db.close()
