import secrets
from datetime import UTC, datetime, timedelta

from fastapi import APIRouter, HTTPException, Query, status
from zoneinfo import ZoneInfo

from sqlalchemy import case, func, or_, select, update
from sqlalchemy.orm import aliased, raiseload, selectinload

from app.api.serializers import bid_out, job_out, message_out, offer_out, worker_public
from app.core.deps import CurrentUser, DbSession, VerifiedHirer, VerifiedUser
from app.core.messages import minutes_en
from app.models import (
    JobGroup,
    Review,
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
    AccountStatus,
    JOB_TRANSITIONS,
    BidStatus,
    JobMode,
    JobStatus,
    MediaKind,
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
    CancelReasonOut,
    ChatOut,
    CounterIn,
    DeclineIn,
    JobCreate,
    JobHistoryPage,
    JobOut,
    JobStatusUpdate,
    MyBidOut,
    MessageIn,
    MessageOut,
    OfferOut,
    WorkerPublic,
)
from app.api.v1.media import claim
from app.services import realtime, ai, audit, cancel_reasons, dispatch, geocoding, matching, notifications, rules
from app.services.geo import eta_minutes as travel_minutes, haversine_km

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


def _bids_query():
    """
    A job with just what its bid list needs.

    The customer watching a job polls its bids every three seconds; the full
    job query (events, offers, the worker's skills and prices...) made that
    fourteen queries a call. Anything not named here raises instead of loading,
    so a new use cannot quietly bring the cost back.
    """
    return select(Job).options(
        raiseload("*"),
        selectinload(Job.bids).options(
            raiseload("*"),
            selectinload(Bid.worker_user).options(
                raiseload("*"), selectinload(User.worker_profile).raiseload("*")
            ),
            selectinload(Bid.messages).raiseload("*"),
        ),
        selectinload(Job.offers).options(raiseload("*"), selectinload(JobOffer.worker).raiseload("*")),
        selectinload(Job.worker).raiseload("*"),
        selectinload(Job.address).raiseload("*"),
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


def _coarse(out: JobOut) -> JobOut:
    """
    The job as a worker sees it before they are hired: the area, not the door.
    Ward and city, and a position rounded to about a hundred metres — enough
    to judge the distance, not enough to turn up uninvited. The same treatment
    the hire-request card gives the address.
    """
    a = out.address
    a.line1 = ", ".join(p for p in (a.ward, a.city) if p) or a.city
    a.lat = round(a.lat, 3)
    a.lng = round(a.lng, 3)
    return out


async def _may_consider(db, job: Job, user) -> bool:
    """
    A worker looking at work that is theirs to take, though not yet theirs.

    An open job in one of their skills and within their area is on their job
    board, so they must be able to open it to read it and bid — before this
    every tap on the board ended in "Not your job". A job they were offered is
    theirs to consider too. Anything else — another trade, too far away,
    someone else's booking — stays closed: workers only see their own work.
    """
    if any(o.worker and o.worker.user_id == user.id and o.status is OfferStatus.OFFERED for o in job.offers):
        return True
    if job.status is not JobStatus.BIDDING or job.customer_id == user.id:
        return False
    profile = await db.scalar(
        select(WorkerProfile)
        .options(selectinload(WorkerProfile.skills))
        .where(WorkerProfile.user_id == user.id)
    )
    if profile is None or not any(s.service_id == job.service_id for s in profile.skills):
        return False
    distance = haversine_km(profile.lat, profile.lng, job.address.lat, job.address.lng)
    return distance <= profile.service_radius_km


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
    # A job leaving bidding — cancelled, or booked another way — closes the
    # bids still open on it. They used to stay "open" forever: workers kept
    # seeing them, and every poll of their bids fetched and discarded them.
    if new is not JobStatus.BIDDING:
        await db.execute(
            update(Bid)
            .where(Bid.job_id == job.id, Bid.status.in_(OPEN_BID_STATUSES))
            .values(status=BidStatus.REJECTED)
        )
    # Everyone on the job sees the change the moment it commits. The worker is
    # looked up by id: a lean job query may not have loaded the relation.
    worker_user = (
        await db.scalar(select(WorkerProfile.user_id).where(WorkerProfile.id == job.worker_id))
        if job.worker_id
        else None
    )
    await realtime.publish(db, [job.customer_id, worker_user], "job", job_id=job.id, status=new.value)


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
async def create_job(payload: JobCreate, user: VerifiedHirer, db: DbSession) -> JobOut:
    service = await db.scalar(select(Service).where(Service.slug == payload.service_slug))
    if service is None:
        raise HTTPException(status.HTTP_404_NOT_FOUND, "Unknown service")

    address = await _resolve_address(db, user, payload)

    # Checked before anything is written: a photo must be one this customer
    # uploaded, and must be a photo. Claiming it here also takes it out of
    # reach of the delete endpoint, so a picture cannot disappear from a job
    # that has already been sent to workers.
    photos = await claim(db, ids=payload.photos, owner_id=user.id, kind=MediaKind.JOB_PHOTO)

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
        photos=photos,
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
        await _request_hire(db, job, payload.preferred_worker_id, user)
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

    rows = list(await db.scalars(stmt.order_by(Job.created_at.desc()).limit(100)))
    # A worker long past their arrive-by time loses the job here too, so a
    # customer watching their list sees it go back to finding someone.
    changed = False
    for j in rows:
        changed |= await dispatch.reassign_if_no_show(db, j, actor_id=user.id)
    if changed:
        await db.commit()
        rows = list(await db.scalars(stmt.order_by(Job.created_at.desc()).limit(100)))
    out = [job_out(j) for j in rows]
    # Places in a team request carry the request's title, so the apps can show
    # one card for the request rather than one per person.
    group_ids = {j.group_id for j in rows if j.group_id}
    if group_ids:
        titles = dict((await db.execute(select(JobGroup.id, JobGroup.title).where(JobGroup.id.in_(group_ids)))).all())
        for row in out:
            if row.group_id:
                row.group_title = titles.get(row.group_id)
    return out


_EAT = ZoneInfo("Africa/Dar_es_Salaam")
#: What History holds: work that is over.
_HISTORY = (JobStatus.PAID, JobStatus.CANCELLED)
_HISTORY_GROUPS: dict[str, tuple[JobStatus, ...]] = {
    "done": (JobStatus.COMPLETED, JobStatus.PAYMENT_PENDING, JobStatus.PAID),
    "cancelled": (JobStatus.CANCELLED,),
    "disputed": (JobStatus.DISPUTED,),
}
_PERIOD_DAYS = {"week": 7, "month": 30, "quarter": 90}


@router.get("/history", response_model=JobHistoryPage)
async def job_history(
    user: CurrentUser,
    db: DbSession,
    status_: str = Query(default="all", alias="status", pattern="^(all|done|cancelled|disputed)$"),
    period: str = Query(default="any", pattern="^(any|week|month|quarter|year)$"),
    service: str | None = Query(default=None, max_length=64),
    q: str | None = Query(default=None, max_length=80),
    sort: str = Query(default="newest", pattern="^(newest|oldest|price_high|price_low)$"),
    offset: int = Query(default=0, ge=0),
    limit: int = Query(default=20, ge=1, le=50),
) -> dict:
    """
    Finished jobs — as the customer or the worker — searched, filtered,
    sorted and paged here rather than on the phone.

    The apps used to fetch the latest 100 and filter those, so a busy worker's
    older jobs silently dropped out of History and out of every search. Now
    the whole record is searchable and arrives a page at a time. Alongside
    the page: how many match, the count per status chip (ignoring the status
    filter, so each chip says what tapping it would show), the money those
    jobs came to, and which services appear at all, for the service picker.
    """
    profile_id = await db.scalar(select(WorkerProfile.id).where(WorkerProfile.user_id == user.id))
    mine = (
        Job.customer_id == user.id
        if profile_id is None
        else or_(Job.customer_id == user.id, Job.worker_id == profile_id)
    )
    base = [mine, Job.status.in_(_HISTORY)]

    narrow = []
    if period == "year":
        start = datetime.now(_EAT).replace(month=1, day=1, hour=0, minute=0, second=0, microsecond=0)
        narrow.append(Job.scheduled_for >= start)
    elif period in _PERIOD_DAYS:
        narrow.append(Job.scheduled_for >= datetime.now(UTC) - timedelta(days=_PERIOD_DAYS[period]))
    if service:
        narrow.append(Job.service_id == select(Service.id).where(Service.slug == service).scalar_subquery())
    needle = (q or "").strip()
    customer, worker_user = aliased(User), aliased(User)
    if needle:
        # The search box is plain text: % and _ mean themselves, not wildcards.
        escaped = needle.replace("\\", "\\\\").replace("%", "\\%").replace("_", "\\_")
        like = f"%{escaped}%"
        fields = (
            Job.task,
            Job.reference,
            customer.full_name,
            worker_user.full_name,
            Service.name_en,
            Service.name_sw,
            Address.line1,
        )
        narrow.append(or_(*(f.ilike(like, escape="\\") for f in fields)))

    def joined(stmt):
        return (
            stmt.join(Service, Service.id == Job.service_id)
            .join(Address, Address.id == Job.address_id)
            .join(customer, customer.id == Job.customer_id)
            .outerjoin(WorkerProfile, WorkerProfile.id == Job.worker_id)
            .outerjoin(worker_user, worker_user.id == WorkerProfile.user_id)
        )

    # Per-status counts and value over everything but the status filter.
    group_of = case(
        *[(Job.status.in_(states), name) for name, states in _HISTORY_GROUPS.items()],
        else_="other",
    )
    price = func.coalesce(Job.agreed_price, Job.budget_max)
    tallies = (
        await db.execute(
            joined(select(group_of, func.count(), func.coalesce(func.sum(Job.agreed_price), 0)))
            .where(*base, *narrow)
            .group_by(group_of)
        )
    ).all()
    counts = {name: 0 for name in _HISTORY_GROUPS}
    value = {name: 0 for name in _HISTORY_GROUPS}
    for name, n, money in tallies:
        if name in counts:
            counts[name] = n
            value[name] = int(money)
    counts["all"] = sum(n for _, n, _ in tallies)
    if status_ == "all":
        total = counts["all"]
        money = sum(v for k, v in value.items() if k != "cancelled")
    else:
        total = counts[status_]
        money = 0 if status_ == "cancelled" else value[status_]

    picked = [*base, *narrow]
    if status_ != "all":
        picked.append(Job.status.in_(_HISTORY_GROUPS[status_]))
    order = {
        "newest": (Job.scheduled_for.desc(), Job.id.desc()),
        "oldest": (Job.scheduled_for.asc(), Job.id.asc()),
        "price_high": (price.desc(), Job.scheduled_for.desc(), Job.id.desc()),
        "price_low": (price.asc(), Job.scheduled_for.desc(), Job.id.desc()),
    }[sort]
    ids = list(
        await db.scalars(
            joined(select(Job.id)).where(*picked).order_by(*order).offset(offset).limit(limit)
        )
    )
    rows = {j.id: j for j in await db.scalars(_job_query().where(Job.id.in_(ids)))} if ids else {}

    services = (
        await db.execute(
            select(Service.slug, Service.name_en, Service.name_sw)
            .where(Service.id.in_(select(Job.service_id).where(*base)))
            .order_by(Service.sort_order, Service.name_en)
        )
    ).all()
    return {
        "items": [job_out(rows[i]) for i in ids if i in rows],
        "total": total,
        "counts": counts,
        "value": money,
        "services": [{"slug": s, "name_en": en, "name_sw": sw} for s, en, sw in services],
        "next_offset": offset + len(ids) if offset + len(ids) < total else None,
    }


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
        # Wide enough that the radius filter below, done in Python, does not
        # run out of rows before it runs out of nearby jobs.
        .limit(500)
    )

    from app.services.geo import haversine_km

    nearby: list[tuple[float, Job]] = []
    for job in rows:
        if job.customer_id == user.id:
            continue  # their own job is not work on offer to them
        distance = haversine_km(profile.lat, profile.lng, job.address.lat, job.address.lng)
        if distance <= profile.service_radius_km:
            nearby.append((distance, job))
    # Nearest first: for someone who has to get there, distance is the cost.
    nearby.sort(key=lambda pair: pair[0])

    # A team request shows once per kind of work, not once per place: the
    # place this worker has bid on if any, else the first open one, with how
    # many places are left. A request where they already hold a place is not
    # shown again.
    groups = {j.group_id for _, j in nearby if j.group_id}
    held: set[str] = set()
    my_bids: dict[tuple[str, int], str] = {}
    if groups:
        held = set(
            await db.scalars(
                select(Job.group_id).where(
                    Job.group_id.in_(groups),
                    Job.worker_id == profile.id,
                    Job.status != JobStatus.CANCELLED,
                )
            )
        )
        for gid, role, jid in (
            await db.execute(
                select(Job.group_id, Job.group_role, Job.id)
                .join(Bid, Bid.job_id == Job.id)
                .where(Job.group_id.in_(groups), Bid.worker_user_id == user.id, Bid.status.in_(list(OPEN_BID_STATUSES)))
            )
        ).all():
            my_bids[(gid, role)] = jid
    places: dict[tuple[str, int], list[Job]] = {}
    for _, job in nearby:
        if job.group_id:
            places.setdefault((job.group_id, job.group_role), []).append(job)

    out: list[JobOut] = []
    shown: set[tuple[str, int]] = set()
    for distance, job in nearby:
        key = (job.group_id, job.group_role)
        if job.group_id:
            if job.group_id in held or key in shown:
                continue
            siblings = sorted(places[key], key=lambda j: j.group_slot or 0)
            mine = my_bids.get(key)
            job = next((j for j in siblings if j.id == mine), siblings[0])
            shown.add(key)
        row = _coarse(job_out(job))
        row.distance_km = round(distance, 1)
        if job.group_id:
            row.group_places_left = len(places[key])
            row.group_places = await db.scalar(
                select(func.count()).select_from(Job).where(
                    Job.group_id == job.group_id, Job.group_role == job.group_role
                )
            )
        out.append(row)
    return out


