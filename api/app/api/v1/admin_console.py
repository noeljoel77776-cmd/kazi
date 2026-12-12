"""
The admin console: everything an operator does to run the marketplace.

Grouped the way the work arrives — what needs attention today, then people,
workers, jobs, money, trust and safety, the catalogue, communication, rules,
staff and the record of who did what. Every action that changes something is
written to the audit log against the administrator who took it, and every one
that affects a person tells them.

Responses are plain dictionaries shaped for the console's tables rather than
the public schemas: an operator needs phone numbers, statuses and counts that
no customer-facing response should ever carry.
"""

from __future__ import annotations

import csv
import io
import re
from datetime import UTC, date, datetime, timedelta
from typing import Literal

from fastapi import APIRouter, HTTPException, Query, status
from fastapi.responses import StreamingResponse
from pydantic import BaseModel, Field
from sqlalchemy import cast, func, or_, select, update
from sqlalchemy.orm import selectinload
from sqlalchemy.types import Date

from app.api.serializers import job_out, registration_out, review_out, user_out, worker_public
from app.api.v1 import payments as payments_api
from app.api.v1.jobs import _job_query, _request_hire, _transition
from app.core.deps import AdminUser, AgentUser, DbSession
from app.core.security import hash_secret
from app.models import (
    AccountVerification,
    Address,
    AuditLog,
    Bid,
    Complaint,
    Dispute,
    FraudAlert,
    Job,
    JobEvent,
    MediaAsset,
    Message,
    Notification,
    Payment,
    RefreshToken,
    Review,
    Service,
    ServiceTask,
    Settlement,
    User,
    VerificationRequest,
    WorkerProfile,
    WorkerSkill,
)
from app.models.enums import (
    JOB_TRANSITIONS,
    AccountStatus,
    ComplaintStatus,
    DisputeStatus,
    IdentityStatus,
    JobStatus,
    NotificationChannel,
    PaymentStatus,
    ReviewStatus,
    Role,
    VerificationLevel,
    VerificationStatus,
    WorkerAvailability,
)
from app.services import audit, dispatch, notifications, rules, suspension

router = APIRouter(prefix="/admin", tags=["admin console"])

PAID_STATUSES = (PaymentStatus.CAPTURED, PaymentStatus.SETTLED)
LIVE_JOB_STATUSES = (
    JobStatus.MATCHING,
    JobStatus.BIDDING,
    JobStatus.WORKER_SELECTED,
    JobStatus.WORKER_EN_ROUTE,
    JobStatus.ARRIVED,
    JobStatus.IN_PROGRESS,
)
PUSH = (NotificationChannel.IN_APP, NotificationChannel.PUSH)


def _iso(value: datetime | date | None) -> str | None:
    return value.isoformat() if value else None


async def _names(db, ids) -> dict[str, User]:
    ids = {i for i in ids if i}
    if not ids:
        return {}
    return {u.id: u for u in await db.scalars(select(User).where(User.id.in_(ids)))}


def _person(user: User | None) -> dict | None:
    if user is None:
        return None
    return {"id": user.id, "name": user.full_name, "phone": user.phone, "initials": user.initials}


async def _count(db, stmt) -> int:
    return int(await db.scalar(stmt) or 0)


# --------------------------------------------------------------------------- overview


async def _attention(db) -> dict[str, int]:
    """How much is waiting in each queue a person has to work through."""
    stale = datetime.now(UTC) - timedelta(hours=24)
    return {
        "registrations": await _count(
            db, select(func.count()).select_from(AccountVerification).where(AccountVerification.status == IdentityStatus.PENDING)
        ),
        "worker_verifications": await _count(
            db, select(func.count()).select_from(VerificationRequest).where(VerificationRequest.status == VerificationStatus.PENDING)
        ),
        "disputes": await _count(
            db,
            select(func.count()).select_from(Dispute).where(
                Dispute.status.in_([DisputeStatus.OPEN, DisputeStatus.UNDER_REVIEW, DisputeStatus.ESCALATED])
            ),
        ),
        "complaints": await _count(
            db,
            select(func.count()).select_from(Complaint).where(
                Complaint.status.in_([ComplaintStatus.OPEN, ComplaintStatus.UNDER_REVIEW])
            ),
        ),
        "flagged_reviews": await _count(
            db, select(func.count()).select_from(Review).where(Review.status == ReviewStatus.FLAGGED)
        ),
        "fraud_alerts": await _count(
            db, select(func.count()).select_from(FraudAlert).where(FraudAlert.reviewed.is_(False))
        ),
        "payouts": await _count(
            db, select(func.count()).select_from(Settlement).where(Settlement.settled_at.is_(None))
        ),
        # SOS nobody has taken on yet: someone may be in danger right now.
        "sos": await _count(
            db,
            select(func.count()).select_from(Complaint).where(
                Complaint.category == "sos", Complaint.status == ComplaintStatus.OPEN
            ),
        ),
        # Open for a day with nobody on it: the customer is still waiting.
        "stuck_jobs": await _count(
            db,
            select(func.count()).select_from(Job).where(
                Job.status.in_([JobStatus.MATCHING, JobStatus.BIDDING]), Job.created_at < stale
            ),
        ),
    }


@router.get("/queues")
async def queues(agent: AgentUser, db: DbSession) -> dict[str, int]:
    """The queue counts on their own: agents work the queues but do not see the money."""
    return await _attention(db)


@router.get("/overview")
async def overview(admin: AdminUser, db: DbSession, days: int = Query(default=30, ge=7, le=180)) -> dict:
    """Today's numbers, the queues that need a person, and the trend behind them."""
    now = datetime.now(UTC)
    since = now - timedelta(days=days)
    today = now.replace(hour=0, minute=0, second=0, microsecond=0)

    paid_sum = lambda col, *where: select(func.coalesce(func.sum(col), 0)).where(  # noqa: E731
        Payment.status.in_(PAID_STATUSES), *where
    )
    kpis = {
        "users": await _count(db, select(func.count()).select_from(User).where(User.status != AccountStatus.DELETED)),
        "new_users": await _count(db, select(func.count()).select_from(User).where(User.created_at >= since)),
        "workers": await _count(db, select(func.count()).select_from(WorkerProfile)),
        "workers_online": await _count(
            db,
            select(func.count()).select_from(WorkerProfile).where(
                WorkerProfile.availability == WorkerAvailability.AVAILABLE
            ),
        ),
        "jobs_today": await _count(db, select(func.count()).select_from(Job).where(Job.created_at >= today)),
        "jobs_live": await _count(db, select(func.count()).select_from(Job).where(Job.status.in_(LIVE_JOB_STATUSES))),
        "jobs_window": await _count(db, select(func.count()).select_from(Job).where(Job.created_at >= since)),
        "jobs_done_window": await _count(
            db,
            select(func.count()).select_from(Job).where(
                Job.created_at >= since, Job.status.in_([JobStatus.PAID, JobStatus.COMPLETED, JobStatus.PAYMENT_PENDING])
            ),
        ),
        "jobs_cancelled_window": await _count(
            db, select(func.count()).select_from(Job).where(Job.created_at >= since, Job.status == JobStatus.CANCELLED)
        ),
        "gmv_window": await _count(db, paid_sum(Payment.amount, Payment.created_at >= since)),
        "revenue_window": await _count(db, paid_sum(Payment.platform_fee, Payment.created_at >= since)),
        "gmv_total": await _count(db, paid_sum(Payment.amount)),
        "revenue_total": await _count(db, paid_sum(Payment.platform_fee)),
        "payouts_pending": await _count(
            db, select(func.coalesce(func.sum(Settlement.amount), 0)).where(Settlement.settled_at.is_(None))
        ),
        "suspended": await _count(
            db, select(func.count()).select_from(User).where(User.status == AccountStatus.SUSPENDED)
        ),
    }
    # The same numbers for the period before, so each can show its change.
    before = since - timedelta(days=days)
    prev_window = (Payment.created_at >= before, Payment.created_at < since)
    previous = {
        "gmv_window": await _count(db, paid_sum(Payment.amount, *prev_window)),
        "revenue_window": await _count(db, paid_sum(Payment.platform_fee, *prev_window)),
        "jobs_window": await _count(
            db, select(func.count()).select_from(Job).where(Job.created_at >= before, Job.created_at < since)
        ),
        "jobs_cancelled_window": await _count(
            db,
            select(func.count()).select_from(Job).where(
                Job.created_at >= before, Job.created_at < since, Job.status == JobStatus.CANCELLED
            ),
        ),
        "new_users": await _count(
            db, select(func.count()).select_from(User).where(User.created_at >= before, User.created_at < since)
        ),
    }
    attention = await _attention(db)

    day = cast(Job.created_at, Date)
    jobs_by_day = dict(
        (await db.execute(select(day, func.count()).where(Job.created_at >= since).group_by(day))).all()
    )
    pday = cast(Payment.created_at, Date)
    money_by_day = {
        d: (int(g), int(f))
        for d, g, f in (
            await db.execute(
                select(pday, func.sum(Payment.amount), func.sum(Payment.platform_fee))
                .where(Payment.created_at >= since, Payment.status.in_(PAID_STATUSES))
                .group_by(pday)
            )
        ).all()
    }
    uday = cast(User.created_at, Date)
    users_by_day = dict(
        (await db.execute(select(uday, func.count()).where(User.created_at >= since).group_by(uday))).all()
    )
    trend = []
    for i in range(days, -1, -1):
        d = (now - timedelta(days=i)).date()
        gmv, fee = money_by_day.get(d, (0, 0))
        trend.append(
            {"date": d.isoformat(), "jobs": jobs_by_day.get(d, 0), "gmv": gmv, "revenue": fee, "signups": users_by_day.get(d, 0)}
        )

    by_service = [
        {"service": name, "jobs": n}
        for name, n in (
            await db.execute(
                select(Service.name_en, func.count(Job.id))
                .join(Job, Job.service_id == Service.id)
                .where(Job.created_at >= since)
                .group_by(Service.name_en)
                .order_by(func.count(Job.id).desc())
                .limit(8)
            )
        ).all()
    ]
    by_status = {
        s.value: n for s, n in (await db.execute(select(Job.status, func.count()).group_by(Job.status))).all()
    }
    return {
        "window_days": days,
        "kpis": kpis,
        "previous": previous,
        "attention": attention,
        "trend": trend,
        "by_service": by_service,
        "by_status": by_status,
        "fee_rate": (await rules.load(db)).platform_fee_rate,
    }


