from typing import Optional
from fastapi import APIRouter, Depends, HTTPException
from pydantic import BaseModel, Field
from sqlalchemy.orm import Session

from app.auth import require_admin, require_club_user
from app.database import get_db
from app.models import User, VipCustomer
from app.services.audit import log_action

router = APIRouter(prefix="/api/vip", tags=["VIP Mijozlar"])


class VipCustomerCreate(BaseModel):
    full_name: str = Field(min_length=2, max_length=120)
    phone: str = Field(min_length=5, max_length=32)
    discount_percent: float = Field(default=10.0, ge=1.0, le=50.0)
    card_code: Optional[str] = Field(default=None, max_length=32)
    notes: Optional[str] = Field(default=None, max_length=255)


class VipCustomerUpdate(BaseModel):
    full_name: Optional[str] = Field(default=None, min_length=2, max_length=120)
    phone: Optional[str] = Field(default=None, min_length=5, max_length=32)
    discount_percent: Optional[float] = Field(default=None, ge=1.0, le=50.0)
    card_code: Optional[str] = Field(default=None, max_length=32)
    notes: Optional[str] = Field(default=None, max_length=255)
    is_active: Optional[bool] = None


def _serialize(v: VipCustomer) -> dict:
    return {
        "id": v.id,
        "full_name": v.full_name,
        "phone": v.phone,
        "discount_percent": v.discount_percent,
        "card_code": v.card_code or "",
        "notes": v.notes or "",
        "visits_count": v.visits_count,
        "total_spent": v.total_spent,
        "is_active": v.is_active,
        "created_at": v.created_at.isoformat() if v.created_at else None,
    }


@router.get("")
def list_vip_customers(
    db: Session = Depends(get_db),
    current_user: User = Depends(require_club_user),
):
    rows = (
        db.query(VipCustomer)
        .filter(VipCustomer.club_id == current_user.club_id)
        .order_by(VipCustomer.id.desc())
        .all()
    )
    return [_serialize(r) for r in rows]


@router.post("", status_code=201)
def create_vip_customer(
    data: VipCustomerCreate,
    db: Session = Depends(get_db),
    current_admin: User = Depends(require_admin),
):
    phone = data.phone.strip()
    existing = (
        db.query(VipCustomer)
        .filter(VipCustomer.club_id == current_admin.club_id, VipCustomer.phone == phone)
        .first()
    )
    if existing:
        raise HTTPException(status_code=400, detail="Bu telefon raqami bilan VIP mijoz allaqachon mavjud")
    vip = VipCustomer(
        club_id=current_admin.club_id,
        full_name=data.full_name.strip(),
        phone=phone,
        discount_percent=data.discount_percent,
        card_code=(data.card_code or "").strip() or None,
        notes=(data.notes or "").strip() or None,
    )
    db.add(vip)
    db.commit()
    db.refresh(vip)
    log_action(db, current_admin, "VIP mijoz qo'shildi", f"{vip.full_name} ({vip.discount_percent:.0f}%)")
    return _serialize(vip)


@router.put("/{vip_id}")
def update_vip_customer(
    vip_id: int,
    data: VipCustomerUpdate,
    db: Session = Depends(get_db),
    current_admin: User = Depends(require_admin),
):
    vip = (
        db.query(VipCustomer)
        .filter(VipCustomer.id == vip_id, VipCustomer.club_id == current_admin.club_id)
        .first()
    )
    if not vip:
        raise HTTPException(status_code=404, detail="VIP mijoz topilmadi")
    updates = data.model_dump(exclude_unset=True)
    if "phone" in updates and updates["phone"]:
        updates["phone"] = updates["phone"].strip()
    if "full_name" in updates and updates["full_name"]:
        updates["full_name"] = updates["full_name"].strip()
    for k, v in updates.items():
        setattr(vip, k, v)
    db.commit()
    db.refresh(vip)
    return _serialize(vip)


@router.delete("/{vip_id}")
def delete_vip_customer(
    vip_id: int,
    db: Session = Depends(get_db),
    current_admin: User = Depends(require_admin),
):
    vip = (
        db.query(VipCustomer)
        .filter(VipCustomer.id == vip_id, VipCustomer.club_id == current_admin.club_id)
        .first()
    )
    if not vip:
        raise HTTPException(status_code=404, detail="VIP mijoz topilmadi")
    db.delete(vip)
    db.commit()
    return {"ok": True}
