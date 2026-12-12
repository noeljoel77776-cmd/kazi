from typing import Annotated

import jwt
from fastapi import Depends, HTTPException, Request, status
from fastapi.security import HTTPAuthorizationCredentials, HTTPBearer
from sqlalchemy.ext.asyncio import AsyncSession

from app.core.security import decode_token
from app.db.session import get_db
from app.models import User
from app.models.enums import AccountStatus, IdentityStatus, Role

bearer = HTTPBearer(auto_error=False)

DbSession = Annotated[AsyncSession, Depends(get_db)]

#: The website sends `X-Kazi-Client: web`; the phone apps do not.
WEB_CLOSED = "KAZI is closed on the web right now"


async def assert_web_open(request: Request, db: AsyncSession, user: User | None = None) -> None:
    """
    When an administrator switches the website off, it is off for customers
    and workers on the server too — not only hidden in the page — and the
    answer says so in a header the site acts on: it signs them out and shows
    the home page. Staff always pass, or switching the web off would lock out
    the only people able to switch it back on. The phone apps are not
    affected by this switch.
    """
    if request.headers.get("x-kazi-client") != "web":
        return
    if user is not None and (user.has_role(Role.AGENT) or user.has_role(Role.ADMIN)):
        return
    from app.services import features

    if not (await features.current(db)).enabled("web.enabled"):
        raise HTTPException(
            status.HTTP_403_FORBIDDEN, WEB_CLOSED, headers={"X-Kazi-Closed": "web"}
        )


async def get_current_user(
    request: Request,
    db: DbSession,
    creds: Annotated[HTTPAuthorizationCredentials | None, Depends(bearer)],
) -> User:
    if creds is None:
        raise HTTPException(status.HTTP_401_UNAUTHORIZED, "Not authenticated")
    try:
        payload = decode_token(creds.credentials, "access")
    except jwt.PyJWTError:
        raise HTTPException(status.HTTP_401_UNAUTHORIZED, "Invalid or expired token") from None

    user = await db.get(User, payload["sub"])
    if user is None:
        raise HTTPException(status.HTTP_401_UNAUTHORIZED, "Account not found")
    # Suspended people stay signed in, read-only: they can read why, see their
    # jobs and pay for finished work. Every trading action is refused in
    # `require_verified` instead. Staff are locked out entirely.
    if user.status is AccountStatus.SUSPENDED and (user.has_role(Role.AGENT) or user.has_role(Role.ADMIN)):
        raise HTTPException(status.HTTP_403_FORBIDDEN, "Account suspended")
    if user.status is AccountStatus.DELETED:
        raise HTTPException(status.HTTP_401_UNAUTHORIZED, "Account not found")
    await assert_web_open(request, db, user)
    return user


CurrentUser = Annotated[User, Depends(get_current_user)]


async def get_viewer_id(
    creds: Annotated[HTTPAuthorizationCredentials | None, Depends(bearer)],
) -> str | None:
    """Who is asking, on endpoints anyone may call — or None when signed out."""
    if creds is None:
        return None
    try:
        return decode_token(creds.credentials, "access")["sub"]
    except jwt.PyJWTError:
        return None


ViewerId = Annotated[str | None, Depends(get_viewer_id)]


class RequireRoles:
    """Role gate. Agents deliberately do not inherit administrator rights."""

    def __init__(self, *roles: Role) -> None:
        self.roles = roles

    def __call__(self, user: CurrentUser) -> User:
        if not any(user.has_role(r) for r in self.roles):
            raise HTTPException(
                status.HTTP_403_FORBIDDEN,
                f"Requires one of: {', '.join(r.value for r in self.roles)}",
            )
        return user


require_customer = RequireRoles(Role.CUSTOMER)
require_worker = RequireRoles(Role.WORKER)
require_agent = RequireRoles(Role.AGENT, Role.ADMIN)
require_admin = RequireRoles(Role.ADMIN)

CustomerUser = Annotated[User, Depends(require_customer)]
WorkerUser = Annotated[User, Depends(require_worker)]
AgentUser = Annotated[User, Depends(require_agent)]
AdminUser = Annotated[User, Depends(require_admin)]


#: Message the clients show when an unverified account tries to hire or work.
NOT_VERIFIED = (
    "Your account must be verified by KAZI before you can hire or work. "
    "Submit your citizenship document and home location, then wait for approval."
)


#: Start of the message a suspended account gets for any trading action;
#: the reason follows.
SUSPENDED = "Your account is suspended, so you cannot take or post jobs. Reason:"

#: Staff run KAZI; they do not hire or work on it.
STAFF_CANNOT_TRADE = (
    "Staff accounts run KAZI and cannot hire or work. Use a separate personal account for that."
)

#: Workers take jobs on KAZI; they do not post them.
WORKERS_CANNOT_HIRE = (
    "Worker accounts take jobs and cannot post them. Use a separate customer account to hire."
)

#: The two kinds of role, which never mix on one account.
STAFF_ROLES = {Role.ADMIN, Role.AGENT}
MARKET_ROLES = {Role.CUSTOMER, Role.WORKER}


def require_verified(user: CurrentUser) -> User:
    """
    Hiring and working need an approved registration.

    Staff never pass. An administrator or agent runs the marketplace — approves
    registrations, decides disputes, moves money — and so must not also be a
    party to it: someone who settles disputes cannot be hiring or working.
    """
    if user.has_role(Role.AGENT) or user.has_role(Role.ADMIN):
        raise HTTPException(status.HTTP_403_FORBIDDEN, STAFF_CANNOT_TRADE)
    if user.status is AccountStatus.SUSPENDED:
        raise HTTPException(
            status.HTTP_403_FORBIDDEN,
            f"{SUSPENDED} {user.suspended_reason or ''}".strip(),
        )
    if user.identity_status is not IdentityStatus.APPROVED:
        raise HTTPException(status.HTTP_403_FORBIDDEN, NOT_VERIFIED)
    return user


VerifiedUser = Annotated[User, Depends(require_verified)]


def require_verified_worker(user: VerifiedUser) -> User:
    """A worker whose registration is approved — the gate on taking work."""
    return require_worker(user)


VerifiedWorker = Annotated[User, Depends(require_verified_worker)]


def require_verified_hirer(user: VerifiedUser) -> User:
    """
    Someone who may post a job: verified, and not a worker.

    A worker posting jobs ended up in the list of people they could hire —
    hiring themselves — and blurred whose side of a job they were on. Workers
    work; hiring is for customer accounts.
    """
    if user.has_role(Role.WORKER):
        raise HTTPException(status.HTTP_403_FORBIDDEN, WORKERS_CANNOT_HIRE)
    return user


VerifiedHirer = Annotated[User, Depends(require_verified_hirer)]
