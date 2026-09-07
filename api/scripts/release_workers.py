"""
One-off repair: put every worker left BUSY back to AVAILABLE.

Before workers were released on job completion they could get stuck BUSY after
a single job, which drained the pool. The code now releases them; this clears
any rows already in that state.
"""

import asyncio

from sqlalchemy import select

from app.db.session import SessionLocal
from app.models import Job, WorkerProfile
from app.models.enums import JobStatus, WorkerAvailability

#: A worker on one of these is genuinely busy and must stay that way.
ACTIVE = {
    JobStatus.WORKER_SELECTED,
    JobStatus.WORKER_EN_ROUTE,
    JobStatus.ARRIVED,
    JobStatus.IN_PROGRESS,
}


async def main() -> None:
    async with SessionLocal() as db:
        busy = list(
            await db.scalars(
                select(WorkerProfile).where(
                    WorkerProfile.availability == WorkerAvailability.BUSY
                )
            )
        )
        engaged = {
            job.worker_id
            for job in await db.scalars(select(Job).where(Job.status.in_(ACTIVE)))
        }

        freed = 0
        for worker in busy:
            if worker.id not in engaged:
                worker.availability = WorkerAvailability.AVAILABLE
                freed += 1

        await db.commit()
        print(f"{len(busy)} busy, {freed} released, {len(busy) - freed} genuinely working.")


if __name__ == "__main__":
    asyncio.run(main())
