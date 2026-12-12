# KAZI

**Find someone. Get it done.** — an on-demand labour marketplace for Tanzania, connecting
customers with verified workers for household, manual and technical jobs.

This repository holds the whole system:

| Part | Stack | Path | Runs on |
|---|---|---|---|
| **API** | FastAPI · SQLAlchemy 2 (async) · PostgreSQL · Pydantic v2 | `api/` | `:4000` |
| **Web** | Next.js 16 (App Router) · TypeScript · Tailwind v4 | `web/` | `:3100` |
| **Mobile** | Flutter 3 · Riverpod · go\_router · Dio | `mobile/` | iOS · Android |

One API serves both clients, so the customer app, the worker app, and the agent and
admin panels all share a single contract.

---

## Running it

Three terminals. Postgres must be running first.

```bash
# 0. Database (once)
brew services start postgresql@17
createdb -O kazi kazi
```

```bash
# 1. API
cd api
python3 -m venv .venv && .venv/bin/pip install -e .
cp .env.example .env
.venv/bin/alembic upgrade head             # create the schema
.venv/bin/python -m scripts.seed           # services, workers, staff accounts
.venv/bin/python -m uvicorn app.main:app --port 4000 --reload
```

```bash
# 2. Web
cd web
npm install
cp .env.example .env.local
npm run dev                                # http://localhost:3100
```

```bash
# 3. Mobile
cd mobile
flutter pub get
flutter run                                # pick an iOS or Android device
```

Interactive API docs: <http://127.0.0.1:4000/docs>

Uploads land under `api/var/media` by default (`MEDIA_ROOT`), which is git-ignored.
Swap `STORAGE_BACKEND` once an object store is in place.

### Signing in

Registration and sign-in are the same action — a phone number is the identity. Outside
production the SMS code is returned in the response (and shown in both clients), so no
SMS gateway is needed for development.

Seeded accounts:

| Role | Phone |
|---|---|
| Customer | `+255 712 345 678` |
| Worker | `+255 712 000 001` … `+255 712 000 006` |
| Agent | `+255 713 000 001` |
| Admin | `+255 713 000 002` |

### Pointing the mobile app at a backend

```bash
flutter run --dart-define=KAZI_API=https://api.kazi.co.tz/api/v1
```

Without the flag it targets `127.0.0.1:4000` on iOS and `10.0.2.2:4000` on the Android
emulator.

---

## What is implemented

**Marketplace** — service catalogue with 51 predefined tasks, worker profiles with
skills and price lists, availability and live location, job creation from a dropped GPS
pin (reverse geocoded, no address to type), a weighted matching engine, the full job
state machine, and job messaging.

**Dispatch** — an instant job is not browsed. The matching engine ranks candidates and
offers the job to the nearest suitable worker for 45 seconds; decline or time out and it
moves to the next automatically. When nobody nearby accepts, the job opens for bids
rather than failing. Offers expire on read, so the system needs no scheduler to be
correct.

**Bid negotiation** — counter-offers in both directions on both clients, capped at six
rounds, with turn-taking enforced server-side and the whole exchange kept as a thread.
Accepting settles on whatever number is currently on the table. A worker with a price
still in play sees it in an inbox on their home screen, flagged when the move is theirs:
a countered bid is not on their own job list, and on the open board it looks like any
other job nobody has answered.

**Bid requests reach workers** — a job posted for bids is not left on a board waiting to
be found. It is pushed to the nearest ten workers who actually offer that service,
ranked by the same engine instant dispatch uses, with a suggested price each one can act
on. Polling the customer's search view widens the invitation as workers come free, and a
worker already invited is never notified twice.

**The customer watches the search** — while a job is taking bids the phone shows a live
map with a radar running out from the pin, the workers found so far, and counters for how
many have been reached and how many have answered. When nobody nearby offers that
service it says so plainly rather than implying a search that cannot succeed.

**Signing in** — a phone number and a 4-digit code, or Apple or Google, or —
for staff — an email and a password. An administrator works from a desk and
should not have to wait on an SMS to a handset that may not be theirs, while a
customer keeps the code, because a password is one more thing to lose. Wrong
password and unknown address give the same answer, so the endpoint cannot be
used to discover who holds an account, and ten consecutive failures lock it for
fifteen minutes — a password is guessable in a way a one-time code is not.

Seeded staff sign in at `/signin` → *Staff sign in* with `neema@kazi.co.tz` or
`asha@kazi.co.tz`, password `kazi-admin-2026`. Development only — the
production seed must never ship a known credential.

