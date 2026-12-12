"""The worker directory filters and sorts the way a customer compares."""

import pytest

from tests.test_media_endpoints import client


@pytest.mark.asyncio
async def test_directory_filters_and_sorts():
    near = {"lat": -6.7719, "lng": 39.2652}
    async with client() as c:
        base = (await c.get("/api/v1/workers", params={**near, "limit": 100})).json()
        assert base, "the seed has workers near Dar"

        close = (await c.get("/api/v1/workers", params={**near, "max_km": 1, "limit": 100})).json()
        assert all(w["distance_km"] <= 1 for w in close)

        rated = (await c.get("/api/v1/workers", params={**near, "min_rating": 4.5, "limit": 100})).json()
        assert all(w["rating"] >= 4.5 for w in rated)

        by_rating = (await c.get("/api/v1/workers", params={**near, "sort": "rating", "limit": 100})).json()
        ratings = [w["rating"] for w in by_rating]
        assert ratings == sorted(ratings, reverse=True)

        priced = (await c.get("/api/v1/workers", params={**near, "service": "gardening", "sort": "price", "limit": 100})).json()
        prices = [w["quoted_price"] for w in priced if w["quoted_price"] is not None]
        assert prices == sorted(prices)

        name = base[0]["name"].split(" ")[0]
        found = (await c.get("/api/v1/workers", params={**near, "q": name.lower(), "limit": 100})).json()
        assert any(name.lower() in w["name"].lower() for w in found)

        assert (await c.get("/api/v1/workers", params={"sort": "bogus"})).status_code == 422
