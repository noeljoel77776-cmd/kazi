import secrets
from datetime import UTC, datetime

from fastapi import APIRouter, HTTPException, Query, status
from sqlalchemy import select
from sqlalchemy.orm import selectinload

from app.api.serializers import bid_out, job_out, message_out, offer_out, worker_public
from app.core.deps import CurrentUser, DbSession
from app.models import (
    Address,
    Bid,
    BidMessage,
    Job,
    JobEvent,
    JobOffer,
    Message,
    Service,
    User,
    WorkerProfile,
    WorkerSkill,
)
from app.models.enums import (
    JOB_TRANSITIONS,
    BidStatus,
    JobMode,
    JobStatus,
    OPEN_BID_STATUSES,
    NotificationChannel,
    OfferStatus,
    Role,
    WorkerAvailability,
)
from app.schemas import (
    AssistIn,
    AssistOut,
    BidCreate,
    BidOut,
    BidSearchOut,
    CancelIn,
    CounterIn,
    DeclineIn,
    JobCreate,
    JobOut,
    JobStatusUpdate,
    MyBidOut,
    MessageIn,
    MessageOut,
    OfferOut,
    WorkerPublic,
)
from app.services import ai, audit, dispatch, geocoding, matching, notifications
from app.services.geo import haversine_km

router = APIRouter(prefix="/jobs", tags=["jobs"])

#: Statuses a customer may still cancel from without a dispute.
CANCELLABLE = {
    JobStatus.DRAFT,
    JobStatus.REQUESTED,
    JobStatus.MATCHING,
    JobStatus.BIDDING,
    JobStatus.WORKER_SELECTED,
    JobStatus.WORKER_EN_ROUTE,
    JobStatus.ARRIVED,
}


def _reference() -> str:
    return f"KZ{secrets.randbelow(10**8):08d}"


#: A dropped pin within this distance of a saved address is treated as that
#: address, so a customer standing at home does not accumulate duplicates.
PIN_REUSE_METRES = 120


async def _resolve_address(db, user: User, payload: JobCreate) -> Address:
    """
    Resolves where the job is.

    A saved address wins when one is named. Otherwise the customer dropped a
    pin — the common case, since their phone already knows where they are — and
    we name it by reverse geocoding rather than asking them to type it.
    """
    if payload.address_id is not None:
        address = await db.get(Address, payload.address_id)
        if address is None or address.user_id != user.id:
            raise HTTPException(status.HTTP_404_NOT_FOUND, "Address not found")
        return address

    assert payload.lat is not None and payload.lng is not None

    existing = list(
        await db.scalars(select(Address).where(Address.user_id == user.id))
    )
    for candidate in existing:
        metres = (
            haversine_km(candidate.lat, candidate.lng, payload.lat, payload.lng) * 1000
        )
        if metres <= PIN_REUSE_METRES:
            return candidate

    place = await geocoding.reverse(payload.lat, payload.lng)
    address = Address(
        user_id=user.id,
        label=payload.address_label or place.label,
        line1=place.label,
        ward=place.ward,
        city=place.city,
        lat=payload.lat,
        lng=payload.lng,
        # The first pin a customer drops becomes their default.
        is_default=not existing,
    )
    db.add(address)
    await db.flush()
    return address


def _job_query():
    return select(Job).options(
        # Three levels deep: a bid renders its worker's reputation, so the
        # worker profile must be loaded eagerly too.
        selectinload(Job.bids)
        .selectinload(Bid.worker_user)
        .selectinload(User.worker_profile),
        selectinload(Job.bids).selectinload(Bid.messages),
        selectinload(Job.events),
        selectinload(Job.offers).selectinload(JobOffer.worker).selectinload(WorkerProfile.user),
        selectinload(Job.worker).selectinload(WorkerProfile.user),
        selectinload(Job.worker).selectinload(WorkerProfile.skills).selectinload(WorkerSkill.service),
        selectinload(Job.worker).selectinload(WorkerProfile.price_items),
    )


async def _reload_job(db, job_id: str) -> Job:
    """
    Re-read a job after a commit.

    The session keeps identities across commits, so a job whose worker was just
    assigned would otherwise come back with the stale `worker=None` it was
    loaded with. Expiring first forces the query — and its eager loads — to run
    again.
    """
    db.expire_all()
    return await _load_job(db, job_id)


async def _load_job(db, job_id: str) -> Job:
    job = await db.scalar(_job_query().where(Job.id == job_id))
    if job is None:
        raise HTTPException(status.HTTP_404_NOT_FOUND, "Job not found")
    return job


def _open_bid_of(job: Job, user) -> Bid | None:
    """The caller's own live bid on this job, if they have one."""
    return next(
        (
            b
            for b in job.bids
            if b.worker_user_id == user.id and b.status in OPEN_BID_STATUSES
        ),
        None,
    )


