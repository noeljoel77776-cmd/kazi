"""Admin panel: platform-wide management and analytics."""

from datetime import UTC, datetime, timedelta

from fastapi import APIRouter, HTTPException, Query, status
from sqlalchemy import func, select
from sqlalchemy.orm import selectinload

from app.core.deps import MARKET_ROLES, STAFF_ROLES, AdminUser, AgentUser, DbSession
from app.models import AccountVerification, AuditLog, Job, MediaAsset, Payment, Service, User, WorkerProfile
from app.models.enums import IdentityStatus, JobStatus, PaymentStatus, Role, WorkerAvailability
from app.api.serializers import registration_out, user_out
from app.schemas import RegistrationOut, RegistrationRejectIn, RoleUpdateIn, ServiceOut, UserOut
from app.services import audit, notifications

router = APIRouter(prefix="/admin", tags=["admin"])


@router.get("/users", response_model=list[UserOut])
async def list_users(
    admin: AdminUser,
    db: DbSession,
    q: str | None = None,
    role: str | None = None,
    limit: int = Query(default=50, le=200),
    offset: int = 0,
) -> list[UserOut]:
    stmt = select(User).order_by(User.created_at.desc())
    if q:
        like = f"%{q}%"
        stmt = stmt.where(User.full_name.ilike(like) | User.phone.ilike(like))
    if role:
        stmt = stmt.where(User.roles.any(role))
    rows = await db.scalars(stmt.limit(limit).offset(offset))
    return [user_out(u) for u in rows]


@router.patch("/users/{user_id}/roles", response_model=UserOut)
async def set_roles(
    user_id: str, payload: RoleUpdateIn, admin: AdminUser, db: DbSession
) -> UserOut:
    """Only an administrator may grant roles — agents cannot escalate anyone."""
    target = await db.get(User, user_id)
    if target is None:
        raise HTTPException(status.HTTP_404_NOT_FOUND, "User not found")
    wanted = set(payload.roles)
    if not wanted:
        raise HTTPException(status.HTTP_422_UNPROCESSABLE_CONTENT, "An account needs at least one role")
    if wanted & STAFF_ROLES and wanted & MARKET_ROLES:
        raise HTTPException(
            status.HTTP_409_CONFLICT,
            "Staff roles (admin, agent) cannot be combined with customer or worker. "
            "Staff run KAZI; they do not hire or work on it.",
        )
    if target.id == admin.id and Role.ADMIN not in wanted:
        raise HTTPException(status.HTTP_409_CONFLICT, "You cannot remove your own administrator role")
    if target.has_role(Role.ADMIN) and Role.ADMIN not in wanted:
        admins = await db.scalar(select(func.count()).select_from(User).where(User.roles.any(Role.ADMIN.value)))
        if (admins or 0) <= 1:
            raise HTTPException(status.HTTP_409_CONFLICT, "KAZI must keep at least one administrator")
    before = list(target.roles)
    target.roles = [r.value for r in payload.roles]
    if wanted & STAFF_ROLES:
        # Becoming staff ends any part in the marketplace.
        profile = await db.scalar(select(WorkerProfile).where(WorkerProfile.user_id == target.id))
        if profile is not None and profile.availability is not WorkerAvailability.OFFLINE:
            profile.availability = WorkerAvailability.OFFLINE
        target.identity_status = IdentityStatus.APPROVED
    await audit.record(
        db,
        actor_id=admin.id,
        action="user.set_roles",
        entity_type="user",
        entity_id=target.id,
        metadata={"before": before, "after": target.roles},
    )
    await db.commit()
    await db.refresh(target)
    return user_out(target)


@router.get("/services", response_model=list[ServiceOut])
async def all_services(admin: AdminUser, db: DbSession) -> list[Service]:
    rows = await db.scalars(select(Service).order_by(Service.sort_order))
    return list(rows)


@router.patch("/services/{service_id}", response_model=ServiceOut)
async def update_service(
    service_id: str,
    admin: AdminUser,
    db: DbSession,
    active: bool | None = None,
    base_price: int | None = None,
) -> Service:
    service = await db.get(Service, service_id)
    if service is None:
        raise HTTPException(status.HTTP_404_NOT_FOUND, "Service not found")
    if active is not None:
        service.active = active
    if base_price is not None:
        service.base_price = base_price
    await db.commit()
    await db.refresh(service)
    return service


@router.get("/analytics")
async def analytics(admin: AdminUser, db: DbSession, days: int = 30) -> dict:
    """Headline marketplace numbers for the admin dashboard."""
    since = datetime.now(UTC) - timedelta(days=days)

    async def count(stmt) -> int:
        return int(await db.scalar(stmt) or 0)

    total_users = await count(select(func.count()).select_from(User))
    total_workers = await count(select(func.count()).select_from(WorkerProfile))
    jobs_total = await count(select(func.count()).select_from(Job))
    jobs_recent = await count(
        select(func.count()).select_from(Job).where(Job.created_at >= since)
    )
    jobs_paid = await count(
        select(func.count()).select_from(Job).where(Job.status == JobStatus.PAID)
    )
    jobs_cancelled = await count(
        select(func.count()).select_from(Job).where(Job.status == JobStatus.CANCELLED)
    )

    gmv = int(
        await db.scalar(
            select(func.coalesce(func.sum(Payment.amount), 0)).where(
                Payment.status.in_([PaymentStatus.CAPTURED, PaymentStatus.SETTLED])
            )
        )
        or 0
    )
    revenue = int(
        await db.scalar(
            select(func.coalesce(func.sum(Payment.platform_fee), 0)).where(
                Payment.status.in_([PaymentStatus.CAPTURED, PaymentStatus.SETTLED])
            )
        )
        or 0
    )

    by_status = {
        row.status.value: row.n
        for row in (
            await db.execute(select(Job.status, func.count().label("n")).group_by(Job.status))
        ).all()
    }

    return {
        "window_days": days,
        "users": total_users,
        "workers": total_workers,
        "jobs": {
            "total": jobs_total,
            "recent": jobs_recent,
            "paid": jobs_paid,
            "cancelled": jobs_cancelled,
            "by_status": by_status,
        },
        "gmv": gmv,
        "platform_revenue": revenue,
        "currency": "TZS",
    }


