"""
Live updates reach the right people, only after the change is real.

An open app holds a WebSocket; when a bid lands on the customer's job, their
socket hears about it at once instead of on the next poll. A change that rolls
back announces nothing, and a socket without a valid token is refused.
"""

import asyncio
import json

import asyncpg
import pytest
from fastapi.testclient import TestClient
from starlette.websockets import WebSocketDisconnect

from app.core.config import settings
from app.core.security import create_token
from app.db.session import SessionLocal, engine
from app.main import app
from app.services import realtime
from tests.test_hire_requests import setup_pair, teardown
from tests.test_registration import JOB

BID = {"amount": 1800, "estimated_duration": "1 hour", "message": "On my way"}


def _until(ws, wanted: set[str], limit: int = 10) -> list[dict]:
    """Read events until every wanted type has arrived (or give up)."""
    seen: list[dict] = []
    for _ in range(limit):
        event = ws.receive_json()
        seen.append(event)
        if wanted <= {e["type"] for e in seen}:
            break
    return seen


@pytest.mark.asyncio
async def test_a_bid_reaches_the_customer_live():
    customer, worker, _ = await setup_pair()
    # The test client runs the app on its own event loop; start it with an
    # empty pool so no connection crosses loops.
    await engine.dispose()

    def scenario() -> list[dict]:
        with TestClient(app) as tc:
            assert tc.portal.call(realtime.hub.wait_ready)
            job = tc.post(
                "/api/v1/jobs",
                headers={"authorization": f"Bearer {create_token(customer, 'access')}"},
                json=JOB,
            ).json()
            with tc.websocket_connect("/api/v1/live") as ws:
                ws.send_json({"token": create_token(customer, "access")})
                assert ws.receive_json()["type"] == "hello"
                ws.send_text("ping")
                assert ws.receive_text() == "pong"
                r = tc.post(
                    f"/api/v1/jobs/{job['id']}/bids",
                    headers={"authorization": f"Bearer {create_token(worker, 'access')}"},
                    json=BID,
                )
                assert r.status_code == 201, r.text
                events = _until(ws, {"bids", "notification"})
                for e in events:
                    if e["type"] in {"bids", "notification"}:
                        assert e["data"]["job_id"] == job["id"]
                return events

    try:
        events = await asyncio.to_thread(scenario)
        assert {"bids", "notification"} <= {e["type"] for e in events}
    finally:
        await engine.dispose()
        await teardown(customer, worker)


@pytest.mark.asyncio
async def test_a_socket_needs_a_valid_token():
    await engine.dispose()

    def scenario() -> None:
        with TestClient(app) as tc:
            for first in ("not json", '{"token": "nonsense"}', "{}"):
                with pytest.raises(WebSocketDisconnect):
                    with tc.websocket_connect("/api/v1/live") as ws:
                        ws.send_text(first)
                        ws.receive_json()

    try:
        await asyncio.to_thread(scenario)
    finally:
        await engine.dispose()


@pytest.mark.asyncio
async def test_only_committed_changes_are_announced():
    dsn = settings.database_url.replace("postgresql+asyncpg://", "postgresql://", 1)
    heard: asyncio.Queue = asyncio.Queue()
    listener = await asyncpg.connect(dsn)
    await listener.add_listener(realtime.CHANNEL, lambda *a: heard.put_nowait(a[-1]))
    try:
        async with SessionLocal() as db:
            await realtime.publish(db, ["someone"], "bids", job_id="rolled-back")
            await db.rollback()
        async with SessionLocal() as db:
            await realtime.publish(db, ["someone"], "bids", job_id="kept")
            await db.commit()
        payload = json.loads(await asyncio.wait_for(heard.get(), 5))
        assert payload["d"]["job_id"] == "kept"
        assert heard.empty()
    finally:
        await listener.close()


@pytest.mark.asyncio
async def test_an_open_worker_socket_counts_as_listening():
    """
    The apps stop polling for offers while the socket is up, so the socket
    itself must keep the worker in dispatch and show them as active.
    """
    from datetime import UTC, datetime, timedelta

    from sqlalchemy import update

    from app.models import WorkerProfile

    customer, worker, profile_id = await setup_pair()
    async with SessionLocal() as db:
        # Switched on long ago, not heard from since: "available", not "active".
        await db.execute(
            update(WorkerProfile)
            .where(WorkerProfile.id == profile_id)
            .values(listening_at=None, location_updated_at=datetime.now(UTC) - timedelta(hours=1))
        )
        await db.commit()
    await engine.dispose()

    def scenario() -> tuple[str, str]:
        with TestClient(app) as tc:
            before = tc.get(f"/api/v1/workers/{profile_id}").json()["presence"]
            with tc.websocket_connect("/api/v1/live") as ws:
                ws.send_json({"token": create_token(worker, "access")})
                assert ws.receive_json()["type"] == "hello"
                ws.send_text("ping")
                assert ws.receive_text() == "pong"
                after = tc.get(f"/api/v1/workers/{profile_id}").json()["presence"]
            return before, after

    try:
        before, after = await asyncio.to_thread(scenario)
        assert before == "available"
        assert after == "active"
        async with SessionLocal() as db:
            profile = await db.get(WorkerProfile, profile_id)
            assert profile.listening_at is not None
    finally:
        await engine.dispose()
        await teardown(customer, worker)


def test_areas_of_a_change():
    from app.services.sync import area_of

    assert area_of("/me/billing/subscribe") == "billing"
    assert area_of("/me/payment-methods") == "payment_methods"
    assert area_of("/workers/me/skills") == "worker"
    assert area_of("/jobs/abc/status") == "jobs"
    assert area_of("/me") == "profile"
    assert area_of("/workers/me/location") is None
    assert area_of("/jobs/abc/typing") is None
    assert area_of("/admin/rules") is None


@pytest.mark.asyncio
async def test_a_change_on_one_device_reaches_the_others():
    """Signed in on two phones: a payment number added on one shows on the other."""
    customer, worker, _ = await setup_pair()
    await engine.dispose()

    def scenario() -> tuple[dict, dict]:
        token = create_token(customer, "access")
        with TestClient(app) as tc:
            assert tc.portal.call(realtime.hub.wait_ready)
            with tc.websocket_connect("/api/v1/live") as android, tc.websocket_connect("/api/v1/live") as iphone:
                for ws in (android, iphone):
                    ws.send_json({"token": token})
                    assert ws.receive_json()["type"] == "hello"
                r = tc.post(
                    "/api/v1/me/payment-methods",
                    headers={"authorization": f"Bearer {token}"},
                    json={"type": "mobile_money", "label": "M-Pesa", "masked_ref": "•••321"},
                )
                assert r.status_code in (200, 201), r.text
                got = []
                for ws in (android, iphone):
                    got.append(next(e for e in _until(ws, {"sync"}) if e["type"] == "sync"))
                return got[0], got[1]

    try:
        a, b = await asyncio.to_thread(scenario)
        assert a["data"]["area"] == b["data"]["area"] == "payment_methods"
    finally:
        await engine.dispose()
        await teardown(customer, worker)
