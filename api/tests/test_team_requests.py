"""
A customer asks for several people in one request; each place works like a
normal job, workers see one card, and no offer is lost when places fill.
"""

import pytest
from sqlalchemy import delete, select

from app.db.session import SessionLocal
from app.models import Bid, Job, JobEvent, JobGroup, WorkerProfile, WorkerSkill
from app.models.enums import IdentityStatus, Role
from tests.test_hire_requests import setup_pair, teardown
from tests.test_media_endpoints import auth, client
from tests.test_registration import cleanup, make_user

REQUEST = {
    "title": "Clean-up after the wedding",
    "description": "Hall and garden, Saturday morning.",
    "lat": -6.77,
    "lng": 39.26,
    "address_label": "Hall",
    "scheduled_for": "2099-01-01T07:00:00Z",
    "roles": [
        {"service_slug": "plumbing", "task": "Fix the hall taps", "workers": 3,
         "estimated_duration": "3 hours", "budget_min": 10000, "budget_max": 15000},
        {"service_slug": "cleaning", "task": "Clean the hall", "workers": 2,
         "estimated_duration": "4 hours", "budget_min": 12000, "budget_max": 18000},
    ],
}
BID = {"amount": 12000, "estimated_duration": "3 hours", "message": "Ready"}


async def _second_worker() -> str:
    worker = await make_user(Role.CUSTOMER, status=IdentityStatus.APPROVED)
    async with client() as c:
        r = await c.post(
            "/api/v1/workers/me/profile",
            headers=auth(worker),
            json={"headline": "Plumber", "base_lat": -6.771, "base_lng": 39.262, "service_slugs": ["plumbing"]},
        )
        assert r.status_code == 200, r.text
    return worker


@pytest.mark.asyncio
async def test_a_team_request_fills_place_by_place():
    customer, worker, _ = await setup_pair()
    worker2 = await _second_worker()
    group_id = None
    try:
        async with client() as c:
            r = await c.post("/api/v1/team-requests", headers=auth(customer), json=REQUEST)
            assert r.status_code == 201, r.text
            group_id = r.json()["id"]
            assert r.json()["places"] == 5

            # One card for the plumbing work, with places left.
            board = (await c.get("/api/v1/jobs/open", headers=auth(worker))).json()
            cards = [j for j in board if j["group_id"] == group_id]
            assert len(cards) == 1 and cards[0]["group_places_left"] == 3 and cards[0]["group_places"] == 3
            place = cards[0]["id"]

            assert (await c.post(f"/api/v1/jobs/{place}/bids", headers=auth(worker), json=BID)).status_code == 201
            # One place per worker per request.
            async with SessionLocal() as db:
                sibling = await db.scalar(select(Job.id).where(Job.group_id == group_id, Job.group_role == 0, Job.id != place))
            r = await c.post(f"/api/v1/jobs/{sibling}/bids", headers=auth(worker), json=BID)
            assert r.status_code == 409 and "already have a place" in r.json()["detail"]

            # A second worker offers on the same place.
            assert (await c.post(f"/api/v1/jobs/{place}/bids", headers=auth(worker2), json={**BID, "amount": 13000})).status_code == 201

            detail = (await c.get(f"/api/v1/team-requests/{group_id}", headers=auth(customer))).json()
            plumbing = detail["roles"][0]
            assert plumbing["places"] == 3 and plumbing["filled"] == 0 and len(plumbing["offers"]) == 2

            # Accept the first; the second's offer moves to the next place.
            first = next(o for o in plumbing["offers"] if o["amount"] == 12000)
            r = await c.post(f"/api/v1/jobs/{place}/bids/{first['id']}/accept", headers=auth(customer))
            assert r.status_code == 200, r.text
            async with SessionLocal() as db:
                moved = await db.scalar(select(Bid).where(Bid.worker_user_id == worker2))
                assert moved.job_id != place and moved.status.value == "submitted"

            detail = (await c.get(f"/api/v1/team-requests/{group_id}", headers=auth(customer))).json()
            assert detail["filled"] == 1 and detail["open"] == 4
            assert len(detail["roles"][0]["offers"]) == 1

            # The hired worker no longer sees the request; the other sees their place.
            board = (await c.get("/api/v1/jobs/open", headers=auth(worker))).json()
            assert not [j for j in board if j["group_id"] == group_id]
            board2 = (await c.get("/api/v1/jobs/open", headers=auth(worker2))).json()
            card2 = next(j for j in board2 if j["group_id"] == group_id)
            assert card2["id"] == moved.job_id and card2["group_places_left"] == 2

            # "Enough people": the open places close, the hired job stays.
            r = await c.post(f"/api/v1/team-requests/{group_id}/close", headers=auth(customer), json={})
            assert r.status_code == 200 and r.json()["closed"] == 4
            detail = (await c.get(f"/api/v1/team-requests/{group_id}", headers=auth(customer))).json()
            assert detail["filled"] == 1 and detail["open"] == 0 and detail["cancelled"] == 4

            # Nobody else can read the request.
            assert (await c.get(f"/api/v1/team-requests/{group_id}", headers=auth(worker2))).status_code == 403

            one = {**REQUEST, "roles": [{**REQUEST["roles"][0], "workers": 1}]}
            assert (await c.post("/api/v1/team-requests", headers=auth(customer), json=one)).status_code == 422
    finally:
        async with SessionLocal() as db:
            if group_id:
                ids = list(await db.scalars(select(Job.id).where(Job.group_id == group_id)))
                await db.execute(delete(Bid).where(Bid.job_id.in_(ids)))
                await db.execute(delete(JobEvent).where(JobEvent.job_id.in_(ids)))
                await db.execute(delete(Job).where(Job.id.in_(ids)))
                await db.execute(delete(JobGroup).where(JobGroup.id == group_id))
            profiles = list(await db.scalars(select(WorkerProfile.id).where(WorkerProfile.user_id == worker2)))
            await db.execute(delete(WorkerSkill).where(WorkerSkill.worker_id.in_(profiles)))
            await db.execute(delete(WorkerProfile).where(WorkerProfile.user_id == worker2))
            await db.commit()
        await cleanup(worker2)
        await teardown(customer, worker)
