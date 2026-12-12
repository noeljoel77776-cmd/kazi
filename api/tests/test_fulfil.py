"""
Trusted staff take jobs nobody has, with a crew they trust — and paying for
any job tells every open app at once.
"""

import asyncio
import json

import asyncpg
import pytest
from sqlalchemy import delete, select, update

from app.core.config import settings
from app.db.session import SessionLocal
from app.models import CrewPayout, Job, Payment, Settlement, WorkerProfile
from app.models.enums import IdentityStatus, JobStatus, Role
from app.services import realtime
from tests.test_hire_requests import setup_pair, teardown
from tests.test_media_endpoints import auth, client
from tests.test_registration import JOB, cleanup, make_user


async def _pay(c, customer: str, job_id: str):
    method = (
        await c.post(
            "/api/v1/me/payment-methods",
            headers=auth(customer),
            json={"type": "mobile_money", "label": "M-Pesa", "masked_ref": "•••678"},
        )
    ).json()
    return await c.post(f"/api/v1/jobs/{job_id}/payment", headers=auth(customer), json={"payment_method_id": method["id"]})


@pytest.mark.asyncio
async def test_staff_take_a_job_nobody_has_run_it_and_share_the_pay():
    customer, worker, _ = await setup_pair()
    agent = await make_user(Role.AGENT, status=IdentityStatus.APPROVED)
    job_id = None
    try:
        async with client() as c:
            job = (await c.post("/api/v1/jobs", headers=auth(customer), json=JOB)).json()
            job_id = job["id"]
            # An instant job still looking for someone.
            async with SessionLocal() as db:
                await db.execute(update(Job).where(Job.id == job_id).values(status=JobStatus.MATCHING))
                await db.commit()

            open_ = (await c.get("/api/v1/admin/fulfil/open", headers=auth(agent))).json()
            row = next(j for j in open_ if j["id"] == job_id)
            assert row["can_take"] is True
            # Customers do not see the desk.
            assert (await c.get("/api/v1/admin/fulfil/open", headers=auth(customer))).status_code == 403

            url = f"/api/v1/admin/fulfil/{job_id}"
            # Only inside the customer's own range.
            assert (await c.post(f"{url}/take", headers=auth(agent), json={"price": JOB["budget_max"] + 1})).status_code == 422
            r = await c.post(f"{url}/take", headers=auth(agent), json={"price": JOB["budget_max"]})
            assert r.status_code == 200, r.text

            # The crew sets off only once named, and steps go in order.
            assert (await c.post(f"{url}/step", headers=auth(agent), json={"status": "worker_en_route"})).status_code == 409
            r = await c.put(f"{url}/crew", headers=auth(agent), json={"members": [
                {"name": "Baraka Juma", "phone": "+255700111222", "lead": True},
                {"name": "Saidi Ally"},
            ]})
            assert r.status_code == 200, r.text
            assert (await c.post(f"{url}/step", headers=auth(agent), json={"status": "in_progress"})).status_code == 409
            for s in ("worker_en_route", "arrived", "in_progress", "completed"):
                r = await c.post(f"{url}/step", headers=auth(agent), json={"status": s})
                assert r.status_code == 200, (s, r.text)

            mine = (await c.get("/api/v1/admin/fulfil/mine", headers=auth(agent))).json()
            assert next(j for j in mine if j["id"] == job_id)["status"] == "payment_pending"
            # Not before the customer has paid.
            assert (await c.post(f"{url}/share", headers=auth(agent), json={"shares": [{"name": "Baraka Juma", "amount": 1}]})).status_code == 409

            # Paying tells every open app on the job, at once.
            dsn = settings.database_url.replace("postgresql+asyncpg://", "postgresql://", 1)
            heard: asyncio.Queue = asyncio.Queue()
            listener = await asyncpg.connect(dsn)
            await listener.add_listener(realtime.CHANNEL, lambda *a: heard.put_nowait(json.loads(a[-1])))
            try:
                paid = await _pay(c, customer, job_id)
                assert paid.status_code == 200, paid.text
                events = []
                while not heard.empty() or not events:
                    events.append(await asyncio.wait_for(heard.get(), 5))
                    if any(e["t"] == "job" and e["d"].get("status") == "paid" for e in events):
                        break
                paid_event = next(e for e in events if e["t"] == "job" and e["d"].get("status") == "paid")
                assert customer in paid_event["u"] and agent in paid_event["u"]
            finally:
                await listener.close()

            payout = paid.json()["worker_payout"]
            too_much = [{"name": "Baraka Juma", "amount": payout}, {"name": "Saidi Ally", "amount": 1}]
            assert (await c.post(f"{url}/share", headers=auth(agent), json={"shares": too_much})).status_code == 422
            r = await c.post(f"{url}/share", headers=auth(agent), json={"shares": [
                {"name": "Baraka Juma", "phone": "+255700111222", "amount": payout // 2},
                {"name": "Saidi Ally", "amount": payout // 4},
            ]})
            assert r.status_code == 200, r.text
            assert r.json()["kept"] == payout - payout // 2 - payout // 4
            assert (await c.post(f"{url}/share", headers=auth(agent), json={"shares": [{"name": "X Y", "amount": 1}]})).status_code == 409

            # The customer saw the crew.
            detail = (await c.get(f"/api/v1/jobs/{job_id}", headers=auth(customer))).json()
            assert detail["status"] == "paid"

            # The team is never offered to customers browsing workers.
            listed = (await c.get("/api/v1/workers")).json()
            async with SessionLocal() as db:
                team_id = await db.scalar(select(WorkerProfile.id).where(WorkerProfile.user_id == agent))
            assert team_id and all(w["id"] != team_id for w in listed)
    finally:
        async with SessionLocal() as db:
            if job_id:
                await db.execute(delete(CrewPayout).where(CrewPayout.job_id == job_id))
                await db.execute(delete(Settlement).where(Settlement.payment_id.in_(select(Payment.id).where(Payment.job_id == job_id))))
                await db.execute(delete(Payment).where(Payment.job_id == job_id))
                await db.execute(delete(Job).where(Job.id == job_id))
            await db.execute(delete(WorkerProfile).where(WorkerProfile.user_id == agent))
            await db.commit()
        await cleanup(agent)
        await teardown(customer, worker)


@pytest.mark.asyncio
async def test_a_team_bids_and_the_customer_chooses():
    customer, worker, _ = await setup_pair()
    agent = await make_user(Role.AGENT, status=IdentityStatus.APPROVED)
    job_id = None
    try:
        async with client() as c:
            job = (await c.post("/api/v1/jobs", headers=auth(customer), json=JOB)).json()
            job_id = job["id"]
            url = f"/api/v1/admin/fulfil/{job_id}"
            # A bidding job cannot simply be taken.
            assert (await c.post(f"{url}/take", headers=auth(agent), json={"price": JOB["budget_min"]})).status_code == 409
            r = await c.post(f"{url}/bid", headers=auth(agent), json={"amount": 1500, "estimated_duration": "2 hours"})
            assert r.status_code == 201, r.text
            assert (await c.post(f"{url}/bid", headers=auth(agent), json={"amount": 1400, "estimated_duration": "2 hours"})).status_code == 409

            bids = (await c.get(f"/api/v1/jobs/{job_id}/bids", headers=auth(customer))).json()
            team_bid = next(b for b in bids if b["amount"] == 1500)
            r = await c.post(f"/api/v1/jobs/{job_id}/bids/{team_bid['id']}/accept", headers=auth(customer))
            assert r.status_code == 200, r.text
            mine = (await c.get("/api/v1/admin/fulfil/mine", headers=auth(agent))).json()
            assert any(j["id"] == job_id and j["next_step"] == "worker_en_route" for j in mine)
    finally:
        async with SessionLocal() as db:
            if job_id:
                await db.execute(delete(Job).where(Job.id == job_id))
            await db.execute(delete(WorkerProfile).where(WorkerProfile.user_id == agent))
            await db.commit()
        await cleanup(agent)
        await teardown(customer, worker)
