import pytest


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
