import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter/services.dart';

import 'flight_context.dart';
import 'places.dart';

/// Offline map and worldwide places bundled with the app.
///
/// The map comes from Natural Earth 1:10m, which is in the public domain.
/// The worldwide places come from GeoNames, licensed under CC BY 4.0.
/// Both are stored in the app, so What's below draws the map and names places
/// without Wi-Fi or mobile data.

const String offlineMapAsset = 'assets/offline_map/offline_map.bin.gz';
const String worldPlacesAsset = 'assets/offline_map/world_places.tsv.gz';

const String offlineMapAttribution =
    'Map data: Natural Earth. Places: GeoNames, CC BY 4.0.';

const int layerLand = 1;
const int layerLakes = 2;
const int layerRivers = 3;
const int layerCountries = 4;
const int layerStates = 5;
const int layerMarine = 6;
const int layerRegions = 7;

class OfflineMapException implements Exception {
  OfflineMapException(this.message);

  final String message;

  @override
  String toString() => 'OfflineMapException: $message';
}

class MapRing {
  MapRing(this.hole, this.coordinates);

  final bool hole;

  /// Longitude and latitude pairs: lon0, lat0, lon1, lat1, ...
  final Float64List coordinates;

  int get length => coordinates.length ~/ 2;
}

class MapFeature {
  MapFeature({
    required this.name,
    required this.kind,
    required this.minZoom,
    required this.rank,
    required this.minLon,
    required this.minLat,
    required this.maxLon,
    required this.maxLat,
    required this.labelLon,
    required this.labelLat,
    required this.rings,
  });

  final String name;
  final String kind;
  final double minZoom;
  final int rank;
  final double minLon;
  final double minLat;
  final double maxLon;
  final double maxLat;
  final double labelLon;
  final double labelLat;
  final List<MapRing> rings;

  /// The part after `|` in a state kind is the country that contains the state.
  String get kindName => kind.split('|').first;

  String get parentName {
    final index = kind.indexOf('|');
    return index < 0 ? '' : kind.substring(index + 1);
  }

  double get extent => max(maxLon - minLon, maxLat - minLat);

  bool overlaps(double west, double south, double east, double north) =>
      maxLon >= west && minLon <= east && maxLat >= south && minLat <= north;

  bool containsPoint(double lat, double lon) {
    if (lon < minLon || lon > maxLon || lat < minLat || lat > maxLat) {
      return false;
    }
    // Even-odd rule across outer rings and holes.
    var inside = false;
    for (final ring in rings) {
      if (_inRing(lon, lat, ring.coordinates)) {
        inside = !inside;
      }
    }
    return inside;
  }
}

bool _inRing(double x, double y, Float64List ring) {
  var inside = false;
  final count = ring.length ~/ 2;
  var j = count - 1;
  for (var i = 0; i < count; i++) {
    final xi = ring[i * 2];
    final yi = ring[i * 2 + 1];
    final xj = ring[j * 2];
    final yj = ring[j * 2 + 1];
    if ((yi > y) != (yj > y) && x < (xj - xi) * (y - yi) / (yj - yi) + xi) {
      inside = !inside;
    }
    j = i;
  }
  return inside;
}

class _Reader {
  _Reader(this.bytes) : data = ByteData.sublistView(bytes);

  final Uint8List bytes;
  final ByteData data;
  int offset = 0;

  void _need(int count) {
    if (offset + count > bytes.length) {
      throw OfflineMapException('offline map ended early');
    }
  }

  int uint8() {
    _need(1);
    return bytes[offset++];
  }

  int uint32() {
    _need(4);
    final value = data.getUint32(offset, Endian.little);
    offset += 4;
    return value;
  }

  int int32() {
    _need(4);
    final value = data.getInt32(offset, Endian.little);
    offset += 4;
    return value;
  }

  int int16() {
    _need(2);
    final value = data.getInt16(offset, Endian.little);
    offset += 2;
    return value;
  }

  double float32() {
    _need(4);
    final value = data.getFloat32(offset, Endian.little);
    offset += 4;
    return value;
  }

  int varint() {
    var result = 0;
    var shift = 0;
    while (true) {
      final byte = uint8();
      result |= (byte & 0x7F) << shift;
      if (byte & 0x80 == 0) {
        return result;
      }
      shift += 7;
      if (shift > 63) {
        throw OfflineMapException('offline map has a damaged number');
      }
    }
  }

  int zigzag() {
    final value = varint();
    return (value >> 1) ^ -(value & 1);
  }

  String string() {
    _need(2);
    final length = data.getUint16(offset, Endian.little);
    offset += 2;
    _need(length);
    final value = utf8.decode(bytes.sublist(offset, offset + length));
    offset += length;
    return value;
  }
}

