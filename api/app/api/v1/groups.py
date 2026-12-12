"""
Team requests: one request, many workers.

"12 cleaners for the hall on Saturday", or "4 painters and 2 movers". The
customer posts once; every place becomes an ordinary job in the group, so
each person is bid on, hired, tracked, paid and rated exactly like a single
job. What the group adds:

- workers see one card per kind of work ("8 places left"), not twelve copies;
- one worker holds at most one place in a request;
- when the customer accepts someone, the other offers move on to the next
  open place instead of being turned down (see jobs.accept_bid);
- the customer follows everyone on one screen.

Team requests take bids: twelve people are not dispatched one by one.
"""

from __future__ import annotations

from fastapi import APIRouter, HTTPException, status
from pydantic import BaseModel, Field
from sqlalchemy import select
from sqlalchemy.orm import raiseload, selectinload

from app.api.serializers import bid_out, worker_public
from app.api.v1.jobs import _bids_query, _reference, _resolve_address, _transition
from app.api.v1.media import claim
from app.core.deps import CurrentUser, DbSession, VerifiedHirer
from app.models import Bid, Job, JobGroup, Service, WorkerProfile, WorkerSkill
from app.models.enums import OPEN_BID_STATUSES, BidStatus, JobMode, JobStatus, MediaKind, Role
from app.schemas import TeamRequestIn
from app.services import audit, dispatch, realtime

router = APIRouter(prefix="/team-requests", tags=["team requests"])

#: A place nobody holds yet.
_OPEN = (JobStatus.BIDDING, JobStatus.MATCHING)


@router.post("", status_code=status.HTTP_201_CREATED)
async def create(payload: TeamRequestIn, user: VerifiedHirer, db: DbSession) -> dict:
    """Posts the request: one ordinary bidding job per place, sent to nearby workers once per kind of work."""
    services = {
        s.slug: s
        for s in await db.scalars(select(Service).where(Service.slug.in_({r.service_slug for r in payload.roles})))
    }
    missing = {r.service_slug for r in payload.roles} - set(services)
    if missing:
        raise HTTPException(status.HTTP_404_NOT_FOUND, "Unknown service")

    address = await _resolve_address(db, user, payload)
    photos = await claim(db, ids=payload.photos, owner_id=user.id, kind=MediaKind.JOB_PHOTO)
    group = JobGroup(reference=_reference(), customer_id=user.id, title=payload.title, description=payload.description)
    db.add(group)
    await db.flush()

    total = sum(r.workers for r in payload.roles)
    firsts: list[Job] = []
    for role_no, role in enumerate(payload.roles):
        service = services[role.service_slug]
        for slot in range(role.workers):
            job = Job(
                reference=_reference(),
                customer_id=user.id,
                service_id=service.id,
                address_id=address.id,
                mode=JobMode.BID,
                status=JobStatus.DRAFT,
                description=f"{payload.description}\n\nOne of {total} people for “{payload.title}” — {role.task}, {role.workers} needed.",
                task=role.task,
                estimated_duration=role.estimated_duration,
                budget_min=role.budget_min,
                budget_max=role.budget_max,
                scheduled_for=payload.scheduled_for,
                photos=photos,
                group_id=group.id,
                group_role=role_no,
                group_slot=slot,
            )
            job.service = service
            job.address = address
            job.customer = user
            job.offers = []
            job.bids = []
            job.events = []
            db.add(job)
            await db.flush()
            await _transition(db, job, JobStatus.REQUESTED, user.id, "Team request posted")
            await _transition(db, job, JobStatus.BIDDING, user.id)
            if slot == 0:
                firsts.append(job)

    # Once per kind of work, not once per place: twelve identical alerts to the
    # same cleaner would be noise.
    for job in firsts:
        await dispatch.broadcast_bid_request(db, job)
    await audit.record(
        db, actor_id=user.id, action="team.create", entity_type="job_group", entity_id=group.id,
        metadata={"places": total, "roles": len(payload.roles)},
    )
    await db.commit()
    return {"id": group.id, "reference": group.reference, "places": total}


async def _group(db, group_id: str, user) -> tuple[JobGroup, list[Job]]:
    group = await db.get(JobGroup, group_id)
    if group is None:
        raise HTTPException(status.HTTP_404_NOT_FOUND, "Team request not found")
    jobs = list(
        await db.scalars(
            select(Job)
            .options(
                raiseload("*"),
                selectinload(Job.service),
                selectinload(Job.address),
                selectinload(Job.worker).selectinload(WorkerProfile.user),
                selectinload(Job.worker).selectinload(WorkerProfile.skills).selectinload(WorkerSkill.service),
                selectinload(Job.worker).selectinload(WorkerProfile.price_items),
            )
            .where(Job.group_id == group.id)
            .order_by(Job.group_role, Job.group_slot)
        )
    )
    staff = user.has_role(Role.AGENT) or user.has_role(Role.ADMIN)
    if group.customer_id != user.id and not staff:
        raise HTTPException(status.HTTP_403_FORBIDDEN, "Not your request")
    return group, jobs


