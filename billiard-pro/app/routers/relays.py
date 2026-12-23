from typing import Optional
from fastapi import APIRouter, Depends, HTTPException
from pydantic import BaseModel
from sqlalchemy.orm import Session

from app.auth import require_admin
from app.database import get_db
from app.models import AntiTheftAlert, BilliardTable, Club, RelayLog, TuyaConfig, User
from app.services.audit import log_action
from app.services.relay import run_anti_theft_heartbeat, send_club_telegram_alert, set_table_light

router = APIRouter(prefix="/api/relays", tags=["Chiroq va Rele Boshqaruvi"])


class RelayToggleRequest(BaseModel):
    turn_on: bool


class TuyaConfigUpdate(BaseModel):
    access_id: str
    access_secret: Optional[str] = None
    region_url: str = "https://openapi.tuyaeu.com"
    is_enabled: bool = True
    heartbeat_enabled: bool = True
    owner_telegram_bot_token: Optional[str] = None
    owner_telegram_chat_id: Optional[str] = None


class PirMotionEvent(BaseModel):
    club_code: str
    pir_sensor_id: str
    motion_seconds: int = 120


@router.get("/tuya-config")
def get_tuya_config(
    db: Session = Depends(get_db),
    current_admin: User = Depends(require_admin),
):
    cfg = db.query(TuyaConfig).filter(TuyaConfig.club_id == current_admin.club_id).first()
    if not cfg:
        return {
            "access_id": "",
            "has_secret": False,
            "region_url": "https://openapi.tuyaeu.com",
            "is_enabled": False,
            "heartbeat_enabled": True,
            "has_owner_tg": False,
            "owner_telegram_chat_id": "",
        }
    return {
        "access_id": cfg.access_id,
        "has_secret": bool(cfg.access_secret),
        "region_url": cfg.region_url,
        "is_enabled": cfg.is_enabled,
        "heartbeat_enabled": cfg.heartbeat_enabled,
        "has_owner_tg": bool(cfg.owner_telegram_bot_token),
        "owner_telegram_chat_id": cfg.owner_telegram_chat_id or "",
    }


@router.put("/tuya-config")
def update_tuya_config(
    data: TuyaConfigUpdate,
    db: Session = Depends(get_db),
    current_admin: User = Depends(require_admin),
):
    club = current_admin.club
    if data.is_enabled and club and club.plan and not club.plan.allow_tuya:
        raise HTTPException(
            status_code=403,
            detail=f"Tuya Wi-Fi chiroq nazorati '{club.plan.name}' tarifida mavjud emas. Pro yoki VIP tarifiga o'ting!",
        )
    cfg = db.query(TuyaConfig).filter(TuyaConfig.club_id == current_admin.club_id).first()
    if not cfg:
        cfg = TuyaConfig(
            club_id=current_admin.club_id,
            access_id=data.access_id.strip(),
            access_secret=(data.access_secret or "").strip(),
            region_url=data.region_url.strip(),
            is_enabled=data.is_enabled,
            heartbeat_enabled=data.heartbeat_enabled,
            owner_telegram_bot_token=(data.owner_telegram_bot_token or "").strip() or None,
            owner_telegram_chat_id=(data.owner_telegram_chat_id or "").strip() or None,
        )
        db.add(cfg)
    else:
        cfg.access_id = data.access_id.strip()
        if data.access_secret:
            cfg.access_secret = data.access_secret.strip()
        cfg.region_url = data.region_url.strip()
        cfg.is_enabled = data.is_enabled
        cfg.heartbeat_enabled = data.heartbeat_enabled
        if data.owner_telegram_bot_token:
            cfg.owner_telegram_bot_token = data.owner_telegram_bot_token.strip()
        if data.owner_telegram_chat_id is not None:
            cfg.owner_telegram_chat_id = data.owner_telegram_chat_id.strip() or None
    db.commit()
    return {"ok": True}


@router.post("/heartbeat")
def trigger_anti_theft_heartbeat(
    db: Session = Depends(get_db),
    current_admin: User = Depends(require_admin),
):
    alerts = run_anti_theft_heartbeat(db, club_id=current_admin.club_id)
    return {"checked": True, "alerts_triggered": len(alerts), "alerts": alerts}