@router.get("/{job_id}", response_model=JobOut)
async def get_job(job_id: str, user: CurrentUser, db: DbSession) -> JobOut:
    job = await _load_job(db, job_id)
    if not await _may_consider(db, job, user):
        _assert_participant(job, user, allow_bidder=True)

    # A worker who never turned up loses the job, and dispatch starts again.
    # Access is checked again afterwards: the late worker who triggered it by
    # opening the job is no longer on it, and gets nothing back.
    if await dispatch.reassign_if_no_show(db, job, actor_id=user.id):
        await db.commit()
        job = await _reload_job(db, job.id)
        if not await _may_consider(db, job, user):
            _assert_participant(job, user, allow_bidder=True)

    # Offers time out on read rather than on a schedule, so a worker who never
    # answers cannot hold the customer up.
    if job.status is JobStatus.MATCHING:
        await dispatch.advance(db, job, actor_id=user.id)
        await db.commit()
        job = await _reload_job(db, job.id)

    out = job_out(job, include_events=True, viewer_id=user.id)
    party = job.customer_id == user.id or (job.worker is not None and job.worker.user_id == user.id)
    if not party and not (user.has_role(Role.AGENT) or user.has_role(Role.ADMIN)):
        out = _coarse(out)
    # Whether this person has rated it, so the app shows their stars rather
    # than offering a form the server would refuse a second time.
    out.my_rating = await db.scalar(
        select(Review.rating).where(Review.job_id == job.id, Review.author_id == user.id)
    )
    return out


