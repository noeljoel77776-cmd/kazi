"""
Cancelling takes a reason from a list, like a ride-hailing app.

Each side gets its own list; "something else" needs words; the reason is kept
for counting and the other person is told why.
"""

import pytest
from sqlalchemy import select

from app.db.session import SessionLocal
from app.models import Job, Notification
from app.models.enums import NotificationChannel
from tests.test_hire_requests import setup_pair, teardown
from tests.test_media_endpoints import auth, client
from tests.test_registration import JOB

BID = {"amount": 1800, "estimated_duration": "1 hour", "message": "On my way"}


async def _assigned_job(c, customer: str, worker: str) -> str:
    job = (await c.post("/api/v1/jobs", headers=auth(customer), json=JOB)).json()
    bid = (await c.post(f"/api/v1/jobs/{job['id']}/bids", headers=auth(worker), json=BID)).json()
    r = await c.post(f"/api/v1/jobs/{job['id']}/bids/{bid['id']}/accept", headers=auth(customer))
    assert r.status_code == 200, r.text
    return job["id"]


@pytest.mark.asyncio
async def test_each_side_gets_its_own_reasons():
    customer, worker, _ = await setup_pair()
    try:
        async with client() as c:
            job_id = await _assigned_job(c, customer, worker)
            mine = (await c.get(f"/api/v1/jobs/{job_id}/cancel-reasons", headers=auth(customer))).json()
            theirs = (await c.get(f"/api/v1/jobs/{job_id}/cancel-reasons", headers=auth(worker))).json()
        assert "worker_late" in {r["code"] for r in mine}
        assert "customer_unreachable" in {r["code"] for r in theirs}
        assert mine[-1] == {**mine[-1], "code": "other", "needs_note": True}
        assert all(r["label_sw"] for r in mine + theirs)
    finally:
        await teardown(customer, worker)


@pytest.mark.asyncio
async def test_a_reason_is_required_and_other_needs_words():
    customer, worker, _ = await setup_pair()
    try:
        async with client() as c:
            job_id = await _assigned_job(c, customer, worker)
            url = f"/api/v1/jobs/{job_id}/cancel"
            assert (await c.post(url, headers=auth(customer), json={})).status_code == 422
            # The worker's reasons are not the customer's to use.
            r = await c.post(url, headers=auth(customer), json={"reason": "customer_unreachable"})
            assert r.status_code == 422
            r = await c.post(url, headers=auth(customer), json={"reason": "other", "note": " "})
            assert r.status_code == 422

            r = await c.post(url, headers=auth(customer), json={"reason": "worker_late"})
            assert r.status_code == 200, r.text
            out = r.json()
            assert out["status"] == "cancelled"
            assert out["cancel_reason"] == "The worker is taking too long"
            assert out["cancelled_by"] == "customer"

        async with SessionLocal() as db:
            job = await db.get(Job, job_id)
            assert job.cancel_code == "worker_late"
            told = list(
                await db.scalars(
                    select(Notification).where(
                        Notification.channel == NotificationChannel.IN_APP,
                        Notification.data["job_id"].as_string() == job_id,
                        Notification.title == "Job cancelled",
                    )
                )
            )
        assert told and "taking too long" in told[0].body
    finally:
        await teardown(customer, worker)


@pytest.mark.asyncio
async def test_a_worker_cancelling_tells_the_customer_why():
    customer, worker, _ = await setup_pair()
    try:
        async with client() as c:
            job_id = await _assigned_job(c, customer, worker)
            r = await c.post(
                f"/api/v1/jobs/{job_id}/cancel",
                headers=auth(worker),
                json={"reason": "other", "note": "My motorbike broke down"},
            )
            assert r.status_code == 200, r.text
            assert r.json()["cancel_reason"] == "My motorbike broke down"
            assert r.json()["cancelled_by"] == "worker"
        async with SessionLocal() as db:
            bodies = list(
                await db.scalars(
                    select(Notification.body).where(
                        Notification.user_id == customer,
                        Notification.channel == NotificationChannel.IN_APP,
                    )
                )
            )
        assert any("motorbike broke down" in b for b in bodies)
    finally:
        await teardown(customer, worker)


@pytest.mark.asyncio
async def test_a_workers_profile_shows_their_track_record():
    customer, worker, profile_id = await setup_pair()
    try:
        async with client() as c:
            fresh = (await c.get(f"/api/v1/workers/{profile_id}")).json()["record"]
            assert fresh["taken"] == fresh["not_completed"] == fresh["reports"] == 0

            job_id = await _assigned_job(c, customer, worker)
            mid = (await c.get(f"/api/v1/workers/{profile_id}")).json()["record"]
            assert mid["in_progress"] == 1 and mid["taken"] == 1

            await c.post(
                f"/api/v1/jobs/{job_id}/cancel",
                headers=auth(worker),
                json={"reason": "cant_make_it"},
            )
            r = await c.post(
                "/api/v1/complaints",
                headers=auth(customer),
                json={"subject_id": worker, "job_id": job_id, "category": "no_show", "body": "Cancelled late"},
            )
            assert r.status_code == 201, r.text
            after = (await c.get(f"/api/v1/workers/{profile_id}")).json()["record"]
        assert after["cancelled_by_worker"] == 1
        assert after["not_completed"] == 1
        assert after["in_progress"] == 0
        assert after["taken"] == 1
        assert after["reports"] == 1
        # Lists stay lean: the record is only on the profile.
        async with client() as c:
            listed = (await c.get("/api/v1/workers")).json()
        assert all(w.get("record") is None for w in listed)
    finally:
        from sqlalchemy import delete

        from app.models import Complaint

        async with SessionLocal() as db:
            await db.execute(delete(Complaint).where(Complaint.reporter_id == customer))
            await db.commit()
        await teardown(customer, worker)
