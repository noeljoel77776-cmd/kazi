from datetime import UTC, datetime

from fastapi import APIRouter, HTTPException, status
from sqlalchemy import select
from sqlalchemy.orm import selectinload

from app.core.config import settings
from app.core.deps import AdminUser, CurrentUser, DbSession
from app.models import Job, JobEvent, Payment, PaymentMethod, PaymentTransaction, Settlement
from app.models.enums import JobStatus, NotificationChannel, PaymentStatus
from app.schemas import PayIn, PaymentOut, PaymentQuote
from app.services import audit, billing, notifications, realtime, rules
from app.services.payments import sandbox  # noqa: F401  (registers the provider)
from app.services.payments.base import get_provider

router = APIRouter(prefix="/jobs/{job_id}/payment", tags=["payments"])


def platform_fee(amount: int) -> int:
    """At the rate an administrator set; callers load the rules first."""
    return round(amount * rules.cached().platform_fee_rate)


async def _load(db, job_id: str) -> Job:
    job = await db.scalar(
        select(Job).options(selectinload(Job.payment), selectinload(Job.worker)).where(Job.id == job_id)
    )
    if job is None:
        raise HTTPException(status.HTTP_404_NOT_FOUND, "Job not found")
    return job


@router.get("/quote", response_model=PaymentQuote)
async def quote(job_id: str, user: CurrentUser, db: DbSession) -> PaymentQuote:
    job = await _load(db, job_id)
    if job.customer_id != user.id:
        raise HTTPException(status.HTTP_403_FORBIDDEN, "Not your job")
    await rules.load(db)
    amount = job.agreed_price or job.budget_max
    customer_fee, _ = await billing.job_fees(
        db, customer_id=job.customer_id, worker_user_id=job.worker.user_id if job.worker else None, amount=amount
    )
    await db.commit()
    # Customers pay the job price and nothing more.
    return PaymentQuote(
        amount=amount,
        platform_fee=customer_fee,
        total=amount + customer_fee,
        currency=settings.currency,
        plan=None,
    )


