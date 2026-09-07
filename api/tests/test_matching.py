"""
The matching engine decides who gets work, so its ranking rules are worth
pinning down: distance is weighted, not decisive.
"""

from datetime import UTC, datetime
from types import SimpleNamespace

from app.models.enums import VerificationLevel, WorkerAvailability
from app.services import matching
from app.services.geo import eta_minutes, haversine_km

SERVICE_ID = "svc_gardening"


def make_worker(
    *,
    id: str,
    lat: float,
    lng: float,
    rating: float = 4.8,
    rating_count: int = 50,
    completed: int = 200,
    completion: float = 0.97,
    on_time: float = 0.96,
    price: int | None = None,
    verification: VerificationLevel | None = VerificationLevel.IDENTITY_VERIFIED,
    availability: WorkerAvailability = WorkerAvailability.AVAILABLE,
    radius: float = 12,
    skills: tuple[str, ...] = (SERVICE_ID,),
):
    return SimpleNamespace(
        id=id,
        lat=lat,
        lng=lng,
        rating=rating,
        rating_count=rating_count,
        completed_jobs=completed,
        completion_rate=completion,
        on_time_rate=on_time,
        verification=verification,
        availability=availability,
        service_radius_km=radius,
        skills=[SimpleNamespace(service_id=s) for s in skills],
        price_items=(
            [SimpleNamespace(service_id=SERVICE_ID, amount=price)] if price else []
        ),
        user=SimpleNamespace(status=SimpleNamespace(value="active")),
    )


def make_job(*, budget=(15000, 25000), lat=-6.7719, lng=39.2652, base_price=15000):
    return SimpleNamespace(
        service_id=SERVICE_ID,
        budget_min=budget[0],
        budget_max=budget[1],
        address=SimpleNamespace(lat=lat, lng=lng),
        service=SimpleNamespace(base_price=base_price),
        scheduled_for=datetime.now(UTC),
    )


def test_excludes_unavailable_workers():
    job = make_job()
    busy = make_worker(
        id="busy", lat=-6.772, lng=39.265, availability=WorkerAvailability.BUSY
    )
    assert matching.score_worker(busy, job) is None


def test_excludes_workers_without_the_skill():
    job = make_job()
    wrong = make_worker(id="wrong", lat=-6.772, lng=39.265, skills=("svc_plumbing",))
    assert matching.score_worker(wrong, job) is None


def test_excludes_workers_outside_their_own_radius():
    job = make_job()
    far = make_worker(id="far", lat=-7.20, lng=39.60, radius=5)
    assert matching.score_worker(far, job) is None


def test_a_better_worker_beats_a_marginally_closer_one():
    """The objective is the most suitable worker, not simply the nearest."""
    job = make_job()
    excellent = make_worker(
        id="excellent",
        lat=-6.7760,
        lng=39.2690,
        rating=4.95,
        completed=900,
        completion=0.99,
        on_time=0.99,
        verification=VerificationLevel.TRUSTED_WORKER,
        price=18000,
    )
    nearest = make_worker(
        id="nearest",
        lat=-6.7722,
        lng=39.2655,
        rating=3.4,
        rating_count=30,
        completed=8,
        completion=0.6,
        on_time=0.5,
        verification=None,
        price=24000,
    )
    ranked = matching.rank([nearest, excellent], job)
    assert [c.worker.id for c in ranked][0] == "excellent"


def test_over_budget_is_penalised_but_still_offered():
    job = make_job(budget=(15000, 25000))
    pricey = make_worker(id="pricey", lat=-6.772, lng=39.265, price=90000)
    candidate = matching.score_worker(pricey, job)
    assert candidate is not None
    assert candidate.reasons["price"] < 0.2


def test_unrated_worker_is_not_zeroed_out():
    """A new worker sits mid-scale so they can win their first job."""
    job = make_job()
    fresh = make_worker(
        id="fresh", lat=-6.772, lng=39.265, rating=0, rating_count=0, completed=0
    )
    candidate = matching.score_worker(fresh, job)
    assert candidate is not None
    assert candidate.reasons["rating"] == 0.5


def test_quote_falls_back_to_the_service_base_price():
    job = make_job(base_price=15000)
    without_price_list = make_worker(id="w", lat=-6.772, lng=39.265, price=None)
    assert matching.quote_for(without_price_list, job) == 15000


def test_distance_and_eta_are_plausible_for_dar_es_salaam():
    # Mikocheni B to the seeded worker location, roughly one kilometre.
    km = haversine_km(-6.7719, 39.2652, -6.7668, 39.2712)
    assert 0.5 < km < 1.5
    assert 1 <= eta_minutes(km) <= 10
