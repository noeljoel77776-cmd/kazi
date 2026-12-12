"""
Notification fan-out.

Everything is written to the notifications table first, so in-app delivery works
immediately and the push/SMS/email adapters become a delivery worker over the
same rows rather than a parallel system.
"""

import logging
import uuid

from sqlalchemy.ext.asyncio import AsyncSession

from app.models import Notification
from app.models.enums import NotificationChannel, NotificationStatus
from app.services import realtime

log = logging.getLogger(__name__)


async def notify(
    db: AsyncSession,
    *,
    user_id: str,
    title: str,
    body: str,
    channels: tuple[NotificationChannel, ...] = (NotificationChannel.IN_APP,),
    data: dict | None = None,
    sw: tuple[str, str] | None = None,
) -> list[Notification]:
    """
    Tells someone something, in their language: `sw` is the Swahili title and
    body, used when the recipient's account is set to Swahili.
    """
    if sw is not None:
        from app.models import User

        person = await db.get(User, user_id)
        if person is not None and person.locale == "sw":
            title, body = sw
    created: list[Notification] = []
    for channel in channels:
        row = Notification(
            # Set here rather than on flush, so the live event below can name it.
            id=uuid.uuid4().hex,
            user_id=user_id,
            channel=channel,
            title=title,
            body=body,
            data=data,
            # In-app is delivered by the read API, so it is immediately available.
            status=(
                NotificationStatus.SENT
                if channel is NotificationChannel.IN_APP
                else NotificationStatus.QUEUED
            ),
        )
        db.add(row)
        created.append(row)
        if channel not in (NotificationChannel.IN_APP, NotificationChannel.PUSH):
            log.info("notification queued: channel=%s user=%s title=%s", channel, user_id, title)
    wants_push = NotificationChannel.PUSH in channels
    in_app = next((r for r in created if r.channel is NotificationChannel.IN_APP), None)
    if in_app is not None or wants_push:
        # The open app hears it now — the bell, whatever the news is about, and
        # the words for a system notification it shows straight away — and, on
        # commit, the push sender wakes to reach the phone in a pocket. Only
        # this person's own sockets receive it.
        await realtime.publish(
            db,
            [user_id] if in_app is not None else [],
            "notification",
            wake="push" if wants_push else None,
            job_id=(data or {}).get("job_id"),
            offer_id=(data or {}).get("offer_id"),
            kind=(data or {}).get("kind"),
            notification_id=in_app.id if in_app is not None else None,
            title=title[:120],
            body=body[:280],
        )
    return created
