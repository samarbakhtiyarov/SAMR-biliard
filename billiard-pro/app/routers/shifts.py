from datetime import datetime, timedelta
from fastapi import APIRouter, Depends, HTTPException
from pydantic import BaseModel, Field
from sqlalchemy import func
from sqlalchemy.orm import Session, joinedload

from app.auth import require_admin, require_club_user
from app.config import uz_now
from app.database import get_db
from app.models import (
    AntiTheftAlert,
    AuditLog,
    BackupConfig,
    BarItem,
    CashExpense,
    CashShift,
    Club,
    DebtTransaction,
    GameSession,
    SessionBarOrder,
    StandaloneBarSale,
    User,
)
from app.schemas import ShiftCloseRequest, ShiftOpenRequest
from app.services.audit import log_action
from app.services.relay import send_club_telegram_alert

router = APIRouter(prefix="/api/shifts", tags=["Kassa va Hisobotlar"])


def utcnow():
    return uz_now()


class ExpenseCreate(BaseModel):
    amount: float = Field(gt=0)
    reason: str = Field(min_length=2, max_length=255)


def build_shift_summary(db: Session, shift: CashShift) -> dict:
    sessions = (
        db.query(GameSession)
        .filter(GameSession.shift_id == shift.id, GameSession.status == "completed")
        .all()
    )
    bar_sales = (
        db.query(StandaloneBarSale)
        .filter(StandaloneBarSale.shift_id == shift.id)
        .all()
    )
    debt_payments = (
        db.query(DebtTransaction)
        .filter(DebtTransaction.shift_id == shift.id, DebtTransaction.tx_type == "payment")
        .all()
    )
    debt_cash = sum(d.amount for d in debt_payments if d.payment_method == "cash")
    debt_card = sum(d.amount for d in debt_payments if d.payment_method in ("card", "transfer"))
    debt_repaid = sum(d.amount for d in debt_payments)

    expenses = (
        db.query(CashExpense)
        .filter(CashExpense.shift_id == shift.id)
        .order_by(CashExpense.id.desc())
        .all()
    )
    expenses_total = sum(e.amount for e in expenses)

    table_rev = sum(s.table_amount for s in sessions)
    bar_rev = sum(s.bar_amount for s in sessions) + sum(b.total_amount for b in bar_sales)
    discounts = sum(s.discount_amount for s in sessions)
    total_rev = sum(s.total_amount for s in sessions) + sum(b.total_amount for b in bar_sales) + debt_repaid
    cash_total = sum(s.paid_cash for s in sessions) + sum(b.paid_cash for b in bar_sales) + debt_cash
    card_total = sum(s.paid_card for s in sessions) + sum(b.paid_card for b in bar_sales) + debt_card

    return {
        "id": shift.id,
        "status": shift.status,
        "opened_at": shift.opened_at.isoformat(),
        "closed_at": shift.closed_at.isoformat() if shift.closed_at else None,
        "opened_by": shift.opened_by.full_name if shift.opened_by else "",
        "closed_by": shift.closed_by.full_name if shift.closed_by else None,
        "opening_cash": shift.opening_cash,
        "closing_cash": shift.closing_cash,
        "expenses_total": expenses_total,
        "expenses": [
            {
                "id": e.id,
                "amount": e.amount,
                "reason": e.reason,
                "recorded_by": e.recorded_by.full_name if e.recorded_by else "",
                "created_at": e.created_at.isoformat(),
            }
            for e in expenses
        ],
        "expected_cash": shift.opening_cash + cash_total - expenses_total,
        "cash_difference": (shift.closing_cash - (shift.opening_cash + cash_total - expenses_total)) if shift.closing_cash is not None else None,
        "sessions_count": len(sessions),
        "table_revenue": table_rev,
        "bar_revenue": bar_rev,
        "discounts": discounts,
        "total_revenue": total_rev,
        "cash_total": cash_total,
        "card_total": card_total,
        "notes": shift.notes,
    }