# --------------------------------------------------------------------------- people


def _user_row(u: User, posted: int = 0, worked: int = 0, worker: WorkerProfile | None = None) -> dict:
    return {
        **user_out(u).model_dump(mode="json"),
        "created_at": _iso(u.created_at),
        "jobs_posted": posted,
        "jobs_worked": worked,
        "worker_id": worker.id if worker else None,
    }


@router.get("/people")
async def people(
    admin: AdminUser,
    db: DbSession,
    q: str | None = None,
    role: str | None = None,
    account: AccountStatus | None = None,
    identity: IdentityStatus | None = None,
    days: int | None = Query(default=None, ge=1, le=3650),
    limit: int = Query(default=25, le=200),
    offset: int = 0,
) -> dict:
    stmt = select(User)
    if q:
        like = f"%{q.strip()}%"
        stmt = stmt.where(or_(User.full_name.ilike(like), User.phone.ilike(like), User.email.ilike(like)))
    if role:
        stmt = stmt.where(User.roles.any(role))
    if account:
        stmt = stmt.where(User.status == account)
    else:
        # Closed accounts are history, not people to manage: listed only when
        # asked for, so they never crowd the top of the list.
        stmt = stmt.where(User.status != AccountStatus.DELETED)
    if identity:
        stmt = stmt.where(User.identity_status == identity)
    if days:
        stmt = stmt.where(User.created_at >= datetime.now(UTC) - timedelta(days=days))
    total = await _count(db, select(func.count()).select_from(stmt.subquery()))
    rows = list(await db.scalars(stmt.order_by(User.created_at.desc()).limit(limit).offset(offset)))
    ids = [u.id for u in rows]
    posted = dict(
        (await db.execute(select(Job.customer_id, func.count()).where(Job.customer_id.in_(ids)).group_by(Job.customer_id))).all()
    ) if ids else {}
    profiles = {p.user_id: p for p in await db.scalars(select(WorkerProfile).where(WorkerProfile.user_id.in_(ids)))} if ids else {}
    worked = dict(
        (
            await db.execute(
                select(WorkerProfile.user_id, func.count(Job.id))
                .join(Job, Job.worker_id == WorkerProfile.id)
                .where(WorkerProfile.user_id.in_(ids))
                .group_by(WorkerProfile.user_id)
            )
        ).all()
    ) if ids else {}
    return {
        "total": total,
        "items": [_user_row(u, posted.get(u.id, 0), worked.get(u.id, 0), profiles.get(u.id)) for u in rows],
    }


def _job_row(j: Job) -> dict:
    return {
        "id": j.id,
        "reference": j.reference,
        "task": j.task,
        "service": j.service.name_en if j.service else "",
        "status": j.status.value,
        "mode": j.mode.value,
        "price": j.agreed_price or j.budget_max,
        "customer": _person(j.customer),
        "worker": _person(j.worker.user) if j.worker and j.worker.user else None,
        "area": ", ".join(p for p in (j.address.ward, j.address.city) if p) if j.address else "",
        "created_at": _iso(j.created_at),
    }


async def _load_user(db, user_id: str) -> User:
    user = await db.get(User, user_id)
    if user is None:
        raise HTTPException(status.HTTP_404_NOT_FOUND, "User not found")
    return user


@router.get("/people/{user_id}")
async def person(user_id: str, admin: AdminUser, db: DbSession) -> dict:
    """Everything about one account on one screen."""
    user = await _load_user(db, user_id)
    profile = await db.scalar(
        select(WorkerProfile)
        .options(
            selectinload(WorkerProfile.user),
            selectinload(WorkerProfile.skills).selectinload(WorkerSkill.service),
            selectinload(WorkerProfile.price_items),
        )
        .where(WorkerProfile.user_id == user.id)
    )
    registration = await db.scalar(
        select(AccountVerification)
        .options(selectinload(AccountVerification.user))
        .where(AccountVerification.user_id == user.id)
        .order_by(AccountVerification.submitted_at.desc())
        .limit(1)
    )
    reg_out = None
    if registration:
        asset = await db.get(MediaAsset, registration.document_media_id)
        reg_out = registration_out(registration, asset=asset).model_dump(mode="json")

    job_filter = Job.customer_id == user.id
    if profile:
        job_filter = or_(job_filter, Job.worker_id == profile.id)
    jobs = list(await db.scalars(select(Job).where(job_filter).order_by(Job.created_at.desc()).limit(25)))

    spent = await _count(
        db,
        select(func.coalesce(func.sum(Payment.amount + Payment.customer_fee), 0))
        .join(Job, Job.id == Payment.job_id)
        .where(Job.customer_id == user.id, Payment.status.in_(PAID_STATUSES)),
    )
    earned = (
        await _count(
            db,
            select(func.coalesce(func.sum(Settlement.amount), 0)).where(Settlement.worker_id == profile.id),
        )
        if profile
        else 0
    )
    reviews = [
        review_out(r).model_dump(mode="json")
        for r in await db.scalars(
            select(Review).where(Review.subject_id == user.id).order_by(Review.created_at.desc()).limit(10)
        )
    ]
    complaints = await _count(db, select(func.count()).select_from(Complaint).where(Complaint.subject_id == user.id))
    sessions = await _count(
        db,
        select(func.count()).select_from(RefreshToken).where(
            RefreshToken.user_id == user.id,
            RefreshToken.revoked_at.is_(None),
            RefreshToken.expires_at > datetime.now(UTC),
        ),
    )
    history = list(
        await db.scalars(
            select(AuditLog)
            .where(or_(AuditLog.entity_id == user.id, AuditLog.actor_id == user.id))
            .order_by(AuditLog.created_at.desc())
            .limit(25)
        )
    )
    actors = await _names(db, [h.actor_id for h in history])
    addresses = list(await db.scalars(select(Address).where(Address.user_id == user.id)))

    return {
        "user": _user_row(user, worker=profile),
        "worker": worker_public(profile).model_dump(mode="json") if profile else None,
        "registration": reg_out,
        "jobs": [_job_row(j) for j in jobs],
        "spent": spent,
        "earned": earned,
        "reviews": reviews,
        "complaints": complaints,
        "active_sessions": sessions,
        "addresses": [
            {"id": a.id, "label": a.label, "line1": a.line1, "lat": a.lat, "lng": a.lng, "is_default": a.is_default}
            for a in addresses
        ],
        "history": [_audit_row(h, actors) for h in history],
    }


class PersonEditIn(BaseModel):
    full_name: str | None = Field(default=None, min_length=2, max_length=160)
    email: str | None = Field(default=None, max_length=255)
    locale: Literal["en", "sw"] | None = None


@router.patch("/people/{user_id}")
async def edit_person(user_id: str, payload: PersonEditIn, admin: AdminUser, db: DbSession) -> dict:
    user = await _load_user(db, user_id)
    changes = payload.model_dump(exclude_none=True)
    if "email" in changes:
        changes["email"] = changes["email"].strip().lower() or None
        if changes["email"] and not re.fullmatch(r"[^@\s]+@[^@\s]+\.[^@\s]+", changes["email"]):
            raise HTTPException(status.HTTP_422_UNPROCESSABLE_CONTENT, "That is not a valid email address")
        if changes["email"] and await db.scalar(
            select(User.id).where(User.email == changes["email"], User.id != user.id)
        ):
            raise HTTPException(status.HTTP_409_CONFLICT, "Another account uses that email")
    before = {k: getattr(user, k) for k in changes}
    for key, value in changes.items():
        setattr(user, key, value)
    await audit.record(
        db, actor_id=admin.id, action="user.edit", entity_type="user", entity_id=user.id,
        metadata={"before": before, "after": changes},
    )
    await db.commit()
    await db.refresh(user)
    return _user_row(user)


async def _revoke_sessions(db, user_id: str) -> int:
    result = await db.execute(
        update(RefreshToken)
        .where(RefreshToken.user_id == user_id, RefreshToken.revoked_at.is_(None))
        .values(revoked_at=datetime.now(UTC))
    )
    return result.rowcount or 0


class ReasonIn(BaseModel):
    reason: str = Field(min_length=3, max_length=500)


@router.post("/people/{user_id}/suspend")
async def suspend(user_id: str, payload: ReasonIn, admin: AdminUser, db: DbSession) -> dict:
    """Locks the account at once: sessions revoked, worker taken offline, person told why."""
    user = await _load_user(db, user_id)
    if user.id == admin.id:
        raise HTTPException(status.HTTP_409_CONFLICT, "You cannot suspend yourself")
    # Not signed out: the person stays in, read-only, to read why — and to pay
    # for work already done. New work stops (services/suspension).
    result = await suspension.suspend(db, user, payload.reason)
    await audit.record(
        db, actor_id=admin.id, action="user.suspend", entity_type="user", entity_id=user.id,
        metadata={"reason": payload.reason, **result},
    )
    await db.commit()
    return {"id": user.id, "status": user.status.value}


@router.post("/people/{user_id}/reinstate")
async def reinstate(user_id: str, admin: AdminUser, db: DbSession) -> dict:
    user = await _load_user(db, user_id)
    await suspension.reinstate(db, user)
    await audit.record(db, actor_id=admin.id, action="user.reinstate", entity_type="user", entity_id=user.id)
    await db.commit()
    return {"id": user.id, "status": user.status.value}


