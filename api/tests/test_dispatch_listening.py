"""
An instant job is offered only to workers who would see it now, and the
customer hears each step of the worker getting to them.
"""

import pytest

from tests.test_hire_requests import setup_pair, teardown, titles
from tests.test_media_endpoints import auth, client
from tests.test_registration import JOB

INSTANT = {**JOB, "mode": "instant"}


@pytest.mark.asyncio
async def test_with_nobody_listening_an_instant_job_opens_for_bids_at_once():
    customer, worker, _ = await setup_pair()  # available, but the app is closed
    try:
        async with client() as c:
            job = (await c.post("/api/v1/jobs", headers=auth(customer), json=INSTANT)).json()
            # Not five minutes of offers to phones in pockets: straight to the
            # open board, where every nearby worker can see it.
            assert job["status"] == "bidding", job["status"]
            assert any("Still looking" in t for t in await titles(customer))
    finally:
        await teardown(customer, worker)


@pytest.mark.asyncio
async def test_a_listening_worker_gets_the_offer_and_the_customer_follows_the_trip():
    customer, worker, profile_id = await setup_pair()
    try:
        async with client() as c:
            # The worker's app is open: it asks for offers.
            assert (await c.get("/api/v1/jobs/offers/mine", headers=auth(worker))).json() == []

            job = (await c.post("/api/v1/jobs", headers=auth(customer), json=INSTANT)).json()
            assert job["status"] == "matching"
            inbox = (await c.get("/api/v1/jobs/offers/mine", headers=auth(worker))).json()
            assert [o["worker_id"] for o in inbox] == [profile_id]
            assert inbox[0]["direct"] is False

            res = await c.post(f"/api/v1/jobs/{job['id']}/offer/accept", headers=auth(worker))
            assert res.status_code == 200, res.text
            # Accepted is not "on the way" — that comes when the trip starts.
            assert any("accepted your job" in t for t in await titles(customer))
            assert not any("on the way" in t for t in await titles(customer))

            for step, title in (
                ("worker_en_route", "is on the way"),
                ("arrived", "has arrived"),
                ("in_progress", "Work has started"),
            ):
                res = await c.post(
                    f"/api/v1/jobs/{job['id']}/status", headers=auth(worker), json={"status": step, "lat": job["address"]["lat"], "lng": job["address"]["lng"]}
                )
                assert res.status_code == 200, res.text
                assert any(title in t for t in await titles(customer)), step
    finally:
        await teardown(customer, worker)


@pytest.mark.asyncio
async def test_a_worker_who_never_arrives_loses_the_job_and_dispatch_starts_again():
    from datetime import UTC, datetime, timedelta

    from app.db.session import SessionLocal
    from app.models import Job

    customer, worker, profile_id = await setup_pair()
    try:
        async with client() as c:
            job = (await c.post("/api/v1/jobs", headers=auth(customer), json={**INSTANT, "preferred_worker_id": profile_id})).json()
            assert (await c.post(f"/api/v1/jobs/{job['id']}/offer/accept", headers=auth(worker))).status_code == 200
            on_time = (await c.get(f"/api/v1/jobs/{job['id']}", headers=auth(customer))).json()
            assert on_time["arrive_by"] is not None and on_time["late"] is False

            # Accepted 40 minutes ago: past the 30-minute arrive-by, so late,
            # but inside the 20-minute grace — still theirs.
            async with SessionLocal() as db:
                row = await db.get(Job, job["id"])
                row.accepted_at = datetime.now(UTC) - timedelta(minutes=40)
                await db.commit()
            late = (await c.get(f"/api/v1/jobs/{job['id']}", headers=auth(customer))).json()
            assert late["late"] is True and late["worker"] is not None

            # An hour ago: past the grace too. The job goes back to finding
            # someone, and both sides hear why.
            async with SessionLocal() as db:
                row = await db.get(Job, job["id"])
                row.accepted_at = datetime.now(UTC) - timedelta(minutes=60)
                await db.commit()
            moved = (await c.get(f"/api/v1/jobs/{job['id']}", headers=auth(customer))).json()
            assert moved["worker"] is None
            assert moved["status"] in {"matching", "bidding"}
            assert any("didn't arrive" in t for t in await titles(customer))
            assert any("another worker" in t for t in await titles(worker))
            # They are free again, and not offered the same job back.
            mine = (await c.get("/api/v1/jobs/offers/mine", headers=auth(worker))).json()
            assert job["id"] not in [o["job_id"] for o in mine]
    finally:
        await teardown(customer, worker)
