"""A worker can see what they earned, what they are owed and what was paid out."""

import pytest
from sqlalchemy import delete, select

from app.db.session import SessionLocal
from app.models import Job, Payment, Settlement
from app.models.enums import IdentityStatus, Role
from tests.test_hire_requests import setup_pair, teardown
from tests.test_media_endpoints import auth, client
from tests.test_registration import JOB, cleanup, make_user


@pytest.mark.asyncio
async def test_earnings_follow_the_money():
    customer, worker, profile_id = await setup_pair()
    admin = await make_user(Role.ADMIN, status=IdentityStatus.APPROVED)
    try:
        async with client() as c:
            empty = (await c.get("/api/v1/workers/me/earnings", headers=auth(worker))).json()
            assert empty["earned_all"] == 0 and empty["jobs"] == []

            job = (await c.post("/api/v1/jobs", headers=auth(customer), json={**JOB, "preferred_worker_id": profile_id})).json()
            await c.post(f"/api/v1/jobs/{job['id']}/offer/accept", headers=auth(worker))
            for step in ("worker_en_route", "arrived", "in_progress", "completed"):
                assert (await c.post(f"/api/v1/jobs/{job['id']}/status", headers=auth(worker), json={"status": step, "lat": job["address"]["lat"], "lng": job["address"]["lng"]})).status_code == 200
            method = (await c.post("/api/v1/me/payment-methods", headers=auth(customer),
                                   json={"type": "mobile_money", "label": "M-Pesa", "masked_ref": "•••678"})).json()
            paid = await c.post(f"/api/v1/jobs/{job['id']}/payment", headers=auth(customer), json={"payment_method_id": method["id"]})
            assert paid.status_code == 200, paid.text
            take_home = paid.json()["worker_payout"]

            e = (await c.get("/api/v1/workers/me/earnings", headers=auth(worker))).json()
            assert e["earned_all"] == e["earned_week"] == e["earned_month"] == take_home
            assert e["owed"] == take_home and e["paid_out"] == 0
            assert e["jobs"][0]["state"] == "owed" and e["jobs"][0]["take_home"] == take_home

            # KAZI sends it: owed becomes paid out.
            async with SessionLocal() as db:
                sid = await db.scalar(select(Settlement.id).join(Payment, Payment.id == Settlement.payment_id).where(Payment.job_id == job["id"]))
            assert (await c.post("/api/v1/admin/payouts/settle", headers=auth(admin), json={"ids": [sid]})).status_code == 200
            e = (await c.get("/api/v1/workers/me/earnings", headers=auth(worker))).json()
            assert e["owed"] == 0 and e["paid_out"] == take_home
            assert e["jobs"][0]["state"] == "paid_out" and e["jobs"][0]["paid_out_at"]
            # And a customer has no earnings to see.
            assert (await c.get("/api/v1/workers/me/earnings", headers=auth(customer))).status_code == 404
    finally:
        async with SessionLocal() as db:
            ids = list(await db.scalars(select(Job.id).where(Job.customer_id == customer)))
            pays = list(await db.scalars(select(Payment.id).where(Payment.job_id.in_(ids))))
            await db.execute(delete(Settlement).where(Settlement.payment_id.in_(pays)))
            await db.commit()
        await cleanup(admin)
        await teardown(customer, worker)
