"""
Live updates: tell open apps the moment something they show has changed.

The apps used to learn about a new bid, an accepted offer or a message by
asking every few seconds — most of the API's traffic, nearly all of it
answered "nothing new". Now each open app holds one WebSocket and the server
says *what* changed ("the bids on job X"); the app then fetches just that.
Polling stays as a slow safety net.

Fan-out goes through Postgres LISTEN/NOTIFY, so every API process — however
many are running — hears every event without adding Redis. An event is sent
with `pg_notify` inside the request's transaction, which Postgres delivers
only on commit: a request that fails never announces a change that did not
happen.

Events are signals, not data: `{"type": "bids", "data": {"job_id": ...}}`.
The client re-reads through the normal API, which applies every permission
check, so nothing private can leak through the socket.
"""

from __future__ import annotations

import asyncio
import contextlib
import json
import logging
from collections import defaultdict

import asyncpg
from fastapi import WebSocket
from sqlalchemy import text
from sqlalchemy.ext.asyncio import AsyncSession

from app.core.config import settings

log = logging.getLogger(__name__)

CHANNEL = "kazi_events"
#: Postgres caps a NOTIFY payload at 8000 bytes; events are far smaller.
_MAX_PAYLOAD = 7000


async def publish(db: AsyncSession, user_ids, type_: str, *, wake: str | None = None, **data) -> None:
    """
    Queue an event for these people, delivered when `db` commits.

    Call it anywhere a request changes something another person is looking
    at; if the request rolls back, nobody hears about it. `wake` names a
    background worker in every process to nudge on commit (see `Hub.on_wake`)
    — the phone-push sender uses it — and is never sent to the apps.
    """
    people = sorted({u for u in user_ids if u})
    if not people and wake is None:
        return
    event = {"u": people, "t": type_, "d": data}
    if wake is not None:
        event["w"] = wake
    payload = json.dumps(event, separators=(",", ":"), default=str)
    if len(payload) > _MAX_PAYLOAD:
        log.warning("realtime event too large, dropped: type=%s", type_)
        return
    await db.execute(text("SELECT pg_notify(:channel, :payload)"), {"channel": CHANNEL, "payload": payload})


class Hub:
    """This process's open sockets, by user, and its one Postgres listener."""

    def __init__(self) -> None:
        self._sockets: dict[str, set[WebSocket]] = defaultdict(set)
        self._task: asyncio.Task | None = None
        self._listening = asyncio.Event()
        self._wake: dict[str, list] = defaultdict(list)

    # ------------------------------------------------------------ sockets

    def add(self, user_id: str, ws: WebSocket) -> None:
        self._sockets[user_id].add(ws)

    def remove(self, user_id: str, ws: WebSocket) -> None:
        sockets = self._sockets.get(user_id)
        if sockets is not None:
            sockets.discard(ws)
            if not sockets:
                del self._sockets[user_id]

    @property
    def connections(self) -> int:
        return sum(len(s) for s in self._sockets.values())

    async def _send(self, ws: WebSocket, message: str) -> None:
        # A socket that went away mid-send is cleaned up by its own handler.
        with contextlib.suppress(Exception):
            await ws.send_text(message)

    def on_wake(self, name: str, callback) -> None:
        """Call `callback()` whenever a committed event carries `wake=name`."""
        self._wake[name].append(callback)

    def _deliver(self, payload: str) -> None:
        try:
            event = json.loads(payload)
        except ValueError:
            return
        for callback in self._wake.get(event.get("w"), ()):
            callback()
        if not event.get("u"):
            return
        message = json.dumps({"type": event.get("t"), "data": event.get("d") or {}})
        for user_id in event.get("u") or []:
            for ws in list(self._sockets.get(user_id, ())):
                asyncio.get_running_loop().create_task(self._send(ws, message))

    # ------------------------------------------------------------ listener

    def start(self) -> None:
        if self._task is None:
            # Made here, on the loop that runs the listener, not at import.
            self._listening = asyncio.Event()
            self._task = asyncio.get_running_loop().create_task(self._listen())

    async def stop(self) -> None:
        if self._task is not None:
            self._task.cancel()
            with contextlib.suppress(asyncio.CancelledError):
                await self._task
            self._task = None
            self._listening.clear()

    async def wait_ready(self, timeout: float = 5) -> bool:
        """For tests: true once the listener is subscribed."""
        try:
            await asyncio.wait_for(self._listening.wait(), timeout)
            return True
        except TimeoutError:
            return False

    async def _listen(self) -> None:
        dsn = settings.database_url.replace("postgresql+asyncpg://", "postgresql://", 1)
        delay = 1.0
        while True:
            conn = None
            try:
                conn = await asyncpg.connect(dsn)
                await conn.add_listener(CHANNEL, lambda _c, _pid, _ch, payload: self._deliver(payload))
                self._listening.set()
                delay = 1.0
                log.info("realtime listener up")
                # Wake up now and then to notice a dead connection.
                while not conn.is_closed():
                    await asyncio.sleep(15)
                    await conn.execute("SELECT 1")
            except asyncio.CancelledError:
                raise
            except Exception as exc:  # noqa: BLE001 - keep listening whatever happens
                log.warning("realtime listener lost (%s); retrying in %.0fs", exc, delay)
            finally:
                self._listening.clear()
                if conn is not None and not conn.is_closed():
                    with contextlib.suppress(Exception):
                        await conn.close()
            await asyncio.sleep(delay)
            delay = min(delay * 2, 30)


hub = Hub()
