import base64
from datetime import datetime, timedelta
import hashlib
import hmac
from typing import Optional
from urllib.parse import urlencode
import uuid
import httpx
from fastapi import APIRouter, Depends, HTTPException, Request
from pydantic import BaseModel, Field
from sqlalchemy.orm import Session

from app.auth import require_admin_allow_expired, require_superadmin
from app.database import get_db
from app.models import BillingConfig, BilliardTable, Club, SaaSPayment, User

router = APIRouter(prefix="/api/billing", tags=["SaaS To'lovlar (Billing)"])


class InvoiceCreate(BaseModel):
    months: int = Field(default=1, ge=1, le=24)
    provider: str = "card_transfer"  # click | payme | card_transfer
    note: Optional[str] = None


class BillingConfigUpdate(BaseModel):
    card_number: str = ""
    card_holder: str = ""
    click_merchant_id: str = ""
    click_service_id: str = ""
    click_secret_key: str = ""
    payme_merchant_id: str = ""
    payme_key: str = ""
    tezcheck_token: str = ""
    tezcheck_cash_desk_code: str = ""
    tezcheck_webhook_secret: str = ""


def _get_or_create_cfg(db: Session) -> BillingConfig:
    cfg = db.query(BillingConfig).first()
    if not cfg:
        cfg = BillingConfig()
        db.add(cfg)
        db.commit()
        db.refresh(cfg)
    return cfg


def _calc_club_monthly_price(db: Session, club: Club) -> tuple[int, float]:
    t_cnt = db.query(BilliardTable).filter(BilliardTable.club_id == club.id).count()
    if club.plan:
        price = float(club.plan.monthly_price + (t_cnt * club.plan.price_per_table))
    else:
        price = float(t_cnt * 100000)
    return t_cnt, price


def _apply_payment_paid(db: Session, payment: SaaSPayment, ext_id: Optional[str] = None):
    if payment.status == "paid":
        return
    payment.status = "paid"
    payment.paid_at = datetime.now()
    if ext_id:
        payment.external_tx_id = ext_id
    club = db.query(Club).filter(Club.id == payment.club_id).first()
    if club:
        base = max(datetime.now(), club.subscription_until)
        club.subscription_until = base + timedelta(days=payment.days_added)
    db.commit()


@router.get("/my-status")
def get_my_billing_status(
    db: Session = Depends(get_db),
    current_admin: User = Depends(require_admin_allow_expired),
):
    club = db.query(Club).filter(Club.id == current_admin.club_id).first()
    if not club:
        raise HTTPException(status_code=404, detail="Klub topilmadi")
    t_cnt, monthly = _calc_club_monthly_price(db, club)
    days_left = max(0, (club.subscription_until - datetime.now()).days)
    cfg = _get_or_create_cfg(db)
    payments = (
        db.query(SaaSPayment)
        .filter(SaaSPayment.club_id == club.id)
        .order_by(SaaSPayment.id.desc())
        .limit(15)
        .all()
    )
    return {
        "club_code": club.club_code,
        "club_name": club.name,
        "plan_name": club.plan.name if club.plan else "Standart",
        "tables_count": t_cnt,
        "monthly_price": monthly,
        "subscription_until": club.subscription_until.isoformat(),
        "days_left": days_left,
        "expiring_soon": days_left <= 5,
        "card_number": cfg.card_number,
        "card_holder": cfg.card_holder,
        "click_enabled": bool(cfg.click_merchant_id and cfg.click_service_id),
        "payme_enabled": bool(cfg.payme_merchant_id),
        "tezcheck_enabled": bool(cfg.tezcheck_token and cfg.tezcheck_cash_desk_code),
        "payments": [
            {
                "id": p.id,
                "invoice_code": p.invoice_code,
                "amount": p.amount,
                "months": p.months,
                "days_added": p.days_added,
                "provider": p.provider,
                "status": p.status,
                "payment_url": p.payment_url,
                "created_at": p.created_at.isoformat(),
                "paid_at": p.paid_at.isoformat() if p.paid_at else None,
            }
            for p in payments
        ],
    }


