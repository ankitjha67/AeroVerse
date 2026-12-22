"""Build the offline map and worldwide places bundled with the AeroVerse app.

Sources, downloaded separately into the directory given on the command line:

- Natural Earth 1:10m vector data, version 5.1.1, public domain.
  https://www.naturalearthdata.com/
- GeoNames cities5000, admin1CodesASCII, and countryInfo, licensed under
  CC BY 4.0. https://www.geonames.org/

Usage:
    python scripts/build_offline_map.py <download directory>

Outputs:
    apps/mobile/assets/offline_map/offline_map.bin.gz
    apps/mobile/assets/offline_map/world_places.tsv.gz
"""

from __future__ import annotations

import gzip
import math
import struct
import sys
from pathlib import Path

import shapefile

ROOT = Path(__file__).resolve().parents[1]
OUT = ROOT / "apps" / "mobile" / "assets" / "offline_map"
SCALE = 100_000
MAGIC = b"AVOMAP01"

LAYER_LAND = 1
LAYER_LAKES = 2
LAYER_RIVERS = 3
LAYER_COUNTRIES = 4
LAYER_STATES = 5
LAYER_MARINE = 6
LAYER_REGIONS = 7

# Simplification tolerance in degrees for each layer.
TOLERANCE = {
    LAYER_LAND: 0.004,
    LAYER_LAKES: 0.004,
    LAYER_RIVERS: 0.006,
    LAYER_COUNTRIES: 0.004,
    LAYER_STATES: 0.008,
    LAYER_MARINE: 0.02,
    LAYER_REGIONS: 0.02,
}

SKIP_PLACE_CODES = {"PPLQ", "PPLH", "PPLW", "PPLCH"}


def write_varint(buf: bytearray, value: int) -> None:
    while True:
        byte = value & 0x7F
        value >>= 7
        if value:
            buf.append(byte | 0x80)
        else:
            buf.append(byte)
            return


def write_zigzag(buf: bytearray, value: int) -> None:
    write_varint(buf, (value << 1) ^ (value >> 63) if value < 0 else value << 1)


def write_string(buf: bytearray, text: str) -> None:
    data = text.encode("utf-8")
    if len(data) > 65535:
        raise ValueError("string too long")
    buf += struct.pack("<H", len(data))
    buf += data


def perpendicular_distance(p, a, b) -> float:
    if a == b:
        return math.hypot(p[0] - a[0], p[1] - a[1])
    dx = b[0] - a[0]
    dy = b[1] - a[1]
    t = ((p[0] - a[0]) * dx + (p[1] - a[1]) * dy) / (dx * dx + dy * dy)
    t = max(0.0, min(1.0, t))
    return math.hypot(p[0] - (a[0] + t * dx), p[1] - (a[1] + t * dy))


def simplify(points: list[tuple[float, float]], tolerance: float) -> list[tuple[float, float]]:
    if len(points) <= 2 or tolerance <= 0:
        return points
    keep = [False] * len(points)
    keep[0] = keep[-1] = True
    stack = [(0, len(points) - 1)]
    while stack:
        start, end = stack.pop()
        farthest = -1.0
        index = -1
        for i in range(start + 1, end):
            d = perpendicular_distance(points[i], points[start], points[end])
            if d > farthest:
                farthest = d
                index = i
        if farthest > tolerance and index > 0:
            keep[index] = True
            stack.append((start, index))
            stack.append((index, end))
    return [p for p, k in zip(points, keep) if k]


def ring_area(points: list[tuple[float, float]]) -> float:
    area = 0.0
    for i in range(len(points)):
        x1, y1 = points[i]
        x2, y2 = points[(i + 1) % len(points)]
        area += x1 * y2 - x2 * y1
    return area / 2.0


def split_parts(shape) -> list[list[tuple[float, float]]]:
    parts = list(shape.parts) + [len(shape.points)]
    return [[(float(x), float(y)) for x, y in shape.points[parts[i]:parts[i + 1]]] for i in range(len(parts) - 1)]


def point_in_ring(x: float, y: float, ring: list[tuple[float, float]]) -> bool:
    inside = False
    j = len(ring) - 1
    for i in range(len(ring)):
        xi, yi = ring[i]
        xj, yj = ring[j]
        if (yi > y) != (yj > y):
            if x < (xj - xi) * (y - yi) / (yj - yi) + xi:
                inside = not inside
        j = i
    return inside


def label_point(rings: list[tuple[bool, list[tuple[float, float]]]]) -> tuple[float, float]:
    outer = [(hole, ring) for hole, ring in rings if not hole and len(ring) >= 3]
    if not outer:
        ring = rings[0][1]
        return ring[0]
    _, ring = max(outer, key=lambda item: abs(ring_area(item[1])))
    holes = [r for hole, r in rings if hole]
    cx = sum(p[0] for p in ring) / len(ring)
    cy = sum(p[1] for p in ring) / len(ring)

    def inside(x: float, y: float) -> bool:
        return point_in_ring(x, y, ring) and not any(point_in_ring(x, y, h) for h in holes)

    if inside(cx, cy):
        return cx, cy
    xs = [p[0] for p in ring]
    ys = [p[1] for p in ring]
    best = None
    steps = 24
    for i in range(1, steps):
        for j in range(1, steps):
            x = min(xs) + (max(xs) - min(xs)) * i / steps
            y = min(ys) + (max(ys) - min(ys)) * j / steps
            if inside(x, y):
                d = (x - cx) ** 2 + (y - cy) ** 2
                if best is None or d < best[0]:
                    best = (d, x, y)
    if best is not None:
        return best[1], best[2]
    return ring[0]


