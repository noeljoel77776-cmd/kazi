"""
The admin console's write actions: each does what it says, tells the person
affected, and refuses what would break the rules.
"""

import pytest
from sqlalchemy import delete, select

from app.core.security import hash_secret
from app.db.session import SessionLocal
from app.models import AuditLog, Notification, PlatformSetting, RefreshToken, Service, ServiceTask, User
from app.models.enums import AccountStatus, IdentityStatus, Role
from app.services import rules
from tests.test_media_endpoints import auth, client
from tests.test_registration import cleanup, make_user


async def make_admin() -> str:
    return await make_user(Role.ADMIN, status=IdentityStatus.APPROVED)


@pytest.mark.asyncio
async def test_staff_and_marketplace_roles_never_mix():
    admin = await make_admin()
    person = await make_user(Role.CUSTOMER, status=IdentityStatus.APPROVED)
    try:
        async with client() as c:
            mixed = await c.patch(f"/api/v1/admin/users/{person}/roles", headers=auth(admin), json={"roles": ["customer", "agent"]})
            assert mixed.status_code == 409
            ok = await c.patch(f"/api/v1/admin/users/{person}/roles", headers=auth(admin), json={"roles": ["agent"]})
            assert ok.status_code == 200 and ok.json()["roles"] == ["agent"]
            # Now staff, they cannot post a job.
            job = await c.post("/api/v1/jobs", headers=auth(person), json={})
            assert job.status_code in (403, 422)
            from tests.test_registration import JOB
            job = await c.post("/api/v1/jobs", headers=auth(person), json=JOB)
            assert job.status_code == 403
            assert "Staff" in job.json()["detail"]
    finally:
        await cleanup(person, admin)


@pytest.mark.asyncio
async def test_suspending_stops_trading_but_lets_the_person_read_why():
    admin = await make_admin()
    person = await make_user(Role.CUSTOMER, status=IdentityStatus.APPROVED)
    from datetime import UTC, datetime, timedelta

    async with SessionLocal() as db:
        db.add(RefreshToken(user_id=person, token_hash=hash_secret("x")[:64], expires_at=datetime.now(UTC) + timedelta(days=5)))
        await db.commit()
    try:
        async with client() as c:
            short = await c.post(f"/api/v1/admin/people/{person}/suspend", headers=auth(admin), json={"reason": "x"})
            assert short.status_code == 422
            res = await c.post(f"/api/v1/admin/people/{person}/suspend", headers=auth(admin), json={"reason": "Fake bookings"})
            assert res.status_code == 200
            # Still signed in, read-only: they can see why …
            me = (await c.get("/api/v1/auth/me", headers=auth(person))).json()
            assert me["status"] == "suspended" and me["suspended_reason"] == "Fake bookings"
            assert (await c.get("/api/v1/me/addresses", headers=auth(person))).status_code == 200
            # … but cannot post work, and are told the reason.
            blocked = await c.post("/api/v1/jobs", headers=auth(person), json={})
            assert blocked.status_code == 403 and "Fake bookings" in blocked.json()["detail"]
            detail = (await c.get(f"/api/v1/admin/people/{person}", headers=auth(admin))).json()
            assert detail["user"]["status"] == "suspended"
            assert (await c.post(f"/api/v1/admin/people/{person}/reinstate", headers=auth(admin))).status_code == 200
        async with SessionLocal() as db:
            titles = list(await db.scalars(select(Notification.title).where(Notification.user_id == person)))
            assert "Account suspended" in titles and "Account restored" in titles
            assert (await db.get(User, person)).status is AccountStatus.ACTIVE
    finally:
        async with SessionLocal() as db:
            await db.execute(delete(RefreshToken).where(RefreshToken.user_id == person))
            await db.commit()
        await cleanup(person, admin)