**Choosing a side** — signing in and signing up are the same action, because a
phone number is the identity, so there is no separate sign-up form. Instead a
new account is asked once, after its first sign-in, whether it is here to hire
or to work; choosing to work leads into the worker profile rather than granting
anything. Only those two are offered. Agent and administrator are granted by an
administrator and never chosen — a role you can pick for yourself is not a
permission. The answer is stored on the account, so it survives a reinstall and
is never asked twice.

**Switching things off** — an administrator can close the website, the app, or
a single page on either, without a deploy. Two rules make that safe to hand
someone. It fails open: an unreadable setting, an unknown key or a failed
request all read as *on*, because a switch that takes the product down when its
own storage hiccups is worse than no switch. And staff always pass the gate —
closing the website is precisely the action that would otherwise strand the
only person who can reopen it, so an agent or administrator still sees the site
and the switch stays reachable.

**Administering** — the panel does what the endpoints always allowed and no
screen offered: grant and revoke roles, suspend an account with a recorded
reason and reinstate it, set the starting price of a service or take it off the
catalogue, and read the append-only record of who did what. Agents still hold
no administrator rights.

The social route verifies the provider's identity token against their published
keys (issuer, audience, expiry, signature) before trusting a word of it, then
either signs in the linked account, links to an existing one when the provider
vouches for the email, or creates a new one. An *unverified* email never links:
anyone can put an address in a token they mint. A social account has no phone
number until it needs one, so `users.phone` is nullable and the app asks at the
point someone has to be reachable.

Apple and Google each issue a different client id per platform, so
`GOOGLE_CLIENT_IDS` and `APPLE_CLIENT_IDS` take comma-separated lists. Leaving
one empty disables that provider, and the endpoint says so rather than failing
obscurely.

The buttons are on the Flutter sign-in screen, offered on the phone step only —
part-way through entering a code is the wrong moment to show another way in.
Until the client ids exist, tapping one fails with the provider's own error,
because Apple and Google will not mint a token for an app they do not know.
Two things are still owed before release: the official Apple and Google brand
marks in place of the system glyphs used here, and the platform configuration
each provider requires (the Sign in with Apple capability, and Google's
reversed client id as a URL scheme).

**Who is actually there** — a worker's card says one of four things, and only
one of them is a claim about this moment. "Active now" is shown when they are
available *and* their app has been heard from in the last few minutes; leaving
the switch on reads as "Available"; being on someone else's job says so rather
than just "busy". The same recency governs position: a fix older than twenty
minutes is discarded in favour of their registered base, because a week-old
fix would otherwise rank someone top of the list for a place they left days
ago.

**Becoming a worker** — anyone signed in can register from Account: pick the
services they can do, describe themselves, and the phone's own position becomes
the base they work from with a travel radius. Registering grants the worker role,
after which the same screen manages availability, price lines and a request to be
verified. A new worker starts off duty and is dispatched nothing until they say
they are ready.

**Photos and documents** — a customer attaches photos of the job, a worker sends
identity documents to be verified, and anyone can put a face on their account.
Two rules carry it. The bytes decide what a file is: a `Content-Type` is a
claim by whoever is uploading, and a browser asked to render a mislabelled file
sniffs it back to what it really is, so every upload is identified from its
leading bytes and anything unrecognised is refused rather than stored as
probably fine. And a fetch is authorised by a link, not by a session — an
`<img>` tag cannot send an Authorization header, so the API mints a signed,
expiring URL, exactly as an object store would, and mints it only for a viewer
who has already passed the check on the job or the profile that embeds it.

Uploading and referencing are separate: a file is uploaded on its own and comes
back as an id, which is then submitted with the job or the request that needs
it. An id is not a permission — the endpoint that receives one checks that it
names an upload this account made, and one of the right kind, so a job cannot
be posted carrying someone else's identity document as a "photo". Claiming an
id also freezes it: an uploader can bin a photo they have not used, but not one
a job already relies on. What is never claimed is litter, and
`scripts/sweep_media.py` removes it.

The storage backend is swappable behind the same interface the payment
providers use. The filesystem implementation is for development and single-host
runs; moving to S3, GCS or a Tanzanian object store means implementing the
protocol and registering it, with no change to the upload endpoint or to
anything holding a reference.

**Trust and safety** — four verification levels with an agent review queue that
shows the submitted documents rather than only naming the level being asked for,
two-way reviews across five rating categories, AI-screened review moderation, reporting a person
from either client, disputes that freeze a job, fraud risk scoring, suspensions, and an
append-only audit log. No report or score ever penalises anyone automatically — an agent
decides.

**Payments** — a provider abstraction with a sandbox implementation, platform fee,
funds held until the customer confirms, capture, worker settlement records, and
agent-initiated refunds.

**Roles** — customer, worker, agent and admin, enforced by dependency guards on every
route. Agents deliberately hold no administrator rights: they cannot grant roles or
change platform settings.