@router.get("/bids/mine", response_model=list[MyBidOut])
async def my_bids(user: CurrentUser, db: DbSession) -> list[MyBidOut]:
    """
    The worker's live bids, newest first, with the ones awaiting them flagged.

    Without this a countered bid was only reachable by finding the job again on
    the open board, where it looked like any other job nobody had answered.
    """
    # Polled every few seconds by every worker's app: load the bid, its job and
    # the service name, and nothing else the models would eager-load.
    profile_id = await db.scalar(select(WorkerProfile.id).where(WorkerProfile.user_id == user.id))
    if profile_id is None:
        return []

    rows = await db.scalars(
        select(Bid)
        .options(
            raiseload("*"),
            selectinload(Bid.job).options(raiseload("*"), selectinload(Job.service).raiseload("*")),
        )
        # Filtered in SQL, not after loading: bids left "open" on jobs that
        # closed long ago used to be fetched — fifty at a time — and dropped.
        .join(Job, Job.id == Bid.job_id)
        .where(
            Bid.worker_user_id == user.id,
            Bid.status.in_(OPEN_BID_STATUSES),
            Job.status == JobStatus.BIDDING,
        )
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
            .where(WorkerProfile.is_team.is_(False), WorkerProfile.user_id.in_(select(User.id).where(User.status == AccountStatus.ACTIVE)))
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
            # Nobody is offered themselves to hire.
            if c.worker.user_id != user.id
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
            .where(WorkerProfile.is_team.is_(False), WorkerProfile.user_id.in_(select(User.id).where(User.status == AccountStatus.ACTIVE)))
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
        # Nobody is offered themselves to hire.
        if c.worker.user_id != user.id
    ]


#: Steps that happen at the job, so need the worker's phone to be there.
_ON_SITE = {JobStatus.ARRIVED, JobStatus.IN_PROGRESS}
#: A location older than this does not prove where the worker is now.
_FRESH_LOCATION = timedelta(minutes=3)


