from datetime import UTC, datetime, timedelta
from typing import Literal

from fastapi import APIRouter, HTTPException, Query, status
from pydantic import BaseModel, Field
from sqlalchemy import and_, delete, func, or_, select, update

from app.api.v1.media import claim
from app.api.serializers import registration_out, review_out, user_out
from app.core.deps import CurrentUser, DbSession
from app.models import (
    AccountVerification,
    Address,
    Device,
    MediaAsset,
    Notification,
    PaymentMethod,
    Review,
    User,
)
from app.models.enums import IdentityStatus, MediaKind
from app.models.enums import NotificationChannel, NotificationStatus, ReviewStatus
from app.services import audit
from app.schemas import (
    AddressIn,
    AddressOut,
    NotificationOut,
    OnboardingIn,
    PaymentMethodIn,
    PaymentMethodOut,
    RegistrationIn,
    RegistrationOut,
    ReviewOut,
    UserOut,
    UserUpdate,
)

router = APIRouter(prefix="/me", tags=["me"])


@router.patch("", response_model=UserOut)
async def update_me(payload: UserUpdate, user: CurrentUser, db: DbSession) -> UserOut:
    """
    Edits the account.

    An absent field is left alone; a field sent as null is cleared. That
    distinction is what lets one endpoint both set and remove a profile
    picture without a second route to do the removing.
    """
    fields = payload.model_dump(exclude_unset=True)

    if "avatar_media_id" in fields:
        chosen = fields.pop("avatar_media_id")
        # An id is not proof of anything on its own: this is where a picture is
        # checked to be one this account uploaded, and to be a picture.
        await claim(db, ids=[chosen] if chosen else [], owner_id=user.id, kind=MediaKind.AVATAR)

        # The one being replaced goes back to unattached. Nothing points at it
        # any more, so it is the uploader's to delete again and the sweep's to
        # collect — otherwise every picture anyone ever changed would be kept
        # for ever by a reference that no longer exists.
        if user.avatar_media_id and user.avatar_media_id != chosen:
            previous = await db.get(MediaAsset, user.avatar_media_id)
            if previous is not None:
                previous.attached_at = None

        user.avatar_media_id = chosen

    for field, value in fields.items():
        setattr(user, field, value)
    await db.commit()
    await db.refresh(user)
    return user_out(user)


# --------------------------------------------------------------------------- addresses


@router.get("/addresses", response_model=list[AddressOut])
async def list_addresses(user: CurrentUser, db: DbSession) -> list[Address]:
    rows = await db.scalars(
        select(Address).where(Address.user_id == user.id).order_by(Address.is_default.desc())
    )
    return list(rows)


@router.post("/addresses", response_model=AddressOut, status_code=status.HTTP_201_CREATED)
async def create_address(payload: AddressIn, user: CurrentUser, db: DbSession) -> Address:
    if payload.is_default:
        await db.execute(
            update(Address).where(Address.user_id == user.id).values(is_default=False)
        )
    address = Address(user_id=user.id, **payload.model_dump())
    db.add(address)
    await db.commit()
    await db.refresh(address)
    return address


@router.delete("/addresses/{address_id}", status_code=status.HTTP_204_NO_CONTENT)
async def delete_address(address_id: str, user: CurrentUser, db: DbSession) -> None:
    address = await db.get(Address, address_id)
    if address is None or address.user_id != user.id:
        raise HTTPException(status.HTTP_404_NOT_FOUND, "Address not found")
    await db.delete(address)
    await db.commit()


# --------------------------------------------------------------------------- payment methods


@router.get("/payment-methods", response_model=list[PaymentMethodOut])
async def list_payment_methods(user: CurrentUser, db: DbSession) -> list[PaymentMethod]:
    rows = await db.scalars(
        select(PaymentMethod)
        .where(PaymentMethod.user_id == user.id)
        .order_by(PaymentMethod.is_default.desc())
    )
    return list(rows)


@router.post(
    "/payment-methods", response_model=PaymentMethodOut, status_code=status.HTTP_201_CREATED
)
async def add_payment_method(
    payload: PaymentMethodIn, user: CurrentUser, db: DbSession
) -> PaymentMethod:
    """
    Registers a payment instrument by masked reference only.

    Full instrument numbers never reach this API — the client tokenises with the
    provider first and sends the resulting handle.
    """
    data = payload.model_dump()
    # The first one is the default whatever they ticked: a payment needs one.
    has_any = await db.scalar(select(PaymentMethod.id).where(PaymentMethod.user_id == user.id).limit(1))
    if has_any is None:
        data["is_default"] = True
    if data["is_default"]:
        await db.execute(
            update(PaymentMethod).where(PaymentMethod.user_id == user.id).values(is_default=False)
        )
    method = PaymentMethod(user_id=user.id, provider="sandbox", **data)
    db.add(method)
    await db.commit()
    await db.refresh(method)
    return method


