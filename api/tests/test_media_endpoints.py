"""
Uploading, attaching, and the refusals that make an id not be a permission.

An id is a string a client sends. The rules that matter are the ones applied
when one arrives: it must name an upload this account made, and one of the
right kind, or a job can be posted carrying someone else's identity document.
"""

import uuid

import pytest
from httpx import ASGITransport, AsyncClient
from sqlalchemy import delete, select

from app.core.security import create_token
from app.db.session import SessionLocal
from app.main import app
from app.models import MediaAsset, User
from app.models.enums import IdentityStatus, MediaKind, Role
from app.services import storage

pytestmark = pytest.mark.anyio

PNG = b"\x89PNG\r\n\x1a\n" + b"\x00" * 64
PDF = b"%PDF-1.7\n" + b"\x00" * 64


async def make_user(*roles: Role) -> str:
    async with SessionLocal() as db:
        user = User(
            phone=f"+2557{uuid.uuid4().int % 100_000_000:08d}",
            full_name="Media Test",
            roles=[r.value for r in (roles or (Role.CUSTOMER,))],
            # These tests are about uploads, not the registration check.
            identity_status=IdentityStatus.APPROVED,
        )
        db.add(user)
        await db.commit()
        return user.id


async def release_avatar(user_id: str) -> None:
    """Drops the user's avatar reference so the media rows can be removed first."""
    async with SessionLocal() as db:
        user = await db.get(User, user_id)
        if user is not None:
            user.avatar_media_id = None
        await db.commit()


async def remove(*user_ids: str) -> None:
    """Takes the rows and the files with them — these tests really do write to disk."""
    async with SessionLocal() as db:
        rows = list(
            await db.scalars(
                select(MediaAsset).where(MediaAsset.owner_id.in_(user_ids))
            )
        )
        for row in rows:
            await storage.get_backend(row.backend).delete(key=row.storage_key)
        await db.execute(delete(MediaAsset).where(MediaAsset.owner_id.in_(user_ids)))
        await db.execute(delete(User).where(User.id.in_(user_ids)))
        await db.commit()


def client() -> AsyncClient:
    return AsyncClient(transport=ASGITransport(app=app), base_url="http://test")


def auth(user_id: str) -> dict:
    return {"authorization": f"Bearer {create_token(user_id, 'access')}"}


async def upload(c: AsyncClient, user_id: str, kind: str, data: bytes, name="f.png"):
    return await c.post(
        "/api/v1/media",
        headers=auth(user_id),
        files={"file": (name, data, "image/jpeg")},
        data={"kind": kind},
    )


# --------------------------------------------------------------------------- upload


async def test_the_declared_content_type_is_ignored():
    """Uploaded as image/jpeg; the bytes say PNG, and the bytes win."""
    uid = await make_user()
    async with client() as c:
        res = await upload(c, uid, "job_photo", PNG)
    assert res.status_code == 201
    assert res.json()["content_type"] == "image/png"
    await remove(uid)


async def test_html_dressed_as_an_image_is_refused():
    uid = await make_user()
    async with client() as c:
        res = await upload(c, uid, "job_photo", b"<html><script>x</script></html>")
    assert res.status_code == 415
    await remove(uid)


async def test_a_pdf_is_a_document_but_never_a_photo():
    uid = await make_user()
    async with client() as c:
        as_document = await upload(c, uid, "verification_document", PDF, "id.pdf")
        as_photo = await upload(c, uid, "job_photo", PDF, "id.pdf")
    assert as_document.status_code == 201
    assert as_photo.status_code == 415
    await remove(uid)


async def test_the_same_bytes_twice_are_one_asset():
    """A retry after a dropped connection is not a second file."""
    uid = await make_user()
    async with client() as c:
        first = await upload(c, uid, "job_photo", PNG)
        second = await upload(c, uid, "job_photo", PNG)
    assert first.json()["id"] == second.json()["id"]
    await remove(uid)


async def test_an_upload_needs_an_account():
    async with client() as c:
        res = await c.post(
            "/api/v1/media",
            files={"file": ("f.png", PNG, "image/png")},
            data={"kind": "job_photo"},
        )
    assert res.status_code == 401


# --------------------------------------------------------------------------- fetch


async def test_the_link_is_the_permission():
    uid = await make_user()
    async with client() as c:
        asset = (await upload(c, uid, "job_photo", PNG)).json()

        signed = await c.get(f"/api/v1{asset['url']}")
        assert signed.status_code == 200
        assert signed.content == PNG
        # Being signed in is not enough, and never was the mechanism.
        unsigned = await c.get(f"/api/v1/media/{asset['id']}", headers=auth(uid))
        assert unsigned.status_code == 401
    await remove(uid)


async def test_a_link_cannot_be_pointed_at_another_asset():
    uid = await make_user()
    async with client() as c:
        first = (await upload(c, uid, "job_photo", PNG)).json()
        other = (await upload(c, uid, "job_photo", PNG + b"different")).json()
        token = first["url"].split("t=")[1]
        res = await c.get(f"/api/v1/media/{other['id']}?t={token}")
    assert res.status_code == 403
    await remove(uid)