def _assert_on_site(job: Job, payload) -> None:
    """
    "Arrived" and "started" need the worker within `arrival_radius_m` of the
    job's pin. Without this a worker could tick a job through to completed
    from home — and get paid for work never done.
    """
    worker = job.worker
    lat, lng = payload.lat, payload.lng
    if lat is not None and lng is not None:
        # The phone's reading at the tap is the best evidence; keep it as the
        # worker's live position too.
        worker.current_lat, worker.current_lng = lat, lng
        worker.location_updated_at = datetime.now(UTC)
    elif (
        worker.current_lat is not None
        and worker.location_updated_at is not None
        and datetime.now(UTC) - worker.location_updated_at <= _FRESH_LOCATION
    ):
        lat, lng = worker.current_lat, worker.current_lng
    else:
        raise HTTPException(
            status.HTTP_409_CONFLICT,
            "Turn on location so KAZI can confirm you are at the job",
        )
    limit_m = rules.cached().arrival_radius_m
    metres = haversine_km(lat, lng, job.address.lat, job.address.lng) * 1000
    if metres > limit_m:
        away = f"{metres / 1000:.1f} km" if metres >= 1000 else f"{round(metres, -1):.0f} m"
        raise HTTPException(
            status.HTTP_409_CONFLICT,
            f"You are {away} from the job. You can do this once you are there.",
        )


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

    # The only steps this endpoint takes, and only the assigned worker takes
    # them. Everything else has its own guarded path — being hired through an
    # accepted offer or bid, PAID through a captured payment, CANCELLED through
    # /cancel, DISPUTED through a dispute — so a participant can never, say,
    # mark a job paid without paying or push it back to MATCHING and strand
    # the worker on it.
    worker_steps = {
        JobStatus.WORKER_EN_ROUTE,
        JobStatus.ARRIVED,
        JobStatus.IN_PROGRESS,
        JobStatus.COMPLETED,
    }
    if payload.status not in worker_steps:
        raise HTTPException(status.HTTP_409_CONFLICT, "That change is not made here")
    if job.worker is None or job.worker.user_id != user.id:
        raise HTTPException(status.HTTP_403_FORBIDDEN, "Only the assigned worker can do that")
    if payload.status in _ON_SITE:
        _assert_on_site(job, payload)

    await advance_job(db, job, user, payload.status, payload.note)

    await db.commit()
    return job_out(
        await _reload_job(db, job.id), include_events=True, viewer_id=user.id
    )


async def advance_job(db, job: Job, user, new_status: JobStatus, note: str | None = None) -> None:
    """
    One step of the work — on the way, arrived, started, completed — with the
    customer told at each. Shared by a worker's own app and a staff member
    running a KAZI team job. The caller commits.
    """
    await _transition(db, job, new_status, user.id, note)

    # The customer is waiting at home: each step of the worker getting there
    # is news, and the moment it happens is when to hear it.
    first = (user.full_name or "Your worker").split(" ")[0]
    away = away_sw = ""
    if job.worker is not None and job.address is not None:
        km = haversine_km(job.worker.lat, job.worker.lng, job.address.lat, job.address.lng)
        away = f" — about {minutes_en(travel_minutes(km))} away"
        away_sw = f" — takriban dakika {travel_minutes(km)}"
    progress = {
        JobStatus.WORKER_EN_ROUTE: (
            f"{first} is on the way",
            f"{user.full_name} has set off for {job.task}{away}. Follow them on the map.",
            (f"{first} yuko njiani", f"{user.full_name} ameondoka kuja kwa {job.task}{away_sw}. Mfuatilie kwenye ramani."),
        ),
        JobStatus.ARRIVED: (
            f"{first} has arrived",
            f"{user.full_name} is at {job.address.label if job.address else 'your place'} for {job.task}.",
            (f"{first} amefika", f"{user.full_name} amefika kwa ajili ya {job.task}."),
        ),
        JobStatus.IN_PROGRESS: (
            "Work has started",
            f"{user.full_name} has started {job.task}.",
            ("Kazi imeanza", f"{user.full_name} ameanza {job.task}."),
        ),
    }
    if (news := progress.get(new_status)) is not None:
        await notifications.notify(
            db,
            user_id=job.customer_id,
            title=news[0],
            body=news[1],
            sw=news[2],
            channels=(NotificationChannel.IN_APP, NotificationChannel.PUSH),
            data={"job_id": job.id},
        )

    if new_status is JobStatus.COMPLETED:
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
            sw=("Kazi imekamilika", f"{job.task} imekamilika. Thibitisha na ulipe ili pesa zitolewe."),
            channels=(NotificationChannel.IN_APP, NotificationChannel.PUSH),
            data={"job_id": job.id},
        )


def _cancel_side(job: Job, user) -> str:
    if job.customer_id == user.id:
        return "customer"
    if job.worker is not None and job.worker.user_id == user.id:
        return "worker"
    return "staff"


@router.get("/{job_id}/cancel-reasons", response_model=list[CancelReasonOut])
async def cancel_reason_list(job_id: str, user: CurrentUser, db: DbSession) -> list[dict]:
    """The reasons this person can pick to cancel this job — theirs, not the other side's."""
    job = await _load_job(db, job_id)
    _assert_participant(job, user)
    return [
        {"code": r.code, "label_en": r.en, "label_sw": r.sw, "needs_note": r.needs_note}
        for r in cancel_reasons.for_side(_cancel_side(job, user))
    ]