def clean(text) -> str:
    if text is None:
        return ""
    return str(text).replace("\u2014", "-").replace("\t", " ").replace("\n", " ").strip()


class Feature:
    def __init__(self, name: str, kind: str, min_zoom: float, rank: int, rings):
        self.name = name
        self.kind = kind
        self.min_zoom = min_zoom
        self.rank = rank
        self.rings = rings


def polygon_feature(shape, name, kind, min_zoom, rank, tolerance) -> Feature | None:
    rings = []
    for part in split_parts(shape):
        if len(part) < 4:
            continue
        if part[0] != part[-1]:
            part = part + [part[0]]
        simplified = simplify(part, tolerance)
        if len(simplified) < 4:
            continue
        # Shapefile outer rings are clockwise, which gives a negative signed area.
        hole = ring_area(part) > 0
        rings.append((hole, simplified))
    if not rings:
        return None
    if all(hole for hole, _ in rings):
        rings = [(False, ring) for _, ring in rings]
    return Feature(name, kind, min_zoom, rank, rings)


def line_feature(shape, name, kind, min_zoom, rank, tolerance) -> Feature | None:
    rings = []
    for part in split_parts(shape):
        simplified = simplify(part, tolerance)
        if len(simplified) >= 2:
            rings.append((False, simplified))
    if not rings:
        return None
    return Feature(name, kind, min_zoom, rank, rings)


def read(source: Path, name: str) -> shapefile.Reader:
    return shapefile.Reader(str(source / name / name), encoding="utf-8")


def build_layers(source: Path) -> dict[int, list[Feature]]:
    layers: dict[int, list[Feature]] = {i: [] for i in range(1, 8)}

    for dataset in ("ne_10m_land", "ne_10m_minor_islands"):
        reader = read(source, dataset)
        for shape, record in zip(reader.shapes(), reader.records()):
            rec = record.as_dict()
            feature = polygon_feature(shape, "", "land", float(rec.get("min_zoom") or 0), int(rec.get("scalerank") or 0), TOLERANCE[LAYER_LAND])
            if feature:
                layers[LAYER_LAND].append(feature)

    reader = read(source, "ne_10m_lakes")
    for shape, record in zip(reader.shapes(), reader.records()):
        rec = record.as_dict()
        name = clean(rec.get("name_en") or rec.get("name"))
        feature = polygon_feature(shape, name, clean(rec.get("featurecla")) or "Lake", float(rec.get("min_zoom") or 0), int(rec.get("scalerank") or 0), TOLERANCE[LAYER_LAKES])
        if feature:
            layers[LAYER_LAKES].append(feature)

    reader = read(source, "ne_10m_rivers_lake_centerlines")
    for shape, record in zip(reader.shapes(), reader.records()):
        rec = record.as_dict()
        name = clean(rec.get("name_en") or rec.get("name"))
        feature = line_feature(shape, name, clean(rec.get("featurecla")) or "River", float(rec.get("min_zoom") or 0), int(rec.get("scalerank") or 0), TOLERANCE[LAYER_RIVERS])
        if feature:
            layers[LAYER_RIVERS].append(feature)

    reader = read(source, "ne_10m_admin_0_countries")
    for shape, record in zip(reader.shapes(), reader.records()):
        rec = record.as_dict()
        name = clean(rec.get("NAME_EN") or rec.get("NAME") or rec.get("ADMIN"))
        feature = polygon_feature(shape, name, "country", float(rec.get("MIN_ZOOM") or 0), int(rec.get("LABELRANK") or 0), TOLERANCE[LAYER_COUNTRIES])
        if feature:
            layers[LAYER_COUNTRIES].append(feature)

    reader = read(source, "ne_10m_admin_1_states_provinces")
    for shape, record in zip(reader.shapes(), reader.records()):
        rec = record.as_dict()
        name = clean(rec.get("name_en") or rec.get("name"))
        admin = clean(rec.get("admin"))
        kind = f"state|{admin}"
        feature = polygon_feature(shape, name, kind, float(rec.get("min_zoom") or 0), int(rec.get("labelrank") or 0), TOLERANCE[LAYER_STATES])
        if feature:
            layers[LAYER_STATES].append(feature)

    reader = read(source, "ne_10m_geography_marine_polys")
    for shape, record in zip(reader.shapes(), reader.records()):
        rec = record.as_dict()
        name = clean(rec.get("name_en") or rec.get("name"))
        feature = polygon_feature(shape, name, clean(rec.get("featurecla")) or "sea", 0, int(rec.get("scalerank") or 0), TOLERANCE[LAYER_MARINE])
        if feature:
            layers[LAYER_MARINE].append(feature)

    reader = read(source, "ne_10m_geography_regions_polys")
    for shape, record in zip(reader.shapes(), reader.records()):
        rec = record.as_dict()
        kind = clean(rec.get("FEATURECLA"))
        if kind == "Dragons-be-here":
            continue
        name = clean(rec.get("NAME_EN") or rec.get("NAME"))
        feature = polygon_feature(shape, name, kind, 0, int(rec.get("SCALERANK") or 0), TOLERANCE[LAYER_REGIONS])
        if feature:
            layers[LAYER_REGIONS].append(feature)

    return layers


