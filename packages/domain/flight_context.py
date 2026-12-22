"""Flight context and offline intelligence.

Observed, estimated, and unknown positions stay distinct.
Estimates use schedule interpolation between known airports.
No GNSS invention. No upload without consent. No aircraft telemetry claims.
"""

from dataclasses import dataclass, field, replace
from enum import Enum
from typing import Optional, List
from datetime import datetime, timezone
import math


class PositionSource(Enum):
    OBSERVED = "observed"
    ESTIMATED = "estimated"
    UNKNOWN = "unknown"


# WGS84 airport reference points used only for labeled schedule estimates.
AIRPORTS = {
    "DEL": (28.5562, 77.1000),
    "BOM": (19.0896, 72.8656),
    "BLR": (13.1986, 77.7066),
    "MAA": (12.9941, 80.1709),
    "CCU": (22.6547, 88.4467),
    "HYD": (17.2403, 78.4294),
    "COK": (10.1520, 76.4019),
    "GOI": (15.3808, 73.8314),
    "AMD": (23.0772, 72.6347),
    "PNQ": (18.5822, 73.9197),
    "JAI": (26.8242, 75.8122),
    "LKO": (26.7606, 80.8893),
    "GAU": (26.1061, 91.5859),
    "IXC": (30.6735, 76.7885),
    "TRV": (8.4821, 76.9200),
    "SXR": (33.9871, 74.7742),
    "PAT": (25.5913, 85.0880),
    "BBI": (20.2444, 85.8178),
    "IDR": (22.7218, 75.8011),
    "NAG": (21.0922, 79.0472),
    "VNS": (25.4524, 82.8593),
    "IXB": (26.6812, 88.3286),
    "VTZ": (17.7212, 83.2245),
    "IXE": (12.9613, 74.8901),
    "CJB": (11.0300, 77.0434),
    "CCJ": (11.1368, 75.9553),
    "IXM": (9.8345, 78.0934),
    "ATQ": (31.7096, 74.7973),
    "IXJ": (32.6891, 74.8374),
    "IXL": (34.1359, 77.5465),
    "DED": (30.1897, 78.1803),
    "BDQ": (22.3362, 73.2263),
    "IXR": (23.3143, 85.3217),
    "RPR": (21.1804, 81.7388),
    "IMF": (24.7600, 93.8967),
    "IXA": (23.8870, 91.2404),
    "VGA": (16.5304, 80.7968),
    "TIR": (13.6325, 79.5433),
    "MYQ": (12.2300, 76.6550),
    "STV": (21.1141, 72.7418),
    "UDR": (24.6177, 73.8961),
    "JDH": (26.2511, 73.0489),
    "DXB": (25.2532, 55.3657),
    "SIN": (1.3644, 103.9915),
    "LHR": (51.4700, -0.4543),
    "JFK": (40.6413, -73.7781),
    "DOH": (25.2731, 51.6081),
    "AUH": (24.4330, 54.6511),
    "BKK": (13.6900, 100.7501),
    "FRA": (50.0379, 8.5622),
    "CDG": (49.0097, 2.5479),
    "AMS": (52.3105, 4.7683),
}


@dataclass
class PositionSample:
    lat: float
    lon: float
    timestamp: datetime
    accuracy_m: Optional[float]
    source: PositionSource
    altitude_m: Optional[float] = None
    altitude_ref: str = "unknown"


@dataclass
class FlightLeg:
    operating_airline: str
    flight_number: str
    origin: str
    destination: str
    scheduled_departure: datetime
    scheduled_arrival: datetime
    actual_departure: Optional[datetime] = None
    codeshare_aliases: List[str] = field(default_factory=list)


