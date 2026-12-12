"""Model -> schema mapping, kept in one place so the customer-facing shape of a
worker (which must never leak identity data) is defined exactly once."""

from app.models import (
    AccountVerification,
    Bid,
    Job,
    JobOffer,
    MediaAsset,
    Message,
    Review,
    User,
    VerificationRequest,
    WorkerProfile,
)
from app.schemas import (
    AddressOut,
    BidMessageOut,
    BidOut,
    OfferOut,
    JobEventOut,
    JobOut,
    MediaOut,
    MessageOut,
    PriceItemOut,
    RegistrationOut,
    ReviewOut,
    ServiceOut,
    UserOut,
    VerificationOut,
    WorkerPublic,
    WorkerSkillOut,
)
from app.services import media


def media_out(asset: MediaAsset) -> MediaOut:
    """
    An asset as a client sees it, link and all.

    Minting the link here rather than at the call site is deliberate: every
    response that carries a media reference goes through this function, so
    there is no path that returns an id a client then cannot load.
    """
    return MediaOut(
        id=asset.id,
        kind=asset.kind,
        content_type=asset.content_type,
        byte_size=asset.byte_size,
        url=media.mint_url(asset.id),
    )


def media_list(assets: list[MediaAsset], order: list[str] | None = None) -> list[MediaOut]:
    """Assets in the order the record lists them, which is the order they were added."""
    if not order:
        return [media_out(a) for a in assets]
    by_id = {a.id: a for a in assets}
    return [media_out(by_id[i]) for i in order if i in by_id]


def avatar_url(user: User) -> str | None:
    return media.mint_url(user.avatar_media_id) if user.avatar_media_id else None


def registration_out(row: AccountVerification, *, asset: MediaAsset | None = None) -> RegistrationOut:
    """A registration with a fresh link to its document — for the owner or staff only."""
    out = RegistrationOut.model_validate(row)
    return out.model_copy(
        update={
            "document_url": media.mint_url(row.document_media_id),
            "document_content_type": asset.content_type if asset else None,
            "user_name": row.user.full_name if "user" in row.__dict__ else None,
            "user_phone": row.user.phone if "user" in row.__dict__ else None,
        }
    )


def user_out(user: User) -> UserOut:
    return UserOut.model_validate(user).model_copy(update={"avatar_url": avatar_url(user)})


def worker_public(
    worker: WorkerProfile,
    *,
    distance_km: float | None = None,
    eta_minutes: int | None = None,
    quoted_price: int | None = None,
) -> WorkerPublic:
    return WorkerPublic(
        id=worker.id,
        user_id=worker.user_id,
        name=worker.user.full_name,
        initials=worker.user.initials,
        avatar_url=avatar_url(worker.user),
        headline=worker.headline,
        bio=worker.bio,
        verification=worker.verification,
        availability=worker.availability,
        presence=worker.presence,
        last_seen_at=worker.location_updated_at,
        rating=round(worker.rating, 2),
        rating_count=worker.rating_count,
        completed_jobs=worker.completed_jobs,
        completion_rate=worker.completion_rate,
        on_time_rate=worker.on_time_rate,
        repeat_customer_rate=worker.repeat_customer_rate,
        skills=[
            WorkerSkillOut(
                service_id=s.service_id,
                slug=s.service.slug,
                name_en=s.service.name_en,
                name_sw=s.service.name_sw,
                verified=s.verified,
            )
            for s in worker.skills
        ],
        price_items=[PriceItemOut.model_validate(p) for p in worker.price_items],
        lat=worker.lat,
        lng=worker.lng,
        service_radius_km=worker.service_radius_km,
        distance_km=distance_km,
        eta_minutes=eta_minutes,
        quoted_price=quoted_price,
    )


def job_out(job: Job, *, include_events: bool = False, viewer_id: str | None = None) -> JobOut:
    """
    `viewer_id` unlocks the counterpart's phone number.

    Left out, nobody's number is included — so a serializer used somewhere new
    cannot leak a number by forgetting to think about it.
    """
    contact_phone: str | None = None
    contact_name: str | None = None
    if viewer_id and job.worker is not None:
        if viewer_id == job.customer_id:
            contact_phone = job.worker.user.phone
            contact_name = job.worker.user.full_name
        elif viewer_id == job.worker.user_id:
            contact_phone = job.customer.phone
            contact_name = job.customer.full_name

    from app.services.dispatch import arrive_by, is_late

    return JobOut(
        arrive_by=arrive_by(job),
        late=is_late(job),
        id=job.id,
        reference=job.reference,
        status=job.status,
        mode=job.mode,
        description=job.description,
        task=job.task,
        service=ServiceOut.model_validate(job.service),
        estimated_duration=job.estimated_duration,
        budget_min=job.budget_min,
        budget_max=job.budget_max,
        agreed_price=job.agreed_price,
        scheduled_for=job.scheduled_for,
        address=AddressOut.model_validate(job.address),
        photos=media_list(list(job.photo_assets), list(job.photos or [])),
        customer_id=job.customer_id,
        customer_name=job.customer.full_name,
        worker=worker_public(job.worker) if job.worker else None,
        bid_count=len(job.bids),
        created_at=job.created_at,
        cancel_reason=job.cancel_reason,
        cancelled_by=job.cancelled_by,
        group_id=job.group_id,
        group_role=job.group_role,
        group_slot=job.group_slot,
        contact_phone=contact_phone,
        contact_name=contact_name,
        events=(
            [
                JobEventOut.model_validate(e)
                for e in sorted(job.events, key=lambda e: e.created_at)
            ]
            if include_events
            else []
        ),
    )


