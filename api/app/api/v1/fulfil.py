"""
Staff fulfilment: trusted staff take jobs nobody has, with people they trust.

A job can sit with nobody on it — an instant job no worker accepted, or a
bidding job with no good offer. A staff member can step in through their own
"KAZI Team" profile:

- **Take** an instant job nobody accepted, at a price inside the customer's
  own range (the customer already agreed to that range).
- **Bid** on a bidding job like any worker; the customer still chooses.

Then they name the crew (the lead's name and phone go to the customer), move
the job along as the crew works — no on-site check, the staff member is not
the one on site — and once the customer has paid, record how the payout was
shared. The payout itself goes to the staff member's account, like any
worker's.

Staff still never hire, and their team profile is never listed, matched or
offered jobs automatically: it only acts through these endpoints.
"""

from __future__ import annotations

from datetime import UTC, datetime, timedelta
from typing import Literal

from fastapi import APIRouter, HTTPException, Query, status
from pydantic import BaseModel, Field
from sqlalchemy import func, select
from sqlalchemy.orm import raiseload, selectinload

from app.api.v1.jobs import _load_job, _reload_job, _transition, advance_job
from app.core.deps import AgentUser, DbSession
from app.models import Bid, BidMessage, CrewPayout, Job, Payment, WorkerProfile
from app.models.enums import (
    JobStatus,
    NotificationChannel,
    OPEN_BID_STATUSES,
    PaymentStatus,
    VerificationLevel,
    WorkerAvailability,
)
from app.services import audit, dispatch, notifications, realtime

router = APIRouter(prefix="/admin/fulfil", tags=["fulfilment"])

_OPEN = (JobStatus.MATCHING, JobStatus.BIDDING)
_RUNNING = (
    JobStatus.WORKER_SELECTED,
    JobStatus.WORKER_EN_ROUTE,
    JobStatus.ARRIVED,
    JobStatus.IN_PROGRESS,
    JobStatus.PAYMENT_PENDING,
)
#: The next step a staff member can record, from each running status.
_NEXT = {
    JobStatus.WORKER_SELECTED: JobStatus.WORKER_EN_ROUTE,
    JobStatus.WORKER_EN_ROUTE: JobStatus.ARRIVED,
    JobStatus.ARRIVED: JobStatus.IN_PROGRESS,
    JobStatus.IN_PROGRESS: JobStatus.COMPLETED,
}
_DAR = (-6.7924, 39.2083)


async def team_profile(db, staff) -> WorkerProfile:
    """This staff member's KAZI Team profile, made the first time it is needed."""
    profile = await db.scalar(
        select(WorkerProfile)
        .options(selectinload(WorkerProfile.user))
        .where(WorkerProfile.user_id == staff.id)
    )
    if profile is not None:
        if not profile.is_team:
            # Staff never work in their own name; an older profile becomes the team.
            profile.is_team = True
        return profile
    first = (staff.full_name or "Staff").split(" ")[0]
    profile = WorkerProfile(
        user_id=staff.id,
        headline=f"KAZI Team · {first}",
        bio="A KAZI staff member and a crew they trust.",
        base_lat=_DAR[0],
        base_lng=_DAR[1],
        service_radius_km=50,
        is_team=True,
        verification=VerificationLevel.TRUSTED_WORKER,
        availability=WorkerAvailability.OFFLINE,
    )
    profile.user = staff
    db.add(profile)
    await db.flush()
    return profile


def _age_minutes(job: Job) -> int:
    return int((datetime.now(UTC) - job.created_at) / timedelta(minutes=1))


# --------------------------------------------------------------------- reading