@router.get("/current")
def get_current_shift(
    db: Session = Depends(get_db),
    current_user: User = Depends(require_club_user),
):
    shift = (
        db.query(CashShift)
        .options(joinedload(CashShift.opened_by), joinedload(CashShift.closed_by))
        .filter(CashShift.club_id == current_user.club_id, CashShift.status == "open")
        .first()
    )
    if not shift:
        return {"shift": None}
    return {"shift": build_shift_summary(db, shift)}


@router.post("/open", status_code=201)
def open_shift(
    data: ShiftOpenRequest,
    db: Session = Depends(get_db),
    current_user: User = Depends(require_club_user),
):
    existing = (
        db.query(CashShift)
        .filter(CashShift.club_id == current_user.club_id, CashShift.status == "open")
        .first()
    )
    if existing:
        raise HTTPException(status_code=400, detail="Ochiq kassa smenasi allaqachon mavjud")
    shift = CashShift(
        club_id=current_user.club_id,
        opened_by_id=current_user.id,
        opening_cash=data.opening_cash,
        status="open",
        notes=data.notes,
    )
    db.add(shift)
    db.commit()
    db.refresh(shift)
    log_action(db, current_user, "Smena ochildi", f"Boshlang'ich naqd: {data.opening_cash:,.0f} so'm")
    return {"id": shift.id}


def _send_shift_telegram_report(db: Session, club_id: int, summary: dict, shift_id: int) -> None:
    """Send closed shift Z-report to club owner's Telegram (and/or global BackupConfig)."""
    club = db.query(Club).filter(Club.id == club_id).first()
    club_label = f"{club.name} (#{club.club_code})" if club else f"Klub #{club_id}"
    cancelled_cnt = (
        db.query(GameSession)
        .filter(GameSession.shift_id == shift_id, GameSession.status == "cancelled")
        .count()
    )
    debt_amt = (
        db.query(func.coalesce(func.sum(GameSession.total_amount), 0.0))
        .filter(GameSession.shift_id == shift_id, GameSession.status == "completed", GameSession.payment_method == "debt")
        .scalar()
    ) or 0.0
    diff = summary.get("cash_difference")
    diff_line = f"{diff:+,.0f} so'm" if diff is not None else "0 so'm"
    text = (
        f"📊 Z-HISOBOT (Smena yopildi) — {club_label}\n"
        f"👤 Kassir: {summary.get('closed_by') or '—'}\n"
        f"🎱 O'yinlar: {summary.get('sessions_count', 0)} ta | ❌ Bekor qilindi: {cancelled_cnt} ta\n"
        f"🟢 Stol tushumi: {summary.get('table_revenue', 0):,.0f} so'm\n"
        f"🥤 Bar tushumi: {summary.get('bar_revenue', 0):,.0f} so'm\n"
        f"🏷 Chegirmalar: {summary.get('discounts', 0):,.0f} so'm\n"
        f"💰 Jami tushum: {summary.get('total_revenue', 0):,.0f} so'm\n"
        f"💵 Naqd: {summary.get('cash_total', 0):,.0f} | 💳 Karta: {summary.get('card_total', 0):,.0f} | 📒 Nasiya: {float(debt_amt):,.0f}\n"
        f"📤 Xarajatlar: {summary.get('expenses_total', 0):,.0f} so'm\n"
        f"🧾 Kutilgan kassa: {summary.get('expected_cash', 0):,.0f} so'm\n"
        f"🏦 Topshirildi: {(summary.get('closing_cash') or 0):,.0f} so'm (Farq: {diff_line})"
    )
    send_club_telegram_alert(db, club_id, text)