def bid_out(bid: Bid, *, best_match: bool = False) -> BidOut:
    from app.models.enums import BidStatus

    profile = bid.worker_user.worker_profile

    # Whose move it is. A countered bid sits with the worker; a revised one is
    # back with the customer; anything settled is nobody's turn.
    awaiting = {
        BidStatus.SUBMITTED: "customer",
        BidStatus.COUNTERED: "worker",
        BidStatus.REVISED: "customer",
    }.get(bid.status)

    return BidOut(
        id=bid.id,
        job_id=bid.job_id,
        worker_user_id=bid.worker_user_id,
        worker_name=bid.worker_user.full_name,
        worker_initials=bid.worker_user.initials,
        worker_rating=round(profile.rating, 2) if profile else 0.0,
        worker_completed_jobs=profile.completed_jobs if profile else 0,
        worker_verification=profile.verification if profile else None,
        amount=bid.amount,
        estimated_duration=bid.estimated_duration,
        message=bid.message,
        status=bid.status,
        match_score=bid.match_score,
        best_match=best_match,
        current_amount=(
            bid.counter_amount
            if bid.status is BidStatus.COUNTERED and bid.counter_amount is not None
            else bid.amount
        ),
        counter_amount=bid.counter_amount,
        counter_note=bid.counter_note,
        rounds=bid.rounds,
        awaiting=awaiting,
        messages=[
            BidMessageOut(
                author_role=m.author_role,
                author_name=(
                    bid.worker_user.full_name if m.author_role == "worker" else "You"
                ),
                amount=m.amount,
                note=m.note,
                created_at=m.created_at,
            )
            for m in sorted(bid.messages, key=lambda m: m.created_at)
        ],
        created_at=bid.created_at,
    )


def offer_out(offer: JobOffer, customer_jobs: int = 0) -> OfferOut:
    from datetime import UTC, datetime

    from sqlalchemy import inspect

    remaining = int((offer.expires_at - datetime.now(UTC)).total_seconds())
    out = OfferOut(
        id=offer.id,
        job_id=offer.job_id,
        worker_id=offer.worker_id,
        worker_name=offer.worker.user.full_name if offer.worker else "",
        status=offer.status,
        rank=offer.rank,
        quoted_price=offer.quoted_price,
        distance_km=offer.distance_km,
        eta_minutes=offer.eta_minutes,
        expires_at=offer.expires_at,
        seconds_remaining=max(0, remaining),
        direct=bool(offer.direct),
        window_seconds=int((offer.expires_at - offer.offered_at).total_seconds()),
        customer_jobs=customer_jobs,
    )
    # The job rides along only when it was loaded — never a lazy load inside
    # an async request.
    if "job" in inspect(offer).unloaded:
        return out
    job = offer.job
    address = job.address
    out.task = job.task
    out.description = job.description or ""
    out.service_name = job.service.name_en
    out.service_slug = job.service.slug
    out.estimated_duration = job.estimated_duration
    out.scheduled_for = job.scheduled_for
    out.customer_name = job.customer.full_name
    out.customer_since = job.customer.created_at
    out.area = ", ".join(p for p in (address.ward, address.city) if p) or address.line1
    out.lat = round(address.lat, 3)
    out.lng = round(address.lng, 3)
    out.photo_count = len(job.photos or [])
    return out


def review_out(review: Review) -> ReviewOut:
    return ReviewOut(
        id=review.id,
        job_id=review.job_id,
        author_name=review.author.full_name,
        subject_id=review.subject_id,
        rating=review.rating,
        comment=review.comment,
        created_at=review.created_at,
    )


def message_out(message: Message) -> MessageOut:
    return MessageOut(
        id=message.id,
        job_id=message.job_id,
        sender_id=message.sender_id,
        sender_name=message.sender.full_name,
        body=message.body,
        created_at=message.created_at,
        read_at=message.read_at,
    )


def verification_out(
    request: VerificationRequest,
    *,
    documents: list[MediaAsset] | None = None,
    worker_name: str = "",
) -> VerificationOut:
    """
    A verification request, with the documents attached to it.

    `documents` is passed in rather than read from the request, because this
    shape is returned to two audiences — the worker who submitted it, and the
    agent reviewing it — and both are allowed to see them. Anyone else never
    reaches an endpoint that returns this at all, which is the whole access
    rule: identity documents are not part of any public shape.
    """
    return VerificationOut(
        id=request.id,
        worker_id=request.worker_id,
        worker_name=worker_name,
        level=request.level,
        status=request.status,
        review_notes=request.review_notes,
        documents=media_list(documents or [], list(request.document_refs or [])),
        submitted_at=request.submitted_at,
        decided_at=request.decided_at,
    )