@router.post("/people/{user_id}/revoke-verification")
async def revoke_verification(user_id: str, payload: ReasonIn, admin: AdminUser, db: DbSession) -> dict:
    """Sends an approved account back through registration — a forged document found later, say."""
    user = await _load_user(db, user_id)
    if user.has_role(Role.ADMIN) or user.has_role(Role.AGENT):
        raise HTTPException(status.HTTP_409_CONFLICT, "Staff accounts are not registration-checked")
    user.identity_status = IdentityStatus.REJECTED
    user.identity_note = payload.reason
    latest = await db.scalar(
        select(AccountVerification)
        .where(AccountVerification.user_id == user.id)
        .order_by(AccountVerification.submitted_at.desc())
        .limit(1)
    )
    if latest is not None:
        latest.status = IdentityStatus.REJECTED
        latest.review_note = payload.reason
        latest.reviewer_id = admin.id
        latest.decided_at = datetime.now(UTC)
    profile = await db.scalar(select(WorkerProfile).where(WorkerProfile.user_id == user.id))
    if profile and profile.availability is WorkerAvailability.AVAILABLE:
        profile.availability = WorkerAvailability.OFFLINE
    await notifications.notify(
        db, user_id=user.id, title="Please verify your account again",
        sw=("Tafadhali thibitisha akaunti yako tena", f"Tunahitaji kukagua akaunti yako tena: {payload.reason} Tuma kitambulisho na mahali unapoishi kuendelea."),
        body=f"We need to check your account again: {payload.reason} Submit your document and home location to continue.",
        channels=PUSH,
    )
    await audit.record(
        db, actor_id=admin.id, action="registration.revoke", entity_type="user", entity_id=user.id,
        metadata={"reason": payload.reason},
    )
    await db.commit()
    return {"id": user.id, "identity_status": user.identity_status.value}


@router.post("/people/{user_id}/sign-out")
async def sign_out_everywhere(user_id: str, admin: AdminUser, db: DbSession) -> dict:
    """Ends every session — a lost phone, a shared account."""
    user = await _load_user(db, user_id)
    revoked = await _revoke_sessions(db, user.id)
    await audit.record(
        db, actor_id=admin.id, action="user.sign_out", entity_type="user", entity_id=user.id,
        metadata={"sessions_revoked": revoked},
    )
    await db.commit()
    return {"id": user.id, "sessions_revoked": revoked}


class MessageIn(BaseModel):
    title: str = Field(min_length=2, max_length=160)
    body: str = Field(min_length=2, max_length=2000)
    sms: bool = False


@router.post("/people/{user_id}/message")
async def message_person(user_id: str, payload: MessageIn, admin: AdminUser, db: DbSession) -> dict:
    user = await _load_user(db, user_id)
    channels = PUSH + ((NotificationChannel.SMS,) if payload.sms else ())
    await notifications.notify(
        db, user_id=user.id, title=payload.title, body=payload.body, channels=channels,
        data={"kind": "admin_message"},
    )
    await audit.record(
        db, actor_id=admin.id, action="user.message", entity_type="user", entity_id=user.id,
        metadata={"title": payload.title},
    )
    await db.commit()
    return {"sent": True}


@router.delete("/people/{user_id}")
async def close_account(user_id: str, admin: AdminUser, db: DbSession) -> dict:
    """
    Closes an account at the person's request.

    The row stays so jobs, payments and reviews keep their history, but the
    person behind it is gone: name, phone and email are cleared, so the number
    can register afresh and nothing identifying is left on display.
    """
    user = await _load_user(db, user_id)
    if user.id == admin.id:
        raise HTTPException(status.HTTP_409_CONFLICT, "You cannot close your own account")
    live = await _count(
        db,
        select(func.count()).select_from(Job).where(Job.customer_id == user.id, Job.status.in_(LIVE_JOB_STATUSES)),
    )
    if live:
        raise HTTPException(status.HTTP_409_CONFLICT, "This account has live jobs — cancel or finish them first")
    await _revoke_sessions(db, user.id)
    user.status = AccountStatus.DELETED
    user.full_name = "Closed account"
    user.phone = None
    user.email = None
    user.password_hash = None
    profile = await db.scalar(select(WorkerProfile).where(WorkerProfile.user_id == user.id))
    if profile:
        profile.availability = WorkerAvailability.OFFLINE
    await audit.record(db, actor_id=admin.id, action="user.close", entity_type="user", entity_id=user.id)
    await db.commit()
    return {"id": user.id, "status": user.status.value}


# --------------------------------------------------------------------------- workers


@router.get("/workers")
async def workers(
    admin: AdminUser,
    db: DbSession,
    q: str | None = None,
    availability: WorkerAvailability | None = None,
    verification: str | None = None,
    service: str | None = None,
    limit: int = Query(default=25, le=200),
    offset: int = 0,
) -> dict:
    stmt = select(WorkerProfile).join(User, User.id == WorkerProfile.user_id)
    if q:
        like = f"%{q.strip()}%"
        stmt = stmt.where(or_(User.full_name.ilike(like), User.phone.ilike(like), WorkerProfile.headline.ilike(like)))
    if availability:
        stmt = stmt.where(WorkerProfile.availability == availability)
    if verification == "none":
        stmt = stmt.where(WorkerProfile.verification.is_(None))
    elif verification:
        stmt = stmt.where(WorkerProfile.verification == VerificationLevel(verification))
    if service:
        stmt = stmt.where(
            WorkerProfile.skills.any(WorkerSkill.service.has(Service.slug == service))
        )
    total = await _count(db, select(func.count()).select_from(stmt.subquery()))
    rows = await db.scalars(
        stmt.options(
            selectinload(WorkerProfile.user),
            selectinload(WorkerProfile.skills).selectinload(WorkerSkill.service),
            selectinload(WorkerProfile.price_items),
        )
        .order_by(WorkerProfile.created_at.desc())
        .limit(limit)
        .offset(offset)
    )
    return {
        "total": total,
        "items": [
            {
                **worker_public(w).model_dump(mode="json"),
                "phone": w.user.phone,
                "account_status": w.user.status.value,
                "identity_status": w.user.identity_status.value,
                "service_radius_km": w.service_radius_km,
                "created_at": _iso(w.created_at),
            }
            for w in rows
        ],
    }


class WorkerEditIn(BaseModel):
    verification: VerificationLevel | Literal["none"] | None = None
    availability: Literal["offline"] | None = None
    headline: str | None = Field(default=None, max_length=160)


@router.patch("/workers/{worker_id}")
async def edit_worker(worker_id: str, payload: WorkerEditIn, admin: AdminUser, db: DbSession) -> dict:
    """Set a verification level by hand, take someone offline, or fix a misleading headline."""
    profile = await db.scalar(
        select(WorkerProfile).options(selectinload(WorkerProfile.user)).where(WorkerProfile.id == worker_id)
    )
    if profile is None:
        raise HTTPException(status.HTTP_404_NOT_FOUND, "Worker not found")
    meta: dict = {}
    if payload.verification is not None:
        level = None if payload.verification == "none" else payload.verification
        meta["verification"] = {"before": profile.verification.value if profile.verification else None,
                                "after": level.value if level else None}
        profile.verification = level
        await notifications.notify(
            db, user_id=profile.user_id, title="Verification updated",
            body=(f"KAZI set your verification to {level.value.replace('_', ' ')}." if level
                  else "Your verification badge has been removed. Contact support for details."),
            channels=PUSH,
        )
    if payload.availability == "offline" and profile.availability is WorkerAvailability.AVAILABLE:
        profile.availability = WorkerAvailability.OFFLINE
        meta["availability"] = "offline"
        await notifications.notify(
            db, user_id=profile.user_id, title="You were set offline",
            sw=("Umewekwa nje ya mtandao", "Msimamizi amekuweka nje ya mtandao. Ingia tena ukiwa tayari kufanya kazi."),
            body="An administrator took you offline. Go available again when you're ready to work.",
            channels=PUSH,
        )
    if payload.headline is not None:
        meta["headline"] = {"before": profile.headline, "after": payload.headline}
        profile.headline = payload.headline
    await audit.record(db, actor_id=admin.id, action="worker.edit", entity_type="worker", entity_id=profile.id, metadata=meta)
    await db.commit()
    return {"id": profile.id, "verification": profile.verification.value if profile.verification else None,
            "availability": profile.availability.value, "headline": profile.headline}



@router.post("/workers/{worker_id}/skills/{service_id}/{decision}")
async def decide_skill(
    worker_id: str,
    service_id: str,
    decision: Literal["verify", "unverify"],
    admin: AdminUser,
    db: DbSession,
) -> dict:
    """
    Confirm (or withdraw) a worker's skill.

    Workers add trades themselves and are matched on them at once; the tick
    customers see beside a skill is KAZI's word that it was checked.
    """
    skill = await db.scalar(
        select(WorkerSkill)
        .options(selectinload(WorkerSkill.service), selectinload(WorkerSkill.worker))
        .where(WorkerSkill.worker_id == worker_id, WorkerSkill.service_id == service_id)
    )
    if skill is None:
        raise HTTPException(status.HTTP_404_NOT_FOUND, "That worker does not offer this service")
    skill.verified = decision == "verify"
    if skill.verified:
        await notifications.notify(
            db, user_id=skill.worker.user_id, title=f"{skill.service.name_en} verified",
            body=f"KAZI checked your {skill.service.name_en} skill. Customers now see it ticked on your profile.",
            sw=(f"{skill.service.name_sw} imethibitishwa",
                f"KAZI imekagua ujuzi wako wa {skill.service.name_sw}. Wateja sasa wanauona umethibitishwa."),
            channels=PUSH,
        )
    await audit.record(
        db, actor_id=admin.id, action=f"worker.skill_{decision}", entity_type="worker",
        entity_id=worker_id, metadata={"service": skill.service.slug},
    )
    await db.commit()
    return {"worker_id": worker_id, "service_id": service_id, "verified": skill.verified}


