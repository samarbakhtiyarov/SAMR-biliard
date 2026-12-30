import json
from typing import List, Optional
from fastapi import APIRouter, Depends, HTTPException
from pydantic import BaseModel, Field
from sqlalchemy.orm import Session, joinedload

from app.auth import require_admin, require_club_user
from app.database import get_db
from app.models import (
    BarCategory,
    BarItem,
    CashShift,
    Debtor,
    DebtTransaction,
    StandaloneBarSale,
    StockMovement,
    User,
)
from app.schemas import BarCategoryCreate, BarCategoryUpdate, BarItemCreate, BarItemUpdate
from app.services.audit import log_action

router = APIRouter(prefix="/api/bar", tags=["Bar va Oshxona"])


class BarCartItem(BaseModel):
    bar_item_id: int
    quantity: int = Field(ge=1)


class StandaloneBarSaleRequest(BaseModel):
    items: List[BarCartItem]
    payment_method: str = "cash"  # cash | card | transfer | debt
    debtor_name: Optional[str] = None
    debtor_phone: Optional[str] = None


class BarItemBarcodeUpdate(BaseModel):
    barcode: Optional[str] = Field(default=None, max_length=64)


class StockMovementCreate(BaseModel):
    movement_type: str = "in"  # in | out
    quantity: int = Field(ge=1)
    unit_cost: Optional[float] = Field(default=None, ge=0.0)
    notes: Optional[str] = None


@router.get("/categories")
def list_categories(
    db: Session = Depends(get_db),
    current_user: User = Depends(require_club_user),
):
    cats = (
        db.query(BarCategory)
        .filter(BarCategory.club_id == current_user.club_id)
        .order_by(BarCategory.id)
        .all()
    )
    return [{"id": c.id, "name": c.name, "image_url": c.image_url} for c in cats]


@router.post("/categories", status_code=201)
def create_category(
    data: BarCategoryCreate,
    db: Session = Depends(get_db),
    current_admin: User = Depends(require_admin),
):
    if db.query(BarCategory).filter(BarCategory.club_id == current_admin.club_id, BarCategory.name == data.name).first():
        raise HTTPException(status_code=400, detail="Bunday kategoriya mavjud")
    cat = BarCategory(club_id=current_admin.club_id, name=data.name, image_url=data.image_url)
    db.add(cat)
    db.commit()
    db.refresh(cat)
    return cat


@router.put("/categories/{category_id}")
def update_category(
    category_id: int,
    data: BarCategoryUpdate,
    db: Session = Depends(get_db),
    current_admin: User = Depends(require_admin),
):
    cat = (
        db.query(BarCategory)
        .filter(BarCategory.id == category_id, BarCategory.club_id == current_admin.club_id)
        .first()
    )
    if not cat:
        raise HTTPException(status_code=404, detail="Kategoriya topilmadi")
    for k, v in data.model_dump(exclude_unset=True).items():
        setattr(cat, k, v)
    db.commit()
    db.refresh(cat)
    return cat


@router.delete("/categories/{category_id}")
def delete_category(
    category_id: int,
    db: Session = Depends(get_db),
    current_admin: User = Depends(require_admin),
):
    cat = (
        db.query(BarCategory)
        .filter(BarCategory.id == category_id, BarCategory.club_id == current_admin.club_id)
        .first()
    )
    if not cat:
        raise HTTPException(status_code=404, detail="Kategoriya topilmadi")
    items_count = db.query(BarItem).filter(BarItem.category_id == cat.id).count()
    if items_count > 0:
        raise HTTPException(
            status_code=400,
            detail=f"Bu kategoriyada {items_count} ta mahsulot bor. Avval ularni o'chiring yoki bo'shating",
        )
    db.delete(cat)
    db.commit()
    return {"ok": True}


