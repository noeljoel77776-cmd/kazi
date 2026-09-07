from fastapi import APIRouter, Query

from app.core.deps import CurrentUser
from app.schemas import PlaceOut
from app.services import geocoding

router = APIRouter(prefix="/geo", tags=["geo"])


@router.get("/reverse", response_model=PlaceOut)
async def reverse_geocode(
    user: CurrentUser,
    lat: float = Query(ge=-90, le=90),
    lng: float = Query(ge=-180, le=180),
) -> PlaceOut:
    """
    Names a GPS position so a customer can drop a pin instead of typing an
    address. Falls back to the coordinates when the geocoder is unreachable,
    which keeps posting a job possible offline.
    """
    place = await geocoding.reverse(lat, lng)
    return PlaceOut(
        label=place.label,
        ward=place.ward,
        city=place.city,
        lat=place.lat,
        lng=place.lng,
        resolved=place.resolved,
    )
