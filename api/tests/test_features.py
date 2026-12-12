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
    # Shared development database: leave the switches as they were found.
    await clear()
    assert current.enabled("web.enabled") is False
    assert current.enabled("mobile.enabled") is True, "one switch is not all of them"


@pytest.mark.anyio
async def test_throwing_some_switches_leaves_the_others_alone():
    await clear()
    async with SessionLocal() as db:
        await features.set_many(db, {"web.workers": False, "web.jobs": False})
        await db.commit()
        current = await features.load(db)

    # Shared development database: without this the web app's Jobs and
    # Workers pages read "This page is closed" after every test run.
    await clear()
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


@pytest.mark.asyncio
async def test_closing_the_web_signs_out_customers_on_the_website_only():
    """
    With the website switched off, the site's customers and workers are
    refused — with a header the site acts on — while the phone apps and staff
    carry on as normal.
    """
    from app.models.enums import IdentityStatus, Role
    from tests.test_media_endpoints import auth, client
    from tests.test_registration import cleanup, make_user

    customer = await make_user(Role.CUSTOMER, status=IdentityStatus.APPROVED)
    admin = await make_user(Role.ADMIN, status=IdentityStatus.APPROVED)
    web = {"x-kazi-client": "web"}
    try:
        async with SessionLocal() as db:
            await features.set_many(db, {"web.enabled": False})
            await db.commit()
        async with client() as c:
            r = await c.get("/api/v1/me/notifications/unread", headers={**auth(customer), **web})
            assert r.status_code == 403
            assert r.headers["x-kazi-closed"] == "web"
            # Signing in afresh on the website is refused too.
            r = await c.post("/api/v1/auth/phone/start", headers=web, json={"phone": "+255700000123"})
            assert r.status_code == 403
            # The app is a different surface and stays open.
            r = await c.get("/api/v1/me/notifications/unread", headers=auth(customer))
            assert r.status_code == 200
            # Staff are never locked out of switching it back on.
            r = await c.get("/api/v1/me/notifications/unread", headers={**auth(admin), **web})
            assert r.status_code == 200
    finally:
        async with SessionLocal() as db:
            await features.set_many(db, {"web.enabled": True})
            await db.commit()
        await cleanup(customer, admin)

    async with client() as c:
        r = await c.get("/api/v1/me/notifications/unread", headers={**auth(customer), **web})
    assert r.status_code in (200, 401)  # open again (the account is gone now)
