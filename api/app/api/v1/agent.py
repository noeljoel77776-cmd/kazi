"""
Agent panel.

Agents handle trust and safety: verification, moderation, complaints, disputes
and fraud review. They deliberately hold no administrator rights — they cannot
change roles, platform settings, or permissions.
"""

from datetime import UTC, datetime

from fastapi import APIRouter, HTTPException, Query, status
from sqlalchemy import select
from sqlalchemy.orm import selectinload

from app.api.serializers import review_out, verification_out
from app.api.v1.media import load as load_media
from app.core.deps import AgentUser, DbSession
from app.models import (
    Complaint,
    Dispute,
    FraudAlert,
    Job,
    Review,
    User,
    VerificationRequest,
    WorkerProfile,
)
from app.models.enums import (
    Role,
    VERIFICATION_ORDER,
    AccountStatus,
    ComplaintStatus,
    DisputeStatus,
    NotificationChannel,
    ReviewStatus,
    VerificationStatus,
)
from app.schemas import (
    DisputeResolveIn,
    ReviewOut,
    SuspendIn,
    VerificationDecisionIn,
    VerificationOut,
)
from app.services import audit, notifications, suspension

router = APIRouter(prefix="/agent", tags=["agent"])


# --------------------------------------------------------------------------- verification


@router.get("/verifications", response_model=list[VerificationOut])
async def verification_queue(
    agent: AgentUser,
    db: DbSession,
    status_filter: VerificationStatus = Query(default=VerificationStatus.PENDING, alias="status"),
) -> list[VerificationOut]:
    """
    The review queue, documents included.

    A queue that showed only "worker 8f3c wants to be identity verified" is not
    a review — the documents are the thing being decided on, so they are part
    of the response rather than a second round trip.
    """
    rows = list(
        await db.scalars(
            select(VerificationRequest)
            .where(VerificationRequest.status == status_filter)
            .order_by(VerificationRequest.submitted_at)
            .limit(100)
        )
    )
    if not rows:
        return []

    # One read for every document in the page, and one for the workers, rather
    # than a pair per row.
    refs = [ref for r in rows for ref in (r.document_refs or [])]
    assets = {a.id: a for a in await load_media(db, refs)}
    profiles = {
        p.id: p
        for p in await db.scalars(
            select(WorkerProfile)
            .options(selectinload(WorkerProfile.user))
            .where(WorkerProfile.id.in_([r.worker_id for r in rows]))
        )
    }
    return [
        verification_out(
            r,
            documents=[assets[i] for i in (r.document_refs or []) if i in assets],
            worker_name=(
                profiles[r.worker_id].user.full_name if r.worker_id in profiles else ""
            ),
        )
        for r in rows
    ]


@router.post("/verifications/{request_id}", response_model=VerificationOut)
async def decide_verification(
    request_id: str, payload: VerificationDecisionIn, agent: AgentUser, db: DbSession
) -> VerificationOut:
    """
    Approves, rejects, or asks for more information.

    A human makes this call. Nothing in the AI layer may grant or revoke a
    verification level.
    """
    request = await db.get(VerificationRequest, request_id)
    if request is None:
        raise HTTPException(status.HTTP_404_NOT_FOUND, "Request not found")
    if request.status is not VerificationStatus.PENDING:
        raise HTTPException(status.HTTP_409_CONFLICT, "Already decided")

    request.status = payload.status
    request.review_notes = payload.notes
    request.reviewer_id = agent.id
    request.decided_at = datetime.now(UTC)

    worker = await db.get(WorkerProfile, request.worker_id)
    if worker is not None and payload.status is VerificationStatus.APPROVED:
        current = (
            VERIFICATION_ORDER.index(worker.verification) if worker.verification else -1
        )
        if VERIFICATION_ORDER.index(request.level) > current:
            worker.verification = request.level
        await notifications.notify(
            db,
            user_id=worker.user_id,
            title="Verification approved",
            body=f"You are now {request.level.value.replace('_', ' ')}.",
            channels=(NotificationChannel.IN_APP, NotificationChannel.PUSH),
        )
    elif worker is not None:
        await notifications.notify(
            db,
            user_id=worker.user_id,
            title="Verification update",
            body=payload.notes or "Your verification needs attention.",
            channels=(NotificationChannel.IN_APP, NotificationChannel.PUSH),
        )

    await audit.record(
        db,
        actor_id=agent.id,
        action=f"verification.{payload.status.value}",
        entity_type="verification_request",
        entity_id=request.id,
        metadata={"level": request.level.value},
    )
    await db.commit()
    await db.refresh(request)
    return verification_out(
        request,
        documents=await load_media(db, list(request.document_refs or [])),
        worker_name=worker.user.full_name if worker and worker.user else "",
    )


# --------------------------------------------------------------------------- moderation


@router.get("/reviews/flagged", response_model=list[ReviewOut])
async def flagged_reviews(agent: AgentUser, db: DbSession) -> list[ReviewOut]:
    rows = await db.scalars(
        select(Review)
        .options(selectinload(Review.author))
        .where(Review.status == ReviewStatus.FLAGGED)
        .order_by(Review.created_at)
        .limit(100)
    )
    return [review_out(r) for r in rows]


