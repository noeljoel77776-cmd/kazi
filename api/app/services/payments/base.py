"""
Payment provider abstraction.

The platform must integrate only with authorised providers, and which ones are
authorised differs by market. Everything above this interface — fees, escrow,
settlement, reconciliation — is provider-agnostic, so adding M-Pesa, Tigo Pesa,
Airtel Money or a card acquirer means implementing this protocol and registering
it, with no changes to the job or payment flow.
"""

from __future__ import annotations

from dataclasses import dataclass, field
from typing import Protocol

from app.models.enums import PaymentMethodType, PaymentStatus


@dataclass(slots=True)
class ProviderResult:
    status: PaymentStatus
    provider_ref: str | None = None
    failure_reason: str | None = None
    payload: dict = field(default_factory=dict)


class PaymentProvider(Protocol):
    name: str
    supported: tuple[PaymentMethodType, ...]

    async def authorize(
        self, *, amount: int, currency: str, method_ref: str, idempotency_key: str
    ) -> ProviderResult:
        """Reserve funds. Money is held by the platform until the job is confirmed."""
        ...

    async def capture(self, *, provider_ref: str, amount: int) -> ProviderResult:
        """Take the reserved funds once the customer confirms the job is done."""
        ...

    async def refund(self, *, provider_ref: str, amount: int, reason: str) -> ProviderResult:
        ...

    async def payout(self, *, amount: int, destination: str, reference: str) -> ProviderResult:
        """Settle the worker's share."""
        ...


_REGISTRY: dict[str, PaymentProvider] = {}


def register(provider: PaymentProvider) -> None:
    _REGISTRY[provider.name] = provider


def get_provider(name: str) -> PaymentProvider:
    try:
        return _REGISTRY[name]
    except KeyError:
        raise ValueError(f"Unknown payment provider: {name}") from None


def provider_for(method_type: PaymentMethodType) -> PaymentProvider:
    for provider in _REGISTRY.values():
        if method_type in provider.supported:
            return provider
    raise ValueError(f"No registered provider handles {method_type}")


def registered_names() -> list[str]:
    return sorted(_REGISTRY)
