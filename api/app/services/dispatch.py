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

from sqlalchemy import select, update
from sqlalchemy.ext.asyncio import AsyncSession
from sqlalchemy.orm import selectinload

from app.core.messages import minutes_en
from app.models import Job, JobEvent, JobOffer, Notification, WorkerProfile, WorkerSkill, User
from app.models.enums import (
    AccountStatus,
    BidStatus,
    JobMode,
    JobStatus,
    NotificationChannel,
    OfferStatus,
    WorkerAvailability,
)
from app.services import matching, notifications, rules
from app.services.geo import eta_minutes, haversine_km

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


#: How recently a worker's app must have asked for offers to be sent one. The
#: apps ask every five seconds while open; a minute allows for a slow network
#: without counting someone who closed the app.
LISTENING_WINDOW = timedelta(seconds=60)


async def _eligible_workers(db: AsyncSession, job: Job) -> list[WorkerProfile]:
    """
    Workers who could take an instant job *and would see the offer now*.

    Being switched to available is not enough: that switch is often left on
    with the app closed, and every offer to such a worker costs the customer a
    full window of waiting while the job is invisible to everyone else. When
    nobody is listening the job goes straight to bids instead, where it is on
    the open-jobs board and every nearby worker is notified.
    """
    listening_since = datetime.now(UTC) - LISTENING_WINDOW
    rows = await db.scalars(
        select(WorkerProfile)
        .options(
            selectinload(WorkerProfile.user),
            selectinload(WorkerProfile.skills).selectinload(WorkerSkill.service),
            selectinload(WorkerProfile.price_items),
        )
        .where(
            WorkerProfile.availability == WorkerAvailability.AVAILABLE,
            WorkerProfile.listening_at >= listening_since,
            # Staff teams take jobs by choice, never by automatic offer.
            WorkerProfile.is_team.is_(False),
            # Nor do suspended accounts get any.
            WorkerProfile.user_id.in_(select(User.id).where(User.status == AccountStatus.ACTIVE)),
        )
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
            if offer.direct:
                await tell_customer_no(db, job, offer, declined=False)
    return changed


async def tell_customer_no(db: AsyncSession, job: Job, offer: JobOffer, *, declined: bool) -> None:
    """
    A hire request the customer made by name did not land — say so, why if the
    worker gave a reason, and what happens next.
    """
    name = offer.worker.user.full_name if offer.worker and offer.worker.user else "The worker"
    first = name.split(" ")[0]
    what = "can't take it" if declined else "didn't answer in time"
    then = (
        "We're asking the next best worker nearby."
        if job.status is JobStatus.MATCHING
        else "Your job is still open — pick someone else or wait for bids."
    )
    reason = (offer.decline_reason or "").strip() if declined else ""
    why = f' They said: "{reason}".' if reason else ""
    what_sw = "hawezi kuichukua" if declined else "hakujibu kwa wakati"
    why_sw = f' Amesema: "{reason}".' if reason else ""
    then_sw = (
        "Tunamuuliza mfanyakazi mwingine bora wa karibu."
        if job.status is JobStatus.MATCHING
        else "Kazi yako bado iko wazi — chagua mwingine au subiri bei."
    )
    await notifications.notify(
        db,
        user_id=job.customer_id,
        title=f"{first} {what}",
        body=f"{name} {what} for {job.task}.{why} {then}",
        sw=(f"{first} {what_sw}", f"{name} {what_sw} kwa {job.task}.{why_sw} {then_sw}"),
        channels=(NotificationChannel.IN_APP, NotificationChannel.PUSH),
        data={"job_id": job.id, "offer_id": offer.id},
    )


async def request_worker(db: AsyncSession, job: Job, worker: WorkerProfile) -> JobOffer:
    """
    Sends a hire request: this customer wants this worker.

    Unlike dispatch the worker is not simply assigned — they see who is asking,
    what for, where and for how much, and accept or decline. Until they answer
    the job stays open, so nobody is booked for work they never agreed to.
    """
    window = (await rules.load(db)).hire_request_minutes * 60
    candidate = matching.score_worker(worker, job)
    distance = (
        candidate.distance_km
        if candidate
        else round(haversine_km(worker.lat, worker.lng, job.address.lat, job.address.lng), 2)
    )
    now = datetime.now(UTC)
    offer = JobOffer(
        job_id=job.id,
        worker_id=worker.id,
        rank=0,
        match_score=candidate.score if candidate else 0.0,
        quoted_price=matching.quote_for(worker, job),
        distance_km=distance,
        eta_minutes=candidate.eta_minutes if candidate else eta_minutes(distance),
        offered_at=now,
        expires_at=now + timedelta(seconds=window),
        direct=True,
    )
    offer.worker = worker
    db.add(offer)
    job.offers.append(offer)
    await db.flush()

    minutes = window // 60
    await notifications.notify(
        db,
        user_id=worker.user_id,
        title=f"Hire request from {job.customer.full_name}",
        body=(
            f"{job.task} · {distance} km away · TSh {offer.quoted_price:,}. "
            f"Accept or decline within {minutes_en(minutes)}."
        ),
        sw=(f"Ombi la kazi kutoka kwa {job.customer.full_name}", f"{job.task} · km {distance} · TSh {offer.quoted_price:,}. Kubali au kataa ndani ya dakika {minutes}."),
        channels=(NotificationChannel.IN_APP, NotificationChannel.PUSH),
        data={"job_id": job.id, "offer_id": offer.id, "kind": "hire_request"},
    )
    log.info("hire request: job=%s worker=%s", job.id, worker.id)
    return offer


def cancel_open_offers(job: Job) -> None:
    """The job found its worker another way, or ended: withdraw what is still out."""
    now = datetime.now(UTC)
    for offer in job.offers:
        if offer.status is OfferStatus.OFFERED:
            offer.status = OfferStatus.CANCELLED
            offer.responded_at = now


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

    ttl = (await rules.load(db)).offer_seconds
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
        expires_at=now + timedelta(seconds=ttl),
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
            f"{ttl} seconds."
        ),
        sw=("Kazi mpya karibu nawe", f"{job.task} · km {best.distance_km} · TSh {best.quoted_price:,}. Jibu ndani ya sekunde {ttl}."),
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
    limit = (await rules.load(db)).bid_invite_limit
    candidates = matching.rank(await _eligible_workers(db, job), job, limit=limit)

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
            sw=(f"Kazi ya {job.service.name_sw} km {candidate.distance_km:.1f}", f"{job.task} — bajeti ya mteja TSh {job.budget_min:,}–{job.budget_max:,}. Tuma bei yako."),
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
            sw=("Bado tunatafuta", "Hakuna wa karibu aliyeweza kuichukua sasa hivi, kwa hiyo kazi yako iko wazi kwa bei. Utaona bei zikifika."),
            channels=(NotificationChannel.IN_APP, NotificationChannel.PUSH),
            data={"job_id": job.id},
        )
        await broadcast_bid_request(db, job)
    return result