@router.get("/open")
async def open_jobs(
    staff: AgentUser,
    db: DbSession,
    older_than: int = Query(default=0, ge=0, le=10_080, description="minutes"),
) -> list[dict]:
    """Jobs with nobody on them yet, oldest first — the ones waiting longest."""
    team = await db.scalar(select(WorkerProfile.id).where(WorkerProfile.user_id == staff.id))
    rows = list(
        await db.scalars(
            select(Job)
            .options(raiseload("*"), selectinload(Job.address), selectinload(Job.service), selectinload(Job.customer))
            .where(
                Job.status.in_(_OPEN),
                Job.created_at <= datetime.now(UTC) - timedelta(minutes=older_than),
            )
            .order_by(Job.created_at.asc())
            .limit(200)
        )
    )
    counts = dict(
        (
            await db.execute(
                select(Bid.job_id, func.count())
                .where(Bid.job_id.in_([j.id for j in rows]), Bid.status.in_(OPEN_BID_STATUSES))
                .group_by(Bid.job_id)
            )
        ).all()
    ) if rows else {}
    mine = set(
        await db.scalars(
            select(Bid.job_id).where(Bid.worker_user_id == staff.id, Bid.job_id.in_([j.id for j in rows]))
        )
    ) if rows else set()
    return [
        {
            "id": j.id,
            "reference": j.reference,
            "task": j.task,
            "description": j.description,
            "service_en": j.service.name_en,
            "service_sw": j.service.name_sw,
            "status": j.status.value,
            "mode": j.mode.value,
            "budget_min": j.budget_min,
            "budget_max": j.budget_max,
            "estimated_duration": j.estimated_duration,
            "address": j.address.line1 if j.address else None,
            "lat": j.address.lat if j.address else None,
            "lng": j.address.lng if j.address else None,
            "customer_first_name": (j.customer.full_name or "").split(" ")[0] if j.customer else None,
            "created_at": j.created_at.isoformat(),
            "waiting_minutes": _age_minutes(j),
            "open_bids": int(counts.get(j.id, 0)),
            "you_bid": j.id in mine,
            "can_take": j.status is JobStatus.MATCHING,
            "has_team": team is not None,
        }
        for j in rows
    ]


@router.get("/mine")
async def my_jobs(staff: AgentUser, db: DbSession) -> list[dict]:
    """The jobs this staff member's team is doing, or has done and not yet shared out."""
    team = await db.scalar(select(WorkerProfile).where(WorkerProfile.user_id == staff.id))
    if team is None:
        return []
    jobs = list(
        await db.scalars(
            select(Job)
            .options(raiseload("*"), selectinload(Job.address), selectinload(Job.customer), selectinload(Job.payment))
            .where(Job.worker_id == team.id, Job.status.in_((*_RUNNING, JobStatus.PAID)))
            .order_by(Job.accepted_at.desc().nulls_last())
            .limit(100)
        )
    )
    shared = {
        job_id: total
        for job_id, total in (
            await db.execute(
                select(CrewPayout.job_id, func.sum(CrewPayout.amount))
                .where(CrewPayout.job_id.in_([j.id for j in jobs]))
                .group_by(CrewPayout.job_id)
            )
        ).all()
    } if jobs else {}
    out = []
    for j in jobs:
        paid = j.payment is not None and j.payment.status in (PaymentStatus.CAPTURED, PaymentStatus.SETTLED)
        if j.status is JobStatus.PAID and j.id in shared:
            continue  # done and shared out: off the desk
        nxt = _NEXT.get(j.status)
        out.append(
            {
                "id": j.id,
                "reference": j.reference,
                "task": j.task,
                "status": j.status.value,
                "agreed_price": j.agreed_price,
                "address": j.address.line1 if j.address else None,
                "lat": j.address.lat if j.address else None,
                "lng": j.address.lng if j.address else None,
                "customer": {
                    "name": j.customer.full_name if j.customer else None,
                    "phone": j.customer.phone if j.customer else None,
                },
                "crew": j.crew or [],
                "next_step": nxt.value if nxt else None,
                "paid": paid,
                "payout": j.payment.worker_payout if paid else None,
                "shared": int(shared.get(j.id, 0)),
            }
        )
    return out


# ---------------------------------------------------------------- taking a job


class TakeIn(BaseModel):
    price: int = Field(ge=0)


