"""
Who counts as a party to a job.

A bidding job has no assigned worker yet, so the plain participant check let a
worker answer a counter-offer through the API while refusing to show it to
them. These pin the rule that fixed it, and the privacy limit that goes with
it: being a party to your own negotiation is not access to everyone else's.
"""

from types import SimpleNamespace

import pytest
from fastapi import HTTPException

from app.api.v1.jobs import _assert_participant, _open_bid_of
from app.models.enums import BidStatus, Role


def user(uid: str, *roles: Role):
    return SimpleNamespace(id=uid, has_role=lambda r: r in roles)


def bid(worker_user_id: str, status: BidStatus = BidStatus.SUBMITTED):
    return SimpleNamespace(worker_user_id=worker_user_id, status=status)


def job(*, customer_id: str = "cust", worker_user_id: str | None = None, bids=()):
    return SimpleNamespace(
        customer_id=customer_id,
        worker=None if worker_user_id is None else SimpleNamespace(user_id=worker_user_id),
        bids=list(bids),
    )


def test_the_customer_is_a_participant():
    _assert_participant(job(), user("cust"))


def test_the_assigned_worker_is_a_participant():
    _assert_participant(job(worker_user_id="w1"), user("w1"))


def test_an_agent_is_a_participant():
    _assert_participant(job(), user("someone", Role.AGENT))


def test_a_stranger_is_refused():
    with pytest.raises(HTTPException) as caught:
        _assert_participant(job(), user("nobody"))
    assert caught.value.status_code == 403


def test_a_bidder_is_refused_by_default():
    # Actions such as changing status or cancelling stay closed to bidders.
    with pytest.raises(HTTPException):
        _assert_participant(job(bids=[bid("w1")]), user("w1"))


def test_a_bidder_may_read_when_the_endpoint_allows_it():
    _assert_participant(job(bids=[bid("w1")]), user("w1"), allow_bidder=True)


def test_a_worker_without_a_bid_is_still_refused():
    with pytest.raises(HTTPException):
        _assert_participant(job(bids=[bid("w1")]), user("w2"), allow_bidder=True)


@pytest.mark.parametrize("status", [BidStatus.SUBMITTED, BidStatus.COUNTERED, BidStatus.REVISED])
def test_every_open_bid_state_counts_as_a_live_negotiation(status):
    # A countered bid is the case that matters: it is the customer's move that
    # the worker has to be able to see.
    assert _open_bid_of(job(bids=[bid("w1", status)]), user("w1")) is not None


@pytest.mark.parametrize(
    "status",
    [BidStatus.REJECTED, BidStatus.WITHDRAWN, BidStatus.ACCEPTED],
)
def test_a_closed_bid_does_not_keep_granting_access(status):
    assert _open_bid_of(job(bids=[bid("w1", status)]), user("w1")) is None
    with pytest.raises(HTTPException):
        _assert_participant(job(bids=[bid("w1", status)]), user("w1"), allow_bidder=True)


def test_one_bidder_is_not_a_party_to_anothers_bid():
    board = job(bids=[bid("w1"), bid("w2")])
    assert _open_bid_of(board, user("w1")).worker_user_id == "w1"
    assert _open_bid_of(board, user("w2")).worker_user_id == "w2"
