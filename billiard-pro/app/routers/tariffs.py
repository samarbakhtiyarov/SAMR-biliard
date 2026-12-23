from typing import List
from fastapi import APIRouter, Depends, HTTPException
from sqlalchemy.orm import Session

from app.auth import require_admin, require_club_user
from app.database import get_db
from app.models import Tariff, User
from app.schemas import TariffCreate, TariffOut

router = APIRouter(prefix="/api/tariffs", tags=["Tariflar"])


@router.get("", response_model=List[TariffOut])
def list_tariffs(
    db: Session = Depends(get_db),
    current_user: User = Depends(require_club_user),
):
    return db.query(Tariff).filter(Tariff.club_id == current_user.club_id).order_by(Tariff.id).all()


@router.post("", response_model=TariffOut, status_code=201)
def create_tariff(
    data: TariffCreate,
    db: Session = Depends(get_db),
    current_admin: User = Depends(require_admin),
):
    if db.query(Tariff).filter(Tariff.club_id == current_admin.club_id, Tariff.name == data.name).first():
        raise HTTPException(status_code=400, detail="Bunday nomli tarif allaqachon mavjud")
    tariff = Tariff(club_id=current_admin.club_id, **data.model_dump())
    db.add(tariff)
    db.commit()
    db.refresh(tariff)
    return tariff


@router.put("/{tariff_id}", response_model=TariffOut)
def update_tariff(
    tariff_id: int,
    data: TariffCreate,
    db: Session = Depends(get_db),
    current_admin: User = Depends(require_admin),
):
    tariff = db.query(Tariff).filter(Tariff.id == tariff_id, Tariff.club_id == current_admin.club_id).first()
    if not tariff:
        raise HTTPException(status_code=404, detail="Tarif topilmadi")
    for k, v in data.model_dump().items():
        setattr(tariff, k, v)
    db.commit()
    db.refresh(tariff)
    return tariff
