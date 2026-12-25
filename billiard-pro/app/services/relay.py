import hashlib
import hmac
import json
import logging
import socket

logger = logging.getLogger("samr.relay")
import struct
import threading
import time
import urllib.parse
import urllib.request
import zlib
from typing import Optional, Tuple
import httpx
from sqlalchemy.orm import Session

from app.config import settings
from app.models import AntiTheftAlert, BackupConfig, BilliardTable, Club, RelayLog, TuyaConfig


def _tuya_sign(
    access_id: str,
    access_secret: str,
    method: str,
    path: str,
    body: str = "",
    access_token: str = "",
) -> Tuple[str, str]:
    """Generate Tuya Cloud API v2.0 (HMAC-SHA256) timestamp and signature."""
    t = str(int(time.time() * 1000))
    content_hash = hashlib.sha256(body.encode("utf-8")).hexdigest()
    string_to_sign = f"{method}\n{content_hash}\n\n{path}"
    payload = f"{access_id}{access_token}{t}{string_to_sign}"
    sign = hmac.new(
        access_secret.encode("utf-8"),
        payload.encode("utf-8"),
        hashlib.sha256,
    ).hexdigest().upper()
    return t, sign


def _send_tuya_command(cfg: TuyaConfig, device_id: str, switch_code: str, turn_on: bool) -> Tuple[bool, str]:
    base = cfg.region_url.rstrip("/")
    try:
        with httpx.Client(timeout=settings.relay_timeout_seconds + 3.0) as client:
            # 1. Get token
            token_path = "/v1.0/token?grant_type=1"
            t1, s1 = _tuya_sign(cfg.access_id, cfg.access_secret, "GET", token_path)
            tok_resp = client.get(
                f"{base}{token_path}",
                headers={
                    "client_id": cfg.access_id,
                    "sign": s1,
                    "t": t1,
                    "sign_method": "HMAC-SHA256",
                },
            )
            tok_data = tok_resp.json()
            if not tok_data.get("success"):
                return False, f"Tuya token xatosi: {tok_data.get('msg', tok_resp.status_code)}"
            access_token = tok_data["result"]["access_token"]

            # 2. Send switch command
            cmd_path = f"/v1.0/iot-03/devices/{device_id}/commands"
            body_str = json.dumps({"commands": [{"code": switch_code or "switch_1", "value": turn_on}]})
            t2, s2 = _tuya_sign(cfg.access_id, cfg.access_secret, "POST", cmd_path, body_str, access_token)
            cmd_resp = client.post(
                f"{base}{cmd_path}",
                content=body_str,
                headers={
                    "client_id": cfg.access_id,
                    "access_token": access_token,
                    "sign": s2,
                    "t": t2,
                    "sign_method": "HMAC-SHA256",
                    "Content-Type": "application/json",
                },
            )
            cmd_data = cmd_resp.json()
            if cmd_data.get("success"):
                return True, f"Tuya ({device_id[-6:]}): chiroq {'ON' if turn_on else 'OFF'}"
            return False, f"Tuya buyruq xatosi: {cmd_data.get('msg', cmd_resp.status_code)}"
    except Exception as exc:
        return False, f"Tuya ulanish xatosi: {str(exc)[:110]}"


def _send_tuya_local_command(ip: str, device_id: str, local_key: str, switch_code: str, turn_on: bool) -> Tuple[bool, str]:
    """Tuya Local LAN v3.3 command (port 6668, AES-128-ECB) — works without internet."""
    try:
        from cryptography.hazmat.primitives.ciphers import Cipher, algorithms, modes
        from cryptography.hazmat.primitives import padding

        key_bytes = local_key.encode("utf-8")[:16].ljust(16, b"\x00")
        dp_key = "1" if not switch_code or switch_code == "switch_1" else switch_code
        payload_json = json.dumps(
            {"gwId": device_id, "devId": device_id, "uid": device_id, "t": str(int(time.time())), "dps": {dp_key: turn_on}},
            separators=(",", ":"),
        ).encode("utf-8")

        padder = padding.PKCS7(128).padder()
        padded = padder.update(payload_json) + padder.finalize()
        enc = Cipher(algorithms.AES(key_bytes), modes.ECB()).encryptor()
        cipher_bytes = enc.update(padded) + enc.finalize()

        body = b"3.3" + (b"\x00" * 12) + cipher_bytes
        header = struct.pack(">IIII", 0x000055AA, 1, 7, len(body) + 8)
        crc = zlib.crc32(header + body) & 0xFFFFFFFF
        packet = header + body + struct.pack(">II", crc, 0x0000AA55)

        with socket.create_connection((ip.strip(), 6668), timeout=2.5) as sock:
            sock.sendall(packet)
            sock.recv(256)
        return True, f"Tuya Local ({ip}): chiroq {'ON' if turn_on else 'OFF'}"
    except Exception as exc:
        return False, f"Tuya Local xatosi ({ip}): {str(exc)[:80]}"


