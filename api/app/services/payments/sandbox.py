"""
Sandbox provider.

Stands in for a licensed mobile-money or card processor so the whole payment
lifecycle is exercisable before a commercial agreement exists. It moves no real
money and must never be registered in production.
"""

import asyncio
import uuid

from app.models.enums import PaymentMethodType, PaymentStatus
from app.services.payments.base import PaymentProvider, ProviderResult, register


class SandboxProvider:
    name = "sandbox"
    supported = (
        PaymentMethodType.MOBILE_MONEY,
        PaymentMethodType.CARD,
        PaymentMethodType.BANK_TRANSFER,
        PaymentMethodType.CASH,
    )

    async def authorize(
        self, *, amount: int, currency: str, method_ref: str, idempotency_key: str
    ) -> ProviderResult:
        await asyncio.sleep(0)
        # A reference ending in 0000 fails, which gives the clients a
        # deterministic way to exercise the decline path.
        if method_ref.endswith("0000"):
            return ProviderResult(
                status=PaymentStatus.FAILED,
                failure_reason="Insufficient balance",
                payload={"simulated": True},
            )
        return ProviderResult(
            status=PaymentStatus.HELD,
            provider_ref=f"sbx_{uuid.uuid4().hex[:16]}",
            payload={"amount": amount, "currency": currency, "idempotency_key": idempotency_key},
        )

    async def capture(self, *, provider_ref: str, amount: int) -> ProviderResult:
        await asyncio.sleep(0)
        return ProviderResult(status=PaymentStatus.CAPTURED, provider_ref=provider_ref)

    async def refund(self, *, provider_ref: str, amount: int, reason: str) -> ProviderResult:
        await asyncio.sleep(0)
        return ProviderResult(
            status=PaymentStatus.REFUNDED, provider_ref=provider_ref, payload={"reason": reason}
        )

    async def payout(self, *, amount: int, destination: str, reference: str) -> ProviderResult:
        await asyncio.sleep(0)
        return ProviderResult(
            status=PaymentStatus.SETTLED,
            provider_ref=f"pay_{uuid.uuid4().hex[:16]}",
            payload={"destination": destination, "reference": reference},
        )


_provider: PaymentProvider = SandboxProvider()
register(_provider)