# --------------------------------------------------------------------------- no-shows

#: Time to get there once an instant job is accepted, before the worker counts
#: as late. Generous for Dar traffic; the grace period comes on top.
TRAVEL_ALLOWANCE = timedelta(minutes=30)

#: Statuses in which a worker is supposed to be on their way.
_COMING = {JobStatus.WORKER_SELECTED, JobStatus.WORKER_EN_ROUTE}


def arrive_by(job: Job) -> datetime | None:
    """
    When the assigned worker should be at the door, or None if not applicable.

    An instant job is "as soon as possible": the clock starts when they accept.
    A scheduled one is due at its time — or, if accepted late, from acceptance.
    """
    if job.status not in _COMING or job.accepted_at is None:
        return None
    from_accept = job.accepted_at + TRAVEL_ALLOWANCE
    if job.mode is JobMode.INSTANT:
        return from_accept
    return max(job.scheduled_for, from_accept)


def is_late(job: Job, now: datetime | None = None) -> bool:
    due = arrive_by(job)
    return due is not None and (now or datetime.now(UTC)) > due


async def reassign_if_no_show(db: AsyncSession, job: Job, actor_id: str | None = None) -> bool:
    """
    Takes the job off a worker who is well past their arrive-by time and puts
    it back in front of others. Evaluated on read, like offer expiry, so there
    is no scheduler to fail. Returns True when it reassigned.

    An instant job goes back to dispatch; a job that was priced by bids goes
    back to bidding with the other offers reopened, so the people who already
    bid are not locked out of it.
    """
    due = arrive_by(job)
    if due is None or job.worker is None:
        return False
    grace = timedelta(minutes=(await rules.load(db)).arrival_grace_minutes)
    now = datetime.now(UTC)
    if now <= due + grace:
        return False

    worker = job.worker
    instant = job.mode is JobMode.INSTANT
    target = JobStatus.MATCHING if instant else JobStatus.BIDDING

    # Claim it with a conditional write: of several requests that notice the
    # same no-show at once, exactly one gets a row back and does the rest.
    claimed = await db.execute(
        update(Job)
        .where(Job.id == job.id, Job.worker_id == worker.id, Job.status.in_(list(_COMING)))
        .values(status=target, worker_id=None, agreed_price=None, accepted_at=None, en_route_at=None)
    )
    if claimed.rowcount != 1:
        return False
    job.status = target
    job.worker_id = None
    job.worker = None
    job.agreed_price = None
    job.accepted_at = None
    job.en_route_at = None

    name = worker.user.full_name if worker.user else "The worker"
    worker_user_id = worker.user_id
    # Free them, and count it: the rate is no-shows over jobs taken, so it
    # can recover as they complete work.
    worker.availability = WorkerAvailability.AVAILABLE
    worker.no_show_count = (worker.no_show_count or 0) + 1
    worker.cancellation_rate = worker.no_show_count / (worker.completed_jobs + worker.no_show_count)

    # Whatever put them on the job no longer stands.
    for o in job.offers:
        if o.worker_id == worker.id and o.status is OfferStatus.ACCEPTED:
            o.status = OfferStatus.EXPIRED
    if not any(o.worker_id == worker.id for o in job.offers):
        # A record that they had it, so dispatch does not offer it back.
        stale = JobOffer(
            job_id=job.id, worker_id=worker.id, rank=len(job.offers), match_score=0,
            quoted_price=0, distance_km=0, eta_minutes=0,
            offered_at=now, expires_at=now, status=OfferStatus.EXPIRED,
        )
        db.add(stale)
        job.offers.append(stale)
    reopened: list[str] = []
    for bid in job.bids:
        if bid.worker_user_id == worker_user_id:
            bid.status = BidStatus.WITHDRAWN
        elif bid.status is BidStatus.REJECTED:
            # Turned down only because someone else was chosen; that someone
            # did not come, so their offer stands again.
            bid.status = BidStatus.SUBMITTED
            reopened.append(bid.worker_user_id)

    db.add(
        JobEvent(
            job_id=job.id,
            status=target,
            actor_id=actor_id,
            note=f"{name} did not arrive in time — looking for another worker",
        )
    )
    first = name.split(" ")[0]
    await notifications.notify(
        db,
        user_id=job.customer_id,
        title=f"{first} didn't arrive — finding someone else",
        body=(
            f"{name} did not arrive in time for {job.task}. "
            + ("We're asking other workers nearby now." if instant else "Your job is open again and the other offers are back.")
        ),
        sw=(f"{first} hakufika — tunatafuta mwingine", f"{name} hakufika kwa wakati kwa {job.task}. " + ("Tunawauliza wafanyakazi wengine wa karibu sasa." if instant else "Kazi yako iko wazi tena na bei nyingine zimerudi.")),
        channels=(NotificationChannel.IN_APP, NotificationChannel.PUSH),
        data={"job_id": job.id},
    )
    await notifications.notify(
        db,
        user_id=worker_user_id,
        title="Job given to another worker",
        body=f"You did not arrive in time for {job.task}, so it was offered to someone else.",
        sw=("Kazi imepewa mfanyakazi mwingine", f"Hukufika kwa wakati kwa {job.task}, kwa hiyo imepewa mtu mwingine."),
        channels=(NotificationChannel.IN_APP, NotificationChannel.PUSH),
        data={"job_id": job.id},
    )
    for uid in reopened:
        await notifications.notify(
            db,
            user_id=uid,
            title="A job you bid on is open again",
            body=f"{job.task} needs a worker again — your offer is back in play.",
            sw=("Kazi uliyotoa bei iko wazi tena", f"{job.task} inahitaji mfanyakazi tena — bei yako imerudi."),
            channels=(NotificationChannel.IN_APP, NotificationChannel.PUSH),
            data={"job_id": job.id},
        )
    log.info("no-show on job=%s worker=%s; back to %s", job.id, worker.id, target.value)
    if instant:
        await advance(db, job, actor_id=actor_id)
    return True