@router.post("", response_model=PaymentOut)
async def pay(job_id: str, payload: PayIn, user: CurrentUser, db: DbSession) -> Payment:
    """
    Authorises and captures the customer's payment.

    Funds are held by the platform (the `HELD` state) and only captured once the
    customer confirms the job is done, which is what this endpoint represents.
    """
    job = await _load(db, job_id)
    if job.customer_id != user.id:
        raise HTTPException(status.HTTP_403_FORBIDDEN, "Not your job")
    await rules.load(db)
    if job.status is not JobStatus.PAYMENT_PENDING:
        raise HTTPException(
            status.HTTP_409_CONFLICT, "This job is not awaiting payment"
        )
    if job.payment is not None and job.payment.status in {
        PaymentStatus.CAPTURED,
        PaymentStatus.SETTLED,
    }:
        raise HTTPException(status.HTTP_409_CONFLICT, "This job is already paid")

    method = await db.get(PaymentMethod, payload.payment_method_id)
    if method is None or method.user_id != user.id:
        raise HTTPException(status.HTTP_404_NOT_FOUND, "Payment method not found")

    amount = job.agreed_price or job.budget_max
    # Each side's fee, waived for whoever is on a monthly plan.
    fee, commission = await billing.job_fees(
        db, customer_id=job.customer_id, worker_user_id=job.worker.user_id if job.worker else None, amount=amount
    )
    provider = get_provider(method.provider)

    payment = job.payment or Payment(
        job_id=job.id,
        amount=amount,
        platform_fee=fee + commission,
        customer_fee=fee,
        worker_payout=amount - commission,
        provider=provider.name,
        currency=settings.currency,
    )
    payment.payment_method_id = method.id
    db.add(payment)
    await db.flush()

    authorized = await provider.authorize(
        amount=amount + fee,
        currency=settings.currency,
        method_ref=method.masked_ref,
        idempotency_key=f"job:{job.id}",
    )
    payment.status = authorized.status
    payment.provider_ref = authorized.provider_ref
    payment.failure_reason = authorized.failure_reason
    db.add(
        PaymentTransaction(
            payment_id=payment.id,
            status=authorized.status,
            amount=amount + fee,
            provider_ref=authorized.provider_ref,
            payload=authorized.payload,
        )
    )

    if authorized.status is PaymentStatus.FAILED:
        await db.commit()
        await db.refresh(payment)
        return payment

    payment.authorized_at = datetime.now(UTC)

    captured = await provider.capture(provider_ref=payment.provider_ref or "", amount=amount + fee)
    payment.status = captured.status
    payment.captured_at = datetime.now(UTC)
    db.add(
        PaymentTransaction(
            payment_id=payment.id,
            status=captured.status,
            amount=amount + fee,
            provider_ref=captured.provider_ref,
        )
    )

    # Worker settlement is recorded now and paid out by the settlement run.
    if job.worker_id:
        db.add(
            Settlement(payment_id=payment.id, worker_id=job.worker_id, amount=payment.worker_payout)
        )

    job.status = JobStatus.PAID
    db.add(JobEvent(job_id=job.id, status=JobStatus.PAID, actor_id=user.id, note="Payment captured"))
    # Every open app on this job hears it now — the customer's other phone,
    # the worker's — instead of showing "payment pending" until reopened.
    await realtime.publish(
        db,
        [job.customer_id, job.worker.user_id if job.worker is not None else None],
        "job",
        job_id=job.id,
        status=JobStatus.PAID.value,
    )

    if job.worker is not None:
        await notifications.notify(
            db,
            user_id=job.worker.user_id,
            title="Payment received",
            sw=("Malipo yamepokelewa", f"TSh {payment.worker_payout:,} zitalipwa kwako kwa {job.task}."),
            body=f"TSh {payment.worker_payout:,} will be settled to you for {job.task}.",
            channels=(NotificationChannel.IN_APP, NotificationChannel.PUSH),
            data={"job_id": job.id},
        )
    await audit.record(
        db,
        actor_id=user.id,
        action="payment.capture",
        entity_type="payment",
        entity_id=payment.id,
        metadata={"amount": amount, "fee": fee, "job_id": job.id},
    )
    await db.commit()
    await db.refresh(payment)
    return payment


@router.get("", response_model=PaymentOut)
async def get_payment(job_id: str, user: CurrentUser, db: DbSession) -> Payment:
    job = await _load(db, job_id)
    if job.customer_id != user.id and not (
        job.worker and job.worker.user_id == user.id
    ):
        raise HTTPException(status.HTTP_403_FORBIDDEN, "Not your job")
    if job.payment is None:
        raise HTTPException(status.HTTP_404_NOT_FOUND, "No payment for this job")
    return job.payment


@router.post("/refund", response_model=PaymentOut)
async def refund(job_id: str, agent: AdminUser, db: DbSession) -> Payment:
    """Refunds a captured payment. Administrators only: money leaving KAZI is
    an admin decision, as in the console's dispute flow."""
    job = await _load(db, job_id)
    if job.payment is None:
        raise HTTPException(status.HTTP_404_NOT_FOUND, "No payment for this job")
    payment = job.payment
    if payment.status not in {PaymentStatus.CAPTURED, PaymentStatus.SETTLED, PaymentStatus.HELD}:
        raise HTTPException(status.HTTP_409_CONFLICT, "Nothing to refund")

    provider = get_provider(payment.provider)
    result = await provider.refund(
        provider_ref=payment.provider_ref or "",
        amount=payment.amount + payment.platform_fee,
        reason="agent_refund",
    )
    payment.status = result.status
    payment.refunded_at = datetime.now(UTC)
    db.add(
        PaymentTransaction(
            payment_id=payment.id,
            status=result.status,
            amount=payment.amount + payment.platform_fee,
            provider_ref=result.provider_ref,
        )
    )
    await audit.record(
        db,
        actor_id=agent.id,
        action="payment.refund",
        entity_type="payment",
        entity_id=payment.id,
        metadata={"job_id": job.id},
    )
    await db.commit()
    await db.refresh(payment)
    return payment
