"""
A suspended worker is told why, stops receiving work at once, and can still
read their account — not left signed out with no explanation.
"""

import pytest
from sqlalchemy import select

from app.db.session import SessionLocal
from app.models import Bid, Notification
from app.models.enums import BidStatus, IdentityStatus, NotificationChannel, Role
from tests.test_hire_requests import setup_pair, teardown
from tests.test_media_endpoints import auth, client
from tests.test_registration import JOB, cleanup, make_user

BID = {"amount": 1800, "estimated_duration": "1 hour", "message": "On my way"}


@pytest.mark.asyncio
async def test_a_suspended_worker_is_told_why_and_gets_no_more_work():
    customer, worker, profile_id = await setup_pair()
    agent = await make_user(Role.AGENT, status=IdentityStatus.APPROVED)
    try:
        async with client() as c:
            job = (await c.post("/api/v1/jobs", headers=auth(customer), json=JOB)).json()
            assert (await c.post(f"/api/v1/jobs/{job['id']}/bids", headers=auth(worker), json=BID)).status_code == 201

            r = await c.post(f"/api/v1/agent/users/{worker}/suspend", headers=auth(agent), json={"reason": "Repeated no-shows"})
            assert r.status_code == 200, r.text

            # Their open bid is gone from the customer's job.
            async with SessionLocal() as db:
                status = await db.scalar(select(Bid.status).where(Bid.job_id == job["id"], Bid.worker_user_id == worker))
                assert status is BidStatus.WITHDRAWN
                pushed = await db.scalar(
                    select(Notification).where(
                        Notification.user_id == worker,
                        Notification.channel == NotificationChannel.PUSH,
                        Notification.title == "Account suspended",
                    )
                )
                assert pushed is not None and "Repeated no-shows" in pushed.body

            # Still signed in, and can read why.
            me = (await c.get("/api/v1/auth/me", headers=auth(worker))).json()
            assert me["suspended_reason"] == "Repeated no-shows"
            notes = (await c.get("/api/v1/me/notifications", headers=auth(worker))).json()
            assert any(n["title"] == "Account suspended" for n in notes)

            # No new work: no bids, no going available — each says why.
            job2 = (await c.post("/api/v1/jobs", headers=auth(customer), json=JOB)).json()
            r = await c.post(f"/api/v1/jobs/{job2['id']}/bids", headers=auth(worker), json=BID)
            assert r.status_code == 403 and "Repeated no-shows" in r.json()["detail"]
            r = await c.patch("/api/v1/workers/me/availability", headers=auth(worker), json={"availability": "available"})
            assert r.status_code == 403
            # Not offered to customers either.
            listed = (await c.get("/api/v1/workers")).json()
            assert all(w["id"] != profile_id for w in listed)

            # Reinstated: work again.
            assert (await c.post(f"/api/v1/agent/users/{worker}/reinstate", headers=auth(agent))).status_code == 200
            assert (await c.post(f"/api/v1/jobs/{job2['id']}/bids", headers=auth(worker), json=BID)).status_code == 201
    finally:
        await cleanup(agent)
        await teardown(customer, worker)
