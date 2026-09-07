"""Fee arithmetic and the sandbox provider's lifecycle."""

import pytest

from app.api.v1.payments import platform_fee
from app.models.enums import PaymentStatus
from app.services.payments.base import get_provider, provider_for, registered_names
from app.services.payments import sandbox  # noqa: F401  (registers the provider)
from app.models.enums import PaymentMethodType

pytestmark = pytest.mark.anyio


def test_platform_fee_is_eight_percent_rounded():
    assert platform_fee(18_000) == 1_440
    assert platform_fee(15_000) == 1_200
    assert platform_fee(12_345) == 988


def test_the_sandbox_provider_is_registered_for_every_method_type():
    assert "sandbox" in registered_names()
    for method in PaymentMethodType:
        assert provider_for(method).name == "sandbox"


async def test_funds_are_held_before_they_are_captured():
    provider = get_provider("sandbox")
    authorized = await provider.authorize(
        amount=19_440, currency="TZS", method_ref="•••678", idempotency_key="job:1"
    )
    assert authorized.status is PaymentStatus.HELD
    assert authorized.provider_ref is not None

    captured = await provider.capture(provider_ref=authorized.provider_ref, amount=19_440)
    assert captured.status is PaymentStatus.CAPTURED


async def test_a_declined_instrument_reports_a_reason_rather_than_raising():
    provider = get_provider("sandbox")
    result = await provider.authorize(
        amount=19_440, currency="TZS", method_ref="•••0000", idempotency_key="job:2"
    )
    assert result.status is PaymentStatus.FAILED
    assert result.failure_reason
