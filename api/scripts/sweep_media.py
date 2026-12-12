"""
Deletes uploads that nothing ever referenced.

A file is uploaded before the thing that will hold it exists — a customer adds
photos while still writing the description, a worker picks documents before
pressing Submit. Most are claimed moments later. The ones that are not are from
abandoned screens, and nothing will ever claim them.

Only unattached assets past an age, so an upload belonging to a form someone is
still filling in is never taken out from under them. Attached assets are never
touched here: the record that points at one is what decides its life.

    .venv/bin/python -m scripts.sweep_media            # report only
    .venv/bin/python -m scripts.sweep_media --delete   # actually remove them
"""

import asyncio
import sys
from datetime import UTC, datetime, timedelta

from sqlalchemy import select

from app.db.session import SessionLocal
from app.models import MediaAsset
from app.services import storage

#: Long enough that a slow form is never mistaken for an abandoned one.
GRACE = timedelta(hours=24)


async def main(delete: bool) -> None:
    cutoff = datetime.now(UTC) - GRACE
    async with SessionLocal() as db:
        rows = list(
            await db.scalars(
                select(MediaAsset).where(
                    MediaAsset.attached_at.is_(None),
                    MediaAsset.created_at < cutoff,
                )
            )
        )

        total = sum(r.byte_size for r in rows)
        print(f"{len(rows)} unclaimed upload(s), {total / 1_048_576:.1f} MB")
        if not rows or not delete:
            if rows:
                print("Re-run with --delete to remove them.")
            return

        failed = 0
        for row in rows:
            try:
                await storage.get_backend(row.backend).delete(key=row.storage_key)
            except Exception as exc:  # noqa: BLE001 — one bad key must not stop the sweep
                # The row stays, so the next run tries again rather than
                # leaving a file behind with nothing left pointing at it.
                print(f"  could not remove {row.storage_key}: {exc}")
                failed += 1
                continue
            await db.delete(row)

        await db.commit()
        print(f"Removed {len(rows) - failed}; {failed} left for the next run.")


if __name__ == "__main__":
    asyncio.run(main(delete="--delete" in sys.argv))