@router.post("/payment-methods/{method_id}/default", response_model=PaymentMethodOut)
async def make_default_payment_method(method_id: str, user: CurrentUser, db: DbSession) -> PaymentMethod:
    """Makes this the method a payment uses unless they pick another."""
    method = await db.get(PaymentMethod, method_id)
    if method is None or method.user_id != user.id:
        raise HTTPException(status.HTTP_404_NOT_FOUND, "Payment method not found")
    await db.execute(
        update(PaymentMethod).where(PaymentMethod.user_id == user.id).values(is_default=False)
    )
    method.is_default = True
    await db.commit()
    await db.refresh(method)
    return method


@router.delete("/payment-methods/{method_id}", status_code=status.HTTP_204_NO_CONTENT)
async def delete_payment_method(method_id: str, user: CurrentUser, db: DbSession) -> None:
    method = await db.get(PaymentMethod, method_id)
    if method is None or method.user_id != user.id:
        raise HTTPException(status.HTTP_404_NOT_FOUND, "Payment method not found")
    was_default = method.is_default
    await db.delete(method)
    await db.flush()
    # Removing the default must not leave them with methods but none chosen.
    if was_default:
        nxt = await db.scalar(select(PaymentMethod).where(PaymentMethod.user_id == user.id).limit(1))
        if nxt is not None:
            nxt.is_default = True
    await db.commit()


@router.post("/onboarding", response_model=UserOut)
async def choose_intent(payload: OnboardingIn, user: CurrentUser, db: DbSession) -> UserOut:
    """
    Records why someone signed up, and stops the app asking again.

    Choosing to work does not make anyone a worker on its own — they still have
    to say what they do and where, which is the next screen. This only settles
    the question so a returning customer is never asked it twice.
    """
    user.onboarded_at = datetime.now(UTC)
    await audit.record(
        db,
        actor_id=user.id,
        action=f"user.onboarding.{payload.intent}",
        entity_type="user",
        entity_id=user.id,
    )
    await db.commit()
    await db.refresh(user)
    return user_out(user)

# --------------------------------------------------------------------------- notifications


@router.get("/notifications", response_model=list[NotificationOut])
async def list_notifications(
    user: CurrentUser,
    db: DbSession,
    before: str | None = Query(default=None, max_length=32),
    limit: int = Query(default=30, ge=1, le=50),
) -> list[Notification]:
    """
    Newest first, a page at a time: pass the last id you have as `before` for
    the next page. A page shorter than `limit` is the end.
    """
    # In-app only. A notification fans out one row per channel, so without this
    # filter every alert appeared twice in the list — the push and SMS rows are
    # a delivery queue for the sender, not entries for the reader.
    stmt = select(Notification).where(
        Notification.user_id == user.id,
        Notification.channel == NotificationChannel.IN_APP,
    )
    if before:
        anchor = await db.get(Notification, before)
        if anchor is None or anchor.user_id != user.id:
            raise HTTPException(status.HTTP_404_NOT_FOUND, "Notification not found")
        # Keyset, not offset: new alerts arriving while someone scrolls must
        # not shift the next page and show the same rows twice.
        stmt = stmt.where(
            or_(
                Notification.created_at < anchor.created_at,
                and_(Notification.created_at == anchor.created_at, Notification.id < anchor.id),
            )
        )
    rows = await db.scalars(
        stmt.order_by(Notification.created_at.desc(), Notification.id.desc()).limit(limit)
    )
    return list(rows)


@router.get("/notifications/unread")
async def unread_count(user: CurrentUser, db: DbSession) -> dict:
    """How many in-app alerts are unread — the badge on the bell."""
    count = await db.scalar(
        select(func.count())
        .select_from(Notification)
        .where(
            Notification.user_id == user.id,
            Notification.channel == NotificationChannel.IN_APP,
            Notification.read_at.is_(None),
        )
    )
    return {"unread": int(count or 0)}