@router.post("/close")
def close_shift(
    data: ShiftCloseRequest,
    db: Session = Depends(get_db),
    current_user: User = Depends(require_club_user),
):
    shift = (
        db.query(CashShift)
        .filter(CashShift.club_id == current_user.club_id, CashShift.status == "open")
        .with_for_update()
        .first()
    )
    if not shift:
        raise HTTPException(status_code=400, detail="Ochiq smena topilmadi")
    active_games = (
        db.query(GameSession)
        .filter(GameSession.club_id == current_user.club_id, GameSession.status == "active")
        .count()
    )
    if active_games > 0:
        raise HTTPException(status_code=400, detail=f"Smenani yopishdan oldin {active_games} ta faol o'yinni yakunlang")

    shift.status = "closed"
    shift.closed_at = utcnow()
    shift.closed_by_id = current_user.id
    shift.closing_cash = data.closing_cash
    if data.notes:
        shift.notes = data.notes
    db.commit()
    db.refresh(shift)
    summary = build_shift_summary(db, shift)
    log_action(db, current_user, "Smena yopildi", f"Jami: {summary['total_revenue']:,.0f} so'm, Kassa: {data.closing_cash:,.0f} so'm")
    _send_shift_telegram_report(db, current_user.club_id, summary, shift.id)
    return summary


def build_shift_summaries_bulk(db: Session, shifts: list[CashShift]) -> list[dict]:
    """Build shift summaries for many shifts in 4 bulk SQL queries instead of N*4."""
    if not shifts:
        return []
    shift_ids = [s.id for s in shifts]

    sess_rows = (
        db.query(
            GameSession.shift_id,
            func.count(GameSession.id),
            func.coalesce(func.sum(GameSession.table_amount), 0.0),
            func.coalesce(func.sum(GameSession.bar_amount), 0.0),
            func.coalesce(func.sum(GameSession.discount_amount), 0.0),
            func.coalesce(func.sum(GameSession.total_amount), 0.0),
            func.coalesce(func.sum(GameSession.paid_cash), 0.0),
            func.coalesce(func.sum(GameSession.paid_card), 0.0),
        )
        .filter(GameSession.shift_id.in_(shift_ids), GameSession.status == "completed")
        .group_by(GameSession.shift_id)
        .all()
    )
    sess_map = {r[0]: r for r in sess_rows}

    bar_rows = (
        db.query(
            StandaloneBarSale.shift_id,
            func.coalesce(func.sum(StandaloneBarSale.total_amount), 0.0),
            func.coalesce(func.sum(StandaloneBarSale.paid_cash), 0.0),
            func.coalesce(func.sum(StandaloneBarSale.paid_card), 0.0),
        )
        .filter(StandaloneBarSale.shift_id.in_(shift_ids))
        .group_by(StandaloneBarSale.shift_id)
        .all()
    )
    bar_map = {r[0]: r for r in bar_rows}

    debt_rows = (
        db.query(
            DebtTransaction.shift_id,
            DebtTransaction.payment_method,
            func.coalesce(func.sum(DebtTransaction.amount), 0.0),
        )
        .filter(DebtTransaction.shift_id.in_(shift_ids), DebtTransaction.tx_type == "payment")
        .group_by(DebtTransaction.shift_id, DebtTransaction.payment_method)
        .all()
    )
    debt_map: dict[int, dict[str, float]] = {}
    for sid, pm, amt in debt_rows:
        d = debt_map.setdefault(sid, {"cash": 0.0, "card": 0.0, "total": 0.0})
        val = float(amt or 0.0)
        d["total"] += val
        if pm == "cash":
            d["cash"] += val
        elif pm in ("card", "transfer"):
            d["card"] += val

    exp_rows = (
        db.query(
            CashExpense.shift_id,
            func.coalesce(func.sum(CashExpense.amount), 0.0),
        )
        .filter(CashExpense.shift_id.in_(shift_ids))
        .group_by(CashExpense.shift_id)
        .all()
    )
    exp_map = {r[0]: float(r[1] or 0.0) for r in exp_rows}

    out = []
    for s in shifts:
        sr = sess_map.get(s.id)
        br = bar_map.get(s.id)
        dm = debt_map.get(s.id, {"cash": 0.0, "card": 0.0, "total": 0.0})
        expenses_total = exp_map.get(s.id, 0.0)

        sessions_count = int(sr[1]) if sr else 0
        table_rev = float(sr[2]) if sr else 0.0
        sess_bar = float(sr[3]) if sr else 0.0
        discounts = float(sr[4]) if sr else 0.0
        sess_total = float(sr[5]) if sr else 0.0
        sess_cash = float(sr[6]) if sr else 0.0
        sess_card = float(sr[7]) if sr else 0.0

        bar_total = float(br[1]) if br else 0.0
        bar_cash = float(br[2]) if br else 0.0
        bar_card = float(br[3]) if br else 0.0

        cash_total = sess_cash + bar_cash + dm["cash"]
        card_total = sess_card + bar_card + dm["card"]
        expected_cash = s.opening_cash + cash_total - expenses_total
        out.append({
            "id": s.id,
            "status": s.status,
            "opened_at": s.opened_at.isoformat(),
            "closed_at": s.closed_at.isoformat() if s.closed_at else None,
            "opened_by": s.opened_by.full_name if s.opened_by else "",
            "closed_by": s.closed_by.full_name if s.closed_by else None,
            "opening_cash": s.opening_cash,
            "closing_cash": s.closing_cash,
            "expenses_total": expenses_total,
            "expenses": [],
            "expected_cash": expected_cash,
            "cash_difference": (s.closing_cash - expected_cash) if s.closing_cash is not None else None,
            "sessions_count": sessions_count,
            "table_revenue": table_rev,
            "bar_revenue": sess_bar + bar_total,
            "discounts": discounts,
            "total_revenue": sess_total + bar_total + dm["total"],
            "cash_total": cash_total,
            "card_total": card_total,
            "notes": s.notes,
        })
    return out


