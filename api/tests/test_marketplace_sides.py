"""
Each side of the marketplace does its own part.

Workers take jobs and never post them; a worker can close a negotiation by
taking the customer's counter; and nobody is ever offered themselves to hire.
"""

import pytest

from tests.test_hire_requests import setup_pair, teardown
from tests.test_media_endpoints import auth, client
from tests.test_registration import JOB

BID = {"amount": 1800, "estimated_duration": "1 hour", "message": "I have the parts."}


@pytest.mark.asyncio
async def test_a_worker_cannot_post_a_job():
    customer, worker, _ = await setup_pair()
    try:
        async with client() as c:
            r = await c.post("/api/v1/jobs", headers=auth(worker), json=JOB)
            assert r.status_code == 403
            assert "cannot post" in r.json()["detail"]
            # And said in Swahili to someone using the app in Swahili.
            sw = await c.post(
                "/api/v1/jobs", headers={**auth(worker), "accept-language": "sw"}, json=JOB
            )
            assert "haziwezi kutuma kazi" in sw.json()["detail"]
    finally:
        await teardown(customer, worker)


@pytest.mark.asyncio
async def test_a_worker_accepts_the_customers_counter():
    customer, worker, profile_id = await setup_pair()
    try:
        async with client() as c:
            job = (await c.post("/api/v1/jobs", headers=auth(customer), json=JOB)).json()
            bid = await c.post(f"/api/v1/jobs/{job['id']}/bids", headers=auth(worker), json=BID)
            assert bid.status_code == 201, bid.text
            bid_id = bid.json()["id"]

            # Their own price is the offer: accepting it is the customer's move.
            early = await c.post(
                f"/api/v1/jobs/{job['id']}/bids/{bid_id}/accept", headers=auth(worker)
            )
            assert early.status_code == 409

            counter = await c.post(
                f"/api/v1/jobs/{job['id']}/bids/{bid_id}/counter",
                headers=auth(customer),
                json={"amount": 1500, "note": "Small job"},
            )
            assert counter.status_code == 200, counter.text

            took = await c.post(
                f"/api/v1/jobs/{job['id']}/bids/{bid_id}/accept", headers=auth(worker)
            )
            assert took.status_code == 200, took.text
            settled = took.json()
            assert settled["status"] == "worker_selected"
            assert settled["agreed_price"] == 1500  # the customer's number
            assert settled["worker"]["id"] == profile_id

            # The customer hears about it.
            notes = (await c.get("/api/v1/me/notifications", headers=auth(customer))).json()
            assert any("accepted your price" in n["title"] for n in notes)
    finally:
        await teardown(customer, worker)


@pytest.mark.asyncio
async def test_nobody_is_offered_themselves():
    customer, worker, profile_id = await setup_pair()
    try:
        async with client() as c:
            near = {"lat": -6.771, "lng": 39.26, "limit": 100}
            mine = (await c.get("/api/v1/workers", headers=auth(worker), params=near)).json()
            assert profile_id not in [w["id"] for w in mine]
            # Everyone else still sees them.
            theirs = (await c.get("/api/v1/workers", headers=auth(customer), params=near)).json()
            assert profile_id in [w["id"] for w in theirs]
            signed_out = (await c.get("/api/v1/workers", params=near)).json()
            assert profile_id in [w["id"] for w in signed_out]
    finally:
        await teardown(customer, worker)


@pytest.mark.asyncio
async def test_cancelling_a_job_closes_its_bids():
    customer, worker, _ = await setup_pair()
    try:
        async with client() as c:
            job = (await c.post("/api/v1/jobs", headers=auth(customer), json=JOB)).json()
            bid = await c.post(f"/api/v1/jobs/{job['id']}/bids", headers=auth(worker), json=BID)
            assert bid.status_code == 201, bid.text
            mine = (await c.get("/api/v1/jobs/bids/mine", headers=auth(worker))).json()
            assert [b["job_id"] for b in mine] == [job["id"]]

            r = await c.post(f"/api/v1/jobs/{job['id']}/cancel", headers=auth(customer), json={"reason": "not_needed"})
            assert r.status_code == 200, r.text
            # The worker's live bids no longer include it, and the bid is closed.
            assert (await c.get("/api/v1/jobs/bids/mine", headers=auth(worker))).json() == []
            bids = (await c.get(f"/api/v1/jobs/{job['id']}/bids", headers=auth(customer))).json()
            assert bids[0]["status"] == "rejected"
    finally:
        await teardown(customer, worker)
