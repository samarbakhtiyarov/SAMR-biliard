from datetime import datetime, timedelta
from sqlalchemy import (
    Boolean,
    Column,
    DateTime,
    Float,
    ForeignKey,
    Integer,
    String,
    Text,
    UniqueConstraint,
)
from sqlalchemy.orm import relationship

from app.config import uz_now
from app.database import Base


def utcnow():
    return uz_now()


class SaaSPlan(Base):
    __tablename__ = "saas_plans"

    id = Column(Integer, primary_key=True, index=True)
    name = Column(String(80), unique=True, nullable=False)
    monthly_price = Column(Float, default=0.0, nullable=False)
    price_per_table = Column(Float, default=50000.0, nullable=False)
    max_tables = Column(Integer, default=6, nullable=False)
    max_users = Column(Integer, default=4, nullable=False)
    allow_tuya = Column(Boolean, default=False, nullable=False)
    allow_export = Column(Boolean, default=True, nullable=False)
    description = Column(String(255), nullable=True)
    is_active = Column(Boolean, default=True, nullable=False)
    created_at = Column(DateTime, default=utcnow, nullable=False)


class Club(Base):
    __tablename__ = "clubs"

    id = Column(Integer, primary_key=True, index=True)
    club_code = Column(String(5), unique=True, index=True, nullable=False)
    name = Column(String(120), nullable=False)
    owner_phone = Column(String(32), nullable=True)
    address = Column(String(255), nullable=True)
    plan_id = Column(Integer, ForeignKey("saas_plans.id"), nullable=True)
    is_active = Column(Boolean, default=True, nullable=False)
    subscription_until = Column(DateTime, default=lambda: utcnow() + timedelta(days=30), nullable=False)
    created_at = Column(DateTime, default=utcnow, nullable=False)

    plan = relationship("SaaSPlan")



class User(Base):
    __tablename__ = "users"
    __table_args__ = (UniqueConstraint("club_id", "username", name="uq_club_username"),)

    id = Column(Integer, primary_key=True, index=True)
    club_id = Column(Integer, ForeignKey("clubs.id"), nullable=True, index=True)
    username = Column(String(64), index=True, nullable=False)
    full_name = Column(String(120), nullable=False)
    password_hash = Column(String(255), nullable=False)
    pin_hash = Column(String(255), nullable=True)
    role = Column(String(20), default="cashier", nullable=False)  # superadmin | admin | cashier
    is_active = Column(Boolean, default=True, nullable=False)
    created_at = Column(DateTime, default=utcnow, nullable=False)

    club = relationship("Club")


class Tariff(Base):
    __tablename__ = "tariffs"
    __table_args__ = (UniqueConstraint("club_id", "name", name="uq_club_tariff_name"),)

    id = Column(Integer, primary_key=True, index=True)
    club_id = Column(Integer, ForeignKey("clubs.id"), nullable=False, index=True)
    name = Column(String(80), nullable=False)
    day_rate = Column(Float, nullable=False)        # UZS per hour
    night_rate = Column(Float, nullable=False)      # UZS per hour
    day_start_hour = Column(Integer, default=8, nullable=False)
    night_start_hour = Column(Integer, default=18, nullable=False)
    weekend_rate = Column(Float, nullable=True)     # Fri-Sun UZS per hour (optional)
    min_minutes = Column(Integer, default=0, nullable=False)
    round_step_minutes = Column(Integer, default=1, nullable=False)

    tables = relationship("BilliardTable", back_populates="tariff")


class BilliardTable(Base):
    __tablename__ = "billiard_tables"
    __table_args__ = (UniqueConstraint("club_id", "name", name="uq_club_table_name"),)

    id = Column(Integer, primary_key=True, index=True)
    club_id = Column(Integer, ForeignKey("clubs.id"), nullable=False, index=True)
    name = Column(String(64), nullable=False)
    table_type = Column(String(32), default="russian", nullable=False)  # russian | pool | snooker | vip
    tariff_id = Column(Integer, ForeignKey("tariffs.id"), nullable=False)
    status = Column(String(24), default="free", nullable=False)  # free | occupied | maintenance
    relay_url = Column(String(255), nullable=True)
    relay_channel = Column(Integer, default=1, nullable=False)
    tuya_device_id = Column(String(100), nullable=True)
    tuya_switch_code = Column(String(40), default="switch_1", nullable=False)
    tuya_local_ip = Column(String(64), nullable=True)
    tuya_local_key = Column(String(64), nullable=True)
    pir_sensor_id = Column(String(80), nullable=True)
    light_on = Column(Boolean, default=False, nullable=False)
    sort_order = Column(Integer, default=0, nullable=False)

    tariff = relationship("Tariff", back_populates="tables")
    sessions = relationship("GameSession", back_populates="table")
    reservations = relationship("Reservation", back_populates="table")