**AI layer** — KAZI Assist classifies a free-text job description (in English or
Swahili) into a category, duration and fair price range; a second classifier screens
review comments. Both degrade to deterministic local rules when the model is
unreachable, so a customer is never blocked by connectivity. Neither ever makes an
irreversible decision — a person decides every verification, suspension and refund.

**Motion** — one shared vocabulary (`KaziMotion`) rather than per-screen
animation: pushed screens rise and fade, sibling tabs cross-fade, lists arrive
staggered so their order is visible as they appear, loading blocks shimmer at
the size of the content they stand in for, cards dip under a finger, and a price
under negotiation counts to its new value so it is clear who moved. Every one of
them collapses to nothing when the phone asks for reduced motion — checked by
`test/motion_test.dart`, because an animation that ignores that setting is a
defect, not a rough edge.

## What is not built yet

- Real payment provider integrations (the sandbox provider stands in for a licensed
  mobile-money or card processor)
- Push, SMS and email delivery — notifications are written to the database and the
  in-app channel is live; the other channels queue rows for a delivery worker
- An object-storage backend. Uploads work end to end, but the only implementation
  of the storage protocol writes to the local filesystem, which is a single host's
  disk rather than somewhere durable

---

## Running in production

The API is stateless, so it scales by running more copies behind a load
balancer. `api/Dockerfile` builds an image that serves with one Uvicorn process
per core (`WEB_CONCURRENCY`, default 4) and no auto-reload.

```bash
cd api
docker build -t kazi-api .
docker run --env-file .env -p 8000:8000 kazi-api        # as many as the load needs
docker run --env-file .env kazi-api alembic upgrade head  # once per deploy
```

Settings that matter at scale (environment variables):

| Variable | Default | Meaning |
| --- | --- | --- |
| `WEB_CONCURRENCY` | 4 | Server processes per container; match the CPU count. |
| `DB_POOL_SIZE` / `DB_MAX_OVERFLOW` | 5 / 10 | Database connections per process. Containers × processes × (pool + overflow) must stay under Postgres `max_connections` (100 by default) — put **PgBouncer** in front rather than raising it. |
| `DB_POOL_TIMEOUT` | 10 | Seconds a request waits for a connection before failing fast. |

### Live updates

Each open app holds one WebSocket (`/api/v1/live`; the access token is sent as
the first message, never in the URL). The server pushes a short signal — "the
bids on job X changed", "a new notification" — the moment the change commits,
and the app re-reads just that through the normal API. Polling stays as a slow
safety net (6× the old interval, 30 s minimum) for when the socket is down.

Fan-out uses Postgres `LISTEN/NOTIFY`, so every API process hears every event:
no Redis, no sticky sessions. Behind a load balancer, allow WebSocket upgrades
on `/api/v1/live` and an idle timeout above 30 s (the apps ping every 25 s).

### Phone push

A closed app still hears "new job request", "offer accepted", "your worker
has arrived". Every alert sent with the `PUSH` channel queues a row; each API
process runs a sender (`app/services/push.py`) that wakes on commit, claims
rows with `SKIP LOCKED` (so each push goes out once however many processes
run), sends to every phone the person registered and forgets tokens Firebase
reports dead. Pushes older than `PUSH_MAX_AGE_MINUTES` (10) are dropped. The
apps register with `POST /me/devices` after sign-in and unregister on sign-out.
Without credentials the sender only logs (`PUSH_PROVIDER=console`).

To turn it on (one Firebase project covers both phones):

1. Create a Firebase project; add an Android app (`com.kazi.kazi_mobile`) and
   an iOS app (the Runner bundle id).
2. iPhone: in the Apple developer account make an APNs auth key (.p8) and
   upload it under Firebase → Project settings → Cloud Messaging. In Xcode,
   Runner → Signing & Capabilities → add **Push Notifications** (needs a paid
   Apple developer team).
3. API: Firebase → Project settings → Service accounts → generate a private
   key, keep the JSON outside the repo, and set
   `PUSH_PROVIDER=fcm FCM_CREDENTIALS_FILE=/path/to/key.json`.
4. Mobile: copy the project id, sender id, web API key and both app ids into
   `mobile/dart_defines.json` (keys listed in `dart_defines.example.json`).
   No `google-services.json` or `GoogleService-Info.plist` is needed.

### Measured capacity

`api/scripts/loadtest.py` simulates open apps exactly as the mobile app
behaves. On a development laptop, one 4-process server:

