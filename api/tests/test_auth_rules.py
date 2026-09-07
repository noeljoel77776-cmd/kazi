"""Phone normalisation and role gating."""

import pytest
from fastapi import HTTPException
from types import SimpleNamespace

from app.core.deps import RequireRoles
from app.core.security import decode_token, create_token, hash_secret, verify_secret
from app.models.enums import Role
from app.schemas import PhoneStart


@pytest.mark.parametrize(
    "given",
    ["0712345678", "712345678", "+255712345678", "255712345678", "0712 345 678"],
)
def test_every_local_phone_format_normalises_to_e164(given: str):
    assert PhoneStart(phone=given).phone == "+255712345678"


def test_a_wrong_length_number_is_rejected():
    with pytest.raises(ValueError):
        PhoneStart(phone="12345")


def test_otp_codes_are_stored_only_as_hashes():
    hashed = hash_secret("4821")
    assert "4821" not in hashed
    assert verify_secret(hashed, "4821")
    assert not verify_secret(hashed, "4822")


def test_an_access_token_is_not_accepted_where_a_refresh_token_is_required():
    token = create_token("user_1", "access", roles=["customer"])
    assert decode_token(token, "access")["sub"] == "user_1"
    with pytest.raises(Exception):
        decode_token(token, "refresh")


def _user(*roles: Role):
    return SimpleNamespace(roles=[r.value for r in roles], has_role=lambda r, rs=roles: r in rs)


def test_a_customer_cannot_reach_an_agent_route():
    gate = RequireRoles(Role.AGENT, Role.ADMIN)
    with pytest.raises(HTTPException) as exc:
        gate(_user(Role.CUSTOMER))
    assert exc.value.status_code == 403


def test_an_agent_does_not_inherit_administrator_rights():
    """Agents own trust and safety; only an admin may grant roles."""
    admin_only = RequireRoles(Role.ADMIN)
    with pytest.raises(HTTPException):
        admin_only(_user(Role.AGENT))


def test_an_admin_passes_an_agent_gate():
    gate = RequireRoles(Role.AGENT, Role.ADMIN)
    assert gate(_user(Role.ADMIN)) is not None


def test_production_refuses_a_default_signing_key():
    """A deployment with the development secret must fail to start."""
    from app.core.config import Settings

    with pytest.raises(ValueError, match="JWT_SECRET"):
        Settings(
            environment="production",
            jwt_secret="development-only-secret-change-me-in-production",
        )

    # A real random secret is accepted.
    assert Settings(environment="production", jwt_secret="x" * 48).is_production