@router.get("/items")
def list_items(
    db: Session = Depends(get_db),
    current_user: User = Depends(require_club_user),
):
    items = (
        db.query(BarItem)
        .options(joinedload(BarItem.category))
        .filter(BarItem.club_id == current_user.club_id)
        .order_by(BarItem.category_id, BarItem.name)
        .all()
    )
    return [
        {
            "id": i.id,
            "category_id": i.category_id,
            "category_name": i.category.name if i.category else "",
            "name": i.name,
            "group_name": i.group_name,
            "variant_label": i.variant_label,
            "barcode": i.barcode or "",
            "image_url": i.image_url,
            "cost_price": i.cost_price,
            "price": i.price,
            "profit_per_unit": i.price - i.cost_price,
            "stock_qty": i.stock_qty,
            "min_stock": i.min_stock,
            "low_stock": i.stock_qty <= i.min_stock,
            "is_active": i.is_active,
        }
        for i in items
    ]


@router.post("/items", status_code=201)
def create_item(
    data: BarItemCreate,
    db: Session = Depends(get_db),
    current_admin: User = Depends(require_admin),
):
    if not db.query(BarCategory).filter(BarCategory.id == data.category_id, BarCategory.club_id == current_admin.club_id).first():
        raise HTTPException(status_code=404, detail="Kategoriya topilmadi")
    item = BarItem(club_id=current_admin.club_id, **data.model_dump())
    db.add(item)
    db.commit()
    db.refresh(item)
    return item


@router.put("/items/{item_id}")
def update_item(
    item_id: int,
    data: BarItemUpdate,
    db: Session = Depends(get_db),
    current_admin: User = Depends(require_admin),
):
    item = (
        db.query(BarItem)
        .filter(BarItem.id == item_id, BarItem.club_id == current_admin.club_id)
        .first()
    )
    if not item:
        raise HTTPException(status_code=404, detail="Mahsulot topilmadi")
    if data.category_id is not None:
        if not db.query(BarCategory).filter(BarCategory.id == data.category_id, BarCategory.club_id == current_admin.club_id).first():
            raise HTTPException(status_code=404, detail="Kategoriya topilmadi")
    for k, v in data.model_dump(exclude_unset=True).items():
        setattr(item, k, v)
    db.commit()
    return {"ok": True}


@router.patch("/items/{item_id}/barcode")
def update_item_barcode(
    item_id: int,
    data: BarItemBarcodeUpdate,
    db: Session = Depends(get_db),
    current_user: User = Depends(require_club_user),
):
    item = (
        db.query(BarItem)
        .filter(BarItem.id == item_id, BarItem.club_id == current_user.club_id)
        .first()
    )
    if not item:
        raise HTTPException(status_code=404, detail="Mahsulot topilmadi")
    item.barcode = data.barcode.strip() if data.barcode and data.barcode.strip() else None
    db.commit()
    return {"ok": True, "barcode": item.barcode or ""}


@router.post("/items/{item_id}/stock-movement", status_code=201)
def create_stock_movement(
    item_id: int,
    data: StockMovementCreate,
    db: Session = Depends(get_db),
    current_admin: User = Depends(require_admin),
):
    item = (
        db.query(BarItem)
        .filter(BarItem.id == item_id, BarItem.club_id == current_admin.club_id)
        .first()
    )
    if not item:
        raise HTTPException(status_code=404, detail="Mahsulot topilmadi")
    if data.movement_type not in ("in", "out"):
        raise HTTPException(status_code=400, detail="Harakat turi 'in' yoki 'out' bo'lishi kerak")

    if data.movement_type == "in":
        item.stock_qty += data.quantity
        if data.unit_cost is not None:
            item.cost_price = data.unit_cost
    else:
        if item.stock_qty < data.quantity:
            raise HTTPException(status_code=400, detail=f"Omborda yetarli emas (qoldiq: {item.stock_qty})")
        item.stock_qty -= data.quantity

    mv = StockMovement(
        club_id=current_admin.club_id,
        bar_item_id=item.id,
        movement_type=data.movement_type,
        quantity=data.quantity,
        unit_cost=data.unit_cost if data.unit_cost is not None else item.cost_price,
        notes=data.notes,
        recorded_by_id=current_admin.id,
    )
    db.add(mv)
    db.commit()
    db.refresh(mv)
    log_action(db, current_admin, "Ombor harakati", f"{item.name}: {data.movement_type} {data.quantity} ta ({data.notes or ''})")
    return {"id": mv.id, "stock_qty": item.stock_qty}