@router.post("/{job_id}/cancel", response_model=JobOut)
async def cancel_job(job_id: str, payload: CancelIn, user: CurrentUser, db: DbSession) -> JobOut:
    """
    Cancel with a reason picked from the list (see `cancel-reasons`); "other"
    needs a few words. The other person is told why, in their language.
    """
    job = await _load_job(db, job_id)
    _assert_participant(job, user)
    if job.status not in CANCELLABLE:
        raise HTTPException(
            status.HTTP_409_CONFLICT,
            "This job can no longer be cancelled — open a dispute instead",
        )
    side = _cancel_side(job, user)
    if side == "staff":
        # Staff cancel from the console, which records its own reason.
        raise HTTPException(status.HTTP_403_FORBIDDEN, "Use the admin console to cancel this job")
    reason = cancel_reasons.find(side, payload.reason)
    if reason is None:
        raise HTTPException(status.HTTP_422_UNPROCESSABLE_CONTENT, "Pick a reason for cancelling")
    note = (payload.note or "").strip()
    if reason.needs_note and len(note) < 3:
        raise HTTPException(
            status.HTTP_422_UNPROCESSABLE_CONTENT, "Say in a few words why you are cancelling"
        )
    readable = note if reason.needs_note else (f"{reason.en} — {note}" if note else reason.en)
    readable_sw = note if reason.needs_note else (f"{reason.sw} — {note}" if note else reason.sw)

    await _transition(db, job, JobStatus.CANCELLED, user.id, readable)
    job.cancel_reason = readable
    job.cancel_code = reason.code
    job.cancelled_by = side
    dispatch.cancel_open_offers(job)

    # Free the worker again — a cancelled job must not hold them.
    if job.worker is not None and job.worker.availability is WorkerAvailability.BUSY:
        job.worker.availability = WorkerAvailability.AVAILABLE

    # Tell whoever did not cancel. A worker who walked away used to leave the
    # customer finding out only by looking at the job.
    if side == "customer" and job.worker is not None:
        await notifications.notify(
            db,
            user_id=job.worker.user_id,
            title="Job cancelled",
            body=f"The customer cancelled {job.task}: {readable}",
            sw=("Kazi imesitishwa", f"Mteja amesitisha {job.task}: {readable_sw}"),
            channels=(NotificationChannel.IN_APP, NotificationChannel.PUSH),
            data={"job_id": job.id, "kind": "job"},
        )
    elif side == "worker":
        name = job.worker.user.full_name.split()[0] if job.worker.user.full_name else "Your worker"
        await notifications.notify(
            db,
            user_id=job.customer_id,
            title=f"{name} cancelled",
            body=f"{name} cancelled {job.task}: {readable}. Post it again to find someone else.",
            sw=(
                f"{name} amesitisha",
                f"{name} amesitisha {job.task}: {readable_sw}. Ituma tena upate mwingine.",
            ),
            channels=(NotificationChannel.IN_APP, NotificationChannel.PUSH),
            data={"job_id": job.id, "kind": "job"},
        )
    await audit.record(
        db,
        actor_id=user.id,
        action="job.cancel",
        entity_type="job",
        entity_id=job.id,
        metadata={"reason": reason.code, "by": side},
    )
    await db.commit()
    return job_out(
        await _reload_job(db, job.id), include_events=True, viewer_id=user.id
    )


# --------------------------------------------------------------------------- bids


@router.get("/{job_id}/bids", response_model=list[BidOut])
async def list_bids(job_id: str, user: CurrentUser, db: DbSession) -> list[BidOut]:
    job = await db.scalar(_bids_query().where(Job.id == job_id))
    if job is None:
        raise HTTPException(status.HTTP_404_NOT_FOUND, "Job not found")
    # A worker considering the job asks too, to learn whether they have bid;
    # they get their own bids only, which before bidding is none.
    if not await _may_consider(db, job, user):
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
    job_id: str, payload: BidCreate, user: VerifiedUser, db: DbSession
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
    if job.group_id is not None:
        from app.api.v1.groups import holds_place

        if await holds_place(db, job, user.id):
            raise HTTPException(
                status.HTTP_409_CONFLICT, "You already have a place in this team request"
            )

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
        sw=("Bei mpya", f"{user.full_name} ametoa TSh {payload.amount:,} kwa {job.task}."),
        channels=(NotificationChannel.IN_APP, NotificationChannel.PUSH),
        data={"job_id": job.id},
    )
    # Both sides of the negotiation see it move at once.
    await realtime.publish(db, [job.customer_id, bid.worker_user_id], "bids", job_id=job.id)
    await db.commit()
    return bid_out(bid)


