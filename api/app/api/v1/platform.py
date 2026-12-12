"""What the clients are allowed to show, and the switches behind it."""

from fastapi import APIRouter, HTTPException, status

from app.core.deps import AdminUser, DbSession
from app.schemas import FeaturesOut, FeaturesUpdate
from app.services import audit, features, rules

router = APIRouter(tags=["platform"])


@router.get("/platform/features", response_model=FeaturesOut)
async def current_features(db: DbSession) -> FeaturesOut:
    """
    Read by every client at startup, before anyone has signed in.

    Unauthenticated on purpose: a disabled surface has to be able to say so to
    a visitor, and there is nothing here worth hiding — it is a list of which
    pages are open.
    """
    current = await features.load(db)
    return FeaturesOut(features=current.values)


@router.get("/platform/notice")
async def site_notice(db: DbSession) -> dict:
    """The banner an administrator set for everyone, or an empty message."""
    current = await rules.load(db)
    return {"message": current.notice, "tone": current.notice_tone}


@router.put("/admin/features", response_model=FeaturesOut)
async def update_features(
    payload: FeaturesUpdate, admin: AdminUser, db: DbSession
) -> FeaturesOut:
    """Throws one or more switches. Every change is recorded against the admin."""
    try:
        updated = await features.set_many(db, payload.features)
    except ValueError as exc:
        raise HTTPException(status.HTTP_400_BAD_REQUEST, str(exc)) from exc

    await audit.record(
        db,
        actor_id=admin.id,
        action="platform.features",
        entity_type="platform",
        entity_id="features",
        metadata=payload.features,
    )
    await db.commit()
    return FeaturesOut(features=updated.values)