def _assert_participant(job: Job, user, *, allow_bidder: bool = False) -> None:
    if job.customer_id == user.id:
        return
    if job.worker is not None and job.worker.user_id == user.id:
        return
    # A worker holding a live bid is a party to that negotiation. Without this
    # they could answer a counter-offer through the API but never read it: a
    # bidding job has no assigned worker, so the check above never matched and
    # both the job and the counter came back 403.
    if allow_bidder and _open_bid_of(job, user) is not None:
        return
    if user.has_role(Role.AGENT) or user.has_role(Role.ADMIN):
        return
    raise HTTPException(status.HTTP_403_FORBIDDEN, "Not your job")


async def _transition(db, job: Job, new: JobStatus, actor_id: str, note: str | None = None) -> None:
    """Applies a status change, rejecting anything the state machine disallows."""
    if new not in JOB_TRANSITIONS[job.status]:
        raise HTTPException(
            status.HTTP_409_CONFLICT, f"Cannot move a job from {job.status.value} to {new.value}"
        )
    job.status = new
    stamps = {
        JobStatus.WORKER_SELECTED: "accepted_at",
        JobStatus.WORKER_EN_ROUTE: "en_route_at",
        JobStatus.ARRIVED: "arrived_at",
        JobStatus.IN_PROGRESS: "started_at",
        JobStatus.COMPLETED: "completed_at",
        JobStatus.CANCELLED: "cancelled_at",
    }
    if field := stamps.get(new):
        setattr(job, field, datetime.now(UTC))
    db.add(JobEvent(job_id=job.id, status=new, actor_id=actor_id, note=note))


# --------------------------------------------------------------------------- assist


@router.post("/assist", response_model=AssistOut)
async def assist(payload: AssistIn, user: CurrentUser) -> AssistOut:
    """
    Turns a free-text description into a category, duration and fair price range.

    Advisory only: the customer edits every field on the review step before the
    job is posted.
    """
    result = await ai.classify_job(payload.description)
    return AssistOut(**result.model_dump())


# --------------------------------------------------------------------------- lifecycle


@router.post("", response_model=JobOut, status_code=status.HTTP_201_CREATED)
async def create_job(payload: JobCreate, user: CurrentUser, db: DbSession) -> JobOut:
    service = await db.scalar(select(Service).where(Service.slug == payload.service_slug))
    if service is None:
        raise HTTPException(status.HTTP_404_NOT_FOUND, "Unknown service")

    address = await _resolve_address(db, user, payload)

    job = Job(
        reference=_reference(),
        customer_id=user.id,
        service_id=service.id,
        address_id=address.id,
        mode=payload.mode,
        status=JobStatus.DRAFT,
        description=payload.description,
        task=payload.task,
        estimated_duration=payload.estimated_duration,
        budget_min=payload.budget_min,
        budget_max=payload.budget_max,
        scheduled_for=payload.scheduled_for,
        photos=payload.photos,
        assist_json=payload.assist,
    )
    # Populate the relationships in memory: dispatch runs before this job has
    # been re-read, and a lazy load inside the async request would fail.
    job.service = service
    job.address = address
    job.customer = user
    job.offers = []
    job.bids = []
    job.events = []

    db.add(job)
    await db.flush()

    # Posting is immediate: a job created by a customer goes straight to the
    # matching or bidding pool rather than sitting as a draft.
    await _transition(db, job, JobStatus.REQUESTED, user.id, "Job posted")
    await _transition(
        db,
        job,
        JobStatus.MATCHING if payload.mode is JobMode.INSTANT else JobStatus.BIDDING,
        user.id,
    )
    if payload.preferred_worker_id:
        # The customer picked someone themselves — hand it to them rather than
        # dispatching to the ranked list as well.
        await _assign_to(db, job, payload.preferred_worker_id, user)
    elif payload.mode is JobMode.INSTANT:
        # Otherwise an instant job is dispatched, not browsed: offer it to the
        # best nearby worker and let them answer.
        await dispatch.advance(db, job, actor_id=user.id)
    else:
        # A bid job is carried to nearby workers rather than left on a board for
        # them to discover, so the customer's request actually reaches people.
        await dispatch.broadcast_bid_request(db, job)

    await audit.record(
        db, actor_id=user.id, action="job.create", entity_type="job", entity_id=job.id
    )
    await db.commit()
    return job_out(
        await _reload_job(db, job.id), include_events=True, viewer_id=user.id
    )


