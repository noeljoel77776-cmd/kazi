from datetime import UTC, datetime, timedelta
from zoneinfo import ZoneInfo

from fastapi import APIRouter, HTTPException, Query, status
from sqlalchemy import func, select
from sqlalchemy.orm import selectinload

from app.api.serializers import review_out, verification_out, worker_public
from app.api.v1.media import claim, load as load_media
from app.core.deps import CurrentUser, DbSession, VerifiedUser, VerifiedWorker, ViewerId, WorkerUser
from app.models import Bid, Complaint, Job, Review, Service, User, VerificationRequest, WorkerPriceItem, WorkerProfile, WorkerSkill
from app.models.enums import (
    AccountStatus,
    OPEN_BID_STATUSES,
    ComplaintStatus,
    JobStatus,
    MediaKind,
    ReviewStatus,
    Role,
    VerificationStatus,
    WorkerAvailability,
)
from app.schemas import (
    AvailabilityIn,
    LocationIn,
    PriceItemIn,
    ReviewOut,
    VerificationOut,
    VerificationSubmitIn,
    SkillsIn,
    WorkerProfilePatch,
    WorkerProfileIn,
    WorkerPublic,
    WorkerRecord,
)
from app.services import audit, realtime
from app.services.geo import eta_minutes, haversine_km

_EAT = ZoneInfo("Africa/Dar_es_Salaam")

router = APIRouter(prefix="/workers", tags=["workers"])


def _loaded():
    return (
        select(WorkerProfile)
        .options(
            selectinload(WorkerProfile.user),
            selectinload(WorkerProfile.skills).selectinload(WorkerSkill.service),
            selectinload(WorkerProfile.price_items),
        )
    )


@router.get("", response_model=list[WorkerPublic])
async def browse_workers(
    db: DbSession,
    viewer_id: ViewerId,
    lat: float | None = None,
    lng: float | None = None,
    service: str | None = Query(default=None, description="Service slug"),
    verified_only: bool = False,
    q: str | None = Query(default=None, max_length=80, description="Name or headline"),
    available_now: bool = False,
    min_rating: float = Query(default=0, ge=0, le=5),
    max_km: float | None = Query(default=None, gt=0, le=100),
    sort: str = Query(default="nearest", pattern="^(nearest|rating|price|jobs)$"),
    limit: int = Query(default=20, le=100),
) -> list[WorkerPublic]:
    """
    Public worker directory.

    Filters a customer chooses by — free now, verified, well rated, close by,
    a name — and the order they want to compare in.

    Returns the customer-facing projection only: reputation, skills and prices.
    Identity documents and identity numbers are never part of this response.
    """
    # Staff "KAZI Team" profiles are never browsed; staff offer them on a job.
    stmt = _loaded().where(
        WorkerProfile.availability != WorkerAvailability.OFFLINE,
        WorkerProfile.is_team.is_(False),
        # A suspended worker is not offered to anyone.
        WorkerProfile.user_id.in_(select(User.id).where(User.status == AccountStatus.ACTIVE)),
    )
    if viewer_id is not None:
        # Nobody is offered themselves to hire.
        stmt = stmt.where(WorkerProfile.user_id != viewer_id)
    if verified_only:
        stmt = stmt.where(WorkerProfile.verification.is_not(None))
    if available_now:
        stmt = stmt.where(WorkerProfile.availability == WorkerAvailability.AVAILABLE)
    if min_rating:
        stmt = stmt.where(WorkerProfile.rating >= min_rating)

    # Wide enough that the filters below, done in Python, do not run out of
    # rows before they run out of matching workers.
    rows = list(await db.scalars(stmt.order_by(WorkerProfile.rating.desc()).limit(2000)))
    if q and q.strip():
        needle = q.strip().lower()
        rows = [
            w for w in rows
            if needle in (w.user.full_name if w.user else "").lower()
            or needle in (w.headline or "").lower()
            or any(needle in (s.service.name_en or "").lower() or needle in (s.service.name_sw or "").lower() for s in w.skills if s.service)
        ]

    svc: Service | None = None
    if service:
        svc = await db.scalar(select(Service).where(Service.slug == service))
        if svc is None:
            raise HTTPException(status.HTTP_404_NOT_FOUND, "Unknown service")
        rows = [w for w in rows if any(s.service_id == svc.id for s in w.skills)]

    results: list[WorkerPublic] = []
    for worker in rows:
        distance = None
        eta = None
        if lat is not None and lng is not None:
            distance = round(haversine_km(worker.lat, worker.lng, lat, lng), 2)
            if distance > worker.service_radius_km:
                continue
            if max_km is not None and distance > max_km:
                continue
            eta = eta_minutes(distance)

        # With a service chosen, quote what this worker charges for it, so the
        # customer can compare prices on the map before posting anything.
        quote: int | None = None
        if svc is not None:
            listed = next(
                (p.amount for p in worker.price_items if p.service_id == svc.id), None
            )
            quote = listed if listed is not None else svc.base_price

        results.append(
            worker_public(
                worker, distance_km=distance, eta_minutes=eta, quoted_price=quote
            )
        )

    far = 1e9

    def km(w: WorkerPublic) -> float:
        # Explicitly None, not falsy: a worker 0.0 km away is the nearest.
        return far if w.distance_km is None else w.distance_km

    if sort == "rating":
        results.sort(key=lambda w: (-w.rating, -w.rating_count, km(w)))
    elif sort == "price":
        # Unpriced workers last: "on request" is not cheaper than a number.
        results.sort(key=lambda w: (w.quoted_price is None, w.quoted_price or 0, km(w)))
    elif sort == "jobs":
        results.sort(key=lambda w: (-w.completed_jobs, km(w)))
    elif lat is not None and lng is not None:
        results.sort(key=lambda w: (w.distance_km if w.distance_km is not None else far))
    else:
        results.sort(key=lambda w: w.rating, reverse=True)
    return results[:limit]


