"""Admin panel: platform-wide management and analytics."""

from datetime import UTC, datetime, timedelta

from fastapi import APIRouter, HTTPException, Query, status
from sqlalchemy import func, select

from app.core.deps import AdminUser, DbSession
from app.models import AuditLog, Job, Payment, Service, User, WorkerProfile
from app.models.enums import JobStatus, PaymentStatus
from app.schemas import RoleUpdateIn, ServiceOut, UserOut
from app.services import audit

router = APIRouter(prefix="/admin", tags=["admin"])


@router.get("/users", response_model=list[UserOut])
async def list_users(
    admin: AdminUser,
    db: DbSession,
    q: str | None = None,
    role: str | None = None,
    limit: int = Query(default=50, le=200),
    offset: int = 0,
) -> list[User]:
    stmt = select(User).order_by(User.created_at.desc())
    if q:
        like = f"%{q}%"
        stmt = stmt.where(User.full_name.ilike(like) | User.phone.ilike(like))
    if role:
        stmt = stmt.where(User.roles.any(role))
    rows = await db.scalars(stmt.limit(limit).offset(offset))
    return list(rows)


@router.patch("/users/{user_id}/roles", response_model=UserOut)
async def set_roles(
    user_id: str, payload: RoleUpdateIn, admin: AdminUser, db: DbSession
) -> User:
    """Only an administrator may grant roles — agents cannot escalate anyone."""
    target = await db.get(User, user_id)
    if target is None:
        raise HTTPException(status.HTTP_404_NOT_FOUND, "User not found")
    before = list(target.roles)
    target.roles = [r.value for r in payload.roles]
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
    return target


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
