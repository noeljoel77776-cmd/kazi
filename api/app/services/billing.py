"""
How someone pays KAZI: per job, or by a monthly plan.

Customers pay only the job price — no fee. The worker is the one earning, so
KAZI's share comes from the worker:

- **Pay per job** (the default): a commission from each job, at the platform
  rate an administrator sets.
- **KAZI Pro**: a weekly or monthly price, and no commission — they keep 100%.

(KAZI Plus, a customer plan, existed briefly; old rows keep its name.)

Someone's first plan starts with free days (`plan_trial_days`); after that it
is charged to their mobile money each week or month. Cancelling stops the
renewal; the plan runs to the end of the period already paid for (or the
trial). A renewal that fails ends the plan ("lapsed") and the
person is back on pay per job — never in debt to KAZI.

Renewal happens when the plan is next looked at (opening the plan screen,
paying for a job, being paid for one), so no background job is needed for a
plan nobody is using.
"""

from __future__ import annotations

from datetime import UTC, datetime, timedelta

from fastapi import HTTPException, status
from sqlalchemy import select

from app.core.config import settings
from app.models import PaymentMethod, Subscription, SubscriptionCharge, User
from app.models.enums import NotificationChannel, PaymentStatus, Role
from app.services import notifications, rules
from app.services.payments import sandbox  # noqa: F401  (registers the provider)
from app.services.payments.base import get_provider

PERIODS = {"week": timedelta(days=7), "month": timedelta(days=30)}
PLANS = {
    "plus": {"name": "KAZI Plus", "for": "customer"},
    "pro": {"name": "KAZI Pro", "for": "worker"},
}


def plan_for(user: User) -> str | None:
    """Which plan this person could have: workers KAZI Pro; customers pay no fee, so none."""
    return "pro" if user.has_role(Role.WORKER) else None


def price_of(plan: str, cycle: str = "month") -> int:
    r = rules.cached()
    return r.pro_weekly_price if cycle == "week" else r.pro_monthly_price


async def trial_days(db, user_id: str) -> int:
    """Free days this person would get: only on their first plan ever."""
    days = rules.cached().plan_trial_days
    if days <= 0:
        return 0
    had = await db.scalar(select(Subscription.id).where(Subscription.user_id == user_id).limit(1))
    return 0 if had else days


def fee(amount: int) -> int:
    """One side's fee on a job at the platform rate."""
    return round(amount * rules.cached().platform_fee_rate)


async def _charge(db, sub: Subscription, method: PaymentMethod, amount: int) -> SubscriptionCharge:
    provider = get_provider(method.provider)
    now = datetime.now(UTC)
    key = f"sub:{sub.id}:{now:%Y%m%d}"
    result = await provider.authorize(
        amount=amount, currency=settings.currency, method_ref=method.masked_ref, idempotency_key=key
    )
    if result.status is not PaymentStatus.FAILED:
        result = await provider.capture(provider_ref=result.provider_ref or "", amount=amount)
    charge = SubscriptionCharge(
        subscription_id=sub.id,
        amount=amount,
        status="paid" if result.status is not PaymentStatus.FAILED else "failed",
        provider_ref=result.provider_ref,
        failure_reason=result.failure_reason,
    )
    db.add(charge)
    return charge


