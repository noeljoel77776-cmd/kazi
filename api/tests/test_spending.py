"""A customer sees what they have spent on KAZI, and what they still owe."""

from datetime import UTC, datetime

import pytest
from sqlalchemy import update

from app.db.session import SessionLocal
from app.models import Job, Payment
from app.models.enums import JobStatus, PaymentStatus
from tests.test_history_paging import _finished_jobs
from tests.test_hire_requests import setup_pair, teardown
from tests.test_media_endpoints import auth, client


@pytest.mark.asyncio
async def test_spending_counts_paid_work_and_lists_what_is_owed():
    customer, worker, _ = await setup_pair()
    try:
        ids = await _finished_jobs(customer, 4)  # indexes 0,1,3 paid; 2 cancelled
        async with SessionLocal() as db:
            for i in (0, 1, 3):
                db.add(Payment(job_id=ids[i], status=PaymentStatus.CAPTURED, amount=10_000 * (i + 1),
                               platform_fee=0, worker_payout=0, provider="test", captured_at=datetime.now(UTC)))
            # One refunded, one finished and waiting to be paid.
            db.add(Payment(job_id=ids[2], status=PaymentStatus.REFUNDED, amount=7_000, platform_fee=0,
                           worker_payout=0, provider="test"))
            await db.execute(update(Job).where(Job.id == ids[2]).values(status=JobStatus.PAYMENT_PENDING, agreed_price=12_500))
            await db.commit()
        async with client() as c:
            r = await c.get("/api/v1/me/spending", headers=auth(customer))
        assert r.status_code == 200, r.text
        s = r.json()
        assert s["total"] == 10_000 + 20_000 + 40_000
        assert s["this_month"] == s["total"]
        assert s["jobs_paid"] == 3 and s["average"] == 23_333
        assert s["refunded"] == 7_000  # shown, never counted as spent
        assert s["to_pay_total"] == 12_500 and s["to_pay"][0]["job_id"] == ids[2]
        assert s["by_service"][0]["jobs"] == 3
        assert len(s["by_month"]) == 6 and s["by_month"][-1]["total"] == s["total"]
        assert [x["amount"] for x in s["recent"]][:1]
    finally:
        async with SessionLocal() as db:
            from sqlalchemy import delete
            await db.execute(delete(Payment).where(Payment.job_id.in_(ids)))
            await db.commit()
        await teardown(customer, worker)