@router.get("", response_model=list[JobOut])
async def list_jobs(
    user: CurrentUser,
    db: DbSession,
    role: str = Query(default="customer", pattern="^(customer|worker)$"),
    active: bool | None = None,
) -> list[JobOut]:
    stmt = _job_query()
    if role == "customer":
        stmt = stmt.where(Job.customer_id == user.id)
    else:
        profile = await db.scalar(select(WorkerProfile).where(WorkerProfile.user_id == user.id))
        if profile is None:
            return []
        stmt = stmt.where(Job.worker_id == profile.id)

    if active is True:
        stmt = stmt.where(Job.status.not_in([JobStatus.PAID, JobStatus.CANCELLED]))
    elif active is False:
        stmt = stmt.where(Job.status.in_([JobStatus.PAID, JobStatus.CANCELLED]))

    rows = await db.scalars(stmt.order_by(Job.created_at.desc()).limit(100))
    return [job_out(j) for j in rows]


@router.get("/open", response_model=list[JobOut])
async def open_jobs(user: CurrentUser, db: DbSession) -> list[JobOut]:
    """
    The worker's job board: open bidding jobs matching their skills and radius.
    """
    profile = await db.scalar(
        select(WorkerProfile)
        .options(selectinload(WorkerProfile.skills), selectinload(WorkerProfile.price_items))
        .where(WorkerProfile.user_id == user.id)
    )
    if profile is None:
        raise HTTPException(status.HTTP_404_NOT_FOUND, "Create a worker profile first")

    skill_ids = {s.service_id for s in profile.skills}
    if not skill_ids:
        return []

    rows = await db.scalars(
        _job_query()
        .where(Job.status == JobStatus.BIDDING, Job.service_id.in_(skill_ids))
        .order_by(Job.created_at.desc())
        .limit(50)
    )

    from app.services.geo import haversine_km

    out: list[JobOut] = []
    for job in rows:
        distance = haversine_km(profile.lat, profile.lng, job.address.lat, job.address.lng)
        if distance <= profile.service_radius_km:
            out.append(job_out(job))
    return out


@router.get("/{job_id}", response_model=JobOut)
async def get_job(job_id: str, user: CurrentUser, db: DbSession) -> JobOut:
    job = await _load_job(db, job_id)
    _assert_participant(job, user, allow_bidder=True)

    # Offers time out on read rather than on a schedule, so a worker who never
    # answers cannot hold the customer up.
    if job.status is JobStatus.MATCHING:
        await dispatch.advance(db, job, actor_id=user.id)
        await db.commit()
        job = await _reload_job(db, job.id)

    return job_out(job, include_events=True, viewer_id=user.id)


@router.get("/bids/mine", response_model=list[MyBidOut])
async def my_bids(user: CurrentUser, db: DbSession) -> list[MyBidOut]:
    """
    The worker's live bids, newest first, with the ones awaiting them flagged.

    Without this a countered bid was only reachable by finding the job again on
    the open board, where it looked like any other job nobody had answered.
    """
    profile = await db.scalar(select(WorkerProfile).where(WorkerProfile.user_id == user.id))
    if profile is None:
        return []

    rows = await db.scalars(
        select(Bid)
        .options(selectinload(Bid.job).selectinload(Job.service))
        .where(Bid.worker_user_id == user.id, Bid.status.in_(OPEN_BID_STATUSES))
        .order_by(Bid.created_at.desc())
        .limit(50)
    )

    out: list[MyBidOut] = []
    for bid in rows:
        job = bid.job
        if job is None or job.status is not JobStatus.BIDDING:
            continue
        awaiting = "worker" if bid.status is BidStatus.COUNTERED else "customer"
        out.append(
            MyBidOut(
                bid_id=bid.id,
                job_id=job.id,
                job_reference=job.reference,
                job_task=job.task,
                service_name_en=job.service.name_en,
                service_name_sw=job.service.name_sw,
                amount=bid.amount,
                current_amount=bid.counter_amount or bid.amount,
                rounds=bid.rounds,
                status=bid.status,
                awaiting=awaiting,
                your_move=awaiting == "worker",
            )
        )
    return out

@router.get("/{job_id}/search", response_model=BidSearchOut)
async def bid_search(job_id: str, user: CurrentUser, db: DbSession) -> BidSearchOut:
    """
    Live state of the search behind a bidding job.

    Polled while the customer watches the map. Each poll also widens the
    invitation, so workers who have just become available are reached without
    the customer doing anything.
    """
    job = await _load_job(db, job_id)
    if job.customer_id != user.id:
        raise HTTPException(status.HTTP_403_FORBIDDEN, "Not your job")

    searching = job.status is JobStatus.BIDDING
    if searching:
        # Only write when the invitation actually widened. This endpoint is
        # polled every few seconds by every watching customer, and once
        # everyone nearby has been invited there is nothing to commit.
        if await dispatch.broadcast_bid_request(db, job):
            await db.commit()
            job = await _reload_job(db, job_id)

    workers = list(
        await db.scalars(
            select(WorkerProfile)
            .options(
                selectinload(WorkerProfile.user),
                selectinload(WorkerProfile.skills).selectinload(WorkerSkill.service),
                selectinload(WorkerProfile.price_items),
            )
            .where(WorkerProfile.availability == WorkerAvailability.AVAILABLE)
        )
    )
    invited = await dispatch.invited_worker_ids(db, job)
    elapsed = int((datetime.now(UTC) - job.created_at).total_seconds())

    return BidSearchOut(
        job_id=job.id,
        searching=searching,
        invited=len(invited),
        bids=len([b for b in job.bids if b.status in OPEN_BID_STATUSES]),
        elapsed_seconds=max(elapsed, 0),
        candidates=[
            worker_public(
                c.worker,
                distance_km=c.distance_km,
                eta_minutes=c.eta_minutes,
                quoted_price=c.quoted_price,
            )
            for c in matching.rank(workers, job)
        ],
    )

