from datetime import UTC, datetime

from fastapi import APIRouter, HTTPException, status
from sqlalchemy import select, update

from app.api.serializers import review_out
from app.core.deps import CurrentUser, DbSession
from app.models import Address, Notification, PaymentMethod, Review, User
from app.models.enums import NotificationChannel, NotificationStatus, ReviewStatus
from app.services import audit
from app.schemas import (
    AddressIn,
    AddressOut,
    NotificationOut,
    OnboardingIn,
    PaymentMethodIn,
    PaymentMethodOut,
    ReviewOut,
    UserOut,
    UserUpdate,
)

router = APIRouter(prefix="/me", tags=["me"])


@router.patch("", response_model=UserOut)
async def update_me(payload: UserUpdate, user: CurrentUser, db: DbSession) -> User:
    for field, value in payload.model_dump(exclude_unset=True).items():
        setattr(user, field, value)
    await db.commit()
    await db.refresh(user)
    return user


# --------------------------------------------------------------------------- addresses


@router.get("/addresses", response_model=list[AddressOut])
async def list_addresses(user: CurrentUser, db: DbSession) -> list[Address]:
    rows = await db.scalars(
        select(Address).where(Address.user_id == user.id).order_by(Address.is_default.desc())
    )
    return list(rows)


@router.post("/addresses", response_model=AddressOut, status_code=status.HTTP_201_CREATED)
async def create_address(payload: AddressIn, user: CurrentUser, db: DbSession) -> Address:
    if payload.is_default:
        await db.execute(
            update(Address).where(Address.user_id == user.id).values(is_default=False)
        )
    address = Address(user_id=user.id, **payload.model_dump())
    db.add(address)
    await db.commit()
    await db.refresh(address)
    return address


@router.delete("/addresses/{address_id}", status_code=status.HTTP_204_NO_CONTENT)
async def delete_address(address_id: str, user: CurrentUser, db: DbSession) -> None:
    address = await db.get(Address, address_id)
    if address is None or address.user_id != user.id:
        raise HTTPException(status.HTTP_404_NOT_FOUND, "Address not found")
    await db.delete(address)
    await db.commit()


# --------------------------------------------------------------------------- payment methods


@router.get("/payment-methods", response_model=list[PaymentMethodOut])
async def list_payment_methods(user: CurrentUser, db: DbSession) -> list[PaymentMethod]:
    rows = await db.scalars(
        select(PaymentMethod)
        .where(PaymentMethod.user_id == user.id)
        .order_by(PaymentMethod.is_default.desc())
    )
    return list(rows)


@router.post(
    "/payment-methods", response_model=PaymentMethodOut, status_code=status.HTTP_201_CREATED
)
async def add_payment_method(
    payload: PaymentMethodIn, user: CurrentUser, db: DbSession
) -> PaymentMethod:
    """
    Registers a payment instrument by masked reference only.

    Full instrument numbers never reach this API — the client tokenises with the
    provider first and sends the resulting handle.
    """
    if payload.is_default:
        await db.execute(
            update(PaymentMethod).where(PaymentMethod.user_id == user.id).values(is_default=False)
        )
    method = PaymentMethod(user_id=user.id, provider="sandbox", **payload.model_dump())
    db.add(method)
    await db.commit()
    await db.refresh(method)
    return method


@router.delete("/payment-methods/{method_id}", status_code=status.HTTP_204_NO_CONTENT)
async def delete_payment_method(method_id: str, user: CurrentUser, db: DbSession) -> None:
    method = await db.get(PaymentMethod, method_id)
    if method is None or method.user_id != user.id:
        raise HTTPException(status.HTTP_404_NOT_FOUND, "Payment method not found")
    await db.delete(method)
    await db.commit()


@router.post("/onboarding", response_model=UserOut)
async def choose_intent(payload: OnboardingIn, user: CurrentUser, db: DbSession) -> User:
    """
    Records why someone signed up, and stops the app asking again.

    Choosing to work does not make anyone a worker on its own — they still have
    to say what they do and where, which is the next screen. This only settles
    the question so a returning customer is never asked it twice.
    """
    user.onboarded_at = datetime.now(UTC)
    await audit.record(
        db,
        actor_id=user.id,
        action=f"user.onboarding.{payload.intent}",
        entity_type="user",
        entity_id=user.id,
    )
    await db.commit()
    await db.refresh(user)
    return user

# --------------------------------------------------------------------------- notifications


@router.get("/notifications", response_model=list[NotificationOut])
async def list_notifications(user: CurrentUser, db: DbSession) -> list[Notification]:
    # In-app only. A notification fans out one row per channel, so without this
    # filter every alert appeared twice in the list — the push and SMS rows are
    # a delivery queue for the sender, not entries for the reader.
    rows = await db.scalars(
        select(Notification)
        .where(
            Notification.user_id == user.id,
            Notification.channel == NotificationChannel.IN_APP,
        )
        .order_by(Notification.created_at.desc())
        .limit(50)
    )
    return list(rows)


@router.post("/notifications/{notification_id}/read", status_code=status.HTTP_204_NO_CONTENT)
async def mark_read(notification_id: str, user: CurrentUser, db: DbSession) -> None:
    from datetime import UTC, datetime

    row = await db.get(Notification, notification_id)
    if row is None or row.user_id != user.id:
        raise HTTPException(status.HTTP_404_NOT_FOUND, "Notification not found")
    row.read_at = datetime.now(UTC)
    row.status = NotificationStatus.READ
    await db.commit()


# --------------------------------------------------------------------------- reviews about me


@router.get("/reviews", response_model=list[ReviewOut])
async def my_reviews(user: CurrentUser, db: DbSession) -> list[ReviewOut]:
    rows = await db.scalars(
        select(Review)
        .where(Review.subject_id == user.id, Review.status == ReviewStatus.PUBLISHED)
        .order_by(Review.created_at.desc())
    )
    return [review_out(r) for r in rows]