@router.get("/history")
def shift_history(
    db: Session = Depends(get_db),
    current_admin: User = Depends(require_admin),
):
    shifts = (
        db.query(CashShift)
        .options(joinedload(CashShift.opened_by), joinedload(CashShift.closed_by))
        .filter(CashShift.club_id == current_admin.club_id)
        .order_by(CashShift.id.desc())
        .limit(30)
        .all()
    )
    return build_shift_summaries_bulk(db, shifts)


@router.get("/analytics")
def revenue_analytics(
    db: Session = Depends(get_db),
    current_admin: User = Depends(require_admin),
):
    cid = current_admin.club_id
    now = utcnow()
    today_start = now.replace(hour=0, minute=0, second=0, microsecond=0)
    month_start = now.replace(day=1, hour=0, minute=0, second=0, microsecond=0)

    def agg_since(since_dt: datetime) -> dict:
        rows = (
            db.query(
                func.count(GameSession.id),
                func.coalesce(func.sum(GameSession.table_amount), 0.0),
                func.coalesce(func.sum(GameSession.bar_amount), 0.0),
                func.coalesce(func.sum(GameSession.total_amount), 0.0),
            )
            .filter(
                GameSession.club_id == cid,
                GameSession.status == "completed",
                GameSession.ended_at >= since_dt,
            )
            .one()
        )
        bar_extra = (
            db.query(func.coalesce(func.sum(StandaloneBarSale.total_amount), 0.0))
            .filter(StandaloneBarSale.club_id == cid, StandaloneBarSale.created_at >= since_dt)
            .scalar()
        ) or 0.0
        # P&L: Bar COGS (cost_price * qty) + Cash Expenses -> Net Profit
        sess_cogs = (
            db.query(func.coalesce(func.sum(SessionBarOrder.quantity * BarItem.cost_price), 0.0))
            .join(GameSession, SessionBarOrder.session_id == GameSession.id)
            .join(BarItem, SessionBarOrder.bar_item_id == BarItem.id)
            .filter(
                GameSession.club_id == cid,
                GameSession.status == "completed",
                GameSession.ended_at >= since_dt,
            )
            .scalar()
        ) or 0.0
        exp_total = (
            db.query(func.coalesce(func.sum(CashExpense.amount), 0.0))
            .filter(CashExpense.club_id == cid, CashExpense.created_at >= since_dt)
            .scalar()
        ) or 0.0
        total_rev = float(rows[3]) + float(bar_extra)
        bar_cogs = float(sess_cogs)
        expenses_val = float(exp_total)
        net_profit = total_rev - bar_cogs - expenses_val
        return {
            "sessions": rows[0],
            "table_revenue": float(rows[1]),
            "bar_revenue": float(rows[2]) + float(bar_extra),
            "total_revenue": total_rev,
            "bar_cogs": bar_cogs,
            "expenses_total": expenses_val,
            "net_profit": net_profit,
        }

    recent_sessions = (
        db.query(GameSession)
        .options(joinedload(GameSession.table))
        .filter(GameSession.club_id == cid, GameSession.status == "completed")
        .order_by(GameSession.ended_at.desc())
        .limit(20)
        .all()
    )

    seven_days_start = today_start - timedelta(days=6)
    week_sessions = (
        db.query(GameSession.ended_at, GameSession.total_amount)
        .filter(
            GameSession.club_id == cid,
            GameSession.status == "completed",
            GameSession.ended_at >= seven_days_start,
        )
        .all()
    )
    week_bar = (
        db.query(StandaloneBarSale.created_at, StandaloneBarSale.total_amount)
        .filter(
            StandaloneBarSale.club_id == cid,
            StandaloneBarSale.created_at >= seven_days_start,
        )
        .all()
    )
    day_totals: dict[str, float] = {}
    for dt_val, amt in week_sessions:
        if dt_val:
            k = dt_val.strftime("%d.%m")
            day_totals[k] = day_totals.get(k, 0.0) + float(amt)
    for dt_val, amt in week_bar:
        if dt_val:
            k = dt_val.strftime("%d.%m")
            day_totals[k] = day_totals.get(k, 0.0) + float(amt)

    daily_chart = []
    for i in range(6, -1, -1):
        d_key = (today_start - timedelta(days=i)).strftime("%d.%m")
        daily_chart.append({"date": d_key, "total": day_totals.get(d_key, 0.0)})

    month_sessions = (
        db.query(GameSession)
        .filter(GameSession.club_id == cid, GameSession.status == "completed", GameSession.ended_at >= month_start)
        .all()
    )
    month_bar = (
        db.query(StandaloneBarSale)
        .filter(StandaloneBarSale.club_id == cid, StandaloneBarSale.created_at >= month_start)
        .all()
    )
    pay_map = {"cash": 0.0, "card": 0.0, "transfer": 0.0, "debt": 0.0}
    for s in month_sessions:
        m = s.payment_method or "cash"
        pay_map[m] = pay_map.get(m, 0.0) + s.total_amount
    for b in month_bar:
        m = b.payment_method or "cash"
        pay_map[m] = pay_map.get(m, 0.0) + b.total_amount

    return {
        "today": agg_since(today_start),
        "month": agg_since(month_start),
        "last_7_days": agg_since(today_start - timedelta(days=6)),
        "daily_chart": daily_chart,
        "payment_breakdown": pay_map,
        "recent_sessions": [
            {
                "id": s.id,
                "table_name": s.table.name if s.table else "",
                "started_at": s.started_at.isoformat(),
                "ended_at": s.ended_at.isoformat() if s.ended_at else None,
                "table_amount": s.table_amount,
                "bar_amount": s.bar_amount,
                "discount_amount": s.discount_amount,
                "total_amount": s.total_amount,
                "payment_method": s.payment_method,
            }
            for s in recent_sessions
        ],
    }


