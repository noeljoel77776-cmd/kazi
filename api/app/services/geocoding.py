"""
Reverse geocoding.

Turns a GPS fix into a name a person recognises — "Mikocheni B, Kinondoni"
rather than "-6.7719, 39.2652" — so a customer can drop a pin and post a job
without ever typing an address.

Runs server-side on purpose: the upstream service requires an identifying
User-Agent and rate-limits by caller, neither of which can be enforced from a
browser or a phone. Results are cached because the same corner of the city is
looked up over and over.
"""

from __future__ import annotations

import asyncio
import logging
import time
from dataclasses import dataclass

import httpx

log = logging.getLogger(__name__)

NOMINATIM_URL = "https://nominatim.openstreetmap.org/reverse"

#: Nominatim's usage policy requires a real identifier and at most one request
#: per second from a given client.
USER_AGENT = "KAZI/0.1 (marketplace; msaada@kazi.co.tz)"
MIN_INTERVAL_SECONDS = 1.0

#: Coordinates rounded to this many decimals share a cache entry. Four decimals
#: is roughly 11 m — far finer than a street name needs.
CACHE_PRECISION = 4
CACHE_TTL_SECONDS = 24 * 60 * 60
CACHE_MAX_ENTRIES = 5_000


@dataclass(slots=True)
class Place:
    """A resolved position. `label` is what a person reads."""

    label: str
    ward: str | None
    city: str
    lat: float
    lng: float
    #: False when the lookup failed and the label is just the coordinates.
    resolved: bool = True


_cache: dict[tuple[float, float], tuple[float, Place]] = {}
_lock = asyncio.Lock()
_last_call = 0.0


def _key(lat: float, lng: float) -> tuple[float, float]:
    return (round(lat, CACHE_PRECISION), round(lng, CACHE_PRECISION))


def _coordinate_label(lat: float, lng: float) -> Place:
    return Place(
        label=f"{lat:.4f}, {lng:.4f}",
        ward=None,
        city="Dar es Salaam",
        lat=lat,
        lng=lng,
        resolved=False,
    )


def _compose(address: dict, lat: float, lng: float) -> Place:
    """
    Builds a short, local-sounding label from the parts Nominatim returns.

    Tanzanian addresses are usually spoken as neighbourhood plus district, so
    that is what we lead with; a road name is used when there is one.
    """
    neighbourhood = (
        address.get("neighbourhood")
        or address.get("suburb")
        or address.get("quarter")
        or address.get("village")
        or address.get("hamlet")
    )
    road = address.get("road")
    district = (
        address.get("city_district")
        or address.get("county")
        or address.get("municipality")
    )
    city = (
        address.get("city")
        or address.get("town")
        or address.get("state")
        or "Dar es Salaam"
    )

    parts = [p for p in (road, neighbourhood, district) if p]
    # Drop duplicates while keeping order — "Mikocheni, Mikocheni" reads badly.
    seen: set[str] = set()
    unique = [p for p in parts if not (p in seen or seen.add(p))]

    label = ", ".join(unique[:2]) if unique else city
    return Place(label=label, ward=neighbourhood, city=city, lat=lat, lng=lng)


async def reverse(lat: float, lng: float) -> Place:
    """
    Names a position. Never raises: an unreachable geocoder degrades to the
    coordinates so posting a job is never blocked by it.
    """
    global _last_call

    key = _key(lat, lng)
    now = time.monotonic()
    cached = _cache.get(key)
    if cached and now - cached[0] < CACHE_TTL_SECONDS:
        return cached[1]

    async with _lock:
        # Respect the one-request-per-second policy.
        wait = MIN_INTERVAL_SECONDS - (time.monotonic() - _last_call)
        if wait > 0:
            await asyncio.sleep(wait)
        _last_call = time.monotonic()

        try:
            async with httpx.AsyncClient(timeout=6.0) as client:
                response = await client.get(
                    NOMINATIM_URL,
                    params={
                        "lat": lat,
                        "lon": lng,
                        "format": "jsonv2",
                        "zoom": 16,
                        "addressdetails": 1,
                    },
                    headers={"User-Agent": USER_AGENT, "Accept-Language": "en"},
                )
            if response.status_code != 200:
                log.warning("reverse geocode: upstream %s", response.status_code)
                return _coordinate_label(lat, lng)

            place = _compose(response.json().get("address", {}), lat, lng)
        except (httpx.HTTPError, ValueError) as exc:
            log.warning("reverse geocode failed (%s), using coordinates", exc)
            return _coordinate_label(lat, lng)

    if len(_cache) >= CACHE_MAX_ENTRIES:
        _cache.clear()
    _cache[key] = (time.monotonic(), place)
    return place
