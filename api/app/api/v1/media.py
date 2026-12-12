"""
Upload and fetch: photos of a job, documents for an identity check, a face on
a profile.

Uploading and referencing are two steps. A file is uploaded on its own and
comes back as an id; the id is then submitted with the job or the verification
request that needs it. That is what lets a customer add photos while still
writing the description, and it is why an asset nothing has claimed yet is
visible only to the person who uploaded it.
"""

from __future__ import annotations

from datetime import UTC, datetime

import jwt
from fastapi import APIRouter, File, Form, HTTPException, Query, Response, UploadFile, status
from sqlalchemy import func, select
from sqlalchemy.ext.asyncio import AsyncSession

from app.core.config import settings
from app.api.serializers import media_out
from app.core.deps import CurrentUser, DbSession
from app.models import MediaAsset
from app.models.enums import MediaKind, Role
from app.schemas import MediaOut
from app.services import media, storage

router = APIRouter(prefix="/media", tags=["media"])


@router.post("", response_model=MediaOut, status_code=status.HTTP_201_CREATED)
async def upload(
    user: CurrentUser,
    db: DbSession,
    file: UploadFile = File(...),
    kind: MediaKind = Form(...),
) -> MediaOut:
    """
    Stores one file and returns the id to reference it by.

    The uploaded `content-type` is read and discarded: the bytes decide what
    this is, and a mismatch between the two is exactly the case worth refusing.
    """
    data = await file.read()
    try:
        content_type, extension = media.validate(data, kind)
    except media.MediaTooLarge as exc:
        raise HTTPException(status.HTTP_413_REQUEST_ENTITY_TOO_LARGE, str(exc)) from None
    except media.UnsupportedMedia as exc:
        raise HTTPException(status.HTTP_415_UNSUPPORTED_MEDIA_TYPE, str(exc)) from None

    digest = media.checksum(data)

    # The file-size cap bounds one upload; without this, a loop of them still
    # fills the disk. Counted over unattached assets only, so it limits what is
    # left lying around rather than how much work an account can post.
    loose = await db.scalar(
        select(func.count())
        .select_from(MediaAsset)
        .where(MediaAsset.owner_id == user.id, MediaAsset.attached_at.is_(None))
    )
    if (loose or 0) >= settings.max_unattached_uploads:
        raise HTTPException(
            status.HTTP_429_TOO_MANY_REQUESTS,
            "Too many unused uploads. Post or discard some before adding more.",
        )

    # The same bytes uploaded twice — a retry after a dropped connection, or a
    # customer picking the same photo again — is one object, not two.
    existing = await db.scalar(
        select(MediaAsset).where(
            MediaAsset.owner_id == user.id,
            MediaAsset.checksum == digest,
            MediaAsset.kind == kind,
        )
    )
    if existing is not None:
        return media_out(existing)

    key = media.storage_key(kind, extension)
    backend = storage.get_backend(settings.storage_backend)
    await backend.put(key=key, data=data, content_type=content_type)

    asset = MediaAsset(
        owner_id=user.id,
        kind=kind,
        backend=backend.name,
        storage_key=key,
        content_type=content_type,
        byte_size=len(data),
        checksum=digest,
    )
    db.add(asset)
    await db.commit()
    await db.refresh(asset)
    return media_out(asset)


@router.get("/{media_id}")
async def fetch(
    media_id: str,
    db: DbSession,
    t: str | None = Query(default=None, description="A signed link minted by the API"),
) -> Response:
    """
    Returns the bytes.

    Authorised by the signed link alone — see `app.services.media` for why an
    `<img>` tag leaves no other option. The signature is checked against the id
    in the path, so a link to one asset cannot be pointed at another.
    """
    if not t:
        raise HTTPException(status.HTTP_401_UNAUTHORIZED, "This link is missing its signature")
    try:
        signed_for = media.read_url_token(t)
    except jwt.PyJWTError:
        raise HTTPException(status.HTTP_403_FORBIDDEN, "This link has expired") from None
    if signed_for != media_id:
        raise HTTPException(status.HTTP_403_FORBIDDEN, "This link is for a different file")

    asset = await db.get(MediaAsset, media_id)
    if asset is None:
        raise HTTPException(status.HTTP_404_NOT_FOUND, "Not found")

    try:
        data = await storage.get_backend(asset.backend).get(key=asset.storage_key)
    except FileNotFoundError:
        raise HTTPException(status.HTTP_404_NOT_FOUND, "Not found") from None

    return Response(
        content=data,
        media_type=asset.content_type,
        headers={
            # Cacheable for the life of the link and no longer, and private so
            # a shared proxy never holds someone's identity document.
            "cache-control": "private, max-age=600",
            # Belt and braces: a stored file is never treated as a page, even
            # if the sniffing above were somehow wrong.
            "content-disposition": "inline",
            "x-content-type-options": "nosniff",
        },
    )


@router.delete("/{media_id}", status_code=status.HTTP_204_NO_CONTENT)
async def remove(media_id: str, user: CurrentUser, db: DbSession) -> None:
    """
    Discards an upload.

    Only while nothing references it. Once a job has been posted with a photo
    or a request submitted with a document, the record holding it is no longer
    the uploader's to edit — an agent may need to see what was submitted, and a
    photo the worker relied on should not vanish mid-job.
    """
    asset = await db.get(MediaAsset, media_id)
    if asset is None:
        return
    if asset.owner_id != user.id and not user.has_role(Role.ADMIN):
        raise HTTPException(status.HTTP_403_FORBIDDEN, "Not yours")
    if asset.attached_at is not None:
        raise HTTPException(
            status.HTTP_409_CONFLICT, "This file is already attached to a job or a request"
        )

    await storage.get_backend(asset.backend).delete(key=asset.storage_key)
    await db.delete(asset)
    await db.commit()


# --------------------------------------------------------------------------- attaching


async def claim(db: AsyncSession, *, ids: list[str], owner_id: str, kind: MediaKind) -> list[str]:
    """
    Marks uploads as in use by the record being created, and returns their ids.

    Called by the endpoints that accept media references. It is the one place
    that checks an id actually exists, belongs to the person submitting it, and
    is the right kind of thing — so a job cannot be posted carrying someone
    else's identity document as a "photo".
    """
    if not ids:
        return []

    wanted = list(dict.fromkeys(ids))
    assets = (
        await db.scalars(
            select(MediaAsset).where(
                MediaAsset.id.in_(wanted),
                MediaAsset.owner_id == owner_id,
                MediaAsset.kind == kind,
            )
        )
    ).all()
    found = {a.id: a for a in assets}
    missing = [i for i in wanted if i not in found]
    if missing:
        raise HTTPException(
            status.HTTP_400_BAD_REQUEST,
            f"Unknown or unusable upload: {', '.join(missing)}",
        )

    now = datetime.now(UTC)
    for asset in assets:
        if asset.attached_at is None:
            asset.attached_at = now
    return wanted


async def load(db: AsyncSession, ids: list[str] | None) -> list[MediaAsset]:
    """Assets for a list of references, in the order they were given."""
    if not ids:
        return []
    rows = (await db.scalars(select(MediaAsset).where(MediaAsset.id.in_(ids)))).all()
    by_id = {r.id: r for r in rows}
    return [by_id[i] for i in ids if i in by_id]
