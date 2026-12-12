"""
Phone push reaches the right phone, once, and forgets dead ones.

A bid on a customer's job queues a push next to the in-app alert; the sender
delivers it to every phone that customer registered, drops tokens the
provider says are gone, gives up on pushes nobody can receive and never sends
one that has gone stale.
"""

import json
from datetime import UTC, datetime, timedelta

import httpx
import pytest
from sqlalchemy import select, update

from app.db.session import SessionLocal
from app.models import Device, Notification
from app.models.enums import IdentityStatus, NotificationChannel, NotificationStatus, Role
from app.services import push
from tests.test_hire_requests import setup_pair, teardown
from tests.test_media_endpoints import auth, client
from tests.test_registration import JOB, cleanup, make_user

BID = {"amount": 1800, "estimated_duration": "1 hour", "message": "On my way"}
TOKEN = "fcm-token-for-a-test-phone-" + "x" * 20
DEAD = "fcm-token-of-an-uninstalled-app-" + "y" * 20


class FakeSender:
    def __init__(self, gone: set[str] = frozenset()) -> None:
        self.sent: list[tuple[str, str, push.Push]] = []
        self.gone = gone

    async def send(self, token: str, platform: str, p: push.Push) -> push.Outcome:
        self.sent.append((token, platform, p))
        return push.Outcome.GONE if token in self.gone else push.Outcome.SENT


@pytest.fixture
def sender():
    fake = FakeSender(gone={DEAD})
    push.set_sender(fake)
    yield fake
    push.set_sender(None)


async def _push_rows(user_id: str) -> list[Notification]:
    async with SessionLocal() as db:
        return list(
            await db.scalars(
                select(Notification).where(
                    Notification.user_id == user_id,
                    Notification.channel == NotificationChannel.PUSH,
                )
            )
        )


@pytest.mark.asyncio
async def test_a_phone_registers_and_moves_with_whoever_signs_in():
    first = await make_user(Role.CUSTOMER, status=IdentityStatus.APPROVED)
    second = await make_user(Role.CUSTOMER, status=IdentityStatus.APPROVED)
    try:
        async with client() as c:
            body = {"token": TOKEN, "platform": "android"}
            assert (await c.post("/api/v1/me/devices", headers=auth(first), json=body)).status_code == 204
            # Same token again (app restart): still one row.
            assert (await c.post("/api/v1/me/devices", headers=auth(first), json=body)).status_code == 204
            # Handed to someone else, who signs in: the phone is theirs now.
            assert (await c.post("/api/v1/me/devices", headers=auth(second), json=body)).status_code == 204
            async with SessionLocal() as db:
                owners = list(await db.scalars(select(Device.user_id).where(Device.push_token == TOKEN)))
            assert owners == [second]

            # The previous owner cannot unregister it; the current one can.
            await c.delete(f"/api/v1/me/devices/{TOKEN}", headers=auth(first))
            async with SessionLocal() as db:
                assert await db.scalar(select(Device).where(Device.push_token == TOKEN)) is not None
            r = await c.delete(f"/api/v1/me/devices/{TOKEN}", headers=auth(second))
            assert r.status_code == 204
            async with SessionLocal() as db:
                assert await db.scalar(select(Device).where(Device.push_token == TOKEN)) is None

            bad = await c.post(
                "/api/v1/me/devices", headers=auth(first), json={"token": TOKEN, "platform": "fax"}
            )
            assert bad.status_code == 422
    finally:
        await cleanup(first, second)


@pytest.mark.asyncio
async def test_a_bid_pushes_to_the_customers_phones(sender):
    customer, worker, _ = await setup_pair()
    try:
        async with client() as c:
            for token, platform in ((TOKEN, "ios"), (DEAD, "android")):
                r = await c.post(
                    "/api/v1/me/devices",
                    headers=auth(customer),
                    json={"token": token, "platform": platform},
                )
                assert r.status_code == 204
            job = (await c.post("/api/v1/jobs", headers=auth(customer), json=JOB)).json()
            r = await c.post(f"/api/v1/jobs/{job['id']}/bids", headers=auth(worker), json=BID)
            assert r.status_code == 201, r.text

        await push.deliver_pending()

        mine = [s for s in sender.sent if s[0] in (TOKEN, DEAD)]
        assert {s[0] for s in mine} == {TOKEN, DEAD}
        delivered = next(p for t, _, p in mine if t == TOKEN)
        assert delivered.data["job_id"] == job["id"]
        assert all(isinstance(v, str) for v in delivered.data.values())

        rows = await _push_rows(customer)
        assert rows and all(r.status is NotificationStatus.SENT for r in rows)
        # The uninstalled app's token is forgotten; the live one stays.
        async with SessionLocal() as db:
            tokens = set(await db.scalars(select(Device.push_token).where(Device.user_id == customer)))
        assert tokens == {TOKEN}

        # Nothing goes out twice.
        sender.sent.clear()
        await push.deliver_pending()
        assert not [s for s in sender.sent if s[0] == TOKEN]
    finally:
        await teardown(customer, worker)