class Debtor(Base):
    __tablename__ = "debtors"

    id = Column(Integer, primary_key=True, index=True)
    club_id = Column(Integer, ForeignKey("clubs.id"), nullable=False, index=True)
    full_name = Column(String(120), nullable=False)
    phone = Column(String(32), index=True, nullable=False)
    total_debt = Column(Float, default=0.0, nullable=False)
    status = Column(String(20), default="unpaid", nullable=False)  # unpaid | paid
    notes = Column(Text, nullable=True)
    created_by_id = Column(Integer, ForeignKey("users.id"), nullable=True)
    created_at = Column(DateTime, default=utcnow, nullable=False)


    transactions = relationship("DebtTransaction", back_populates="debtor", cascade="all, delete-orphan")


class DebtTransaction(Base):
    __tablename__ = "debt_transactions"

    id = Column(Integer, primary_key=True, index=True)
    club_id = Column(Integer, ForeignKey("clubs.id"), nullable=False, index=True)
    debtor_id = Column(Integer, ForeignKey("debtors.id"), nullable=False)
    session_id = Column(Integer, ForeignKey("game_sessions.id"), nullable=True)
    shift_id = Column(Integer, ForeignKey("cash_shifts.id"), nullable=True, index=True)
    amount = Column(Float, nullable=False)
    tx_type = Column(String(20), nullable=False, index=True)  # debt | payment
    payment_method = Column(String(24), nullable=True)  # cash | card | transfer
    recorded_by_id = Column(Integer, ForeignKey("users.id"), nullable=True)
    notes = Column(Text, nullable=True)
    created_at = Column(DateTime, default=utcnow, nullable=False)


    debtor = relationship("Debtor", back_populates="transactions")


class CashShift(Base):
    __tablename__ = "cash_shifts"

    id = Column(Integer, primary_key=True, index=True)
    club_id = Column(Integer, ForeignKey("clubs.id"), nullable=False, index=True)
    opened_by_id = Column(Integer, ForeignKey("users.id"), nullable=False)
    closed_by_id = Column(Integer, ForeignKey("users.id"), nullable=True)
    opened_at = Column(DateTime, default=utcnow, nullable=False)
    closed_at = Column(DateTime, nullable=True)
    opening_cash = Column(Float, default=0.0, nullable=False)
    closing_cash = Column(Float, nullable=True)
    status = Column(String(20), default="open", nullable=False, index=True)  # open | closed
    notes = Column(Text, nullable=True)

    opened_by = relationship("User", foreign_keys=[opened_by_id])
    closed_by = relationship("User", foreign_keys=[closed_by_id])
    sessions = relationship("GameSession", back_populates="shift")


class GameSession(Base):
    __tablename__ = "game_sessions"

    id = Column(Integer, primary_key=True, index=True)
    club_id = Column(Integer, ForeignKey("clubs.id"), nullable=False, index=True)
    table_id = Column(Integer, ForeignKey("billiard_tables.id"), nullable=False, index=True)
    shift_id = Column(Integer, ForeignKey("cash_shifts.id"), nullable=True, index=True)
    started_by_id = Column(Integer, ForeignKey("users.id"), nullable=False)
    started_at = Column(DateTime, default=utcnow, nullable=False)
    ended_at = Column(DateTime, nullable=True, index=True)
    mode = Column(String(24), default="open", nullable=False)  # open | fixed_minutes
    target_minutes = Column(Integer, nullable=True)
    status = Column(String(24), default="active", nullable=False, index=True)  # active | completed | cancelled

    table_amount = Column(Float, default=0.0, nullable=False)
    bar_amount = Column(Float, default=0.0, nullable=False)
    discount_amount = Column(Float, default=0.0, nullable=False)
    total_amount = Column(Float, default=0.0, nullable=False)

    payment_method = Column(String(24), nullable=True)  # cash | card | transfer | debt
    paid_cash = Column(Float, default=0.0, nullable=False)
    paid_card = Column(Float, default=0.0, nullable=False)
    notes = Column(Text, nullable=True)
    losses_json = Column(Text, default="[]", nullable=False)

    table = relationship("BilliardTable", back_populates="sessions")
    shift = relationship("CashShift", back_populates="sessions")
    started_by = relationship("User")
    bar_orders = relationship("SessionBarOrder", back_populates="session", cascade="all, delete-orphan")


