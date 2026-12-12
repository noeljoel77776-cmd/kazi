"""
Filesystem backend: the development and single-host implementation.

Keys are paths, so the tree on disk mirrors the keys and an operator can find
an object without the application. Writes go to a temporary file in the same
directory and are renamed into place, so a crash mid-write cannot leave a
half-written document that later reads as a valid one.
"""

from __future__ import annotations

import os
from pathlib import Path

import anyio

from app.core.config import settings


class LocalStorage:
    name = "local"

    def __init__(self, root: Path | str | None = None) -> None:
        self.root = Path(root or settings.media_root).expanduser().resolve()

    def _path(self, key: str) -> Path:
        # A key is built by this application, never by a client — but a
        # traversal here would hand out arbitrary files, so it is checked
        # rather than trusted.
        candidate = (self.root / key).resolve()
        if not candidate.is_relative_to(self.root):
            raise ValueError("Storage key escapes the media root")
        return candidate

    async def put(self, *, key: str, data: bytes, content_type: str) -> None:
        path = self._path(key)

        def write() -> None:
            path.parent.mkdir(parents=True, exist_ok=True)
            tmp = path.with_suffix(path.suffix + ".part")
            tmp.write_bytes(data)
            os.replace(tmp, path)

        await anyio.to_thread.run_sync(write)

    async def get(self, *, key: str) -> bytes:
        path = self._path(key)
        return await anyio.to_thread.run_sync(path.read_bytes)

    async def delete(self, *, key: str) -> None:
        path = self._path(key)

        def remove() -> None:
            path.unlink(missing_ok=True)

        await anyio.to_thread.run_sync(remove)
