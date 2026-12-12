"""Storage backends. Importing the package registers the ones that are built in."""

from app.services.storage.base import (
    StorageBackend,
    get_backend,
    register,
    registered_names,
)
from app.services.storage.local import LocalStorage

register(LocalStorage())

__all__ = [
    "StorageBackend",
    "get_backend",
    "register",
    "registered_names",
    "LocalStorage",
]