@router.get("/me", response_model=WorkerPublic | None)
async def my_worker_profile(user: CurrentUser, db: DbSession) -> WorkerPublic | None:
    """
    The caller's own worker profile, or null if they have not registered as one.

    Null rather than 404: "are you a worker yet" is the question the account
    screen asks on every load, and a missing profile is an ordinary answer to
    it, not an error worth handling separately in each client.
    """
    profile = await db.scalar(_loaded().where(WorkerProfile.user_id == user.id))
    return worker_public(profile) if profile else None


@router.get("/me/earnings")
async def my_earnings(user: CurrentUser, db: DbSession) -> dict:
    """
    What a worker has made: this week, this month, all time, what KAZI still
    owes them and what it has already sent — and the jobs behind the numbers.

    Money is counted from captured payments (what the customer actually paid,
    less KAZI's fee). Refunded jobs are listed but count for nothing.
    """

    from app.models import Job, Payment, PaymentMethod, Settlement
    from app.models.enums import PaymentStatus

    profile = await db.scalar(select(WorkerProfile).where(WorkerProfile.user_id == user.id))
    if profile is None:
        raise HTTPException(status.HTTP_404_NOT_FOUND, "Create a worker profile first")

    rows = (
        await db.execute(
            select(Payment, Job, Settlement)
            .join(Job, Job.id == Payment.job_id)
            .outerjoin(Settlement, Settlement.payment_id == Payment.id)
            .where(Job.worker_id == profile.id)
            .order_by(Payment.captured_at.desc().nullslast(), Payment.authorized_at.desc().nullslast())
            .limit(200)
        )
    ).all()

    # Weeks and months as a worker in Tanzania lives them: Monday starts at
    # midnight in Dar es Salaam, three hours before it does in UTC, so a job
    # paid late on Sunday night UTC belongs to the new week.
    now = datetime.now(_EAT)
    week_start = (now - timedelta(days=now.weekday())).replace(hour=0, minute=0, second=0, microsecond=0)
    month_start = now.replace(day=1, hour=0, minute=0, second=0, microsecond=0)
    earned = {"week": 0, "month": 0, "all": 0}
    owed = paid_out = 0
    jobs = []
    for payment, job, settlement in rows:
        counts = payment.status in (PaymentStatus.CAPTURED, PaymentStatus.SETTLED) and payment.refunded_at is None
        when = payment.captured_at or payment.authorized_at or job.created_at
        if counts:
            earned["all"] += payment.worker_payout
            if when and when >= month_start:
                earned["month"] += payment.worker_payout
            if when and when >= week_start:
                earned["week"] += payment.worker_payout
            if settlement is not None and settlement.settled_at is not None:
                paid_out += settlement.amount
            else:
                owed += payment.worker_payout
        jobs.append(
            {
                "job_id": job.id,
                "task": job.task,
                "date": when.isoformat() if when else None,
                "price": payment.amount,
                # Their commission only (zero on KAZI Pro) — not the customer's fee.
                "fee": payment.amount - payment.worker_payout,
                "take_home": payment.worker_payout,
                # paid out / on its way / refunded: the one word the row needs.
                "state": "refunded" if payment.refunded_at or payment.status is PaymentStatus.REFUNDED
                else ("paid_out" if settlement is not None and settlement.settled_at is not None
                      else ("owed" if counts else payment.status.value)),
                "paid_out_at": settlement.settled_at.isoformat() if settlement is not None and settlement.settled_at else None,
            }
        )

    payout_to = await db.scalar(
        select(PaymentMethod).where(PaymentMethod.user_id == user.id).order_by(PaymentMethod.is_default.desc()).limit(1)
    )
    return {
        "earned_week": earned["week"],
        "earned_month": earned["month"],
        "earned_all": earned["all"],
        "owed": owed,
        "paid_out": paid_out,
        "completed_jobs": profile.completed_jobs,
        "payout_to": f"{payout_to.label} {payout_to.masked_ref}" if payout_to else None,
        "jobs": jobs,
    }


