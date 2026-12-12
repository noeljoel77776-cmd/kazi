"""
The registration check: a citizenship document and a home location, approved
by an administrator, before an account may hire or work.
"""

import uuid

import pytest
from sqlalchemy import delete, select

from app.db.session import SessionLocal
from app.models import AccountVerification, Address, AuditLog, MediaAsset, Notification, User
from app.models.enums import IdentityStatus, Role
from app.services import storage
from tests.test_media_endpoints import PDF, auth, client, upload


JOB = {
    "description": "Fix a tap",
    "service_slug": "plumbing",
    "task": "Leak repair",
    "estimated_duration": "1 hour",
    "budget_min": 1000,
    "budget_max": 2000,
    "lat": -6.77,
    "lng": 39.26,
    "address_label": "Home",
    "mode": "bid",
    "scheduled_for": "2099-01-01T09:00:00Z",
}


async def make_user(*roles: Role, status: IdentityStatus = IdentityStatus.UNSUBMITTED) -> str:
    async with SessionLocal() as db:
        user = User(
            phone=f"+2557{uuid.uuid4().int % 100_000_000:08d}",
            full_name="Registration Test",
            roles=[r.value for r in (roles or (Role.CUSTOMER,))],
            identity_status=status,
        )
        db.add(user)
        await db.commit()
        return user.id


async def cleanup(*ids: str) -> None:
    async with SessionLocal() as db:
        await db.execute(delete(AccountVerification).where(AccountVerification.user_id.in_(ids)))
        await db.execute(delete(Address).where(Address.user_id.in_(ids)))
        await db.execute(delete(Notification).where(Notification.user_id.in_(ids)))
        await db.execute(delete(AuditLog).where(AuditLog.actor_id.in_(ids)))
        for row in await db.scalars(select(MediaAsset).where(MediaAsset.owner_id.in_(ids))):
            await storage.get_backend(row.backend).delete(key=row.storage_key)
        await db.execute(delete(MediaAsset).where(MediaAsset.owner_id.in_(ids)))
        await db.execute(delete(User).where(User.id.in_(ids)))
        await db.commit()


def registration(doc_id: str, **over) -> dict:
    body = {
        "intent": "hire",
        "document_type": "national_id",
        "document_media_id": doc_id,
        "lat": -6.7712,
        "lng": 39.2655,
        "gps_lat": -6.7714,
        "gps_lng": 39.2651,
        "accuracy_m": 18,
        "place_label": "Mikocheni B",
    }
    body.update(over)
    return body


@pytest.mark.asyncio
async def test_an_unverified_account_cannot_post_a_job():
    uid = await make_user()
    async with client() as c:
        res = await c.post("/api/v1/jobs", headers=auth(uid), json=JOB)
    assert res.status_code == 403
    assert "verified" in res.json()["detail"]
    await cleanup(uid)


@pytest.mark.asyncio
async def test_an_unverified_account_cannot_become_a_worker():
    uid = await make_user()
    async with client() as c:
        res = await c.post(
            "/api/v1/workers/me/profile",
            headers=auth(uid),
            json={"headline": "Plumber", "base_lat": -6.77, "base_lng": 39.26, "skills": ["plumbing"]},
        )
    assert res.status_code == 403
    await cleanup(uid)


@pytest.mark.asyncio
async def test_registration_requires_the_device_location():
    uid = await make_user()
    async with client() as c:
        doc = (await upload(c, uid, "verification_document", PDF, "id.pdf")).json()
        body = registration(doc["id"])
        del body["gps_lat"], body["gps_lng"]
        res = await c.post("/api/v1/me/registration", headers=auth(uid), json=body)
    assert res.status_code == 422
    await cleanup(uid)