# --------------------------------------------------------------------------- jobs


@router.get("/jobs")
async def all_jobs(
    admin: AdminUser,
    db: DbSession,
    q: str | None = None,
    status_filter: JobStatus | None = Query(default=None, alias="status"),
    stuck: bool = False,
    service: str | None = None,
    mode: str | None = None,
    days: int | None = Query(default=None, ge=1, le=3650),
    limit: int = Query(default=25, le=200),
    offset: int = 0,
) -> dict:
    stmt = select(Job)
    if q:
        like = f"%{q.strip()}%"
        stmt = stmt.join(User, User.id == Job.customer_id).where(
            or_(Job.reference.ilike(like), Job.task.ilike(like), Job.description.ilike(like), User.full_name.ilike(like))
        )
    if status_filter:
        stmt = stmt.where(Job.status == status_filter)
    if days:
        stmt = stmt.where(Job.created_at >= datetime.now(UTC) - timedelta(days=days))
    if service:
        stmt = stmt.where(Job.service.has(Service.slug == service))
    if mode:
        stmt = stmt.where(Job.mode == mode)
    if stuck:
        stmt = stmt.where(
            Job.status.in_([JobStatus.MATCHING, JobStatus.BIDDING]),
            Job.created_at < datetime.now(UTC) - timedelta(hours=24),
        )
    total = await _count(db, select(func.count()).select_from(stmt.subquery()))
    rows = await db.scalars(
        stmt.options(selectinload(Job.worker).selectinload(WorkerProfile.user))
        .order_by(Job.created_at.desc())
        .limit(limit)
        .offset(offset)
    )
    return {"total": total, "items": [_job_row(j) for j in rows]}


async def _admin_job(db, job_id: str) -> Job:
    job = await db.scalar(_job_query().where(Job.id == job_id))
    if job is None:
        raise HTTPException(status.HTTP_404_NOT_FOUND, "Job not found")
    return job


@router.get("/jobs/{job_id}")
async def job_detail(job_id: str, admin: AdminUser, db: DbSession) -> dict:
    job = await _admin_job(db, job_id)
    payment = await db.scalar(select(Payment).where(Payment.job_id == job.id))
    disputes = list(await db.scalars(select(Dispute).where(Dispute.job_id == job.id)))
    messages = list(
        await db.scalars(
            select(Message).options(selectinload(Message.sender)).where(Message.job_id == job.id).order_by(Message.created_at)
        )
    )
    actors = await _names(db, [e.actor_id for e in job.events])
    out = job_out(job, include_events=True).model_dump(mode="json")
    out["customer_phone"] = job.customer.phone
    out["worker_phone"] = job.worker.user.phone if job.worker else None
    out["events"] = [
        {
            "status": e.status.value,
            "note": e.note,
            "created_at": _iso(e.created_at),
            "actor_name": actors[e.actor_id].full_name if e.actor_id in actors else None,
        }
        for e in sorted(job.events, key=lambda e: e.created_at)
    ]
    return {
        "job": out,
        "offers": [
            {
                "id": o.id, "worker": o.worker.user.full_name if o.worker else "", "status": o.status.value,
                "direct": o.direct, "price": o.quoted_price, "distance_km": o.distance_km,
                "offered_at": _iso(o.offered_at), "responded_at": _iso(o.responded_at), "reason": o.decline_reason,
            }
            for o in sorted(job.offers, key=lambda o: o.offered_at)
        ],
        "bids": [
            {"id": b.id, "worker": b.worker_user.full_name, "amount": b.amount, "status": b.status.value,
             "rounds": b.rounds, "created_at": _iso(b.created_at)}
            for b in job.bids
        ],
        "payment": _payment_row(payment, job) if payment else None,
        "disputes": [
            {"id": d.id, "reason": d.reason, "status": d.status.value, "resolution": d.resolution,
             "created_at": _iso(d.created_at)}
            for d in disputes
        ],
        "messages": [
            {"sender": m.sender.full_name, "body": m.body, "created_at": _iso(m.created_at)} for m in messages
        ],
        "can_cancel": JobStatus.CANCELLED in JOB_TRANSITIONS[job.status],
        "can_request_worker": job.status in {JobStatus.MATCHING, JobStatus.BIDDING},
    }


@router.post("/jobs/{job_id}/cancel")
async def admin_cancel_job(job_id: str, payload: ReasonIn, admin: AdminUser, db: DbSession) -> dict:
    job = await _admin_job(db, job_id)
    if JobStatus.CANCELLED not in JOB_TRANSITIONS[job.status]:
        raise HTTPException(
            status.HTTP_409_CONFLICT,
            f"A job that is {job.status.value.replace('_', ' ')} cannot be cancelled — resolve it through a dispute",
        )
    await _transition(db, job, JobStatus.CANCELLED, admin.id, f"Cancelled by KAZI: {payload.reason}")
    job.cancel_reason = payload.reason
    job.cancelled_by = "staff"
    dispatch.cancel_open_offers(job)
    if job.worker is not None and job.worker.availability is WorkerAvailability.BUSY:
        job.worker.availability = WorkerAvailability.AVAILABLE
    for uid in {job.customer_id, job.worker.user_id if job.worker else None} - {None}:
        await notifications.notify(
            db, user_id=uid, title="Job cancelled by KAZI",
                sw=("Kazi imesitishwa na KAZI", f"{job.task} ({job.reference}) imesitishwa: {payload.reason}"),
            body=f"{job.task} ({job.reference}) was cancelled: {payload.reason}",
            channels=PUSH, data={"job_id": job.id},
        )
    await audit.record(
        db, actor_id=admin.id, action="job.admin_cancel", entity_type="job", entity_id=job.id,
        metadata={"reason": payload.reason},
    )
    await db.commit()
    return {"id": job.id, "status": "cancelled"}


class WorkerPickIn(BaseModel):
    worker_id: str


@router.post("/jobs/{job_id}/request-worker")
async def admin_request_worker(job_id: str, payload: WorkerPickIn, admin: AdminUser, db: DbSession) -> dict:
    """Finds someone for a stuck job: sends a hire request on the customer's behalf."""
    job = await _admin_job(db, job_id)
    if job.status not in {JobStatus.MATCHING, JobStatus.BIDDING}:
        raise HTTPException(status.HTTP_409_CONFLICT, "This job already has a worker")
    profile = await _request_hire(db, job, payload.worker_id, admin)
    await notifications.notify(
        db, user_id=job.customer_id, title="We found someone for you",
        sw=("Tumekupatia mtu", f"KAZI imemwomba {profile.user.full_name} kuchukua {job.task}. Utajulishwa akijibu."),
        body=f"KAZI asked {profile.user.full_name} to take {job.task}. You'll hear when they answer.",
        channels=PUSH, data={"job_id": job.id},
    )
    await db.commit()
    return {"id": job.id, "requested": profile.user.full_name}


class NoteIn(BaseModel):
    note: str = Field(min_length=2, max_length=1000)


@router.post("/jobs/{job_id}/note")
async def admin_note(job_id: str, payload: NoteIn, admin: AdminUser, db: DbSession) -> dict:
    """An internal note on the job's timeline — what support was told, what was agreed."""
    job = await _admin_job(db, job_id)
    db.add(JobEvent(job_id=job.id, status=job.status, actor_id=admin.id, note=f"[KAZI note] {payload.note}"))
    await audit.record(db, actor_id=admin.id, action="job.note", entity_type="job", entity_id=job.id)
    await db.commit()
    return {"ok": True}


# --------------------------------------------------------------------------- money


def _payment_row(p: Payment, job: Job | None = None) -> dict:
    job = job or p.job
    return {
        "id": p.id,
        "job_id": p.job_id,
        "reference": job.reference if job else "",
        "task": job.task if job else "",
        "customer": _person(job.customer) if job else None,
        "worker": _person(job.worker.user) if job and job.worker else None,
        "amount": p.amount,
        "fee": p.platform_fee,
        "payout": p.worker_payout,
        # What the customer was charged: the job plus their own service fee
        # (the worker's commission came out of the job, not on top of it).
        "total": p.amount + p.customer_fee,
        "status": p.status.value,
        "provider": p.provider,
        "provider_ref": p.provider_ref,
        "failure_reason": p.failure_reason,
        "created_at": _iso(p.created_at),
        "captured_at": _iso(p.captured_at),
        "refunded_at": _iso(p.refunded_at),
    }


@router.get("/payments")
async def all_payments(
    admin: AdminUser,
    db: DbSession,
    status_filter: PaymentStatus | None = Query(default=None, alias="status"),
    q: str | None = None,
    provider: str | None = None,
    days: int | None = Query(default=None, ge=1, le=3650),
    limit: int = Query(default=25, le=200),
    offset: int = 0,
) -> dict:
    stmt = select(Payment).join(Job, Job.id == Payment.job_id)
    if status_filter:
        stmt = stmt.where(Payment.status == status_filter)
    if provider:
        stmt = stmt.where(Payment.provider == provider)
    if q:
        like = f"%{q.strip()}%"
        stmt = stmt.where(or_(Job.reference.ilike(like), Job.task.ilike(like), Payment.provider_ref.ilike(like)))
    if days:
        stmt = stmt.where(Payment.created_at >= datetime.now(UTC) - timedelta(days=days))
    total = await _count(db, select(func.count()).select_from(stmt.subquery()))
    rows = await db.scalars(
        stmt.options(selectinload(Payment.job).selectinload(Job.worker).selectinload(WorkerProfile.user))
        .order_by(Payment.created_at.desc())
        .limit(limit)
        .offset(offset)
    )
    sums = (
        await db.execute(
            select(
                func.coalesce(func.sum(Payment.amount), 0),
                func.coalesce(func.sum(Payment.platform_fee), 0),
            ).where(Payment.status.in_(PAID_STATUSES))
        )
    ).one()
    refunded = await _count(
        db,
        select(func.coalesce(func.sum(Payment.amount + Payment.platform_fee), 0)).where(
            Payment.status == PaymentStatus.REFUNDED
        ),
    )
    return {
        "total": total,
        "totals": {"gmv": int(sums[0]), "revenue": int(sums[1]), "refunded": refunded},
        "items": [_payment_row(p) for p in rows],
    }