@router.get("/{job_id}/matches", response_model=list[WorkerPublic])
async def job_matches(job_id: str, user: CurrentUser, db: DbSession) -> list[WorkerPublic]:
    """
    Ranked candidates for this job.

    Ordering comes from the matching engine — distance is one weighted input
    among availability, skill, reputation, reliability, price and verification.
    """
    job = await _load_job(db, job_id)
    if job.customer_id != user.id:
        raise HTTPException(status.HTTP_403_FORBIDDEN, "Not your job")

    workers = list(
        await db.scalars(
            select(WorkerProfile)
            .options(
                selectinload(WorkerProfile.user),
                selectinload(WorkerProfile.skills).selectinload(WorkerSkill.service),
                selectinload(WorkerProfile.price_items),
            )
            .where(WorkerProfile.availability == WorkerAvailability.AVAILABLE)
        )
    )
    return [
        worker_public(
            c.worker,
            distance_km=c.distance_km,
            eta_minutes=c.eta_minutes,
            quoted_price=c.quoted_price,
        )
        for c in matching.rank(workers, job)
    ]


@router.post("/{job_id}/status", response_model=JobOut)
async def update_status(
    job_id: str, payload: JobStatusUpdate, user: CurrentUser, db: DbSession
) -> JobOut:
    """
    Advances a job. The worker drives en-route through completed; the customer
    confirms completion by paying.
    """
    job = await _load_job(db, job_id)
    _assert_participant(job, user)

    worker_only = {
        JobStatus.WORKER_EN_ROUTE,
        JobStatus.ARRIVED,
        JobStatus.IN_PROGRESS,
        JobStatus.COMPLETED,
    }
    if payload.status in worker_only:
        if job.worker is None or job.worker.user_id != user.id:
            raise HTTPException(status.HTTP_403_FORBIDDEN, "Only the assigned worker can do that")

    await _transition(db, job, payload.status, user.id, payload.note)

    if payload.status is JobStatus.COMPLETED:
        # The work is done, so the worker can take another job. Without this
        # they stay BUSY forever and the available pool drains to nothing.
        if job.worker is not None:
            job.worker.availability = WorkerAvailability.AVAILABLE
            job.worker.completed_jobs += 1
        await _transition(db, job, JobStatus.PAYMENT_PENDING, user.id, "Awaiting payment")
        await notifications.notify(
            db,
            user_id=job.customer_id,
            title="Job completed",
            body=f"{job.task} is finished. Confirm and pay to release the funds.",
            channels=(NotificationChannel.IN_APP, NotificationChannel.PUSH),
            data={"job_id": job.id},
        )

    await db.commit()
    return job_out(
        await _reload_job(db, job.id), include_events=True, viewer_id=user.id
    )


@router.post("/{job_id}/cancel", response_model=JobOut)
async def cancel_job(job_id: str, payload: CancelIn, user: CurrentUser, db: DbSession) -> JobOut:
    job = await _load_job(db, job_id)
    _assert_participant(job, user)
    if job.status not in CANCELLABLE:
        raise HTTPException(
            status.HTTP_409_CONFLICT,
            "This job can no longer be cancelled — open a dispute instead",
        )

    await _transition(db, job, JobStatus.CANCELLED, user.id, payload.reason)
    job.cancel_reason = payload.reason

    # Free the worker again — a cancelled job must not hold them.
    if job.worker is not None and job.worker.availability is WorkerAvailability.BUSY:
        job.worker.availability = WorkerAvailability.AVAILABLE

    if job.worker is not None:
        await notifications.notify(
            db,
            user_id=job.worker.user_id,
            title="Job cancelled",
            body=f"{job.task} was cancelled: {payload.reason}",
            channels=(NotificationChannel.IN_APP, NotificationChannel.PUSH),
            data={"job_id": job.id},
        )
    await audit.record(
        db, actor_id=user.id, action="job.cancel", entity_type="job", entity_id=job.id
    )
    await db.commit()
    return job_out(
        await _reload_job(db, job.id), include_events=True, viewer_id=user.id
    )


# --------------------------------------------------------------------------- bids


