from fastapi import APIRouter, Depends, HTTPException
from pydantic import BaseModel
from sqlalchemy.orm import Session

from app.auth import require_admin, require_club_user
from app.database import get_db
from app.models import ReceiptConfig, User

router = APIRouter(prefix="/api/receipt-config", tags=["Chek va Printer Sozlamalari"])


class ReceiptConfigUpdate(BaseModel):
    paper_width: str = "80mm"
    auto_open: bool = True
    auto_print: bool = False
    printer_name: str = "Standart USB / Brauzer printer"
    header_text: str = ""
    footer_text: str = "Tashrifingiz uchun rahmat!"


def serialize_cfg(cfg: ReceiptConfig | None) -> dict:
    if not cfg:
        return {
            "paper_width": "80mm",
            "auto_open": True,
            "auto_print": False,
            "printer_name": "Standart USB / Brauzer printer",
            "header_text": "",
            "footer_text": "Tashrifingiz uchun rahmat!",
        }
    return {
        "paper_width": cfg.paper_width,
        "auto_open": cfg.auto_open,
        "auto_print": cfg.auto_print,
        "printer_name": cfg.printer_name,
        "header_text": cfg.header_text,
        "footer_text": cfg.footer_text,
    }


@router.get("")
def get_receipt_config(
    db: Session = Depends(get_db),
    current_user: User = Depends(require_club_user),
):
    cfg = db.query(ReceiptConfig).filter(ReceiptConfig.club_id == current_user.club_id).first()
    return serialize_cfg(cfg)


@router.put("")
def update_receipt_config(
    data: ReceiptConfigUpdate,
    db: Session = Depends(get_db),
    current_admin: User = Depends(require_admin),
):
    if data.paper_width not in ("80mm", "58mm"):
        raise HTTPException(status_code=400, detail="Qog'oz o'lchami 80mm yoki 58mm bo'lishi kerak")
    cfg = db.query(ReceiptConfig).filter(ReceiptConfig.club_id == current_admin.club_id).first()
    if not cfg:
        cfg = ReceiptConfig(club_id=current_admin.club_id, **data.model_dump())
        db.add(cfg)
    else:
        for k, v in data.model_dump().items():
            setattr(cfg, k, v)
    db.commit()
    db.refresh(cfg)
    return serialize_cfg(cfg)