async def active(db, user_id: str) -> Subscription | None:
    """
    The person's plan if it is running now — renewing it first if a month has
    run out and it is set to renew. The caller commits.
    """
    sub = await db.scalar(
        select(Subscription)
        .where(Subscription.user_id == user_id, Subscription.status == "active")
        .order_by(Subscription.started_at.desc())
        .limit(1)
    )
    if sub is None:
        return None
    now = datetime.now(UTC)
    if sub.current_period_end > now:
        return sub
    if not sub.auto_renew:
        sub.status = "ended"
        sub.ended_at = sub.current_period_end
        return None
    method = await db.get(PaymentMethod, sub.payment_method_id) if sub.payment_method_id else None
    price = price_of(sub.plan, sub.cycle)
    charge = await _charge(db, sub, method, price) if method is not None else None
    if charge is None or charge.status != "paid":
        sub.status = "lapsed"
        sub.ended_at = now
        name = PLANS[sub.plan]["name"]
        await notifications.notify(
            db,
            user_id=user_id,
            title=f"{name} has ended",
            body=f"We could not renew {name}, so you are back on pay per job. Start it again any time from Plan & fees.",
            sw=(
                f"{name} imekwisha",
                f"Hatukuweza kufanya upya {name}, kwa hiyo sasa unalipa kwa kila kazi. Ianze tena wakati wowote kwenye Mpango na ada.",
            ),
            channels=(NotificationChannel.IN_APP, NotificationChannel.PUSH),
            data={"kind": "plan"},
        )
        return None
    sub.price = price
    sub.trial = False
    # From the end of the old period, so renewing late never shortens one.
    while sub.current_period_end <= now:
        sub.current_period_end += PERIODS[sub.cycle]
    return sub


async def subscribe(db, user: User, payment_method_id: str, cycle: str = "month") -> Subscription:
    """
    Starts the person's plan: free for the trial days on their first plan,
    otherwise charging the first period now. The caller commits.
    """
    await rules.load(db)
    if user.has_role(Role.AGENT) or user.has_role(Role.ADMIN):
        raise HTTPException(status.HTTP_403_FORBIDDEN, "Staff accounts do not have plans")
    if plan_for(user) is None:
        raise HTTPException(status.HTTP_403_FORBIDDEN, "Plans are for workers — customers pay no fees")
    if await active(db, user.id) is not None:
        raise HTTPException(status.HTTP_409_CONFLICT, "You already have a plan")
    method = await db.get(PaymentMethod, payment_method_id)
    if method is None or method.user_id != user.id:
        raise HTTPException(status.HTTP_404_NOT_FOUND, "Payment method not found")
    if cycle not in PERIODS:
        raise HTTPException(status.HTTP_422_UNPROCESSABLE_CONTENT, "Choose weekly or monthly")
    plan = plan_for(user)
    price = price_of(plan, cycle)
    free = await trial_days(db, user.id)
    now = datetime.now(UTC)
    sub = Subscription(
        user_id=user.id,
        plan=plan,
        status="active",
        price=price,
        cycle=cycle,
        trial=free > 0,
        payment_method_id=method.id,
        auto_renew=True,
        started_at=now,
        current_period_end=now + (timedelta(days=free) if free else PERIODS[cycle]),
    )
    db.add(sub)
    await db.flush()
    if free:
        return sub
    charge = await _charge(db, sub, method, price)
    if charge.status != "paid":
        sub.status = "lapsed"
        sub.ended_at = now
        await db.commit()
        raise HTTPException(
            status.HTTP_402_PAYMENT_REQUIRED,
            charge.failure_reason or "The payment did not go through",
        )
    return sub


async def job_fees(db, *, customer_id: str, worker_user_id: str | None, amount: int) -> tuple[int, int]:
    """
    (customer's fee, worker's commission) for a job. Customers never pay a
    fee; the commission is zero when the worker is on KAZI Pro.
    """
    await rules.load(db)
    commission = (
        0 if worker_user_id is not None and await active(db, worker_user_id) is not None else fee(amount)
    )
    return 0, commission


async def fees_paid(db, user: User, days: int = 30) -> int:
    """What this person gave KAZI in fees on jobs over the last `days` — what a plan would have saved."""
    from sqlalchemy import func

    from app.models import Job, Payment, WorkerProfile

    if plan_for(user) is None:
        return 0  # customers pay no fees
    since = datetime.now(UTC) - timedelta(days=days)
    done = (PaymentStatus.HELD, PaymentStatus.CAPTURED, PaymentStatus.SETTLED)
    q = (
        select(func.coalesce(func.sum(Payment.amount - Payment.worker_payout), 0))
        .join(Job, Job.id == Payment.job_id)
        .join(WorkerProfile, WorkerProfile.id == Job.worker_id)
        .where(WorkerProfile.user_id == user.id)
    )
    return int(await db.scalar(q.where(Payment.status.in_(done), Payment.created_at >= since)) or 0)
