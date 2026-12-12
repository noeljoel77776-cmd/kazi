"""
The safety team's desk: live SOS alerts, every job under way, and the
reports that are about someone's safety rather than a job done badly.

Agents and administrators both work it. An alert is "open" until someone
takes it on ("I'm handling this" — the person who raised it is told), then
"under review" until it is resolved with a note of what happened.
"""

from __future__ import annotations

from datetime import UTC, datetime, timedelta
from typing import Literal

from fastapi import APIRouter, HTTPException, status
from pydantic import BaseModel, Field
from sqlalchemy import or_, select
from sqlalchemy.orm import raiseload, selectinload

from app.core.deps import AgentUser, DbSession
from app.models import Address, Complaint, Job, User, WorkerProfile
from app.models.enums import AccountStatus, ComplaintStatus, JobStatus, NotificationChannel, Role
from app.services import audit, dispatch, notifications, realtime

router = APIRouter(prefix="/admin/safety", tags=["safety"])

#: Reports about safety, as opposed to quality or money.
SAFETY_CATEGORIES = ("behaviour", "unsafe", "harassment", "identity")
_OPEN = (ComplaintStatus.OPEN, ComplaintStatus.UNDER_REVIEW)
_UNDER_WAY = (
    JobStatus.WORKER_SELECTED,
    JobStatus.WORKER_EN_ROUTE,
    JobStatus.ARRIVED,
    JobStatus.IN_PROGRESS,
)


def _iso(value: datetime | None) -> str | None:
    return value.isoformat() if value else None


def _person(user: User | None, role: str | None = None) -> dict | None:
    if user is None:
        return None
    return {
        "id": user.id,
        "name": user.full_name,
        "phone": user.phone,
        "initials": user.initials,
        "role": role,
    }


@router.get("")
async def desk(
    agent: AgentUser, db: DbSession, alerts: Literal["open", "closed"] = "open"
) -> dict:
    """Everything on the safety desk in one read, refreshed live by the page."""
    sos_stmt = select(Complaint).where(Complaint.category == "sos")
    sos_stmt = sos_stmt.where(
        Complaint.status.in_(_OPEN) if alerts == "open" else Complaint.status.not_in(_OPEN)
    )
    sos = list(await db.scalars(sos_stmt.order_by(Complaint.created_at.desc()).limit(100)))
    reports = list(
        await db.scalars(
            select(Complaint)
            .where(Complaint.category.in_(SAFETY_CATEGORIES), Complaint.status.in_(_OPEN))
            .order_by(Complaint.created_at.desc())
            .limit(100)
        )
    )
    active = list(
        await db.scalars(
            select(Job)
            .options(
                raiseload("*"),
                selectinload(Job.address),
                selectinload(Job.customer),
                selectinload(Job.worker).selectinload(WorkerProfile.user),
                selectinload(Job.offers),
            )
            .where(Job.status.in_(_UNDER_WAY))
            .order_by(Job.accepted_at.desc().nulls_last())
            .limit(300)
        )
    )

    job_ids = {c.job_id for c in sos + reports if c.job_id}
    jobs = (
        {
            j.id: j
            for j in await db.scalars(
                select(Job)
                .options(
                    raiseload("*"),
                    selectinload(Job.address),
                    selectinload(Job.worker).selectinload(WorkerProfile.user),
                )
                .where(Job.id.in_(job_ids))
            )
        }
        if job_ids
        else {}
    )
    people_ids = {c.reporter_id for c in sos + reports} | {c.subject_id for c in sos + reports} | {
        c.assignee_id for c in sos if c.assignee_id
    }
    people = {u.id: u for u in await db.scalars(select(User).where(User.id.in_(people_ids)))} if people_ids else {}

    def role_of(user_id: str, job: Job | None) -> str | None:
        if job is None:
            return None
        if user_id == job.customer_id:
            return "customer"
        if job.worker is not None and job.worker.user_id == user_id:
            return "worker"
        return None

    def job_brief(job: Job | None) -> dict | None:
        if job is None:
            return None
        address: Address | None = job.address
        return {
            "id": job.id,
            "reference": job.reference,
            "task": job.task,
            "status": job.status.value,
            "address": address.line1 if address else None,
            "lat": address.lat if address else None,
            "lng": address.lng if address else None,
        }

    def complaint(c: Complaint) -> dict:
        job = jobs.get(c.job_id) if c.job_id else None
        return {
            "id": c.id,
            "category": c.category,
            "body": c.body,
            "status": c.status.value,
            "created_at": _iso(c.created_at),
            "acknowledged_at": _iso(c.acknowledged_at),
            "resolved_at": _iso(c.resolved_at),
            "lat": c.lat,
            "lng": c.lng,
            "raised_by": _person(people.get(c.reporter_id), role_of(c.reporter_id, job)),
            "other": _person(people.get(c.subject_id), role_of(c.subject_id, job))
            if c.subject_id != c.reporter_id
            else None,
            "handler": _person(people.get(c.assignee_id)) if c.assignee_id else None,
            "job": job_brief(job),
        }

    now = datetime.now(UTC)

    def active_job(j: Job) -> dict:
        worker = j.worker
        seen = worker.location_updated_at if worker else None
        return {
            **job_brief(j),
            "customer": _person(j.customer, "customer"),
            "worker": _person(worker.user, "worker") if worker and worker.user else None,
            "worker_lat": worker.current_lat if worker and worker.position_is_live else None,
            "worker_lng": worker.current_lng if worker and worker.position_is_live else None,
            "worker_seen_at": _iso(seen),
            "worker_seen_minutes": int((now - seen) / timedelta(minutes=1)) if seen else None,
            "arrive_by": _iso(dispatch.arrive_by(j)),
            "late": dispatch.is_late(j),
            "accepted_at": _iso(j.accepted_at),
        }

    return {
        "alerts": [complaint(c) for c in sos],
        "reports": [complaint(c) for c in reports],
        "active_jobs": [active_job(j) for j in active],
        "counts": {
            "open_alerts": sum(1 for c in sos if c.status is ComplaintStatus.OPEN) if alerts == "open" else None,
            "active_jobs": len(active),
            "late_jobs": sum(1 for j in active if dispatch.is_late(j)),
            "reports": len(reports),
        },
    }