def get_tuya_device_switch_state(cfg: TuyaConfig, device_id: str, switch_code: str = "switch_1") -> Optional[bool]:
    """Query real switch state from Tuya Cloud API; returns True/False or None if unreachable."""
    if not cfg or not cfg.is_enabled or not cfg.access_id or not cfg.access_secret:
        return None
    base = cfg.region_url.rstrip("/")
    try:
        with httpx.Client(timeout=3.5) as client:
            token_path = "/v1.0/token?grant_type=1"
            t1, s1 = _tuya_sign(cfg.access_id, cfg.access_secret, "GET", token_path)
            tok_resp = client.get(f"{base}{token_path}", headers={"client_id": cfg.access_id, "sign": s1, "t": t1, "sign_method": "HMAC-SHA256"}).json()
            if not tok_resp.get("success"):
                return None
            access_token = tok_resp["result"]["access_token"]
            st_path = f"/v1.0/iot-03/devices/{device_id}/status"
            t2, s2 = _tuya_sign(cfg.access_id, cfg.access_secret, "GET", st_path, "", access_token)
            st_resp = client.get(f"{base}{st_path}", headers={"client_id": cfg.access_id, "access_token": access_token, "sign": s2, "t": t2, "sign_method": "HMAC-SHA256"}).json()
            if not st_resp.get("success"):
                return None
            for entry in st_resp.get("result") or []:
                if entry.get("code") == (switch_code or "switch_1"):
                    return bool(entry.get("value"))
    except Exception as exc:
        logger.warning("Tuya status read failed: %s", exc)
        return None
    return None


def send_club_telegram_alert(db: Session, club_id: int, text: str) -> None:
    """Send anti-theft / Z-report notification to club owner's Telegram (or global BackupConfig)."""
    tuya_cfg = db.query(TuyaConfig).filter(TuyaConfig.club_id == club_id).first()
    token = (tuya_cfg.owner_telegram_bot_token if tuya_cfg else None) or ""
    chat_id = (tuya_cfg.owner_telegram_chat_id if tuya_cfg else None) or ""
    if not token or not chat_id:
        bk = db.query(BackupConfig).first()
        if bk:
            token = bk.telegram_bot_token or ""
            chat_id = bk.telegram_chat_id or ""
    if not token or not chat_id:
        return
    url = f"https://api.telegram.org/bot{token}/sendMessage"
    payload = urllib.parse.urlencode({"chat_id": chat_id, "text": text}).encode()

    def _post():
        try:
            urllib.request.urlopen(urllib.request.Request(url, data=payload), timeout=4)
        except Exception as exc:
            logger.warning("Telegram alert failed: %s", exc)

    threading.Thread(target=_post, daemon=True).start()