@router.get("/{job_id}/bids", response_model=list[BidOut])
async def list_bids(job_id: str, user: CurrentUser, db: DbSession) -> list[BidOut]:
    job = await _load_job(db, job_id)
    _assert_participant(job, user, allow_bidder=True)

    ranked = sorted(job.bids, key=lambda b: b.match_score, reverse=True)
    owns_job = (
        job.customer_id == user.id
        or user.has_role(Role.AGENT)
        or user.has_role(Role.ADMIN)
    )
    if owns_job:
        best_id = ranked[0].id if ranked else None
        return [bid_out(b, best_match=b.id == best_id) for b in ranked]

    # A bidder sees their own bid and nobody else's: the rest are competitors'
    # prices on the same job. `best_match` is withheld too — it would say
    # whether someone else is beating them.
    return [bid_out(b) for b in ranked if b.worker_user_id == user.id]


@router.post("/{job_id}/bids", response_model=BidOut, status_code=status.HTTP_201_CREATED)
async def submit_bid(
    job_id: str, payload: BidCreate, user: CurrentUser, db: DbSession
) -> BidOut:
    job = await _load_job(db, job_id)
    if job.status is not JobStatus.BIDDING:
        raise HTTPException(status.HTTP_409_CONFLICT, "This job is not accepting bids")

    profile = await db.scalar(
        select(WorkerProfile)
        .options(
            selectinload(WorkerProfile.user),
            selectinload(WorkerProfile.skills),
            selectinload(WorkerProfile.price_items),
        )
        .where(WorkerProfile.user_id == user.id)
    )
    if profile is None:
        raise HTTPException(status.HTTP_403_FORBIDDEN, "Only workers can bid")
    if not any(s.service_id == job.service_id for s in profile.skills):
        raise HTTPException(status.HTTP_403_FORBIDDEN, "This job is outside your skills")

    existing = await db.scalar(
        select(Bid).where(Bid.job_id == job.id, Bid.worker_user_id == user.id)
    )
    if existing is not None:
        raise HTTPException(status.HTTP_409_CONFLICT, "You have already bid on this job")

    candidate = matching.score_worker(profile, job)
    bid = Bid(
        job_id=job.id,
        worker_user_id=user.id,
        amount=payload.amount,
        estimated_duration=payload.estimated_duration,
        message=payload.message,
        match_score=candidate.score if candidate else 0.0,
    )
    # Populate the graph while the bid is still pending: assigning to a
    # collection on a flushed object would make SQLAlchemy load it first, and
    # that read cannot happen here. Setting it up front also lets the response
    # be built without a re-read.
    bid.worker_user = user
    user.worker_profile = profile
    bid.messages = [
        BidMessage(
            author_id=user.id,
            author_role="worker",
            amount=payload.amount,
            note=payload.message,
        )
    ]

    db.add(bid)
    await db.flush()
    await notifications.notify(
        db,
        user_id=job.customer_id,
        title="New bid",
        body=f"{user.full_name} offered TSh {payload.amount:,} for {job.task}.",
        channels=(NotificationChannel.IN_APP, NotificationChannel.PUSH),
        data={"job_id": job.id},
    )
    await db.commit()
    return bid_out(bid)


@router.post("/{job_id}/bids/{bid_id}/accept", response_model=JobOut)
async def accept_bid(job_id: str, bid_id: str, user: CurrentUser, db: DbSession) -> JobOut:
    job = await _load_job(db, job_id)
    if job.customer_id != user.id:
        raise HTTPException(status.HTTP_403_FORBIDDEN, "Not your job")
    if job.status is not JobStatus.BIDDING:
        raise HTTPException(status.HTTP_409_CONFLICT, "This job is not in bidding")

    bid = next((b for b in job.bids if b.id == bid_id), None)
    if bid is None:
        raise HTTPException(status.HTTP_404_NOT_FOUND, "Bid not found")
    if bid.status not in OPEN_BID_STATUSES:
        raise HTTPException(status.HTTP_409_CONFLICT, "That bid is no longer open")

    profile = await db.scalar(
        select(WorkerProfile).where(WorkerProfile.user_id == bid.worker_user_id)
    )
    if profile is None:
        raise HTTPException(status.HTTP_409_CONFLICT, "That worker is no longer available")

    # The agreed price is whatever is on the table now, which after a
    # negotiation is the customer's counter rather than the opening bid.
    settled = (
        bid.counter_amount
        if bid.status is BidStatus.COUNTERED and bid.counter_amount is not None
        else bid.amount
    )
    bid.status = BidStatus.ACCEPTED
    for other in job.bids:
        if other.id != bid.id and other.status in OPEN_BID_STATUSES:
            other.status = BidStatus.REJECTED

    job.worker_id = profile.id
    job.agreed_price = settled
    profile.availability = WorkerAvailability.BUSY
    await _transition(db, job, JobStatus.WORKER_SELECTED, user.id, f"Accepted bid {bid.id}")

    await notifications.notify(
        db,
        user_id=bid.worker_user_id,
        title="Bid accepted",
        body=f"You won {job.task}. Head to {job.address.line1}.",
        channels=(NotificationChannel.IN_APP, NotificationChannel.PUSH),
        data={"job_id": job.id},
    )
    await audit.record(
        db,
        actor_id=user.id,
        action="job.accept_bid",
        entity_type="job",
        entity_id=job.id,
        metadata={"bid_id": bid.id, "amount": settled, "rounds": bid.rounds},
    )
    await db.commit()
    return job_out(
        await _reload_job(db, job.id), include_events=True, viewer_id=user.id
    )