@router.post("/payments/{job_id}/refund")
async def admin_refund(job_id: str, admin: AdminUser, db: DbSession) -> dict:
    payment = await payments_api.refund(job_id=job_id, agent=admin, db=db)
    job = await db.scalar(select(Job).where(Job.id == job_id))
    if job is not None:
        await notifications.notify(
            db, user_id=job.customer_id, title="Refund issued",
            sw=("Pesa zimerudishwa", f"TSh {payment.amount + payment.platform_fee:,} za {job.task} zinarudi kwako."),
            body=f"TSh {payment.amount + payment.platform_fee:,} for {job.task} is on its way back to you.",
            channels=PUSH, data={"job_id": job.id},
        )
        await db.commit()
    return {"id": payment.id, "status": payment.status.value}


@router.get("/payouts")
async def payouts(
    admin: AdminUser,
    db: DbSession,
    state: Literal["pending", "settled"] = "pending",
    limit: int = Query(default=50, le=500),
) -> dict:
    """What KAZI owes its workers, and what it has paid."""
    stmt = select(Settlement)
    stmt = stmt.where(Settlement.settled_at.is_(None) if state == "pending" else Settlement.settled_at.is_not(None))
    rows = list(await db.scalars(stmt.order_by(Settlement.created_at.asc() if state == "pending" else Settlement.settled_at.desc()).limit(limit)))
    profiles = {
        p.id: p
        for p in await db.scalars(
            select(WorkerProfile).options(selectinload(WorkerProfile.user)).where(
                WorkerProfile.id.in_({r.worker_id for r in rows})
            )
        )
    } if rows else {}
    pays = {
        p.id: p
        for p in await db.scalars(
            select(Payment).options(selectinload(Payment.job)).where(Payment.id.in_({r.payment_id for r in rows}))
        )
    } if rows else {}
    owed = await _count(db, select(func.coalesce(func.sum(Settlement.amount), 0)).where(Settlement.settled_at.is_(None)))
    return {
        "owed": owed,
        "items": [
            {
                "id": r.id,
                "amount": r.amount,
                "worker": _person(profiles[r.worker_id].user) if r.worker_id in profiles else None,
                "job_reference": pays[r.payment_id].job.reference if r.payment_id in pays else "",
                "task": pays[r.payment_id].job.task if r.payment_id in pays else "",
                "created_at": _iso(r.created_at),
                "settled_at": _iso(r.settled_at),
            }
            for r in rows
        ],
    }


class SettleIn(BaseModel):
    ids: list[str] = Field(min_length=1, max_length=500)


@router.post("/payouts/settle")
async def settle(payload: SettleIn, admin: AdminUser, db: DbSession) -> dict:
    """Marks payouts as sent to the worker's mobile money, and tells each worker."""
    rows = list(
        await db.scalars(select(Settlement).where(Settlement.id.in_(payload.ids), Settlement.settled_at.is_(None)))
    )
    now = datetime.now(UTC)
    profiles = {
        p.id: p for p in await db.scalars(select(WorkerProfile).where(WorkerProfile.id.in_({r.worker_id for r in rows})))
    } if rows else {}
    per_worker: dict[str, int] = {}
    for r in rows:
        r.settled_at = now
        payment = await db.get(Payment, r.payment_id)
        if payment is not None and payment.status is PaymentStatus.CAPTURED:
            payment.status = PaymentStatus.SETTLED
        per_worker[r.worker_id] = per_worker.get(r.worker_id, 0) + r.amount
    for worker_id, amount in per_worker.items():
        if worker_id in profiles:
            await notifications.notify(
                db, user_id=profiles[worker_id].user_id, title="Payout sent",
                sw=("Malipo yametumwa", f"TSh {amount:,} zimetumwa kwako na KAZI."),
                body=f"TSh {amount:,} has been sent to you by KAZI.", channels=PUSH + (NotificationChannel.SMS,),
            )
    await audit.record(
        db, actor_id=admin.id, action="payout.settle", entity_type="settlement", entity_id=f"{len(rows)} payouts",
        metadata={"ids": [r.id for r in rows], "total": sum(per_worker.values())},
    )
    await db.commit()
    return {"settled": len(rows), "total": sum(per_worker.values())}


# --------------------------------------------------------------------------- trust and safety


@router.get("/complaints")
async def complaints(
    admin: AgentUser, db: DbSession, state: Literal["open", "closed", "all"] = "open"
) -> list[dict]:
    stmt = select(Complaint)
    open_states = [ComplaintStatus.OPEN, ComplaintStatus.UNDER_REVIEW]
    if state == "open":
        stmt = stmt.where(Complaint.status.in_(open_states))
    elif state == "closed":
        stmt = stmt.where(Complaint.status.not_in(open_states))
    rows = list(await db.scalars(stmt.order_by(Complaint.created_at.desc()).limit(200)))
    people = await _names(db, [r.reporter_id for r in rows] + [r.subject_id for r in rows])
    return [
        {
            "id": c.id, "job_id": c.job_id, "category": c.category, "body": c.body, "status": c.status.value,
            "reporter": _person(people.get(c.reporter_id)), "subject": _person(people.get(c.subject_id)),
            "created_at": _iso(c.created_at), "resolved_at": _iso(c.resolved_at),
        }
        for c in rows
    ]


class ComplaintDecisionIn(BaseModel):
    status: ComplaintStatus
    note: str = Field(default="", max_length=1000)


@router.post("/complaints/{complaint_id}")
async def decide_complaint(complaint_id: str, payload: ComplaintDecisionIn, admin: AgentUser, db: DbSession) -> dict:
    c = await db.get(Complaint, complaint_id)
    if c is None:
        raise HTTPException(status.HTTP_404_NOT_FOUND, "Complaint not found")
    c.status = payload.status
    c.assignee_id = admin.id
    if payload.status in {ComplaintStatus.RESOLVED, ComplaintStatus.DISMISSED}:
        c.resolved_at = datetime.now(UTC)
        await notifications.notify(
            db, user_id=c.reporter_id, title="Your report was reviewed",
            body=payload.note or (
                "Thank you — we looked into it and took action." if payload.status is ComplaintStatus.RESOLVED
                else "Thank you — we looked into it and found no breach of the rules."
            ),
            channels=PUSH,
        )
    await audit.record(
        db, actor_id=admin.id, action=f"complaint.{payload.status.value}", entity_type="complaint", entity_id=c.id,
        metadata={"note": payload.note},
    )
    await db.commit()
    return {"id": c.id, "status": c.status.value}


@router.get("/disputes")
async def disputes(admin: AgentUser, db: DbSession, state: Literal["open", "closed"] = "open") -> list[dict]:
    open_states = [DisputeStatus.OPEN, DisputeStatus.UNDER_REVIEW, DisputeStatus.ESCALATED]
    stmt = select(Dispute).where(
        Dispute.status.in_(open_states) if state == "open" else Dispute.status.not_in(open_states)
    )
    rows = list(await db.scalars(stmt.order_by(Dispute.created_at.desc()).limit(200)))
    jobs = {
        j.id: j
        for j in await db.scalars(
            select(Job).options(selectinload(Job.worker).selectinload(WorkerProfile.user), selectinload(Job.payment))
            .where(Job.id.in_({d.job_id for d in rows}))
        )
    } if rows else {}
    openers = await _names(db, [d.opened_by_id for d in rows])
    out = []
    for d in rows:
        j = jobs.get(d.job_id)
        out.append(
            {
                "id": d.id, "reason": d.reason, "status": d.status.value, "resolution": d.resolution,
                "refund_amount": d.refund_amount, "created_at": _iso(d.created_at),
                "opened_by": _person(openers.get(d.opened_by_id)),
                "job": _job_row(j) if j else None,
                "payment": {"status": j.payment.status.value, "total": j.payment.amount + j.payment.platform_fee}
                if j and j.payment else None,
            }
        )
    return out


class DisputeDecisionIn(BaseModel):
    status: DisputeStatus
    resolution: str = Field(min_length=3, max_length=2000)
    refund: bool = False


@router.post("/disputes/{dispute_id}")
async def decide_dispute(dispute_id: str, payload: DisputeDecisionIn, admin: AgentUser, db: DbSession) -> dict:
    """Decides a dispute and tells both sides; a full refund can go with it."""
    d = await db.get(Dispute, dispute_id)
    if d is None:
        raise HTTPException(status.HTTP_404_NOT_FOUND, "Dispute not found")
    job = await db.scalar(
        select(Job).options(selectinload(Job.worker), selectinload(Job.payment)).where(Job.id == d.job_id)
    )
    d.status = payload.status
    d.resolution = payload.resolution
    d.assignee_id = admin.id
    if payload.status in {DisputeStatus.RESOLVED, DisputeStatus.REJECTED}:
        d.resolved_at = datetime.now(UTC)
    if payload.refund:
        if not admin.has_role(Role.ADMIN):
            raise HTTPException(status.HTTP_403_FORBIDDEN, "Only an administrator can refund a payment")
        if job is None or job.payment is None:
            raise HTTPException(status.HTTP_409_CONFLICT, "There is no payment on this job to refund")
        refunded = await payments_api.refund(job_id=job.id, agent=admin, db=db)
        d.refund_amount = refunded.amount + refunded.platform_fee
    if job is not None:
        for uid in {job.customer_id, job.worker.user_id if job.worker else None} - {None}:
            await notifications.notify(
                db, user_id=uid, title="Dispute decided", body=payload.resolution,
                sw=("Mgogoro umeamuliwa", payload.resolution),
                channels=(NotificationChannel.IN_APP, NotificationChannel.EMAIL), data={"job_id": job.id},
            )
    await audit.record(
        db, actor_id=admin.id, action="dispute.decide", entity_type="dispute", entity_id=d.id,
        metadata={"status": payload.status.value, "refund": d.refund_amount},
    )
    await db.commit()
    return {"id": d.id, "status": d.status.value, "refund_amount": d.refund_amount}