@router.get("/audit-suspicious")
def suspicious_audit(
    db: Session = Depends(get_db),
    current_admin: User = Depends(require_admin),
):
    """Anti-Theft Audit: short cancellations, zero-amount closes, discount spikes, and hardware alerts."""
    cid = current_admin.club_id
    since = utcnow() - timedelta(days=30)

    cancelled_rows = (
        db.query(GameSession)
        .options(joinedload(GameSession.started_by), joinedload(GameSession.table))
        .filter(GameSession.club_id == cid, GameSession.status == "cancelled", GameSession.ended_at >= since)
        .order_by(GameSession.ended_at.desc())
        .all()
    )
    short_cancels = []
    cashier_counts: dict[str, dict] = {}
    for s in cancelled_rows:
        secs = int((s.ended_at - s.started_at).total_seconds()) if s.ended_at and s.started_at else 0
        if "birlashtirildi" in (s.notes or "").lower():
            continue
        cname = s.started_by.full_name if s.started_by else "Kassir"
        bucket = cashier_counts.setdefault(cname, {"cashier": cname, "short_cancels": 0, "total_cancels": 0, "discounts": 0})
        bucket["total_cancels"] += 1
        if secs < 120:
            bucket["short_cancels"] += 1
            short_cancels.append({
                "id": s.id,
                "table_name": s.table.name if s.table else "",
                "cashier": cname,
                "seconds": secs,
                "reason": s.notes or "",
                "ended_at": s.ended_at.isoformat() if s.ended_at else None,
            })

    # Discount hourly spikes (0..23)
    disc_sessions = (
        db.query(GameSession)
        .filter(GameSession.club_id == cid, GameSession.status == "completed", GameSession.discount_amount > 0, GameSession.ended_at >= since)
        .all()
    )
    hourly_discounts = {h: 0.0 for h in range(24)}
    for s in disc_sessions:
        if s.ended_at:
            hourly_discounts[s.ended_at.hour] += float(s.discount_amount)

    alerts = (
        db.query(AntiTheftAlert)
        .filter(AntiTheftAlert.club_id == cid)
        .order_by(AntiTheftAlert.id.desc())
        .limit(30)
        .all()
    )

    return {
        "cashier_summary": list(cashier_counts.values()),
        "short_cancels": short_cancels[:25],
        "hourly_discounts": [{"hour": f"{h:02d}:00", "amount": v} for h, v in hourly_discounts.items() if v > 0],
        "alerts": [
            {
                "id": a.id,
                "alert_type": a.alert_type,
                "message": a.message,
                "is_resolved": a.is_resolved,
                "created_at": a.created_at.isoformat(),
            }
            for a in alerts
        ],
    }


