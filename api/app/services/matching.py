"""
Worker matching.

The objective in the specification is "the most suitable available worker, not
simply the closest worker", so distance is only one weighted input among
availability, skill, reputation, reliability, price and verification.
"""

from dataclasses import dataclass

from app.models import Job, WorkerProfile
from app.models.enums import VERIFICATION_ORDER, WorkerAvailability
from app.services import rules
from app.services.geo import eta_minutes, haversine_km

#: Weights sum to 1.0. Tune these from marketplace outcomes, not intuition.
WEIGHTS = {
    "distance": 0.24,
    "rating": 0.20,
    "completion": 0.14,
    "on_time": 0.12,
    "experience": 0.10,
    "price": 0.10,
    "verification": 0.10,
}

#: Beyond this a worker is out of range regardless of how good they are.
MAX_DISPATCH_KM = 25.0


@dataclass(slots=True)
class MatchCandidate:
    worker: WorkerProfile
    score: float
    distance_km: float
    eta_minutes: int
    quoted_price: int
    reasons: dict[str, float]


def _clamp01(value: float) -> float:
    return max(0.0, min(1.0, value))


def _distance_score(distance_km: float, radius_km: float) -> float:
    if distance_km > min(radius_km, rules.cached().max_dispatch_km):
        return 0.0
    # Linear decay to zero at the worker's own service radius.
    return _clamp01(1.0 - distance_km / max(radius_km, 1.0))


def _experience_score(completed_jobs: int) -> float:
    # Saturates around 500 jobs; past that, more volume says little extra.
    return _clamp01(completed_jobs / 500.0)


def _price_score(quote: int, budget_min: int, budget_max: int) -> float:
    if quote <= budget_min:
        return 1.0
    if quote >= budget_max:
        # Over budget is allowed but heavily penalised rather than excluded,
        # so a customer with an unrealistic budget still sees options.
        return 0.15
    span = max(budget_max - budget_min, 1)
    return _clamp01(1.0 - (quote - budget_min) / span)


def _verification_score(worker: WorkerProfile) -> float:
    if worker.verification is None:
        return 0.0
    idx = VERIFICATION_ORDER.index(worker.verification)
    return (idx + 1) / len(VERIFICATION_ORDER)


def quote_for(worker: WorkerProfile, job: Job) -> int:
    """A worker's price list wins; otherwise fall back to the service base price."""
    for item in worker.price_items:
        if item.service_id == job.service_id:
            return item.amount
    return job.service.base_price


def score_worker(worker: WorkerProfile, job: Job) -> MatchCandidate | None:
    """Returns None when the worker is not eligible for this job at all."""
    if worker.availability is not WorkerAvailability.AVAILABLE:
        return None
    if not any(s.service_id == job.service_id for s in worker.skills):
        return None
    if worker.user.status.value != "active":
        return None

    distance = haversine_km(worker.lat, worker.lng, job.address.lat, job.address.lng)
    if distance > min(worker.service_radius_km, rules.cached().max_dispatch_km):
        return None

    quote = quote_for(worker, job)
    reasons = {
        "distance": _distance_score(distance, worker.service_radius_km),
        # An unrated worker sits at the midpoint rather than at zero, so new
        # workers can still win jobs and build a record.
        "rating": (worker.rating / 5.0) if worker.rating_count else 0.5,
        "completion": _clamp01(worker.completion_rate),
        "on_time": _clamp01(worker.on_time_rate),
        "experience": _experience_score(worker.completed_jobs),
        "price": _price_score(quote, job.budget_min, job.budget_max),
        "verification": _verification_score(worker),
    }
    score = sum(WEIGHTS[k] * v for k, v in reasons.items())

    return MatchCandidate(
        worker=worker,
        score=round(score, 4),
        distance_km=round(distance, 2),
        eta_minutes=eta_minutes(distance),
        quoted_price=quote,
        reasons={k: round(v, 3) for k, v in reasons.items()},
    )


def rank(workers: list[WorkerProfile], job: Job, limit: int = 20) -> list[MatchCandidate]:
    candidates = [c for w in workers if (c := score_worker(w, job)) is not None]
    candidates.sort(key=lambda c: c.score, reverse=True)
    return candidates[:limit]
