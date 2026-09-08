from datetime import UTC, datetime

from fastapi import APIRouter, HTTPException, Query, status
from sqlalchemy import select
from sqlalchemy.orm import selectinload

from app.api.serializers import review_out, worker_public
from app.core.deps import CurrentUser, DbSession, WorkerUser
from app.models import Review, Service, User, VerificationRequest, WorkerPriceItem, WorkerProfile, WorkerSkill
from app.models.enums import ReviewStatus, Role, VerificationStatus, WorkerAvailability
from app.schemas import (
    AvailabilityIn,
    LocationIn,
    PriceItemIn,
    ReviewOut,
    VerificationOut,
    VerificationSubmitIn,
    WorkerProfileIn,
    WorkerPublic,
)
from app.services import audit
from app.services.geo import eta_minutes, haversine_km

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
    lat: float | None = None,
    lng: float | None = None,
    service: str | None = Query(default=None, description="Service slug"),
    verified_only: bool = False,
    limit: int = Query(default=20, le=100),
) -> list[WorkerPublic]:
    """
    Public worker directory.

    Returns the customer-facing projection only: reputation, skills and prices.
    Identity documents and identity numbers are never part of this response.
    """
    stmt = _loaded().where(WorkerProfile.availability != WorkerAvailability.OFFLINE)
    if verified_only:
        stmt = stmt.where(WorkerProfile.verification.is_not(None))

    rows = list(await db.scalars(stmt.limit(200)))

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

    if lat is not None and lng is not None:
        results.sort(key=lambda w: (w.distance_km if w.distance_km is not None else 1e9))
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


@router.get("/{worker_id}", response_model=WorkerPublic)
async def get_worker(worker_id: str, db: DbSession) -> WorkerPublic:
    worker = await db.scalar(_loaded().where(WorkerProfile.id == worker_id))
    if worker is None:
        raise HTTPException(status.HTTP_404_NOT_FOUND, "Worker not found")
    return worker_public(worker)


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
    payload: WorkerProfileIn, user: CurrentUser, db: DbSession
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


@router.patch("/me/availability", response_model=WorkerPublic)
async def set_availability(
    payload: AvailabilityIn, user: WorkerUser, db: DbSession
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


@router.post(
    "/me/verification", response_model=VerificationOut, status_code=status.HTTP_201_CREATED
)
async def submit_verification(
    payload: VerificationSubmitIn, user: WorkerUser, db: DbSession
) -> VerificationRequest:
    """
    Submits documents for review.

    Only storage references are accepted; documents themselves live in secure
    storage and are readable by agents and admins alone.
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

    request = VerificationRequest(
        worker_id=profile.id, level=payload.level, document_refs=payload.document_refs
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
    return request