class BarCategory(Base):
    __tablename__ = "bar_categories"
    __table_args__ = (UniqueConstraint("club_id", "name", name="uq_club_bar_cat"),)

    id = Column(Integer, primary_key=True, index=True)
    club_id = Column(Integer, ForeignKey("clubs.id"), nullable=False, index=True)
    name = Column(String(80), nullable=False)
    image_url = Column(String(255), nullable=True)

    items = relationship("BarItem", back_populates="category")


class BarItem(Base):
    __tablename__ = "bar_items"

    id = Column(Integer, primary_key=True, index=True)
    club_id = Column(Integer, ForeignKey("clubs.id"), nullable=False, index=True)
    category_id = Column(Integer, ForeignKey("bar_categories.id"), nullable=False)
    name = Column(String(120), nullable=False)
    group_name = Column(String(120), nullable=True)
    variant_label = Column(String(60), nullable=True)
    barcode = Column(String(64), nullable=True, index=True)
    image_url = Column(String(255), nullable=True)
    cost_price = Column(Float, default=0.0, nullable=False)
    price = Column(Float, nullable=False)
    stock_qty = Column(Integer, default=100, nullable=False)
    min_stock = Column(Integer, default=10, nullable=False)
    is_active = Column(Boolean, default=True, nullable=False)

    category = relationship("BarCategory", back_populates="items")


class StockMovement(Base):
    __tablename__ = "stock_movements"

    id = Column(Integer, primary_key=True, index=True)
    club_id = Column(Integer, ForeignKey("clubs.id"), nullable=False, index=True)
    bar_item_id = Column(Integer, ForeignKey("bar_items.id"), nullable=False)
    movement_type = Column(String(16), nullable=False)  # in | out
    quantity = Column(Integer, nullable=False)
    unit_cost = Column(Float, nullable=True)
    notes = Column(Text, nullable=True)
    recorded_by_id = Column(Integer, ForeignKey("users.id"), nullable=True)
    created_at = Column(DateTime, default=utcnow, nullable=False)


    bar_item = relationship("BarItem")
    recorded_by = relationship("User")


class SessionBarOrder(Base):
    __tablename__ = "session_bar_orders"

    id = Column(Integer, primary_key=True, index=True)
    session_id = Column(Integer, ForeignKey("game_sessions.id"), nullable=False)
    bar_item_id = Column(Integer, ForeignKey("bar_items.id"), nullable=False)
    quantity = Column(Integer, default=1, nullable=False)
    unit_price = Column(Float, nullable=False)
    total_price = Column(Float, nullable=False)
    ordered_at = Column(DateTime, default=utcnow, nullable=False)

    session = relationship("GameSession", back_populates="bar_orders")
    bar_item = relationship("BarItem")


class StandaloneBarSale(Base):
    __tablename__ = "standalone_bar_sales"

    id = Column(Integer, primary_key=True, index=True)
    club_id = Column(Integer, ForeignKey("clubs.id"), nullable=False, index=True)
    shift_id = Column(Integer, ForeignKey("cash_shifts.id"), nullable=True, index=True)
    sold_by_id = Column(Integer, ForeignKey("users.id"), nullable=False)
    items_summary = Column(Text, nullable=False)
    bar_items_json = Column(Text, nullable=True)
    total_amount = Column(Float, nullable=False)
    payment_method = Column(String(24), default="cash", nullable=False)
    paid_cash = Column(Float, default=0.0, nullable=False)
    paid_card = Column(Float, default=0.0, nullable=False)
    created_at = Column(DateTime, default=utcnow, nullable=False, index=True)


