"""Customer- and worker-facing trust endpoints: complaints and disputes."""

from fastapi import APIRouter, HTTPException, status
from pydantic import BaseModel, Field
from sqlalchemy import or_, select

from app.core.deps import CurrentUser, DbSession
from app.models import Complaint, Dispute, Job, JobEvent, User, WorkerProfile
from app.models.enums import AccountStatus, JobStatus, NotificationChannel, Role
from app.schemas import ComplaintIn, DisputeIn
from app.services import audit, fraud, notifications, realtime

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


# --------------------------------------------------------------------------- SOS


class SosIn(BaseModel):
    lat: float | None = Field(default=None, ge=-90, le=90)
    lng: float | None = Field(default=None, ge=-180, le=180)
    note: str | None = Field(default=None, max_length=500)


#: Tanzania's emergency number. The app dials it; KAZI is not a substitute.
EMERGENCY_NUMBER = "112"
_ACTIVE = (
    JobStatus.WORKER_SELECTED,
    JobStatus.WORKER_EN_ROUTE,
    JobStatus.ARRIVED,
    JobStatus.IN_PROGRESS,
)


@router.post("/jobs/{job_id}/sos", status_code=status.HTTP_201_CREATED)
async def raise_sos(job_id: str, payload: SosIn, user: CurrentUser, db: DbSession) -> dict:
    """
    Someone on a job feels unsafe. Every member of staff hears it at once —
    in the app, by push and in the trust queue — with who, which job and
    where the phone is. The app also offers to call 112: KAZI's team can
    follow up and suspend an account, but only the emergency services can
    come to the door.
    """
    job = await db.get(Job, job_id)
    if job is None:
        raise HTTPException(status.HTTP_404_NOT_FOUND, "Job not found")
    worker_user = None
    if job.worker_id is not None:
        worker_user = await db.scalar(
            select(WorkerProfile.user_id).where(WorkerProfile.id == job.worker_id)
        )
    if user.id not in (job.customer_id, worker_user):
        raise HTTPException(status.HTTP_403_FORBIDDEN, "Not your job")
    if job.status not in _ACTIVE:
        raise HTTPException(status.HTTP_409_CONFLICT, "SOS is for jobs that are under way")

    other = worker_user if user.id == job.customer_id else job.customer_id
    where = (
        f"{payload.lat:.5f}, {payload.lng:.5f} — https://maps.google.com/?q={payload.lat},{payload.lng}"
        if payload.lat is not None and payload.lng is not None
        else "location not shared"
    )
    who = user.full_name or user.phone or "A user"
    body = f"SOS from {who} ({user.phone or 'no phone'}) on job {job.reference} ({job.task}). Where: {where}."
    if payload.note:
        body += f" Note: {payload.note.strip()}"
    alert = Complaint(
        reporter_id=user.id,
        subject_id=other or user.id,
        job_id=job.id,
        category="sos",
        body=body,
        lat=payload.lat,
        lng=payload.lng,
    )
    db.add(alert)
    await db.flush()

    staff = list(
        await db.scalars(
            select(User.id).where(
                or_(User.roles.any(Role.AGENT.value), User.roles.any(Role.ADMIN.value)),
                User.status == AccountStatus.ACTIVE,
            )
        )
    )
    for staff_id in staff:
        await notifications.notify(
            db,
            user_id=staff_id,
            title=f"SOS — {who} needs help",
            # Directions open from the notification itself (lat/lng below),
            # so the text stays readable rather than carrying a raw link.
            body=(
                f"Job {job.reference} ({job.task}) — location shared. Call them now."
                if payload.lat is not None and payload.lng is not None
                else f"Job {job.reference} ({job.task}) — no location shared, use the job address. Call them now."
            ),
            channels=(NotificationChannel.IN_APP, NotificationChannel.PUSH),
            # The location travels with the alert, so the notification itself
            # can offer directions without opening the safety desk first.
            data={
                "job_id": job.id,
                "kind": "sos",
                "alert_id": alert.id,
                "lat": payload.lat,
                "lng": payload.lng,
            },
        )
    await realtime.publish(db, staff, "safety", alert_id=alert.id, status="open")
    await audit.record(
        db, actor_id=user.id, action="safety.sos", entity_type="job", entity_id=job.id,
        metadata={"lat": payload.lat, "lng": payload.lng},
    )
    await db.commit()
    return {"id": alert.id, "emergency_number": EMERGENCY_NUMBER, "staff_alerted": len(staff)}