@router.get("/{worker_id}", response_model=WorkerPublic)
async def get_worker(worker_id: str, db: DbSession) -> WorkerPublic:
    worker = await db.scalar(_loaded().where(WorkerProfile.id == worker_id))
    if worker is None:
        raise HTTPException(status.HTTP_404_NOT_FOUND, "Worker not found")
    out = worker_public(worker)
    out.record = await _record(db, worker)
    return out


async def _record(db, worker: WorkerProfile) -> WorkerRecord:
    """How many jobs this worker took, finished, and walked away from; how often reported."""
    by_worker = await db.scalar(
        select(func.count())
        .select_from(Job)
        .where(
            Job.worker_id == worker.id,
            Job.status == JobStatus.CANCELLED,
            Job.cancelled_by == "worker",
        )
    )
    in_progress = await db.scalar(
        select(func.count())
        .select_from(Job)
        .where(Job.worker_id == worker.id, Job.status.in_(_UNDER_WAY))
    )
    reports = await db.scalar(
        select(func.count())
        .select_from(Complaint)
        .where(
            Complaint.subject_id == worker.user_id,
            Complaint.status != ComplaintStatus.DISMISSED,
        )
    )
    completed = worker.completed_jobs or 0
    no_shows = worker.no_show_count or 0
    cancelled = int(by_worker or 0)
    return WorkerRecord(
        taken=completed + cancelled + no_shows + int(in_progress or 0),
        completed=completed,
        not_completed=cancelled + no_shows,
        cancelled_by_worker=cancelled,
        no_shows=no_shows,
        in_progress=int(in_progress or 0),
        reports=int(reports or 0),
        member_since=worker.user.created_at,
    )


#: Hired and not yet finished.
_UNDER_WAY = (
    JobStatus.WORKER_SELECTED,
    JobStatus.WORKER_EN_ROUTE,
    JobStatus.ARRIVED,
    JobStatus.IN_PROGRESS,
)


