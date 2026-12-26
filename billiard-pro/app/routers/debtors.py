from typing import Optional
import csv
import io
from fastapi import APIRouter, Depends, HTTPException
from fastapi.responses import StreamingResponse
from pydantic import BaseModel, Field
from sqlalchemy.orm import Session

from app.auth import require_club_user
from app.database import get_db
from app.models import CashShift, Debtor, DebtTransaction, User
from app.services.audit import log_action
from app.services.relay import send_club_telegram_alert

router = APIRouter(prefix="/api/debtors", tags=["Qarzdorlar"])


class DebtorCreate(BaseModel):
    full_name: str
    phone: str
    amount: float = Field(gt=0)
    notes: Optional[str] = None


class DebtPayRequest(BaseModel):
    amount: float = Field(gt=0)
    payment_method: str = "cash"  # cash | card | transfer
    notes: Optional[str] = None


@router.get("")
def list_debtors(
    q: Optional[str] = None,
    only_unpaid: bool = False,
    db: Session = Depends(get_db),
    current_user: User = Depends(require_club_user),
):
    query = db.query(Debtor).filter(Debtor.club_id == current_user.club_id)
    if only_unpaid:
        query = query.filter(Debtor.status == "unpaid", Debtor.total_debt > 0)
    if q:
        like = f"%{q}%"
        query = query.filter((Debtor.full_name.ilike(like)) | (Debtor.phone.ilike(like)))
    rows = query.order_by(Debtor.status.desc(), Debtor.total_debt.desc(), Debtor.id.desc()).limit(500).all()
    return [
        {
            "id": d.id,
            "full_name": d.full_name,
            "phone": d.phone,
            "total_debt": d.total_debt,
            "status": d.status,
            "notes": d.notes,
            "created_at": d.created_at.isoformat(),
        }
        for d in rows
    ]


@router.post("", status_code=201)
def create_debtor(
    data: DebtorCreate,
    db: Session = Depends(get_db),
    current_user: User = Depends(require_club_user),
):
    debtor = (
        db.query(Debtor)
        .filter(Debtor.club_id == current_user.club_id, Debtor.phone == data.phone.strip())
        .first()
    )
    if debtor:
        debtor.total_debt += data.amount
        debtor.status = "unpaid"
        if data.notes:
            debtor.notes = data.notes
    else:
        debtor = Debtor(
            club_id=current_user.club_id,
            full_name=data.full_name.strip(),
            phone=data.phone.strip(),
            total_debt=data.amount,
            status="unpaid",
            notes=data.notes,
            created_by_id=current_user.id,
        )
        db.add(debtor)
    db.flush()

    tx = DebtTransaction(
        club_id=current_user.club_id,
        debtor_id=debtor.id,
        amount=data.amount,
        tx_type="debt",
        recorded_by_id=current_user.id,
        notes=data.notes or "Qo'lda kiritilgan qarz",
    )
    db.add(tx)
    db.commit()
    db.refresh(debtor)
    log_action(db, current_user, "Qarz yozildi", f"{debtor.full_name} ({debtor.phone}) — {data.amount:,.0f} so'm")
    return {"id": debtor.id, "total_debt": debtor.total_debt}


