"""
Pay per job, or a monthly plan: KAZI Plus waives a customer's service fee,
KAZI Pro a worker's commission. Cancelling runs to the month's end; a failed
renewal drops back to pay per job, never into debt.
"""

from datetime import UTC, datetime, timedelta

import pytest
from sqlalchemy import delete, select, update

from app.db.session import SessionLocal
from app.models import Job, Payment, Settlement, Subscription, SubscriptionCharge
from app.models.enums import IdentityStatus, Role
from tests.test_hire_requests import setup_pair, teardown
from tests.test_media_endpoints import auth, client
from tests.test_registration import JOB, cleanup, make_user


async def _method(c, user: str, ref: str = "•••678") -> str:
    r = await c.post("/api/v1/me/payment-methods", headers=auth(user),
                     json={"type": "mobile_money", "label": "M-Pesa", "masked_ref": ref})
    assert r.status_code in (200, 201), r.text
    return r.json()["id"]


async def _finished_job(c, customer: str, worker: str, profile_id: str) -> dict:
    job = (await c.post("/api/v1/jobs", headers=auth(customer), json={**JOB, "preferred_worker_id": profile_id})).json()
    await c.post(f"/api/v1/jobs/{job['id']}/offer/accept", headers=auth(worker))
    for step in ("worker_en_route", "arrived", "in_progress", "completed"):
        r = await c.post(f"/api/v1/jobs/{job['id']}/status", headers=auth(worker),
                         json={"status": step, "lat": job["address"]["lat"], "lng": job["address"]["lng"]})
        assert r.status_code == 200, r.text
    return job


