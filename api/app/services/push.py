"""
Phone push: reach someone whose app is closed.

The live socket (services/realtime) only helps while the app is open. A worker
with the phone in a pocket still has to hear "new job nearby", and a customer
still has to hear "your worker has arrived". `notify(..., channels=(IN_APP,
PUSH))` already writes a QUEUED push row next to the in-app one; this module
is the delivery worker over those rows.

- Phones register their push token with `POST /me/devices` after sign-in and
  remove it on sign-out, so a shared phone never shows the last person's news.
- Every API process runs a `PushWorker`. It wakes the moment a push row is
  committed (the realtime hub relays the nudge) and every half minute as a
  safety net, and claims rows with `FOR UPDATE SKIP LOCKED`, so however many
  processes run, each push goes out once.
- One sender covers both platforms: Firebase Cloud Messaging delivers to
  Android itself and to iPhones through the APNs key uploaded to the Firebase
  project. Without credentials the console sender logs instead.
- A token the provider says is dead is deleted; a push nobody could receive
  is marked FAILED; one older than `push_max_age_minutes` is dropped unsent.
"""

from __future__ import annotations

import asyncio
import contextlib
import json
import logging
import time
from dataclasses import dataclass
from datetime import UTC, datetime, timedelta
from enum import StrEnum
from typing import Protocol

import httpx
import jwt
from sqlalchemy import delete, select

from app.core.config import settings
from app.db.session import SessionLocal
from app.models import Device, Notification
from app.models.enums import NotificationChannel, NotificationStatus

log = logging.getLogger(__name__)

#: Android notification channel the app creates on start (MainActivity.kt).
ANDROID_CHANNEL = "kazi_alerts"


class Outcome(StrEnum):
    SENT = "sent"
    #: The token no longer exists (app removed, data cleared): forget it.
    GONE = "gone"
    #: Provider trouble; try again on a later round.
    RETRY = "retry"


@dataclass(frozen=True)
class Push:
    title: str
    body: str
    data: dict[str, str]


class Sender(Protocol):
    async def send(self, token: str, platform: str, push: Push) -> Outcome: ...


class ConsoleSender:
    """Development: log what would have reached the phone."""

    async def send(self, token: str, platform: str, push: Push) -> Outcome:
        log.info("push (console) %s …%s: %s — %s", platform, token[-6:], push.title, push.body)
        return Outcome.SENT


class FcmSender:
    """Firebase Cloud Messaging HTTP v1, authorised as a service account."""

    _SCOPE = "https://www.googleapis.com/auth/firebase.messaging"

    def __init__(self, credentials_file: str) -> None:
        with open(credentials_file) as f:
            info = json.load(f)
        self._email = info["client_email"]
        self._key = info["private_key"]
        self._token_uri = info.get("token_uri", "https://oauth2.googleapis.com/token")
        self._url = f"https://fcm.googleapis.com/v1/projects/{info['project_id']}/messages:send"
        self._client = httpx.AsyncClient(timeout=10)
        self._access: tuple[str, float] | None = None
        self._lock = asyncio.Lock()

    async def _bearer(self) -> str:
        async with self._lock:
            if self._access is None or self._access[1] < time.time() + 60:
                now = int(time.time())
                assertion = jwt.encode(
                    {
                        "iss": self._email,
                        "scope": self._SCOPE,
                        "aud": self._token_uri,
                        "iat": now,
                        "exp": now + 3600,
                    },
                    self._key,
                    algorithm="RS256",
                )
                r = await self._client.post(
                    self._token_uri,
                    data={
                        "grant_type": "urn:ietf:params:oauth:grant-type:jwt-bearer",
                        "assertion": assertion,
                    },
                )
                r.raise_for_status()
                body = r.json()
                self._access = (body["access_token"], now + int(body.get("expires_in", 3600)))
            return self._access[0]

    def message(self, token: str, push: Push) -> dict:
        return {
            "message": {
                "token": token,
                "notification": {"title": push.title, "body": push.body},
                "data": push.data,
                "android": {
                    "priority": "high",
                    "notification": {"channel_id": ANDROID_CHANNEL, "sound": "default"},
                },
                "apns": {
                    "headers": {"apns-priority": "10"},
                    "payload": {"aps": {"sound": "default"}},
                },
            }
        }

    async def send(self, token: str, platform: str, push: Push) -> Outcome:
        try:
            r = await self._client.post(
                self._url,
                headers={"authorization": f"Bearer {await self._bearer()}"},
                json=self.message(token, push),
            )
        except httpx.HTTPError as exc:
            log.warning("fcm unreachable: %s", exc)
            return Outcome.RETRY
        if r.status_code == 200:
            return Outcome.SENT
        if r.status_code == 401:
            self._access = None
        try:
            status = r.json()["error"]["status"]
        except (ValueError, KeyError, TypeError):
            status = ""
        # UNREGISTERED: the app is gone. INVALID_ARGUMENT on a token we stored
        # means it was never a real token; neither will ever work.
        if r.status_code == 404 or status in ("UNREGISTERED", "INVALID_ARGUMENT"):
            return Outcome.GONE
        log.warning("fcm %s %s", r.status_code, r.text[:200])
        return Outcome.RETRY


