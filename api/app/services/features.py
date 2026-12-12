"""
Feature switches an administrator can throw without a deploy.

Two rules shape everything here.

**Fail open.** If the setting cannot be read, the feature is on. A switch that
takes the product down when its own storage hiccups is worse than no switch.

**Staff are never locked out.** Disabling the web is exactly the action that
would otherwise strand the only person who can re-enable it, so the gate always
lets an agent or an administrator through. A kill switch you cannot undo is a
trap, not a control.
"""

from __future__ import annotations

import logging
import time
from dataclasses import dataclass

from sqlalchemy import select
from sqlalchemy.ext.asyncio import AsyncSession

from app.models import PlatformSetting

log = logging.getLogger(__name__)

#: Every switch, with the value it takes when nobody has said otherwise.
#: Anything not listed here cannot be set — a typo in a key would otherwise
#: create a switch that reads as "off" and nothing could ever turn back on.
DEFAULTS: dict[str, bool] = {
    # Whole surfaces.
    "web.enabled": True,
    "mobile.enabled": True,
    # Individual pages, for taking one thing down without the rest.
    "web.workers": True,
    "web.jobs": True,
    "web.post_job": True,
    "mobile.workers": True,
    "mobile.jobs": True,
    "mobile.post_job": True,
    # Ways in.
    "auth.social": True,
    "auth.password": True,
}

#: Written to a single settings row rather than one row per switch: the whole
#: set is read together on every client start, so one read beats a dozen.
SETTINGS_KEY = "features"


@dataclass(frozen=True, slots=True)
class Features:
    values: dict[str, bool]

    def enabled(self, key: str) -> bool:
        # Unknown keys are on. A client asking about a switch this server has
        # never heard of is a version skew, not a reason to hide a page.
        return self.values.get(key, True)


async def load(db: AsyncSession) -> Features:
    """Current switches, defaults filled in for anything unset."""
    values = dict(DEFAULTS)
    try:
        row = await db.get(PlatformSetting, SETTINGS_KEY)
    except Exception:  # storage trouble must not take the product down
        log.exception("could not read feature switches; leaving everything on")
        return Features(values)

    if row and isinstance(row.value, dict):
        for key, value in row.value.items():
            if key in DEFAULTS and isinstance(value, bool):
                values[key] = value
    return Features(values)


#: (read at, switches) — so a gate on every request is not a query on every
#: request. A switch thrown in another process is seen within this many seconds.
_CACHE_SECONDS = 5.0
_cached: tuple[float, Features] | None = None


async def current(db: AsyncSession) -> Features:
    """`load`, remembered for a few seconds."""
    global _cached
    now = time.monotonic()
    if _cached is None or now - _cached[0] > _CACHE_SECONDS:
        _cached = (now, await load(db))
    return _cached[1]


async def set_many(db: AsyncSession, changes: dict[str, bool]) -> Features:
    """
    Applies a set of changes, ignoring keys this server does not define.

    Returns the full set afterwards so a caller never has to guess what the
    combined state is.
    """
    unknown = set(changes) - set(DEFAULTS)
    if unknown:
        raise ValueError(f"Unknown switches: {', '.join(sorted(unknown))}")

    row = await db.get(PlatformSetting, SETTINGS_KEY)
    current = dict(row.value) if row and isinstance(row.value, dict) else {}
    current.update({k: bool(v) for k, v in changes.items()})

    if row is None:
        db.add(PlatformSetting(key=SETTINGS_KEY, value=current))
    else:
        # Reassigned rather than mutated: SQLAlchemy does not track edits made
        # inside a JSON column in place.
        row.value = current

    values = dict(DEFAULTS)
    values.update({k: v for k, v in current.items() if k in DEFAULTS})
    global _cached
    _cached = None  # this process sees its own change at once
    return Features(values)
