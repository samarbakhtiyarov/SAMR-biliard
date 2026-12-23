"""
KlubPos Biliard — Shaxsiy kompyuterga avtomatik zaxira nusxa tortuvchi skript.
Serverdagi ma'lumotlarni X-Backup-Key orqali lokal `backups/` papkasiga saqlaydi.

Ishga tushirish:
    python sync_backup.py --url https://sizning-domeningiz.uz --key <BACKUP_SYNC_KEY>
"""
import argparse
from datetime import datetime
import json
from pathlib import Path
import httpx


def main():
    parser = argparse.ArgumentParser(description="KlubPos Biliard off-site backup sync")
    parser.add_argument("--url", default="http://localhost:8000", help="Server manzili")
    parser.add_argument("--key", required=True, help="SuperAdmin panelidagi Backup Sync Key")
    parser.add_argument("--out", default="backups", help="Saqlanadigan papka")
    args = parser.parse_args()

    url = args.url.rstrip("/") + "/api/clubs/backup-sync"
    resp = httpx.get(url, headers={"X-Backup-Key": args.key}, timeout=20.0)
    resp.raise_for_status()

    out_dir = Path(args.out)
    out_dir.mkdir(parents=True, exist_ok=True)
    ts = datetime.now().strftime("%Y%m%d_%H%M%S")
    target = out_dir / f"billiard_pro_sync_{ts}.json"
    target.write_text(json.dumps(resp.json(), ensure_ascii=False, indent=2), encoding="utf-8")
    print(f"OK: Zaxira saqlandi -> {target.resolve()}")


if __name__ == "__main__":
    main()