_sender: Sender | None = None


def get_sender() -> Sender | None:
    """The configured sender, or None when push is off."""
    global _sender
    if settings.push_provider == "off":
        return None
    if _sender is None:
        if settings.push_provider == "fcm":
            if not settings.fcm_credentials_file:
                raise RuntimeError("PUSH_PROVIDER=fcm needs FCM_CREDENTIALS_FILE")
            _sender = FcmSender(settings.fcm_credentials_file)
        else:
            _sender = ConsoleSender()
    return _sender


def set_sender(sender: Sender | None) -> None:
    """For tests: swap the sender (None restores the configured one)."""
    global _sender
    _sender = sender


def _push_for(row: Notification) -> Push:
    data = {k: str(v) for k, v in (row.data or {}).items() if v is not None}
    data["notification_id"] = row.id
    return Push(title=row.title, body=row.body, data=data)


async def deliver_pending(batch: int = 100) -> int:
    """Send one batch of queued pushes; returns how many rows it settled."""
    sender = get_sender()
    if sender is None:
        return 0
    now = datetime.now(UTC)
    async with SessionLocal() as db:
        rows = list(
            await db.scalars(
                select(Notification)
                .where(
                    Notification.channel == NotificationChannel.PUSH,
                    Notification.status == NotificationStatus.QUEUED,
                )
                .order_by(Notification.created_at)
                .limit(batch)
                .with_for_update(skip_locked=True)
            )
        )
        if not rows:
            return 0
        fresh = [r for r in rows if r.created_at >= now - timedelta(minutes=settings.push_max_age_minutes)]
        for row in rows:
            if row not in fresh:
                row.status = NotificationStatus.FAILED
        devices: dict[str, list[Device]] = {}
        if fresh:
            for d in await db.scalars(
                select(Device).where(Device.user_id.in_({r.user_id for r in fresh}))
            ):
                devices.setdefault(d.user_id, []).append(d)

        jobs = [
            (row, device)
            for row in fresh
            for device in devices.get(row.user_id, ())
        ]
        outcomes = await asyncio.gather(
            *(sender.send(device.push_token, device.platform, _push_for(row)) for row, device in jobs)
        )
        results: dict[str, set[Outcome]] = {}
        gone: set[str] = set()
        for (row, device), outcome in zip(jobs, outcomes):
            results.setdefault(row.id, set()).add(outcome)
            if outcome is Outcome.GONE:
                gone.add(device.id)

        settled = len(rows) - len(fresh)
        for row in fresh:
            got = results.get(row.id, set())
            if Outcome.SENT in got:
                row.status = NotificationStatus.SENT
                row.sent_at = now
            elif Outcome.RETRY in got:
                continue  # left QUEUED for the next round, until it goes stale
            else:
                # No phone registered, or every token was dead.
                row.status = NotificationStatus.FAILED
            settled += 1
        if gone:
            await db.execute(delete(Device).where(Device.id.in_(gone)))
        await db.commit()
        return settled


class PushWorker:
    """Runs `deliver_pending` on every nudge and every `every` seconds."""

    def __init__(self, every: float = 30) -> None:
        self._every = every
        self._nudge = asyncio.Event()
        self._task: asyncio.Task | None = None

    def nudge(self) -> None:
        self._nudge.set()

    def start(self) -> None:
        if self._task is None and settings.push_provider != "off":
            # Made here, not in __init__: an Event belongs to the loop that
            # first waits on it, and a test runs the app on several loops.
            self._nudge = asyncio.Event()
            self._task = asyncio.get_running_loop().create_task(self._run())

    async def stop(self) -> None:
        if self._task is not None:
            self._task.cancel()
            with contextlib.suppress(asyncio.CancelledError):
                await self._task
            self._task = None

    async def _run(self) -> None:
        while True:
            with contextlib.suppress(TimeoutError):
                await asyncio.wait_for(self._nudge.wait(), self._every)
            self._nudge.clear()
            try:
                # Drain: a burst (a broadcast to every worker) is many batches.
                while await deliver_pending() >= 100:
                    pass
            except asyncio.CancelledError:
                raise
            except Exception:  # noqa: BLE001 - one bad round must not stop pushes
                log.exception("push round failed")


worker = PushWorker()