@pytest.mark.asyncio
async def test_plans_waive_each_sides_fee():
    customer, worker, profile_id = await setup_pair()
    job_ids: list[str] = []
    try:
        async with client() as c:
            # Pay per job: both sides pay the fee.
            view = (await c.get("/api/v1/me/billing", headers=auth(customer))).json()
            assert view["current"] is None and view["plan"]["code"] == "plus"
            assert view["trial_days"] == 7 and view["plan"]["prices"]["week"] < view["plan"]["prices"]["month"]
            assert view["fees_last_30_days"] == 0
            job = await _finished_job(c, customer, worker, profile_id)
            job_ids.append(job["id"])
            quote = (await c.get(f"/api/v1/jobs/{job['id']}/payment/quote", headers=auth(customer))).json()
            assert quote["platform_fee"] > 0 and quote["plan"] is None
            method = await _method(c, customer)
            paid = (await c.post(f"/api/v1/jobs/{job['id']}/payment", headers=auth(customer), json={"payment_method_id": method})).json()
            fee = paid["customer_fee"]
            assert fee > 0 and paid["worker_payout"] == paid["amount"] - fee and paid["platform_fee"] == 2 * fee
            # What a plan would have saved them, in their own numbers.
            assert (await c.get("/api/v1/me/billing", headers=auth(customer))).json()["fees_last_30_days"] == fee
            assert (await c.get("/api/v1/me/billing", headers=auth(worker))).json()["fees_last_30_days"] == fee

            # The customer takes KAZI Plus; the worker KAZI Pro by the week.
            # A first plan starts with a free week: nothing charged yet.
            r = await c.post("/api/v1/me/billing/subscribe", headers=auth(customer), json={"payment_method_id": method})
            assert r.status_code == 200, r.text
            assert r.json()["current"]["name"] == "KAZI Plus" and r.json()["current"]["trial"] is True
            assert r.json()["charges"] == [] and r.json()["trial_days"] == 0
            assert (await c.post("/api/v1/me/billing/subscribe", headers=auth(customer), json={"payment_method_id": method})).status_code == 409
            wmethod = await _method(c, worker)
            r = await c.post("/api/v1/me/billing/subscribe", headers=auth(worker),
                             json={"payment_method_id": wmethod, "cycle": "week"})
            assert r.json()["current"]["name"] == "KAZI Pro" and r.json()["current"]["cycle"] == "week"

            # Now nobody pays a fee on the job.
            job = await _finished_job(c, customer, worker, profile_id)
            job_ids.append(job["id"])
            quote = (await c.get(f"/api/v1/jobs/{job['id']}/payment/quote", headers=auth(customer))).json()
            assert quote["platform_fee"] == 0 and quote["plan"] == "KAZI Plus"
            paid = (await c.post(f"/api/v1/jobs/{job['id']}/payment", headers=auth(customer), json={"payment_method_id": method})).json()
            assert paid["customer_fee"] == 0 and paid["platform_fee"] == 0 and paid["worker_payout"] == paid["amount"]

            # The free week ends: the first month is charged.
            async with SessionLocal() as db:
                await db.execute(update(Subscription).where(Subscription.user_id == customer)
                                 .values(current_period_end=datetime.now(UTC) - timedelta(minutes=1)))
                await db.commit()
            view = (await c.get("/api/v1/me/billing", headers=auth(customer))).json()
            assert view["current"]["trial"] is False and view["charges"][0]["status"] == "paid"
            assert view["charges"][0]["amount"] == view["plan"]["prices"]["month"]

            # Cancelling keeps the plan to the month's end …
            r = await c.post("/api/v1/me/billing/cancel", headers=auth(customer))
            assert r.json()["current"]["auto_renew"] is False
            # … and when the month is over, it has ended.
            async with SessionLocal() as db:
                await db.execute(update(Subscription).where(Subscription.user_id == customer)
                                 .values(current_period_end=datetime.now(UTC) - timedelta(minutes=1)))
                await db.commit()
            assert (await c.get("/api/v1/me/billing", headers=auth(customer))).json()["current"] is None
            # Coming back: no second free week — charged at once.
            r = await c.post("/api/v1/me/billing/subscribe", headers=auth(customer),
                             json={"payment_method_id": method, "cycle": "week"})
            assert r.json()["current"]["trial"] is False and r.json()["charges"][0]["amount"] == r.json()["plan"]["prices"]["week"]

            # A renewal that fails: back to pay per job, told so.
            async with SessionLocal() as db:
                from app.models import PaymentMethod
                await db.execute(update(PaymentMethod).where(PaymentMethod.id == wmethod).values(masked_ref="•••0000"))
                await db.execute(update(Subscription).where(Subscription.user_id == worker)
                                 .values(current_period_end=datetime.now(UTC) - timedelta(minutes=1)))
                await db.commit()
            view = (await c.get("/api/v1/me/billing", headers=auth(worker))).json()
            assert view["current"] is None and view["charges"][0]["status"] == "failed"

            # The admin list: the worker shows as lapsed, the customer on a plan.
            admin = await make_user(Role.ADMIN, status=IdentityStatus.APPROVED)
            try:
                r = await c.get("/api/v1/admin/subscriptions?who=workers&option=lapsed&limit=200", headers=auth(admin))
                assert r.status_code == 200, r.text
                row = next(i for i in r.json()["items"] if i["user_id"] == worker)
                assert row["state"] == "lapsed" and row["option"] == "per_job" and row["plan"] == "KAZI Pro"
                r = await c.get("/api/v1/admin/subscriptions?who=customers&option=plan&limit=200", headers=auth(admin))
                row = next(i for i in r.json()["items"] if i["user_id"] == customer)
                assert row["state"] == "active" and row["cycle"] == "week" and row["paid_total"] > 0
                assert r.json()["summary"]["customers_on_plan"] >= 1 and r.json()["summary"]["revenue_30d"] > 0
                assert (await c.get("/api/v1/admin/subscriptions", headers=auth(customer))).status_code == 403
            finally:
                await cleanup(admin)
            async with SessionLocal() as db:
                assert await db.scalar(select(Subscription.status).where(Subscription.user_id == worker)) == "lapsed"
    finally:
        async with SessionLocal() as db:
            subs = list(await db.scalars(select(Subscription.id).where(Subscription.user_id.in_([customer, worker]))))
            await db.execute(delete(SubscriptionCharge).where(SubscriptionCharge.subscription_id.in_(subs)))
            await db.execute(delete(Subscription).where(Subscription.id.in_(subs)))
            pays = list(await db.scalars(select(Payment.id).where(Payment.job_id.in_(job_ids))))
            await db.execute(delete(Settlement).where(Settlement.payment_id.in_(pays)))
            await db.commit()
        await teardown(customer, worker)


@pytest.mark.asyncio
async def test_staff_have_no_plans():
    admin = await make_user(Role.ADMIN, status=IdentityStatus.APPROVED)
    try:
        async with client() as c:
            m = await _method(c, admin)
            r = await c.post("/api/v1/me/billing/subscribe", headers=auth(admin), json={"payment_method_id": m})
            assert r.status_code == 403
    finally:
        await cleanup(admin)
