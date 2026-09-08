"""
Verifying an Apple or Google identity token.

The client does the interactive part with the provider's own SDK and hands us
the resulting ID token. That token is a JWT signed by the provider, so the only
thing this module does — and the only thing that makes it safe — is check the
signature against the provider's published keys and then check the claims.

Skipping any of those checks turns "sign in with Google" into "sign in as
anyone": an unverified JWT is attacker-controlled JSON.
"""

from __future__ import annotations

import logging
from dataclasses import dataclass
from typing import Final

import jwt
from jwt import PyJWKClient

from app.core.config import settings
from app.models.enums import AuthProvider

log = logging.getLogger(__name__)

#: Issuers, exactly as the providers spell them.
ISSUERS: Final[dict[AuthProvider, tuple[str, ...]]] = {
    AuthProvider.GOOGLE: ("accounts.google.com", "https://accounts.google.com"),
    AuthProvider.APPLE: ("https://appleid.apple.com",),
}

JWKS_URLS: Final[dict[AuthProvider, str]] = {
    AuthProvider.GOOGLE: "https://www.googleapis.com/oauth2/v3/certs",
    AuthProvider.APPLE: "https://appleid.apple.com/auth/keys",
}

#: A little slack for clock drift between us and the provider.
LEEWAY_SECONDS: Final = 30


class SocialAuthError(Exception):
    """The token was not acceptable. The message is safe to show a caller."""


@dataclass(slots=True, frozen=True)
class SocialProfile:
    provider: AuthProvider
    subject: str
    email: str | None
    email_verified: bool
    full_name: str | None


#: One client per provider, so the key set is fetched once and cached rather
#: than on every sign-in.
_clients: dict[AuthProvider, PyJWKClient] = {}


def _jwk_client(provider: AuthProvider) -> PyJWKClient:
    if provider not in _clients:
        _clients[provider] = PyJWKClient(JWKS_URLS[provider], cache_keys=True)
    return _clients[provider]


def audiences(provider: AuthProvider) -> list[str]:
    """
    The client ids we accept for a provider.

    Each platform gets its own id from Apple and Google — an iOS app, an
    Android app and the web are three different audiences for the same person —
    so this is a list, and a token minted for somebody else's app is rejected.
    """
    raw = (
        settings.google_client_ids
        if provider is AuthProvider.GOOGLE
        else settings.apple_client_ids
    )
    return [a.strip() for a in raw.split(",") if a.strip()]


def verify(provider: AuthProvider, id_token: str) -> SocialProfile:
    """
    Checks an ID token and returns who it says they are.

    Raises SocialAuthError for anything that does not verify.
    """
    allowed = audiences(provider)
    if not allowed:
        raise SocialAuthError(
            f"{provider.value.title()} sign-in is not configured on this server"
        )

    try:
        key = _jwk_client(provider).get_signing_key_from_jwt(id_token).key
    except Exception as exc:  # network, unknown kid, malformed header
        log.warning("could not resolve %s signing key: %s", provider, exc)
        raise SocialAuthError("Could not check that sign-in with the provider") from exc

    try:
        claims = jwt.decode(
            id_token,
            key=key,
            algorithms=["RS256", "ES256"],
            audience=allowed,
            issuer=list(ISSUERS[provider]),
            leeway=LEEWAY_SECONDS,
            options={"require": ["exp", "iat", "sub", "aud", "iss"]},
        )
    except jwt.PyJWTError as exc:
        log.info("rejected %s token: %s", provider, exc)
        raise SocialAuthError("That sign-in could not be verified") from exc

    subject = claims.get("sub")
    if not subject:
        raise SocialAuthError("That sign-in carried no account id")

    email = claims.get("email")
    # Google sends a bool; Apple sends a bool or the string "true".
    raw_verified = claims.get("email_verified", False)
    email_verified = raw_verified is True or raw_verified == "true"

    return SocialProfile(
        provider=provider,
        subject=str(subject),
        email=email,
        email_verified=bool(email and email_verified),
        # Apple only ever sends a name on the very first authorisation, and
        # sends it beside the token rather than inside it, so the caller passes
        # it separately. Google puts it in the token.
        full_name=claims.get("name"),
    )
