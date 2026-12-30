from datetime import datetime
from typing import Optional
from pydantic import BaseModel, Field


class LoginRequest(BaseModel):
    club_code: str
    username: str
    password: str


class PinLoginRequest(BaseModel):
    club_code: str
    pin: str


class UserCreate(BaseModel):
    username: str
    full_name: str
    password: str
    pin: Optional[str] = None
    role: str = "cashier"


class UserOut(BaseModel):
    id: int
    club_id: Optional[int] = None
    club_code: Optional[str] = None
    club_name: Optional[str] = None
    username: str
    full_name: str
    role: str
    is_active: bool
    has_pin: bool = False
    subscription_expired: bool = False
    subscription_days_left: Optional[int] = None

    model_config = {"from_attributes": True}


class TariffCreate(BaseModel):
    name: str
    day_rate: float = Field(gt=0)
    night_rate: float = Field(gt=0)
    day_start_hour: int = Field(default=8, ge=0, le=23)
    night_start_hour: int = Field(default=18, ge=0, le=23)
    weekend_rate: Optional[float] = Field(default=None, ge=0)
    min_minutes: int = Field(default=0, ge=0)
    round_step_minutes: int = Field(default=1, ge=1)


class TariffOut(TariffCreate):
    id: int

    model_config = {"from_attributes": True}


class TableCreate(BaseModel):
    name: str
    table_type: str = "russian"
    tariff_id: int
    relay_url: Optional[str] = None
    relay_channel: int = 1
    tuya_device_id: Optional[str] = None
    tuya_switch_code: str = "switch_1"
    tuya_local_ip: Optional[str] = None
    tuya_local_key: Optional[str] = None
    pir_sensor_id: Optional[str] = None
    sort_order: int = 0


class TableUpdate(BaseModel):
    name: Optional[str] = None
    table_type: Optional[str] = None
    tariff_id: Optional[int] = None
    status: Optional[str] = None
    relay_url: Optional[str] = None
    relay_channel: Optional[int] = None
    tuya_device_id: Optional[str] = None
    tuya_switch_code: Optional[str] = None
    tuya_local_ip: Optional[str] = None
    tuya_local_key: Optional[str] = None
    pir_sensor_id: Optional[str] = None
    sort_order: Optional[int] = None


class SessionStartRequest(BaseModel):
    mode: str = "open"  # open | fixed_minutes
    target_minutes: Optional[int] = None
    started_at: Optional[datetime] = None
    notes: Optional[str] = None


class SessionStopRequest(BaseModel):
    payment_method: str = "cash"  # cash | card | transfer | debt
    paid_cash: Optional[float] = None
    paid_card: Optional[float] = None
    extra_discount: float = Field(default=0.0, ge=0.0)
    vip_customer_id: Optional[int] = None
    debtor_name: Optional[str] = None
    debtor_phone: Optional[str] = None
    ended_at: Optional[datetime] = None
    notes: Optional[str] = None


class SessionTransferRequest(BaseModel):
    target_table_id: int


class CancelSessionRequest(BaseModel):
    reason: Optional[str] = None


class BarOrderCreate(BaseModel):
    bar_item_id: int
    quantity: int = Field(default=1, ge=1)


class BarOrderOut(BaseModel):
    id: int
    bar_item_id: int
    item_name: str
    quantity: int
    unit_price: float
    total_price: float
    ordered_at: datetime


class BarCategoryCreate(BaseModel):
    name: str
    image_url: Optional[str] = None


class BarCategoryUpdate(BaseModel):
    name: Optional[str] = None
    image_url: Optional[str] = None


class BarItemCreate(BaseModel):
    category_id: int
    name: str
    group_name: Optional[str] = None
    variant_label: Optional[str] = None
    barcode: Optional[str] = None
    image_url: Optional[str] = None
    cost_price: float = Field(default=0.0, ge=0.0)
    price: float = Field(gt=0)
    stock_qty: int = Field(default=100, ge=0)
    min_stock: int = Field(default=10, ge=0)


class BarItemUpdate(BaseModel):
    category_id: Optional[int] = None
    name: Optional[str] = None
    group_name: Optional[str] = None
    variant_label: Optional[str] = None
    barcode: Optional[str] = None
    image_url: Optional[str] = None
    cost_price: Optional[float] = Field(default=None, ge=0.0)
    price: Optional[float] = Field(default=None, gt=0)
    stock_qty: Optional[int] = Field(default=None, ge=0)
    min_stock: Optional[int] = Field(default=None, ge=0)
    is_active: Optional[bool] = None


class CustomerCreate(BaseModel):
    full_name: str
    phone: str
    discount_percent: float = Field(default=0.0, ge=0.0, le=100.0)
    notes: Optional[str] = None


class CustomerUpdate(BaseModel):
    full_name: Optional[str] = None
    phone: Optional[str] = None
    discount_percent: Optional[float] = Field(default=None, ge=0.0, le=100.0)
    bonus_balance: Optional[float] = Field(default=None, ge=0.0)
    notes: Optional[str] = None


class ReservationCreate(BaseModel):
    table_id: int
    customer_name: str
    phone: str
    reserved_for: datetime
    duration_minutes: int = Field(default=60, ge=15)
    prepayment: float = Field(default=0.0, ge=0.0)
    notes: Optional[str] = None


class ReservationStatusUpdate(BaseModel):
    status: str  # confirmed | seated | cancelled | no_show


class ShiftOpenRequest(BaseModel):
    opening_cash: float = Field(default=0.0, ge=0.0)
    notes: Optional[str] = None


class ShiftCloseRequest(BaseModel):
    closing_cash: float = Field(ge=0.0)
    notes: Optional[str] = None
