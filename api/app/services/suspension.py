"""
Suspending and reinstating an account — the same steps from either console.

A suspended person stays signed in, read-only: they can see why (a banner and
a notification), their jobs and their messages, and still pay for work
already done. What stops at once is new work: their open bids are withdrawn,
offers waiting on them are cancelled, a worker goes offline and drops out of
every list and automatic offer, and every trading action is refused with the
reason (see `require_verified`).

Before this an admin suspension signed the person out everywhere, so the
reason sent to them could never be read in the app; an agent's sent nothing.
"""

from __future__ import annotations

from datetime import UTC, datetime

from sqlalchemy import select

from app.models import Bid, Job, JobOffer, User, WorkerProfile
from app.models.enums import (
    OPEN_BID_STATUSES,
    AccountStatus,
    BidStatus,
    NotificationChannel,
    OfferStatus,
    WorkerAvailability,
)
from app.services import notifications, realtime

APPEAL = "msaada@kazi.co.tz"


async def suspend(db, user: User, reason: str) -> dict:
    """Locks the account for new work and tells the person why. The caller commits."""
    reason = reason.strip()
    user.status = AccountStatus.SUSPENDED
    user.suspended_reason = reason

    withdrawn = 0
    affected_customers: set[str] = set()
    profile = await db.scalar(select(WorkerProfile).where(WorkerProfile.user_id == user.id))
    if profile is not None:
        if profile.availability is WorkerAvailability.AVAILABLE:
            profile.availability = WorkerAvailability.OFFLINE
        bids = list(
            await db.scalars(
                select(Bid).where(Bid.worker_user_id == user.id, Bid.status.in_(OPEN_BID_STATUSES))
            )
        )
        for bid in bids:
            bid.status = BidStatus.WITHDRAWN
            withdrawn += 1
        offers = list(
            await db.scalars(
                select(JobOffer).where(
                    JobOffer.worker_id == profile.id, JobOffer.status == OfferStatus.OFFERED
                )
            )
        )
        now = datetime.now(UTC)
        for offer in offers:
            offer.status = OfferStatus.CANCELLED
            offer.responded_at = now
        job_ids = {b.job_id for b in bids} | {o.job_id for o in offers}
        if job_ids:
            affected_customers = set(
                await db.scalars(select(Job.customer_id).where(Job.id.in_(job_ids)))
            )
            for customer_id in affected_customers:
                # Their bid lists drop the withdrawn price at once.
                await realtime.publish(db, [customer_id], "bids", job_id=None)

    await notifications.notify(
        db,
        user_id=user.id,
        title="Account suspended",
        body=(
            f"Your KAZI account has been suspended: {reason} "
            "You cannot take or post jobs until it is reinstated. "
            f"To appeal, contact {APPEAL}."
        ),
        sw=(
            "Akaunti imesimamishwa",
            f"Akaunti yako ya KAZI imesimamishwa: {reason} "
            "Huwezi kuchukua wala kutuma kazi hadi irudishwe. "
            f"Kukata rufaa, wasiliana na {APPEAL}.",
        ),
        channels=(NotificationChannel.IN_APP, NotificationChannel.PUSH, NotificationChannel.SMS),
        data={"kind": "account"},
    )
    # Open apps update now: the banner appears and trading controls lock.
    await realtime.publish(db, [user.id], "account", status="suspended")
    return {"bids_withdrawn": withdrawn, "customers_told": len(affected_customers)}


async def reinstate(db, user: User) -> None:
    """Back to normal, and the person is told. The caller commits."""
    user.status = AccountStatus.ACTIVE
    user.suspended_reason = None
    await notifications.notify(
        db,
        user_id=user.id,
        title="Account restored",
        body="Your KAZI account is active again. You can take and post jobs.",
        sw=("Akaunti imerudishwa", "Akaunti yako ya KAZI inatumika tena. Unaweza kuchukua na kutuma kazi."),
        channels=(NotificationChannel.IN_APP, NotificationChannel.PUSH, NotificationChannel.SMS),
        data={"kind": "account"},
    )
    await realtime.publish(db, [user.id], "account", status="active")
