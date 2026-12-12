"""
Who may rate whom.

The customer rates the worker, and only that counts toward the worker's stars.
The worker may rate the customer, which never touches their own rating. Nobody
reviews a job twice, strangers cannot review at all, and nobody rates
themselves.
"""

import pytest
from sqlalchemy import select, update

from app.db.session import SessionLocal
from app.models import Job, WorkerProfile
from tests.test_hire_requests import setup_pair, teardown
from tests.test_media_endpoints import auth, client
from tests.test_registration import JOB, cleanup, make_user


async def finished_job(c, customer: str, worker: str, profile_id: str) -> str:
    job = (
        await c.post(
            "/api/v1/jobs", headers=auth(customer), json={**JOB, "preferred_worker_id": profile_id}
        )
    ).json()
    await c.post(f"/api/v1/jobs/{job['id']}/offer/accept", headers=auth(worker))
    for step in ("worker_en_route", "arrived", "in_progress", "completed"):
        r = await c.post(
            f"/api/v1/jobs/{job['id']}/status", headers=auth(worker), json={"status": step, "lat": job["address"]["lat"], "lng": job["address"]["lng"]}
        )
        assert r.status_code == 200, r.text
    return job["id"]


async def stars(profile_id: str) -> tuple[float, int]:
    async with SessionLocal() as db:
        p = await db.get(WorkerProfile, profile_id)
        assert p is not None
        return p.rating, p.rating_count


@pytest.mark.asyncio
async def test_each_side_rates_the_other_and_only_the_customer_moves_the_stars():
    customer, worker, profile_id = await setup_pair()
    stranger = await make_user()
    try:
        async with client() as c:
            job_id = await finished_job(c, customer, worker, profile_id)
            url = f"/api/v1/jobs/{job_id}/reviews"

            # A stranger to the job cannot review it.
            assert (await c.post(url, headers=auth(stranger), json={"rating": 1})).status_code == 403

            # The worker rates the customer: allowed, and their own stars stay put.
            before = await stars(profile_id)
            assert (await c.post(url, headers=auth(worker), json={"rating": 5})).status_code == 201
            assert await stars(profile_id) == before

            # The customer rates the worker: this is what the stars are made of.
            r = await c.post(url, headers=auth(customer), json={"rating": 4, "quality": 4})
            assert r.status_code == 201, r.text
            rating, count = await stars(profile_id)
            assert count == before[1] + 1

            # Once each.
            again = await c.post(url, headers=auth(customer), json={"rating": 5})
            assert again.status_code == 409
    finally:
        await cleanup(stranger)
        await teardown(customer, worker)


@pytest.mark.asyncio
async def test_nobody_rates_themselves():
    customer, worker, profile_id = await setup_pair()
    try:
        async with client() as c:
            job_id = await finished_job(c, customer, worker, profile_id)
            # An old job with one person on both sides (possible before workers
            # were barred from posting): reviewing it is refused.
            async with SessionLocal() as db:
                worker_user = await db.scalar(
                    select(WorkerProfile.user_id).where(WorkerProfile.id == profile_id)
                )
                await db.execute(update(Job).where(Job.id == job_id).values(customer_id=worker_user))
                await db.commit()
            r = await c.post(
                f"/api/v1/jobs/{job_id}/reviews", headers=auth(worker), json={"rating": 5}
            )
            assert r.status_code == 403
            assert "yourself" in r.json()["detail"]
            # Put it back so teardown finds it under the customer.
            async with SessionLocal() as db:
                await db.execute(update(Job).where(Job.id == job_id).values(customer_id=customer))
                await db.commit()
    finally:
        await teardown(customer, worker)