@router.post("/{alert_id}/acknowledge")
async def acknowledge(alert_id: str, agent: AgentUser, db: DbSession) -> dict:
    """
    "I'm handling this." The alert leaves the red banner, and the person who
    raised it hears that a named member of staff is on it — the first thing
    someone frightened needs to know.
    """
    alert = await db.get(Complaint, alert_id)
    if alert is None or alert.category != "sos":
        raise HTTPException(status.HTTP_404_NOT_FOUND, "Alert not found")
    if alert.status is not ComplaintStatus.OPEN:
        raise HTTPException(status.HTTP_409_CONFLICT, "Someone is already handling this alert")
    alert.status = ComplaintStatus.UNDER_REVIEW
    alert.assignee_id = agent.id
    alert.acknowledged_at = datetime.now(UTC)
    first = (agent.full_name or "KAZI safety").split(" ")[0]
    await notifications.notify(
        db,
        user_id=alert.reporter_id,
        title="KAZI safety team is on it",
        body=f"{first} from the KAZI safety team has your alert and will call you now. If you are in danger, call 112.",
        sw=(
            "Timu ya usalama ya KAZI inashughulikia",
            f"{first} wa timu ya usalama ya KAZI amepokea taarifa yako na atakupigia sasa. Ukiwa hatarini, piga 112.",
        ),
        channels=(NotificationChannel.IN_APP, NotificationChannel.PUSH),
        data={"job_id": alert.job_id, "kind": "sos"},
    )
    await _tell_staff(db, alert)
    await audit.record(
        db, actor_id=agent.id, action="safety.acknowledge", entity_type="complaint", entity_id=alert.id
    )
    await db.commit()
    return {"id": alert.id, "status": alert.status.value}


class ResolveIn(BaseModel):
    note: str = Field(min_length=3, max_length=2000)


@router.post("/{alert_id}/resolve")
async def resolve(alert_id: str, payload: ResolveIn, agent: AgentUser, db: DbSession) -> dict:
    """Closes an alert with what happened, for the record and the next person."""
    alert = await db.get(Complaint, alert_id)
    if alert is None or alert.category != "sos":
        raise HTTPException(status.HTTP_404_NOT_FOUND, "Alert not found")
    if alert.status not in _OPEN:
        raise HTTPException(status.HTTP_409_CONFLICT, "This alert is already closed")
    alert.status = ComplaintStatus.RESOLVED
    alert.resolved_at = datetime.now(UTC)
    alert.assignee_id = alert.assignee_id or agent.id
    alert.body = f"{alert.body}\n\nResolved by {agent.full_name or 'staff'}: {payload.note.strip()}"
    await _tell_staff(db, alert)
    await audit.record(
        db,
        actor_id=agent.id,
        action="safety.resolve",
        entity_type="complaint",
        entity_id=alert.id,
        metadata={"note": payload.note.strip()},
    )
    await db.commit()
    return {"id": alert.id, "status": alert.status.value}


async def _tell_staff(db, alert: Complaint) -> None:
    """Every open safety desk refreshes: someone took this alert, or closed it."""
    staff = list(
        await db.scalars(
            select(User.id).where(
                or_(User.roles.any(Role.AGENT.value), User.roles.any(Role.ADMIN.value)),
                User.status == AccountStatus.ACTIVE,
            )
        )
    )
    await realtime.publish(db, staff, "safety", alert_id=alert.id, status=alert.status.value)