def encode_map(layers: dict[int, list[Feature]]) -> bytes:
    buf = bytearray()
    buf += MAGIC
    buf += struct.pack("<II", 1, len(layers))
    for layer_id in sorted(layers):
        features = layers[layer_id]
        buf += struct.pack("<BI", layer_id, len(features))
        is_line = layer_id == LAYER_RIVERS
        for feature in features:
            write_string(buf, feature.name)
            write_string(buf, feature.kind)
            xs = [p[0] for _, ring in feature.rings for p in ring]
            ys = [p[1] for _, ring in feature.rings for p in ring]
            if is_line:
                longest = max((ring for _, ring in feature.rings), key=len)
                label = longest[len(longest) // 2]
            else:
                label = label_point(feature.rings)
            buf += struct.pack(
                "<fhffffff",
                feature.min_zoom,
                max(-32768, min(32767, feature.rank)),
                min(xs),
                min(ys),
                max(xs),
                max(ys),
                label[0],
                label[1],
            )
            write_varint(buf, len(feature.rings))
            for hole, ring in feature.rings:
                buf.append(1 if hole else 0)
                quantized = []
                for x, y in ring:
                    q = (round(x * SCALE), round(y * SCALE))
                    if not quantized or quantized[-1] != q:
                        quantized.append(q)
                if len(quantized) < 2:
                    quantized = quantized * 2
                write_varint(buf, len(quantized))
                px, py = quantized[0]
                buf += struct.pack("<ii", px, py)
                for x, y in quantized[1:]:
                    write_zigzag(buf, x - px)
                    write_zigzag(buf, y - py)
                    px, py = x, y
    return bytes(buf)


def build_places(source: Path) -> tuple[str, int]:
    countries = {}
    with open(source / "countryInfo.txt", encoding="utf-8") as handle:
        for line in handle:
            if line.startswith("#") or not line.strip():
                continue
            parts = line.rstrip("\n").split("\t")
            countries[parts[0]] = clean(parts[4])
    admin1 = {}
    with open(source / "admin1CodesASCII.txt", encoding="utf-8") as handle:
        for line in handle:
            parts = line.rstrip("\n").split("\t")
            if len(parts) >= 2:
                admin1[parts[0]] = clean(parts[1])

    rows = ["name\tregion\tcountry\tlat\tlon\tpopulation\tcode"]
    count = 0
    with open(source / "cities5000" / "cities5000.txt", encoding="utf-8") as handle:
        for line in handle:
            parts = line.rstrip("\n").split("\t")
            if len(parts) < 15 or parts[6] != "P" or parts[7] in SKIP_PLACE_CODES:
                continue
            name = clean(parts[1])
            country = countries.get(parts[8], parts[8])
            region = admin1.get(f"{parts[8]}.{parts[10]}", "") or country
            if not name or not country:
                continue
            lat = float(parts[4])
            lon = float(parts[5])
            population = int(parts[14] or 0)
            rows.append(f"{name}\t{clean(region)}\t{country}\t{lat:.5f}\t{lon:.5f}\t{population}\t{parts[7]}")
            count += 1
    return "\n".join(rows) + "\n", count


def main() -> None:
    if len(sys.argv) != 2:
        raise SystemExit(__doc__)
    source = Path(sys.argv[1])
    OUT.mkdir(parents=True, exist_ok=True)
    layers = build_layers(source)
    raw = encode_map(layers)
    map_path = OUT / "offline_map.bin.gz"
    map_path.write_bytes(gzip.compress(raw, compresslevel=9, mtime=0))
    for layer_id, features in sorted(layers.items()):
        points = sum(len(ring) for f in features for _, ring in f.rings)
        print(f"layer {layer_id}: {len(features)} features, {points} points")
    print(f"{map_path.relative_to(ROOT)}: {len(raw)} bytes raw, {map_path.stat().st_size} bytes compressed")

    text, count = build_places(source)
    places_path = OUT / "world_places.tsv.gz"
    places_path.write_bytes(gzip.compress(text.encode("utf-8"), compresslevel=9, mtime=0))
    print(f"{places_path.relative_to(ROOT)}: {count} places, {len(text.encode('utf-8'))} bytes raw, {places_path.stat().st_size} bytes compressed")


if __name__ == "__main__":
    main()