@router.post("/{job_id}/bids/{bid_id}/accept", response_model=JobOut)
async def accept_bid(job_id: str, bid_id: str, user: VerifiedUser, db: DbSession) -> JobOut:
    """
    Settle a bid: the job goes to its worker at the price on the table.

    The customer can accept any open bid. The worker can accept too, but only
    the customer's counter-offer — a deal needs both sides, and taking the
    other side's number is how a worker says yes without another round.
    """
    job = await _load_job(db, job_id)
    bid = next((b for b in job.bids if b.id == bid_id), None)
    is_customer = job.customer_id == user.id
    is_bidder = bid is not None and bid.worker_user_id == user.id
    if not (is_customer or is_bidder):
        raise HTTPException(status.HTTP_403_FORBIDDEN, "Not your job")
    if job.status is not JobStatus.BIDDING:
        raise HTTPException(status.HTTP_409_CONFLICT, "This job is not in bidding")

    if bid is None:
        raise HTTPException(status.HTTP_404_NOT_FOUND, "Bid not found")
    if bid.status not in OPEN_BID_STATUSES:
        raise HTTPException(status.HTTP_409_CONFLICT, "That bid is no longer open")
    if is_bidder and not is_customer and bid.status is not BidStatus.COUNTERED:
        # Their own price is already the offer; accepting it is the customer's.
        raise HTTPException(status.HTTP_409_CONFLICT, "Waiting for the customer to reply")

    profile = await db.scalar(
        select(WorkerProfile).where(WorkerProfile.user_id == bid.worker_user_id)
    )
    if profile is None:
        raise HTTPException(status.HTTP_409_CONFLICT, "That worker is no longer available")
    if is_bidder and profile.availability is WorkerAvailability.BUSY:
        # One job at a time: a worker already on a job cannot book a second.
        raise HTTPException(
            status.HTTP_409_CONFLICT, "Finish your current job before taking another"
        )

    # The agreed price is whatever is on the table now, which after a
    # negotiation is the customer's counter rather than the opening bid.
    settled = (
        bid.counter_amount
        if bid.status is BidStatus.COUNTERED and bid.counter_amount is not None
        else bid.amount
    )
    bid.status = BidStatus.ACCEPTED
    dispatch.cancel_open_offers(job)
    # In a team request the other offers are still wanted — for the next open
    # place in the same kind of work — rather than turned down.
    next_place = None
    if job.group_id is not None:
        from app.api.v1.groups import next_open_place

        next_place = await next_open_place(db, job)
    moving: list[str] = []
    for other in job.bids:
        if other.id != bid.id and other.status in OPEN_BID_STATUSES:
            if next_place is not None:
                moving.append(other.id)
            else:
                other.status = BidStatus.REJECTED

    # Before the transition below: leaving BIDDING closes every bid still on
    # this place, and these are moving on, not closing.
    if moving:
        await db.execute(update(Bid).where(Bid.id.in_(moving)).values(job_id=next_place.id))
        await realtime.publish(
            db,
            list({b.worker_user_id for b in job.bids if b.id in moving}),
            "bids",
            job_id=next_place.id,
        )
    job.worker_id = profile.id
    job.agreed_price = settled
    profile.availability = WorkerAvailability.BUSY
    await _transition(db, job, JobStatus.WORKER_SELECTED, user.id, f"Accepted bid {bid.id}")

    if is_customer:
        await notifications.notify(
            db,
            user_id=bid.worker_user_id,
            title="Bid accepted",
            body=f"You won {job.task}. Head to {job.address.line1}.",
            sw=("Bei imekubaliwa", f"Umepata {job.task}. Nenda {job.address.line1}."),
            channels=(NotificationChannel.IN_APP, NotificationChannel.PUSH),
            data={"job_id": job.id},
        )
    else:
        first = (user.full_name or "Your worker").split(" ")[0]
        await notifications.notify(
            db,
            user_id=job.customer_id,
            title=f"{first} accepted your price",
            body=f"{user.full_name} will do {job.task} for TSh {settled:,}.",
            sw=(
                f"{first} amekubali bei yako",
                f"{user.full_name} atafanya {job.task} kwa TSh {settled:,}.",
            ),
            channels=(NotificationChannel.IN_APP, NotificationChannel.PUSH),
            data={"job_id": job.id},
        )
    await audit.record(
        db,
        actor_id=user.id,
        action="job.accept_bid",
        entity_type="job",
        entity_id=job.id,
        metadata={
            "bid_id": bid.id,
            "amount": settled,
            "rounds": bid.rounds,
            "by": "customer" if is_customer else "worker",
        },
    )
    # Both sides of the negotiation see it move at once.
    await realtime.publish(db, [job.customer_id, bid.worker_user_id], "bids", job_id=job.id)
    await db.commit()
    return job_out(
        await _reload_job(db, job.id), include_events=True, viewer_id=user.id
    )


async def _request_hire(db, job: Job, worker_id: str, user: User) -> WorkerProfile:
    """
    Sends a hire request to the worker the customer picked.

    The worker is not booked on the customer's say-so: they get a request
    showing the job, the place and the pay, and the job is theirs only once they
    accept it. Availability and skill are still checked up front, so a customer
    is never left waiting on someone who could not have said yes.
    """
    profile = await db.scalar(
        select(WorkerProfile)
        .options(
            selectinload(WorkerProfile.user),
            selectinload(WorkerProfile.skills),
            selectinload(WorkerProfile.price_items),
        )
        .where(WorkerProfile.id == worker_id)
    )
    # A staff team is not hired by name; staff choose the jobs they take.
    if profile is None or profile.is_team:
        raise HTTPException(status.HTTP_404_NOT_FOUND, "Worker not found")
    if profile.user_id == job.customer_id:
        raise HTTPException(status.HTTP_409_CONFLICT, "You cannot hire yourself")
    if profile.availability is not WorkerAvailability.AVAILABLE:
        raise HTTPException(status.HTTP_409_CONFLICT, "That worker is not available")
    # Without this a customer could hire a plumber for a cleaning job: the
    # matching engine enforces skills, but a direct hire bypasses it.
    if not any(sk.service_id == job.service_id for sk in profile.skills):
        raise HTTPException(
            status.HTTP_409_CONFLICT,
            f"{profile.user.full_name} does not offer {job.service.name_en}",
        )

    await dispatch.expire_stale_offers(db, job)
    if any(o.worker_id == profile.id for o in job.offers):
        raise HTTPException(
            status.HTTP_409_CONFLICT,
            f"{profile.user.full_name} has already been asked about this job",
        )
    pending = dispatch.active_offer(job)
    if pending is not None and pending.direct:
        raise HTTPException(
            status.HTTP_409_CONFLICT,
            f"You already asked {pending.worker.user.full_name} — wait for their answer",
        )
    # A named request replaces whatever automatic dispatch had out.
    dispatch.cancel_open_offers(job)

    await dispatch.request_worker(db, job, profile)
    db.add(
        JobEvent(
            job_id=job.id,
            status=job.status,
            actor_id=user.id,
            note=f"Hire request sent to {profile.user.full_name}",
        )
    )
    await audit.record(
        db,
        actor_id=user.id,
        action="job.hire_request",
        entity_type="job",
        entity_id=job.id,
        metadata={"worker_id": profile.id},
    )
    return profile


@router.post("/{job_id}/assign/{worker_id}", response_model=JobOut)
async def assign_worker(job_id: str, worker_id: str, user: VerifiedUser, db: DbSession) -> JobOut:
    """Hire request: ask one chosen worker to take the job at their quoted price."""
    job = await _load_job(db, job_id)
    if job.customer_id != user.id:
        raise HTTPException(status.HTTP_403_FORBIDDEN, "Not your job")
    if job.status not in {JobStatus.MATCHING, JobStatus.BIDDING}:
        raise HTTPException(status.HTTP_409_CONFLICT, "This job already has a worker")

    await _request_hire(db, job, worker_id, user)
    await db.commit()
    return job_out(
        await _reload_job(db, job.id), include_events=True, viewer_id=user.id
    )


