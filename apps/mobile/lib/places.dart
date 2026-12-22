import 'dart:math';

import 'flight_context.dart';

/// Offline place descriptions for the What's below view.
///
/// Mirrors packages/domain/places.py. Points carry radius 0. Areas and water
/// bodies carry an approximate radius and are always shown as approximate.

const String placesHeader = 'name|kind|region|country|lat|lon|radius_km|summary';
const Set<String> pointKinds = <String>{'city', 'landmark'};
const Set<String> areaKinds = <String>{'area', 'water'};
const List<String> _compass = <String>['N', 'NE', 'E', 'SE', 'S', 'SW', 'W', 'NW'];
const double nearbyKm = 200;
const double aheadKm = 400;
const double aheadConeDeg = 30;

class PlacesException implements Exception {
  PlacesException(this.message);

  final String message;

  @override
  String toString() => 'PlacesException: $message';
}

class Place {
  const Place({
    required this.name,
    required this.kind,
    required this.region,
    required this.country,
    required this.latitude,
    required this.longitude,
    required this.radiusKm,
    required this.summary,
  });

  final String name;
  final String kind;
  final String region;
  final String country;
  final double latitude;
  final double longitude;
  final double radiusKm;
  final String summary;

  bool get isArea => areaKinds.contains(kind);

  String get kindLabel {
    switch (kind) {
      case 'city':
        return 'City';
      case 'landmark':
        return 'Landmark';
      case 'water':
        return 'Water';
      default:
        return 'Area';
    }
  }

  String get regionLine => region == country ? country : '$region, $country';
}

class PlaceDistance {
  const PlaceDistance(this.place, this.distanceKm, this.bearingDeg);

  final Place place;
  final double distanceKm;
  final double bearingDeg;

  String get direction => compassPoint(bearingDeg);
}

class BelowReport {
  const BelowReport({
    required this.nearest,
    required this.areas,
    required this.nearby,
    required this.ahead,
  });

  final PlaceDistance? nearest;
  final List<PlaceDistance> areas;
  final List<PlaceDistance> nearby;
  final List<PlaceDistance> ahead;
}

List<Place> parsePlaces(String text) {
  final lines = text.split(RegExp(r'\r?\n')).map((line) => line.trim()).where((line) => line.isNotEmpty).toList();
  if (lines.isEmpty || lines.first != placesHeader) {
    throw PlacesException('places header mismatch');
  }
  final places = <Place>[];
  final names = <String>{};
  for (var i = 1; i < lines.length; i++) {
    final number = i + 1;
    final parts = lines[i].split('|').map((part) => part.trim()).toList();
    if (parts.length != 8) {
      throw PlacesException('line $number: expected 8 fields');
    }
    final name = parts[0];
    final kind = parts[1];
    if (name.isEmpty || parts[2].isEmpty || parts[3].isEmpty || parts[7].isEmpty) {
      throw PlacesException('line $number: empty field');
    }
    if (!pointKinds.contains(kind) && !areaKinds.contains(kind)) {
      throw PlacesException('line $number: unknown kind $kind');
    }
    final lat = double.tryParse(parts[4]);
    final lon = double.tryParse(parts[5]);
    final radius = double.tryParse(parts[6]);
    if (lat == null || lon == null || radius == null) {
      throw PlacesException('line $number: bad number');
    }
    if (!validCoord(lat, lon)) {
      throw PlacesException('line $number: coordinate out of range');
    }
    if (pointKinds.contains(kind) && radius != 0) {
      throw PlacesException('line $number: point places use radius 0');
    }
    if (areaKinds.contains(kind) && !(radius > 0 && radius <= 2000)) {
      throw PlacesException('line $number: area radius out of range');
    }
    if (!names.add(name)) {
      throw PlacesException('line $number: duplicate name $name');
    }
    places.add(
      Place(
        name: name,
        kind: kind,
        region: parts[2],
        country: parts[3],
        latitude: lat,
        longitude: lon,
        radiusKm: radius,
        summary: parts[7],
      ),
    );
  }
  if (places.isEmpty) {
    throw PlacesException('places dataset is empty');
  }
  return places;
}

double bearingDeg(double lat1, double lon1, double lat2, double lon2) {
  final p1 = lat1 * pi / 180;
  final p2 = lat2 * pi / 180;
  final dl = (lon2 - lon1) * pi / 180;
  final y = sin(dl) * cos(p2);
  final x = cos(p1) * sin(p2) - sin(p1) * cos(p2) * cos(dl);
  return (atan2(y, x) * 180 / pi + 360) % 360;
}

String compassPoint(double bearing) {
  final normalized = bearing % 360;
  return _compass[((normalized + 22.5) ~/ 45) % 8];
}

double _angleDiff(double a, double b) {
  final d = (a - b).abs() % 360;
  return min(d, 360 - d);
}

BelowReport describeBelow(
  double lat,
  double lon,
  List<Place> places, {
  double? headingDeg,
}) {
  if (!validCoord(lat, lon)) {
    throw PlacesException('position out of range');
  }
  final measured = places
      .map(
        (place) => PlaceDistance(
          place,
          haversineKm(lat, lon, place.latitude, place.longitude),
          bearingDeg(lat, lon, place.latitude, place.longitude),
        ),
      )
      .toList();
  final points = measured.where((m) => !m.place.isArea).toList()
    ..sort((a, b) => a.distanceKm.compareTo(b.distanceKm));
  final areas = measured.where((m) => m.place.isArea && m.distanceKm <= m.place.radiusKm).toList()
    ..sort((a, b) => (a.distanceKm / a.place.radiusKm).compareTo(b.distanceKm / b.place.radiusKm));
  final nearby = points.where((m) => m.distanceKm <= nearbyKm).take(6).toList();
  final ahead = headingDeg == null
      ? <PlaceDistance>[]
      : points
          .where(
            (m) => m.distanceKm > 5 && m.distanceKm <= aheadKm && _angleDiff(m.bearingDeg, headingDeg) <= aheadConeDeg,
          )
          .take(3)
          .toList();
  return BelowReport(
    nearest: points.isEmpty ? null : points.first,
    areas: areas,
    nearby: nearby,
    ahead: ahead,
  );
}
