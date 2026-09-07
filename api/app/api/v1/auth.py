from datetime import UTC, datetime, timedelta

from fastapi import APIRouter, HTTPException, status
from sqlalchemy import select

from app.core.config import settings
from app.core.deps import CurrentUser, DbSession
from app.core.security import (
    create_token,
    generate_otp,
    hash_secret,
    hash_token,
    new_opaque_token,
    verify_secret,
)
from app.models import OtpCode, RefreshToken, User
from app.models.enums import Role
from app.schemas import (
    OtpVerify,
    PhoneStart,
    PhoneStartResponse,
    RefreshRequest,
    TokenPair,
    UserOut,
)
from app.services import audit

router = APIRouter(prefix="/auth", tags=["auth"])

OTP_TTL_SECONDS = 300
MAX_OTP_ATTEMPTS = 5


def _issue_pair(user: User) -> tuple[TokenPair, str]:
    access = create_token(user.id, "access", roles=list(user.roles))
    refresh = new_opaque_token()
    pair = TokenPair(
        access_token=access,
        refresh_token=refresh,
        expires_in=settings.access_token_minutes * 60,
    )
    return pair, refresh


@router.post("/phone/start", response_model=PhoneStartResponse)
async def start_phone_login(payload: PhoneStart, db: DbSession) -> PhoneStartResponse:
    """
    Sends a verification code, creating the account on first use.

    Registration and sign-in are the same action: in this market a phone number
    is the identity, so a separate sign-up step would only add friction.
    """
    user = await db.scalar(select(User).where(User.phone == payload.phone))
    if user is None:
        user = User(
            phone=payload.phone,
            full_name=payload.full_name or "KAZI customer",
            roles=[Role.CUSTOMER.value],
        )
        db.add(user)
        await db.flush()

    code = generate_otp()
    db.add(
        OtpCode(
            user_id=user.id,
            code_hash=hash_secret(code),
            expires_at=datetime.now(UTC) + timedelta(seconds=OTP_TTL_SECONDS),
        )
    )
    await db.commit()

    # Outside production the code is returned so the web and mobile clients can
    # be driven end to end without an SMS gateway.
    return PhoneStartResponse(
        sent=True,
        expires_in_seconds=OTP_TTL_SECONDS,
        dev_code=None if settings.is_production else code,
    )


@router.post("/phone/verify", response_model=TokenPair)
async def verify_phone(payload: OtpVerify, db: DbSession) -> TokenPair:
    user = await db.scalar(select(User).where(User.phone == payload.phone))
    if user is None:
        raise HTTPException(status.HTTP_400_BAD_REQUEST, "Request a code first")

    otp = await db.scalar(
        select(OtpCode)
        .where(OtpCode.user_id == user.id, OtpCode.consumed_at.is_(None))
        .order_by(OtpCode.created_at.desc())
        .limit(1)
    )
    if otp is None:
        raise HTTPException(status.HTTP_400_BAD_REQUEST, "Request a code first")
    if otp.expires_at < datetime.now(UTC):
        raise HTTPException(status.HTTP_400_BAD_REQUEST, "That code has expired")
    if otp.attempts >= MAX_OTP_ATTEMPTS:
        raise HTTPException(status.HTTP_429_TOO_MANY_REQUESTS, "Too many attempts")

    if not verify_secret(otp.code_hash, payload.code):
        otp.attempts += 1
        await db.commit()
        raise HTTPException(status.HTTP_400_BAD_REQUEST, "That code is not correct")

    otp.consumed_at = datetime.now(UTC)
    user.phone_verified = True

    pair, refresh = _issue_pair(user)
    db.add(
        RefreshToken(
            user_id=user.id,
            token_hash=hash_token(refresh),
            expires_at=datetime.now(UTC) + timedelta(days=settings.refresh_token_days),
        )
    )
    await audit.record(
        db, actor_id=user.id, action="auth.login", entity_type="user", entity_id=user.id
    )
    await db.commit()
    return pair


@router.post("/refresh", response_model=TokenPair)
async def refresh_tokens(payload: RefreshRequest, db: DbSession) -> TokenPair:
    """Rotates the refresh token; the presented one is revoked on use."""
    token_hash = hash_token(payload.refresh_token)
    stored = await db.scalar(select(RefreshToken).where(RefreshToken.token_hash == token_hash))
    if stored is None or stored.revoked_at is not None:
        raise HTTPException(status.HTTP_401_UNAUTHORIZED, "Invalid refresh token")
    if stored.expires_at < datetime.now(UTC):
        raise HTTPException(status.HTTP_401_UNAUTHORIZED, "Refresh token expired")

    user = await db.get(User, stored.user_id)
    if user is None:
        raise HTTPException(status.HTTP_401_UNAUTHORIZED, "Account not found")

    stored.revoked_at = datetime.now(UTC)
    pair, refresh = _issue_pair(user)
    db.add(
        RefreshToken(
            user_id=user.id,
            token_hash=hash_token(refresh),
            expires_at=datetime.now(UTC) + timedelta(days=settings.refresh_token_days),
        )
    )
    await db.commit()
    return pair


@router.post("/logout", status_code=status.HTTP_204_NO_CONTENT)
async def logout(payload: RefreshRequest, db: DbSession) -> None:
    stored = await db.scalar(
        select(RefreshToken).where(RefreshToken.token_hash == hash_token(payload.refresh_token))
    )
    if stored is not None and stored.revoked_at is None:
        stored.revoked_at = datetime.now(UTC)
        await db.commit()


@router.get("/me", response_model=UserOut)
async def me(user: CurrentUser) -> User:
    return user
