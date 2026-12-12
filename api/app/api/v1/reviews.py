from fastapi import APIRouter, HTTPException, status
from sqlalchemy import func, select
from sqlalchemy.orm import selectinload

from app.api.serializers import review_out
from app.core.deps import CurrentUser, DbSession
from app.models import Job, Review, WorkerProfile
from app.models.enums import JobStatus, ReviewStatus
from app.schemas import ReviewIn, ReviewOut
from app.services import ai, fraud

router = APIRouter(prefix="/jobs/{job_id}/reviews", tags=["reviews"])


async def _recompute_worker_rating(db, worker: WorkerProfile) -> None:
    stats = (
        await db.execute(
            select(func.avg(Review.rating), func.count(Review.id)).where(
                Review.subject_id == worker.user_id, Review.status == ReviewStatus.PUBLISHED
            )
        )
    ).one()
    average, count = stats
    worker.rating = float(average or 0.0)
    worker.rating_count = int(count or 0)


@router.post("", response_model=ReviewOut, status_code=status.HTTP_201_CREATED)
async def leave_review(
    job_id: str, payload: ReviewIn, user: CurrentUser, db: DbSession
) -> ReviewOut:
    """
    Both sides review each other. Comments are screened before publication;
    anything the classifier flags goes to an agent rather than being deleted.
    """
    job = await db.scalar(
        select(Job).options(selectinload(Job.worker)).where(Job.id == job_id)
    )
    if job is None:
        raise HTTPException(status.HTTP_404_NOT_FOUND, "Job not found")
    if job.status not in {JobStatus.PAID, JobStatus.COMPLETED, JobStatus.PAYMENT_PENDING}:
        raise HTTPException(status.HTTP_409_CONFLICT, "You can review once the job is finished")

    # Ratings are what customers trust; a worker scoring their own work would
    # be worth nothing. Workers can no longer post jobs, but older jobs could
    # have one person on both sides.
    if job.worker is not None and job.worker.user_id == job.customer_id:
        raise HTTPException(status.HTTP_403_FORBIDDEN, "You cannot review yourself")

    if job.customer_id == user.id:
        if job.worker is None:
            raise HTTPException(status.HTTP_409_CONFLICT, "This job had no worker")
        subject_id = job.worker.user_id
    elif job.worker is not None and job.worker.user_id == user.id:
        subject_id = job.customer_id
    else:
        raise HTTPException(status.HTTP_403_FORBIDDEN, "Not your job")

    existing = await db.scalar(
        select(Review).where(Review.job_id == job.id, Review.author_id == user.id)
    )
    if existing is not None:
        raise HTTPException(status.HTTP_409_CONFLICT, "You already reviewed this job")

    review = Review(
        job_id=job.id, author_id=user.id, subject_id=subject_id, **payload.model_dump()
    )

    if payload.comment:
        verdict = await ai.moderate_review(payload.comment)
        review.moderation_score = verdict.score
        review.moderation_note = verdict.reason
        if verdict.score >= ai.MODERATION_FLAG_THRESHOLD:
            review.status = ReviewStatus.FLAGGED

    db.add(review)
    await db.flush()

    if review.status is ReviewStatus.PUBLISHED and job.worker and subject_id == job.worker.user_id:
        await _recompute_worker_rating(db, job.worker)

    await fraud.raise_alert_if_needed(db, user.id, job.id)
    await db.commit()

    reloaded = await db.scalar(
        select(Review).options(selectinload(Review.author)).where(Review.id == review.id)
    )
    assert reloaded is not None
    return review_out(reloaded)


@router.get("", response_model=list[ReviewOut])
async def job_reviews(job_id: str, user: CurrentUser, db: DbSession) -> list[ReviewOut]:
    rows = await db.scalars(
        select(Review)
        .options(selectinload(Review.author))
        .where(Review.job_id == job_id, Review.status == ReviewStatus.PUBLISHED)
    )
    return [review_out(r) for r in rows]
