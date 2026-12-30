from datetime import datetime
import json
from fastapi import APIRouter, Depends, HTTPException
from pydantic import BaseModel, Field
from sqlalchemy.orm import Session, joinedload

from app.auth import require_admin, require_club_user, require_club_user_allow_expired
from app.config import uz_now
from app.database import get_db
from app.models import (
    AntiTheftAlert,
    BarItem,
    BilliardTable,
    CashShift,
    Debtor,
    DebtTransaction,
    GameSession,
    SessionBarOrder,
    Tariff,
    User,
    VipCustomer,
)
from app.schemas import (
    BarOrderCreate,
    CancelSessionRequest,
    SessionStartRequest,
    SessionStopRequest,
    SessionTransferRequest,
    TableCreate,
    TableUpdate,
)
from app.services.audit import log_action
from app.services.billing import calculate_table_charge, summarize_bar_orders
from app.services.relay import set_table_light

router = APIRouter(prefix="/api/tables", tags=["Stollar va O'yinlar"])


def utcnow():
    return uz_now()


class LossRecordCreate(BaseModel):
    player: str = Field(min_length=1, max_length=60)


def _parse_losses(raw: str | None) -> list:
    try:
        data = json.loads(raw or "[]")
        return data if isinstance(data, list) else []
    except Exception:
        return []


def serialize_session(session: GameSession, tariff: Tariff) -> dict:
    now = utcnow() if session.status == "active" else (session.ended_at or utcnow())
    elapsed_minutes, live_table_amount = calculate_table_charge(session.started_at, now, tariff)
    bar_orders = [
        {
            "id": o.id,
            "bar_item_id": o.bar_item_id,
            "item_name": o.bar_item.name if o.bar_item else "Mahsulot",
            "quantity": o.quantity,
            "unit_price": o.unit_price,
            "total_price": o.total_price,
            "ordered_at": o.ordered_at.isoformat(),
        }
        for o in session.bar_orders
    ]
    bar_total = sum(o.total_price for o in session.bar_orders)
    return {
        "id": session.id,
        "table_id": session.table_id,
        "started_at": session.started_at.isoformat(),
        "mode": session.mode,
        "target_minutes": session.target_minutes,
        "elapsed_minutes": elapsed_minutes,
        "elapsed_seconds": max(0, int((now - session.started_at).total_seconds())),
        "live_table_amount": live_table_amount,
        "bar_amount": bar_total,
        "estimated_total": max(0.0, live_table_amount + bar_total),
        "bar_orders": bar_orders,
        "losses": _parse_losses(session.losses_json),
        "notes": session.notes,
    }


@router.get("")
def list_tables(
    db: Session = Depends(get_db),
    current_user: User = Depends(require_club_user),
):
    tables = (
        db.query(BilliardTable)
        .options(joinedload(BilliardTable.tariff))
        .filter(BilliardTable.club_id == current_user.club_id)
        .order_by(BilliardTable.sort_order, BilliardTable.id)
        .all()
    )
    active_sessions = (
        db.query(GameSession)
        .options(joinedload(GameSession.bar_orders).joinedload(SessionBarOrder.bar_item))
        .filter(GameSession.club_id == current_user.club_id, GameSession.status == "active")
        .all()
    )
    session_by_table = {s.table_id: s for s in active_sessions}

    result = []
    for t in tables:
        active = session_by_table.get(t.id)
        result.append(
            {
                "id": t.id,
                "name": t.name,
                "table_type": t.table_type,
                "status": t.status,
                "light_on": t.light_on,
                "relay_url": t.relay_url,
                "relay_channel": t.relay_channel,
                "tuya_device_id": t.tuya_device_id,
                "tuya_switch_code": t.tuya_switch_code,
                "tuya_local_ip": t.tuya_local_ip,
                "has_local_key": bool(t.tuya_local_key),
                "pir_sensor_id": t.pir_sensor_id,
                "sort_order": t.sort_order,
                "tariff": {
                    "id": t.tariff.id,
                    "name": t.tariff.name,
                    "day_rate": t.tariff.day_rate,
                    "night_rate": t.tariff.night_rate,
                    "weekend_rate": t.tariff.weekend_rate,
                    "day_start_hour": t.tariff.day_start_hour,
                    "night_start_hour": t.tariff.night_start_hour,
                    "min_minutes": t.tariff.min_minutes,
                },
                "active_session": serialize_session(active, t.tariff) if active else None,
            }
        )
    return result