async def _assign_to(db, job: Job, worker_id: str, user: User) -> WorkerProfile:
    """Assigns a specific worker, enforcing availability and skill."""
    profile = await db.scalar(
        select(WorkerProfile)
        .options(
            selectinload(WorkerProfile.user),
            selectinload(WorkerProfile.skills),
            selectinload(WorkerProfile.price_items),
        )
        .where(WorkerProfile.id == worker_id)
    )
    if profile is None:
        raise HTTPException(status.HTTP_404_NOT_FOUND, "Worker not found")
    if profile.availability is not WorkerAvailability.AVAILABLE:
        raise HTTPException(status.HTTP_409_CONFLICT, "That worker is not available")
    if not any(sk.service_id == job.service_id for sk in profile.skills):
        raise HTTPException(
            status.HTTP_409_CONFLICT,
            f"{profile.user.full_name} does not offer {job.service.name_en}",
        )

    job.worker_id = profile.id
    job.worker = profile
    job.agreed_price = matching.quote_for(profile, job)
    profile.availability = WorkerAvailability.BUSY
    await _transition(db, job, JobStatus.WORKER_SELECTED, user.id, "Requested directly")

    await notifications.notify(
        db,
        user_id=profile.user_id,
        title="New job",
        body=f"{job.task} at {job.address.line1}.",
        channels=(NotificationChannel.IN_APP, NotificationChannel.PUSH),
        data={"job_id": job.id},
    )
    return profile


@router.post("/{job_id}/assign/{worker_id}", response_model=JobOut)
async def assign_worker(job_id: str, worker_id: str, user: CurrentUser, db: DbSession) -> JobOut:
    """Instant hire: the customer picks a ranked worker at their quoted price."""
    job = await _load_job(db, job_id)
    if job.customer_id != user.id:
        raise HTTPException(status.HTTP_403_FORBIDDEN, "Not your job")
    if job.status not in {JobStatus.MATCHING, JobStatus.BIDDING}:
        raise HTTPException(status.HTTP_409_CONFLICT, "This job already has a worker")

    profile = await db.scalar(
        select(WorkerProfile)
        .options(selectinload(WorkerProfile.skills), selectinload(WorkerProfile.price_items))
        .where(WorkerProfile.id == worker_id)
    )
    if profile is None:
        raise HTTPException(status.HTTP_404_NOT_FOUND, "Worker not found")
    if profile.availability is not WorkerAvailability.AVAILABLE:
        raise HTTPException(status.HTTP_409_CONFLICT, "That worker is not available")
    # Without this a customer could hire a plumber for a cleaning job: the
    # matching engine enforces skills, but a direct hire bypasses it.
    if not any(sk.service_id == job.service_id for sk in profile.skills):
        raise HTTPException(
            status.HTTP_409_CONFLICT,
            f"{profile.user.full_name} does not offer {job.service.name_en}",
        )

    job.worker_id = profile.id
    job.agreed_price = matching.quote_for(profile, job)
    profile.availability = WorkerAvailability.BUSY
    await _transition(db, job, JobStatus.WORKER_SELECTED, user.id, "Instant hire")

    await notifications.notify(
        db,
        user_id=profile.user_id,
        title="New job",
        body=f"{job.task} at {job.address.line1}.",
        channels=(NotificationChannel.IN_APP, NotificationChannel.PUSH),
        data={"job_id": job.id},
    )
    await db.commit()
    return job_out(
        await _reload_job(db, job.id), include_events=True, viewer_id=user.id
    )


# --------------------------------------------------------------------------- messages


@router.get("/{job_id}/messages", response_model=list[MessageOut])
async def list_messages(job_id: str, user: CurrentUser, db: DbSession) -> list[MessageOut]:
    job = await _load_job(db, job_id)
    _assert_participant(job, user)
    rows = await db.scalars(
        select(Message)
        .options(selectinload(Message.sender))
        .where(Message.job_id == job.id)
        .order_by(Message.created_at)
    )
    return [message_out(m) for m in rows]


