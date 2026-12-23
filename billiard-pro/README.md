# BilliardPro — Multi-Tenant SaaS Biliardxona Tizimi

5 xonali Klub ID orqali ishlaydigan biliardxonalarni avtomatlashtirish va kassa (POS) tizimi.

## Kirish ma'lumotlari (Demo)
- **Demo Klub ID:** `10001` (`admin / admin123` yoki `kassir / kassir123`)
- **SuperAdmin ID:** `00000` (`superadmin / super123`)

## Lokal ishga tushirish
```powershell
cd C:\Users\ASUS\.gemini\antigravity\scratch\billiard-pro
.\venv\Scripts\python -m uvicorn app.main:app --host 0.0.0.0 --port 8000
```

## Internetga (Bulutga) chiqarish — PostgreSQL bilan

### 1-usul: Render.com / Railway.app + Supabase (PostgreSQL)
1. **Supabase.com** (yoki **Neon.tech**) da yangi PostgreSQL bazasini oching va `DATABASE_URL` havolasini nusxalang.
2. Loyihani GitHub'ga yuklang va **Render.com** (yoki **Railway.app**) ga ulang.
3. Serverning **Environment Variables** bo'limiga qo'shing:
   - `DATABASE_URL` = Supabase/Railway PostgreSQL manzili
   - `SECRET_KEY` = istalgan uzun maxfiy matn
4. Dastur ishga tushishi bilan barcha jadvallar va boshlang'ich `00000` (SuperAdmin) + `10001` (Demo Klub) avtomatik yaratiladi!

### 2-usul: Shaxsiy VPS (Docker Compose bilan 1 buyruqda)
```bash
docker compose up -d --build
```
