"""
Tests run against their own database, never the development one.

They create accounts, post jobs and cancel them; pointed at the dev database
that filled the admin console with "Rehema Mushi" workers and a 91% cancellation
rate. The environment is set here, before anything imports `app`, because the
settings object is built once at import. `KAZI_TEST_DATABASE_URL` overrides the
default, e.g. for CI.
"""

import os
import subprocess
import sys
import tempfile
from pathlib import Path

TEST_DATABASE_URL = os.environ.get(
    "KAZI_TEST_DATABASE_URL", "postgresql+asyncpg://kazi:kazi@localhost:5432/kazi_test"
)
os.environ["DATABASE_URL"] = TEST_DATABASE_URL
os.environ["MEDIA_ROOT"] = tempfile.mkdtemp(prefix="kazi-test-media-")

API_ROOT = Path(__file__).resolve().parent.parent

import pytest  # noqa: E402


def pytest_sessionstart(session: pytest.Session) -> None:
    """Create the test database if it is missing, migrate it and seed it."""
    import asyncio

    import asyncpg

    url = TEST_DATABASE_URL.replace("postgresql+asyncpg://", "postgresql://")
    base, name = url.rsplit("/", 1)
    if "test" not in name:
        raise pytest.UsageError(f"Refusing to run tests against {name!r}: not a test database")

    async def ensure() -> None:
        conn = await asyncpg.connect(f"{base}/postgres")
        try:
            if not await conn.fetchval("select 1 from pg_database where datname = $1", name):
                await conn.execute(f'create database "{name}"')
        finally:
            await conn.close()

    asyncio.run(ensure())
    env = {**os.environ, "PYTHONPATH": str(API_ROOT)}
    for cmd in (
        [sys.executable, "-m", "alembic", "upgrade", "head"],
        [sys.executable, "-c", "import asyncio; from scripts.seed import seed; asyncio.run(seed())"],
    ):
        done = subprocess.run(cmd, cwd=API_ROOT, env=env, capture_output=True, text=True)
        if done.returncode:
            raise pytest.UsageError(f"Test database setup failed: {' '.join(cmd)}\n{done.stderr[-2000:]}")


@pytest.fixture
def anyio_backend() -> str:
    return "asyncio"


@pytest.fixture(autouse=True)
async def _fresh_engine():
    """
    Gives every async test its own connection pool.

    The engine is module-level and its pooled connections bind to the event
    loop that created them; anyio gives each test a fresh loop, so a carried-over
    connection fails with "Event loop is closed".

    Disposed at setup, not teardown. anyio finalises async fixtures on a
    different loop from the test body, so any database work in a teardown fails
    outright — which is why the tests that create accounts clean up inline, and
    `scripts/purge_test_accounts.py` exists for the runs that do not get that
    far.
    """
    from app.db.session import engine

    await engine.dispose()
    yield
