"""Offline place descriptions for the What's below view.

The dataset is a curated, pipe-separated list of real places. Points carry a
radius of 0. Areas and water bodies carry an approximate radius in km and are
always reported as approximate. Nothing here talks to a network or a radio.
"""

from __future__ import annotations

import math
from dataclasses import dataclass
from pathlib import Path
from typing import Iterable, List, Optional

HEADER = "name|kind|region|country|lat|lon|radius_km|summary"
POINT_KINDS = {"city", "landmark"}
AREA_KINDS = {"area", "water"}
KINDS = POINT_KINDS | AREA_KINDS
COMPASS = ("N", "NE", "E", "SE", "S", "SW", "W", "NW")
EARTH_RADIUS_KM = 6371.0
NEARBY_KM = 200.0
AHEAD_KM = 400.0
AHEAD_CONE_DEG = 30.0


class PlacesError(ValueError):
    """Raised when the dataset is malformed. Loading fails closed."""


@dataclass(frozen=True)
class Place:
    name: str
    kind: str
    region: str
    country: str
    lat: float
    lon: float
    radius_km: float
    summary: str

    @property
    def is_area(self) -> bool:
        return self.kind in AREA_KINDS


@dataclass(frozen=True)
class PlaceDistance:
    place: Place
    distance_km: float
    bearing_deg: float

    @property
    def direction(self) -> str:
        return compass_point(self.bearing_deg)


@dataclass(frozen=True)
class BelowReport:
    nearest: Optional[PlaceDistance]
    areas: List[PlaceDistance]
    nearby: List[PlaceDistance]
    ahead: List[PlaceDistance]


def parse_places(text: str) -> List[Place]:
    lines = [line.strip() for line in text.splitlines() if line.strip()]
    if not lines or lines[0] != HEADER:
        raise PlacesError("places header mismatch")
    places: List[Place] = []
    names = set()
    for number, line in enumerate(lines[1:], start=2):
        parts = line.split("|")
        if len(parts) != 8:
            raise PlacesError(f"line {number}: expected 8 fields")
        name, kind, region, country, lat_s, lon_s, radius_s, summary = (p.strip() for p in parts)
        if not name or not region or not country or not summary:
            raise PlacesError(f"line {number}: empty field")
        if kind not in KINDS:
            raise PlacesError(f"line {number}: unknown kind {kind}")
        try:
            lat, lon, radius = float(lat_s), float(lon_s), float(radius_s)
        except ValueError as exc:
            raise PlacesError(f"line {number}: bad number") from exc
        if not (-90.0 <= lat <= 90.0 and -180.0 <= lon <= 180.0):
            raise PlacesError(f"line {number}: coordinate out of range")
        if kind in POINT_KINDS and radius != 0:
            raise PlacesError(f"line {number}: point places use radius 0")
        if kind in AREA_KINDS and not (0 < radius <= 2000):
            raise PlacesError(f"line {number}: area radius out of range")
        if name in names:
            raise PlacesError(f"line {number}: duplicate name {name}")
        names.add(name)
        places.append(Place(name, kind, region, country, lat, lon, radius, summary))
    if not places:
        raise PlacesError("places dataset is empty")
    return places


def load_places(path: Path) -> List[Place]:
    return parse_places(Path(path).read_text(encoding="utf-8"))


def haversine_km(lat1: float, lon1: float, lat2: float, lon2: float) -> float:
    p1, p2 = math.radians(lat1), math.radians(lat2)
    dp = p2 - p1
    dl = math.radians(lon2 - lon1)
    a = math.sin(dp / 2) ** 2 + math.cos(p1) * math.cos(p2) * math.sin(dl / 2) ** 2
    return 2 * EARTH_RADIUS_KM * math.asin(min(1.0, math.sqrt(a)))


def bearing_deg(lat1: float, lon1: float, lat2: float, lon2: float) -> float:
    p1, p2 = math.radians(lat1), math.radians(lat2)
    dl = math.radians(lon2 - lon1)
    y = math.sin(dl) * math.cos(p2)
    x = math.cos(p1) * math.sin(p2) - math.sin(p1) * math.cos(p2) * math.cos(dl)
    return (math.degrees(math.atan2(y, x)) + 360.0) % 360.0


def compass_point(bearing: float) -> str:
    return COMPASS[int(((bearing % 360.0) + 22.5) // 45.0) % 8]


def _angle_diff(a: float, b: float) -> float:
    d = abs((a - b) % 360.0)
    return min(d, 360.0 - d)


def describe_below(
    lat: float,
    lon: float,
    places: Iterable[Place],
    heading_deg: Optional[float] = None,
) -> BelowReport:
    if not (-90.0 <= lat <= 90.0 and -180.0 <= lon <= 180.0):
        raise PlacesError("position out of range")
    measured = [
        PlaceDistance(p, haversine_km(lat, lon, p.lat, p.lon), bearing_deg(lat, lon, p.lat, p.lon))
        for p in places
    ]
    points = sorted((m for m in measured if not m.place.is_area), key=lambda m: m.distance_km)
    areas = sorted(
        (m for m in measured if m.place.is_area and m.distance_km <= m.place.radius_km),
        key=lambda m: m.distance_km / m.place.radius_km,
    )
    nearby = [m for m in points if m.distance_km <= NEARBY_KM][:6]
    ahead: List[PlaceDistance] = []
    if heading_deg is not None:
        ahead = [
            m
            for m in points
            if 5.0 < m.distance_km <= AHEAD_KM and _angle_diff(m.bearing_deg, heading_deg) <= AHEAD_CONE_DEG
        ][:3]
    return BelowReport(points[0] if points else None, areas, nearby, ahead)
