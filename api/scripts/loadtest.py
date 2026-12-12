"""
Load test: many open apps polling the API the way the mobile app does.

Each simulated session signs in as a seeded account and repeats what an open
app does on its own — a worker checks offers, bids, messages and the bell and
reports its position; a customer watches a job's bids and browses workers.
Read-mostly by design: nothing here posts jobs or widens a bid search, so it
can run against a development database without leaving a mess.

    .venv/bin/python -m scripts.loadtest --base http://127.0.0.1:4100/api/v1 \\
        --sessions 500 --seconds 60

One Python process tops out around 300 requests a second. For more, sign in
once and run several in parallel:

    export $(.venv/bin/python -m scripts.loadtest --print-tokens)
    for i in 1 2 3 4; do .venv/bin/python -m scripts.loadtest --sessions 250 & done; wait

Prints throughput, error rate and latency percentiles per endpoint.
"""

from __future__ import annotations

import argparse
import asyncio
import json
import os
import random
import statistics
import time
from collections import defaultdict

import httpx
import websockets

WORKER_PHONE = "+255712000001"
CUSTOMER_PHONE = "+255712345678"

#: (method, path, seconds between calls) — the mobile app's own intervals.
WORKER_LOOP = [
    ("GET", "/jobs/offers/mine", 5),
    ("GET", "/jobs/bids/mine", 4),
    ("GET", "/me/conversations", 5),
    ("GET", "/me/notifications/unread", 20),
    ("PATCH", "/workers/me/location", 15),
]
CUSTOMER_LOOP = [
    ("GET", "/jobs?role=customer&active=true", 10),
    ("GET", "/me/conversations", 5),
    ("GET", "/me/notifications/unread", 20),
    ("GET", "/workers?lat=-6.7712&lng=39.2655&sort=nearest&limit=50", 15),
]


async def token(client: httpx.AsyncClient, phone: str) -> str:
    start = (await client.post("/auth/phone/start", json={"phone": phone})).json()
    verified = await client.post(
        "/auth/phone/verify", json={"phone": phone, "code": start["dev_code"]}
    )
    verified.raise_for_status()
    return verified.json()["access_token"]


class Stats:
    def __init__(self) -> None:
        self.latency: dict[str, list[float]] = defaultdict(list)
        self.errors: dict[str, int] = defaultdict(int)
        self.codes: dict[int, int] = defaultdict(int)

    def add(self, name: str, seconds: float, status: int) -> None:
        self.latency[name].append(seconds * 1000)
        self.codes[status] += 1
        if status >= 400 or status == 0:
            self.errors[name] += 1


async def hold_socket(ws_url: str, auth: str, stats: Stats, stop_at: float) -> None:
    """An open app's live connection: sign in, then sit and listen."""
    # Apps open over time, not all in one instant.
    await asyncio.sleep(random.uniform(0, 20))
    began = time.monotonic()
    try:
        async with websockets.connect(ws_url, open_timeout=30) as ws:
            await ws.send(json.dumps({"token": auth}))
            await asyncio.wait_for(ws.recv(), 30)  # hello
            stats.add("socket connect", time.monotonic() - began, 101)
            while time.monotonic() < stop_at:
                try:
                    await asyncio.wait_for(ws.recv(), max(0.1, stop_at - time.monotonic()))
                except TimeoutError:
                    break
    except Exception:  # noqa: BLE001 - counted, not raised
        stats.add("socket connect", time.monotonic() - began, 0)


def slowed(loop: list[tuple[str, str, int]]) -> list[tuple[str, str, int]]:
    """The apps' polling while the socket is up: 6x the interval, 30-120 s."""
    return [(m, p, min(120, max(30, every * 6))) for m, p, every in loop]


async def session(
    client: httpx.AsyncClient,
    loop: list[tuple[str, str, int]],
    auth: str,
    stats: Stats,
    stop_at: float,
    extra_paths: list[str],
    live: bool = False,
) -> None:
    headers = {"authorization": f"Bearer {auth}"}
    plan = [*loop, *[("GET", p, 3) for p in extra_paths]]
    if live:
        plan = slowed(plan)
    # Spread the first calls out, as real apps open at different moments.
    next_due = {i: time.monotonic() + random.uniform(0, every) for i, (_, _, every) in enumerate(plan)}
    while time.monotonic() < stop_at:
        i, due = min(next_due.items(), key=lambda kv: kv[1])
        await asyncio.sleep(max(0.0, due - time.monotonic()))
        if time.monotonic() >= stop_at:
            return
        method, path, every = plan[i]
        name = path.split("?")[0]
        began = time.monotonic()
        try:
            if method == "PATCH":
                res = await client.patch(
                    path,
                    headers=headers,
                    json={"lat": -6.7712 + random.uniform(-0.01, 0.01), "lng": 39.2655 + random.uniform(-0.01, 0.01)},
                )
            else:
                res = await client.get(path, headers=headers)
            stats.add(name, time.monotonic() - began, res.status_code)
        except httpx.HTTPError:
            stats.add(name, time.monotonic() - began, 0)
        next_due[i] = time.monotonic() + every