@pytest.mark.asyncio
async def test_an_admin_adds_a_service_and_its_tasks():
    admin = await make_admin()
    service_id = None
    try:
        async with client() as c:
            res = await c.post("/api/v1/admin/catalog", headers=auth(admin),
                               json={"name_en": "Test Painting", "name_sw": "Kupaka Rangi Jaribio", "base_price": 20000})
            assert res.status_code == 201, res.text
            service_id = res.json()["id"]
            again = await c.post("/api/v1/admin/catalog", headers=auth(admin),
                                 json={"name_en": "Test Painting", "name_sw": "x y", "base_price": 1})
            assert again.status_code == 409
            bad = await c.post(f"/api/v1/admin/catalog/{service_id}/tasks", headers=auth(admin),
                               json={"name_en": "One room", "name_sw": "Chumba kimoja", "typical_duration": "1 day", "price_min": 50000, "price_max": 10000})
            assert bad.status_code == 422
            res = await c.post(f"/api/v1/admin/catalog/{service_id}/tasks", headers=auth(admin),
                               json={"name_en": "One room", "name_sw": "Chumba kimoja", "typical_duration": "1 day", "price_min": 30000, "price_max": 60000})
            assert res.status_code == 201 and len(res.json()["tasks"]) == 1
            res = await c.put(f"/api/v1/admin/catalog/{service_id}", headers=auth(admin), json={"base_price": 25000, "active": False})
            assert res.json()["base_price"] == 25000 and res.json()["active"] is False
    finally:
        async with SessionLocal() as db:
            if service_id:
                await db.execute(delete(ServiceTask).where(ServiceTask.service_id == service_id))
                await db.execute(delete(Service).where(Service.id == service_id))
            await db.commit()
        await cleanup(admin)


@pytest.mark.asyncio
async def test_business_rules_are_validated_and_applied():
    admin = await make_admin()
    async with SessionLocal() as db:
        before = await db.get(PlatformSetting, rules.SETTINGS_KEY)
        saved = dict(before.value) if before else None
    try:
        async with client() as c:
            too_high = await c.put("/api/v1/admin/rules", headers=auth(admin), json={"platform_fee_rate": 0.9})
            assert too_high.status_code == 400
            res = await c.put("/api/v1/admin/rules", headers=auth(admin),
                              json={"platform_fee_rate": 0.1, "notice": "Maintenance tonight", "notice_tone": "warning"})
            assert res.status_code == 200
            assert rules.cached().platform_fee_rate == 0.1
            notice = (await c.get("/api/v1/platform/notice")).json()
            assert notice == {"message": "Maintenance tonight", "tone": "warning"}
            from app.api.v1.payments import platform_fee
            assert platform_fee(10000) == 1000
    finally:
        async with SessionLocal() as db:
            row = await db.get(PlatformSetting, rules.SETTINGS_KEY)
            if saved is None and row is not None:
                await db.delete(row)
            elif row is not None:
                row.value = saved
            await db.commit()
            await rules.load(db)
        await cleanup(admin)


@pytest.mark.asyncio
async def test_customers_cannot_use_the_console():
    person = await make_user(Role.CUSTOMER, status=IdentityStatus.APPROVED)
    try:
        async with client() as c:
            for path in ("/api/v1/admin/overview", "/api/v1/admin/people", "/api/v1/admin/payouts", "/api/v1/admin/rules"):
                assert (await c.get(path, headers=auth(person))).status_code == 403
    finally:
        await cleanup(person)


def test_csv_cells_cannot_run_as_formulas():
    import csv
    import io

    from app.api.v1.admin_console import _SafeWriter

    buf = io.StringIO()
    _SafeWriter(csv.writer(buf)).writerow(["=HYPERLINK(\"x\")", "@SUM(1)", "+255712345678", "-5000", "Amina", 12])
    row = next(csv.reader(io.StringIO(buf.getvalue())))
    assert row == ["'=HYPERLINK(\"x\")", "'@SUM(1)", "+255712345678", "-5000", "Amina", "12"]


@pytest.mark.asyncio
async def test_an_administrator_cannot_remove_their_own_admin_role():
    acting = await make_admin()
    try:
        async with client() as c:
            res = await c.patch(f"/api/v1/admin/users/{acting}/roles", headers=auth(acting), json={"roles": ["agent"]})
            assert res.status_code == 409
    finally:
        await cleanup(acting)


@pytest.mark.asyncio
async def test_agents_work_the_queues_but_not_the_money():
    agent = await make_user(Role.AGENT, status=IdentityStatus.APPROVED)
    try:
        async with client() as c:
            h = auth(agent)
            for path in ("/api/v1/admin/queues", "/api/v1/admin/registrations", "/api/v1/admin/complaints",
                         "/api/v1/admin/disputes", "/api/v1/admin/reviews", "/api/v1/admin/fraud-alerts"):
                assert (await c.get(path, headers=h)).status_code == 200, path
            for path in ("/api/v1/admin/overview", "/api/v1/admin/payments", "/api/v1/admin/payouts",
                         "/api/v1/admin/people", "/api/v1/admin/rules", "/api/v1/admin/staff"):
                assert (await c.get(path, headers=h)).status_code == 403, path
            queues = (await c.get("/api/v1/admin/queues", headers=h)).json()
            assert {"registrations", "disputes", "complaints", "fraud_alerts"} <= queues.keys()
    finally:
        await cleanup(agent)
