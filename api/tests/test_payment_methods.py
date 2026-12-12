"""Saving mobile money: first is default, the default can move, and removing it never leaves none."""

import pytest

from app.models.enums import IdentityStatus, Role
from tests.test_media_endpoints import auth, client
from tests.test_registration import cleanup, make_user


@pytest.mark.asyncio
async def test_saving_and_managing_mobile_money():
    user = await make_user(Role.CUSTOMER, status=IdentityStatus.APPROVED)
    try:
        async with client() as c:
            h = auth(user)
            body = {"type": "mobile_money", "label": "M-Pesa", "masked_ref": "•••678"}
            first = (await c.post("/api/v1/me/payment-methods", headers=h, json=body)).json()
            assert first["is_default"] is True  # the only one
            second = (await c.post("/api/v1/me/payment-methods", headers=h, json={**body, "label": "Airtel Money", "masked_ref": "•••111"})).json()
            assert second["is_default"] is False

            assert (await c.post(f"/api/v1/me/payment-methods/{second['id']}/default", headers=h)).status_code == 200
            rows = (await c.get("/api/v1/me/payment-methods", headers=h)).json()
            assert [r["id"] for r in rows if r["is_default"]] == [second["id"]]

            assert (await c.delete(f"/api/v1/me/payment-methods/{second['id']}", headers=h)).status_code == 204
            rows = (await c.get("/api/v1/me/payment-methods", headers=h)).json()
            assert len(rows) == 1 and rows[0]["is_default"] is True
    finally:
        await cleanup(user)
