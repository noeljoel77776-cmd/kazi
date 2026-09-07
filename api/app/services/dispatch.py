"""
Instant dispatch.

An instant job is not browsed. The matching engine ranks every eligible worker,
and the job is offered to them one at a time: the best match gets a short window
to accept, and if they decline or run out of time the offer moves to the next
candidate. The customer waits for an answer instead of choosing from a list.

When the list is exhausted the job falls back to bidding rather than failing, so
a customer in a thin market still has a route to getting the work done.
"""

from __future__ import annotations

import logging
from dataclasses import dataclass
from datetime import UTC, datetime, timedelta

from sqlalchemy import select
from sqlalchemy.ext.asyncio import AsyncSession
from sqlalchemy.orm import selectinload

from app.models import Job, JobEvent, JobOffer, Notification, WorkerProfile, WorkerSkill
from app.models.enums import (
    OFFER_TTL_SECONDS,
    JobStatus,
    NotificationChannel,
    OfferStatus,
    WorkerAvailability,
)
from app.services import matching, notifications

log = logging.getLogger(__name__)

#: Stop after this many refusals — beyond it the ranking is no longer meaningful
#: and the customer is better served by bids.
MAX_ATTEMPTS = 8

#: How many nearby workers a bid request reaches. Enough to produce a spread of
#: quotes without pushing one job at an entire city.
BID_INVITE_LIMIT = 10

#: Marks an invitation notification so it can be counted and de-duplicated.
BID_INVITE_KIND = "bid_invite"


@dataclass(slots=True)
class DispatchResult:
    offer: JobOffer | None
    exhausted: bool


async def _eligible_workers(db: AsyncSession, job: Job) -> list[WorkerProfile]:
    rows = await db.scalars(
        select(WorkerProfile)
        .options(
            selectinload(WorkerProfile.user),
            selectinload(WorkerProfile.skills).selectinload(WorkerSkill.service),
            selectinload(WorkerProfile.price_items),
        )
        .where(WorkerProfile.availability == WorkerAvailability.AVAILABLE)
    )
    return list(rows)


async def expire_stale_offers(db: AsyncSession, job: Job) -> bool:
    """
    Times out any offer whose window has passed.

    Expiry is evaluated whenever the job is read or acted on rather than by a
    background job, so a stalled worker never holds a customer indefinitely and
    the system needs no scheduler to be correct.
    """
    now = datetime.now(UTC)
    changed = False
    for offer in job.offers:
        if offer.status is OfferStatus.OFFERED and offer.expires_at <= now:
            offer.status = OfferStatus.EXPIRED
            offer.responded_at = now
            changed = True
            log.info("offer expired: job=%s worker=%s", job.id, offer.worker_id)
    return changed


def active_offer(job: Job) -> JobOffer | None:
    now = datetime.now(UTC)
    for offer in job.offers:
        if offer.status is OfferStatus.OFFERED and offer.expires_at > now:
            return offer
    return None


async def offer_next(db: AsyncSession, job: Job) -> DispatchResult:
    """
    Offers the job to the best candidate who has not already refused it.

    Returns `exhausted` when nobody is left, which moves the job to bidding.
    """
    if active_offer(job) is not None:
        return DispatchResult(offer=active_offer(job), exhausted=False)

    tried = {o.worker_id for o in job.offers}
    if len(tried) >= MAX_ATTEMPTS:
        return DispatchResult(offer=None, exhausted=True)

    workers = await _eligible_workers(db, job)
    ranked = matching.rank(workers, job, limit=MAX_ATTEMPTS * 2)
    remaining = [c for c in ranked if c.worker.id not in tried]

    if not remaining:
        return DispatchResult(offer=None, exhausted=True)

    best = remaining[0]
    now = datetime.now(UTC)
    offer = JobOffer(
        job_id=job.id,
        worker_id=best.worker.id,
        rank=len(tried),
        match_score=best.score,
        quoted_price=best.quoted_price,
        distance_km=best.distance_km,
        eta_minutes=best.eta_minutes,
        offered_at=now,
        expires_at=now + timedelta(seconds=OFFER_TTL_SECONDS),
    )
    db.add(offer)
    job.offers.append(offer)

    await notifications.notify(
        db,
        user_id=best.worker.user_id,
        title="New job nearby",
        body=(
            f"{job.task} · {best.distance_km} km away · "
            f"TSh {best.quoted_price:,}. Respond within "
            f"{OFFER_TTL_SECONDS} seconds."
        ),
        channels=(NotificationChannel.IN_APP, NotificationChannel.PUSH),
        data={"job_id": job.id, "offer_id": offer.id},
    )
    log.info(
        "offered job=%s to worker=%s rank=%d score=%.3f",
        job.id,
        best.worker.id,
        offer.rank,
        best.score,
    )
    return DispatchResult(offer=offer, exhausted=False)