@router.get("/{worker_id}/reviews", response_model=list[ReviewOut])
async def worker_reviews(worker_id: str, db: DbSession) -> list[ReviewOut]:
    worker = await db.get(WorkerProfile, worker_id)
    if worker is None:
        raise HTTPException(status.HTTP_404_NOT_FOUND, "Worker not found")
    rows = await db.scalars(
        select(Review)
        .where(Review.subject_id == worker.user_id, Review.status == ReviewStatus.PUBLISHED)
        .order_by(Review.created_at.desc())
        .limit(50)
    )
    return [review_out(r) for r in rows]


# --------------------------------------------------------------------------- worker self-service


@router.post("/me/profile", response_model=WorkerPublic)
async def upsert_my_profile(
    payload: WorkerProfileIn, user: VerifiedUser, db: DbSession
) -> WorkerPublic:
    """
    Creates or updates the caller's worker profile.

    Registering as a worker grants the WORKER role but no verification level —
    that is an agent decision, made against submitted documents.
    """
    profile = await db.scalar(_loaded().where(WorkerProfile.user_id == user.id))
    if profile is None:
        profile = WorkerProfile(
            user_id=user.id,
            headline=payload.headline,
            bio=payload.bio,
            base_lat=payload.base_lat,
            base_lng=payload.base_lng,
            service_radius_km=payload.service_radius_km,
        )
        db.add(profile)
        # Populate the collections in memory. They are unset on an object built
        # in Python, so the skill reconciliation below would lazy-load them —
        # and a lazy load inside an async request raises MissingGreenlet, which
        # made registering a brand new worker fail with a 500 every time.
        profile.skills = []
        profile.price_items = []
        if not user.has_role(Role.WORKER):
            user.roles = [*user.roles, Role.WORKER.value]
        await db.flush()
    else:
        profile.headline = payload.headline
        profile.bio = payload.bio
        profile.base_lat = payload.base_lat
        profile.base_lng = payload.base_lng
        profile.service_radius_km = payload.service_radius_km

    if payload.service_slugs:
        services = list(
            await db.scalars(select(Service).where(Service.slug.in_(payload.service_slugs)))
        )
        found = {s.slug for s in services}
        missing = set(payload.service_slugs) - found
        if missing:
            raise HTTPException(
                status.HTTP_400_BAD_REQUEST, f"Unknown services: {', '.join(sorted(missing))}"
            )
        existing = {s.service_id for s in profile.skills}
        for svc in services:
            if svc.id not in existing:
                # Appended through the relationship, not `db.add`: the
                # collection cascades delete-orphan, so a skill the collection
                # does not know about is deleted again on flush.
                profile.skills.append(WorkerSkill(service_id=svc.id))

    await db.commit()
    refreshed = await db.scalar(_loaded().where(WorkerProfile.id == profile.id))
    assert refreshed is not None
    return worker_public(refreshed)


@router.patch("/me/profile", response_model=WorkerPublic)
async def edit_my_profile(
    payload: WorkerProfilePatch, user: VerifiedWorker, db: DbSession
) -> WorkerPublic:
    """Edit the headline, about text or travel distance without resending the rest."""
    profile = await db.scalar(_loaded().where(WorkerProfile.user_id == user.id))
    if profile is None:
        raise HTTPException(status.HTTP_404_NOT_FOUND, "Set up your work profile first")
    changes = payload.model_dump(exclude_unset=True)
    if "headline" in changes and changes["headline"] is not None:
        profile.headline = changes["headline"].strip()
    if "bio" in changes:
        profile.bio = (changes["bio"] or "").strip() or None
    if changes.get("service_radius_km") is not None:
        profile.service_radius_km = changes["service_radius_km"]
    await db.commit()
    refreshed = await db.scalar(_loaded().where(WorkerProfile.id == profile.id))
    assert refreshed is not None
    return worker_public(refreshed)


#: A worker on the way: their customer is watching the map.
_TRAVELLING = {JobStatus.WORKER_SELECTED, JobStatus.WORKER_EN_ROUTE, JobStatus.ARRIVED}


#: Jobs a worker is still on: a skill cannot be dropped from under one.
_LIVE_JOB_STATUSES = {
    JobStatus.WORKER_SELECTED,
    JobStatus.WORKER_EN_ROUTE,
    JobStatus.ARRIVED,
    JobStatus.IN_PROGRESS,
}


