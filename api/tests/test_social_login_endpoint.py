"""
What /auth/social does once a token has been verified.

The verification itself is covered in test_social_auth; this is the other half:
which account you end up in. Getting it wrong either strands people with a
second account or, worse, signs them into someone else's — so linking is only
ever done on an email the provider says it verified.

Runs against the real database, with verification stubbed, because the
link-or-create decision is a query, not a pure function.
"""

import uuid
from dataclasses import replace

import pytest
from httpx import ASGITransport, AsyncClient
from sqlalchemy import delete, select

from app.db.session import SessionLocal
from app.main import app
from app.models import AuditLog, RefreshToken, SocialIdentity, User
from app.models.enums import AuthProvider
from app.services import social_auth
from app.services.social_auth import SocialProfile


def profile(**kw) -> SocialProfile:
    base = SocialProfile(
        provider=AuthProvider.GOOGLE,
        subject=f"sub-{uuid.uuid4().hex[:12]}",
        email=f"{uuid.uuid4().hex[:10]}@example.com",
        email_verified=True,
        full_name="Rehema Mushi",
    )
    return replace(base, **kw)


@pytest.fixture
def as_profile(monkeypatch):
    def use(p: SocialProfile):
        monkeypatch.setattr(social_auth, "verify", lambda provider, token: p)
        return p

    return use


async def post_social(token: str = "x" * 32, full_name: str | None = None):
    transport = ASGITransport(app=app)
    async with AsyncClient(transport=transport, base_url="http://test") as client:
        return await client.post(
            "/api/v1/auth/social",
            json={
                "provider": "google",
                "id_token": token,
                **({"full_name": full_name} if full_name else {}),
            },
        )


async def cleanup(subject: str):
    """
    Removes the account a test created.

    Audit rows and refresh tokens go first: `audit_logs.actor_id` deliberately
    has no cascade, so the trail survives its actor and a bare user delete is
    refused. That is the schema working as intended, not an obstacle to route
    around.
    """
    async with SessionLocal() as db:
        row = await db.scalar(
            select(SocialIdentity).where(SocialIdentity.subject == subject)
        )
        if row is None:
            return
        uid = row.user_id
        await db.execute(delete(AuditLog).where(AuditLog.actor_id == uid))
        await db.execute(delete(RefreshToken).where(RefreshToken.user_id == uid))
        await db.execute(delete(SocialIdentity).where(SocialIdentity.user_id == uid))
        await db.execute(delete(User).where(User.id == uid))
        await db.commit()


@pytest.mark.anyio
async def test_a_new_provider_account_creates_a_user_with_no_phone(as_profile):
    p = as_profile(profile())
    res = await post_social()
    assert res.status_code == 200, res.text
    assert res.json()["access_token"]

    async with SessionLocal() as db:
        identity = await db.scalar(
            select(SocialIdentity).where(SocialIdentity.subject == p.subject)
        )
        assert identity is not None
        user = await db.get(User, identity.user_id)
        # No number yet: the app asks for one when a job needs someone
        # reachable, not as a toll on the way in.
        assert user.phone is None
        assert user.email == p.email
    await cleanup(p.subject)


@pytest.mark.anyio
async def test_signing_in_again_reuses_the_same_account(as_profile):
    p = as_profile(profile())
    first = await post_social()
    second = await post_social()
    assert first.status_code == second.status_code == 200

    async with SessionLocal() as db:
        rows = list(
            await db.scalars(
                select(SocialIdentity).where(SocialIdentity.subject == p.subject)
            )
        )
        assert len(rows) == 1, "a second sign-in must not fork the account"
    await cleanup(p.subject)


@pytest.mark.anyio
async def test_a_verified_email_links_to_the_account_that_already_has_it(as_profile):
    first = as_profile(profile())
    await post_social()

    async with SessionLocal() as db:
        identity = await db.scalar(
            select(SocialIdentity).where(SocialIdentity.subject == first.subject)
        )
        original_user = identity.user_id

    # The same person comes back through Apple, with the same verified email.
    second = as_profile(
        profile(provider=AuthProvider.APPLE, email=first.email, email_verified=True)
    )
    res = await post_social()
    assert res.status_code == 200

    async with SessionLocal() as db:
        linked = await db.scalar(
            select(SocialIdentity).where(SocialIdentity.subject == second.subject)
        )
        assert linked.user_id == original_user, "both providers should be one person"

    await cleanup(first.subject)
    await cleanup(second.subject)


@pytest.mark.anyio
async def test_an_unverified_email_never_links_to_an_existing_account(as_profile):
    owner = as_profile(profile())
    await post_social()

    async with SessionLocal() as db:
        identity = await db.scalar(
            select(SocialIdentity).where(SocialIdentity.subject == owner.subject)
        )
        owner_user = identity.user_id

    # An attacker mints a token claiming the same address, unverified.
    attacker = as_profile(
        profile(provider=AuthProvider.APPLE, email=owner.email, email_verified=False)
    )
    res = await post_social()
    assert res.status_code == 200

    async with SessionLocal() as db:
        got = await db.scalar(
            select(SocialIdentity).where(SocialIdentity.subject == attacker.subject)
        )
        assert got.user_id != owner_user, (
            "linking on an unverified email is account takeover"
        )

    await cleanup(owner.subject)
    await cleanup(attacker.subject)


@pytest.mark.anyio
async def test_the_new_account_can_read_itself(as_profile):
    """`/auth/me` has to serialise a user with no phone, or sign-in succeeds
    and the very next call fails."""
    p = as_profile(profile())
    token = (await post_social()).json()["access_token"]

    transport = ASGITransport(app=app)
    async with AsyncClient(transport=transport, base_url="http://test") as client:
        me = await client.get(
            "/api/v1/auth/me", headers={"authorization": f"Bearer {token}"}
        )
    assert me.status_code == 200, me.text
    assert me.json()["phone"] is None
    assert me.json()["email"] == p.email
    await cleanup(p.subject)


@pytest.mark.anyio
async def test_a_rejected_token_is_a_401(monkeypatch):
    def refuse(provider, token):
        raise social_auth.SocialAuthError("That sign-in could not be verified")

    monkeypatch.setattr(social_auth, "verify", refuse)
    res = await post_social()
    assert res.status_code == 401