@pytest.mark.asyncio
async def test_no_phone_or_too_late_means_no_push(sender):
    customer, worker, _ = await setup_pair()
    try:
        async with client() as c:
            job = (await c.post("/api/v1/jobs", headers=auth(customer), json=JOB)).json()
            r = await c.post(f"/api/v1/jobs/{job['id']}/bids", headers=auth(worker), json=BID)
            assert r.status_code == 201
        await push.deliver_pending()
        rows = await _push_rows(customer)
        assert rows and all(r.status is NotificationStatus.FAILED for r in rows)

        # A push queued long ago is dropped even once a phone exists.
        async with client() as c:
            await c.post(
                "/api/v1/me/devices", headers=auth(customer), json={"token": TOKEN, "platform": "ios"}
            )
        async with SessionLocal() as db:
            await db.execute(
                update(Notification)
                .where(Notification.user_id == customer, Notification.channel == NotificationChannel.PUSH)
                .values(status=NotificationStatus.QUEUED, created_at=datetime.now(UTC) - timedelta(hours=1))
            )
            await db.commit()
        await push.deliver_pending()
        assert not [s for s in sender.sent if s[0] == TOKEN]
        assert all(r.status is NotificationStatus.FAILED for r in await _push_rows(customer))
    finally:
        await teardown(customer, worker)


@pytest.mark.asyncio
async def test_fcm_sender_speaks_http_v1(tmp_path):
    from cryptography.hazmat.primitives import serialization
    from cryptography.hazmat.primitives.asymmetric import rsa

    key = rsa.generate_private_key(public_exponent=65537, key_size=2048)
    pem = key.private_bytes(
        serialization.Encoding.PEM, serialization.PrivateFormat.PKCS8, serialization.NoEncryption()
    ).decode()
    creds = tmp_path / "sa.json"
    creds.write_text(
        '{"project_id": "kazi-test", "client_email": "push@kazi-test.iam.gserviceaccount.com", '
        f'"private_key": {json.dumps(pem)}}}'
    )
    seen: list[httpx.Request] = []

    def handler(request: httpx.Request) -> httpx.Response:
        seen.append(request)
        if request.url.host == "oauth2.googleapis.com":
            return httpx.Response(200, json={"access_token": "ya29.test", "expires_in": 3600})
        token = json.loads(request.content)["message"]["token"]
        if token == DEAD:
            return httpx.Response(404, json={"error": {"status": "NOT_FOUND"}})
        if token == "busy":
            return httpx.Response(503, json={"error": {"status": "UNAVAILABLE"}})
        return httpx.Response(200, json={"name": "projects/kazi-test/messages/1"})

    fcm = push.FcmSender(str(creds))
    fcm._client = httpx.AsyncClient(transport=httpx.MockTransport(handler))
    p = push.Push(title="New offer", body="TSh 1,800", data={"job_id": "j1"})

    assert await fcm.send(TOKEN, "android", p) is push.Outcome.SENT
    assert await fcm.send(DEAD, "android", p) is push.Outcome.GONE
    assert await fcm.send("busy", "ios", p) is push.Outcome.RETRY

    sends = [r for r in seen if r.url.host == "fcm.googleapis.com"]
    assert str(sends[0].url).endswith("/v1/projects/kazi-test/messages:send")
    assert sends[0].headers["authorization"] == "Bearer ya29.test"
    msg = json.loads(sends[0].content)["message"]
    assert msg["notification"] == {"title": "New offer", "body": "TSh 1,800"}
    assert msg["android"]["notification"]["channel_id"] == push.ANDROID_CHANNEL
    # One access token serves every send until it nears expiry.
    assert len([r for r in seen if r.url.host == "oauth2.googleapis.com"]) == 1
