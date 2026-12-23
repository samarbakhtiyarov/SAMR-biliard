from typing import Optional
from fastapi import APIRouter, Depends, HTTPException
from pydantic import BaseModel, Field
from sqlalchemy import func
from sqlalchemy.orm import Session

from app.auth import require_superadmin
from app.database import get_db
from app.models import Club, SaaSPlan, User

router = APIRouter(prefix="/api/plans", tags=["SaaS Tariflar (SuperAdmin)"])


class PlanCreate(BaseModel):
    name: str = Field(min_length=2, max_length=80)
    monthly_price: float = Field(default=0, ge=0)
    price_per_table: float = Field(default=50000, ge=0)
    max_tables: int = Field(default=6, ge=1, le=200)
    max_users: int = Field(default=4, ge=1, le=200)
    allow_tuya: bool = False
    allow_export: bool = True
    description: Optional[str] = None
    is_active: bool = True


class PlanUpdate(BaseModel):
    name: Optional[str] = Field(default=None, min_length=2, max_length=80)
    monthly_price: Optional[float] = Field(default=None, ge=0)
    price_per_table: Optional[float] = Field(default=None, ge=0)
    max_tables: Optional[int] = Field(default=None, ge=1, le=200)
    max_users: Optional[int] = Field(default=None, ge=1, le=200)
    allow_tuya: Optional[bool] = None
    allow_export: Optional[bool] = None
    description: Optional[str] = None
    is_active: Optional[bool] = None


@router.get("")
def list_plans(
    db: Session = Depends(get_db),
    _: User = Depends(require_superadmin),
):
    plans = db.query(SaaSPlan).order_by(SaaSPlan.monthly_price.asc(), SaaSPlan.id.asc()).all()
    counts = dict(
        db.query(Club.plan_id, func.count(Club.id))
        .filter(Club.plan_id.isnot(None))
        .group_by(Club.plan_id)
        .all()
    )
    return [
        {
            "id": p.id,
            "name": p.name,
            "monthly_price": p.monthly_price,
            "price_per_table": p.price_per_table,
            "max_tables": p.max_tables,
            "max_users": p.max_users,
            "allow_tuya": p.allow_tuya,
            "allow_export": p.allow_export,
            "description": p.description,
            "is_active": p.is_active,
            "clubs_count": counts.get(p.id, 0),
        }
        for p in plans
    ]


@router.post("", status_code=201)
def create_plan(
    data: PlanCreate,
    db: Session = Depends(get_db),
    _: User = Depends(require_superadmin),
):
    name = data.name.strip()
    if db.query(SaaSPlan).filter(SaaSPlan.name == name).first():
        raise HTTPException(status_code=400, detail="Bunday nomli SaaS tarifi allaqachon mavjud")
    plan = SaaSPlan(
        name=name,
        monthly_price=data.monthly_price,
        price_per_table=data.price_per_table,
        max_tables=data.max_tables,
        max_users=data.max_users,
        allow_tuya=data.allow_tuya,
        allow_export=data.allow_export,
        description=data.description.strip() if data.description else None,
        is_active=data.is_active,
    )
    db.add(plan)
    db.commit()
    db.refresh(plan)
    return {"id": plan.id, "name": plan.name}


@router.put("/{plan_id}")
def update_plan(
    plan_id: int,
    data: PlanUpdate,
    db: Session = Depends(get_db),
    _: User = Depends(require_superadmin),
):
    plan = db.query(SaaSPlan).filter(SaaSPlan.id == plan_id).first()
    if not plan:
        raise HTTPException(status_code=404, detail="Tarif topilmadi")
    if data.name is not None:
        name = data.name.strip()
        if name != plan.name and db.query(SaaSPlan).filter(SaaSPlan.name == name, SaaSPlan.id != plan.id).first():
            raise HTTPException(status_code=400, detail="Bunday nomli tarif allaqachon mavjud")
        plan.name = name
    for field in ("monthly_price", "price_per_table", "max_tables", "max_users", "allow_tuya", "allow_export", "description", "is_active"):
        val = getattr(data, field)
        if val is not None:
            setattr(plan, field, val)
    db.commit()
    return {"ok": True}


@router.delete("/{plan_id}")
def delete_plan(
    plan_id: int,
    db: Session = Depends(get_db),
    _: User = Depends(require_superadmin),
):
    plan = db.query(SaaSPlan).filter(SaaSPlan.id == plan_id).first()
    if not plan:
        raise HTTPException(status_code=404, detail="Tarif topilmadi")
    attached = db.query(Club).filter(Club.plan_id == plan.id).count()
    if attached > 0:
        raise HTTPException(status_code=400, detail=f"Bu tarifga {attached} ta klub ulangan, avval ularning tarifini o'zgartiring")
    db.delete(plan)
    db.commit()
    return {"ok": True}