async def test_a_stored_file_is_never_served_as_a_page():
    uid = await make_user()
    async with client() as c:
        asset = (await upload(c, uid, "job_photo", PNG)).json()
        res = await c.get(f"/api/v1{asset['url']}")
    assert res.headers["x-content-type-options"] == "nosniff"
    assert res.headers["content-disposition"] == "inline"
    # Private, so a shared proxy never holds someone's identity document.
    assert "private" in res.headers["cache-control"]
    await remove(uid)


# --------------------------------------------------------------------------- claiming


async def test_an_id_from_someone_else_is_not_usable():
    mine, theirs = await make_user(), await make_user()
    async with client() as c:
        asset = (await upload(c, theirs, "job_photo", PNG)).json()
        res = await c.post(
            "/api/v1/jobs",
            headers=auth(mine),
            json={
                "description": "Test",
                "service_slug": "plumbing",
                "task": "Leak repair",
                "estimated_duration": "1 hour",
                "budget_min": 1000,
                "budget_max": 2000,
                "lat": -6.77,
                "lng": 39.26,
                "address_label": "Somewhere",
                "mode": "bid",
                "scheduled_for": "2099-01-01T09:00:00Z",
                "photos": [asset["id"]],
            },
        )
    assert res.status_code == 400
    assert asset["id"] in res.json()["detail"]
    await remove(mine, theirs)


async def test_a_document_cannot_be_worn_as_a_profile_picture():
    uid = await make_user()
    async with client() as c:
        doc = (await upload(c, uid, "verification_document", PDF, "id.pdf")).json()
        res = await c.patch(
            "/api/v1/me", headers=auth(uid), json={"avatar_media_id": doc["id"]}
        )
    assert res.status_code == 400
    await remove(uid)


async def test_an_avatar_is_set_cleared_and_otherwise_left_alone():
    """Three states, because absent and null are different instructions."""
    uid = await make_user()
    async with client() as c:
        avatar = (await upload(c, uid, "avatar", PNG)).json()

        set_it = await c.patch(
            "/api/v1/me", headers=auth(uid), json={"avatar_media_id": avatar["id"]}
        )
        assert set_it.json()["avatar_url"]

        untouched = await c.patch("/api/v1/me", headers=auth(uid), json={"locale": "sw"})
        assert untouched.json()["avatar_url"], "an unrelated edit dropped the picture"

        cleared = await c.patch(
            "/api/v1/me", headers=auth(uid), json={"avatar_media_id": None}
        )
        assert cleared.json()["avatar_url"] is None
    await remove(uid)


# --------------------------------------------------------------------------- deleting


async def test_an_unused_upload_can_be_discarded_but_an_attached_one_cannot():
    uid = await make_user()
    async with client() as c:
        loose = (await upload(c, uid, "avatar", PNG)).json()
        assert (await c.delete(f"/api/v1/media/{loose['id']}", headers=auth(uid))).status_code == 204

        attached = (await upload(c, uid, "avatar", PNG + b"other")).json()
        await c.patch(
            "/api/v1/me", headers=auth(uid), json={"avatar_media_id": attached["id"]}
        )
        res = await c.delete(f"/api/v1/media/{attached['id']}", headers=auth(uid))
    assert res.status_code == 409
    await release_avatar(uid)
    await remove(uid)


async def test_replacing_a_picture_releases_the_one_it_replaced():
    """Otherwise every picture anyone ever changed is kept for ever."""
    uid = await make_user()
    async with client() as c:
        first = (await upload(c, uid, "avatar", PNG)).json()
        await c.patch("/api/v1/me", headers=auth(uid), json={"avatar_media_id": first["id"]})

        second = (await upload(c, uid, "avatar", PNG + b"second")).json()
        await c.patch("/api/v1/me", headers=auth(uid), json={"avatar_media_id": second["id"]})

        # The old one is nobody's reference now, so it is deletable again —
        # and the sweep can collect it if it is simply forgotten.
        assert (await c.delete(f"/api/v1/media/{first['id']}", headers=auth(uid))).status_code == 204
        assert (await c.delete(f"/api/v1/media/{second['id']}", headers=auth(uid))).status_code == 409
    await release_avatar(uid)
    await remove(uid)


async def test_a_flood_of_unused_uploads_is_refused():
    """The size cap bounds one file; a loop of them still fills a disk."""
    from app.core.config import settings

    uid = await make_user()
    async with client() as c:
        for i in range(settings.max_unattached_uploads):
            res = await upload(c, uid, "job_photo", PNG + bytes([i % 251]) * (i + 1))
            assert res.status_code == 201, res.text
        over = await upload(c, uid, "job_photo", PNG + b"one too many")
    assert over.status_code == 429
    await remove(uid)


async def test_someone_else_cannot_delete_your_upload():
    mine, theirs = await make_user(), await make_user()
    async with client() as c:
        asset = (await upload(c, mine, "avatar", PNG)).json()
        res = await c.delete(f"/api/v1/media/{asset['id']}", headers=auth(theirs))
    assert res.status_code == 403
    await remove(mine, theirs)
