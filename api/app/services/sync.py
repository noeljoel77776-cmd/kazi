"""
One person, many screens: a change made on one stays in step on the others.

Someone signed in on an Android phone, an iPhone and the website edits their
skills on the phone — the iPhone and the website should show the new skills
now, not when they are next reopened. Every successful change a signed-in
person makes is followed by a "sync" event to all of that person's open apps,
naming the area that changed; each app re-reads just that area.

Done once here, for every endpoint, rather than remembered in each one. Like
every live event it is a signal, not data: the apps re-read through the
normal API.
"""

from __future__ import annotations

import logging
import re

from starlette.types import ASGIApp, Message, Receive, Scope, Send

from app.core.security import decode_token
from app.db.session import SessionLocal
from app.services import realtime

log = logging.getLogger(__name__)

PREFIX = "/api/v1"

# Too frequent or changes nothing anyone else is showing.
_QUIET = re.compile(
    r"^/(workers/me/location|jobs/[^/]+/typing|jobs/assist|auth/(refresh|logout|phone/.*)|me/devices.*|live.*)$"
)
_JOB = re.compile(r"^/jobs/([^/]+)")

_AREAS: list[tuple[re.Pattern, str]] = [
    (re.compile(r"^/me/billing"), "billing"),
    (re.compile(r"^/me/payment-methods"), "payment_methods"),
    (re.compile(r"^/me/addresses"), "addresses"),
    (re.compile(r"^/me/notifications"), "notifications"),
    (re.compile(r"^/workers/me"), "worker"),
    (re.compile(r"^/(jobs|team-requests|complaints)"), "jobs"),
    (re.compile(r"^/(me|media|auth)"), "profile"),
]


def area_of(path: str) -> str | None:
    """The area a change at `path` (after /api/v1) touched; None for one not worth telling."""
    if _QUIET.match(path) or path.startswith(("/admin", "/agent")):
        return None
    for pattern, area in _AREAS:
        if pattern.match(path):
            return area
    return "all"


class SyncMiddleware:
    """After a signed-in person's successful change, tell all their open apps."""

    def __init__(self, app: ASGIApp) -> None:
        self.app = app

    async def __call__(self, scope: Scope, receive: Receive, send: Send) -> None:
        if scope["type"] != "http" or scope["method"] in ("GET", "HEAD", "OPTIONS"):
            await self.app(scope, receive, send)
            return
        path: str = scope["path"]
        if not path.startswith(PREFIX):
            await self.app(scope, receive, send)
            return
        status_code = 0

        async def wrapped(message: Message) -> None:
            nonlocal status_code
            if message["type"] == "http.response.start":
                status_code = message["status"]
            await send(message)

        await self.app(scope, receive, wrapped)
        if 200 <= status_code < 300:
            await self._announce(scope, path[len(PREFIX):])

    async def _announce(self, scope: Scope, path: str) -> None:
        area = area_of(path)
        if area is None:
            return
        auth = dict(scope.get("headers") or []).get(b"authorization", b"").decode()
        if not auth.lower().startswith("bearer "):
            return
        try:
            user_id = decode_token(auth[7:], "access")["sub"]
        except Exception:
            return
        data = {"area": area}
        job = _JOB.match(path)
        if job and area == "jobs" and job.group(1) not in ("open", "mine", "history"):
            data["job_id"] = job.group(1)
        try:
            async with SessionLocal() as db:
                await realtime.publish(db, [user_id], "sync", **data)
                await db.commit()
        except Exception:
            log.exception("sync event not sent")