@router.post("/expenses", status_code=201)
def add_shift_expense(
    data: ExpenseCreate,
    db: Session = Depends(get_db),
    current_user: User = Depends(require_club_user),
):
    shift = (
        db.query(CashShift)
        .filter(CashShift.club_id == current_user.club_id, CashShift.status == "open")
        .with_for_update()
        .first()
    )
    if not shift:
        raise HTTPException(status_code=400, detail="Chiqim yozish uchun avval smenani oching")
    exp = CashExpense(
        club_id=current_user.club_id,
        shift_id=shift.id,
        recorded_by_id=current_user.id,
        amount=data.amount,
        reason=data.reason.strip(),
    )
    db.add(exp)
    db.commit()
    db.refresh(exp)
    log_action(db, current_user, "Kassa chiqimi", f"{exp.reason}: -{exp.amount:,.0f} so'm")
    return {"id": exp.id, "amount": exp.amount, "reason": exp.reason}


@router.delete("/expenses/{expense_id}")
def delete_shift_expense(
    expense_id: int,
    db: Session = Depends(get_db),
    current_user: User = Depends(require_club_user),
):
    exp = (
        db.query(CashExpense)
        .filter(CashExpense.id == expense_id, CashExpense.club_id == current_user.club_id)
        .first()
    )
    if not exp:
        raise HTTPException(status_code=404, detail="Chiqim topilmadi")
    shift = db.query(CashShift).filter(CashShift.id == exp.shift_id).first()
    if not shift or shift.status != "open":
        raise HTTPException(status_code=400, detail="Yopilgan smena chiqimini o'chirib bo'lmaydi")
    log_action(db, current_user, "Kassa chiqimi o'chirildi", f"{exp.reason}: {exp.amount:,.0f} so'm")
    db.delete(exp)
    db.commit()
    return {"ok": True}