@pytest.mark.asyncio
async def test_a_home_outside_tanzania_is_refused():
    uid = await make_user()
    async with client() as c:
        doc = (await upload(c, uid, "verification_document", PDF, "id.pdf")).json()
        res = await c.post(
            "/api/v1/me/registration", headers=auth(uid), json=registration(doc["id"], lat=51.5, lng=-0.12)
        )
    assert res.status_code == 422
    await cleanup(uid)


@pytest.mark.asyncio
async def test_submit_review_and_approve_unlocks_hiring():
    uid = await make_user()
    admin = await make_user(Role.ADMIN, status=IdentityStatus.APPROVED)
    async with client() as c:
        doc = (await upload(c, uid, "verification_document", PDF, "id.pdf")).json()
        res = await c.post("/api/v1/me/registration", headers=auth(uid), json=registration(doc["id"]))
        assert res.status_code == 200
        assert res.json()["identity_status"] == "pending"

        # Pending is still not enough to hire.
        assert (await c.post("/api/v1/jobs", headers=auth(uid), json=JOB)).status_code == 403
        # And a second submission while one is under review is refused.
        again = await c.post("/api/v1/me/registration", headers=auth(uid), json=registration(doc["id"]))
        assert again.status_code == 409

        # The pin became their default home address.
        addrs = (await c.get("/api/v1/me/addresses", headers=auth(uid))).json()
        assert any(a["label"] == "Home" and a["is_default"] for a in addrs)

        queue = (await c.get("/api/v1/admin/registrations", headers=auth(admin))).json()
        mine = next(r for r in queue if r["user_id"] == uid)
        assert mine["document_url"] and mine["document_type"] == "national_id"

        # A customer cannot see the queue or approve anyone.
        assert (await c.get("/api/v1/admin/registrations", headers=auth(uid))).status_code == 403

        ok = await c.post(f"/api/v1/admin/registrations/{mine['id']}/approve", headers=auth(admin))
        assert ok.status_code == 200
        me = (await c.get("/api/v1/auth/me", headers=auth(uid))).json()
        assert me["identity_status"] == "approved"
    await cleanup(uid, admin)


@pytest.mark.asyncio
async def test_rejection_carries_a_reason_and_allows_resubmission():
    uid = await make_user()
    admin = await make_user(Role.ADMIN, status=IdentityStatus.APPROVED)
    async with client() as c:
        doc = (await upload(c, uid, "verification_document", PDF, "id.pdf")).json()
        await c.post("/api/v1/me/registration", headers=auth(uid), json=registration(doc["id"]))
        queue = (await c.get("/api/v1/admin/registrations", headers=auth(admin))).json()
        rid = next(r["id"] for r in queue if r["user_id"] == uid)
        res = await c.post(
            f"/api/v1/admin/registrations/{rid}/reject",
            headers=auth(admin),
            json={"reason": "The photo is too blurry to read."},
        )
        assert res.status_code == 200
        me = (await c.get("/api/v1/auth/me", headers=auth(uid))).json()
        assert me["identity_status"] == "rejected"
        assert "blurry" in me["identity_note"]

        doc2 = (await upload(c, uid, "verification_document", PDF + b"2", "id2.pdf")).json()
        again = await c.post("/api/v1/me/registration", headers=auth(uid), json=registration(doc2["id"]))
        assert again.status_code == 200
    await cleanup(uid, admin)


def test_staff_can_never_hire_or_work():
    """Agents and admins run KAZI: the gate refuses them even when approved."""
    from fastapi import HTTPException

    from app.core.deps import require_verified

    for role in (Role.AGENT, Role.ADMIN):
        staff = User(full_name="Staff", roles=[role.value], identity_status=IdentityStatus.APPROVED)
        with pytest.raises(HTTPException) as exc:
            require_verified(staff)
        assert exc.value.status_code == 403
        assert "Staff" in exc.value.detail

    customer = User(full_name="New", roles=[Role.CUSTOMER.value], identity_status=IdentityStatus.PENDING)
    with pytest.raises(HTTPException) as exc:
        require_verified(customer)
    assert exc.value.status_code == 403