/// Decoded offline map layers.
class OfflineMapData {
  OfflineMapData(this.layers);

  final Map<int, List<MapFeature>> layers;

  List<MapFeature> layer(int id) => layers[id] ?? const <MapFeature>[];

  static const double _scale = 100000;

  static OfflineMapData decode(Uint8List compressed) {
    final Uint8List bytes;
    try {
      bytes = Uint8List.fromList(gzip.decode(compressed));
    } catch (_) {
      throw OfflineMapException('offline map could not be decompressed');
    }
    final reader = _Reader(bytes);
    const magic = 'AVOMAP01';
    if (bytes.length < 16 ||
        ascii.decode(bytes.sublist(0, 8), allowInvalid: true) != magic) {
      throw OfflineMapException('offline map header mismatch');
    }
    reader.offset = 8;
    final version = reader.uint32();
    if (version != 1) {
      throw OfflineMapException(
          'offline map version $version is not supported');
    }
    final layerCount = reader.uint32();
    final layers = <int, List<MapFeature>>{};
    for (var l = 0; l < layerCount; l++) {
      final id = reader.uint8();
      final count = reader.uint32();
      final features = <MapFeature>[];
      for (var f = 0; f < count; f++) {
        final name = reader.string();
        final kind = reader.string();
        final minZoom = reader.float32();
        final rank = reader.int16();
        final minLon = reader.float32();
        final minLat = reader.float32();
        final maxLon = reader.float32();
        final maxLat = reader.float32();
        final labelLon = reader.float32();
        final labelLat = reader.float32();
        final ringCount = reader.varint();
        final rings = <MapRing>[];
        for (var r = 0; r < ringCount; r++) {
          final hole = reader.uint8() == 1;
          final points = reader.varint();
          if (points < 2) {
            throw OfflineMapException(
                'offline map has a ring with too few points');
          }
          final coordinates = Float64List(points * 2);
          var x = reader.int32();
          var y = reader.int32();
          coordinates[0] = x / _scale;
          coordinates[1] = y / _scale;
          for (var p = 1; p < points; p++) {
            x += reader.zigzag();
            y += reader.zigzag();
            coordinates[p * 2] = x / _scale;
            coordinates[p * 2 + 1] = y / _scale;
          }
          rings.add(MapRing(hole, coordinates));
        }
        features.add(MapFeature(
          name: name,
          kind: kind,
          minZoom: minZoom,
          rank: rank,
          minLon: minLon,
          minLat: minLat,
          maxLon: maxLon,
          maxLat: maxLat,
          labelLon: labelLon,
          labelLat: labelLat,
          rings: rings,
        ));
      }
      layers[id] = features;
    }
    if (reader.offset != bytes.length) {
      throw OfflineMapException('offline map has unexpected trailing data');
    }
    return OfflineMapData(layers);
  }

  /// Names the country, state, water, and geographic regions at a position.
  BelowGeography geographyAt(double lat, double lon) {
    MapFeature? country;
    for (final feature in layer(layerCountries)) {
      if (feature.containsPoint(lat, lon)) {
        country = feature;
        break;
      }
    }
    MapFeature? state;
    if (country != null) {
      for (final feature in layer(layerStates)) {
        if (feature.containsPoint(lat, lon)) {
          state = feature;
          break;
        }
      }
    }
    MapFeature? lake;
    for (final feature in layer(layerLakes)) {
      if (feature.name.isNotEmpty && feature.containsPoint(lat, lon)) {
        if (lake == null || feature.extent < lake.extent) {
          lake = feature;
        }
      }
    }
    final marine = <MapFeature>[];
    if (country == null) {
      for (final feature in layer(layerMarine)) {
        if (feature.name.isNotEmpty && feature.containsPoint(lat, lon)) {
          marine.add(feature);
        }
      }
      marine.sort((a, b) => a.extent.compareTo(b.extent));
    }
    final regions = <MapFeature>[];
    for (final feature in layer(layerRegions)) {
      if (feature.name.isEmpty || feature.kindName == 'Continent') {
        continue;
      }
      if (feature.containsPoint(lat, lon)) {
        regions.add(feature);
      }
    }
    regions.sort((a, b) => a.extent.compareTo(b.extent));
    MapFeature? continent;
    for (final feature in layer(layerRegions)) {
      if (feature.kindName == 'Continent' && feature.containsPoint(lat, lon)) {
        continent = feature;
        break;
      }
    }
    return BelowGeography(
      country: country?.name,
      state: state?.name.isNotEmpty == true ? state!.name : null,
      lake: lake?.name,
      marine: marine.map((f) => NamedArea(f.name, f.kindName)).toList(),
      regions: regions.map((f) => NamedArea(f.name, f.kindName)).toList(),
      continent: continent?.name,
      onLand: country != null || _onLand(lat, lon),
    );
  }

