"""Customer- and worker-facing trust endpoints: complaints and disputes."""

from fastapi import APIRouter, HTTPException, status
from sqlalchemy import select

from app.core.deps import CurrentUser, DbSession
from app.models import Complaint, Dispute, Job, JobEvent
from app.models.enums import JobStatus
from app.schemas import ComplaintIn, DisputeIn
from app.services import audit, fraud

router = APIRouter(tags=["trust"])


@router.post("/complaints", status_code=status.HTTP_201_CREATED)
async def file_complaint(payload: ComplaintIn, user: CurrentUser, db: DbSession) -> dict:
    complaint = Complaint(
        reporter_id=user.id,
        subject_id=payload.subject_id,
        job_id=payload.job_id,
        category=payload.category,
        body=payload.body,
    )
    db.add(complaint)
    await fraud.raise_alert_if_needed(db, payload.subject_id, payload.job_id)
    await db.commit()
    return {"id": complaint.id, "status": complaint.status.value}


@router.post("/jobs/{job_id}/disputes", status_code=status.HTTP_201_CREATED)
async def open_dispute(
    job_id: str, payload: DisputeIn, user: CurrentUser, db: DbSession
) -> dict:
    """
    Opening a dispute freezes the job. An agent decides the outcome; no refund
    happens automatically.
    """
    job = await db.scalar(select(Job).where(Job.id == job_id))
    if job is None:
        raise HTTPException(status.HTTP_404_NOT_FOUND, "Job not found")

    is_customer = job.customer_id == user.id
    is_worker = job.worker is not None and job.worker.user_id == user.id
    if not (is_customer or is_worker):
        raise HTTPException(status.HTTP_403_FORBIDDEN, "Not your job")

    dispute = Dispute(job_id=job.id, opened_by_id=user.id, reason=payload.reason)
    db.add(dispute)

    if job.status is not JobStatus.DISPUTED:
        job.status = JobStatus.DISPUTED
        db.add(
            JobEvent(
                job_id=job.id,
                status=JobStatus.DISPUTED,
                actor_id=user.id,
                note=payload.reason,
            )
        )

    await audit.record(
        db, actor_id=user.id, action="dispute.open", entity_type="job", entity_id=job.id
    )
    await db.commit()
    return {"id": dispute.id, "status": dispute.status.value}
