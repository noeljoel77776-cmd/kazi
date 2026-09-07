# KAZI API

FastAPI backend for the KAZI marketplace. Serves the Next.js web app and the Flutter
mobile app from one contract.

## Setup

```bash
python3 -m venv .venv
.venv/bin/pip install -e .
cp .env.example .env
.venv/bin/alembic upgrade head
.venv/bin/python -m scripts.seed
.venv/bin/python -m uvicorn app.main:app --port 4000 --reload
```

Docs at `/docs`, health at `/health`.

## Configuration

| Variable | Purpose |
|---|---|
| `DATABASE_URL` | Postgres DSN (`postgresql+asyncpg://…`) |
| `JWT_SECRET` | Signs access tokens — must be set in production |
| `ACCESS_TOKEN_MINUTES` / `REFRESH_TOKEN_DAYS` | Token lifetimes |
| `CORS_ORIGINS` | Comma-separated allowed origins |
| `ENVIRONMENT` | `development` returns the OTP in the response; `production` never does |
| `ANTHROPIC_API_KEY` | Enables the model-backed AI layer; without it the local classifiers are used |

## Auth

Phone plus a 4-digit SMS code. Verifying issues a short-lived access token and a
rotating refresh token — presenting a refresh token revokes it and returns a new pair.
Only hashes of OTP codes and refresh tokens are stored.

## Roles

`customer`, `worker`, `agent`, `admin`, enforced by `RequireRoles` on each route.
Agents own trust and safety; only an admin can grant roles or change platform settings.

## Job state machine

Transitions are declared in `app/models/enums.py` and enforced in the jobs router, so a
job can never skip from `requested` to `paid`. Every transition writes a `JobEvent`.

## Payments

`app/services/payments/base.py` defines the provider protocol: authorize, capture,
refund, payout. `sandbox.py` implements it for development — it moves no real money and
must never be registered in production. Funds are held until the customer confirms the
job, then captured; the worker's share is recorded as a `Settlement`.

## AI

`app/services/ai.py`. Two entry points — `classify_job` and `moderate_review` — both
structured-output calls to Claude with a deterministic keyword fallback. The fallback
runs whenever the key is absent, the model declines, or the network is unavailable.
Nothing in this module decides identity, safety, payment or legal questions.

## Migrations

```bash
.venv/bin/alembic upgrade head            # apply
.venv/bin/alembic revision --autogenerate -m "what changed"
```

`alembic/env.py` reads `DATABASE_URL` from the environment and takes the target metadata
from the models, so a schema change means editing `app/models/` and autogenerating.

## Testing

```bash
.venv/bin/python -m pytest        # unit tests: matching, state machine, AI fallback, RBAC, fees
./scripts/e2e.sh                  # end-to-end against a running server
```