@router.get("/reviews")
async def reviews(
    admin: AgentUser,
    db: DbSession,
    status_filter: ReviewStatus | None = Query(default=None, alias="status"),
    max_rating: int | None = Query(default=None, ge=1, le=5),
    limit: int = Query(default=50, le=200),
) -> list[dict]:
    stmt = select(Review).options(selectinload(Review.author))
    if status_filter:
        stmt = stmt.where(Review.status == status_filter)
    if max_rating:
        stmt = stmt.where(Review.rating <= max_rating)
    rows = list(await db.scalars(stmt.order_by(Review.created_at.desc()).limit(limit)))
    subjects = await _names(db, [r.subject_id for r in rows])
    return [
        {
            **review_out(r).model_dump(mode="json"),
            "status": r.status.value,
            "subject_name": subjects[r.subject_id].full_name if r.subject_id in subjects else "",
            "moderation_score": r.moderation_score,
            "moderation_note": r.moderation_note,
        }
        for r in rows
    ]


@router.post("/reviews/{review_id}/{decision}")
async def moderate(review_id: str, decision: Literal["publish", "hide"], admin: AgentUser, db: DbSession) -> dict:
    review = await db.get(Review, review_id)
    if review is None:
        raise HTTPException(status.HTTP_404_NOT_FOUND, "Review not found")
    review.status = ReviewStatus.PUBLISHED if decision == "publish" else ReviewStatus.HIDDEN
    await audit.record(db, actor_id=admin.id, action=f"review.{decision}", entity_type="review", entity_id=review.id)
    await db.commit()
    return {"id": review.id, "status": review.status.value}


@router.get("/fraud-alerts")
async def fraud(admin: AgentUser, db: DbSession, reviewed: bool = False) -> list[dict]:
    rows = list(
        await db.scalars(
            select(FraudAlert).where(FraudAlert.reviewed.is_(reviewed)).order_by(FraudAlert.score.desc()).limit(200)
        )
    )
    people = await _names(db, [r.subject_id for r in rows])
    return [
        {
            "id": a.id, "score": a.score, "signals": list(a.signals or []), "job_id": a.job_id,
            "subject": _person(people.get(a.subject_id)),
            "subject_status": people[a.subject_id].status.value if a.subject_id in people else None,
            "created_at": _iso(a.created_at),
        }
        for a in rows
    ]


@router.post("/fraud-alerts/{alert_id}/reviewed")
async def fraud_reviewed(alert_id: str, admin: AgentUser, db: DbSession) -> dict:
    alert = await db.get(FraudAlert, alert_id)
    if alert is None:
        raise HTTPException(status.HTTP_404_NOT_FOUND, "Alert not found")
    alert.reviewed = True
    await audit.record(db, actor_id=admin.id, action="fraud.reviewed", entity_type="fraud_alert", entity_id=alert.id)
    await db.commit()
    return {"id": alert.id, "reviewed": True}


# --------------------------------------------------------------------------- catalogue


def _service_row(s: Service, jobs: int = 0, workers: int = 0) -> dict:
    return {
        "id": s.id, "slug": s.slug, "name_en": s.name_en, "name_sw": s.name_sw, "icon_path": s.icon_path,
        "base_price": s.base_price, "active": s.active, "sort_order": s.sort_order,
        "jobs": jobs, "workers": workers,
        "tasks": [
            {"id": t.id, "name_en": t.name_en, "name_sw": t.name_sw, "typical_duration": t.typical_duration,
             "price_min": t.price_min, "price_max": t.price_max, "active": t.active, "sort_order": t.sort_order}
            for t in sorted(s.tasks, key=lambda t: t.sort_order)
        ],
    }


@router.get("/catalog")
async def catalog(admin: AdminUser, db: DbSession) -> list[dict]:
    rows = list(await db.scalars(select(Service).order_by(Service.sort_order)))
    jobs = dict((await db.execute(select(Job.service_id, func.count()).group_by(Job.service_id))).all())
    workers = dict(
        (await db.execute(select(WorkerSkill.service_id, func.count()).group_by(WorkerSkill.service_id))).all()
    )
    return [_service_row(s, jobs.get(s.id, 0), workers.get(s.id, 0)) for s in rows]


#: A plain toolbox outline, used when an administrator adds a service without one.
DEFAULT_ICON = "M4 7.5h16v13H4zM8 7.5V4h8v3.5M4 12h16"


class ServiceIn(BaseModel):
    name_en: str = Field(min_length=2, max_length=80)
    name_sw: str = Field(min_length=2, max_length=80)
    base_price: int = Field(ge=0, le=10_000_000)
    slug: str | None = Field(default=None, max_length=64, pattern=r"^[a-z0-9-]+$")
    icon_path: str | None = None
    active: bool = True


class ServiceEditIn(BaseModel):
    name_en: str | None = Field(default=None, min_length=2, max_length=80)
    name_sw: str | None = Field(default=None, min_length=2, max_length=80)
    base_price: int | None = Field(default=None, ge=0, le=10_000_000)
    icon_path: str | None = None
    active: bool | None = None
    sort_order: int | None = None


@router.post("/catalog", status_code=status.HTTP_201_CREATED)
async def add_service(payload: ServiceIn, admin: AdminUser, db: DbSession) -> dict:
    slug = payload.slug or "-".join(payload.name_en.lower().split())
    slug = "".join(ch for ch in slug if ch.isalnum() or ch == "-")[:64]
    if await db.scalar(select(Service.id).where(Service.slug == slug)):
        raise HTTPException(status.HTTP_409_CONFLICT, f"A service called '{slug}' already exists")
    last = await db.scalar(select(func.max(Service.sort_order))) or 0
    service = Service(
        slug=slug, name_en=payload.name_en, name_sw=payload.name_sw, base_price=payload.base_price,
        icon_path=payload.icon_path or DEFAULT_ICON, active=payload.active, sort_order=last + 1,
    )
    db.add(service)
    await db.flush()
    await audit.record(db, actor_id=admin.id, action="service.create", entity_type="service", entity_id=service.id,
                       metadata={"slug": slug})
    await db.commit()
    await db.refresh(service)
    return _service_row(service)


async def _service(db, service_id: str) -> Service:
    service = await db.get(Service, service_id)
    if service is None:
        raise HTTPException(status.HTTP_404_NOT_FOUND, "Service not found")
    return service


@router.put("/catalog/{service_id}")
async def edit_service(service_id: str, payload: ServiceEditIn, admin: AdminUser, db: DbSession) -> dict:
    service = await _service(db, service_id)
    changes = payload.model_dump(exclude_none=True)
    for key, value in changes.items():
        setattr(service, key, value)
    await audit.record(db, actor_id=admin.id, action="service.edit", entity_type="service", entity_id=service.id,
                       metadata=changes)
    await db.commit()
    await db.refresh(service)
    return _service_row(service)


class TaskIn(BaseModel):
    name_en: str = Field(min_length=2, max_length=120)
    name_sw: str = Field(min_length=2, max_length=120)
    typical_duration: str = Field(min_length=1, max_length=48)
    price_min: int = Field(ge=0)
    price_max: int = Field(ge=0)
    active: bool = True


class TaskEditIn(BaseModel):
    name_en: str | None = Field(default=None, min_length=2, max_length=120)
    name_sw: str | None = Field(default=None, min_length=2, max_length=120)
    typical_duration: str | None = Field(default=None, max_length=48)
    price_min: int | None = Field(default=None, ge=0)
    price_max: int | None = Field(default=None, ge=0)
    active: bool | None = None


@router.post("/catalog/{service_id}/tasks", status_code=status.HTTP_201_CREATED)
async def add_task(service_id: str, payload: TaskIn, admin: AdminUser, db: DbSession) -> dict:
    service = await _service(db, service_id)
    if payload.price_max < payload.price_min:
        raise HTTPException(status.HTTP_422_UNPROCESSABLE_CONTENT, "The highest price must not be below the lowest")
    task = ServiceTask(service_id=service.id, sort_order=len(service.tasks), **payload.model_dump())
    db.add(task)
    await db.flush()
    await audit.record(db, actor_id=admin.id, action="task.create", entity_type="service_task", entity_id=task.id)
    await db.commit()
    await db.refresh(service)
    return _service_row(service)


@router.put("/tasks/{task_id}")
async def edit_task(task_id: str, payload: TaskEditIn, admin: AdminUser, db: DbSession) -> dict:
    task = await db.get(ServiceTask, task_id)
    if task is None:
        raise HTTPException(status.HTTP_404_NOT_FOUND, "Task not found")
    changes = payload.model_dump(exclude_none=True)
    for key, value in changes.items():
        setattr(task, key, value)
    if task.price_max < task.price_min:
        raise HTTPException(status.HTTP_422_UNPROCESSABLE_CONTENT, "The highest price must not be below the lowest")
    await audit.record(db, actor_id=admin.id, action="task.edit", entity_type="service_task", entity_id=task.id,
                       metadata=changes)
    await db.commit()
    service = await _service(db, task.service_id)
    await db.refresh(service)
    return _service_row(service)


# --------------------------------------------------------------------------- communication


SEGMENTS = Literal["all", "customers", "workers", "workers_online", "unverified", "pending", "staff"]