@router.post("/create-invoice", status_code=201)
def create_invoice(
    data: InvoiceCreate,
    db: Session = Depends(get_db),
    current_admin: User = Depends(require_admin_allow_expired),
):
    club = db.query(Club).filter(Club.id == current_admin.club_id).first()
    if not club:
        raise HTTPException(status_code=404, detail="Klub topilmadi")
    pending_cnt = (
        db.query(SaaSPayment)
        .filter(SaaSPayment.club_id == club.id, SaaSPayment.status == "pending")
        .count()
    )
    if pending_cnt >= 5:
        raise HTTPException(
            status_code=400,
            detail="Kutilayotgan to'lov hisoblaringiz ko'p (maksimal 5 ta). Avval ularni yakunlang",
        )
    _, monthly = _calc_club_monthly_price(db, club)
    amount = round(monthly * data.months, 2)
    days_added = data.months * 30
    provider = data.provider if data.provider in ("tezcheck", "click", "payme", "card_transfer") else "card_transfer"
    inv_code = f"INV-{club.club_code}-{uuid.uuid4().hex[:6].upper()}"

    payment = SaaSPayment(
        club_id=club.id,
        invoice_code=inv_code,
        amount=amount,
        months=data.months,
        days_added=days_added,
        provider=provider,
        status="pending",
        note=data.note.strip() if data.note else None,
    )
    db.add(payment)
    db.commit()
    db.refresh(payment)

    cfg = _get_or_create_cfg(db)
    payment_url = None
    if provider == "click" and cfg.click_merchant_id and cfg.click_service_id:
        qs = urlencode(
            {
                "service_id": cfg.click_service_id,
                "merchant_id": cfg.click_merchant_id,
                "amount": int(amount),
                "transaction_param": inv_code,
            }
        )
        payment_url = f"https://my.click.uz/services/pay?{qs}"
    elif provider == "payme" and cfg.payme_merchant_id:
        raw = f"m={cfg.payme_merchant_id};ac.order_id={inv_code};a={int(amount * 100)}"
        b64 = base64.b64encode(raw.encode()).decode()
        payment_url = f"https://checkout.paycom.uz/{b64}"
    elif provider == "tezcheck" and cfg.tezcheck_token and cfg.tezcheck_cash_desk_code:
        try:
            resp = httpx.post(
                "https://api.tezcheck.uz/api/merchant/v1/bills",
                headers={
                    "Authorization": f"Bearer {cfg.tezcheck_token}",
                    "X-Cash-Desk-Code": cfg.tezcheck_cash_desk_code,
                    "Content-Type": "application/json",
                    "Accept": "application/json",
                    "Idempotency-Key": inv_code,
                },
                json={
                    "amount_minor": int(amount * 100),
                    "title": f"{club.name} (#{club.club_code}) - {data.months} oylik obuna",
                    "external_reference": inv_code,
                    "description": f"SAMR Biliard obuna to'lovi ({inv_code})",
                },
                timeout=10.0,
            )
            if resp.status_code in (200, 201):
                body = resp.json()
                data_obj = body.get("data") if isinstance(body.get("data"), dict) else body
                bill_obj = data_obj.get("bill") if isinstance(data_obj.get("bill"), dict) else data_obj
                payment_url = data_obj.get("payment_url") or bill_obj.get("payment_url") or data_obj.get("pay_url") or data_obj.get("url")
                ext_id = bill_obj.get("id") or data_obj.get("id") or data_obj.get("bill_id")
                if ext_id:
                    payment.external_tx_id = str(ext_id)
        except Exception:
            payment_url = None

    if payment_url:
        payment.payment_url = payment_url
    db.commit()

    return {
        "id": payment.id,
        "invoice_code": inv_code,
        "amount": amount,
        "days_added": days_added,
        "provider": provider,
        "status": payment.status,
        "payment_url": payment_url,
        "card_number": cfg.card_number,
        "card_holder": cfg.card_holder,
    }


