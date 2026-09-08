"""
Verifying an Apple or Google identity token.

An ID token is attacker-controlled JSON until its signature is checked, so
every one of these rejections is the difference between "sign in with Google"
and "sign in as anybody". They run offline against a locally generated key.
"""

from datetime import UTC, datetime, timedelta
from types import SimpleNamespace

import jwt
import pytest
from cryptography.hazmat.primitives.asymmetric import rsa

from app.models.enums import AuthProvider
from app.services import social_auth

KEY = rsa.generate_private_key(public_exponent=65537, key_size=2048)
OTHER_KEY = rsa.generate_private_key(public_exponent=65537, key_size=2048)

GOOGLE_AUD = "kazi-ios.apps.googleusercontent.com"


def mint(key=KEY, **overrides) -> str:
    now = datetime.now(UTC)
    claims = {
        "iss": "https://accounts.google.com",
        "aud": GOOGLE_AUD,
        "sub": "google-subject-123",
        "email": "rehema@example.com",
        "email_verified": True,
        "name": "Rehema Mushi",
        "iat": now,
        "exp": now + timedelta(minutes=10),
    }
    claims.update(overrides)
    return jwt.encode(claims, key, algorithm="RS256")


@pytest.fixture(autouse=True)
def signing_key(monkeypatch):
    """Serves our own public key instead of fetching the provider's."""
    monkeypatch.setattr(
        social_auth,
        "_jwk_client",
        lambda provider: SimpleNamespace(
            get_signing_key_from_jwt=lambda token: SimpleNamespace(key=KEY.public_key())
        ),
    )
    monkeypatch.setattr(social_auth, "audiences", lambda provider: [GOOGLE_AUD])


def test_a_valid_token_identifies_the_person():
    profile = social_auth.verify(AuthProvider.GOOGLE, mint())
    assert profile.subject == "google-subject-123"
    assert profile.email == "rehema@example.com"
    assert profile.email_verified is True
    assert profile.full_name == "Rehema Mushi"


def test_a_token_for_another_app_is_rejected():
    # The audience is what stops a token minted for someone else's Google app
    # being replayed against ours.
    with pytest.raises(social_auth.SocialAuthError):
        social_auth.verify(AuthProvider.GOOGLE, mint(aud="someone-elses-app"))


def test_a_token_from_the_wrong_issuer_is_rejected():
    with pytest.raises(social_auth.SocialAuthError):
        social_auth.verify(AuthProvider.GOOGLE, mint(iss="https://evil.example"))


def test_an_expired_token_is_rejected():
    past = datetime.now(UTC) - timedelta(hours=2)
    with pytest.raises(social_auth.SocialAuthError):
        social_auth.verify(
            AuthProvider.GOOGLE, mint(iat=past, exp=past + timedelta(minutes=5))
        )


def test_a_token_signed_by_another_key_is_rejected():
    with pytest.raises(social_auth.SocialAuthError):
        social_auth.verify(AuthProvider.GOOGLE, mint(key=OTHER_KEY))


def test_an_unsigned_token_is_rejected():
    # The classic: strip the signature and set alg to none.
    unsigned = jwt.encode(
        {"iss": "https://accounts.google.com", "aud": GOOGLE_AUD, "sub": "x"},
        key="",
        algorithm="none",
    )
    with pytest.raises(social_auth.SocialAuthError):
        social_auth.verify(AuthProvider.GOOGLE, unsigned)


def test_a_token_without_a_subject_is_rejected():
    with pytest.raises(social_auth.SocialAuthError):
        social_auth.verify(AuthProvider.GOOGLE, mint(sub=None))


def test_an_unverified_email_is_carried_but_not_trusted():
    # It is still returned, because it is worth storing on the identity; it is
    # just never used to link to an existing account.
    profile = social_auth.verify(AuthProvider.GOOGLE, mint(email_verified=False))
    assert profile.email == "rehema@example.com"
    assert profile.email_verified is False


def test_apple_sends_email_verified_as_a_string():
    profile = social_auth.verify(AuthProvider.GOOGLE, mint(email_verified="true"))
    assert profile.email_verified is True


def test_a_provider_with_no_client_ids_configured_is_refused(monkeypatch):
    monkeypatch.setattr(social_auth, "audiences", lambda provider: [])
    with pytest.raises(social_auth.SocialAuthError, match="not configured"):
        social_auth.verify(AuthProvider.APPLE, mint())


def test_each_provider_has_an_issuer_and_a_key_set():
    for provider in AuthProvider:
        assert social_auth.ISSUERS[provider]
        assert social_auth.JWKS_URLS[provider].startswith("https://")