@router.post("/reviews/{review_id}/{decision}", response_model=ReviewOut)
async def moderate_review(
    review_id: str, decision: str, agent: AgentUser, db: DbSession
) -> ReviewOut:
    if decision not in {"publish", "hide"}:
        raise HTTPException(status.HTTP_400_BAD_REQUEST, "decision must be publish or hide")
    review = await db.scalar(
        select(Review).options(selectinload(Review.author)).where(Review.id == review_id)
    )
    if review is None:
        raise HTTPException(status.HTTP_404_NOT_FOUND, "Review not found")

    review.status = ReviewStatus.PUBLISHED if decision == "publish" else ReviewStatus.HIDDEN
    await audit.record(
        db,
        actor_id=agent.id,
        action=f"review.{decision}",
        entity_type="review",
        entity_id=review.id,
    )
    await db.commit()
    return review_out(review)


# --------------------------------------------------------------------------- complaints and disputes


@router.get("/complaints")
async def complaint_queue(agent: AgentUser, db: DbSession) -> list[dict]:
    rows = await db.scalars(
        select(Complaint)
        .where(Complaint.status.in_([ComplaintStatus.OPEN, ComplaintStatus.UNDER_REVIEW]))
        .order_by(Complaint.created_at)
        .limit(100)
    )
    return [
        {
            "id": c.id,
            "job_id": c.job_id,
            "reporter_id": c.reporter_id,
            "subject_id": c.subject_id,
            "category": c.category,
            "body": c.body,
            "status": c.status.value,
            "created_at": c.created_at,
        }
        for c in rows
    ]


@router.get("/disputes")
async def dispute_queue(agent: AgentUser, db: DbSession) -> list[dict]:
    rows = await db.scalars(
        select(Dispute)
        .where(Dispute.status.in_([DisputeStatus.OPEN, DisputeStatus.UNDER_REVIEW, DisputeStatus.ESCALATED]))
        .order_by(Dispute.created_at)
        .limit(100)
    )
    return [
        {
            "id": d.id,
            "job_id": d.job_id,
            "opened_by_id": d.opened_by_id,
            "reason": d.reason,
            "status": d.status.value,
            "created_at": d.created_at,
        }
        for d in rows
    ]


@router.post("/disputes/{dispute_id}/resolve")
async def resolve_dispute(
    dispute_id: str, payload: DisputeResolveIn, agent: AgentUser, db: DbSession
) -> dict:
    dispute = await db.get(Dispute, dispute_id)
    if dispute is None:
        raise HTTPException(status.HTTP_404_NOT_FOUND, "Dispute not found")

    dispute.status = payload.status
    dispute.resolution = payload.resolution
    dispute.refund_amount = payload.refund_amount
    dispute.assignee_id = agent.id
    if payload.status in {DisputeStatus.RESOLVED, DisputeStatus.REJECTED}:
        dispute.resolved_at = datetime.now(UTC)

    await notifications.notify(
        db,
        user_id=dispute.opened_by_id,
        title="Dispute update",
        body=payload.resolution,
        channels=(NotificationChannel.IN_APP, NotificationChannel.EMAIL),
        data={"job_id": dispute.job_id},
    )
    await audit.record(
        db,
        actor_id=agent.id,
        action="dispute.resolve",
        entity_type="dispute",
        entity_id=dispute.id,
        metadata={"status": payload.status.value, "refund": payload.refund_amount},
    )
    await db.commit()
    return {"id": dispute.id, "status": dispute.status.value}


# --------------------------------------------------------------------------- fraud


@router.get("/fraud-alerts")
async def fraud_alerts(agent: AgentUser, db: DbSession) -> list[dict]:
    rows = await db.scalars(
        select(FraudAlert)
        .where(FraudAlert.reviewed.is_(False))
        .order_by(FraudAlert.score.desc())
        .limit(100)
    )
    return [
        {
            "id": a.id,
            "subject_id": a.subject_id,
            "job_id": a.job_id,
            "score": a.score,
            "signals": list(a.signals or []),
            "created_at": a.created_at,
        }
        for a in rows
    ]


@router.post("/users/{user_id}/suspend")
async def suspend_user(
    user_id: str, payload: SuspendIn, agent: AgentUser, db: DbSession
) -> dict:
    """Suspension is reversible and always attributed to the agent who did it."""
    target = await db.get(User, user_id)
    if target is None:
        raise HTTPException(status.HTTP_404_NOT_FOUND, "User not found")
    # An agent moderates customers and workers, not other staff.
    if target.has_role(Role.ADMIN) or target.has_role(Role.AGENT):
        raise HTTPException(status.HTTP_403_FORBIDDEN, "Staff accounts are managed by an administrator")
    result = await suspension.suspend(db, target, payload.reason)
    await audit.record(
        db,
        actor_id=agent.id,
        action="user.suspend",
        entity_type="user",
        entity_id=target.id,
        metadata={"reason": payload.reason, **result},
    )
    await db.commit()
    return {"id": target.id, "status": target.status.value}


@router.post("/users/{user_id}/reinstate")
async def reinstate_user(user_id: str, agent: AgentUser, db: DbSession) -> dict:
    target = await db.get(User, user_id)
    if target is None:
        raise HTTPException(status.HTTP_404_NOT_FOUND, "User not found")
    await suspension.reinstate(db, target)
    await audit.record(
        db, actor_id=agent.id, action="user.reinstate", entity_type="user", entity_id=target.id
    )
    await db.commit()
    return {"id": target.id, "status": target.status.value}