| Apps open at once | Mode | Requests/s | Median | p95 | Errors |
| --- | --- | --- | --- | --- | --- |
| 500 | polling only | 335 | 12 ms | 34 ms | 0 |
| 1,000 | polling only | ~310 (saturated) | 1.9 s | 7.3 s | some |
| 2,000 | live updates | 167 | 11 ms | 27 ms | 0 |
| 4,000 | live updates | 336 | 13 ms | 76 ms | 0 |

So live updates carry about **8× the open apps per server**. For planning:
250,000 daily users with 10–15% online at the busiest hour is some 25–35k open
apps — on the order of ten such servers, plus a managed Postgres with PgBouncer
and a read replica. Before launch also: Redis for shared caches and rate limits,
object storage + CDN for photos, a paid geocoder (the public Nominatim server
allows about one request a second), and real SMS / mobile-money providers.

```bash
cd api
export $(.venv/bin/python -m scripts.loadtest --print-tokens)
ulimit -n 10240   # macOS default is too low for thousands of sockets
for i in 1 2 3 4; do .venv/bin/python -m scripts.loadtest --sessions 1000 --no-writes --live & done; wait
```

---

## Layout

```
api/
  app/
    core/        config, security, RBAC dependencies
    db/          engine and session
    models/      SQLAlchemy models + the job state machine
    schemas/     the public API contract
    api/v1/      routers: auth, me, services, workers, jobs, media,
                 payments, reviews, trust, agent, admin
    services/    matching engine, AI layer, payment providers,
                 storage backends, media rules, notifications,
                 fraud scoring, audit
  alembic/       migrations
  scripts/       seed.py, reset_demo.py, e2e.sh, dispatch_e2e.sh,
                 negotiation_e2e.sh,
                 bid_search_e2e.sh, worker_signup_e2e.sh,
                 negotiation_pending.sh
  tests/         pytest suite
web/
  src/app/       routes: /, /signin, /jobs, /jobs/new, /jobs/[id],
                 /workers, /workers/[id], /account, /agent, /admin
  src/lib/       API client, session, types, i18n
mobile/
  lib/src/
    core/        theme (design tokens), formatting, EN/SW copy
    data/        API client and models
    state/       Riverpod providers
    features/    auth, home, jobs, workers, account
```

## Verifying the web app

```bash
cd web
npm run typecheck
npm run test:e2e                  # 23 Playwright specs in real Chromium
```

Playwright drives the **built** app (`next build && next start`), not `next dev`:
testing the artifact that ships is the better default, and every UI bug found in
this project so far was a CSS cascade failure — an unlayered `a` and `button`
reset outranking every Tailwind utility — which only appears with the stylesheet
compiled and the cascade applied. Several specs assert computed styles and
contrast ratios for that reason, so the class of bug that silently stripped
every chip's background cannot come back unnoticed.

Note for local work: reach the dev server at `http://localhost:3100`, not
`http://127.0.0.1:3100`. On the loopback IP the Turbopack HMR websocket fails to
connect (`ERR_INVALID_HTTP_RESPONSE`), and its client gates hydration on that
socket — so the page renders its server HTML and never comes alive, with no error
beyond the socket retries. On `localhost` it connects and the app behaves.

The API allows both origins anyway, because they are the same host but distinct
to CORS, and mixing them silently signs the browser out.

## Verifying the backend

```bash
cd api
.venv/bin/python -m pytest        # 140 tests
./scripts/e2e.sh                  # customer journey, payment, moderation, RBAC
./scripts/dispatch_e2e.sh         # instant dispatch: offer, decline, next worker
./scripts/negotiation_e2e.sh      # counter-offers and settling on the agreed price
./scripts/bid_search_e2e.sh       # a bid job reaching nearby workers, idempotently
./scripts/worker_signup_e2e.sh    # a stranger becomes a worker and gets ranked
./scripts/negotiation_pending.sh  # fixture: a job left awaiting the worker's reply
```

Each script resets the demo marketplace first (`scripts/reset_demo.py`), so they are
repeatable and order-independent.

The tests cover the matching engine's ranking rules, the job state machine, the AI
layer's offline fallback, phone normalisation and role gating, fee arithmetic, and
the upload rules — that a file's type comes from its bytes rather than its header,
that a media link expires and cannot be pointed at a second file, and that an id
from one account is unusable by another. The
end-to-end script

Walks a customer and two workers through sign-in, Assist, posting, matching, bidding,
acceptance, the status machine, payment, review moderation and the admin dashboard,
asserts that a customer cannot reach the admin panel.

## Design

The visual language — colours, type scale, spacing, 44px minimum touch targets — comes
from the KAZI design canvas and is defined once per client: CSS custom properties in
`web/src/app/globals.css`, and a `ThemeExtension` in `mobile/lib/src/core/theme.dart`.
Both clients ship English and Swahili, light and dark.
