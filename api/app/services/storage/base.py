"""
Storage backend abstraction.

Photographs and identity documents do not belong in the database, and in
production they do not belong on the application's own disk either. Everything
above this interface — sniffing the bytes, the size caps, who is allowed to
fetch a key back — is backend-agnostic, so moving to S3, GCS or a Tanzanian
object store means implementing this protocol and registering it, with no
change to the upload endpoint or to anything that holds a reference.

The same shape as `app.services.payments.base`, for the same reason: the part
that differs by market and by deployment is the smallest part.
"""

from __future__ import annotations

from typing import Protocol


class StorageBackend(Protocol):
    name: str

    async def put(self, *, key: str, data: bytes, content_type: str) -> None:
        """Write the object. Overwriting an existing key is an error."""
        ...

    async def get(self, *, key: str) -> bytes:
        """Read it back. Raises FileNotFoundError when the key is unknown."""
        ...

    async def delete(self, *, key: str) -> None:
        """Remove it. Deleting a key that is already gone is not an error."""
        ...


_REGISTRY: dict[str, StorageBackend] = {}


def register(backend: StorageBackend) -> None:
    _REGISTRY[backend.name] = backend


def get_backend(name: str) -> StorageBackend:
    try:
        return _REGISTRY[name]
    except KeyError:
        raise ValueError(f"Unknown storage backend: {name}") from None


def registered_names() -> list[str]:
    return sorted(_REGISTRY)