@router.post("/{job_id}/take")
async def take(job_id: str, payload: TakeIn, staff: AgentUser, db: DbSession) -> dict:
    """An instant job nobody accepted: the team takes it, inside the customer's range."""
    job = await _load_job(db, job_id)
    if job.status is not JobStatus.MATCHING:
        raise HTTPException(
            status.HTTP_409_CONFLICT,
            "Only an instant job still looking for someone can be taken — place a bid instead",
        )
    if not job.budget_min <= payload.price <= job.budget_max:
        raise HTTPException(
            status.HTTP_422_UNPROCESSABLE_CONTENT,
            f"Pick a price the customer agreed to: TSh {job.budget_min:,} – {job.budget_max:,}",
        )
    team = await team_profile(db, staff)
    dispatch.cancel_open_offers(job)
    job.worker_id = team.id
    job.agreed_price = payload.price
    await _transition(db, job, JobStatus.WORKER_SELECTED, staff.id, "Taken by a KAZI team")
    await notifications.notify(
        db,
        user_id=job.customer_id,
        title="A KAZI team is taking your job",
        body=f"KAZI staff are sending a trusted crew for {job.task}, for TSh {payload.price:,}. You will get the crew lead's name and number.",
        sw=(
            "Timu ya KAZI inachukua kazi yako",
            f"Wafanyakazi wa KAZI wanatuma timu ya kuaminika kwa {job.task}, kwa TSh {payload.price:,}. Utapata jina na namba ya kiongozi wa timu.",
        ),
        channels=(NotificationChannel.IN_APP, NotificationChannel.PUSH),
        data={"job_id": job.id, "kind": "job"},
    )
    await audit.record(
        db, actor_id=staff.id, action="fulfil.take", entity_type="job", entity_id=job.id,
        metadata={"price": payload.price},
    )
    await db.commit()
    return {"id": job.id, "status": job.status.value}


class TeamBidIn(BaseModel):
    amount: int = Field(ge=0)
    estimated_duration: str = Field(min_length=1, max_length=48)
    message: str = Field(default="", max_length=1000)


@router.post("/{job_id}/bid", status_code=status.HTTP_201_CREATED)
async def bid(job_id: str, payload: TeamBidIn, staff: AgentUser, db: DbSession) -> dict:
    """A bid from the team on a job taking bids. The customer still chooses."""
    job = await _load_job(db, job_id)
    if job.status is not JobStatus.BIDDING:
        raise HTTPException(status.HTTP_409_CONFLICT, "This job is not accepting bids")
    existing = await db.scalar(select(Bid).where(Bid.job_id == job.id, Bid.worker_user_id == staff.id))
    if existing is not None:
        raise HTTPException(status.HTTP_409_CONFLICT, "Your team has already bid on this job")
    await team_profile(db, staff)
    message = payload.message.strip() or "A KAZI team: staff-vetted crew, managed by KAZI."
    row = Bid(
        job_id=job.id,
        worker_user_id=staff.id,
        amount=payload.amount,
        estimated_duration=payload.estimated_duration,
        message=message,
        match_score=0.0,
    )
    row.messages = [BidMessage(author_id=staff.id, author_role="worker", amount=payload.amount, note=message)]
    db.add(row)
    await db.flush()
    await notifications.notify(
        db,
        user_id=job.customer_id,
        title="New bid from a KAZI team",
        body=f"A KAZI staff team offered TSh {payload.amount:,} for {job.task}.",
        sw=("Bei mpya kutoka timu ya KAZI", f"Timu ya wafanyakazi wa KAZI imetoa TSh {payload.amount:,} kwa {job.task}."),
        channels=(NotificationChannel.IN_APP, NotificationChannel.PUSH),
        data={"job_id": job.id},
    )
    await realtime.publish(db, [job.customer_id], "bids", job_id=job.id)
    await audit.record(
        db, actor_id=staff.id, action="fulfil.bid", entity_type="job", entity_id=job.id,
        metadata={"amount": payload.amount},
    )
    await db.commit()
    return {"id": row.id, "status": row.status.value}


# ---------------------------------------------------------------- running a job


async def _team_job(db, job_id: str, staff) -> Job:
    job = await _load_job(db, job_id)
    if job.worker is None or job.worker.user_id != staff.id or not job.worker.is_team:
        raise HTTPException(status.HTTP_403_FORBIDDEN, "This is not your team's job")
    return job


class CrewMember(BaseModel):
    name: str = Field(min_length=2, max_length=120)
    phone: str | None = Field(default=None, max_length=32)
    lead: bool = False


class CrewIn(BaseModel):
    members: list[CrewMember] = Field(min_length=1, max_length=30)


