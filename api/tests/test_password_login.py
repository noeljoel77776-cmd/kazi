"""
Email and password sign-in for staff.

A password is guessable in a way a one-time code is not, so the things worth
pinning are the ones that keep it from being guessed or used to learn who holds
an account.
"""

import uuid

import pytest
from httpx import ASGITransport, AsyncClient
from sqlalchemy import delete, select

from app.api.v1.auth import MAX_PASSWORD_ATTEMPTS
from app.core.security import hash_secret
from app.db.session import SessionLocal
from app.main import app
from app.models import AuditLog, RefreshToken, User
from app.models.enums import AccountStatus, Role

PASSWORD = "a-long-enough-password"


async def make_staff(**kw) -> tuple[str, str]:
    email = f"{uuid.uuid4().hex[:10]}@kazi.co.tz"
    async with SessionLocal() as db:
        user = User(
            email=email,
            full_name="Test Staff",
            roles=[Role.ADMIN.value],
            password_hash=hash_secret(PASSWORD),
            **kw,
        )
        db.add(user)
        await db.commit()
        return email, user.id


async def remove(user_id: str):
    async with SessionLocal() as db:
        await db.execute(delete(AuditLog).where(AuditLog.actor_id == user_id))
        await db.execute(delete(RefreshToken).where(RefreshToken.user_id == user_id))
        await db.execute(delete(User).where(User.id == user_id))
        await db.commit()


async def login(email: str, password: str):
    transport = ASGITransport(app=app)
    async with AsyncClient(transport=transport, base_url="http://test") as client:
        return await client.post(
            "/api/v1/auth/password", json={"email": email, "password": password}
        )


@pytest.mark.anyio
async def test_correct_credentials_issue_a_session():
    email, uid = await make_staff()
    res = await login(email, PASSWORD)
    assert res.status_code == 200
    assert res.json()["access_token"]
    await remove(uid)


@pytest.mark.anyio
async def test_an_unknown_address_and_a_wrong_password_are_indistinguishable():
    email, uid = await make_staff()
    wrong = await login(email, "not-the-password")
    unknown = await login("nobody@kazi.co.tz", "not-the-password")

    assert wrong.status_code == unknown.status_code == 401
    # Different messages would turn this endpoint into a way to find out which
    # addresses hold accounts.
    assert wrong.json()["detail"] == unknown.json()["detail"]
    await remove(uid)


@pytest.mark.anyio
async def test_repeated_failures_lock_the_account_and_a_good_password_stops_working():
    email, uid = await make_staff()
    for _ in range(MAX_PASSWORD_ATTEMPTS):
        assert (await login(email, "wrong")).status_code == 401

    locked = await login(email, PASSWORD)
    assert locked.status_code == 429, "the right password must not open a locked account"
    await remove(uid)


@pytest.mark.anyio
async def test_a_success_clears_the_failure_count():
    email, uid = await make_staff()
    for _ in range(MAX_PASSWORD_ATTEMPTS - 1):
        await login(email, "wrong")

    assert (await login(email, PASSWORD)).status_code == 200

    async with SessionLocal() as db:
        user = await db.get(User, uid)
        assert user.failed_logins == 0, "a near miss must not linger"
    await remove(uid)


@pytest.mark.anyio
async def test_an_account_without_a_password_cannot_use_this_route():
    # Customers sign in with a phone code; having no password must read as
    # "wrong credentials", not as a hint that the account exists.
    async with SessionLocal() as db:
        user = User(email=f"{uuid.uuid4().hex[:8]}@x.tz", full_name="Customer",
                    roles=[Role.CUSTOMER.value])
        db.add(user)
        await db.commit()
        uid, email = user.id, user.email

    res = await login(email, PASSWORD)
    assert res.status_code == 401
    await remove(uid)


@pytest.mark.anyio
async def test_a_suspended_account_is_refused_even_with_the_right_password():
    email, uid = await make_staff(status=AccountStatus.SUSPENDED)
    res = await login(email, PASSWORD)
    assert res.status_code == 403
    await remove(uid)
