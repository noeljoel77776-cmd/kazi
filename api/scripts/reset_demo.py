"""
Returns the demo marketplace to a clean state.

The end-to-end scripts create jobs and assign workers; without teardown those
jobs sit open and hold the small seeded pool, so a later run finds nobody free.
This cancels anything still in flight, releases the workers, clears any
verification request left waiting for an agent — only one may be open per
worker, so a request from an earlier run blocks the next one from being made —
and discards uploads no job or request ever claimed, which otherwise accumulate
against the per-account cap until a run cannot upload at all.

It touches jobs, availability, pending reviews and unclaimed uploads only,
never the catalogue, accounts or migrations.

Not for production: it cancels live work.
"""

import asyncio
from datetime import UTC, datetime

from sqlalchemy import delete, select
from sqlalchemy.orm import selectinload

from app.db.session import SessionLocal
from app.models import (
    Job,
    JobEvent,
    JobOffer,
    MediaAsset,
    VerificationRequest,
    WorkerProfile,
)
from app.models.enums import (
    JobStatus,
    OfferStatus,
    VerificationStatus,
    WorkerAvailability,
)
from app.services import storage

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

        # Deleted rather than decided: a fabricated approval would hand out a
        # verification level nobody reviewed.
        pending = await db.execute(
            delete(VerificationRequest).where(
                VerificationRequest.status == VerificationStatus.PENDING
            )
        )

        # Every unclaimed upload, not just the old ones the sweep takes: a
        # reset is a deliberate "start over", so a grace period would only
        # leave the next run to trip over the last one's leftovers.
        loose = list(
            await db.scalars(select(MediaAsset).where(MediaAsset.attached_at.is_(None)))
        )
        for asset in loose:
            try:
                await storage.get_backend(asset.backend).delete(key=asset.storage_key)
            except Exception:  # noqa: BLE001 — a missing file is already the goal
                pass
            await db.delete(asset)

        await db.commit()
        print(
            f"Reset: {len(jobs)} job(s) cancelled, {len(workers)} worker(s) released, "
            f"{pending.rowcount} verification request(s) withdrawn, "
            f"{len(loose)} unclaimed upload(s) discarded."
        )


if __name__ == "__main__":
    asyncio.run(main())