@router.post("/notifications/read-all", status_code=status.HTTP_204_NO_CONTENT)
async def mark_all_read(user: CurrentUser, db: DbSession) -> None:
    """Clears the badge: everything the person has been shown counts as seen."""
    from datetime import UTC, datetime

    await db.execute(
        update(Notification)
        .where(
            Notification.user_id == user.id,
            Notification.channel == NotificationChannel.IN_APP,
            Notification.read_at.is_(None),
        )
        .values(read_at=datetime.now(UTC), status=NotificationStatus.READ)
    )
    await db.commit()


@router.post("/notifications/{notification_id}/read", status_code=status.HTTP_204_NO_CONTENT)
async def mark_read(notification_id: str, user: CurrentUser, db: DbSession) -> None:
    from datetime import UTC, datetime

    row = await db.get(Notification, notification_id)
    if row is None or row.user_id != user.id:
        raise HTTPException(status.HTTP_404_NOT_FOUND, "Notification not found")
    row.read_at = datetime.now(UTC)
    row.status = NotificationStatus.READ
    await db.commit()


# --------------------------------------------------------------------------- push devices


class DeviceIn(BaseModel):
    token: str = Field(min_length=20, max_length=255)
    platform: Literal["android", "ios"]


@router.post("/devices", status_code=status.HTTP_204_NO_CONTENT)
async def register_device(payload: DeviceIn, user: CurrentUser, db: DbSession) -> None:
    """
    This phone wants pushes for this account. Called after every sign-in and
    whenever the provider rotates the token.

    A token belongs to one install, so if someone else signed in on this phone
    before, the token moves to the new account — the last person's alerts must
    not keep arriving on a phone they handed on.
    """
    device = await db.scalar(select(Device).where(Device.push_token == payload.token))
    if device is None:
        db.add(Device(user_id=user.id, push_token=payload.token, platform=payload.platform))
    else:
        device.user_id = user.id
        device.platform = payload.platform
        device.last_seen_at = datetime.now(UTC)
    await db.commit()


@router.delete("/devices/{token}", status_code=status.HTTP_204_NO_CONTENT)
async def forget_device(token: str, user: CurrentUser, db: DbSession) -> None:
    """Signing out: stop sending this account's pushes to this phone."""
    await db.execute(delete(Device).where(Device.push_token == token, Device.user_id == user.id))
    await db.commit()


# --------------------------------------------------------------------------- reviews about me


@router.get("/reviews", response_model=list[ReviewOut])
async def my_reviews(user: CurrentUser, db: DbSession) -> list[ReviewOut]:
    rows = await db.scalars(
        select(Review)
        .where(Review.subject_id == user.id, Review.status == ReviewStatus.PUBLISHED)
        .order_by(Review.created_at.desc())
    )
    return [review_out(r) for r in rows]


# --------------------------------------------------------------------------- registration

#: Tanzania, mainland and Zanzibar, with a small margin. KAZI serves people who
#: live here, so a home pinned outside it is a mistake or a test.
_TZ_BOUNDS = (-11.9, -0.9, 29.2, 40.6)  # south, north, west, east


def _in_tanzania(lat: float, lng: float) -> bool:
    south, north, west, east = _TZ_BOUNDS
    return south <= lat <= north and west <= lng <= east


@router.get("/registration", response_model=RegistrationOut | None)
async def my_registration(user: CurrentUser, db: DbSession) -> RegistrationOut | None:
    """The latest registration submission, so the client can show its state."""
    row = await db.scalar(
        select(AccountVerification)
        .where(AccountVerification.user_id == user.id)
        .order_by(AccountVerification.submitted_at.desc())
        .limit(1)
    )
    if row is None:
        return None
    asset = await db.get(MediaAsset, row.document_media_id)
    return registration_out(row, asset=asset)


