"""
A bid job is carried to nearby workers rather than left on a board.

The decision rules are what matter here: who gets invited, who is skipped, and
that polling the customer's search view cannot spam the same worker.
"""

from types import SimpleNamespace

import pytest

from app.models.enums import JobStatus
from app.services import dispatch

from test_matching import SERVICE_ID, make_job, make_worker


def worker(user_id: str, *, lat: float = -6.772, lng: float = 39.265, **kw):
    w = make_worker(id=f"wp_{user_id}", lat=lat, lng=lng, **kw)
    w.user_id = user_id
    return w


def make_bid_job(*, customer_id: str = "cust_1", status=JobStatus.BIDDING):
    job = make_job()
    job.id = "job_1"
    job.status = status
    job.customer_id = customer_id
    job.task = "Garden clearing"
    job.service = SimpleNamespace(name_en="Gardening", name_sw="Bustani", base_price=15000)
    return job


class FakeDb:
    """Records the notification rows the broadcast would write."""

    def __init__(self) -> None:
        self.added: list[object] = []

    def add(self, row: object) -> None:
        self.added.append(row)

    async def get(self, model, key):
        # Recipients' language is looked up for Swahili notifications; these
        # fakes have none, so everyone gets the English.
        return None

    async def execute(self, statement, params=None):
        # The live-update signal (pg_notify) sent with each notification.
        return None


def recipients(db: FakeDb) -> set[str]:
    return {row.user_id for row in db.added}


@pytest.fixture
def patched(monkeypatch):
    """Swaps out the two database reads so the decision logic can be tested."""

    def install(pool: list, already: set[str]):
        async def eligible(_db, _job):
            return pool

        async def invited(_db, _job):
            return already

        monkeypatch.setattr(dispatch, "_eligible_workers", eligible)
        monkeypatch.setattr(dispatch, "invited_worker_ids", invited)

    return install


@pytest.mark.anyio
async def test_invites_nearby_workers_who_can_do_the_job(patched):
    pool = [worker("u1"), worker("u2"), worker("u3", skills=("svc_plumbing",))]
    patched(pool, set())
    db = FakeDb()

    invited = await dispatch.broadcast_bid_request(db, make_bid_job())

    # u3 lacks the skill, so the matching engine never ranks them.
    assert invited == 2
    assert recipients(db) == {"u1", "u2"}


@pytest.mark.anyio
async def test_a_worker_already_invited_is_not_notified_again(patched):
    patched([worker("u1"), worker("u2")], {"u1"})
    db = FakeDb()

    invited = await dispatch.broadcast_bid_request(db, make_bid_job())

    # The customer's search view polls every few seconds; re-inviting on each
    # poll would turn one job into a stream of notifications.
    assert invited == 1
    assert recipients(db) == {"u2"}


@pytest.mark.anyio
async def test_the_customer_is_never_invited_to_their_own_job(patched):
    patched([worker("cust_1"), worker("u2")], set())
    db = FakeDb()

    invited = await dispatch.broadcast_bid_request(db, make_bid_job(customer_id="cust_1"))

    assert invited == 1
    assert recipients(db) == {"u2"}


@pytest.mark.anyio
async def test_nothing_is_sent_for_a_job_that_is_not_taking_bids(patched):
    patched([worker("u1")], set())
    db = FakeDb()

    invited = await dispatch.broadcast_bid_request(
        db, make_bid_job(status=JobStatus.IN_PROGRESS)
    )

    assert invited == 0
    assert db.added == []


@pytest.mark.anyio
async def test_the_invitation_carries_a_price_the_worker_can_act_on(patched):
    patched([worker("u1", price=18000)], set())
    db = FakeDb()

    await dispatch.broadcast_bid_request(db, make_bid_job())

    data = db.added[0].data
    assert data["kind"] == dispatch.BID_INVITE_KIND
    assert data["job_id"] == "job_1"
    assert data["suggested_price"] == 18000
    assert data["distance_km"] >= 0


@pytest.mark.anyio
async def test_one_job_does_not_reach_the_whole_city(patched):
    patched([worker(f"u{n}") for n in range(dispatch.BID_INVITE_LIMIT + 8)], set())
    db = FakeDb()

    invited = await dispatch.broadcast_bid_request(db, make_bid_job())

    assert invited == dispatch.BID_INVITE_LIMIT


def test_the_service_id_matches_the_matching_fixture():
    # Guards the import above: these tests only rank if the job and the workers
    # agree on the service.
    assert make_bid_job().service_id == SERVICE_ID