@router.get("/{group_id}")
async def detail(group_id: str, user: CurrentUser, db: DbSession) -> dict:
    """The whole request on one screen: each kind of work, its places, the offers waiting."""
    group, jobs = await _group(db, group_id, user)
    open_ids = [j.id for j in jobs if j.status in _OPEN]
    offers: dict[int, list] = {}
    if open_ids:
        for job in await db.scalars(_bids_query().where(Job.id.in_(open_ids))):
            for b in job.bids:
                if b.status in OPEN_BID_STATUSES:
                    offers.setdefault(job.group_role, []).append(bid_out(b))
    roles: dict[int, dict] = {}
    for j in jobs:
        role = roles.setdefault(
            j.group_role,
            {
                "role": j.group_role,
                "task": j.task,
                "service_slug": j.service.slug,
                "service_en": j.service.name_en,
                "service_sw": j.service.name_sw,
                "budget_min": j.budget_min,
                "budget_max": j.budget_max,
                "estimated_duration": j.estimated_duration,
                "places": 0,
                "filled": 0,
                "slots": [],
            },
        )
        role["places"] += 1
        filled = j.status not in _OPEN and j.status is not JobStatus.CANCELLED
        role["filled"] += int(filled)
        role["slots"].append(
            {
                "job_id": j.id,
                "slot": j.group_slot,
                "status": j.status.value,
                "agreed_price": j.agreed_price,
                "worker": worker_public(j.worker).model_dump(mode="json") if j.worker else None,
            }
        )
    for no, role in roles.items():
        role["offers"] = offers.get(no, [])
    places = len(jobs)
    filled = sum(r["filled"] for r in roles.values())
    cancelled = sum(1 for j in jobs if j.status is JobStatus.CANCELLED)
    address = jobs[0].address if jobs else None
    return {
        "id": group.id,
        "reference": group.reference,
        "title": group.title,
        "description": group.description,
        "address": address.line1 if address else None,
        "scheduled_for": jobs[0].scheduled_for.isoformat() if jobs else None,
        "created_at": group.created_at.isoformat(),
        "places": places,
        "filled": filled,
        "open": places - filled - cancelled,
        "cancelled": cancelled,
        "roles": [roles[k] for k in sorted(roles)],
    }


class CloseIn(BaseModel):
    note: str | None = Field(default=None, max_length=300)


@router.post("/{group_id}/close")
async def close(group_id: str, payload: CloseIn, user: VerifiedHirer, db: DbSession) -> dict:
    """
    "I have enough people": the places nobody holds are closed and their
    offers declined. People already hired keep their jobs — cancel one of
    those from its own page, with a reason.
    """
    group, jobs = await _group(db, group_id, user)
    if group.customer_id != user.id:
        raise HTTPException(status.HTTP_403_FORBIDDEN, "Not your request")
    closed = 0
    for job in jobs:
        if job.status not in _OPEN:
            continue
        await db.execute(
            Bid.__table__.update()
            .where(Bid.job_id == job.id, Bid.status.in_(list(OPEN_BID_STATUSES)))
            .values(status=BidStatus.REJECTED)
        )
        job.cancel_reason = payload.note or "The customer closed the remaining places"
        job.cancel_code = "places_closed"
        job.cancelled_by = "customer"
        await _transition(db, job, JobStatus.CANCELLED, user.id, job.cancel_reason)
        closed += 1
    await realtime.publish(db, [user.id], "job", group_id=group.id)
    await audit.record(
        db, actor_id=user.id, action="team.close", entity_type="job_group", entity_id=group.id,
        metadata={"closed": closed},
    )
    await db.commit()
    return {"id": group.id, "closed": closed}


async def next_open_place(db, job: Job, *, excluding: str | None = None) -> Job | None:
    """The next place in this job's request and kind of work that nobody holds."""
    if job.group_id is None:
        return None
    stmt = (
        select(Job)
        .where(
            Job.group_id == job.group_id,
            Job.group_role == job.group_role,
            Job.status.in_(_OPEN),
            Job.id != job.id,
        )
        .order_by(Job.group_slot)
        .limit(1)
    )
    return await db.scalar(stmt)


async def holds_place(db, job: Job, worker_user_id: str) -> bool:
    """Whether this worker already has a place (or an open offer) elsewhere in the request."""
    if job.group_id is None:
        return False
    profile_id = await db.scalar(select(WorkerProfile.id).where(WorkerProfile.user_id == worker_user_id))
    hired = await db.scalar(
        select(Job.id).where(
            Job.group_id == job.group_id,
            Job.id != job.id,
            Job.worker_id == profile_id,
            Job.status != JobStatus.CANCELLED,
        ).limit(1)
    ) if profile_id else None
    if hired:
        return True
    bidding = await db.scalar(
        select(Bid.id)
        .join(Job, Job.id == Bid.job_id)
        .where(
            Job.group_id == job.group_id,
            Job.id != job.id,
            Bid.worker_user_id == worker_user_id,
            Bid.status.in_(list(OPEN_BID_STATUSES)),
        )
        .limit(1)
    )
    return bidding is not None