@router.post("/{job_id}/messages", response_model=MessageOut, status_code=status.HTTP_201_CREATED)
async def send_message(
    job_id: str, payload: MessageIn, user: CurrentUser, db: DbSession
) -> MessageOut:
    job = await _load_job(db, job_id)
    _assert_participant(job, user)

    message = Message(job_id=job.id, sender_id=user.id, body=payload.body)
    db.add(message)

    recipient = job.worker.user_id if job.customer_id == user.id and job.worker else job.customer_id
    if recipient != user.id:
        await notifications.notify(
            db,
            user_id=recipient,
            title=f"Message from {user.full_name}",
            body=payload.body[:120],
            channels=(NotificationChannel.IN_APP, NotificationChannel.PUSH),
            data={"job_id": job.id},
        )
    await db.commit()
    reloaded = await db.scalar(
        select(Message).options(selectinload(Message.sender)).where(Message.id == message.id)
    )
    assert reloaded is not None
    return message_out(reloaded)


# --------------------------------------------------------------------------- dispatch offers


@router.get("/offers/mine", response_model=list[OfferOut])
async def my_offers(user: CurrentUser, db: DbSession) -> list[OfferOut]:
    """Live dispatch offers waiting on this worker's answer."""
    profile = await db.scalar(select(WorkerProfile).where(WorkerProfile.user_id == user.id))
    if profile is None:
        return []

    rows = await db.scalars(
        select(JobOffer)
        .options(selectinload(JobOffer.worker).selectinload(WorkerProfile.user))
        .where(
            JobOffer.worker_id == profile.id,
            JobOffer.status == OfferStatus.OFFERED,
            JobOffer.expires_at > datetime.now(UTC),
        )
        .order_by(JobOffer.offered_at.desc())
    )
    return [offer_out(o) for o in rows]


@router.get("/{job_id}/offer", response_model=OfferOut | None)
async def current_offer(job_id: str, user: CurrentUser, db: DbSession) -> OfferOut | None:
    """The offer currently out on this job, so the customer can watch it run."""
    job = await _load_job(db, job_id)
    _assert_participant(job, user)
    offer = dispatch.active_offer(job)
    return offer_out(offer) if offer else None


@router.post("/{job_id}/offer/accept", response_model=JobOut)
async def accept_offer(job_id: str, user: CurrentUser, db: DbSession) -> JobOut:
    """
    The worker takes the job. First acceptance wins; the window is short enough
    that a race is unlikely, and the status check settles it if one happens.
    """
    job = await _load_job(db, job_id)
    profile = await db.scalar(select(WorkerProfile).where(WorkerProfile.user_id == user.id))
    if profile is None:
        raise HTTPException(status.HTTP_403_FORBIDDEN, "Only workers can accept a job")

    await dispatch.expire_stale_offers(db, job)
    offer = next(
        (
            o
            for o in job.offers
            if o.worker_id == profile.id and o.status is OfferStatus.OFFERED
        ),
        None,
    )
    if offer is None:
        raise HTTPException(status.HTTP_409_CONFLICT, "That offer is no longer open")
    if job.status is not JobStatus.MATCHING:
        raise HTTPException(status.HTTP_409_CONFLICT, "This job already has a worker")

    now = datetime.now(UTC)
    offer.status = OfferStatus.ACCEPTED
    offer.responded_at = now
    for other in job.offers:
        if other.id != offer.id and other.status is OfferStatus.OFFERED:
            other.status = OfferStatus.CANCELLED
            other.responded_at = now

    job.worker_id = profile.id
    job.agreed_price = offer.quoted_price
    profile.availability = WorkerAvailability.BUSY
    await _transition(db, job, JobStatus.WORKER_SELECTED, user.id, "Dispatch offer accepted")

    await notifications.notify(
        db,
        user_id=job.customer_id,
        title="Worker on the way",
        body=(
            f"{user.full_name} accepted {job.task} — about {offer.eta_minutes} "
            f"minutes away."
        ),
        channels=(NotificationChannel.IN_APP, NotificationChannel.PUSH),
        data={"job_id": job.id},
    )
    await audit.record(
        db,
        actor_id=user.id,
        action="dispatch.accept",
        entity_type="job",
        entity_id=job.id,
        metadata={"offer_id": offer.id, "price": offer.quoted_price},
    )
    await db.commit()
    return job_out(
        await _reload_job(db, job.id), include_events=True, viewer_id=user.id
    )


@router.post("/{job_id}/offer/decline", response_model=OfferOut | None)
async def decline_offer(
    job_id: str, payload: DeclineIn, user: CurrentUser, db: DbSession
) -> OfferOut | None:
    """
    The worker passes. The job moves straight to the next candidate rather than
    waiting for the window to run out.
    """
    job = await _load_job(db, job_id)
    profile = await db.scalar(select(WorkerProfile).where(WorkerProfile.user_id == user.id))
    if profile is None:
        raise HTTPException(status.HTTP_403_FORBIDDEN, "Only workers can decline a job")

    offer = next(
        (
            o
            for o in job.offers
            if o.worker_id == profile.id and o.status is OfferStatus.OFFERED
        ),
        None,
    )
    if offer is None:
        raise HTTPException(status.HTTP_409_CONFLICT, "That offer is no longer open")

    offer.status = OfferStatus.DECLINED
    offer.responded_at = datetime.now(UTC)
    offer.decline_reason = payload.reason

    result = await dispatch.advance(db, job, actor_id=user.id)
    await db.commit()
    return offer_out(result.offer) if result.offer else None


