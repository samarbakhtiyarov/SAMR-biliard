from datetime import datetime, timedelta
from typing import Tuple
from app.models import Tariff


def is_day_hour(hour: int, day_start: int, night_start: int) -> bool:
    if day_start < night_start:
        return day_start <= hour < night_start
    return hour >= day_start or hour < night_start


def calculate_table_charge(
    started_at: datetime,
    ended_at: datetime,
    tariff: Tariff,
) -> Tuple[int, float]:
    """
    Calculate elapsed minutes and total table charge in UZS,
    respecting local day/night hourly rates, per-second precision, and optional min_minutes.
    """
    if ended_at <= started_at:
        return 0, 0.0

    elapsed_seconds = int((ended_at - started_at).total_seconds())
    raw_minutes = elapsed_seconds // 60
    min_secs = (tariff.min_minutes or 0) * 60
    billable_seconds = max(elapsed_seconds, min_secs)

    if tariff.round_step_minutes > 1:
        step_secs = tariff.round_step_minutes * 60
        billable_seconds = ((billable_seconds + step_secs - 1) // step_secs) * step_secs

    # Sum exact charge across hour boundaries (capped at 72h safety)
    billable_seconds = min(billable_seconds, 3600 * 72)
    total = 0.0
    cursor = started_at
    remaining = billable_seconds

    while remaining > 0:
        next_hour = cursor.replace(minute=0, second=0, microsecond=0) + timedelta(hours=1)
        secs_in_this_hour = min(remaining, max(1, int((next_hour - cursor).total_seconds())))
        is_day = is_day_hour(cursor.hour, tariff.day_start_hour, tariff.night_start_hour)
        base_rate = tariff.day_rate if is_day else tariff.night_rate
        # Fri (4), Sat (5), Sun (6) use weekend_rate if configured
        if getattr(tariff, "weekend_rate", None) and tariff.weekend_rate > 0 and cursor.weekday() in (4, 5, 6):
            rate = max(base_rate, float(tariff.weekend_rate)) if not is_day else float(tariff.weekend_rate)
        else:
            rate = base_rate
        total += (secs_in_this_hour / 3600.0) * rate
        cursor += timedelta(seconds=secs_in_this_hour)
        remaining -= secs_in_this_hour

    # Round to nearest 100 UZS for clean cash handling
    rounded_total = float(round(total / 100.0) * 100)
    return raw_minutes, rounded_total


def summarize_bar_orders(orders) -> list[dict]:
    """Group session bar orders by (item name, unit_price) for receipt display."""
    grouped: dict[tuple[str, float], dict] = {}
    for o in orders:
        name = o.bar_item.name if o.bar_item else "Tovar"
        unit_price = float(o.unit_price or (o.bar_item.price if o.bar_item else 0) or 0)
        qty = int(o.quantity or 0)
        line_total = float(o.total_price or (unit_price * qty))
        key = (name, unit_price)
        if key not in grouped:
            grouped[key] = {
                "name": name,
                "quantity": 0,
                "unit_price": unit_price,
                "total_price": 0.0,
            }
        grouped[key]["quantity"] += qty
        grouped[key]["total_price"] += line_total
    return list(grouped.values())