@router.post("/registration", response_model=UserOut)
async def submit_registration(payload: RegistrationIn, user: CurrentUser, db: DbSession) -> UserOut:
    """
    Registers the account: a citizenship document and the place they live.

    Required of every customer and worker before they can hire or work. The
    device's own GPS fix is required alongside the pin — registering with
    location turned off is refused, because the home location is the point.
    """
    if user.identity_status is IdentityStatus.APPROVED:
        raise HTTPException(status.HTTP_409_CONFLICT, "This account is already verified")
    if user.identity_status is IdentityStatus.PENDING:
        raise HTTPException(status.HTTP_409_CONFLICT, "Your registration is already being reviewed")
    if not _in_tanzania(payload.lat, payload.lng):
        raise HTTPException(
            status.HTTP_422_UNPROCESSABLE_ENTITY,
            "Mark where you live in Tanzania on the map",
        )

    await claim(
        db,
        ids=[payload.document_media_id],
        owner_id=user.id,
        kind=MediaKind.VERIFICATION_DOCUMENT,
    )

    row = AccountVerification(
        user_id=user.id,
        intent=payload.intent,
        document_type=payload.document_type,
        document_media_id=payload.document_media_id,
        document_number=(payload.document_number or "").strip() or None,
        lat=payload.lat,
        lng=payload.lng,
        gps_lat=payload.gps_lat,
        gps_lng=payload.gps_lng,
        accuracy_m=payload.accuracy_m,
        place_label=payload.place_label,
        status=IdentityStatus.PENDING,
    )
    db.add(row)

    # The pin becomes their home address, so posting a job later starts from it.
    await db.execute(update(Address).where(Address.user_id == user.id).values(is_default=False))
    db.add(
        Address(
            user_id=user.id,
            label="Home",
            line1=payload.place_label or f"{payload.lat:.5f}, {payload.lng:.5f}",
            lat=payload.lat,
            lng=payload.lng,
            is_default=True,
        )
    )

    user.identity_status = IdentityStatus.PENDING
    user.identity_note = None
    user.intent = payload.intent
    # Registering answers the "why are you here" question too.
    user.onboarded_at = user.onboarded_at or datetime.now(UTC)
    await db.flush()
    await audit.record(
        db,
        actor_id=user.id,
        action="registration.submit",
        entity_type="account_verification",
        entity_id=row.id,
        metadata={"document_type": payload.document_type.value},
    )
    await db.commit()
    await db.refresh(user)
    return user_out(user)


# --------------------------------------------------------------------------- conversations


@router.get("/conversations")
async def my_conversations(user: CurrentUser, db: DbSession) -> list[dict]:
    """
    Every job conversation this person is part of, newest first: who it is
    with, the job, the last message and how many are unread — the inbox behind
    the chat icon. A job only has a conversation once it has both a customer
    and a worker, so that is what is listed.
    """
    from sqlalchemy import func, or_
    from sqlalchemy.orm import raiseload, selectinload

    from app.models import Job, Message, WorkerProfile
    from app.models.enums import JobStatus

    # Only what the inbox shows. Job eager-loads a dozen relations by default
    # (events, payments, offers, photos, bids and their messages...); polled
    # every five seconds by every open app, that was twenty queries a call.
    jobs = list(
        await db.scalars(
            select(Job)
            .options(
                raiseload("*"),
                selectinload(Job.worker).options(raiseload("*"), selectinload(WorkerProfile.user).raiseload("*")),
                selectinload(Job.customer).raiseload("*"),
            )
            .join(WorkerProfile, WorkerProfile.id == Job.worker_id)
            .where(
                or_(Job.customer_id == user.id, WorkerProfile.user_id == user.id),
                Job.status != JobStatus.CANCELLED,
            )
            .order_by(Job.updated_at.desc())
            .limit(50)
        )
    )
    if not jobs:
        return []
    ids = [j.id for j in jobs]
    last = {
        m.job_id: m
        for m in await db.scalars(
            select(Message)
            .options(raiseload("*"))
            .where(Message.job_id.in_(ids))
            .order_by(Message.job_id, Message.created_at.desc())
            .distinct(Message.job_id)
        )
    }
    unread = dict(
        (
            await db.execute(
                select(Message.job_id, func.count(Message.id))
                .where(Message.job_id.in_(ids), Message.sender_id != user.id, Message.read_at.is_(None))
                .group_by(Message.job_id)
            )
        ).all()
    )
    # An inbox of conversations, not of every job ever: one is listed if
    # something was said, or if the job is still under way and might need it.
    live = {
        JobStatus.WORKER_SELECTED, JobStatus.WORKER_EN_ROUTE, JobStatus.ARRIVED,
        JobStatus.IN_PROGRESS, JobStatus.COMPLETED, JobStatus.PAYMENT_PENDING,
    }
    jobs = [j for j in jobs if j.id in last or j.status in live]
    out = []
    for j in jobs:
        as_worker = j.worker is not None and j.worker.user_id == user.id
        other = j.customer if as_worker else (j.worker.user if j.worker else None)
        m = last.get(j.id)
        out.append(
            {
                "job_id": j.id,
                "task": j.task,
                "status": j.status.value,
                "as_worker": as_worker,
                "with_name": other.full_name if other else "",
                "with_phone": other.phone if other else None,
                "last_message": m.body if m else None,
                "last_from_me": bool(m and m.sender_id == user.id),
                "last_at": (m.created_at if m else j.updated_at).isoformat(),
                "unread": unread.get(j.id, 0),
            }
        )
    # The freshest conversation first, whether the news is a message or a job.
    out.sort(key=lambda c: c["last_at"], reverse=True)
    return out


