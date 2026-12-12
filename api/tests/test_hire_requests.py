"""
Hiring a chosen worker sends them a request; the job is theirs only once they
accept it. Nobody is booked for work they never agreed to.
"""

import pytest
from sqlalchemy import delete, select

from app.db.session import SessionLocal
from app.models import Job, JobEvent, JobOffer, Notification, WorkerProfile, WorkerSkill
from app.models.enums import IdentityStatus, Role
from tests.test_media_endpoints import auth, client
from tests.test_registration import JOB, cleanup, make_user


async def setup_pair() -> tuple[str, str, str]:
    """An approved customer and an approved, available plumber nearby."""
    customer = await make_user(Role.CUSTOMER, status=IdentityStatus.APPROVED)
    worker = await make_user(Role.CUSTOMER, status=IdentityStatus.APPROVED)
    async with client() as c:
        res = await c.post(
            "/api/v1/workers/me/profile",
            headers=auth(worker),
            json={
                "headline": "Plumber",
                "base_lat": -6.771,
                "base_lng": 39.262,
                "service_slugs": ["plumbing"],
            },
        )
        assert res.status_code == 200, res.text
        profile_id = res.json()["id"]
        res = await c.patch(
            "/api/v1/workers/me/availability",
            headers=auth(worker),
            json={"availability": "available"},
        )
        assert res.status_code == 200, res.text
    return customer, worker, profile_id


async def teardown(customer: str, worker: str) -> None:
    async with SessionLocal() as db:
        jobs = list(await db.scalars(select(Job.id).where(Job.customer_id == customer)))
        profiles = list(
            await db.scalars(select(WorkerProfile.id).where(WorkerProfile.user_id == worker))
        )
        await db.execute(delete(JobOffer).where(JobOffer.job_id.in_(jobs)))
        await db.execute(delete(JobEvent).where(JobEvent.job_id.in_(jobs)))
        await db.execute(delete(Notification).where(Notification.data["job_id"].as_string().in_(jobs)))
        await db.execute(delete(Job).where(Job.id.in_(jobs)))
        await db.execute(delete(WorkerSkill).where(WorkerSkill.worker_id.in_(profiles)))
        await db.execute(delete(WorkerProfile).where(WorkerProfile.id.in_(profiles)))
        await db.commit()
    await cleanup(customer, worker)


async def titles(user_id: str) -> list[str]:
    async with SessionLocal() as db:
        return list(await db.scalars(select(Notification.title).where(Notification.user_id == user_id)))


@pytest.mark.asyncio
async def test_a_hire_request_waits_for_the_worker_to_accept():
    customer, worker, profile_id = await setup_pair()
    try:
        async with client() as c:
            res = await c.post(
                "/api/v1/jobs",
                headers=auth(customer),
                json={**JOB, "preferred_worker_id": profile_id},
            )
            assert res.status_code == 201, res.text
            job = res.json()
            # Asked, not booked.
            assert job["status"] == "bidding"
            assert job["worker"] is None

            inbox = (await c.get("/api/v1/jobs/offers/mine", headers=auth(worker))).json()
            assert len(inbox) == 1
            request = inbox[0]
            assert request["direct"] is True
            assert request["task"] == "Leak repair"
            assert request["customer_name"] == "Registration Test"
            assert request["window_seconds"] == 600
            assert any("Hire request" in t for t in await titles(worker))

            # The customer can see who they are waiting on, and cannot pile on.
            seen = (await c.get(f"/api/v1/jobs/{job['id']}/offer", headers=auth(customer))).json()
            assert seen["worker_id"] == profile_id
            again = await c.post(f"/api/v1/jobs/{job['id']}/assign/{profile_id}", headers=auth(customer))
            assert again.status_code == 409

            res = await c.post(f"/api/v1/jobs/{job['id']}/offer/accept", headers=auth(worker))
            assert res.status_code == 200, res.text
            accepted = res.json()
            assert accepted["status"] == "worker_selected"
            assert accepted["agreed_price"] > 0
            assert any("accepted your request" in t for t in await titles(customer))
            assert (await c.get("/api/v1/jobs/offers/mine", headers=auth(worker))).json() == []
    finally:
        await teardown(customer, worker)


@pytest.mark.asyncio
async def test_a_declined_request_tells_the_customer_and_leaves_the_job_open():
    customer, worker, profile_id = await setup_pair()
    try:
        async with client() as c:
            job = (
                await c.post(
                    "/api/v1/jobs",
                    headers=auth(customer),
                    json={**JOB, "preferred_worker_id": profile_id},
                )
            ).json()
            res = await c.post(
                f"/api/v1/jobs/{job['id']}/offer/decline",
                headers=auth(worker),
                json={"reason": "Too far today"},
            )
            assert res.status_code == 200, res.text
            after = (await c.get(f"/api/v1/jobs/{job['id']}", headers=auth(customer))).json()
            assert after["status"] == "bidding"
            assert after["worker"] is None
            assert any("can't take it" in t for t in await titles(customer))
            # The reason the worker gave reaches the customer.
            notes = (await c.get("/api/v1/me/notifications", headers=auth(customer))).json()
            assert any('They said: "Too far today"' in n["body"] for n in notes)
            assert (await c.get("/api/v1/jobs/offers/mine", headers=auth(worker))).json() == []
    finally:
        await teardown(customer, worker)