@router.post("/pir-event")
def receive_pir_motion_event(data: PirMotionEvent, db: Session = Depends(get_db)):
    """Webhook for PIR motion / vibration sensor under a table to detect dark play."""
    club = db.query(Club).filter(Club.club_code == data.club_code.strip()).first()
    if not club:
        raise HTTPException(status_code=404, detail="Klub topilmadi")
    table = (
        db.query(BilliardTable)
        .filter(BilliardTable.club_id == club.id, BilliardTable.pir_sensor_id == data.pir_sensor_id.strip())
        .first()
    )
    if not table:
        raise HTTPException(status_code=404, detail="PIR datchik biriktirilgan stol topilmadi")
    if table.status == "free" and data.motion_seconds >= 120:
        msg = f"🕵️ Diqqat! {table.name} bo'sh holatda {data.motion_seconds} soniya harakat sezildi (chiroqsiz o'yin ehtimoli)!"
        db.add(AntiTheftAlert(club_id=club.id, table_id=table.id, alert_type="dark_play", message=msg))
        db.commit()
        send_club_telegram_alert(db, club.id, msg)
        return {"alert": True, "message": msg}
    return {"alert": False}


@router.get("/alerts")
def list_anti_theft_alerts(
    db: Session = Depends(get_db),
    current_admin: User = Depends(require_admin),
):
    rows = (
        db.query(AntiTheftAlert)
        .filter(AntiTheftAlert.club_id == current_admin.club_id)
        .order_by(AntiTheftAlert.id.desc())
        .limit(50)
        .all()
    )
    return [
        {
            "id": a.id,
            "table_id": a.table_id,
            "alert_type": a.alert_type,
            "message": a.message,
            "is_resolved": a.is_resolved,
            "created_at": a.created_at.isoformat(),
        }
        for a in rows
    ]


@router.post("/alerts/{alert_id}/resolve")
def resolve_anti_theft_alert(
    alert_id: int,
    db: Session = Depends(get_db),
    current_admin: User = Depends(require_admin),
):
    a = db.query(AntiTheftAlert).filter(AntiTheftAlert.id == alert_id, AntiTheftAlert.club_id == current_admin.club_id).first()
    if not a:
        raise HTTPException(status_code=404, detail="Signal topilmadi")
    a.is_resolved = True
    db.commit()
    return {"ok": True}


@router.post("/{table_id}/toggle")
def toggle_table_light(
    table_id: int,
    data: RelayToggleRequest,
    db: Session = Depends(get_db),
    current_admin: User = Depends(require_admin),
):
    table = (
        db.query(BilliardTable)
        .filter(BilliardTable.id == table_id, BilliardTable.club_id == current_admin.club_id)
        .first()
    )
    if not table:
        raise HTTPException(status_code=404, detail="Stol topilmadi")
    log = set_table_light(db, table, data.turn_on, trigger="manual")
    log_action(current_admin_db := db, current_admin, "Qo'lda chiroq", f"{table.name} -> {'ON' if data.turn_on else 'OFF'}")
    return {
        "table_id": table.id,
        "light_on": table.light_on,
        "success": log.success,
        "message": log.message,
    }


@router.post("/all-off")
def turn_off_all_lights(
    db: Session = Depends(get_db),
    current_admin: User = Depends(require_admin),
):
    tables = db.query(BilliardTable).filter(BilliardTable.club_id == current_admin.club_id).all()
    count = 0
    for t in tables:
        if t.light_on:
            set_table_light(db, t, False, trigger="manual")
            count += 1
    return {"turned_off": count}


@router.get("/logs")
def list_relay_logs(
    db: Session = Depends(get_db),
    current_admin: User = Depends(require_admin),
):
    logs = (
        db.query(RelayLog)
        .filter(RelayLog.club_id == current_admin.club_id)
        .order_by(RelayLog.id.desc())
        .limit(50)
        .all()
    )
    tables = {
        t.id: t.name
        for t in db.query(BilliardTable).filter(BilliardTable.club_id == current_admin.club_id).all()
    }
    return [
        {
            "id": l.id,
            "table_id": l.table_id,
            "table_name": tables.get(l.table_id, f"Stol #{l.table_id}"),
            "action": l.action,
            "trigger": l.trigger,
            "success": l.success,
            "message": l.message,
            "created_at": l.created_at.isoformat(),
        }
        for l in logs
    ]