# --------------------------------------------------------------------------- spending


@router.get("/spending")
async def my_spending(user: CurrentUser, db: DbSession) -> dict:
    """
    What a customer has spent on KAZI, and what they still owe.

    Spent counts payments that went through (captured or settled) for jobs
    they posted; refunds are shown apart and never counted as spent. "To pay"
    is work finished and waiting for them to pay — the worker is waiting too.
    Months are Dar es Salaam months.
    """
    from zoneinfo import ZoneInfo

    from app.models import Job, Payment, Service
    from app.models.enums import JobStatus, PaymentStatus

    eat = ZoneInfo("Africa/Dar_es_Salaam")
    now = datetime.now(eat)
    month_start = now.replace(day=1, hour=0, minute=0, second=0, microsecond=0)
    last_month_start = (month_start - timedelta(days=1)).replace(day=1)

    rows = (
        await db.execute(
            select(Payment, Job, Service)
            .join(Job, Job.id == Payment.job_id)
            .join(Service, Service.id == Job.service_id)
            .where(Job.customer_id == user.id)
            .order_by(Payment.captured_at.desc().nullslast(), Payment.created_at.desc())
            .limit(500)
        )
    ).all()
    paid_states = (PaymentStatus.CAPTURED, PaymentStatus.SETTLED)
    paid = [(p, j, s) for p, j, s in rows if p.status in paid_states]
    refunded = [(p, j, s) for p, j, s in rows if p.status is PaymentStatus.REFUNDED]

    def when(p: Payment) -> datetime:
        return (p.captured_at or p.created_at).astimezone(eat)

    # What they actually paid: the job and their service fee (zero on Plus).
    total = sum(p.amount + p.customer_fee for p, _, _ in paid)
    this_month = sum(p.amount + p.customer_fee for p, _, _ in paid if when(p) >= month_start)
    last_month = sum(p.amount + p.customer_fee for p, _, _ in paid if last_month_start <= when(p) < month_start)

    by_service: dict[str, dict] = {}
    for p, _, svc in paid:
        row = by_service.setdefault(
            svc.slug, {"slug": svc.slug, "name_en": svc.name_en, "name_sw": svc.name_sw, "total": 0, "jobs": 0}
        )
        row["total"] += p.amount + p.customer_fee
        row["jobs"] += 1

    months = []
    cursor = month_start
    for _ in range(6):
        nxt = (cursor + timedelta(days=32)).replace(day=1)
        months.append(
            {
                "month": cursor.strftime("%Y-%m"),
                "total": sum(p.amount + p.customer_fee for p, _, _ in paid if cursor <= when(p) < nxt),
            }
        )
        cursor = (cursor - timedelta(days=1)).replace(day=1)
    months.reverse()

    due = list(
        await db.scalars(
            select(Job)
            .where(Job.customer_id == user.id, Job.status == JobStatus.PAYMENT_PENDING)
            .order_by(Job.completed_at.desc().nullslast())
        )
    )
    due_amount = lambda j: j.agreed_price or j.budget_max  # noqa: E731

    return {
        "currency": "TZS",
        "total": total,
        "this_month": this_month,
        "last_month": last_month,
        "jobs_paid": len(paid),
        "average": round(total / len(paid)) if paid else 0,
        "refunded": sum(p.amount for p, _, _ in refunded),
        "by_service": sorted(by_service.values(), key=lambda r: r["total"], reverse=True),
        "by_month": months,
        "to_pay": [
            {
                "job_id": j.id,
                "task": j.task,
                "reference": j.reference,
                "amount": due_amount(j),
                "completed_at": j.completed_at.isoformat() if j.completed_at else None,
            }
            for j in due
        ],
        "to_pay_total": sum(due_amount(j) for j in due),
        "recent": [
            {
                "job_id": j.id,
                "task": j.task,
                "service_en": s.name_en,
                "service_sw": s.name_sw,
                "amount": p.amount + p.customer_fee,
                "status": p.status.value,
                "date": when(p).isoformat(),
            }
            for p, j, s in sorted(paid + refunded, key=lambda r: when(r[0]), reverse=True)[:20]
        ],
    }


