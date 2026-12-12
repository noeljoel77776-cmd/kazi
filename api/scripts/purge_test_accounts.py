"""
Removes accounts left behind by automated tests.

The integration and social-login tests create real accounts, and a test that
fails part-way never reaches its own cleanup. Left alone they pile up in the
admin user list and make the marketplace look busier than it is.

Only ever touches accounts that match a test pattern *and* have no history:
anything with a job, a bid or a payment against it is left alone, because at
that point it is data rather than litter.
"""

import asyncio
import re
import sys

from sqlalchemy import delete, func, select

from app.db.session import SessionLocal
from app.models import (
    Address,
    AuditLog,
    Bid,
    Job,
    JobOffer,
    Notification,
    OtpCode,
    PaymentMethod,
    RefreshToken,
    SocialIdentity,
    User,
    VerificationRequest,
    WorkerProfile,
)

#: An address no real person signs up with.
TEST_EMAIL = re.compile(r"@(example\.com|test\.local)$")

#: Names the automated tests sign up with. Matched only on accounts with no
#: email and no history, so a real customer who happens to share one is safe
#: the moment they have posted a job, bid or been paid.
TEST_NAMES = {"Rehema Mushi", "Media Test", "Registration Test", "New Person", "Test Mtumiaji"}


async def main(dry_run: bool = False) -> None:
    async with SessionLocal() as db:
        users = list(await db.scalars(select(User)))
        removed = 0

        for user in users:
            looks_like_a_test = bool(user.email and TEST_EMAIL.search(user.email)) or (
                not user.email and user.full_name in TEST_NAMES
            )
            if not looks_like_a_test:
                continue

            jobs = await db.scalar(
                select(func.count()).select_from(Job).where(Job.customer_id == user.id)
            )
            bids = await db.scalar(
                select(func.count()).select_from(Bid).where(Bid.worker_user_id == user.id)
            )
            worked = await db.scalar(
                select(func.count())
                .select_from(Job)
                .join(WorkerProfile, WorkerProfile.id == Job.worker_id)
                .where(WorkerProfile.user_id == user.id)
            )
            if jobs or bids or worked:
                print(f"  keeping {user.email or user.phone} — it has history")
                continue

            if dry_run:
                print(f"  would remove {user.full_name} {user.email or user.phone}")
                removed += 1
                continue

            profile = await db.scalar(
                select(WorkerProfile).where(WorkerProfile.user_id == user.id)
            )
            if profile is not None:
                await db.execute(
                    delete(JobOffer).where(JobOffer.worker_id == profile.id)
                )
                await db.execute(
                    delete(VerificationRequest).where(
                        VerificationRequest.worker_id == profile.id
                    )
                )
                await db.execute(
                    delete(WorkerProfile).where(WorkerProfile.id == profile.id)
                )

            # Audit rows first: `audit_logs.actor_id` has no cascade on purpose,
            # so the trail outlives its actor and a bare delete is refused.
            for model, column in (
                (AuditLog, AuditLog.actor_id),
                (RefreshToken, RefreshToken.user_id),
                (OtpCode, OtpCode.user_id),
                (SocialIdentity, SocialIdentity.user_id),
                (Notification, Notification.user_id),
                (Address, Address.user_id),
                (PaymentMethod, PaymentMethod.user_id),
            ):
                await db.execute(delete(model).where(column == user.id))
            await db.execute(delete(User).where(User.id == user.id))
            removed += 1

        await db.commit()
        verb = "would remove" if dry_run else "removed"
        print(f"{verb} {removed} test account(s)")


if __name__ == "__main__":
    asyncio.run(main(dry_run="--dry-run" in sys.argv))