async def invited_worker_ids(db: AsyncSession, job: Job) -> set[str]:
    """User ids already invited to bid on this job."""
    rows = await db.scalars(
        select(Notification.user_id).where(
            Notification.data["job_id"].as_string() == job.id,
            Notification.data["kind"].as_string() == BID_INVITE_KIND,
        )
    )
    return set(rows)


async def broadcast_bid_request(db: AsyncSession, job: Job) -> int:
    """
    Pushes an open job to the nearest workers who can do it.

    A bidding job used to wait to be found on the open board, which left the
    customer staring at an empty screen while capable workers nearby never
    learned the job existed. This carries the request to them, ranked by the
    same engine instant dispatch uses, and they answer with a bid.

    Returns the number of workers newly invited. Safe to call on every read of a
    bidding job: workers already invited are not notified again.
    """
    if job.status is not JobStatus.BIDDING:
        return 0

    already = await invited_worker_ids(db, job)
    candidates = matching.rank(
        await _eligible_workers(db, job), job, limit=BID_INVITE_LIMIT
    )

    invited = 0
    for candidate in candidates:
        worker = candidate.worker
        if worker.user_id in already or worker.user_id == job.customer_id:
            continue
        await notifications.notify(
            db,
            user_id=worker.user_id,
            title=f"{job.service.name_en} job {candidate.distance_km:.1f} km away",
            body=(
                f"{job.task} — the customer budgeted "
                f"TSh {job.budget_min:,}–{job.budget_max:,}. Send your price."
            ),
            channels=(NotificationChannel.IN_APP, NotificationChannel.PUSH),
            data={
                "kind": BID_INVITE_KIND,
                "job_id": job.id,
                "suggested_price": candidate.quoted_price,
                "distance_km": round(candidate.distance_km, 2),
            },
        )
        invited += 1

    if invited:
        log.info("bid request broadcast: job=%s workers=%d", job.id, invited)
    return invited

async def advance(db: AsyncSession, job: Job, actor_id: str | None = None) -> DispatchResult:
    """
    Brings dispatch up to date: expire what has timed out, then offer onward.

    Safe to call on every read of a matching job.
    """
    if job.status is not JobStatus.MATCHING:
        return DispatchResult(offer=None, exhausted=False)

    await expire_stale_offers(db, job)
    result = await offer_next(db, job)

    if result.exhausted:
        # Nobody nearby accepted. Rather than leave the customer stuck, open the
        # job for bids so workers can come to them.
        job.status = JobStatus.BIDDING
        db.add(
            JobEvent(
                job_id=job.id,
                status=JobStatus.BIDDING,
                actor_id=actor_id,
                note="No nearby worker accepted — opened for bids",
            )
        )
        await notifications.notify(
            db,
            user_id=job.customer_id,
            title="Still looking",
            body=(
                "No one nearby could take it right now, so your job is open for "
                "bids. You will see offers as they arrive."
            ),
            channels=(NotificationChannel.IN_APP, NotificationChannel.PUSH),
            data={"job_id": job.id},
        )
        await broadcast_bid_request(db, job)
    return result