  bool _onLand(double lat, double lon) {
    for (final feature in layer(layerLand)) {
      if (feature.containsPoint(lat, lon)) {
        return true;
      }
    }
    return false;
  }
}

class NamedArea {
  const NamedArea(this.name, this.kind);

  final String name;
  final String kind;
}

class BelowGeography {
  const BelowGeography({
    this.country,
    this.state,
    this.lake,
    this.marine = const <NamedArea>[],
    this.regions = const <NamedArea>[],
    this.continent,
    this.onLand = false,
  });

  final String? country;
  final String? state;
  final String? lake;
  final List<NamedArea> marine;
  final List<NamedArea> regions;
  final String? continent;
  final bool onLand;

  /// A short description of where the position is, for the line under the headline.
  String get locationLine {
    if (country != null) {
      final stateName = state;
      if (stateName != null && stateName != country) {
        return '$stateName, $country';
      }
      return country!;
    }
    if (marine.isNotEmpty) {
      return marine.first.name;
    }
    if (continent != null) {
      return continent!;
    }
    return onLand ? 'Land' : 'Open water';
  }
}

/// Reads the GeoNames places bundled with the app.
///
/// Names can repeat, because different places in the world share names.
List<Place> parseWorldPlaces(String text) {
  final lines = const LineSplitter().convert(text);
  if (lines.isEmpty ||
      lines.first != 'name\tregion\tcountry\tlat\tlon\tpopulation\tcode') {
    throw OfflineMapException('world places header mismatch');
  }
  final places = <Place>[];
  for (var i = 1; i < lines.length; i++) {
    final line = lines[i];
    if (line.isEmpty) {
      continue;
    }
    final parts = line.split('\t');
    if (parts.length != 7) {
      throw OfflineMapException(
          'world places line ${i + 1}: expected 7 fields');
    }
    final lat = double.tryParse(parts[3]);
    final lon = double.tryParse(parts[4]);
    final population = int.tryParse(parts[5]);
    if (lat == null ||
        lon == null ||
        population == null ||
        !validCoord(lat, lon)) {
      throw OfflineMapException('world places line ${i + 1}: bad number');
    }
    if (parts[0].isEmpty || parts[2].isEmpty) {
      throw OfflineMapException('world places line ${i + 1}: empty field');
    }
    final where = parts[1] == parts[2] ? parts[2] : '${parts[1]}, ${parts[2]}';
    final summary = population > 0
        ? 'Populated place in $where. Population about ${_formatPopulation(population)} (GeoNames).'
        : 'Populated place in $where (GeoNames).';
    places.add(Place(
      name: parts[0],
      kind: 'city',
      region: parts[1].isEmpty ? parts[2] : parts[1],
      country: parts[2],
      latitude: lat,
      longitude: lon,
      radiusKm: 0,
      summary: summary,
    ));
  }
  if (places.isEmpty) {
    throw OfflineMapException('world places list is empty');
  }
  return places;
}

String _formatPopulation(int population) {
  final digits = population.toString();
  final out = StringBuffer();
  for (var i = 0; i < digits.length; i++) {
    if (i > 0 && (digits.length - i) % 3 == 0) {
      out.write(',');
    }
    out.write(digits[i]);
  }
  return out.toString();
}

/// Adds worldwide places to the places list, skipping a worldwide place when the
/// list already has a place with the same name within 25 km.
List<Place> mergePlaces(List<Place> base, List<Place> world) {
  final byName = <String, List<Place>>{};
  for (final place in base) {
    byName.putIfAbsent(place.name.toLowerCase(), () => <Place>[]).add(place);
  }
  final merged = List<Place>.of(base);
  for (final place in world) {
    final same = byName[place.name.toLowerCase()];
    if (same != null &&
        same.any((other) =>
            haversineKm(other.latitude, other.longitude, place.latitude,
                place.longitude) <=
            25)) {
      continue;
    }
    merged.add(place);
  }
  return merged;
}

Future<OfflineMapData> loadBundledOfflineMap() async {
  final data = await rootBundle.load(offlineMapAsset);
  return OfflineMapData.decode(
      data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes));
}

Future<List<Place>> loadBundledWorldPlaces() async {
  final data = await rootBundle.load(worldPlacesAsset);
  final bytes = data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
  return parseWorldPlaces(utf8.decode(gzip.decode(bytes)));
}
