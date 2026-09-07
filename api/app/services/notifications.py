"""
Notification fan-out.

Everything is written to the notifications table first, so in-app delivery works
immediately and the push/SMS/email adapters become a delivery worker over the
same rows rather than a parallel system.
"""

import logging

from sqlalchemy.ext.asyncio import AsyncSession

from app.models import Notification
from app.models.enums import NotificationChannel, NotificationStatus

log = logging.getLogger(__name__)


async def notify(
    db: AsyncSession,
    *,
    user_id: str,
    title: str,
    body: str,
    channels: tuple[NotificationChannel, ...] = (NotificationChannel.IN_APP,),
    data: dict | None = None,
) -> list[Notification]:
    created: list[Notification] = []
    for channel in channels:
        row = Notification(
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
        if channel is not NotificationChannel.IN_APP:
            log.info("notification queued: channel=%s user=%s title=%s", channel, user_id, title)
    return created