# --------------------------------------------------------------------------- plan & fees


def _plan_out(user, sub, charges, *, trial_days: int, fees_30d: int) -> dict:
    from app.services import billing, rules

    plan = billing.plan_for(user)
    r = rules.cached()
    month = billing.price_of("pro", "month")
    return {
        "role": "worker" if plan == "pro" else "customer",
        "fee_rate": r.platform_fee_rate,
        # Customers pay no fees, so there is no plan to offer them.
        "plan": None if plan is None else {
            "code": plan,
            "name": billing.PLANS[plan]["name"],
            "price": month,
            "prices": {"week": billing.price_of(plan, "week"), "month": month},
            # Earn (worker) or spend (customer) more than this in a month and
            # the monthly plan costs less than the fees.
            "break_even": round(month / r.platform_fee_rate) if r.platform_fee_rate else 0,
        },
        "trial_days": trial_days,
        "fees_last_30_days": fees_30d,
        "current": (
            {
                "plan": sub.plan,
                "name": billing.PLANS[sub.plan]["name"],
                "price": sub.price,
                "cycle": sub.cycle,
                "trial": sub.trial,
                "auto_renew": sub.auto_renew,
                "renews_or_ends_at": sub.current_period_end.isoformat(),
                "started_at": sub.started_at.isoformat(),
                "payment_method_id": sub.payment_method_id,
            }
            if sub is not None
            else None
        ),
        "charges": [
            {"amount": c.amount, "status": c.status, "date": c.created_at.isoformat()} for c in charges
        ],
    }


async def _billing_view(db, user) -> dict:
    from app.models import Subscription, SubscriptionCharge
    from app.services import billing, rules

    await rules.load(db)
    sub = await billing.active(db, user.id)
    await db.flush()  # a renewal just charged belongs in the list below
    charges = list(
        await db.scalars(
            select(SubscriptionCharge)
            .join(Subscription, Subscription.id == SubscriptionCharge.subscription_id)
            .where(Subscription.user_id == user.id)
            .order_by(SubscriptionCharge.created_at.desc())
            .limit(12)
        )
    )
    trial = 0 if sub is not None or billing.plan_for(user) is None else await billing.trial_days(db, user.id)
    fees_30d = await billing.fees_paid(db, user)
    await db.commit()
    return _plan_out(user, sub, charges, trial_days=trial, fees_30d=fees_30d)


@router.get("/billing")
async def my_billing(user: CurrentUser, db: DbSession) -> dict:
    """
    How this person pays KAZI: per job (the default) or a monthly plan —
    KAZI Plus for customers (no service fee), KAZI Pro for workers (no
    commission) — with the price, the renewal date and past charges.
    """
    return await _billing_view(db, user)


class SubscribeIn(BaseModel):
    payment_method_id: str
    cycle: Literal["week", "month"] = "month"


@router.post("/billing/subscribe")
async def subscribe(payload: SubscribeIn, user: CurrentUser, db: DbSession) -> dict:
    """Starts the plan, weekly or monthly — free days first on someone's first plan."""
    from app.services import billing

    sub = await billing.subscribe(db, user, payload.payment_method_id, payload.cycle)
    await audit.record(
        db, actor_id=user.id, action="plan.subscribe", entity_type="subscription", entity_id=sub.id,
        metadata={"plan": sub.plan, "price": sub.price, "cycle": sub.cycle, "trial": sub.trial},
    )
    await db.commit()
    return await _billing_view(db, user)


@router.post("/billing/cancel")
async def cancel_plan(user: CurrentUser, db: DbSession) -> dict:
    """Stops the renewal. The plan runs to the end of the period already paid for."""
    from app.services import billing

    sub = await billing.active(db, user.id)
    if sub is None:
        raise HTTPException(status.HTTP_409_CONFLICT, "You do not have a plan")
    sub.auto_renew = False
    await audit.record(db, actor_id=user.id, action="plan.cancel", entity_type="subscription", entity_id=sub.id)
    await db.commit()
    return await _billing_view(db, user)


@router.post("/billing/resume")
async def resume_plan(user: CurrentUser, db: DbSession) -> dict:
    """Changed their mind before the month ran out: the plan renews again."""
    from app.services import billing

    sub = await billing.active(db, user.id)
    if sub is None:
        raise HTTPException(status.HTTP_409_CONFLICT, "You do not have a plan")
    sub.auto_renew = True
    await db.commit()
    return await _billing_view(db, user)