def _segment(segment: str):
    active = select(User.id).where(User.status == AccountStatus.ACTIVE)
    if segment == "customers":
        return active.where(~User.roles.any(Role.WORKER.value))
    if segment == "workers":
        return active.where(User.roles.any(Role.WORKER.value))
    if segment == "workers_online":
        return active.join(WorkerProfile, WorkerProfile.user_id == User.id).where(
            WorkerProfile.availability == WorkerAvailability.AVAILABLE
        )
    if segment == "unverified":
        return active.where(User.identity_status.in_([IdentityStatus.UNSUBMITTED, IdentityStatus.REJECTED]))
    if segment == "pending":
        return active.where(User.identity_status == IdentityStatus.PENDING)
    if segment == "staff":
        return active.where(or_(User.roles.any(Role.ADMIN.value), User.roles.any(Role.AGENT.value)))
    return active


@router.get("/broadcast/audience")
async def audience(segment: SEGMENTS, admin: AdminUser, db: DbSession) -> dict:
    return {"segment": segment, "count": await _count(db, select(func.count()).select_from(_segment(segment).subquery()))}


class BroadcastIn(BaseModel):
    segment: SEGMENTS
    title: str = Field(min_length=2, max_length=160)
    body: str = Field(min_length=2, max_length=2000)
    sms: bool = False


@router.post("/broadcast")
async def broadcast(payload: BroadcastIn, admin: AdminUser, db: DbSession) -> dict:
    """An announcement to a group: a new service, a holiday, a safety notice."""
    ids = list(await db.scalars(_segment(payload.segment)))
    channels = PUSH + ((NotificationChannel.SMS,) if payload.sms else ())
    for uid in ids:
        await notifications.notify(
            db, user_id=uid, title=payload.title, body=payload.body, channels=channels,
            data={"kind": "announcement"},
        )
    await audit.record(
        db, actor_id=admin.id, action="broadcast", entity_type="platform", entity_id=payload.segment,
        metadata={"title": payload.title, "body": payload.body, "recipients": len(ids), "sms": payload.sms},
    )
    await db.commit()
    return {"sent": len(ids)}


@router.get("/broadcasts")
async def broadcasts(admin: AdminUser, db: DbSession) -> list[dict]:
    rows = list(
        await db.scalars(
            select(AuditLog).where(AuditLog.action == "broadcast").order_by(AuditLog.created_at.desc()).limit(50)
        )
    )
    actors = await _names(db, [r.actor_id for r in rows])
    return [_audit_row(r, actors) for r in rows]


# --------------------------------------------------------------------------- rules


@router.get("/rules")
async def get_rules(admin: AdminUser, db: DbSession) -> dict:
    from dataclasses import asdict

    return {"rules": asdict(await rules.load(db)), "limits": rules.LIMITS}


@router.put("/rules")
async def put_rules(payload: dict, admin: AdminUser, db: DbSession) -> dict:
    from dataclasses import asdict

    before = asdict(await rules.load(db))
    try:
        saved = await rules.save(db, payload)
    except ValueError as exc:
        raise HTTPException(status.HTTP_400_BAD_REQUEST, str(exc)) from exc
    after = asdict(saved)
    await audit.record(
        db, actor_id=admin.id, action="platform.rules", entity_type="platform", entity_id="rules",
        metadata={k: {"before": before[k], "after": after[k]} for k in after if before[k] != after[k]},
    )
    await db.commit()
    return {"rules": after, "limits": rules.LIMITS}


# --------------------------------------------------------------------------- staff


@router.get("/staff")
async def staff(admin: AdminUser, db: DbSession) -> list[dict]:
    rows = await db.scalars(
        select(User)
        .where(or_(User.roles.any(Role.ADMIN.value), User.roles.any(Role.AGENT.value)), User.status != AccountStatus.DELETED)
        .order_by(User.full_name)
    )
    return [
        {**_user_row(u), "has_password": bool(u.password_hash), "locked": bool(u.locked_until and u.locked_until > datetime.now(UTC))}
        for u in rows
    ]


class StaffIn(BaseModel):
    full_name: str = Field(min_length=2, max_length=160)
    email: str = Field(min_length=5, max_length=255, pattern=r"^[^@\s]+@[^@\s]+\.[^@\s]+$")
    password: str = Field(min_length=10, max_length=200)
    role: Literal["agent", "admin"]


@router.post("/staff", status_code=status.HTTP_201_CREATED)
async def add_staff(payload: StaffIn, admin: AdminUser, db: DbSession) -> dict:
    """Creates a staff sign-in, or gives an existing account with that email a staff role."""
    email = payload.email.strip().lower()
    user = await db.scalar(select(User).where(User.email == email))
    roles_wanted = [Role.AGENT.value] if payload.role == "agent" else [Role.AGENT.value, Role.ADMIN.value]
    if user is None:
        user = User(full_name=payload.full_name, email=email, roles=roles_wanted,
                    identity_status=IdentityStatus.APPROVED, phone_verified=False)
        db.add(user)
    else:
        # Staff do not hire or work, so a personal account that becomes staff
        # stops being a customer or worker, and goes offline if it was one.
        user.roles = roles_wanted
        user.identity_status = IdentityStatus.APPROVED
        profile = await db.scalar(select(WorkerProfile).where(WorkerProfile.user_id == user.id))
        if profile is not None:
            profile.availability = WorkerAvailability.OFFLINE
    user.password_hash = hash_secret(payload.password)
    user.failed_logins = 0
    user.locked_until = None
    await db.flush()
    await audit.record(db, actor_id=admin.id, action="staff.add", entity_type="user", entity_id=user.id,
                       metadata={"role": payload.role, "email": email})
    await db.commit()
    await db.refresh(user)
    return _user_row(user)


class PasswordIn(BaseModel):
    password: str = Field(min_length=10, max_length=200)


@router.post("/staff/{user_id}/password")
async def reset_staff_password(user_id: str, payload: PasswordIn, admin: AdminUser, db: DbSession) -> dict:
    user = await _load_user(db, user_id)
    if not (user.has_role(Role.ADMIN) or user.has_role(Role.AGENT)):
        raise HTTPException(status.HTTP_409_CONFLICT, "Only staff sign in with a password")
    user.password_hash = hash_secret(payload.password)
    user.failed_logins = 0
    user.locked_until = None
    await _revoke_sessions(db, user.id)
    await audit.record(db, actor_id=admin.id, action="staff.password_reset", entity_type="user", entity_id=user.id)
    await db.commit()
    return {"id": user.id, "ok": True}


@router.delete("/staff/{user_id}")
async def remove_staff(user_id: str, admin: AdminUser, db: DbSession) -> dict:
    """Takes away staff rights. The account itself stays, as an ordinary customer."""
    user = await _load_user(db, user_id)
    if user.id == admin.id:
        raise HTTPException(status.HTTP_409_CONFLICT, "You cannot remove your own staff rights")
    if user.has_role(Role.ADMIN):
        admins = await _count(db, select(func.count()).select_from(User).where(User.roles.any(Role.ADMIN.value)))
        if admins <= 1:
            raise HTTPException(status.HTTP_409_CONFLICT, "KAZI must keep at least one administrator")
    user.roles = [r for r in (user.roles or []) if r not in {Role.ADMIN.value, Role.AGENT.value}] or [Role.CUSTOMER.value]
    user.password_hash = None
    await _revoke_sessions(db, user.id)
    await audit.record(db, actor_id=admin.id, action="staff.remove", entity_type="user", entity_id=user.id)
    await db.commit()
    return {"id": user.id, "roles": user.roles}


# --------------------------------------------------------------------------- activity


def _audit_row(r: AuditLog, actors: dict[str, User]) -> dict:
    actor = actors.get(r.actor_id) if r.actor_id else None
    return {
        "id": r.id,
        "action": r.action,
        "entity_type": r.entity_type,
        "entity_id": r.entity_id,
        "metadata": r.metadata_json,
        "actor_id": r.actor_id,
        "actor_name": actor.full_name if actor else "System",
        "created_at": _iso(r.created_at),
    }


@router.get("/activity")
async def activity(
    admin: AdminUser,
    db: DbSession,
    q: str | None = None,
    entity_type: str | None = None,
    staff_only: bool = False,
    actor: str | None = None,
    days: int | None = Query(default=None, ge=1, le=3650),
    limit: int = Query(default=50, le=500),
    offset: int = 0,
) -> dict:
    stmt = select(AuditLog)
    if q:
        like = f"%{q.strip()}%"
        stmt = stmt.where(or_(AuditLog.action.ilike(like), AuditLog.entity_id.ilike(like)))
    if entity_type:
        stmt = stmt.where(AuditLog.entity_type == entity_type)
    if days:
        stmt = stmt.where(AuditLog.created_at >= datetime.now(UTC) - timedelta(days=days))
    if actor:
        stmt = stmt.where(AuditLog.actor_id == actor)
    if staff_only:
        staff_ids = select(User.id).where(or_(User.roles.any(Role.ADMIN.value), User.roles.any(Role.AGENT.value)))
        stmt = stmt.where(AuditLog.actor_id.in_(staff_ids))
    total = await _count(db, select(func.count()).select_from(stmt.subquery()))
    rows = list(await db.scalars(stmt.order_by(AuditLog.created_at.desc()).limit(limit).offset(offset)))
    actors = await _names(db, [r.actor_id for r in rows])
    return {"total": total, "items": [_audit_row(r, actors) for r in rows]}


# --------------------------------------------------------------------------- exports