# --------------------------------------------------------------------------- negotiation

#: Haggling is normal here, but it has to end. After this many turns each side
#: has said enough, and the bid must be taken or left.
MAX_NEGOTIATION_ROUNDS = 6


async def _load_bid(db, job: Job, bid_id: str) -> Bid:
    bid = next((b for b in job.bids if b.id == bid_id), None)
    if bid is None:
        raise HTTPException(status.HTTP_404_NOT_FOUND, "Bid not found")
    return bid


@router.post("/{job_id}/bids/{bid_id}/counter", response_model=BidOut)
async def counter_bid(
    job_id: str, bid_id: str, payload: CounterIn, user: CurrentUser, db: DbSession
) -> BidOut:
    """
    Counter a bid.

    Either side can move: the customer counters a worker's price, the worker
    comes back with a revision. The bid carries the whole exchange, so accepting
    later settles on whatever number is currently on the table.
    """
    job = await _load_job(db, job_id)
    bid = await _load_bid(db, job, bid_id)

    if bid.status not in OPEN_BID_STATUSES:
        raise HTTPException(status.HTTP_409_CONFLICT, "That bid is no longer open")
    if bid.rounds >= MAX_NEGOTIATION_ROUNDS:
        raise HTTPException(
            status.HTTP_409_CONFLICT,
            "This bid has been negotiated enough — accept it or decline it",
        )

    is_customer = job.customer_id == user.id
    is_bidder = bid.worker_user_id == user.id
    if not (is_customer or is_bidder):
        raise HTTPException(status.HTTP_403_FORBIDDEN, "Not your bid")

    # Each side may only answer when it is their turn.
    if is_customer and bid.status is BidStatus.COUNTERED:
        raise HTTPException(status.HTTP_409_CONFLICT, "Waiting for the worker to reply")
    if is_bidder and bid.status in {BidStatus.SUBMITTED, BidStatus.REVISED}:
        raise HTTPException(status.HTTP_409_CONFLICT, "Waiting for the customer to reply")

    role = "customer" if is_customer else "worker"
    if is_customer:
        bid.counter_amount = payload.amount
        bid.counter_note = payload.note
        bid.status = BidStatus.COUNTERED
        recipient = bid.worker_user_id
        title = "Price counter-offer"
    else:
        # The worker revises their own price; the customer's counter is cleared
        # so the live number is unambiguous.
        bid.amount = payload.amount
        bid.counter_amount = None
        bid.counter_note = None
        bid.status = BidStatus.REVISED
        recipient = job.customer_id
        title = "Worker revised their price"

    bid.rounds += 1
    turn = BidMessage(
        bid_id=bid.id,
        author_id=user.id,
        author_role=role,
        amount=payload.amount,
        note=payload.note,
    )
    db.add(turn)
    bid.messages.append(turn)

    await notifications.notify(
        db,
        user_id=recipient,
        title=title,
        body=f"{job.task}: TSh {payload.amount:,}"
        + (f" — {payload.note}" if payload.note else ""),
        channels=(NotificationChannel.IN_APP, NotificationChannel.PUSH),
        data={"job_id": job.id, "bid_id": bid.id},
    )
    await db.commit()
    return bid_out(bid)


@router.post("/{job_id}/bids/{bid_id}/withdraw", response_model=BidOut)
async def withdraw_bid(job_id: str, bid_id: str, user: CurrentUser, db: DbSession) -> BidOut:
    """Either side walks away: the worker withdraws, the customer declines."""
    job = await _load_job(db, job_id)
    bid = await _load_bid(db, job, bid_id)

    is_customer = job.customer_id == user.id
    is_bidder = bid.worker_user_id == user.id
    if not (is_customer or is_bidder):
        raise HTTPException(status.HTTP_403_FORBIDDEN, "Not your bid")
    if bid.status not in OPEN_BID_STATUSES:
        raise HTTPException(status.HTTP_409_CONFLICT, "That bid is already closed")

    bid.status = BidStatus.REJECTED if is_customer else BidStatus.WITHDRAWN
    await notifications.notify(
        db,
        user_id=bid.worker_user_id if is_customer else job.customer_id,
        title="Bid closed",
        body=f"{job.task}: the other side did not go ahead.",
        channels=(NotificationChannel.IN_APP,),
        data={"job_id": job.id},
    )
    await db.commit()
    return bid_out(bid)