@router.get("/audit-logs")
async def audit_logs(
    admin: AdminUser,
    db: DbSession,
    entity_type: str | None = None,
    limit: int = Query(default=100, le=500),
) -> list[dict]:
    stmt = select(AuditLog).order_by(AuditLog.created_at.desc()).limit(limit)
    if entity_type:
        stmt = stmt.where(AuditLog.entity_type == entity_type)
    rows = await db.scalars(stmt)
    return [
        {
            "id": r.id,
            "actor_id": r.actor_id,
            "action": r.action,
            "entity_type": r.entity_type,
            "entity_id": r.entity_id,
            "metadata": r.metadata_json,
            "created_at": r.created_at,
        }
        for r in rows
    ]


# --------------------------------------------------------------------------- registrations


async def _registration_page(db, rows) -> list[RegistrationOut]:
    ids = [r.document_media_id for r in rows]
    assets = {a.id: a for a in (await db.scalars(select(MediaAsset).where(MediaAsset.id.in_(ids)))).all()} if ids else {}
    return [registration_out(r, asset=assets.get(r.document_media_id)) for r in rows]


@router.get("/registrations", response_model=list[RegistrationOut])
async def list_registrations(
    admin: AgentUser,
    db: DbSession,
    status_filter: IdentityStatus = Query(default=IdentityStatus.PENDING, alias="status"),
    limit: int = Query(default=50, le=200),
) -> list[RegistrationOut]:
    """Registrations waiting for a decision, oldest first so nobody waits longest."""
    rows = (
        await db.scalars(
            select(AccountVerification)
            .options(selectinload(AccountVerification.user))
            .where(AccountVerification.status == status_filter)
            .order_by(AccountVerification.submitted_at.asc())
            .limit(limit)
        )
    ).all()
    return await _registration_page(db, rows)


async def _load_pending(db, registration_id: str) -> AccountVerification:
    row = await db.scalar(
        select(AccountVerification)
        .options(selectinload(AccountVerification.user))
        .where(AccountVerification.id == registration_id)
    )
    if row is None:
        raise HTTPException(status.HTTP_404_NOT_FOUND, "Registration not found")
    if row.status is not IdentityStatus.PENDING:
        raise HTTPException(status.HTTP_409_CONFLICT, "This registration has already been decided")
    return row


@router.post("/registrations/{registration_id}/approve", response_model=RegistrationOut)
async def approve_registration(registration_id: str, admin: AgentUser, db: DbSession) -> RegistrationOut:
    row = await _load_pending(db, registration_id)
    now = datetime.now(UTC)
    row.status = IdentityStatus.APPROVED
    row.reviewer_id = admin.id
    row.decided_at = now
    row.user.identity_status = IdentityStatus.APPROVED
    row.user.identity_note = None
    await audit.record(
        db, actor_id=admin.id, action="registration.approve", entity_type="user", entity_id=row.user_id
    )
    await notifications.notify(
        db,
        user_id=row.user_id,
        title="You're verified",
        sw=("Umethibitishwa", "Akaunti yako ya KAZI imeidhinishwa. Weka wasifu wako wa kazi uanze kupokea kazi." if row.intent == "work" else "Akaunti yako ya KAZI imeidhinishwa. Sasa unaweza kuajiri wafanyakazi."),
        body=(
            "Your KAZI account is approved. Set up your worker profile to start taking jobs."
            if row.intent == "work"
            else "Your KAZI account is approved. You can now hire workers."
        ),
    )
    await db.commit()
    return (await _registration_page(db, [row]))[0]


@router.post("/registrations/{registration_id}/reject", response_model=RegistrationOut)
async def reject_registration(
    registration_id: str, payload: RegistrationRejectIn, admin: AgentUser, db: DbSession
) -> RegistrationOut:
    row = await _load_pending(db, registration_id)
    now = datetime.now(UTC)
    row.status = IdentityStatus.REJECTED
    row.reviewer_id = admin.id
    row.review_note = payload.reason
    row.decided_at = now
    row.user.identity_status = IdentityStatus.REJECTED
    row.user.identity_note = payload.reason
    await audit.record(
        db,
        actor_id=admin.id,
        action="registration.reject",
        entity_type="user",
        entity_id=row.user_id,
        metadata={"reason": payload.reason},
    )
    await notifications.notify(
        db,
        user_id=row.user_id,
        title="Registration needs another look",
        sw=("Usajili unahitaji kuangaliwa tena", f"Hatukuweza kuthibitisha akaunti yako: {payload.reason} Tafadhali tuma tena."),
        body=f"We couldn't verify your account: {payload.reason} Please submit again.",
    )
    await db.commit()
    return (await _registration_page(db, [row]))[0]