@router.get("/payments")
def list_all_payments(
    db: Session = Depends(get_db),
    _: User = Depends(require_superadmin),
):
    rows = db.query(SaaSPayment).order_by(SaaSPayment.id.desc()).limit(100).all()
    total_paid = sum(r.amount for r in rows if r.status == "paid")
    pending_cnt = sum(1 for r in rows if r.status == "pending")
    return {
        "total_paid": total_paid,
        "pending_count": pending_cnt,
        "items": [
            {
                "id": r.id,
                "club_id": r.club_id,
                "club_code": r.club.club_code if r.club else "",
                "club_name": r.club.name if r.club else "",
                "invoice_code": r.invoice_code,
                "amount": r.amount,
                "months": r.months,
                "days_added": r.days_added,
                "provider": r.provider,
                "status": r.status,
                "note": r.note,
                "created_at": r.created_at.isoformat(),
                "paid_at": r.paid_at.isoformat() if r.paid_at else None,
            }
            for r in rows
        ],
    }


@router.post("/payments/{payment_id}/approve")
def approve_payment(
    payment_id: int,
    db: Session = Depends(get_db),
    _: User = Depends(require_superadmin),
):
    p = db.query(SaaSPayment).filter(SaaSPayment.id == payment_id).first()
    if not p:
        raise HTTPException(status_code=404, detail="To'lov topilmadi")
    if p.status == "paid":
        raise HTTPException(status_code=400, detail="Bu to'lov allaqachon tasdiqlangan")
    _apply_payment_paid(db, p)
    return {"ok": True}


@router.post("/payments/{payment_id}/reject")
def reject_payment(
    payment_id: int,
    db: Session = Depends(get_db),
    _: User = Depends(require_superadmin),
):
    p = db.query(SaaSPayment).filter(SaaSPayment.id == payment_id).first()
    if not p:
        raise HTTPException(status_code=404, detail="To'lov topilmadi")
    if p.status != "pending":
        raise HTTPException(status_code=400, detail="Faqat kutilayotgan to'lovni rad etish mumkin")
    p.status = "rejected"
    db.commit()
    return {"ok": True}


@router.get("/config")
def get_billing_config(
    db: Session = Depends(get_db),
    _: User = Depends(require_superadmin),
):
    cfg = _get_or_create_cfg(db)
    return {
        "card_number": cfg.card_number,
        "card_holder": cfg.card_holder,
        "click_merchant_id": cfg.click_merchant_id,
        "click_service_id": cfg.click_service_id,
        "has_click_secret": bool(cfg.click_secret_key),
        "payme_merchant_id": cfg.payme_merchant_id,
        "has_payme_key": bool(cfg.payme_key),
        "tezcheck_cash_desk_code": cfg.tezcheck_cash_desk_code,
        "has_tezcheck_token": bool(cfg.tezcheck_token),
        "has_tezcheck_webhook_secret": bool(cfg.tezcheck_webhook_secret),
    }


@router.put("/config")
def update_billing_config(
    data: BillingConfigUpdate,
    db: Session = Depends(get_db),
    _: User = Depends(require_superadmin),
):
    cfg = _get_or_create_cfg(db)
    cfg.card_number = data.card_number.strip()
    cfg.card_holder = data.card_holder.strip()
    cfg.click_merchant_id = data.click_merchant_id.strip()
    cfg.click_service_id = data.click_service_id.strip()
    if data.click_secret_key.strip():
        cfg.click_secret_key = data.click_secret_key.strip()
    cfg.payme_merchant_id = data.payme_merchant_id.strip()
    if data.payme_key.strip():
        cfg.payme_key = data.payme_key.strip()
    cfg.tezcheck_cash_desk_code = data.tezcheck_cash_desk_code.strip()
    if data.tezcheck_token.strip():
        cfg.tezcheck_token = data.tezcheck_token.strip()
    if data.tezcheck_webhook_secret.strip():
        cfg.tezcheck_webhook_secret = data.tezcheck_webhook_secret.strip()
    cfg.updated_at = datetime.now()
    db.commit()
    return {"ok": True}