def pct(values: list[float], p: float) -> float:
    if not values:
        return 0.0
    ordered = sorted(values)
    return ordered[min(len(ordered) - 1, int(len(ordered) * p))]


async def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--base", default="http://127.0.0.1:4100/api/v1")
    ap.add_argument("--sessions", type=int, default=200)
    ap.add_argument("--seconds", type=int, default=60)
    ap.add_argument("--worker-share", type=float, default=0.4)
    ap.add_argument("--live", action="store_true", help="apps hold a live socket and poll only as a slow safety net")
    ap.add_argument("--no-writes", action="store_true", help="skip location updates (all sessions share one account, so they would queue on one row)")
    ap.add_argument("--print-tokens", action="store_true", help="sign in once and print env for parallel runs")
    args = ap.parse_args()

    limits = httpx.Limits(max_connections=1000, max_keepalive_connections=1000)
    async with httpx.AsyncClient(base_url=args.base, timeout=30, limits=limits) as client:
        # Several generators at once must share tokens: each new sign-in code
        # replaces the last, so parallel sign-ins would fail each other.
        worker_token = os.environ.get("KAZI_WORKER_TOKEN") or await token(client, WORKER_PHONE)
        customer_token = os.environ.get("KAZI_CUSTOMER_TOKEN") or await token(client, CUSTOMER_PHONE)
        if args.print_tokens:
            print(f"KAZI_WORKER_TOKEN={worker_token} KAZI_CUSTOMER_TOKEN={customer_token}")
            return
        jobs = (
            await client.get(
                "/jobs?role=customer&active=true",
                headers={"authorization": f"Bearer {customer_token}"},
            )
        ).json()
        watch = [f"/jobs/{j['id']}/bids" for j in jobs if j.get("status") == "bidding"][:1]

        stats = Stats()
        stop_at = time.monotonic() + args.seconds
        workers = int(args.sessions * args.worker_share)
        worker_loop = [x for x in WORKER_LOOP if not (args.no_writes and x[0] == "PATCH")]
        tasks = [
            session(client, worker_loop, worker_token, stats, stop_at, [], args.live)
            for _ in range(workers)
        ] + [
            session(client, CUSTOMER_LOOP, customer_token, stats, stop_at, watch, args.live)
            for _ in range(args.sessions - workers)
        ]
        if args.live:
            ws_url = args.base.replace("http", "ws", 1) + "/live"
            tasks += [
                hold_socket(ws_url, worker_token if i < workers else customer_token, stats, stop_at)
                for i in range(args.sessions)
            ]
        began = time.monotonic()
        await asyncio.gather(*tasks)
        elapsed = time.monotonic() - began

    total = sum(len(v) for v in stats.latency.values())
    errors = sum(stats.errors.values())
    every = [x for v in stats.latency.values() for x in v]
    print(f"\n{args.sessions} sessions for {elapsed:.0f}s — {total} requests, {total / elapsed:.0f} req/s")
    print(f"errors {errors} ({100 * errors / max(total, 1):.1f}%)  codes {dict(stats.codes)}")
    print(f"latency ms: p50 {pct(every, .5):.0f}  p95 {pct(every, .95):.0f}  p99 {pct(every, .99):.0f}  max {max(every, default=0):.0f}\n")
    print(f"{'endpoint':40} {'n':>6} {'err':>5} {'p50':>6} {'p95':>6} {'mean':>6}")
    for name, values in sorted(stats.latency.items(), key=lambda kv: -pct(kv[1], .95)):
        print(
            f"{name:40} {len(values):6d} {stats.errors[name]:5d} {pct(values, .5):6.0f} "
            f"{pct(values, .95):6.0f} {statistics.fmean(values):6.0f}"
        )


if __name__ == "__main__":
    asyncio.run(main())
