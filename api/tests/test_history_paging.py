"""
History is the whole record, found and paged by the server.

The apps used to fetch the latest 100 jobs and filter those; a busy worker's
older work vanished from History and from search. Now the server searches,
filters, sorts and pages, and notifications page without repeats.
"""

from datetime import UTC, datetime, timedelta

import pytest
from sqlalchemy import update

from app.db.session import SessionLocal
from app.models import Job
from app.models.enums import IdentityStatus, JobStatus, Role
from app.services.notifications import notify
from tests.test_hire_requests import setup_pair, teardown
from tests.test_media_endpoints import auth, client
from tests.test_registration import JOB, cleanup, make_user


async def _finished_jobs(customer: str, n: int) -> list[str]:
    """`n` jobs, older as the index grows; every third cancelled, the rest paid."""
    ids = []
    async with client() as c:
        for i in range(n):
            body = {**JOB, "task": f"Leak repair {i:02d}"}
            r = await c.post("/api/v1/jobs", headers=auth(customer), json=body)
            assert r.status_code == 201, r.text
            ids.append(r.json()["id"])
    now = datetime.now(UTC)
    async with SessionLocal() as db:
        for i, job_id in enumerate(ids):
            await db.execute(
                update(Job)
                .where(Job.id == job_id)
                .values(
                    status=JobStatus.CANCELLED if i % 3 == 2 else JobStatus.PAID,
                    agreed_price=1000 + i * 100,
                    scheduled_for=now - timedelta(days=i * 5),
                )
            )
        await db.commit()
    return ids


@pytest.mark.asyncio
async def test_history_pages_through_everything():
    customer, worker, _ = await setup_pair()
    try:
        ids = await _finished_jobs(customer, 25)
        seen: list[str] = []
        offset: int | None = 0
        async with client() as c:
            while offset is not None:
                r = await c.get(
                    "/api/v1/jobs/history",
                    headers=auth(customer),
                    params={"offset": offset, "limit": 10},
                )
                assert r.status_code == 200, r.text
                page = r.json()
                assert page["total"] == 25
                seen += [j["id"] for j in page["items"]]
                offset = page["next_offset"]
        assert seen == ids  # newest first, nothing repeated, nothing missed
    finally:
        await teardown(customer, worker)


@pytest.mark.asyncio
async def test_history_filters_search_and_sorts_on_the_server():
    customer, worker, _ = await setup_pair()
    try:
        ids = await _finished_jobs(customer, 12)
        async with client() as c:
            get = lambda **p: c.get("/api/v1/jobs/history", headers=auth(customer), params=p)

            page = (await get()).json()
            # 12 jobs: indexes 2, 5, 8, 11 cancelled.
            assert page["counts"] == {"all": 12, "done": 8, "cancelled": 4, "disputed": 0}
            paid = [1000 + i * 100 for i in range(12) if i % 3 != 2]
            assert page["value"] == sum(paid)
            assert [s["slug"] for s in page["services"]] == ["plumbing"]

            cancelled = (await get(status="cancelled")).json()
            assert cancelled["total"] == 4 and cancelled["value"] == 0
            assert {j["status"] for j in cancelled["items"]} == {"cancelled"}
            # Chips keep describing the other statuses while one is picked.
            assert cancelled["counts"]["done"] == 8

            # Last 30 days: scheduled 0, 5 … 30 days ago → indexes 0–6 (30 is
            # on the edge and may fall either side by a second).
            month = (await get(period="month")).json()
            assert month["total"] in (6, 7)

            # Search reaches past the newest page.
            found = (await get(q="repair 11")).json()
            assert [j["id"] for j in found["items"]] == [ids[11]]
            # % and _ are text, not wildcards.
            assert (await get(q="%")).json()["total"] == 0

            high = (await get(sort="price_high", limit=3)).json()
            assert [j["agreed_price"] for j in high["items"]] == [2100, 2000, 1900]

            assert (await get(service="cleaning")).json()["total"] == 0
            assert (await get(status="bogus")).status_code == 422

        # Someone else sees none of it.
        other = await make_user(Role.CUSTOMER, status=IdentityStatus.APPROVED)
        try:
            async with client() as c:
                r = await c.get("/api/v1/jobs/history", headers=auth(other))
            assert r.json()["total"] == 0 and r.json()["items"] == []
        finally:
            await cleanup(other)
    finally:
        await teardown(customer, worker)


@pytest.mark.asyncio
async def test_notifications_page_without_repeats():
    user = await make_user(Role.CUSTOMER, status=IdentityStatus.APPROVED)
    try:
        async with SessionLocal() as db:
            for i in range(7):
                await notify(db, user_id=user, title=f"Alert {i}", body="b")
            await db.commit()
        async with client() as c:
            first = (await c.get("/api/v1/me/notifications", headers=auth(user), params={"limit": 3})).json()
            assert len(first) == 3

            # A new alert lands while the person is scrolling.
            async with SessionLocal() as db:
                await notify(db, user_id=user, title="Late arrival", body="b")
                await db.commit()

            titles = [n["title"] for n in first]
            before = first[-1]["id"]
            while True:
                page = (
                    await c.get(
                        "/api/v1/me/notifications",
                        headers=auth(user),
                        params={"limit": 3, "before": before},
                    )
                ).json()
                titles += [n["title"] for n in page]
                if len(page) < 3:
                    break
                before = page[-1]["id"]
            assert sorted(titles) == sorted(f"Alert {i}" for i in range(7))

            other = await make_user(Role.CUSTOMER, status=IdentityStatus.APPROVED)
            try:
                r = await c.get(
                    "/api/v1/me/notifications", headers=auth(other), params={"before": before}
                )
                assert r.status_code == 404
            finally:
                await cleanup(other)
    finally:
        await cleanup(user)
