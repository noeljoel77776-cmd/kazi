"""
Returns the demo marketplace to a clean state.

The end-to-end scripts create jobs and assign workers; without teardown those
jobs sit open and hold the small seeded pool, so a later run finds nobody free.
This cancels anything still in flight and releases the workers — it touches jobs
and availability only, never the catalogue, accounts or migrations.

Not for production: it cancels live work.
"""

import asyncio
from datetime import UTC, datetime

from sqlalchemy import select
from sqlalchemy.orm import selectinload

from app.db.session import SessionLocal
from app.models import Job, JobEvent, JobOffer, WorkerProfile
from app.models.enums import JobStatus, OfferStatus, WorkerAvailability

#: Everything that is not a finished job.
IN_FLIGHT = {
    JobStatus.DRAFT,
    JobStatus.REQUESTED,
    JobStatus.MATCHING,
    JobStatus.BIDDING,
    JobStatus.WORKER_SELECTED,
    JobStatus.WORKER_EN_ROUTE,
    JobStatus.ARRIVED,
    JobStatus.IN_PROGRESS,
    JobStatus.COMPLETED,
    JobStatus.PAYMENT_PENDING,
}


async def main() -> None:
    async with SessionLocal() as db:
        jobs = list(
            await db.scalars(
                select(Job)
                .options(selectinload(Job.offers))
                .where(Job.status.in_(IN_FLIGHT))
            )
        )
        now = datetime.now(UTC)

        for job in jobs:
            job.status = JobStatus.CANCELLED
            job.cancelled_at = now
            job.cancel_reason = "Demo reset"
            db.add(
                JobEvent(
                    job_id=job.id,
                    status=JobStatus.CANCELLED,
                    note="Demo reset",
                )
            )
            for offer in job.offers:
                if offer.status is OfferStatus.OFFERED:
                    offer.status = OfferStatus.CANCELLED
                    offer.responded_at = now

        workers = list(
            await db.scalars(
                select(WorkerProfile).where(
                    WorkerProfile.availability == WorkerAvailability.BUSY
                )
            )
        )
        for worker in workers:
            worker.availability = WorkerAvailability.AVAILABLE

        await db.commit()
        print(
            f"Reset: {len(jobs)} job(s) cancelled, {len(workers)} worker(s) released."
        )


if __name__ == "__main__":
    asyncio.run(main())