@router.put("/me/skills", response_model=WorkerPublic)
async def set_my_skills(payload: SkillsIn, user: VerifiedWorker, db: DbSession) -> WorkerPublic:
    """
    Sets the services a worker offers — add a trade, drop one.

    A new skill starts unverified: it gets the worker matching jobs straight
    away, but the tick customers trust appears only once KAZI has checked it.
    A skill they are mid-job in, or have an open bid on, cannot be dropped —
    the customer is relying on it.
    """
    profile = await db.scalar(_loaded().where(WorkerProfile.user_id == user.id))
    if profile is None:
        raise HTTPException(status.HTTP_404_NOT_FOUND, "Set up your work profile first")

    wanted = list(dict.fromkeys(payload.service_slugs))
    services = list(await db.scalars(select(Service).where(Service.slug.in_(wanted))))
    missing = set(wanted) - {s.slug for s in services}
    if missing:
        raise HTTPException(
            status.HTTP_400_BAD_REQUEST, f"Unknown services: {', '.join(sorted(missing))}"
        )
    keep = {s.id for s in services}

    dropping = [k for k in profile.skills if k.service_id not in keep]
    if dropping:
        drop_ids = {k.service_id for k in dropping}
        busy_job = await db.scalar(
            select(Job.service_id).where(
                Job.worker_id == profile.id,
                Job.status.in_(_LIVE_JOB_STATUSES),
                Job.service_id.in_(drop_ids),
            )
        )
        open_bid = await db.scalar(
            select(Job.service_id)
            .join(Bid, Bid.job_id == Job.id)
            .where(
                Bid.worker_user_id == user.id,
                Bid.status.in_(OPEN_BID_STATUSES),
                Job.service_id.in_(drop_ids),
            )
        )
        blocked = busy_job or open_bid
        if blocked:
            name = next(k.service.name_en for k in dropping if k.service_id == blocked)
            raise HTTPException(
                status.HTTP_409_CONFLICT,
                f"Finish your {name} work first — you have a job or an open bid in it",
            )
        for k in dropping:
            profile.skills.remove(k)

    have = {k.service_id for k in profile.skills}
    added = [s for s in services if s.id not in have]
    for svc in added:
        profile.skills.append(WorkerSkill(service_id=svc.id, verified=False))

    if added or dropping:
        await audit.record(
            db,
            actor_id=user.id,
            action="worker.skills",
            entity_type="worker",
            entity_id=profile.id,
            metadata={
                "added": [s.slug for s in added],
                "removed": [k.service.slug for k in dropping],
            },
        )
    await db.commit()
    refreshed = await db.scalar(_loaded().where(WorkerProfile.id == profile.id))
    assert refreshed is not None
    return worker_public(refreshed)


@router.patch("/me/availability", response_model=WorkerPublic)
async def set_availability(
    payload: AvailabilityIn, user: VerifiedWorker, db: DbSession
) -> WorkerPublic:
    profile = await db.scalar(_loaded().where(WorkerProfile.user_id == user.id))
    if profile is None:
        raise HTTPException(status.HTTP_404_NOT_FOUND, "Create a worker profile first")
    profile.availability = payload.availability
    await db.commit()
    return worker_public(profile)


@router.patch("/me/location", status_code=status.HTTP_204_NO_CONTENT)
async def update_location(payload: LocationIn, user: WorkerUser, db: DbSession) -> None:
    """
    Live position, used for dispatch and for the customer's tracking map.

    Only shared while the worker is available or on an active job — the client
    stops sending it otherwise.
    """
    profile = await db.scalar(select(WorkerProfile).where(WorkerProfile.user_id == user.id))
    if profile is None:
        raise HTTPException(status.HTTP_404_NOT_FOUND, "Create a worker profile first")
    profile.current_lat = payload.lat
    profile.current_lng = payload.lng
    profile.location_updated_at = datetime.now(UTC)
    # A customer watching this worker come to them sees the pin move now.
    watching = list(
        await db.scalars(
            select(Job.customer_id).where(
                Job.worker_id == profile.id, Job.status.in_(_TRAVELLING)
            )
        )
    )
    for customer_id in watching:
        await realtime.publish(db, [customer_id], "location", lat=payload.lat, lng=payload.lng)
    await db.commit()