@router.post("/webhook/tezcheck")
async def tezcheck_webhook(request: Request, db: Session = Depends(get_db)):
    cfg = _get_or_create_cfg(db)
    if not cfg.tezcheck_webhook_secret:
        raise HTTPException(status_code=403, detail="Tezcheck webhook secret sozlanmagan")
    hdr_secret = request.headers.get("X-Webhook-Secret") or request.headers.get("Authorization", "").replace("Bearer ", "")
    if not hdr_secret or not hmac.compare_digest(hdr_secret.strip(), cfg.tezcheck_webhook_secret):
        raise HTTPException(status_code=403, detail="Invalid Tezcheck webhook secret")

    payload = await request.json()
    data_obj = payload.get("data") if isinstance(payload.get("data"), dict) else payload
    bill_obj = data_obj.get("bill") if isinstance(data_obj.get("bill"), dict) else data_obj
    inv_code = str(
        bill_obj.get("external_reference")
        or data_obj.get("external_reference")
        or data_obj.get("order_id")
        or data_obj.get("merchant_order_id")
        or data_obj.get("invoice_code")
        or ""
    ).strip()
    status_val = str(
        bill_obj.get("state")
        or data_obj.get("status")
        or payload.get("event")
        or ""
    ).lower()
    ext_id = str(bill_obj.get("id") or data_obj.get("id") or data_obj.get("bill_id") or data_obj.get("transaction_id") or "").strip()

    payment = None
    if inv_code:
        payment = db.query(SaaSPayment).filter(SaaSPayment.invoice_code == inv_code).first()
    if not payment and ext_id:
        payment = db.query(SaaSPayment).filter(SaaSPayment.external_tx_id == ext_id).first()
    if not payment:
        if not inv_code and not ext_id:
            raise HTTPException(status_code=400, detail="order_id missing")
        raise HTTPException(status_code=404, detail="Invoice not found")

    raw_amt = bill_obj.get("amount_minor") if bill_obj.get("amount_minor") is not None else data_obj.get("amount")
    if raw_amt is not None and float(raw_amt) < float(payment.amount):
        raise HTTPException(status_code=400, detail="To'lov summasi mos emas")

    if status_val in ("paid", "success", "completed", "succeeded", "bill.paid", "payment.succeeded"):
        _apply_payment_paid(db, payment, ext_id=ext_id or None)

    return {"ok": True, "invoice_code": payment.invoice_code, "status": payment.status}


@router.post("/webhook/click")
async def click_webhook(request: Request, db: Session = Depends(get_db)):
    form = await request.form()
    cfg = _get_or_create_cfg(db)
    click_trans_id = str(form.get("click_trans_id", ""))
    service_id = str(form.get("service_id", ""))
    merchant_trans_id = str(form.get("merchant_trans_id", ""))
    amount = str(form.get("amount", "0"))
    action = str(form.get("action", "0"))
    sign_time = str(form.get("sign_time", ""))
    sign_string = str(form.get("sign_string", ""))
    merchant_prepare_id = str(form.get("merchant_prepare_id", ""))

    raw = f"{click_trans_id}{service_id}{cfg.click_secret_key}{merchant_trans_id}"
    if action == "1":
        raw += merchant_prepare_id
    raw += f"{amount}{action}{sign_time}"
    expected_sign = hashlib.md5(raw.encode()).hexdigest()

    if not cfg.click_secret_key or (cfg.click_service_id and service_id != cfg.click_service_id) or not hmac.compare_digest(sign_string, expected_sign):
        return {"error": -1, "error_note": "SIGN CHECK FAILED"}

    payment = db.query(SaaSPayment).filter(SaaSPayment.invoice_code == merchant_trans_id).with_for_update().first()
    if not payment:
        return {"error": -5, "error_note": "Order not found"}
    if payment.status == "paid":
        return {"error": -4, "error_note": "Already paid"}
    try:
        paid_amount = float(amount)
    except (ValueError, TypeError):
        return {"error": -2, "error_note": "Incorrect parameter amount"}
    if paid_amount < float(payment.amount):
        return {"error": -2, "error_note": "Incorrect parameter amount"}

    if action == "1":
        _apply_payment_paid(db, payment, ext_id=click_trans_id)

    return {
        "click_trans_id": click_trans_id,
        "merchant_trans_id": merchant_trans_id,
        "merchant_prepare_id": payment.id,
        "error": 0,
        "error_note": "Success",
    }