class FlightContext:
    def __init__(self, leg: FlightLeg):
        self.leg = leg
        self.samples: List[PositionSample] = []
        self.phase = "unknown"
        self.eta_range_minutes: Optional[tuple] = None

    def add_observed(
        self,
        lat: float,
        lon: float,
        accuracy_m: float,
        alt_m: Optional[float] = None,
        timestamp: Optional[datetime] = None,
    ) -> bool:
        """Record an OS fix. Reject implausible jumps. Never invent an observed fix."""
        if not _valid_coord(lat, lon):
            return False
        now = timestamp or datetime.now(timezone.utc)
        if self.samples:
            last = self.samples[-1]
            dist_km = self._haversine(last.lat, last.lon, lat, lon)
            dt_s = (now - last.timestamp).total_seconds()
            if dt_s > 0 and dist_km / (dt_s / 3600) > 1200:
                return False
        self.samples.append(
            PositionSample(
                lat=lat,
                lon=lon,
                timestamp=now,
                accuracy_m=accuracy_m,
                source=PositionSource.OBSERVED,
                altitude_m=alt_m,
                altitude_ref="GNSS ellipsoid" if alt_m is not None else "unknown",
            )
        )
        return True

    def current_position(self, now: Optional[datetime] = None) -> PositionSample:
        now = now or datetime.now(timezone.utc)
        if not self.samples:
            return self._estimate(now)
        last = self.samples[-1]
        age = (now - last.timestamp).total_seconds()
        if age > 120:
            return self._estimate(now)
        if age > 30:
            return replace(last, source=PositionSource.ESTIMATED)
        return replace(last)

    def export_position(self, consent: bool, now: Optional[datetime] = None) -> Optional[PositionSample]:
        """F001-A: no upload without consent. Returns None when consent is absent."""
        if not consent:
            return None
        return self.current_position(now)

    def _estimate(self, now: datetime) -> PositionSample:
        origin = AIRPORTS.get(self.leg.origin.upper())
        dest = AIRPORTS.get(self.leg.destination.upper())
        start = self.leg.actual_departure or self.leg.scheduled_departure
        end = self.leg.scheduled_arrival
        if origin is None or dest is None or end <= start:
            if self.samples:
                last = self.samples[-1]
                return replace(last, timestamp=now, accuracy_m=None, source=PositionSource.UNKNOWN)
            return PositionSample(0.0, 0.0, now, None, PositionSource.UNKNOWN)
        span = (end - start).total_seconds()
        frac = (now - start).total_seconds() / span
        frac = min(1.0, max(0.0, frac))
        lat, lon = _interpolate(origin[0], origin[1], dest[0], dest[1], frac)
        return PositionSample(lat, lon, now, None, PositionSource.ESTIMATED)

    @staticmethod
    def _haversine(lat1, lon1, lat2, lon2) -> float:
        radius = 6371.0
        phi1, phi2 = math.radians(lat1), math.radians(lat2)
        dphi = math.radians(lat2 - lat1)
        dlambda = math.radians(lon2 - lon1)
        a = math.sin(dphi / 2) ** 2 + math.cos(phi1) * math.cos(phi2) * math.sin(dlambda / 2) ** 2
        return 2 * radius * math.asin(min(1.0, math.sqrt(a)))

    def ground_speed_kmh(self) -> Optional[float]:
        """From valid observed samples only. Never from pressure."""
        if len(self.samples) < 2:
            return None
        a, b = self.samples[-2], self.samples[-1]
        if a.source != PositionSource.OBSERVED or b.source != PositionSource.OBSERVED:
            return None
        dist = self._haversine(a.lat, a.lon, b.lat, b.lon)
        dt_h = (b.timestamp - a.timestamp).total_seconds() / 3600
        if dt_h <= 0:
            return None
        return dist / dt_h


def _valid_coord(lat: float, lon: float) -> bool:
    return -90.0 <= lat <= 90.0 and -180.0 <= lon <= 180.0


def _interpolate(lat1: float, lon1: float, lat2: float, lon2: float, frac: float) -> tuple:
    phi1, lam1 = math.radians(lat1), math.radians(lon1)
    phi2, lam2 = math.radians(lat2), math.radians(lon2)
    d = 2 * math.asin(
        min(
            1.0,
            math.sqrt(
                math.sin((phi2 - phi1) / 2) ** 2
                + math.cos(phi1) * math.cos(phi2) * math.sin((lam2 - lam1) / 2) ** 2
            ),
        )
    )
    if d == 0:
        return lat1, lon1
    a = math.sin((1 - frac) * d) / math.sin(d)
    b = math.sin(frac * d) / math.sin(d)
    x = a * math.cos(phi1) * math.cos(lam1) + b * math.cos(phi2) * math.cos(lam2)
    y = a * math.cos(phi1) * math.sin(lam1) + b * math.cos(phi2) * math.sin(lam2)
    z = a * math.sin(phi1) + b * math.sin(phi2)
    lat = math.degrees(math.atan2(z, math.sqrt(x * x + y * y)))
    lon = math.degrees(math.atan2(y, x))
    return lat, lon