@router.post("/me/prices", response_model=WorkerPublic, status_code=status.HTTP_201_CREATED)
async def add_price_item(payload: PriceItemIn, user: WorkerUser, db: DbSession) -> WorkerPublic:
    profile = await db.scalar(_loaded().where(WorkerProfile.user_id == user.id))
    if profile is None:
        raise HTTPException(status.HTTP_404_NOT_FOUND, "Create a worker profile first")
    svc = await db.scalar(select(Service).where(Service.slug == payload.service_slug))
    if svc is None:
        raise HTTPException(status.HTTP_404_NOT_FOUND, "Unknown service")
    # Through the relationship, for the same reason as skills: `price_items`
    # cascades delete-orphan, so a row the loaded collection does not know
    # about is deleted again on flush and the price silently never appears.
    profile.price_items.append(
        WorkerPriceItem(
            service_id=svc.id,
            label=payload.label,
            amount=payload.amount,
            unit=payload.unit,
        )
    )
    await db.commit()
    refreshed = await db.scalar(_loaded().where(WorkerProfile.id == profile.id))
    assert refreshed is not None
    return worker_public(refreshed)


@router.get("/me/verification", response_model=list[VerificationOut])
async def my_verifications(user: WorkerUser, db: DbSession) -> list[VerificationOut]:
    """
    What this worker has submitted, and what became of it.

    Their own documents come back with it: having sent an ID in, they should be
    able to see which one, rather than take the platform's word that something
    was received.
    """
    profile = await db.scalar(select(WorkerProfile).where(WorkerProfile.user_id == user.id))
    if profile is None:
        return []
    rows = list(
        await db.scalars(
            select(VerificationRequest)
            .where(VerificationRequest.worker_id == profile.id)
            .order_by(VerificationRequest.submitted_at.desc())
        )
    )
    assets = {
        a.id: a
        for a in await load_media(db, [r for row in rows for r in (row.document_refs or [])])
    }
    return [
        verification_out(
            row,
            documents=[assets[i] for i in (row.document_refs or []) if i in assets],
            worker_name=user.full_name,
        )
        for row in rows
    ]


@router.post(
    "/me/verification", response_model=VerificationOut, status_code=status.HTTP_201_CREATED
)
async def submit_verification(
    payload: VerificationSubmitIn, user: WorkerUser, db: DbSession
) -> VerificationOut:
    """
    Submits documents for review.

    Only references are accepted; the documents themselves live in a storage
    backend and are readable by their owner and by staff, and by nobody else.
    """
    profile = await db.scalar(select(WorkerProfile).where(WorkerProfile.user_id == user.id))
    if profile is None:
        raise HTTPException(status.HTTP_404_NOT_FOUND, "Create a worker profile first")

    pending = await db.scalar(
        select(VerificationRequest).where(
            VerificationRequest.worker_id == profile.id,
            VerificationRequest.status == VerificationStatus.PENDING,
        )
    )
    if pending is not None:
        raise HTTPException(status.HTTP_409_CONFLICT, "A request is already under review")

    documents = await claim(
        db,
        ids=payload.document_refs,
        owner_id=user.id,
        kind=MediaKind.VERIFICATION_DOCUMENT,
    )
    request = VerificationRequest(
        worker_id=profile.id, level=payload.level, document_refs=documents
    )
    db.add(request)
    await audit.record(
        db,
        actor_id=user.id,
        action="verification.submit",
        entity_type="worker_profile",
        entity_id=profile.id,
        metadata={"level": payload.level.value, "document_count": len(payload.document_refs)},
    )
    await db.commit()
    await db.refresh(request)
    return verification_out(
        request,
        documents=await load_media(db, documents),
        worker_name=user.full_name,
    )
