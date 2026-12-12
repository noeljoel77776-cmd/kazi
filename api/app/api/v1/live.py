"""The live-updates socket each open app connects to (see services/realtime)."""

import asyncio
import json
import time
from datetime import UTC, datetime

import jwt
from fastapi import APIRouter, WebSocket, WebSocketDisconnect, status
from sqlalchemy import select, update

from app.core.security import decode_token
from app.db.session import SessionLocal
from app.models import User, WorkerProfile
from app.models.enums import AccountStatus
from app.services.realtime import hub

router = APIRouter(tags=["live"])

#: How long a new connection has to say who it is.
_AUTH_WITHIN = 10


#: How often an open worker socket refreshes `listening_at`. Dispatch offers
#: instant jobs to workers heard from in the last 60 seconds, so this must stay
#: well inside that; the apps ping every 25 seconds.
_LISTEN_EVERY = 30


async def _worker_profile_id(user_id: str) -> str | None:
    async with SessionLocal() as db:
        return await db.scalar(select(WorkerProfile.id).where(WorkerProfile.user_id == user_id))


async def _mark_listening(profile_id: str) -> None:
    """An open app is a worker who can hear a job request: say so."""
    async with SessionLocal() as db:
        await db.execute(
            update(WorkerProfile)
            .where(WorkerProfile.id == profile_id)
            .values(listening_at=datetime.now(UTC))
        )
        await db.commit()


async def _who(token: object) -> str | None:
    if not isinstance(token, str) or not token:
        return None
    try:
        user_id = decode_token(token, "access")["sub"]
    except jwt.PyJWTError:
        return None
    async with SessionLocal() as db:
        user = await db.get(User, user_id)
        # Suspended accounts keep their socket: they must hear a reinstatement.
        if user is None or user.status is AccountStatus.DELETED:
            return None
    return user_id


@router.websocket("/live")
async def live(ws: WebSocket) -> None:
    """
    `wss://…/api/v1/live`, then the first message: `{"token": "<access token>"}`.

    The token goes in a message, not the URL: URLs end up in access logs and
    proxy logs, and an access token there is a session anyone reading them
    could use.

    After that the server only sends `{"type": ..., "data": {...}}` when
    something the person can see has changed. The client may send "ping" and
    gets "pong", for networks that drop quiet connections.
    """
    await ws.accept()
    try:
        first = await asyncio.wait_for(ws.receive_text(), _AUTH_WITHIN)
        user_id = await _who(json.loads(first).get("token"))
    except (TimeoutError, ValueError, AttributeError, WebSocketDisconnect):
        user_id = None
    if user_id is None:
        await ws.close(code=status.WS_1008_POLICY_VIOLATION)
        return

    hub.add(user_id, ws)
    # A worker's open socket is proof they are listening. Before this the
    # only proof was polling for offers — which the apps stop doing while the
    # socket is up — so a worker online on the website dropped out of
    # dispatch, and showed as merely "available", a minute after connecting.
    profile_id = await _worker_profile_id(user_id)
    marked = 0.0
    try:
        await ws.send_json({"type": "hello", "data": {}})
        if profile_id is not None:
            await _mark_listening(profile_id)
            marked = time.monotonic()
        while True:
            if await ws.receive_text() == "ping":
                await ws.send_text("pong")
                if profile_id is not None and time.monotonic() - marked >= _LISTEN_EVERY - 6:
                    await _mark_listening(profile_id)
                    marked = time.monotonic()
    except WebSocketDisconnect:
        pass
    finally:
        hub.remove(user_id, ws)