@router.get("/stock-movements")
def list_stock_movements(
    db: Session = Depends(get_db),
    current_admin: User = Depends(require_admin),
):
    rows = (
        db.query(StockMovement)
        .options(joinedload(StockMovement.bar_item), joinedload(StockMovement.recorded_by))
        .filter(StockMovement.club_id == current_admin.club_id)
        .order_by(StockMovement.id.desc())
        .limit(50)
        .all()
    )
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


@router.post("/sell", status_code=201)
def sell_standalone_bar(
    data: StandaloneBarSaleRequest,
    db: Session = Depends(get_db),
    current_user: User = Depends(require_club_user),
):
    if not data.items:
        raise HTTPException(status_code=400, detail="Savat bo'sh")
    if data.payment_method not in ("cash", "card", "transfer", "debt"):
        raise HTTPException(status_code=400, detail="Noto'g'ri to'lov turi")
    if data.payment_method == "debt" and (not data.debtor_name or not data.debtor_phone):
        raise HTTPException(status_code=400, detail="Qarzga yozish uchun qarzdor ismi va telefonini kiriting")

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

    total = 0.0
    parts = []
    bar_items = []
    for cart in sorted(data.items, key=lambda c: c.bar_item_id):
        item = (
            db.query(BarItem)
            .filter(BarItem.id == cart.bar_item_id, BarItem.club_id == current_user.club_id, BarItem.is_active == True)
            .with_for_update()
            .first()
        )
        if not item:
            raise HTTPException(status_code=404, detail="Bar mahsuloti topilmadi")
        if item.stock_qty < cart.quantity:
            raise HTTPException(status_code=400, detail=f"{item.name} omborda yetarli emas (qoldiq: {item.stock_qty})")
        item.stock_qty -= cart.quantity
        line_total = item.price * cart.quantity
        total += line_total
        parts.append(f"{item.name} x{cart.quantity}")
        bar_items.append({
            "name": item.name,
            "quantity": int(cart.quantity),
            "unit_price": float(item.price),
            "total_price": float(line_total),
        })

    paid_cash = total if data.payment_method == "cash" else 0.0
    paid_card = total if data.payment_method in ("card", "transfer") else 0.0

    sale = StandaloneBarSale(
        club_id=current_user.club_id,
        shift_id=open_shift.id,
        sold_by_id=current_user.id,
        items_summary=", ".join(parts),
        bar_items_json=json.dumps(bar_items, ensure_ascii=False),
        total_amount=total,
        payment_method=data.payment_method,
        paid_cash=paid_cash,
        paid_card=paid_card,
    )
    db.add(sale)
    db.flush()

    if data.payment_method == "debt" and total > 0:
        debtor = (
            db.query(Debtor)
            .filter(Debtor.club_id == current_user.club_id, Debtor.phone == data.debtor_phone.strip())
            .first()
        )
        if debtor:
            debtor.total_debt += total
            debtor.status = "unpaid"
        else:
            debtor = Debtor(
                club_id=current_user.club_id,
                full_name=data.debtor_name.strip(),
                phone=data.debtor_phone.strip(),
                total_debt=total,
                status="unpaid",
                notes="Bar savdosi",
                created_by_id=current_user.id,
            )
            db.add(debtor)
        db.flush()
        db.add(
            DebtTransaction(
                club_id=current_user.club_id,
                debtor_id=debtor.id,
                amount=total,
                tx_type="debt",
                recorded_by_id=current_user.id,
                notes=f"Bar: {', '.join(parts)}",
            )
        )

    db.commit()
    db.refresh(sale)
    log_action(db, current_user, "Bar savdosi", f"{sale.items_summary} — {total:,.0f} so'm ({data.payment_method})")
    return {"id": sale.id, "total_amount": total, "items_summary": sale.items_summary, "bar_items": bar_items}


@router.get("/sales")
def list_standalone_sales(
    limit: int = 200,
    db: Session = Depends(get_db),
    current_user: User = Depends(require_club_user),
):
    safe_limit = max(1, min(limit, 500))
    rows = (
        db.query(StandaloneBarSale)
        .filter(StandaloneBarSale.club_id == current_user.club_id)
        .order_by(StandaloneBarSale.id.desc())
        .limit(safe_limit)
        .all()
    )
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
