"""Model -> schema mapping, kept in one place so the customer-facing shape of a
worker (which must never leak identity data) is defined exactly once."""

from app.models import Bid, Job, JobOffer, Message, Review, WorkerProfile
from app.schemas import (
    AddressOut,
    BidMessageOut,
    BidOut,
    OfferOut,
    JobEventOut,
    JobOut,
    MessageOut,
    PriceItemOut,
    ReviewOut,
    ServiceOut,
    WorkerPublic,
    WorkerSkillOut,
)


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

    return JobOut(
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
        photos=list(job.photos or []),
        customer_id=job.customer_id,
        customer_name=job.customer.full_name,
        worker=worker_public(job.worker) if job.worker else None,
        bid_count=len(job.bids),
        created_at=job.created_at,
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


def offer_out(offer: JobOffer) -> OfferOut:
    from datetime import UTC, datetime

    remaining = int((offer.expires_at - datetime.now(UTC)).total_seconds())
    return OfferOut(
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
    )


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
    )