@router.post("/{debtor_id}/pay")
def pay_debt(
    debtor_id: int,
    data: DebtPayRequest,
    db: Session = Depends(get_db),
    current_user: User = Depends(require_club_user),
):
    debtor = (
        db.query(Debtor)
        .filter(Debtor.id == debtor_id, Debtor.club_id == current_user.club_id)
        .first()
    )
    if not debtor:
        raise HTTPException(status_code=404, detail="Qarzdor topilmadi")
    if debtor.total_debt <= 0:
        raise HTTPException(status_code=400, detail="Bu qarzdorning qarzi allaqachon yopilgan")
    if data.payment_method not in ("cash", "card", "transfer"):
        raise HTTPException(status_code=400, detail="Noto'g'ri to'lov turi")

    open_shift = (
        db.query(CashShift)
        .filter(CashShift.club_id == current_user.club_id, CashShift.status == "open")
        .first()
    )
    if not open_shift:
        open_shift = CashShift(
            club_id=current_user.club_id,
            opened_by_id=current_user.id,
            opening_cash=0.0,
            status="open",
            notes="Avtomatik ochilgan smena",
        )
        db.add(open_shift)
        db.commit()
        db.refresh(open_shift)

    pay_amount = min(data.amount, debtor.total_debt)
    debtor.total_debt = max(0.0, debtor.total_debt - pay_amount)
    debtor.status = "paid" if debtor.total_debt == 0 else "unpaid"

    tx = DebtTransaction(
        club_id=current_user.club_id,
        debtor_id=debtor.id,
        shift_id=open_shift.id,
        amount=pay_amount,
        tx_type="payment",
        payment_method=data.payment_method,
        recorded_by_id=current_user.id,
        notes=data.notes or "Qarz to'lovi",
    )
    db.add(tx)
    db.commit()
    db.refresh(debtor)
    log_action(db, current_user, "Qarz to'landi", f"{debtor.full_name} — {pay_amount:,.0f} so'm ({data.payment_method})")
    return {"id": debtor.id, "paid": pay_amount, "remaining_debt": debtor.total_debt, "status": debtor.status}


@router.get("/export-csv")
def export_debtors_csv(
    db: Session = Depends(get_db),
    current_user: User = Depends(require_club_user),
):
    debtors = (
        db.query(Debtor)
        .filter(Debtor.club_id == current_user.club_id)
        .order_by(Debtor.total_debt.desc(), Debtor.id.desc())
        .all()
    )
    buf = io.StringIO()
    writer = csv.writer(buf)
    writer.writerow(["ID", "F.I.Sh.", "Telefon", "Qarz summasi (so'm)", "Holat", "Yaratilgan sana"])
    for d in debtors:
        writer.writerow([
            d.id,
            d.full_name,
            d.phone,
            int(d.total_debt),
            "Qarzdor" if d.total_debt > 0 else "Yopilgan",
            d.created_at.strftime("%Y-%m-%d %H:%M"),
        ])
    buf.seek(0)
    return StreamingResponse(
        iter(["\ufeff" + buf.getvalue()]),
        media_type="text/csv; charset=utf-8",
        headers={"Content-Disposition": 'attachment; filename="qarzdorlar.csv"'},
    )


@router.get("/{debtor_id}/transactions")
def list_debt_transactions(
    debtor_id: int,
    db: Session = Depends(get_db),
    current_user: User = Depends(require_club_user),
):
    txs = (
        db.query(DebtTransaction)
        .filter(DebtTransaction.debtor_id == debtor_id, DebtTransaction.club_id == current_user.club_id)
        .order_by(DebtTransaction.id.desc())
        .all()
    )
    return [
        {
            "id": t.id,
            "amount": t.amount,
            "tx_type": t.tx_type,
            "payment_method": t.payment_method,
            "notes": t.notes,
            "created_at": t.created_at.isoformat(),
        }
        for t in txs
    ]


@router.post("/send-telegram-summary")
def send_debtors_telegram_summary(
    db: Session = Depends(get_db),
    current_user: User = Depends(require_club_user),
):
    unpaid = (
        db.query(Debtor)
        .filter(Debtor.club_id == current_user.club_id, Debtor.total_debt > 0)
        .order_by(Debtor.total_debt.desc())
        .all()
    )
    total = sum(d.total_debt for d in unpaid)
    lines = [f"📋 QARZDORLAR HISOBOTI ({len(unpaid)} ta · Jami: {total:,.0f} so'm)"]
    for idx, d in enumerate(unpaid[:20], start=1):
        lines.append(f"{idx}. {d.full_name} ({d.phone}): {d.total_debt:,.0f} so'm")
    if len(unpaid) > 20:
        lines.append(f"... va yana {len(unpaid) - 20} ta qarzdor")
    send_club_telegram_alert(db, current_user.club_id, "\n".join(lines))
    return {"ok": True, "count": len(unpaid), "total": total}
