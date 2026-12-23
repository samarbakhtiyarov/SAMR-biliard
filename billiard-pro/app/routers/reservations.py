from fastapi import APIRouter, Depends, HTTPException
from sqlalchemy.orm import Session, joinedload

from app.auth import require_club_user
from app.database import get_db
from app.models import BilliardTable, Reservation, User
from app.schemas import ReservationCreate, ReservationStatusUpdate
from app.services.audit import log_action

router = APIRouter(prefix="/api/reservations", tags=["Bron qilish"])


@router.get("")
def list_reservations(
    db: Session = Depends(get_db),
    current_user: User = Depends(require_club_user),
):
    rows = (
        db.query(Reservation)
        .options(joinedload(Reservation.table))
        .filter(Reservation.club_id == current_user.club_id)
        .order_by(Reservation.reserved_for.desc())
        .limit(100)
        .all()
    )
    return [
        {
            "id": r.id,
            "table_id": r.table_id,
            "table_name": r.table.name if r.table else "",
            "customer_name": r.customer_name,
            "phone": r.phone,
            "reserved_for": r.reserved_for.isoformat(),
            "duration_minutes": r.duration_minutes,
            "prepayment": r.prepayment,
            "status": r.status,
            "notes": r.notes,
        }
        for r in rows
    ]


@router.post("", status_code=201)
def create_reservation(
    data: ReservationCreate,
    db: Session = Depends(get_db),
    current_user: User = Depends(require_club_user),
):
    table = (
        db.query(BilliardTable)
        .filter(BilliardTable.id == data.table_id, BilliardTable.club_id == current_user.club_id)
        .first()
    )
    if not table:
        raise HTTPException(status_code=404, detail="Stol topilmadi")
    res = Reservation(club_id=current_user.club_id, **data.model_dump())
    db.add(res)
    db.commit()
    db.refresh(res)
    log_action(db, current_user, "Bron yaratildi", f"{table.name} — {res.customer_name} ({res.phone})")
    return {"id": res.id}


@router.patch("/{reservation_id}/status")
def update_reservation_status(
    reservation_id: int,
    data: ReservationStatusUpdate,
    db: Session = Depends(get_db),
    current_user: User = Depends(require_club_user),
):
    res = (
        db.query(Reservation)
        .filter(Reservation.id == reservation_id, Reservation.club_id == current_user.club_id)
        .first()
    )
    if not res:
        raise HTTPException(status_code=404, detail="Bron topilmadi")
    if data.status not in ("confirmed", "seated", "cancelled", "no_show"):
        raise HTTPException(status_code=400, detail="Noto'g'ri status")
    res.status = data.status
    db.commit()
    log_action(db, current_user, "Bron holati", f"#{res.id} {res.customer_name} -> {data.status}")
    return {"ok": True}
