"""
The job conversation reads like a messaging app: the sender sees when a
message was seen, and each side sees the other typing.
"""

import pytest

from tests.test_hire_requests import setup_pair, teardown
from tests.test_media_endpoints import auth, client
from tests.test_registration import JOB


@pytest.mark.asyncio
async def test_seen_receipts_and_typing():
    customer, worker, profile_id = await setup_pair()
    try:
        async with client() as c:
            job = (await c.post("/api/v1/jobs", headers=auth(customer), json={**JOB, "preferred_worker_id": profile_id})).json()
            assert (await c.post(f"/api/v1/jobs/{job['id']}/offer/accept", headers=auth(worker))).status_code == 200
            path = f"/api/v1/jobs/{job['id']}"

            # The worker types, and the customer sees it.
            assert (await c.post(f"{path}/typing", headers=auth(worker))).status_code == 204
            assert (await c.get(f"{path}/chat", headers=auth(customer))).json()["typing"] is True
            # Nobody sees their own typing.
            assert (await c.get(f"{path}/chat", headers=auth(worker))).json()["typing"] is False

            sent = await c.post(f"{path}/messages", headers=auth(worker), json={"body": "On my way"})
            assert sent.status_code == 201
            # Sending ends the typing, and the message is not yet seen.
            mine = (await c.get(f"{path}/chat", headers=auth(worker))).json()
            assert mine["messages"][0]["read_at"] is None
            theirs = (await c.get(f"{path}/chat", headers=auth(customer))).json()
            assert theirs["typing"] is False
            # The customer opened it; the worker now sees "Seen".
            mine = (await c.get(f"{path}/chat", headers=auth(worker))).json()
            assert mine["messages"][0]["read_at"] is not None

            # The inbox behind the chat icon lists the conversation from both
            # sides, with the unread count for whoever has not read it.
            await c.post(f"{path}/messages", headers=auth(customer), json={"body": "Gate is open"})
            inbox = (await c.get("/api/v1/me/conversations", headers=auth(worker))).json()
            row = next(r for r in inbox if r["job_id"] == job["id"])
            assert row["unread"] == 1 and row["last_message"] == "Gate is open"
            assert row["as_worker"] is True and row["with_name"] == "Registration Test"
            row = next(r for r in (await c.get("/api/v1/me/conversations", headers=auth(customer))).json() if r["job_id"] == job["id"])
            assert row["unread"] == 0 and row["last_from_me"] is True
    finally:
        await teardown(customer, worker)
