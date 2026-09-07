from math import asin, cos, radians, sin, sqrt

EARTH_RADIUS_KM = 6371.0


def haversine_km(lat1: float, lng1: float, lat2: float, lng2: float) -> float:
    """Great-circle distance. Accurate enough for city-scale dispatch."""
    d_lat = radians(lat2 - lat1)
    d_lng = radians(lng2 - lng1)
    a = (
        sin(d_lat / 2) ** 2
        + cos(radians(lat1)) * cos(radians(lat2)) * sin(d_lng / 2) ** 2
    )
    return 2 * EARTH_RADIUS_KM * asin(sqrt(a))


def eta_minutes(distance_km: float, avg_speed_kmh: float = 18.0) -> int:
    """Dar es Salaam traffic averages well under open-road speed."""
    return max(1, round(distance_km / avg_speed_kmh * 60))
