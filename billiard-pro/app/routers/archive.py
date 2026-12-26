import csv
from datetime import datetime, timedelta
import io
import json
from typing import Optional
from fastapi import APIRouter, Depends, HTTPException
from fastapi.responses import StreamingResponse
from sqlalchemy.orm import Session, joinedload

from app.auth import require_admin, require_club_user
from app.database import get_db
from app.models import (
    AuditLog,
    CashShift,
    DebtTransaction,
    GameSession,
    SessionBarOrder,
    StandaloneBarSale,
    StockMovement,
    User,
)
from app.routers.shifts import build_shift_summaries_bulk
from app.services.billing import summarize_bar_orders

router = APIRouter(prefix="/api/archive", tags=["Arxiv"])


def _parse_date(val: Optional[str], end_of_day: bool = False) -> Optional[datetime]:
    if not val:
        return None
    try:
        dt = datetime.strptime(val.strip(), "%Y-%m-%d")
        return dt + timedelta(days=1) if end_of_day else dt
    except ValueError:
        raise HTTPException(status_code=400, detail="Sana formati YYYY-MM-DD bo'lishi kerak")


@router.get("/sessions")
def archive_sessions(
    date_from: Optional[str] = None,
    date_to: Optional[str] = None,
    table_id: Optional[int] = None,
    payment_method: Optional[str] = None,
    db: Session = Depends(get_db),
    current_user: User = Depends(require_club_user),
):
    cid = current_user.club_id
    query = (
        db.query(GameSession)
        .options(
            joinedload(GameSession.table),
            joinedload(GameSession.started_by),
            joinedload(GameSession.bar_orders).joinedload(SessionBarOrder.bar_item),
        )
        .filter(GameSession.club_id == cid)
    )
    if current_user.role == "cashier":
        query = query.filter(GameSession.status == "completed")
        # Cashier can ONLY see sessions from their current open shift
        open_shift = (
            db.query(CashShift)
            .filter(CashShift.club_id == cid, CashShift.status == "open")
            .first()
        )
        if not open_shift:
            return []
        query = query.filter(GameSession.shift_id == open_shift.id)
    else:
        query = query.filter(GameSession.status.in_(["completed", "cancelled"]))
        dt_from = _parse_date(date_from, end_of_day=False)
        dt_to = _parse_date(date_to, end_of_day=True)
        if dt_from:
            query = query.filter(GameSession.ended_at >= dt_from)
        if dt_to:
            query = query.filter(GameSession.ended_at < dt_to)

    if table_id:
        query = query.filter(GameSession.table_id == table_id)
    if payment_method:
        query = query.filter(GameSession.payment_method == payment_method)

    rows = query.order_by(GameSession.ended_at.desc()).limit(200).all()
    return [
        {
            "id": s.id,
            "table_name": s.table.name if s.table else "",
            "started_by": s.started_by.full_name if s.started_by else "",
            "started_at": s.started_at.isoformat(),
            "ended_at": s.ended_at.isoformat() if s.ended_at else None,
            "duration_minutes": max(0, int(((s.ended_at or s.started_at) - s.started_at).total_seconds() // 60)),
            "table_amount": s.table_amount,
            "bar_amount": s.bar_amount,
            "discount_amount": s.discount_amount,
            "bar_summary": ", ".join(
                f"{o.bar_item.name if o.bar_item else 'Tovar'} x{o.quantity}" for o in s.bar_orders
            ) or "—",
            "bar_items": summarize_bar_orders(s.bar_orders),
            "total_amount": s.total_amount,
            "payment_method": "cancelled" if s.status == "cancelled" else s.payment_method,
            "status": s.status,
            "losses": json.loads(s.losses_json or "[]"),
            "notes": s.notes,
        }
        for s in rows
    ]


@router.get("/bar-sales")
def archive_bar_sales(
    date_from: Optional[str] = None,
    date_to: Optional[str] = None,
    payment_method: Optional[str] = None,
    db: Session = Depends(get_db),
    current_user: User = Depends(require_club_user),
):
    cid = current_user.club_id
    query = db.query(StandaloneBarSale).filter(StandaloneBarSale.club_id == cid)

    if current_user.role == "cashier":
        open_shift = (
            db.query(CashShift)
            .filter(CashShift.club_id == cid, CashShift.status == "open")
            .first()
        )
        if not open_shift:
            return []
        query = query.filter(StandaloneBarSale.shift_id == open_shift.id)
    else:
        dt_from = _parse_date(date_from, end_of_day=False)
        dt_to = _parse_date(date_to, end_of_day=True)
        if dt_from:
            query = query.filter(StandaloneBarSale.created_at >= dt_from)
        if dt_to:
            query = query.filter(StandaloneBarSale.created_at < dt_to)

    if payment_method:
        query = query.filter(StandaloneBarSale.payment_method == payment_method)

    rows = query.order_by(StandaloneBarSale.id.desc()).limit(200).all()
    return [
        {
            "id": r.id,
            "items_summary": r.items_summary,
            "bar_items": json.loads(r.bar_items_json) if r.bar_items_json else [],
            "total_amount": r.total_amount,
            "payment_method": r.payment_method,
            "created_at": r.created_at.isoformat(),
        }
        for r in rows
    ]


@router.get("/debt-payments")
def archive_debt_payments(
    date_from: Optional[str] = None,
    date_to: Optional[str] = None,
    db: Session = Depends(get_db),
    current_user: User = Depends(require_club_user),
):
    cid = current_user.club_id
    query = (
        db.query(DebtTransaction)
        .options(joinedload(DebtTransaction.debtor))
        .filter(DebtTransaction.club_id == cid, DebtTransaction.tx_type == "payment")
    )
    if current_user.role == "cashier":
        open_shift = (
            db.query(CashShift)
            .filter(CashShift.club_id == cid, CashShift.status == "open")
            .first()
        )
        if not open_shift:
            return []
        query = query.filter(DebtTransaction.shift_id == open_shift.id)
    else:
        dt_from = _parse_date(date_from, end_of_day=False)
        dt_to = _parse_date(date_to, end_of_day=True)
        if dt_from:
            query = query.filter(DebtTransaction.created_at >= dt_from)
        if dt_to:
            query = query.filter(DebtTransaction.created_at < dt_to)

    rows = query.order_by(DebtTransaction.id.desc()).limit(200).all()
    return [
        {
            "id": t.id,
            "debtor_name": t.debtor.full_name if t.debtor else "",
            "phone": t.debtor.phone if t.debtor else "",
            "amount": t.amount,
            "payment_method": t.payment_method,
            "notes": t.notes,
            "created_at": t.created_at.isoformat(),
        }
        for t in rows
    ]


@router.get("/shifts")
def archive_shifts(
    date_from: Optional[str] = None,
    date_to: Optional[str] = None,
    db: Session = Depends(get_db),
    current_admin: User = Depends(require_admin),
):
    query = (
        db.query(CashShift)
        .options(joinedload(CashShift.opened_by), joinedload(CashShift.closed_by))
        .filter(CashShift.club_id == current_admin.club_id)
    )
    dt_from = _parse_date(date_from, end_of_day=False)
    dt_to = _parse_date(date_to, end_of_day=True)
    if dt_from:
        query = query.filter(CashShift.opened_at >= dt_from)
    if dt_to:
        query = query.filter(CashShift.opened_at < dt_to)

    shifts = query.order_by(CashShift.id.desc()).limit(100).all()
    return build_shift_summaries_bulk(db, shifts)


@router.get("/stock-movements")
def archive_stock_movements(
    date_from: Optional[str] = None,
    date_to: Optional[str] = None,
    db: Session = Depends(get_db),
    current_admin: User = Depends(require_admin),
):
    query = (
        db.query(StockMovement)
        .options(joinedload(StockMovement.bar_item), joinedload(StockMovement.recorded_by))
        .filter(StockMovement.club_id == current_admin.club_id)
    )
    dt_from = _parse_date(date_from, end_of_day=False)
    dt_to = _parse_date(date_to, end_of_day=True)
    if dt_from:
        query = query.filter(StockMovement.created_at >= dt_from)
    if dt_to:
        query = query.filter(StockMovement.created_at < dt_to)

    rows = query.order_by(StockMovement.id.desc()).limit(200).all()
    return [
        {
            "id": r.id,
            "item_name": r.bar_item.name if r.bar_item else "",
            "movement_type": r.movement_type,
            "quantity": r.quantity,
            "unit_cost": r.unit_cost,
            "notes": r.notes,
            "recorded_by": r.recorded_by.full_name if r.recorded_by else "",
            "created_at": r.created_at.isoformat(),
        }
        for r in rows
    ]


@router.get("/audit-logs")
def archive_audit_logs(
    date_from: Optional[str] = None,
    date_to: Optional[str] = None,
    db: Session = Depends(get_db),
    current_admin: User = Depends(require_admin),
):
    query = db.query(AuditLog).filter(AuditLog.club_id == current_admin.club_id)
    dt_from = _parse_date(date_from, end_of_day=False)
    dt_to = _parse_date(date_to, end_of_day=True)
    if dt_from:
        query = query.filter(AuditLog.created_at >= dt_from)
    if dt_to:
        query = query.filter(AuditLog.created_at < dt_to)

    rows = query.order_by(AuditLog.id.desc()).limit(300).all()
    return [
        {
            "id": r.id,
            "user_name": r.user_name,
            "user_role": r.user_role,
            "action": r.action,
            "details": r.details,
            "created_at": r.created_at.isoformat(),
        }
        for r in rows
    ]


@router.get("/export/csv")
def export_archive_csv(
    date_from: Optional[str] = None,
    date_to: Optional[str] = None,
    db: Session = Depends(get_db),
    current_admin: User = Depends(require_admin),
):
    query = (
        db.query(GameSession)
        .options(joinedload(GameSession.table), joinedload(GameSession.started_by))
        .filter(GameSession.club_id == current_admin.club_id, GameSession.status == "completed")
    )
    dt_from = _parse_date(date_from, end_of_day=False)
    dt_to = _parse_date(date_to, end_of_day=True)
    if dt_from:
        query = query.filter(GameSession.ended_at >= dt_from)
    if dt_to:
        query = query.filter(GameSession.ended_at < dt_to)

    rows = query.order_by(GameSession.ended_at.desc()).limit(2000).all()

    buf = io.StringIO()
    buf.write("\ufeff")  # UTF-8 BOM for Excel
    writer = csv.writer(buf)
    writer.writerow(["ID", "Stol", "Xodim", "Boshlangan", "Yopilgan", "Stol haqi", "Bar haqi", "Jami", "To'lov turi"])
    for s in rows:
        writer.writerow([
            s.id,
            s.table.name if s.table else "",
            s.started_by.full_name if s.started_by else "",
            s.started_at.strftime("%Y-%m-%d %H:%M"),
            s.ended_at.strftime("%Y-%m-%d %H:%M") if s.ended_at else "",
            s.table_amount,
            s.bar_amount,
            s.total_amount,
            s.payment_method or "",
        ])

    buf.seek(0)
    return StreamingResponse(
        iter([buf.getvalue()]),
        media_type="text/csv; charset=utf-8",
        headers={"Content-Disposition": "attachment; filename=billiard_arxiv.csv"},
    )
