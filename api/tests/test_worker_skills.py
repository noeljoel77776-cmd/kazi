"""
A worker manages their own trades.

They add a skill and are matched on it at once, though it shows unverified
until KAZI checks it; they drop one they no longer offer, but never one a
customer is relying on right now; and they always keep at least one.
"""

import pytest

from app.models.enums import IdentityStatus, Role
from tests.test_hire_requests import setup_pair, teardown
from tests.test_media_endpoints import auth, client
from tests.test_registration import JOB, cleanup, make_user

SKILLS = "/api/v1/workers/me/skills"


def slugs(worker: dict) -> dict[str, bool]:
    return {s["slug"]: s["verified"] for s in worker["skills"]}


@pytest.mark.asyncio
async def test_add_and_drop_skills():
    customer, worker, _ = await setup_pair()
    try:
        async with client() as c:
            r = await c.put(SKILLS, headers=auth(worker), json={"service_slugs": ["plumbing", "electrical"]})
            assert r.status_code == 200, r.text
            got = slugs(r.json())
            assert set(got) == {"plumbing", "electrical"}
            assert got["electrical"] is False  # new: matched on, not yet ticked

            r = await c.put(SKILLS, headers=auth(worker), json={"service_slugs": ["electrical"]})
            assert r.status_code == 200
            assert set(slugs(r.json())) == {"electrical"}

            # Never none, never made up.
            assert (await c.put(SKILLS, headers=auth(worker), json={"service_slugs": []})).status_code == 422
            bad = await c.put(SKILLS, headers=auth(worker), json={"service_slugs": ["juggling"]})
            assert bad.status_code == 400
            # And only workers have skills to set.
            assert (await c.put(SKILLS, headers=auth(customer), json={"service_slugs": ["plumbing"]})).status_code == 403
    finally:
        await teardown(customer, worker)


@pytest.mark.asyncio
async def test_a_skill_with_an_open_bid_stays():
    customer, worker, _ = await setup_pair()
    try:
        async with client() as c:
            await c.put(SKILLS, headers=auth(worker), json={"service_slugs": ["plumbing", "electrical"]})
            job = (await c.post("/api/v1/jobs", headers=auth(customer), json=JOB)).json()  # plumbing
            bid = await c.post(
                f"/api/v1/jobs/{job['id']}/bids",
                headers=auth(worker),
                json={"amount": 1500, "estimated_duration": "1 hour", "message": "Can do"},
            )
            assert bid.status_code == 201, bid.text

            r = await c.put(SKILLS, headers=auth(worker), json={"service_slugs": ["electrical"]})
            assert r.status_code == 409
            assert "Plumbing" in r.json()["detail"]
            sw = await c.put(
                SKILLS, headers={**auth(worker), "accept-language": "sw"}, json={"service_slugs": ["electrical"]}
            )
            assert sw.json()["detail"].startswith("Maliza kazi yako")
    finally:
        await teardown(customer, worker)


@pytest.mark.asyncio
async def test_kazi_ticks_a_skill():
    customer, worker, profile_id = await setup_pair()
    admin = await make_user(Role.ADMIN, status=IdentityStatus.APPROVED)
    try:
        async with client() as c:
            me = (await c.put(SKILLS, headers=auth(worker), json={"service_slugs": ["plumbing", "electrical"]})).json()
            sid = next(s["service_id"] for s in me["skills"] if s["slug"] == "electrical")
            url = f"/api/v1/admin/workers/{profile_id}/skills/{sid}/verify"
            assert (await c.post(url, headers=auth(worker))).status_code == 403
            assert (await c.post(url, headers=auth(admin))).status_code == 200
            public = (await c.get(f"/api/v1/workers/{profile_id}")).json()
            assert slugs(public)["electrical"] is True
    finally:
        await cleanup(admin)
        await teardown(customer, worker)


@pytest.mark.asyncio
async def test_edit_just_the_headline():
    customer, worker, _ = await setup_pair()
    try:
        async with client() as c:
            r = await c.patch("/api/v1/workers/me/profile", headers=auth(worker),
                              json={"headline": "Plumber & electrician", "service_radius_km": 15})
            assert r.status_code == 200, r.text
            body = r.json()
            assert body["headline"] == "Plumber & electrician"
            assert body["service_radius_km"] == 15
            # Untouched fields stay; clearing the bio is allowed.
            r = await c.patch("/api/v1/workers/me/profile", headers=auth(worker), json={"bio": ""})
            assert r.json()["headline"] == "Plumber & electrician" and r.json()["bio"] is None
            too_short = await c.patch("/api/v1/workers/me/profile", headers=auth(worker), json={"headline": "x"})
            assert too_short.status_code == 422
    finally:
        await teardown(customer, worker)
