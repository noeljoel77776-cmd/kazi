from typing import Annotated

import jwt
from fastapi import Depends, HTTPException, status
from fastapi.security import HTTPAuthorizationCredentials, HTTPBearer
from sqlalchemy.ext.asyncio import AsyncSession

from app.core.security import decode_token
from app.db.session import get_db
from app.models import User
from app.models.enums import AccountStatus, Role

bearer = HTTPBearer(auto_error=False)

DbSession = Annotated[AsyncSession, Depends(get_db)]


async def get_current_user(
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
    if user.status is AccountStatus.SUSPENDED:
        raise HTTPException(status.HTTP_403_FORBIDDEN, "Account suspended")
    if user.status is AccountStatus.DELETED:
        raise HTTPException(status.HTTP_401_UNAUTHORIZED, "Account not found")
    return user


CurrentUser = Annotated[User, Depends(get_current_user)]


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
