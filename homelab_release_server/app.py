import hashlib
import json
import os
from datetime import datetime, timezone
from pathlib import Path

from fastapi import FastAPI, File, Form, Header, HTTPException, UploadFile
from fastapi.responses import FileResponse, HTMLResponse

BASE_DIR = Path(__file__).resolve().parent
DATA_DIR = Path(os.getenv("DATA_DIR", str(BASE_DIR / "data")))
FILES_DIR = DATA_DIR / "files"
META_FILE = DATA_DIR / "releases.json"
ADMIN_PASSWORD = os.getenv("ADMIN_PASSWORD", "@Samar18")

FILES_DIR.mkdir(parents=True, exist_ok=True)

app = FastAPI(title="SAMR Biliard — Yangilanishlar Serveri")


def _load_meta() -> list[dict]:
    if not META_FILE.exists():
        return []
    try:
        return json.loads(META_FILE.read_text(encoding="utf-8"))
    except Exception:
        return []


def _save_meta(items: list[dict]) -> None:
    META_FILE.parent.mkdir(parents=True, exist_ok=True)
    META_FILE.write_text(json.dumps(items, ensure_ascii=False, indent=2), encoding="utf-8")


@app.get("/api/releases")
def list_releases():
    return _load_meta()


@app.get("/files/{filename}")
def download_file(filename: str):
    safe_name = Path(filename).name
    path = FILES_DIR / safe_name
    if not path.is_file():
        raise HTTPException(status_code=404, detail="Fayl topilmadi")
    return FileResponse(str(path), filename=safe_name)


@app.post("/api/upload")
async def upload_release(
    file: UploadFile = File(...),
    version: str = Form(...),
    notes: str = Form(""),
    x_admin_password: str = Header(""),
):
    if x_admin_password != ADMIN_PASSWORD:
        raise HTTPException(status_code=401, detail="Parol noto'g'ri")

    orig = (file.filename or "billiard_cashier.zip").lower()
    if not (orig.endswith(".zip") or orig.endswith(".exe") or orig.endswith(".apk")):
        raise HTTPException(status_code=400, detail="Faqat .zip, .exe yoki .apk fayl yuklang")
    ext = ".apk" if orig.endswith(".apk") else (".exe" if orig.endswith(".exe") else ".zip")
    ver = version.strip()
    safe_ver = "".join(c for c in ver if c.isalnum() or c in "._-") or "latest"
    filename = f"billiard_cashier_{safe_ver}{ext}"
    dest = FILES_DIR / filename

    h = hashlib.sha256()
    size = 0
    with open(dest, "wb") as out:
        while True:
            chunk = await file.read(1024 * 1024)
            if not chunk:
                break
            h.update(chunk)
            out.write(chunk)
            size += len(chunk)

    items = [r for r in _load_meta() if r.get("version") != ver]
    entry = {
        "version": ver,
        "notes": notes.strip(),
        "filename": filename,
        "download_path": f"/files/{filename}",
        "size_mb": round(size / (1024 * 1024), 2),
        "sha256": h.hexdigest(),
        "created_at": datetime.now(timezone.utc).isoformat(),
    }
    items.insert(0, entry)
    _save_meta(items)
    return entry


@app.delete("/api/releases/{version}")
def delete_release(version: str, x_admin_password: str = Header("")):
    if x_admin_password != ADMIN_PASSWORD:
        raise HTTPException(status_code=401, detail="Parol noto'g'ri")
    items = _load_meta()
    kept = []
    for r in items:
        if r.get("version") == version:
            f = FILES_DIR / Path(r.get("filename", "")).name
            if f.is_file():
                f.unlink()
        else:
            kept.append(r)
    _save_meta(kept)
    return {"ok": True}


@app.get("/", response_class=HTMLResponse)
def index_page():
    return """<!DOCTYPE html>
<html lang="uz">
<head>
  <meta charset="UTF-8" />
  <meta name="viewport" content="width=device-width, initial-scale=1.0" />
  <title>SAMR Biliard — Yuklab olish markazi</title>
  <style>
    :root { --bg:#070b09; --card:#0f1814; --border:#1d2c25; --green:#22c55e; --text:#eaf3ee; --muted:#86a094; }
    * { box-sizing:border-box; margin:0; padding:0; font-family:Inter,system-ui,sans-serif; }
    body { background:var(--bg); color:var(--text); min-height:100vh; padding:32px 18px; }
    .wrap { max-width:920px; margin:0 auto; }
    .top { display:flex; justify-content:space-between; align-items:center; flex-wrap:wrap; gap:12px; margin-bottom:24px; }
    h1 { font-size:24px; }
    .sub { color:var(--muted); font-size:13px; margin-top:4px; }
    .card { background:var(--card); border:1px solid var(--border); border-radius:14px; padding:20px; margin-bottom:16px; }
    .btn { background:var(--green); color:#04120a; border:none; border-radius:9px; padding:10px 16px; font-weight:700; cursor:pointer; text-decoration:none; display:inline-block; font-size:13px; }
    .btn-out { background:transparent; color:var(--text); border:1px solid var(--border); }
    .btn-red { background:rgba(239,68,68,.15); color:#ef4444; border:1px solid rgba(239,68,68,.35); }
    .row { display:flex; justify-content:space-between; align-items:center; gap:14px; flex-wrap:wrap; }
    .badge { background:rgba(34,197,94,.15); color:var(--green); border:1px solid rgba(34,197,94,.4); padding:3px 10px; border-radius:20px; font-size:12px; font-weight:700; }
    input, textarea { width:100%; background:#09100d; border:1px solid var(--border); color:var(--text); padding:10px; border-radius:8px; margin-top:6px; margin-bottom:12px; font-size:13px; }
    label { font-size:12px; color:var(--muted); }
    .hidden { display:none; }
    code { background:#09100d; padding:3px 7px; border-radius:6px; font-size:11.5px; color:var(--muted); word-break:break-all; }
  </style>
</head>
<body>
<div class="wrap">
  <div class="top">
    <div>
      <h1>🎱 SAMR Biliard — Dastur Versiyalari</h1>
      <div class="sub">Eng so'nggi va oldingi versiyalarni to'g'ridan-to'g'ri serverdan yuklab oling</div>
    </div>
  </div>

  <div id="releases-list">Yuklanmoqda...</div>
</div>

<script>
async function loadReleases() {
  const res = await fetch('/api/releases');
  const list = await res.json();
  const box = document.getElementById('releases-list');
  if (!list.length) {
    box.innerHTML = '<div class="card" style="color:var(--muted);text-align:center;">Hozircha versiyalar yuklanmagan</div>';
    return;
  }
  box.innerHTML = list.map((r, i) => {
    return `
      <div class="card">
        <div class="row">
          <div>
            <div style="display:flex;align-items:center;gap:10px;">
              <strong style="font-size:18px;">v${r.version}</strong>
              ${i === 0 ? '<span class="badge">Eng so\\'nggi</span>' : ''}
              <span style="color:var(--muted);font-size:12px;">${r.size_mb} MB · ${(r.created_at || '').slice(0,10)}</span>
            </div>
            <div style="color:var(--muted);font-size:13px;margin:8px 0;">${r.notes || 'Izoh yo\\'q'}</div>
          </div>
          <div style="display:flex;gap:8px;align-items:center;">
            <a class="btn" href="${r.download_path}">⬇ Yuklab olish</a>
          </div>
        </div>
      </div>
    `;
  }).join('');
}
loadReleases();
</script>
</body>
</html>"""