class Reservation(Base):
    __tablename__ = "reservations"

    id = Column(Integer, primary_key=True, index=True)
    club_id = Column(Integer, ForeignKey("clubs.id"), nullable=False, index=True)
    table_id = Column(Integer, ForeignKey("billiard_tables.id"), nullable=False)
    customer_name = Column(String(120), nullable=False)
    phone = Column(String(32), nullable=False)
    reserved_for = Column(DateTime, nullable=False)
    duration_minutes = Column(Integer, default=60, nullable=False)
    prepayment = Column(Float, default=0.0, nullable=False)
    status = Column(String(24), default="confirmed", nullable=False)
    notes = Column(Text, nullable=True)
    created_at = Column(DateTime, default=utcnow, nullable=False)


    table = relationship("BilliardTable", back_populates="reservations")


class TuyaConfig(Base):
    __tablename__ = "tuya_config"

    id = Column(Integer, primary_key=True, index=True)
    club_id = Column(Integer, ForeignKey("clubs.id"), unique=True, nullable=False, index=True)
    access_id = Column(String(120), default="", nullable=False)
    access_secret = Column(String(120), default="", nullable=False)
    region_url = Column(String(120), default="https://openapi.tuyaeu.com", nullable=False)
    is_enabled = Column(Boolean, default=False, nullable=False)
    heartbeat_enabled = Column(Boolean, default=True, nullable=False)
    owner_telegram_bot_token = Column(String(255), nullable=True)
    owner_telegram_chat_id = Column(String(64), nullable=True)


class AntiTheftAlert(Base):
    __tablename__ = "anti_theft_alerts"

    id = Column(Integer, primary_key=True, index=True)
    club_id = Column(Integer, ForeignKey("clubs.id"), nullable=False, index=True)
    table_id = Column(Integer, ForeignKey("billiard_tables.id"), nullable=True)
    alert_type = Column(String(40), nullable=False)  # unauthorized_light | dark_play | suspicious_cancel
    message = Column(Text, nullable=False)
    is_resolved = Column(Boolean, default=False, nullable=False)
    created_at = Column(DateTime, default=utcnow, nullable=False)

    table = relationship("BilliardTable")


class ReceiptConfig(Base):
    __tablename__ = "receipt_config"

    id = Column(Integer, primary_key=True, index=True)
    club_id = Column(Integer, ForeignKey("clubs.id"), unique=True, nullable=False, index=True)
    paper_width = Column(String(10), default="80mm", nullable=False)  # 80mm | 58mm
    auto_open = Column(Boolean, default=True, nullable=False)
    auto_print = Column(Boolean, default=False, nullable=False)
    printer_name = Column(String(120), default="Standart USB / Brauzer printer", nullable=False)
    header_text = Column(String(255), default="", nullable=False)
    footer_text = Column(String(255), default="Tashrifingiz uchun rahmat!", nullable=False)


class RelayLog(Base):
    __tablename__ = "relay_logs"

    id = Column(Integer, primary_key=True, index=True)
    club_id = Column(Integer, ForeignKey("clubs.id"), nullable=False, index=True)
    table_id = Column(Integer, ForeignKey("billiard_tables.id"), nullable=False)
    action = Column(String(10), nullable=False)  # ON | OFF
    trigger = Column(String(32), nullable=False)  # session_start | session_stop | manual
    success = Column(Boolean, default=True, nullable=False)
    message = Column(String(255), nullable=False)
    created_at = Column(DateTime, default=utcnow, nullable=False)



class AuditLog(Base):
    __tablename__ = "audit_logs"

    id = Column(Integer, primary_key=True, index=True)
    club_id = Column(Integer, ForeignKey("clubs.id"), nullable=True, index=True)
    user_id = Column(Integer, ForeignKey("users.id"), nullable=True)
    user_name = Column(String(120), nullable=False)
    user_role = Column(String(24), nullable=False)
    action = Column(String(80), nullable=False, index=True)
    details = Column(Text, default="", nullable=False)
    created_at = Column(DateTime, default=utcnow, nullable=False, index=True)


class BillingConfig(Base):
    __tablename__ = "billing_config"

    id = Column(Integer, primary_key=True, index=True)
    card_number = Column(String(32), default="8600 0000 0000 0000", nullable=False)
    card_holder = Column(String(120), default="SAMR Biliard", nullable=False)
    click_merchant_id = Column(String(64), default="", nullable=False)
    click_service_id = Column(String(64), default="", nullable=False)
    click_secret_key = Column(String(128), default="", nullable=False)
    payme_merchant_id = Column(String(64), default="", nullable=False)
    payme_key = Column(String(128), default="", nullable=False)
    tezcheck_token = Column(String(255), default="", nullable=False)
    tezcheck_cash_desk_code = Column(String(64), default="", nullable=False)
    tezcheck_webhook_secret = Column(String(128), default="", nullable=False)
    updated_at = Column(DateTime, default=utcnow, nullable=False)


