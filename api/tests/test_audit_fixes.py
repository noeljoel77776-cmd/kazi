"""
Holes found in the audit, each pinned so it stays closed: who may change a
job's status, who may refund, and how a no-show is handled.
"""

import asyncio
from datetime import UTC, datetime, timedelta

import pytest
from sqlalchemy import delete, select

from app.db.session import SessionLocal
from app.models import Job, Notification, WorkerProfile, WorkerSkill
from app.models.enums import IdentityStatus, NotificationChannel, Role
from tests.test_hire_requests import setup_pair, teardown, titles
from tests.test_media_endpoints import auth, client
from tests.test_registration import JOB, cleanup, make_user


async def _plumber(c) -> tuple[str, str]:
    user = await make_user(Role.CUSTOMER, status=IdentityStatus.APPROVED)
    res = await c.post(
        "/api/v1/workers/me/profile",
        headers=auth(user),
        json={"headline": "Plumber", "base_lat": -6.771, "base_lng": 39.262, "service_slugs": ["plumbing"]},
    )
    assert res.status_code == 200, res.text
    return user, res.json()["id"]


async def _drop_worker(user: str) -> None:
    async with SessionLocal() as db:
        ids = list(await db.scalars(select(WorkerProfile.id).where(WorkerProfile.user_id == user)))
        await db.execute(delete(WorkerSkill).where(WorkerSkill.worker_id.in_(ids)))
        await db.execute(delete(WorkerProfile).where(WorkerProfile.id.in_(ids)))
        await db.commit()
    await cleanup(user)


async def _backdate(job_id: str, minutes: int) -> None:
    async with SessionLocal() as db:
        row = await db.get(Job, job_id)
        row.accepted_at = datetime.now(UTC) - timedelta(minutes=minutes)
        row.scheduled_for = datetime.now(UTC) - timedelta(minutes=minutes)
        await db.commit()


@pytest.mark.asyncio
async def test_only_the_assigned_worker_moves_a_job_and_only_forward():
    customer, worker, profile_id = await setup_pair()
    try:
        async with client() as c:
            job = (await c.post("/api/v1/jobs", headers=auth(customer), json={**JOB, "preferred_worker_id": profile_id})).json()
            assert (await c.post(f"/api/v1/jobs/{job['id']}/offer/accept", headers=auth(worker))).status_code == 200
            path = f"/api/v1/jobs/{job['id']}/status"
            # Neither side can send it back to dispatch or mark it paid.
            for who in (customer, worker):
                for bad in ("matching", "paid", "worker_selected", "bidding"):
                    assert (await c.post(path, headers=auth(who), json={"status": bad})).status_code == 409, (who, bad)
            # The customer cannot take the worker's steps for them.
            assert (await c.post(path, headers=auth(customer), json={"status": "worker_en_route"})).status_code == 403
            assert (await c.post(path, headers=auth(worker), json={"status": "worker_en_route"})).status_code == 200
    finally:
        await teardown(customer, worker)


@pytest.mark.asyncio
async def test_agents_cannot_refund_or_suspend_staff():
    agent = await make_user(Role.AGENT, status=IdentityStatus.APPROVED)
    admin = await make_user(Role.ADMIN, status=IdentityStatus.APPROVED)
    try:
        async with client() as c:
            assert (await c.post("/api/v1/jobs/anything/payment/refund", headers=auth(agent))).status_code == 403
            res = await c.post(f"/api/v1/agent/users/{admin}/suspend", headers=auth(agent), json={"reason": "test"})
            assert res.status_code == 403
    finally:
        await cleanup(agent, admin)


@pytest.mark.asyncio
async def test_a_no_show_is_handled_once_even_when_noticed_at_once():
    customer, worker, profile_id = await setup_pair()
    try:
        async with client() as c:
            job = (await c.post("/api/v1/jobs", headers=auth(customer), json={**JOB, "mode": "instant", "preferred_worker_id": profile_id})).json()
            assert (await c.post(f"/api/v1/jobs/{job['id']}/offer/accept", headers=auth(worker))).status_code == 200
            await _backdate(job["id"], 90)
            await asyncio.gather(*[c.get(f"/api/v1/jobs/{job['id']}", headers=auth(customer)) for _ in range(4)])
            # One notice — stored once per channel (in-app, push), so count
            # the in-app ones.
            async with SessionLocal() as db:
                told = list(
                    await db.scalars(
                        select(Notification.title).where(
                            Notification.user_id == customer,
                            Notification.channel == NotificationChannel.IN_APP,
                            Notification.title.contains("didn't arrive"),
                        )
                    )
                )
            assert len(told) == 1, told
            async with SessionLocal() as db:
                p = await db.get(WorkerProfile, profile_id)
                assert p.no_show_count == 1
                assert p.cancellation_rate == pytest.approx(1 / (p.completed_jobs + 1))
    finally:
        await teardown(customer, worker)