# --------------------------------------------------------------------------- messages


#: Who is typing in which conversation, and when they last pressed a key.
#: In memory on purpose: it is a few seconds of presence, worthless after a
#: restart, and not worth a write per keystroke. (Several API processes would
#: each hold their own — fine for a hint, and the place to swap in Redis.)
_typing: dict[str, dict[str, datetime]] = {}
TYPING_FOR = timedelta(seconds=5)


def _prune_typing() -> None:
    """Forgets typing older than it could matter, so the map does not grow
    with every conversation that ever happened."""
    cutoff = datetime.now(UTC) - TYPING_FOR
    for job_id in list(_typing):
        people = {who: at for who, at in _typing[job_id].items() if at >= cutoff}
        if people:
            _typing[job_id] = people
        else:
            del _typing[job_id]


async def _conversation(db, job: Job, user, *, mark_read: bool = True) -> list[MessageOut]:
    rows = list(
        await db.scalars(
            select(Message)
            .options(selectinload(Message.sender))
            .where(Message.job_id == job.id)
            .order_by(Message.created_at)
        )
    )
    is_customer = job.customer_id == user.id
    is_worker = job.worker is not None and job.worker.user_id == user.id
    # A worker who took over after a no-show reads from when they were hired,
    # not the customer's conversation with the person before them.
    if is_worker and job.accepted_at is not None:
        rows = [m for m in rows if m.created_at >= job.accepted_at]
    # Opening the conversation is reading it — for the two people in it. A
    # staff member looking in must not make it say "Seen" to the sender.
    now = datetime.now(UTC)
    party = is_customer or is_worker
    unread = [m for m in rows if mark_read and party and m.sender_id != user.id and m.read_at is None]
    for m in unread:
        m.read_at = now
    if unread:
        await db.commit()
    return [message_out(m) for m in rows]


@router.get("/{job_id}/messages", response_model=list[MessageOut])
async def list_messages(
    job_id: str, user: CurrentUser, db: DbSession, peek: bool = False
) -> list[MessageOut]:
    """
    The conversation. Reading it marks the other side's messages seen, unless
    `peek` — for an unread badge, which must not mark them read by counting.
    """
    job = await _load_job(db, job_id)
    _assert_participant(job, user)
    return await _conversation(db, job, user, mark_read=not peek)


@router.get("/{job_id}/chat", response_model=ChatOut)
async def chat(job_id: str, user: CurrentUser, db: DbSession) -> ChatOut:
    """The conversation plus the other side's typing, in one poll."""
    job = await _load_job(db, job_id)
    _assert_participant(job, user)
    messages = await _conversation(db, job, user)
    cutoff = datetime.now(UTC) - TYPING_FOR
    typing = any(
        who != user.id and at >= cutoff for who, at in _typing.get(job.id, {}).items()
    )
    return ChatOut(messages=messages, typing=typing)


@router.post("/{job_id}/typing", status_code=status.HTTP_204_NO_CONTENT)
async def typing(job_id: str, user: CurrentUser, db: DbSession) -> None:
    """Marks this person as typing in the job's conversation for a few seconds."""
    job = await _load_job(db, job_id)
    _assert_participant(job, user)
    if job.customer_id != user.id and not (job.worker and job.worker.user_id == user.id):
        return  # staff looking in are not part of the conversation
    _prune_typing()
    _typing.setdefault(job.id, {})[user.id] = datetime.now(UTC)
    # Pushed to the other person straight away; the map above stays for apps
    # still on the slow poll. (Several API processes each have their own map,
    # so the push is what makes typing reliable.)
    other = job.worker.user_id if job.customer_id == user.id and job.worker else job.customer_id
    await realtime.publish(db, [other], "typing", job_id=job.id)
    await db.commit()


@router.post("/{job_id}/messages", response_model=MessageOut, status_code=status.HTTP_201_CREATED)
async def send_message(
    job_id: str, payload: MessageIn, user: CurrentUser, db: DbSession
) -> MessageOut:
    job = await _load_job(db, job_id)
    _assert_participant(job, user)

    message = Message(job_id=job.id, sender_id=user.id, body=payload.body)
    db.add(message)
    _typing.get(job.id, {}).pop(user.id, None)

    recipient = job.worker.user_id if job.customer_id == user.id and job.worker else job.customer_id
    if recipient != user.id:
        await notifications.notify(
            db,
            user_id=recipient,
            title=f"Message from {user.full_name}",
            body=payload.body[:120],
            sw=(f"Ujumbe kutoka kwa {user.full_name}", payload.body[:120]),
            channels=(NotificationChannel.IN_APP, NotificationChannel.PUSH),
            data={"job_id": job.id},
        )
    # Both people in the conversation, on every device they have open.
    await realtime.publish(db, [job.customer_id, recipient, user.id], "chat", job_id=job.id)
    await db.commit()
    reloaded = await db.scalar(
        select(Message).options(selectinload(Message.sender)).where(Message.id == message.id)
    )
    assert reloaded is not None
    return message_out(reloaded)


# --------------------------------------------------------------------------- dispatch offers

#: Jobs that count towards a customer's record.
DONE_STATUSES = (JobStatus.COMPLETED, JobStatus.PAYMENT_PENDING, JobStatus.PAID)


