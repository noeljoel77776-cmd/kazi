"""
The feature switches, and the two rules that make them safe to hand someone.

Fail open, and never let a switch remove the way to un-throw it.
"""

import pytest
from sqlalchemy import delete

from app.db.session import SessionLocal
from app.models import PlatformSetting
from app.services import features


async def clear():
    async with SessionLocal() as db:
        await db.execute(
            delete(PlatformSetting).where(PlatformSetting.key == features.SETTINGS_KEY)
        )
        await db.commit()


@pytest.mark.anyio
async def test_everything_is_on_when_nothing_has_been_set():
    await clear()
    async with SessionLocal() as db:
        current = await features.load(db)
    assert all(current.values.values()), "an untouched platform is fully open"


@pytest.mark.anyio
async def test_a_switch_survives_being_read_back():
    await clear()
    async with SessionLocal() as db:
        await features.set_many(db, {"web.enabled": False})
        await db.commit()

    async with SessionLocal() as db:
        current = await features.load(db)
    assert current.enabled("web.enabled") is False
    assert current.enabled("mobile.enabled") is True, "one switch is not all of them"


@pytest.mark.anyio
async def test_throwing_some_switches_leaves_the_others_alone():
    await clear()
    async with SessionLocal() as db:
        await features.set_many(db, {"web.workers": False, "web.jobs": False})
        await db.commit()
        current = await features.load(db)

    assert current.enabled("web.workers") is False
    assert current.enabled("web.jobs") is False
    assert current.enabled("web.enabled") is True, "the site itself stays open"


@pytest.mark.anyio
async def test_an_unknown_switch_is_refused():
    # Otherwise a typo creates a switch that reads as off and that nothing can
    # ever turn back on.
    async with SessionLocal() as db:
        with pytest.raises(ValueError, match="Unknown"):
            await features.set_many(db, {"web.enabledd": False})


def test_an_unknown_key_reads_as_on():
    # A client asking about a switch this server has never heard of is a
    # version skew, not a reason to hide a page.
    assert features.Features({}).enabled("something.new") is True


def test_every_default_is_on():
    # A switch that ships off is a feature nobody can find and nobody
    # remembers to enable.
    assert all(features.DEFAULTS.values())
