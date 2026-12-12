"""
Uploads: what a file is allowed to be, where it goes, and who may fetch it.

Two rules carry most of the safety here.

The bytes decide the type, not the client. A `Content-Type` header is a claim
by whoever is uploading, and a browser asked to render a mislabelled file will
sniff it back to what it really is — so an "image/jpeg" holding HTML becomes a
stored, same-origin script. Every upload is identified from its leading bytes,
and anything unrecognised is refused rather than stored as "probably fine".

A fetch is authorised by a link, not by a session. An `<img>` tag cannot send
an Authorization header, so the alternatives are a cookie — which this API does
not use — or a signed, expiring URL, which is what an object store would hand
out for the same reason. The link *is* the permission: it is minted only for a
viewer who has already passed the check on the thing that embeds it, and it
stops working shortly afterwards.
"""

from __future__ import annotations

import hashlib
import uuid
from datetime import UTC, datetime, timedelta

import jwt

from app.core.config import settings
from app.models.enums import MediaKind

#: Sniffed type -> (extension, does this kind of upload accept it).
#:
#: Deliberately short. Every format here is one the clients can display and one
#: an agent can read; adding a format means deciding what happens when it is
#: rendered, so the list grows by decision rather than by default.
_SIGNATURES: tuple[tuple[bytes, str, str], ...] = (
    (b"\xff\xd8\xff", "image/jpeg", ".jpg"),
    (b"\x89PNG\r\n\x1a\n", "image/png", ".png"),
    (b"GIF87a", "image/gif", ".gif"),
    (b"GIF89a", "image/gif", ".gif"),
    (b"%PDF-", "application/pdf", ".pdf"),
)

#: What each kind of upload may be. A profile picture is never a PDF, and a
#: document may be either a photograph of an ID or a scan of one.
_ACCEPTED: dict[MediaKind, frozenset[str]] = {
    MediaKind.JOB_PHOTO: frozenset({"image/jpeg", "image/png", "image/webp", "image/heic"}),
    MediaKind.AVATAR: frozenset({"image/jpeg", "image/png", "image/webp", "image/heic"}),
    MediaKind.VERIFICATION_DOCUMENT: frozenset(
        {"image/jpeg", "image/png", "image/webp", "image/heic", "application/pdf"}
    ),
}

class UnsupportedMedia(ValueError):
    """The bytes are not a format this platform stores."""


class MediaTooLarge(ValueError):
    pass


def max_bytes(kind: MediaKind) -> int:
    mb = (
        settings.max_document_mb
        if kind is MediaKind.VERIFICATION_DOCUMENT
        else settings.max_photo_mb
    )
    return mb * 1024 * 1024


def sniff(data: bytes) -> tuple[str, str]:
    """
    Identify an upload from its leading bytes.

    Returns `(content_type, extension)`; raises `UnsupportedMedia` for anything
    not recognised — including an empty body, which is the shape a failed
    upload usually arrives in.
    """
    if not data:
        raise UnsupportedMedia("The file is empty")

    for magic, content_type, extension in _SIGNATURES:
        if data.startswith(magic):
            return content_type, extension

    # The two container formats whose marker is not at offset zero.
    if data[:4] == b"RIFF" and data[8:12] == b"WEBP":
        return "image/webp", ".webp"
    if data[4:8] == b"ftyp" and data[8:12] in (b"heic", b"heix", b"hevc", b"mif1"):
        return "image/heic", ".heic"

    raise UnsupportedMedia("Unsupported file type")


def validate(data: bytes, kind: MediaKind) -> tuple[str, str]:
    """Sniff, then check the result against what this kind of upload accepts."""
    limit = max_bytes(kind)
    if len(data) > limit:
        raise MediaTooLarge(f"Files must be {limit // (1024 * 1024)} MB or smaller")

    content_type, extension = sniff(data)
    if content_type not in _ACCEPTED[kind]:
        allowed = ", ".join(sorted(_ACCEPTED[kind]))
        raise UnsupportedMedia(f"A {kind.value} must be one of: {allowed}")
    return content_type, extension


def storage_key(kind: MediaKind, extension: str) -> str:
    """
    Where the object lives.

    Dated directories so a year's uploads are not one flat listing, and a
    random name so a key cannot be guessed from anything the owner knows. The
    key is never the permission — it is not public — but it should not be
    derivable either.
    """
    now = datetime.now(UTC)
    return f"{kind.value}/{now:%Y/%m}/{uuid.uuid4().hex}{extension}"


def checksum(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()


# --------------------------------------------------------------------------- links


def mint_url(asset_id: str, *, ttl_seconds: int | None = None) -> str:
    """
    A short-lived link to one asset, relative to the API root.

    Callers must have already decided the viewer may see it. The path is
    returned rather than an absolute URL because the two clients each know
    their own API origin and nothing else here does.
    """
    ttl = ttl_seconds or settings.media_url_ttl_seconds
    now = datetime.now(UTC)
    token = jwt.encode(
        {
            "sub": asset_id,
            "type": "media",
            "iat": int(now.timestamp()),
            "exp": int((now + timedelta(seconds=ttl)).timestamp()),
        },
        settings.jwt_secret,
        algorithm=settings.jwt_algorithm,
    )
    return f"/media/{asset_id}?t={token}"


def read_url_token(token: str) -> str:
    """
    The asset id a link grants access to.

    Raises `jwt.PyJWTError` for anything expired, tampered with, or minted for
    a different purpose — an access token is not a media link, and presenting
    one here must not work.
    """
    payload = jwt.decode(token, settings.jwt_secret, algorithms=[settings.jwt_algorithm])
    if payload.get("type") != "media":
        raise jwt.InvalidTokenError("expected a media token")
    return payload["sub"]
