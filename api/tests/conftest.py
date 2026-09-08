import pytest


@pytest.fixture
def anyio_backend() -> str:
    return "asyncio"


@pytest.fixture(autouse=True)
async def _dispose_engine():
    """
    Returns the connection pool after every async test.

    The engine is module-level and its pooled connections bind to whichever
    event loop created them; anyio gives each test a fresh loop, so a
    connection carried over from the previous test fails with "Event loop is
    closed". Disposing keeps each test on its own loop's connections.
    """
    yield
    from app.db.session import engine

    await engine.dispose()