@router.post("", status_code=201)
def create_table(
    data: TableCreate,
    db: Session = Depends(get_db),
    current_admin: User = Depends(require_admin),
):
    club = current_admin.club
    if club and club.plan:
        cur_tables = db.query(BilliardTable).filter(BilliardTable.club_id == club.id).count()
        if cur_tables >= club.plan.max_tables:
            raise HTTPException(
                status_code=403,
                detail=f"Sizning '{club.plan.name}' tarifingizda maksimal {club.plan.max_tables} ta stol qo'shish mumkin. Tarifni oshiring!",
            )
    if db.query(BilliardTable).filter(BilliardTable.club_id == current_admin.club_id, BilliardTable.name == data.name).first():
        raise HTTPException(status_code=400, detail="Bu nomli stol mavjud")
    if not db.query(Tariff).filter(Tariff.id == data.tariff_id, Tariff.club_id == current_admin.club_id).first():
        raise HTTPException(status_code=404, detail="Tarif topilmadi")
    table = BilliardTable(club_id=current_admin.club_id, **data.model_dump())
    db.add(table)
    db.commit()
    db.refresh(table)
    return {"id": table.id, "name": table.name}


@router.put("/{table_id}")
def update_table(
    table_id: int,
    data: TableUpdate,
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
    if data.tariff_id is not None:
        if not db.query(Tariff).filter(Tariff.id == data.tariff_id, Tariff.club_id == current_admin.club_id).first():
            raise HTTPException(status_code=404, detail="Tarif topilmadi")
    for k, v in data.model_dump(exclude_unset=True).items():
        setattr(table, k, v)
    db.commit()
    return {"ok": True}


@router.post("/{table_id}/start")
def start_session(
    table_id: int,
    data: SessionStartRequest,
    db: Session = Depends(get_db),
    current_user: User = Depends(require_club_user),
):
    table = (
        db.query(BilliardTable)
        .options(joinedload(BilliardTable.tariff))
        .filter(BilliardTable.id == table_id, BilliardTable.club_id == current_user.club_id)
        .with_for_update()
        .first()
    )
    if not table:
        raise HTTPException(status_code=404, detail="Stol topilmadi")
    if table.status == "occupied":
        raise HTTPException(status_code=400, detail="Stol hozir band")
    if table.status == "maintenance":
        raise HTTPException(status_code=400, detail="Stol ta'mirlash rejimida")
    if data.mode == "fixed_minutes" and (not data.target_minutes or data.target_minutes <= 0):
        raise HTTPException(status_code=400, detail="Belgilangan vaqt 0 dan katta bo'lishi kerak")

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
        db.flush()

    now_dt = utcnow()
    if data.started_at is not None:
        cand = data.started_at.replace(tzinfo=None)
        if cand <= now_dt:
            now_dt = cand
    session = GameSession(
        club_id=current_user.club_id,
        table_id=table.id,
        shift_id=open_shift.id,
        started_by_id=current_user.id,
        started_at=now_dt,
        mode=data.mode,
        target_minutes=data.target_minutes,
        status="active",
        notes=data.notes,
    )
    table.status = "occupied"
    db.add(session)
    db.flush()

    relay_log = set_table_light(db, table, True, trigger="session_start")
    log_action(db, current_user, "O'yin boshlandi", f"{table.name} ({data.mode})")

    return {
        "session_id": session.id,
        "table_id": table.id,
        "started_at": now_dt.isoformat(),
        "light_on": table.light_on,
        "relay_message": relay_log.message,
    }


@router.post("/{table_id}/stop")
def stop_session(
    table_id: int,
    data: SessionStopRequest,
    db: Session = Depends(get_db),
    current_user: User = Depends(require_club_user_allow_expired),
):
    table = (
        db.query(BilliardTable)
        .options(joinedload(BilliardTable.tariff))
        .filter(BilliardTable.id == table_id, BilliardTable.club_id == current_user.club_id)
        .with_for_update()
        .first()
    )
    if not table:
        raise HTTPException(status_code=404, detail="Stol topilmadi")

    session = (
        db.query(GameSession)
        .options(joinedload(GameSession.bar_orders).joinedload(SessionBarOrder.bar_item))
        .filter(GameSession.table_id == table_id, GameSession.club_id == current_user.club_id, GameSession.status == "active")
        .with_for_update()
        .first()
    )
    if not session:
        raise HTTPException(status_code=400, detail="Bu stolda faol o'yin yo'q")

    ended_at = utcnow()
    if data.ended_at is not None:
        cand_end = data.ended_at.replace(tzinfo=None)
        if cand_end >= session.started_at and cand_end <= ended_at:
            ended_at = cand_end
    elapsed_minutes, table_amount = calculate_table_charge(session.started_at, ended_at, table.tariff)
    bar_amount = sum(o.total_price for o in session.bar_orders)

    if data.extra_discount > 0 and current_user.role != "admin":
        raise HTTPException(status_code=403, detail="Chegirma berish faqat administrator uchun")
    vip_customer = None
    vip_discount = 0.0
    if data.vip_customer_id is not None:
        vip_customer = (
            db.query(VipCustomer)
            .filter(
                VipCustomer.id == data.vip_customer_id,
                VipCustomer.club_id == current_user.club_id,
                VipCustomer.is_active == True,
            )
            .first()
        )
        if not vip_customer:
            raise HTTPException(status_code=404, detail="Faol VIP mijoz topilmadi")
        vip_discount = round(table_amount * (vip_customer.discount_percent / 100.0), 0)
    discount_amount = data.extra_discount + vip_discount
    total_amount = max(0.0, table_amount + bar_amount - discount_amount)

    if data.payment_method not in ("cash", "card", "transfer", "debt"):
        raise HTTPException(status_code=400, detail="Noto'g'ri to'lov turi")
    if data.payment_method == "debt":
        if not data.debtor_name or not data.debtor_phone:
            raise HTTPException(status_code=400, detail="Qarzga yozish uchun qarzdor ismi va telefonini kiriting")
        paid_cash = 0.0
        paid_card = 0.0
    else:
        paid_cash = data.paid_cash if data.paid_cash is not None else (total_amount if data.payment_method == "cash" else 0.0)
        paid_card = data.paid_card if data.paid_card is not None else (total_amount if data.payment_method in ("card", "transfer") else 0.0)
        if paid_cash < 0 or paid_card < 0:
            raise HTTPException(status_code=400, detail="To'lov summasi manfiy bo'lishi mumkin emas")

    session.ended_at = ended_at
    session.status = "completed"
    session.table_amount = table_amount
    session.bar_amount = bar_amount
    session.discount_amount = discount_amount
    session.total_amount = total_amount
    session.payment_method = data.payment_method
    session.paid_cash = paid_cash
    session.paid_card = paid_card
    if data.notes:
        session.notes = data.notes

    if vip_customer is not None:
        vip_customer.visits_count += 1
        vip_customer.total_spent += total_amount

    if data.payment_method == "debt" and total_amount > 0:
        debtor = (
            db.query(Debtor)
            .filter(Debtor.club_id == current_user.club_id, Debtor.phone == data.debtor_phone.strip())
            .first()
        )
        if debtor:
            debtor.total_debt += total_amount
            debtor.status = "unpaid"
        else:
            debtor = Debtor(
                club_id=current_user.club_id,
                full_name=data.debtor_name.strip(),
                phone=data.debtor_phone.strip(),
                total_debt=total_amount,
                status="unpaid",
                notes=f"{table.name} o'yini",
                created_by_id=current_user.id,
            )
            db.add(debtor)
        db.flush()
        db.add(
            DebtTransaction(
                club_id=current_user.club_id,
                debtor_id=debtor.id,
                session_id=session.id,
                amount=total_amount,
                tx_type="debt",
                recorded_by_id=current_user.id,
                notes=f"{table.name} hisobidan qarz",
            )
        )

    table.status = "free"
    db.commit()

    relay_log = set_table_light(db, table, False, trigger="session_stop")
    log_action(db, current_user, "O'yin yopildi", f"{table.name} — {total_amount:,.0f} so'm ({data.payment_method})")

    return {
        "session_id": session.id,
        "table_name": table.name,
        "started_at": session.started_at.isoformat(),
        "ended_at": ended_at.isoformat(),
        "elapsed_minutes": elapsed_minutes,
        "table_amount": table_amount,
        "bar_amount": bar_amount,
        "bar_summary": ", ".join(
            f"{o.bar_item.name if o.bar_item else 'Tovar'} x{o.quantity}" for o in session.bar_orders
        ) or "—",
        "bar_items": summarize_bar_orders(session.bar_orders),
        "discount_amount": discount_amount,
        "total_amount": total_amount,
        "payment_method": data.payment_method,
        "losses": _parse_losses(session.losses_json),
        "light_on": table.light_on,
        "relay_message": relay_log.message,
    }


@router.post("/{table_id}/cancel")
def cancel_session(
    table_id: int,
    data: CancelSessionRequest = CancelSessionRequest(),
    db: Session = Depends(get_db),
    current_user: User = Depends(require_club_user_allow_expired),
):
    table = (
        db.query(BilliardTable)
        .options(joinedload(BilliardTable.tariff))
        .filter(BilliardTable.id == table_id, BilliardTable.club_id == current_user.club_id)
        .with_for_update()
        .first()
    )
    if not table:
        raise HTTPException(status_code=404, detail="Stol topilmadi")

    session = (
        db.query(GameSession)
        .options(joinedload(GameSession.bar_orders))
        .filter(GameSession.table_id == table_id, GameSession.club_id == current_user.club_id, GameSession.status == "active")
        .first()
    )
    if not session:
        raise HTTPException(status_code=400, detail="Bu stolda faol o'yin yo'q")

    ended_at = utcnow()
    elapsed_secs = (ended_at - session.started_at).total_seconds()
    reason = (data.reason or "").strip()
    if elapsed_secs > 120 and len(reason) < 3:
        raise HTTPException(
            status_code=400,
            detail="O'yin 2 daqiqadan oshgan — bekor qilish uchun sabab (izoh) yozish shart!",
        )

    elapsed_minutes, potential_table_amount = calculate_table_charge(session.started_at, ended_at, table.tariff)

    # Restore bar stock for any orders on the cancelled session
    for order in session.bar_orders:
        item = db.query(BarItem).filter(BarItem.id == order.bar_item_id).first()
        if item:
            item.stock_qty += order.quantity

    session.status = "cancelled"
    session.ended_at = ended_at
    session.table_amount = potential_table_amount
    session.bar_amount = 0.0
    session.total_amount = 0.0
    session.notes = reason or "2 daqiqa ichida bekor qilindi"
    table.status = "free"
    db.commit()

    relay_log = set_table_light(db, table, False, trigger="session_stop")
    log_action(db, current_user, "O'yin bekor qilindi", f"{table.name} ({elapsed_minutes} daq) — {session.notes}")
    if elapsed_secs < 120:
        db.add(
            AntiTheftAlert(
                club_id=current_user.club_id,
                table_id=table.id,
                alert_type="suspicious_cancel",
                message=f"{current_user.full_name} {table.name} o'yinini {int(elapsed_secs)} soniyada bekor qildi: {session.notes}",
            )
        )
        db.commit()
    return {
        "ok": True,
        "table_name": table.name,
        "elapsed_minutes": elapsed_minutes,
        "light_on": table.light_on,
        "relay_message": relay_log.message,
    }


@router.post("/{table_id}/transfer")
def transfer_session(
    table_id: int,
    data: SessionTransferRequest,
    db: Session = Depends(get_db),
    current_user: User = Depends(require_club_user),
):
    src_table = (
        db.query(BilliardTable)
        .filter(BilliardTable.id == table_id, BilliardTable.club_id == current_user.club_id)
        .first()
    )
    dst_table = (
        db.query(BilliardTable)
        .filter(BilliardTable.id == data.target_table_id, BilliardTable.club_id == current_user.club_id)
        .first()
    )
    if not src_table or not dst_table:
        raise HTTPException(status_code=404, detail="Stol topilmadi")
    if dst_table.status != "free":
        raise HTTPException(status_code=400, detail="Tanlangan yangi stol bo'sh emas")

    session = (
        db.query(GameSession)
        .filter(GameSession.table_id == table_id, GameSession.club_id == current_user.club_id, GameSession.status == "active")
        .first()
    )
    if not session:
        raise HTTPException(status_code=400, detail="Faol o'yin topilmadi")

    session.table_id = dst_table.id
    src_table.status = "free"
    dst_table.status = "occupied"
    db.commit()

    set_table_light(db, src_table, False, trigger="manual")
    set_table_light(db, dst_table, True, trigger="manual")
    log_action(db, current_user, "Stol ko'chirildi", f"{src_table.name} -> {dst_table.name}")
    return {"ok": True, "new_table_id": dst_table.id}


@router.post("/{table_id}/merge")
def merge_session(
    table_id: int,
    data: SessionTransferRequest,
    db: Session = Depends(get_db),
    current_user: User = Depends(require_club_user),
):
    """Merge an active table's bar orders, losses, and elapsed time into another occupied table."""
    src_table = (
        db.query(BilliardTable)
        .options(joinedload(BilliardTable.tariff))
        .filter(BilliardTable.id == table_id, BilliardTable.club_id == current_user.club_id)
        .first()
    )
    dst_table = (
        db.query(BilliardTable)
        .options(joinedload(BilliardTable.tariff))
        .filter(BilliardTable.id == data.target_table_id, BilliardTable.club_id == current_user.club_id)
        .first()
    )
    if not src_table or not dst_table:
        raise HTTPException(status_code=404, detail="Stol topilmadi")
    if src_table.id == dst_table.id:
        raise HTTPException(status_code=400, detail="Bir xil stolni birlashtirib bo'lmaydi")
    if dst_table.status != "occupied":
        raise HTTPException(status_code=400, detail="Birlashtirish uchun tanlangan stol band bo'lishi kerak")

    src_sess = (
        db.query(GameSession)
        .options(joinedload(GameSession.bar_orders))
        .filter(GameSession.table_id == src_table.id, GameSession.club_id == current_user.club_id, GameSession.status == "active")
        .first()
    )
    dst_sess = (
        db.query(GameSession)
        .filter(GameSession.table_id == dst_table.id, GameSession.club_id == current_user.club_id, GameSession.status == "active")
        .first()
    )
    if not src_sess or not dst_sess:
        raise HTTPException(status_code=400, detail="Ikkala stolda ham faol o'yin bo'lishi kerak")

    now = utcnow()
    elapsed_min, src_table_amt = calculate_table_charge(src_sess.started_at, now, src_table.tariff)

    for bo in list(src_sess.bar_orders):
        bo.session_id = dst_sess.id

    src_losses = _parse_losses(src_sess.losses_json)
    dst_losses = _parse_losses(dst_sess.losses_json)
    if src_losses:
        dst_sess.losses_json = json.dumps(dst_losses + src_losses, ensure_ascii=False)

    if src_table_amt > 0 and dst_table.tariff and dst_table.tariff.day_rate > 0:
        from datetime import timedelta
        extra_secs = int((src_table_amt / dst_table.tariff.day_rate) * 3600)
        dst_sess.started_at = dst_sess.started_at - timedelta(seconds=extra_secs)

    merge_note = f"[{src_table.name} ({elapsed_min} daq, {src_table_amt:,.0f} so'm) birlashtirildi]"
    dst_sess.notes = f"{dst_sess.notes} {merge_note}".strip() if dst_sess.notes else merge_note

    src_sess.status = "cancelled"
    src_sess.ended_at = now
    src_sess.table_amount = 0.0
    src_sess.bar_amount = 0.0
    src_sess.total_amount = 0.0
    src_sess.notes = f"{dst_table.name} ga birlashtirildi"
    src_table.status = "free"
    db.commit()

    set_table_light(db, src_table, False, trigger="session_stop")
    log_action(db, current_user, "Stollar birlashtirildi", f"{src_table.name} -> {dst_table.name}")
    return {"ok": True, "target_table_id": dst_table.id}


@router.post("/{table_id}/bar-orders")
def add_bar_order(
    table_id: int,
    data: BarOrderCreate,
    db: Session = Depends(get_db),
    current_user: User = Depends(require_club_user),
):
    session = (
        db.query(GameSession)
        .filter(GameSession.table_id == table_id, GameSession.club_id == current_user.club_id, GameSession.status == "active")
        .first()
    )
    if not session:
        raise HTTPException(status_code=400, detail="Stolda faol o'yin yo'q")

    item = (
        db.query(BarItem)
        .filter(BarItem.id == data.bar_item_id, BarItem.club_id == current_user.club_id, BarItem.is_active == True)
        .first()
    )
    if not item:
        raise HTTPException(status_code=404, detail="Bar mahsuloti topilmadi")
    if item.stock_qty < data.quantity:
        raise HTTPException(status_code=400, detail=f"Omborda yetarli emas (qoldiq: {item.stock_qty})")

    order = SessionBarOrder(
        session_id=session.id,
        bar_item_id=item.id,
        quantity=data.quantity,
        unit_price=item.price,
        total_price=item.price * data.quantity,
    )
    item.stock_qty -= data.quantity
    db.add(order)
    db.commit()
    db.refresh(order)
    log_action(db, current_user, "Stolga bar buyurtmasi", f"{item.name} x{data.quantity} ({order.total_price:,.0f} so'm)")
    return {"id": order.id, "total_price": order.total_price}


@router.delete("/bar-orders/{order_id}")
def remove_bar_order(
    order_id: int,
    step: int = 0,
    db: Session = Depends(get_db),
    current_user: User = Depends(require_club_user),
):
    order = db.query(SessionBarOrder).filter(SessionBarOrder.id == order_id).first()
    if not order:
        raise HTTPException(status_code=404, detail="Buyurtma topilmadi")
    session = (
        db.query(GameSession)
        .filter(GameSession.id == order.session_id, GameSession.club_id == current_user.club_id)
        .first()
    )
    if not session or session.status != "active":
        raise HTTPException(status_code=400, detail="Yopilgan o'yindan buyurtmani o'chirib bo'lmaydi")
    item = db.query(BarItem).filter(BarItem.id == order.bar_item_id).first()
    if step == 1 and order.quantity > 1:
        order.quantity -= 1
        order.total_price = order.unit_price * order.quantity
        if item:
            item.stock_qty += 1
    else:
        if item:
            item.stock_qty += order.quantity
        db.delete(order)
    db.commit()
    return {"ok": True}


@router.post("/{table_id}/losses")
def add_table_loss(
    table_id: int,
    data: LossRecordCreate,
    db: Session = Depends(get_db),
    current_user: User = Depends(require_club_user),
):
    table = db.query(BilliardTable).filter(BilliardTable.id == table_id, BilliardTable.club_id == current_user.club_id).first()
    if not table:
        raise HTTPException(status_code=404, detail="Stol topilmadi")
    session = (
        db.query(GameSession)
        .filter(GameSession.table_id == table.id, GameSession.club_id == current_user.club_id, GameSession.status == "active")
        .first()
    )
    if not session:
        raise HTTPException(status_code=400, detail="Bu stolda faol o'yin yo'q")

    player = data.player.strip()
    losses = _parse_losses(session.losses_json)
    now = utcnow()
    prev_dt = session.started_at
    if losses and losses[-1].get("ended_iso"):
        try:
            prev_dt = datetime.fromisoformat(losses[-1]["ended_iso"])
        except Exception:
            prev_dt = session.started_at

    part_minutes, part_amount = calculate_table_charge(prev_dt, now, table.tariff)
    losses.append(
        {
            "player": player,
            "from": prev_dt.strftime("%H:%M"),
            "at": now.strftime("%H:%M"),
            "ended_iso": now.isoformat(),
            "minutes": part_minutes,
            "amount": part_amount,
        }
    )
    session.losses_json = json.dumps(losses, ensure_ascii=False)
    db.commit()
    log_action(db, current_user, "Partiya yozildi", f"{table.name}: {player} ({part_minutes} daq · {part_amount:,.0f} so'm)")
    return {"ok": True, "losses": losses}


@router.delete("/{table_id}/losses/{idx}")
def remove_table_loss(
    table_id: int,
    idx: int,
    db: Session = Depends(get_db),
    current_user: User = Depends(require_club_user),
):
    table = db.query(BilliardTable).filter(BilliardTable.id == table_id, BilliardTable.club_id == current_user.club_id).first()
    if not table:
        raise HTTPException(status_code=404, detail="Stol topilmadi")
    session = (
        db.query(GameSession)
        .filter(GameSession.table_id == table_id, GameSession.club_id == current_user.club_id, GameSession.status == "active")
        .first()
    )
    if not session:
        raise HTTPException(status_code=400, detail="Faol o'yin topilmadi")
    losses = _parse_losses(session.losses_json)
    if idx < 0 or idx >= len(losses):
        raise HTTPException(status_code=404, detail="Yozuv topilmadi")
    losses.pop(idx)
    # Recalculate remaining losses sequentially so middle-deletion stays accurate
    prev_dt = session.started_at
    for l in losses:
        if l.get("ended_iso"):
            try:
                end_dt = datetime.fromisoformat(l["ended_iso"])
                mins, amt = calculate_table_charge(prev_dt, end_dt, table.tariff)
                l["from"] = prev_dt.strftime("%H:%M")
                l["minutes"] = mins
                l["amount"] = amt
                prev_dt = end_dt
            except Exception:
                pass
    session.losses_json = json.dumps(losses, ensure_ascii=False)
    db.commit()
    return {"ok": True, "losses": losses}
