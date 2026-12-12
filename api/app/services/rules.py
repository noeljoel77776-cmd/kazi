"""
Business rules an administrator can change without a deploy.

The fee KAZI takes, how long a worker has to answer, how far dispatch reaches —
these are operating decisions, not code. They live in one settings row with
defaults here, and like the feature switches they fail safe: if the row cannot
be read the defaults apply rather than the product stopping.

`cached()` serves the synchronous corners (the matching engine scores workers
without a database handle); it holds whatever was last loaded or saved in this
process, and every request that acts on these rules loads them first.
"""

from __future__ import annotations

import logging
from dataclasses import asdict, dataclass, replace

from sqlalchemy.ext.asyncio import AsyncSession

from app.core.config import settings
from app.models import PlatformSetting

log = logging.getLogger(__name__)

SETTINGS_KEY = "rules"


@dataclass(frozen=True, slots=True)
class Rules:
    #: Share of the job price KAZI keeps, 0–0.3.
    platform_fee_rate: float = settings.platform_fee_rate
    #: How long a worker has to answer a hire request a customer sent by name.
    hire_request_minutes: int = 10
    #: How long a worker has to answer an automatic dispatch offer.
    offer_seconds: int = 45
    #: Beyond this a worker is never dispatched, whatever their own radius.
    max_dispatch_km: float = 25.0
    #: How many nearby workers a bid request is pushed to.
    bid_invite_limit: int = 10
    #: How long past the arrive-by time a worker has before the job is taken
    #: off them and offered to someone else nearby.
    arrival_grace_minutes: int = 20
    #: How close (metres) a worker's phone must be to the job's pin to mark
    #: "arrived" or "started". Stops a job being ticked through to completed
    #: by someone who never went.
    arrival_radius_m: int = 300
    #: KAZI Pro, in shillings, by the week or the month: a worker pays this
    #: instead of a commission on each job. Priced to pay for itself after a
    #: job or two, so taking it is an easy yes. (Customers pay no fees.)
    pro_weekly_price: int = 2_500
    pro_monthly_price: int = 8_000
    #: Free days on someone's first plan, before the first charge; 0 for none.
    plan_trial_days: int = 7
    #: A banner shown across the site and app; empty for none.
    notice: str = ""
    #: "info", "warning" or "danger".
    notice_tone: str = "info"


LIMITS: dict[str, tuple[float, float]] = {
    "platform_fee_rate": (0.0, 0.3),
    "hire_request_minutes": (1, 120),
    "offer_seconds": (15, 600),
    "max_dispatch_km": (1, 200),
    "bid_invite_limit": (1, 100),
    "arrival_grace_minutes": (5, 180),
    "arrival_radius_m": (50, 2000),
    "pro_weekly_price": (0, 1_000_000),
    "pro_monthly_price": (0, 1_000_000),
    "plan_trial_days": (0, 60),
}

_current = Rules()


def cached() -> Rules:
    return _current


def _merge(raw: dict) -> Rules:
    base = Rules()
    clean: dict = {}
    for key, value in raw.items():
        if not hasattr(base, key):
            continue
        default = getattr(base, key)
        try:
            if isinstance(default, bool):
                continue
            if isinstance(default, int):
                value = int(value)
            elif isinstance(default, float):
                value = float(value)
            else:
                value = str(value)
        except (TypeError, ValueError):
            continue
        if key in LIMITS:
            lo, hi = LIMITS[key]
            if not lo <= value <= hi:
                continue
        clean[key] = value
    return replace(base, **clean)


async def load(db: AsyncSession) -> Rules:
    global _current
    try:
        row = await db.get(PlatformSetting, SETTINGS_KEY)
    except Exception:
        log.exception("could not read business rules; using defaults")
        return _current
    _current = _merge(row.value if row and isinstance(row.value, dict) else {})
    return _current


async def save(db: AsyncSession, changes: dict) -> Rules:
    """Validates and stores changes. Raises ValueError naming the first bad value."""
    global _current
    current = await load(db)
    for key, value in changes.items():
        if not hasattr(current, key):
            raise ValueError(f"Unknown setting: {key}")
        if key in LIMITS:
            lo, hi = LIMITS[key]
            try:
                number = float(value)
            except (TypeError, ValueError):
                raise ValueError(f"{key} must be a number") from None
            if not lo <= number <= hi:
                raise ValueError(f"{key} must be between {lo:g} and {hi:g}")
    if "notice_tone" in changes and changes["notice_tone"] not in {"info", "warning", "danger"}:
        raise ValueError("notice_tone must be info, warning or danger")
    merged = _merge({**asdict(current), **changes})
    row = await db.get(PlatformSetting, SETTINGS_KEY)
    if row is None:
        db.add(PlatformSetting(key=SETTINGS_KEY, value=asdict(merged)))
    else:
        row.value = asdict(merged)
    _current = merged
    return merged
