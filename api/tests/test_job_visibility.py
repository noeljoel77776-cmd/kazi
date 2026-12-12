"""
A worker sees the work that is theirs to take — their skills, their area —
and nothing else.
"""

import pytest
from sqlalchemy import delete, select

from app.db.session import SessionLocal
from app.models import WorkerProfile, WorkerSkill
from app.models.enums import IdentityStatus, Role
from tests.test_hire_requests import setup_pair, teardown
from tests.test_media_endpoints import auth, client
from tests.test_registration import JOB, cleanup, make_user


@pytest.mark.asyncio
async def test_a_worker_opens_jobs_in_their_trade_but_not_others():
    customer, plumber, _ = await setup_pair()
    gardener = await make_user(Role.CUSTOMER, status=IdentityStatus.APPROVED)
    try:
        async with client() as c:
            res = await c.post(
                "/api/v1/workers/me/profile",
                headers=auth(gardener),
                json={"headline": "Gardener", "base_lat": -6.771, "base_lng": 39.262, "service_slugs": ["gardening"]},
            )
            assert res.status_code == 200, res.text
            job = (await c.post("/api/v1/jobs", headers=auth(customer), json=JOB)).json()  # plumbing, open for bids

            # On the plumber's board, so they can open it — it was a 403 before.
            assert job["id"] in [j["id"] for j in (await c.get("/api/v1/jobs/open", headers=auth(plumber))).json()]
            assert (await c.get(f"/api/v1/jobs/{job['id']}", headers=auth(plumber))).status_code == 200
            # Not the gardener's trade: not on their board, and closed to them.
            assert job["id"] not in [j["id"] for j in (await c.get("/api/v1/jobs/open", headers=auth(gardener))).json()]
            assert (await c.get(f"/api/v1/jobs/{job['id']}", headers=auth(gardener))).status_code == 403
    finally:
        async with SessionLocal() as db:
            ids = list(await db.scalars(select(WorkerProfile.id).where(WorkerProfile.user_id == gardener)))
            await db.execute(delete(WorkerSkill).where(WorkerSkill.worker_id.in_(ids)))
            await db.execute(delete(WorkerProfile).where(WorkerProfile.id.in_(ids)))
            await db.commit()
        await cleanup(gardener)
        await teardown(customer, plumber)
