"""
What a customer is told about a worker right now.

`availability` is a switch someone flipped, possibly days ago and possibly just
before closing the app, so on its own it cannot mean "here now". These pin the
two things recency has to change: what the label says, and — more importantly —
which position the matching engine ranks on.
"""

from datetime import UTC, datetime, timedelta

import pytest

from app.models import WorkerProfile
from app.models.enums import WorkerAvailability


def worker(*, availability=WorkerAvailability.AVAILABLE, seen_minutes_ago=None):
    w = WorkerProfile(
        user_id="u1",
        headline="Gardener",
        base_lat=-6.80,
        base_lng=39.30,
        service_radius_km=10,
    )
    w.availability = availability
    if seen_minutes_ago is not None:
        w.current_lat = -6.77
        w.current_lng = 39.26
        w.location_updated_at = datetime.now(UTC) - timedelta(minutes=seen_minutes_ago)
    return w


def test_a_worker_heard_from_just_now_is_active():
    assert worker(seen_minutes_ago=1).presence == "active"


def test_available_but_long_silent_is_not_active():
    # The difference between "I am here" and "I left this switch on".
    assert worker(seen_minutes_ago=120).presence == "available"


def test_a_worker_who_never_published_a_position_is_not_active():
    assert worker().presence == "available"


def test_a_busy_worker_says_why():
    # "On a job" and "not interested" are different answers to a customer.
    assert worker(availability=WorkerAvailability.BUSY, seen_minutes_ago=1).presence == (
        "on_a_job"
    )


def test_an_offline_worker_is_offline_however_recently_seen():
    assert worker(
        availability=WorkerAvailability.OFFLINE, seen_minutes_ago=1
    ).presence == "offline"


def test_a_fresh_position_is_where_they_are():
    w = worker(seen_minutes_ago=2)
    assert (w.lat, w.lng) == (w.current_lat, w.current_lng)


def test_a_stale_position_falls_back_to_base():
    # Otherwise a fix from last week ranks someone at the top of a list for a
    # place they left days ago.
    w = worker(seen_minutes_ago=60 * 24 * 7)
    assert (w.lat, w.lng) == (w.base_lat, w.base_lng)
    assert w.position_is_live is False


@pytest.mark.parametrize("minutes", [0, 19])
def test_positions_inside_the_window_are_trusted(minutes):
    assert worker(seen_minutes_ago=minutes).position_is_live is True


@pytest.mark.parametrize("minutes", [21, 60])
def test_positions_outside_the_window_are_not(minutes):
    assert worker(seen_minutes_ago=minutes).position_is_live is False
