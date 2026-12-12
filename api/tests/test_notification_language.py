"""Notifications arrive in the recipient's language."""

import pytest

from tests.test_hire_requests import setup_pair, teardown, titles
from tests.test_media_endpoints import auth, client
from tests.test_registration import JOB


@pytest.mark.asyncio
async def test_a_swahili_customer_hears_in_swahili_and_an_english_worker_in_english():
    customer, worker, profile_id = await setup_pair()
    try:
        async with client() as c:
            assert (await c.patch("/api/v1/me", headers=auth(customer), json={"locale": "sw"})).status_code == 200
            job = (await c.post("/api/v1/jobs", headers=auth(customer), json={**JOB, "preferred_worker_id": profile_id})).json()
            # The worker (English) is asked in English.
            assert any(t.startswith("Hire request from") for t in await titles(worker))
            await c.post(f"/api/v1/jobs/{job['id']}/offer/accept", headers=auth(worker))
            await c.post(f"/api/v1/jobs/{job['id']}/status", headers=auth(worker), json={"status": "worker_en_route"})
            said = await titles(customer)
            assert any("amekubali ombi lako" in t for t in said), said
            assert any("yuko njiani" in t for t in said), said
            assert not any("accepted your request" in t for t in said)
    finally:
        await teardown(customer, worker)


@pytest.mark.asyncio
async def test_errors_come_back_in_the_language_asked_for():
    async with client() as c:
        en = await c.get("/api/v1/jobs/does-not-exist", headers={"accept-language": "en"})
        sw = await c.get("/api/v1/jobs/does-not-exist", headers={"accept-language": "sw"})
        assert en.status_code == sw.status_code == 401
        assert en.json()["detail"] == "Not authenticated"
        assert sw.json()["detail"] == "Tafadhali ingia kwanza"
