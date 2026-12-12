from datetime import UTC, datetime, timedelta

from fastapi import APIRouter, HTTPException, Request, status
from sqlalchemy import select

from app.api.serializers import user_out
from app.core.config import settings
from app.core.deps import CurrentUser, DbSession, assert_web_open
from app.core.security import (
    create_token,
    generate_otp,
    hash_secret,
    hash_token,
    new_opaque_token,
    verify_secret,
)
from app.models import OtpCode, RefreshToken, SocialIdentity, User
from app.models.enums import AccountStatus, Role
from app.schemas import (
    OtpVerify,
    PasswordSet,
    PasswordSignIn,
    PhoneStart,
    PhoneStartResponse,
    RefreshRequest,
    SocialSignIn,
    TokenPair,
    UserOut,
)
from app.services import audit, social_auth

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
async def start_phone_login(payload: PhoneStart, request: Request, db: DbSession) -> PhoneStartResponse:
    """
    Sends a verification code, creating the account on first use.

    Registration and sign-in are the same action: in this market a phone number
    is the identity, so a separate sign-up step would only add friction.
    """
    await assert_web_open(request, db)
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
async def verify_phone(payload: OtpVerify, request: Request, db: DbSession) -> TokenPair:
    await assert_web_open(request, db)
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


#: A password can be guessed in a way a one-time code cannot, so this surface
#: gets its own brake: after this many consecutive failures the account stops
#: accepting passwords for a while.
MAX_PASSWORD_ATTEMPTS = 10
LOCKOUT_MINUTES = 15


@router.post("/password", response_model=TokenPair)
async def password_login(payload: PasswordSignIn, request: Request, db: DbSession) -> TokenPair:
    """
    Signs in with an email and a password.

    For staff. An administrator works from a desk and should not have to wait
    on an SMS to a handset that may not be theirs, while a customer keeps the
    phone code — a password is one more thing to lose.

    The same message comes back whether the address is unknown or the password
    is wrong, so this cannot be used to find out who holds an account.
    """
    generic = "That email and password do not match"
    user = await db.scalar(select(User).where(User.email == payload.email))

    if user is None or not user.password_hash:
        # Still spend the time hashing: answering instantly for an unknown
        # address tells an attacker the address is unknown.
        hash_secret(payload.password)
        raise HTTPException(status.HTTP_401_UNAUTHORIZED, generic)

    now = datetime.now(UTC)
    if user.locked_until and user.locked_until > now:
        raise HTTPException(
            status.HTTP_429_TOO_MANY_REQUESTS,
            "Too many attempts. Try again in a few minutes.",
        )

    if not verify_secret(user.password_hash, payload.password):
        user.failed_logins += 1
        if user.failed_logins >= MAX_PASSWORD_ATTEMPTS:
            user.locked_until = now + timedelta(minutes=LOCKOUT_MINUTES)
            user.failed_logins = 0
        await db.commit()
        raise HTTPException(status.HTTP_401_UNAUTHORIZED, generic)

    if user.status is not AccountStatus.ACTIVE:
        raise HTTPException(status.HTTP_403_FORBIDDEN, "This account is suspended")
    # Staff still get in with the web closed; anyone else does not.
    await assert_web_open(request, db, user)

    user.failed_logins = 0
    user.locked_until = None

    pair, refresh = _issue_pair(user)
    db.add(
        RefreshToken(
            user_id=user.id,
            token_hash=hash_token(refresh),
            expires_at=now + timedelta(days=settings.refresh_token_days),
        )
    )
    await audit.record(
        db, actor_id=user.id, action="auth.login.password", entity_type="user",
        entity_id=user.id,
    )
    await db.commit()
    return pair


@router.post("/password/set", status_code=status.HTTP_204_NO_CONTENT)
async def set_password(
    payload: PasswordSet, user: CurrentUser, db: DbSession
) -> None:
    """
    Sets or changes your own password.

    Changing one requires the current password, so a borrowed session cannot
    lock the owner out of their own account.
    """
    if user.password_hash:
        if not payload.current_password or not verify_secret(
            user.password_hash, payload.current_password
        ):
            raise HTTPException(
                status.HTTP_403_FORBIDDEN, "That is not your current password"
            )
    if not user.email:
        raise HTTPException(
            status.HTTP_409_CONFLICT,
            "Add an email address before setting a password",
        )

    user.password_hash = hash_secret(payload.new_password)
    user.failed_logins = 0
    user.locked_until = None
    await audit.record(
        db, actor_id=user.id, action="auth.password.set", entity_type="user",
        entity_id=user.id,
    )
    await db.commit()

@router.post("/social", response_model=TokenPair)
async def social_login(payload: SocialSignIn, request: Request, db: DbSession) -> TokenPair:
    """
    Signs in with Apple or Google.

    The client runs the provider's own flow and sends the resulting identity
    token; everything here hangs off verifying it. Three ways this resolves:

    * the provider account is already linked — sign that user in;
    * it is not, but the provider vouches for an email we already hold — link
      it to that account, which is what stops one person ending up with two;
    * otherwise create an account. It has no phone number yet, and the app
      asks for one at the point a job actually needs someone reachable.

    An *unverified* email never links: anyone can put an address in a token
    they mint, and linking on it would be account takeover.
    """
    await assert_web_open(request, db)
    try:
        profile = social_auth.verify(payload.provider, payload.id_token)
    except social_auth.SocialAuthError as exc:
        raise HTTPException(status.HTTP_401_UNAUTHORIZED, str(exc)) from exc

    identity = await db.scalar(
        select(SocialIdentity).where(
            SocialIdentity.provider == profile.provider,
            SocialIdentity.subject == profile.subject,
        )
    )

    if identity is not None:
        user = await db.get(User, identity.user_id)
        if user is None:
            raise HTTPException(status.HTTP_401_UNAUTHORIZED, "That account no longer exists")
        if profile.email and identity.email != profile.email:
            identity.email = profile.email
    else:
        user = None
        if profile.email_verified:
            user = await db.scalar(select(User).where(User.email == profile.email))

        if user is None:
            user = User(
                email=profile.email if profile.email_verified else None,
                full_name=profile.full_name or payload.full_name or "KAZI user",
                roles=[Role.CUSTOMER.value],
            )
            db.add(user)
            await db.flush()
        elif payload.full_name and user.full_name == "KAZI user":
            user.full_name = payload.full_name

        identity = SocialIdentity(
            user_id=user.id,
            provider=profile.provider,
            subject=profile.subject,
            email=profile.email,
        )
        db.add(identity)

    # A suspended customer or worker still signs in, read-only, to see why.
    if user.status is AccountStatus.DELETED or (
        user.status is AccountStatus.SUSPENDED and (user.has_role(Role.AGENT) or user.has_role(Role.ADMIN))
    ):
        raise HTTPException(status.HTTP_403_FORBIDDEN, "This account is suspended")

    pair, refresh = _issue_pair(user)
    db.add(
        RefreshToken(
            user_id=user.id,
            token_hash=hash_token(refresh),
            expires_at=datetime.now(UTC) + timedelta(days=settings.refresh_token_days),
        )
    )
    await audit.record(
        db,
        actor_id=user.id,
        action=f"auth.login.{profile.provider.value}",
        entity_type="user",
        entity_id=user.id,
    )
    await db.commit()
    return pair

@router.post("/refresh", response_model=TokenPair)
async def refresh_tokens(payload: RefreshRequest, request: Request, db: DbSession) -> TokenPair:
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
    await assert_web_open(request, db, user)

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
async def me(user: CurrentUser) -> UserOut:
    return user_out(user)