@router.get("/offers/mine", response_model=list[OfferOut])
async def my_offers(user: CurrentUser, db: DbSession) -> list[OfferOut]:
    """
    Requests waiting on this worker's answer — hire requests first, since a
    customer chose them by name, then dispatch offers, newest first.
    """
    profile = await db.scalar(select(WorkerProfile).where(WorkerProfile.user_id == user.id))
    if profile is None:
        return []

    # Asking is the proof of listening: dispatch only offers instant jobs to
    # workers who have asked recently, so an offer is never spent on a phone
    # in a pocket with the app closed.
    # Written at most every 20 seconds, not on every 5-second poll: freshness
    # within the 60-second listening window is all dispatch needs.
    now = datetime.now(UTC)
    if profile.listening_at is None or now - profile.listening_at > timedelta(seconds=20):
        profile.listening_at = now
        await db.commit()

    rows = list(
        await db.scalars(
            select(JobOffer)
            .options(
                selectinload(JobOffer.worker).selectinload(WorkerProfile.user),
                selectinload(JobOffer.job),
            )
            .where(
                JobOffer.worker_id == profile.id,
                JobOffer.status == OfferStatus.OFFERED,
                JobOffer.expires_at > datetime.now(UTC),
            )
            .order_by(JobOffer.direct.desc(), JobOffer.offered_at.desc())
        )
    )
    # A job that has since found its worker or been cancelled is not a request.
    rows = [o for o in rows if o.job.status in {JobStatus.MATCHING, JobStatus.BIDDING}]

    # How many jobs each customer has had done here: a first-timer and a
    # regular look the same in a name alone.
    customers = {o.job.customer_id for o in rows}
    history: dict[str, int] = {}
    if customers:
        counted = await db.execute(
            select(Job.customer_id, func.count(Job.id))
            .where(Job.customer_id.in_(customers), Job.status.in_(DONE_STATUSES))
            .group_by(Job.customer_id)
        )
        history = dict(counted.all())
    return [offer_out(o, history.get(o.job.customer_id, 0)) for o in rows]


@router.get("/{job_id}/offer", response_model=OfferOut | None)
async def current_offer(job_id: str, user: CurrentUser, db: DbSession) -> OfferOut | None:
    """The offer currently out on this job, so the customer can watch it run."""
    job = await _load_job(db, job_id)
    _assert_participant(job, user)
    # A hire request can sit on a bidding job, which dispatch does not tend:
    # time it out here so the customer hears when it lapses.
    if job.status is JobStatus.BIDDING and await dispatch.expire_stale_offers(db, job):
        await db.commit()
    offer = dispatch.active_offer(job)
    return offer_out(offer) if offer else None


@router.post("/{job_id}/offer/accept", response_model=JobOut)
async def accept_offer(job_id: str, user: VerifiedUser, db: DbSession) -> JobOut:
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
    # A dispatch offer only exists on an instant job; a hire request can also
    # be sent on a job that is collecting bids.
    if job.status is not JobStatus.MATCHING and not (
        offer.direct and job.status is JobStatus.BIDDING
    ):
        raise HTTPException(status.HTTP_409_CONFLICT, "This job already has a worker")
    if profile.availability is not WorkerAvailability.AVAILABLE:
        raise HTTPException(
            status.HTTP_409_CONFLICT, "Finish or go available before taking another job"
        )

    now = datetime.now(UTC)
    dispatch.cancel_open_offers(job)
    offer.status = OfferStatus.ACCEPTED
    offer.responded_at = now
    # Taking a hire request settles the job, so the bids still open lose.
    for bid in job.bids:
        if bid.status in OPEN_BID_STATUSES:
            bid.status = BidStatus.REJECTED

    job.worker_id = profile.id
    job.agreed_price = offer.quoted_price
    profile.availability = WorkerAvailability.BUSY
    await _transition(
        db,
        job,
        JobStatus.WORKER_SELECTED,
        user.id,
        "Hire request accepted" if offer.direct else "Dispatch offer accepted",
    )

    await notifications.notify(
        db,
        user_id=job.customer_id,
        # Accepted, not "on the way": they have said yes, and the customer
        # hears again when the trip actually starts.
        title=(
            f"{user.full_name.split(' ')[0]} accepted your request"
            if offer.direct
            else f"{user.full_name.split(' ')[0]} accepted your job"
        ),
        body=(
            f"{user.full_name} accepted {job.task}. They are about "
            f"{minutes_en(offer.eta_minutes)} away and will set off shortly."
        ),
        sw=(
            f"{user.full_name.split(' ')[0]} amekubali "
            + ("ombi lako" if offer.direct else "kazi yako"),
            f"{user.full_name} amekubali {job.task}. Yuko takriban dakika "
            f"{offer.eta_minutes} mbali na ataondoka hivi punde.",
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
    if offer.direct:
        await dispatch.tell_customer_no(db, job, offer, declined=True)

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
    job_id: str, bid_id: str, payload: CounterIn, user: VerifiedUser, db: DbSession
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
        title_sw = "Bei mpya imependekezwa"
    else:
        # The worker revises their own price; the customer's counter is cleared
        # so the live number is unambiguous.
        bid.amount = payload.amount
        bid.counter_amount = None
        bid.counter_note = None
        bid.status = BidStatus.REVISED
        recipient = job.customer_id
        title = "Worker revised their price"
        title_sw = "Mfanyakazi amebadilisha bei"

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
        sw=(title_sw, f"{job.task}: TSh {payload.amount:,}" + (f" — {payload.note}" if payload.note else "")),
        channels=(NotificationChannel.IN_APP, NotificationChannel.PUSH),
        data={"job_id": job.id, "bid_id": bid.id},
    )
    # Both sides of the negotiation see it move at once.
    await realtime.publish(db, [job.customer_id, bid.worker_user_id], "bids", job_id=job.id)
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
        sw=("Bei imefungwa", f"{job.task}: upande mwingine haukuendelea."),
        channels=(NotificationChannel.IN_APP,),
        data={"job_id": job.id},
    )
    # Both sides of the negotiation see it move at once.
    await realtime.publish(db, [job.customer_id, bid.worker_user_id], "bids", job_id=job.id)
    await db.commit()
    return bid_out(bid)