@router.put("/{job_id}/crew")
async def set_crew(job_id: str, payload: CrewIn, staff: AgentUser, db: DbSession) -> dict:
    """Who is going. The customer is told the lead's name and number."""
    job = await _team_job(db, job_id, staff)
    members = [m.model_dump() for m in payload.members]
    if not any(m["lead"] for m in members):
        members[0]["lead"] = True
    lead = next(m for m in members if m["lead"])
    if not lead.get("phone"):
        raise HTTPException(status.HTTP_422_UNPROCESSABLE_CONTENT, "Give the crew lead's phone number")
    job.crew = members
    others = len(members) - 1
    await notifications.notify(
        db,
        user_id=job.customer_id,
        title="Your KAZI crew",
        body=f"{lead['name']} ({lead['phone']}) leads the crew for {job.task}"
        + (f", with {others} more" if others else "") + ".",
        sw=(
            "Timu yako ya KAZI",
            f"{lead['name']} ({lead['phone']}) anaongoza timu ya {job.task}"
            + (f", pamoja na wengine {others}" if others else "") + ".",
        ),
        channels=(NotificationChannel.IN_APP, NotificationChannel.PUSH),
        data={"job_id": job.id, "kind": "job"},
    )
    await audit.record(
        db, actor_id=staff.id, action="fulfil.crew", entity_type="job", entity_id=job.id,
        metadata={"crew": members},
    )
    await db.commit()
    return {"id": job.id, "crew": members}


class StepIn(BaseModel):
    status: Literal["worker_en_route", "arrived", "in_progress", "completed"]
    note: str | None = Field(default=None, max_length=500)


@router.post("/{job_id}/step")
async def step(job_id: str, payload: StepIn, staff: AgentUser, db: DbSession) -> dict:
    """
    The crew moved the job on. Recorded by the staff member, so there is no
    on-site check — the audit log keeps who said so and when. The crew must be
    named before it sets off.
    """
    job = await _team_job(db, job_id, staff)
    new = JobStatus(payload.status)
    if _NEXT.get(job.status) is not new:
        raise HTTPException(status.HTTP_409_CONFLICT, "Do the steps in order")
    if new is JobStatus.WORKER_EN_ROUTE and not job.crew:
        raise HTTPException(status.HTTP_409_CONFLICT, "Name the crew before it sets off")
    await advance_job(db, job, staff, new, payload.note or "Recorded by KAZI staff")
    await audit.record(
        db, actor_id=staff.id, action="fulfil.step", entity_type="job", entity_id=job.id,
        metadata={"status": new.value},
    )
    await db.commit()
    return {"id": job.id, "status": (await _reload_job(db, job.id)).status.value}


class Share(BaseModel):
    name: str = Field(min_length=2, max_length=120)
    phone: str | None = Field(default=None, max_length=32)
    amount: int = Field(gt=0)


class ShareIn(BaseModel):
    shares: list[Share] = Field(min_length=1, max_length=30)


@router.post("/{job_id}/share")
async def share(job_id: str, payload: ShareIn, staff: AgentUser, db: DbSession) -> dict:
    """
    How the payout was shared among the crew, once the customer has paid.
    Recorded once; it cannot add up to more than the payout.
    """
    job = await _team_job(db, job_id, staff)
    payment = await db.scalar(select(Payment).where(Payment.job_id == job.id))
    if payment is None or payment.status not in (PaymentStatus.CAPTURED, PaymentStatus.SETTLED):
        raise HTTPException(status.HTTP_409_CONFLICT, "Share the money once the customer has paid")
    if await db.scalar(select(func.count()).select_from(CrewPayout).where(CrewPayout.job_id == job.id)):
        raise HTTPException(status.HTTP_409_CONFLICT, "This job's payout has already been shared")
    total = sum(s.amount for s in payload.shares)
    if total > payment.worker_payout:
        raise HTTPException(
            status.HTTP_422_UNPROCESSABLE_CONTENT,
            f"That adds up to TSh {total:,} — more than the TSh {payment.worker_payout:,} paid out",
        )
    for s in payload.shares:
        db.add(CrewPayout(job_id=job.id, staff_id=staff.id, name=s.name.strip(), phone=s.phone, amount=s.amount))
    await audit.record(
        db, actor_id=staff.id, action="fulfil.share", entity_type="job", entity_id=job.id,
        metadata={"shares": [s.model_dump() for s in payload.shares], "payout": payment.worker_payout},
    )
    await db.commit()
    return {"id": job.id, "shared": total, "kept": payment.worker_payout - total}
