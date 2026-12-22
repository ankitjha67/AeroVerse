"""Offline places dataset and What's below descriptions."""

from pathlib import Path

import pytest

import places
from places import PlacesError, describe_below, load_places, parse_places

ROOT = Path(__file__).resolve().parents[1]
CANONICAL = ROOT / "data" / "places" / "places_v1.csv"
FLUTTER_ASSET = ROOT / "apps" / "mobile" / "assets" / "places_v1.csv"


def test_dataset_loads_and_is_valid():
    loaded = load_places(CANONICAL)
    assert len(loaded) >= 150
    kinds = {p.kind for p in loaded}
    assert kinds == places.KINDS
    assert sum(1 for p in loaded if p.country == "India") >= 100


def test_flutter_asset_matches_canonical_dataset():
    assert FLUTTER_ASSET.read_bytes() == CANONICAL.read_bytes()


def test_dataset_has_no_pipe_or_em_dash_in_text():
    text = CANONICAL.read_text(encoding="utf-8")
    assert "\u2014" not in text
    for line in text.splitlines()[1:]:
        assert line.count("|") == 7


def test_point_places_do_not_sit_inside_water_areas():
    loaded = load_places(CANONICAL)
    waters = [p for p in loaded if p.kind == "water"]
    for city in (p for p in loaded if p.kind == "city" and p.region != "Lakshadweep" and p.country != "Maldives"):
        for water in waters:
            d = places.haversine_km(city.lat, city.lon, water.lat, water.lon)
            assert d > water.radius_km, f"{city.name} falls inside {water.name}"


def test_parse_rejects_bad_rows():
    header = places.HEADER
    with pytest.raises(PlacesError):
        parse_places("wrong|header\n")
    with pytest.raises(PlacesError):
        parse_places(header + "\nA|city|R|C|95|10|0|S\n")
    with pytest.raises(PlacesError):
        parse_places(header + "\nA|volcano|R|C|10|10|0|S\n")
    with pytest.raises(PlacesError):
        parse_places(header + "\nA|city|R|C|10|10|5|S\n")
    with pytest.raises(PlacesError):
        parse_places(header + "\nA|area|R|C|10|10|0|S\n")
    with pytest.raises(PlacesError):
        parse_places(header + "\nA|city|R|C|10|10|0|S\nA|city|R|C|11|11|0|S\n")
    with pytest.raises(PlacesError):
        parse_places(header + "\nA|city|R|C|10|10|0\n")


def test_near_agra_reports_taj_mahal_and_agra():
    report = describe_below(27.17, 78.03, load_places(CANONICAL))
    names = [m.place.name for m in report.nearby]
    assert report.nearest is not None
    assert report.nearest.place.name in {"Agra", "Taj Mahal"}
    assert "Agra" in names and "Taj Mahal" in names
    assert report.nearest.distance_km < 5


def test_device_fix_in_gurugram_names_gurugram():
    # Fix observed on LE2111 on 15 December 2026: 28.4790 N, 76.9755 E.
    report = describe_below(28.479, 76.9755, load_places(CANONICAL))
    assert report.nearest is not None
    assert report.nearest.place.name == "Gurugram"
    assert report.nearest.place.region == "Haryana"


def test_over_thar_desert_reports_area_and_direction():
    report = describe_below(27.2, 71.2, load_places(CANONICAL))
    assert "Thar Desert" in [a.place.name for a in report.areas]
    assert report.nearest is not None
    assert report.nearest.place.name == "Jaisalmer"
    assert report.nearest.direction in {"W", "SW", "NW"}


def test_over_bay_of_bengal_has_no_nearby_cities():
    report = describe_below(15.0, 88.0, load_places(CANONICAL))
    assert [a.place.name for a in report.areas] == ["Bay of Bengal (central)"]
    assert report.nearby == []
    assert report.nearest is not None and report.nearest.distance_km > 400


def test_ahead_uses_heading_cone():
    loaded = load_places(CANONICAL)
    # Between Delhi and Agra heading south-east toward Agra.
    report = describe_below(28.0, 77.6, loaded, heading_deg=140.0)
    assert "Agra" in [m.place.name for m in report.ahead]
    behind = describe_below(28.0, 77.6, loaded, heading_deg=320.0)
    assert "Agra" not in [m.place.name for m in behind.ahead]


def test_compass_points():
    assert places.compass_point(0) == "N"
    assert places.compass_point(44) == "NE"
    assert places.compass_point(90) == "E"
    assert places.compass_point(200) == "S"
    assert places.compass_point(350) == "N"


def test_describe_rejects_invalid_position():
    with pytest.raises(PlacesError):
        describe_below(120.0, 0.0, load_places(CANONICAL))