def set_table_light(
    db: Session,
    table: BilliardTable,
    turn_on: bool,
    trigger: str = "manual",
) -> RelayLog:
    """
    Controls the table's overhead light via:
      1) Tuya Local LAN API (if table.tuya_local_ip & tuya_local_key set — works offline!),
      2) Tuya Cloud API (if table.tuya_device_id & TuyaConfig enabled),
      3) Generic HTTP webhook/relay (if table.relay_url set),
      4) Simulation mode otherwise.
    """
    action = "ON" if turn_on else "OFF"
    success = True
    message = ""

    tuya_cfg = db.query(TuyaConfig).filter(TuyaConfig.club_id == table.club_id).first()
    has_local = bool(table.tuya_local_ip and table.tuya_local_key and table.tuya_device_id)
    has_cloud = bool(table.tuya_device_id and tuya_cfg and tuya_cfg.is_enabled and tuya_cfg.access_id and tuya_cfg.access_secret)

    # Snapshot plain values so background thread never touches detached ORM objects
    from types import SimpleNamespace
    cfg_snap = SimpleNamespace(
        access_id=tuya_cfg.access_id,
        access_secret=tuya_cfg.access_secret,
        endpoint=getattr(tuya_cfg, "endpoint", "https://openapi.tuyaeu.com"),
        region=getattr(tuya_cfg, "region", "eu"),
    ) if tuya_cfg else None
    t_ip = table.tuya_local_ip
    t_key = table.tuya_local_key
    t_dev = table.tuya_device_id
    t_sw = table.tuya_switch_code
    t_url = table.relay_url
    t_id = table.id
    t_ch = table.relay_channel

    def _run_hw() -> Tuple[bool, str]:
        if has_local:
            ok, msg = _send_tuya_local_command(t_ip, t_dev, t_key, t_sw, turn_on)
            if not ok and has_cloud:
                return _send_tuya_command(cfg_snap, t_dev, t_sw, turn_on)
            return ok, msg
        if has_cloud:
            return _send_tuya_command(cfg_snap, t_dev, t_sw, turn_on)
        if t_url:
            try:
                payload = {"table_id": t_id, "channel": t_ch, "state": action}
                with httpx.Client(timeout=settings.relay_timeout_seconds) as client:
                    resp = client.post(t_url, json=payload)
                    if 200 <= resp.status_code < 300:
                        return True, f"Rele HTTP {resp.status_code}: chiroq {action}"
                    return False, f"Rele xatoligi HTTP {resp.status_code}"
            except Exception as exc:
                return False, f"Relega ulanib bo'lmadi: {str(exc)[:120]}"
        return True, f"Simulyatsiya rejimi: chiroq {action} (rele ulanmagan)"

    if trigger in ("session_start", "session_stop") and (has_local or has_cloud or table.relay_url):
        message = f"Chiroq {action} yuborildi"
        threading.Thread(target=_run_hw, daemon=True).start()
    else:
        success, message = _run_hw()

    table.light_on = turn_on
    log = RelayLog(
        club_id=table.club_id,
        table_id=table.id,
        action=action,
        trigger=trigger,
        success=success,
        message=message,
    )
    db.add(log)
    db.commit()
    db.refresh(log)
    return log


def run_anti_theft_heartbeat(db: Session, club_id: Optional[int] = None) -> list[dict]:
    """Check free tables; if any light is physically ON, force it OFF and alert owner."""
    q = db.query(BilliardTable).filter(BilliardTable.status == "free")
    if club_id is not None:
        q = q.filter(BilliardTable.club_id == club_id)
    free_tables = q.all()

    alerts_out = []
    cfg_cache: dict[int, Optional[TuyaConfig]] = {}
    for t in free_tables:
        if t.club_id not in cfg_cache:
            cfg_cache[t.club_id] = db.query(TuyaConfig).filter(TuyaConfig.club_id == t.club_id).first()
        cfg = cfg_cache[t.club_id]
        if cfg and not cfg.heartbeat_enabled:
            continue

        real_on = False
        if t.light_on:
            real_on = True
        elif t.tuya_device_id and cfg and cfg.is_enabled:
            st = get_tuya_device_switch_state(cfg, t.tuya_device_id, t.tuya_switch_code)
            if st is True:
                real_on = True

        if real_on:
            set_table_light(db, t, False, trigger="anti_theft_heartbeat")
            msg = f"🚨 Diqqat! {t.name} chirog'i dastursiz yoqildi va majburan o'chirildi!"
            alert = AntiTheftAlert(
                club_id=t.club_id,
                table_id=t.id,
                alert_type="unauthorized_light",
                message=msg,
            )
            db.add(alert)
            db.commit()
            send_club_telegram_alert(db, t.club_id, msg)
            alerts_out.append({"table_id": t.id, "table_name": t.name, "message": msg})

    return alerts_out
