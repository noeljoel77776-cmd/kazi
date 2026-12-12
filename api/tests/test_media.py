"""
What an upload is allowed to be, and who can fetch one back.

The two rules worth a test: the bytes decide the type rather than the header,
and a link is a permission with an expiry on it.
"""

import time

import jwt
import pytest

from app.core.config import settings
from app.models.enums import MediaKind
from app.services import media
from app.services.storage import LocalStorage, get_backend, registered_names

pytestmark = pytest.mark.anyio

JPEG = b"\xff\xd8\xff\xe0" + b"\x00" * 64
PNG = b"\x89PNG\r\n\x1a\n" + b"\x00" * 64
PDF = b"%PDF-1.7\n" + b"\x00" * 64
WEBP = b"RIFF\x24\x00\x00\x00WEBPVP8 " + b"\x00" * 32
HEIC = b"\x00\x00\x00\x18ftypheic" + b"\x00" * 32


# --------------------------------------------------------------------------- sniffing


def test_the_bytes_decide_the_type():
    assert media.sniff(JPEG) == ("image/jpeg", ".jpg")
    assert media.sniff(PNG) == ("image/png", ".png")
    assert media.sniff(PDF) == ("application/pdf", ".pdf")
    assert media.sniff(WEBP) == ("image/webp", ".webp")
    assert media.sniff(HEIC) == ("image/heic", ".heic")


def test_a_file_calling_itself_an_image_is_still_refused():
    """The case the sniffing exists for: HTML uploaded as image/jpeg."""
    with pytest.raises(media.UnsupportedMedia):
        media.sniff(b"<html><script>alert(1)</script></html>")


def test_an_empty_upload_is_refused_rather_than_stored():
    with pytest.raises(media.UnsupportedMedia):
        media.sniff(b"")


def test_a_document_may_be_a_pdf_but_a_profile_picture_may_not():
    assert media.validate(PDF, MediaKind.VERIFICATION_DOCUMENT)[0] == "application/pdf"
    with pytest.raises(media.UnsupportedMedia):
        media.validate(PDF, MediaKind.AVATAR)
    with pytest.raises(media.UnsupportedMedia):
        media.validate(PDF, MediaKind.JOB_PHOTO)


def test_a_photo_over_the_cap_is_refused():
    oversized = JPEG + b"\x00" * media.max_bytes(MediaKind.JOB_PHOTO)
    with pytest.raises(media.MediaTooLarge):
        media.validate(oversized, MediaKind.JOB_PHOTO)


def test_a_document_is_allowed_to_be_larger_than_a_photo():
    assert media.max_bytes(MediaKind.VERIFICATION_DOCUMENT) > media.max_bytes(
        MediaKind.JOB_PHOTO
    )


def test_a_storage_key_is_not_guessable_from_anything_the_owner_knows():
    first = media.storage_key(MediaKind.JOB_PHOTO, ".jpg")
    second = media.storage_key(MediaKind.JOB_PHOTO, ".jpg")
    assert first != second
    assert first.startswith("job_photo/")
    assert first.endswith(".jpg")


# --------------------------------------------------------------------------- links


def test_a_link_grants_the_asset_it_was_minted_for():
    url = media.mint_url("asset_1")
    token = url.split("t=")[1]
    assert media.read_url_token(token) == "asset_1"


def test_a_link_stops_working():
    url = media.mint_url("asset_1", ttl_seconds=-1)
    with pytest.raises(jwt.ExpiredSignatureError):
        media.read_url_token(url.split("t=")[1])


def test_an_access_token_is_not_a_media_link():
    """Otherwise every signed-in client could read every asset by id."""
    from app.core.security import create_token

    with pytest.raises(jwt.InvalidTokenError):
        media.read_url_token(create_token("user_1", "access"))


def test_a_link_signed_with_the_wrong_key_is_refused():
    forged = jwt.encode(
        {"sub": "asset_1", "type": "media", "exp": int(time.time()) + 60},
        "not-the-signing-key-and-long-enough-to-be-plausible",
        algorithm=settings.jwt_algorithm,
    )
    with pytest.raises(jwt.InvalidSignatureError):
        media.read_url_token(forged)


# --------------------------------------------------------------------------- storage


def test_the_local_backend_is_registered():
    assert "local" in registered_names()
    assert get_backend("local").name == "local"


def test_an_unknown_backend_names_itself_in_the_error():
    with pytest.raises(ValueError, match="nowhere"):
        get_backend("nowhere")


async def test_an_object_comes_back_exactly_as_it_went_in(tmp_path):
    backend = LocalStorage(tmp_path)
    key = media.storage_key(MediaKind.JOB_PHOTO, ".jpg")
    await backend.put(key=key, data=JPEG, content_type="image/jpeg")
    assert await backend.get(key=key) == JPEG

    await backend.delete(key=key)
    with pytest.raises(FileNotFoundError):
        await backend.get(key=key)


async def test_deleting_something_already_gone_is_not_an_error(tmp_path):
    await LocalStorage(tmp_path).delete(key="job_photo/2026/01/missing.jpg")


async def test_a_key_cannot_climb_out_of_the_media_root(tmp_path):
    backend = LocalStorage(tmp_path)
    with pytest.raises(ValueError, match="escapes"):
        await backend.get(key="../../../etc/passwd")


async def test_a_half_written_file_is_never_readable_under_its_key(tmp_path):
    """
    The rename-into-place rule.

    A `.part` file is what a crashed write leaves behind, and it must not be
    reachable by the key anything holds.
    """
    backend = LocalStorage(tmp_path)
    key = media.storage_key(MediaKind.AVATAR, ".png")
    await backend.put(key=key, data=PNG, content_type="image/png")
    assert list(tmp_path.rglob("*.part")) == []