class SaaSPayment(Base):
    __tablename__ = "saas_payments"

    id = Column(Integer, primary_key=True, index=True)
    club_id = Column(Integer, ForeignKey("clubs.id"), nullable=False, index=True)
    invoice_code = Column(String(40), unique=True, index=True, nullable=False)
    amount = Column(Float, nullable=False)
    months = Column(Integer, default=1, nullable=False)
    days_added = Column(Integer, default=30, nullable=False)
    provider = Column(String(24), default="card_transfer", nullable=False)  # click | payme | card_transfer | manual
    status = Column(String(20), default="pending", nullable=False)  # pending | paid | rejected
    external_tx_id = Column(String(120), nullable=True)
    payment_url = Column(String(512), nullable=True)
    note = Column(String(255), nullable=True)
    created_at = Column(DateTime, default=utcnow, nullable=False)
    paid_at = Column(DateTime, nullable=True)

    club = relationship("Club")


class BackupConfig(Base):
    __tablename__ = "backup_config"

    id = Column(Integer, primary_key=True, index=True)
    telegram_bot_token = Column(String(255), default="", nullable=False)
    telegram_chat_id = Column(String(64), default="", nullable=False)
    auto_backup_enabled = Column(Boolean, default=False, nullable=False)
    backup_sync_key = Column(String(128), default="", nullable=False)
    last_backup_at = Column(DateTime, nullable=True)
    last_backup_status = Column(String(255), default="", nullable=False)


class CashExpense(Base):
    __tablename__ = "cash_expenses"

    id = Column(Integer, primary_key=True, index=True)
    club_id = Column(Integer, ForeignKey("clubs.id"), nullable=False, index=True)
    shift_id = Column(Integer, ForeignKey("cash_shifts.id"), nullable=False, index=True)
    recorded_by_id = Column(Integer, ForeignKey("users.id"), nullable=False)
    amount = Column(Float, nullable=False)
    reason = Column(String(255), nullable=False)
    created_at = Column(DateTime, default=utcnow, nullable=False)

    recorded_by = relationship("User")


class VipCustomer(Base):
    __tablename__ = "vip_customers"
    __table_args__ = (UniqueConstraint("club_id", "phone", name="uq_club_vip_phone"),)

    id = Column(Integer, primary_key=True, index=True)
    club_id = Column(Integer, ForeignKey("clubs.id"), nullable=False, index=True)
    full_name = Column(String(120), nullable=False)
    phone = Column(String(32), nullable=False)
    discount_percent = Column(Float, default=10.0, nullable=False)
    card_code = Column(String(32), nullable=True)
    notes = Column(String(255), nullable=True)
    visits_count = Column(Integer, default=0, nullable=False)
    total_spent = Column(Float, default=0.0, nullable=False)
    is_active = Column(Boolean, default=True, nullable=False)
    created_at = Column(DateTime, default=utcnow, nullable=False)


class PublicLead(Base):
    __tablename__ = "public_leads"

    id = Column(Integer, primary_key=True, index=True)
    product = Column(String(60), default="SAMR Biliard", nullable=False)
    name = Column(String(120), nullable=False)
    phone = Column(String(32), nullable=False)
    tables_count = Column(Integer, default=4, nullable=False)
    status = Column(String(24), default="new", nullable=False)  # new | contacted | connected
    created_at = Column(DateTime, default=utcnow, nullable=False)


class CashierRelease(Base):
    __tablename__ = "cashier_releases"

    id = Column(Integer, primary_key=True, index=True)
    version = Column(String(32), default="1.1.0", nullable=False)
    min_version = Column(String(32), default="1.0.0", nullable=False)
    notes = Column(Text, default="", nullable=False)
    download_url = Column(String(500), default="", nullable=False)
    sha256 = Column(String(128), default="", nullable=False)
    updated_at = Column(DateTime, default=utcnow, onupdate=utcnow, nullable=False)