@pytest.mark.asyncio
async def test_a_no_show_on_a_bid_job_reopens_the_other_offers():
    customer = await make_user(Role.CUSTOMER, status=IdentityStatus.APPROVED)
    async with client() as c:
        a_user, a_id = await _plumber(c)
        b_user, b_id = await _plumber(c)
        try:
            job = (await c.post("/api/v1/jobs", headers=auth(customer), json=JOB)).json()
            bid = {"amount": 1500, "estimated_duration": "1 hour", "message": "Can do it"}
            a_bid = (await c.post(f"/api/v1/jobs/{job['id']}/bids", headers=auth(a_user), json=bid)).json()
            b_bid = (await c.post(f"/api/v1/jobs/{job['id']}/bids", headers=auth(b_user), json=bid)).json()
            assert (await c.post(f"/api/v1/jobs/{job['id']}/bids/{a_bid['id']}/accept", headers=auth(customer))).status_code == 200
            await _backdate(job["id"], 90)

            after = (await c.get(f"/api/v1/jobs/{job['id']}", headers=auth(customer))).json()
            assert after["status"] == "bidding" and after["worker"] is None
            bids = {b["id"]: b["status"] for b in (await c.get(f"/api/v1/jobs/{job['id']}/bids", headers=auth(customer))).json()}
            assert bids[b_bid["id"]] == "submitted"  # back in play
            assert bids[a_bid["id"]] == "withdrawn"  # the no-show's is not
            assert any("open again" in t for t in await titles(b_user))
            # The customer can take the other offer straight away.
            assert (await c.post(f"/api/v1/jobs/{job['id']}/bids/{b_bid['id']}/accept", headers=auth(customer))).status_code == 200
        finally:
            async with SessionLocal() as db:
                ids = list(await db.scalars(select(Job.id).where(Job.customer_id == customer)))
                await db.execute(delete(Notification).where(Notification.data["job_id"].as_string().in_(ids)))
                await db.execute(delete(Job).where(Job.id.in_(ids)))
                await db.commit()
            await _drop_worker(a_user)
            await _drop_worker(b_user)
            await cleanup(customer)


@pytest.mark.asyncio
async def test_staff_reading_a_chat_does_not_mark_it_seen():
    customer, worker, profile_id = await setup_pair()
    agent = await make_user(Role.AGENT, status=IdentityStatus.APPROVED)
    try:
        async with client() as c:
            job = (await c.post("/api/v1/jobs", headers=auth(customer), json={**JOB, "preferred_worker_id": profile_id})).json()
            assert (await c.post(f"/api/v1/jobs/{job['id']}/offer/accept", headers=auth(worker))).status_code == 200
            path = f"/api/v1/jobs/{job['id']}"
            await c.post(f"{path}/messages", headers=auth(worker), json={"body": "On my way"})
            await c.get(f"{path}/chat", headers=auth(agent))
            await c.post(f"{path}/typing", headers=auth(agent))
            mine = (await c.get(f"{path}/chat", headers=auth(worker))).json()
            assert mine["messages"][0]["read_at"] is None
            assert mine["typing"] is False
    finally:
        await cleanup(agent)
        await teardown(customer, worker)


@pytest.mark.asyncio
async def test_an_unhired_worker_sees_the_area_not_the_door():
    customer = await make_user(Role.CUSTOMER, status=IdentityStatus.APPROVED)
    async with client() as c:
        w_user, _ = await _plumber(c)
        try:
            job = (await c.post("/api/v1/jobs", headers=auth(customer), json={**JOB, "lat": -6.771234, "lng": 39.262345})).json()
            seen = (await c.get(f"/api/v1/jobs/{job['id']}", headers=auth(w_user))).json()
            assert seen["address"]["lat"] == round(-6.771234, 3)
            board = next(j for j in (await c.get("/api/v1/jobs/open", headers=auth(w_user))).json() if j["id"] == job["id"])
            assert board["address"]["lng"] == round(39.262345, 3)
            own = (await c.get(f"/api/v1/jobs/{job['id']}", headers=auth(customer))).json()
            assert own["address"]["lat"] == -6.771234  # the customer sees their own exactly
        finally:
            async with SessionLocal() as db:
                await db.execute(delete(Job).where(Job.customer_id == customer))
                await db.commit()
            await _drop_worker(w_user)
            await cleanup(customer)