class _SafeWriter:
    """
    Writes CSV rows that a spreadsheet will not execute.

    Names, task titles and comments are typed by users; a cell starting with
    =, +, - or @ is read by Excel and Sheets as a formula, so an account named
    `=HYPERLINK(...)` would run in the administrator's spreadsheet. Such cells
    are prefixed with a quote, which shows the text as typed.
    """

    def __init__(self, writer) -> None:
        self.writer = writer

    def writerow(self, row) -> None:
        self.writer.writerow([self._safe(v) for v in row])

    @staticmethod
    def _safe(v):
        # A phone number or a negative amount is data, not a formula.
        if not isinstance(v, str) or v[:1] not in ("=", "+", "-", "@", "\t", "\r") or re.fullmatch(r"[+-]?[\d .]+", v):
            return v
        return "'" + v


@router.get("/export/{kind}")
async def export(kind: Literal["users", "workers", "jobs", "payments", "payouts", "activity"], admin: AdminUser, db: DbSession):
    """A CSV of a whole table, for the accountant, the regulator or a spreadsheet."""
    buf = io.StringIO()
    out = _SafeWriter(csv.writer(buf))
    if kind == "users":
        out.writerow(["id", "name", "phone", "email", "roles", "account", "identity", "intent", "joined"])
        for u in await db.scalars(select(User).order_by(User.created_at)):
            out.writerow([u.id, u.full_name, u.phone or "", u.email or "", " ".join(u.roles or []), u.status.value,
                          u.identity_status.value, u.intent or "", _iso(u.created_at)])
    elif kind == "workers":
        out.writerow(["id", "name", "phone", "headline", "availability", "verification", "rating", "reviews",
                      "jobs_done", "radius_km", "joined"])
        for w in await db.scalars(select(WorkerProfile).options(selectinload(WorkerProfile.user)).order_by(WorkerProfile.created_at)):
            out.writerow([w.id, w.user.full_name, w.user.phone or "", w.headline, w.availability.value,
                          w.verification.value if w.verification else "", round(w.rating, 2), w.rating_count,
                          w.completed_jobs, w.service_radius_km, _iso(w.created_at)])
    elif kind == "jobs":
        out.writerow(["reference", "task", "service", "status", "mode", "customer", "worker", "budget_min",
                      "budget_max", "agreed_price", "created"])
        for j in await db.scalars(select(Job).options(selectinload(Job.worker).selectinload(WorkerProfile.user)).order_by(Job.created_at)):
            out.writerow([j.reference, j.task, j.service.name_en, j.status.value, j.mode.value, j.customer.full_name,
                          j.worker.user.full_name if j.worker else "", j.budget_min, j.budget_max,
                          j.agreed_price or "", _iso(j.created_at)])
    elif kind == "payments":
        out.writerow(["id", "job", "status", "amount", "fee", "worker_payout", "total", "provider", "provider_ref",
                      "created", "captured", "refunded"])
        for p in await db.scalars(select(Payment).options(selectinload(Payment.job)).order_by(Payment.created_at)):
            out.writerow([p.id, p.job.reference, p.status.value, p.amount, p.platform_fee, p.worker_payout,
                          p.amount + p.platform_fee, p.provider, p.provider_ref or "", _iso(p.created_at),
                          _iso(p.captured_at) or "", _iso(p.refunded_at) or ""])
    elif kind == "payouts":
        out.writerow(["id", "worker", "phone", "amount", "created", "settled"])
        profiles = {p.id: p for p in await db.scalars(select(WorkerProfile).options(selectinload(WorkerProfile.user)))}
        for s in await db.scalars(select(Settlement).order_by(Settlement.created_at)):
            w = profiles.get(s.worker_id)
            out.writerow([s.id, w.user.full_name if w else "", w.user.phone if w else "", s.amount,
                          _iso(s.created_at), _iso(s.settled_at) or ""])
    else:
        rows = list(await db.scalars(select(AuditLog).order_by(AuditLog.created_at.desc()).limit(10_000)))
        actors = await _names(db, [r.actor_id for r in rows])
        out.writerow(["when", "who", "action", "entity_type", "entity_id", "details"])
        for r in rows:
            row = _audit_row(r, actors)
            out.writerow([row["created_at"], row["actor_name"], r.action, r.entity_type, r.entity_id, r.metadata_json or ""])
    await audit.record(db, actor_id=admin.id, action="export", entity_type="platform", entity_id=kind)
    await db.commit()
    stamp = datetime.now(UTC).strftime("%Y%m%d")
    return StreamingResponse(
        iter([buf.getvalue()]),
        media_type="text/csv",
        headers={"Content-Disposition": f'attachment; filename="kazi-{kind}-{stamp}.csv"'},
    )


# --------------------------------------------------------------------------- plans


PLAN_FILTERS = Literal["", "per_job", "plan", "trial", "cancelling", "lapsed"]


@router.get("/subscriptions")
async def subscriptions(
    admin: AdminUser,
    db: DbSession,
    who: Literal["workers", "customers"] = "workers",
    option: PLAN_FILTERS = "",
    q: str | None = None,
    limit: int = Query(default=25, le=200),
    offset: int = 0,
) -> dict:
    """
    Everyone and how they pay KAZI — per job, or on a plan (in its free days,
    renewing, cancelled to run out, or lapsed after a failed renewal) — with
    what plans have brought in.
    """
    from app.models import Subscription, SubscriptionCharge
    from app.services import billing, rules

    await rules.load(db)
    now = datetime.now(UTC)
    staff = or_(User.roles.any(Role.ADMIN.value), User.roles.any(Role.AGENT.value))
    is_worker = User.roles.any(Role.WORKER.value)

    # Each person's latest plan, if they ever had one.
    latest = (
        select(Subscription)
        .distinct(Subscription.user_id)
        .order_by(Subscription.user_id, Subscription.started_at.desc())
        .subquery()
    )
    paid = (
        select(Subscription.user_id, func.sum(SubscriptionCharge.amount).label("paid"))
        .join(SubscriptionCharge, SubscriptionCharge.subscription_id == Subscription.id)
        .where(SubscriptionCharge.status == "paid")
        .group_by(Subscription.user_id)
        .subquery()
    )
    on_plan = (latest.c.status == "active") & (latest.c.current_period_end > now)

    stmt = (
        select(User, latest, paid.c.paid)
        .outerjoin(latest, latest.c.user_id == User.id)
        .outerjoin(paid, paid.c.user_id == User.id)
        .where(~staff, is_worker if who == "workers" else ~is_worker, User.status != AccountStatus.DELETED)
    )
    if q:
        like = f"%{q.strip()}%"
        stmt = stmt.where(or_(User.full_name.ilike(like), User.phone.ilike(like)))
    if option == "per_job":
        stmt = stmt.where(or_(latest.c.id.is_(None), ~on_plan))
    elif option == "plan":
        stmt = stmt.where(on_plan)
    elif option == "trial":
        stmt = stmt.where(on_plan, latest.c.trial.is_(True))
    elif option == "cancelling":
        stmt = stmt.where(on_plan, latest.c.auto_renew.is_(False))
    elif option == "lapsed":
        stmt = stmt.where(latest.c.status == "lapsed")

    total = await _count(db, select(func.count()).select_from(stmt.subquery()))
    rows = (
        await db.execute(
            stmt.order_by(latest.c.started_at.desc().nulls_last(), User.created_at.desc()).limit(limit).offset(offset)
        )
    ).all()

    def state(r) -> str:
        if r.id is None:
            return "per_job"
        if r.status == "active" and r.current_period_end > now:
            if r.trial:
                return "trial" if r.auto_renew else "trial_cancelling"
            return "active" if r.auto_renew else "cancelling"
        if r.status == "active":
            return "renewal_due"
        return r.status  # lapsed or ended

    items = []
    for r in rows:
        user = r[0]
        s = state(r)
        items.append(
            {
                "user_id": user.id,
                "name": user.full_name,
                "phone": user.phone,
                "option": "plan" if s in ("trial", "trial_cancelling", "active", "cancelling", "renewal_due") else "per_job",
                "state": s,
                "plan": billing.PLANS[r.plan]["name"] if r.plan else None,
                "cycle": r.cycle,
                "price": r.price,
                "started_at": _iso(r.started_at),
                "renews_or_ends_at": _iso(r.current_period_end) if r.id else None,
                "paid_total": int(r.paid or 0),
            }
        )

    # The whole picture, not just this page.
    async def people(worker: bool, plan_only: bool = False) -> int:
        base = (
            select(func.count(func.distinct(User.id)))
            .select_from(User)
            .where(~staff, is_worker if worker else ~is_worker, User.status != AccountStatus.DELETED)
        )
        if plan_only:
            base = base.join(latest, latest.c.user_id == User.id).where(on_plan)
        return await _count(db, base)

    live = list(
        await db.scalars(
            select(Subscription).where(Subscription.status == "active", Subscription.current_period_end > now)
        )
    )
    since = now - timedelta(days=30)
    revenue_30d = await db.scalar(
        select(func.coalesce(func.sum(SubscriptionCharge.amount), 0)).where(
            SubscriptionCharge.status == "paid", SubscriptionCharge.created_at >= since
        )
    )
    r = rules.cached()
    return {
        "summary": {
            "workers": await people(True),
            "workers_on_plan": await people(True, True),
            "customers": await people(False),
            "customers_on_plan": await people(False, True),
            "in_trial": sum(1 for s in live if s.trial),
            "cancelling": sum(1 for s in live if not s.auto_renew),
            # What renewing plans bring in a month, weekly ones scaled up.
            "monthly_recurring": round(
                sum(s.price * (30 / 7 if s.cycle == "week" else 1) for s in live if s.auto_renew)
            ),
            "revenue_30d": int(revenue_30d or 0),
        },
        "prices": {
            "plus_weekly_price": r.plus_weekly_price,
            "plus_monthly_price": r.plus_monthly_price,
            "pro_weekly_price": r.pro_weekly_price,
            "pro_monthly_price": r.pro_monthly_price,
            "plan_trial_days": r.plan_trial_days,
            "platform_fee_rate": r.platform_fee_rate,
        },
        "total": total,
        "items": items,
    }
