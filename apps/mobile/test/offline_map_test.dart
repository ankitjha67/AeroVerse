import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:aeroverse/below_tracker.dart';
import 'package:aeroverse/location_stream.dart';
import 'package:aeroverse/offline_map_data.dart';
import 'package:aeroverse/places.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final mapBytes = File(offlineMapAsset).readAsBytesSync();
  final map = OfflineMapData.decode(mapBytes);
  final world = parseWorldPlaces(
      utf8.decode(gzip.decode(File(worldPlacesAsset).readAsBytesSync())));
  final bundled = parsePlaces(File('assets/places_v1.csv').readAsStringSync());

  test('offline map contains world layers from Natural Earth', () {
    expect(map.layer(layerLand).length, greaterThan(1000));
    expect(map.layer(layerCountries).length, greaterThan(200));
    expect(map.layer(layerStates).length, greaterThan(4000));
    expect(map.layer(layerLakes), isNotEmpty);
    expect(map.layer(layerRivers), isNotEmpty);
    expect(
        map.layer(layerMarine).map((f) => f.name), contains('Bay of Bengal'));
    expect(map.layer(layerRegions).map((f) => f.name), contains('Asia'));
  });

  test('offline map rejects damaged data', () {
    expect(
        () =>
            OfflineMapData.decode(Uint8List.fromList(utf8.encode('not gzip'))),
        throwsA(isA<OfflineMapException>()));
    final raw = gzip.decode(mapBytes);
    final damaged = gzip.encode(raw.sublist(0, raw.length - 10));
    expect(() => OfflineMapData.decode(Uint8List.fromList(damaged)),
        throwsA(isA<OfflineMapException>()));
  });

  test('geography names the country and state below a position', () {
    final jaipur = map.geographyAt(26.91, 75.80);
    expect(jaipur.country, 'India');
    expect(jaipur.state, 'Rajasthan');
    expect(jaipur.locationLine, 'Rajasthan, India');

    final paris = map.geographyAt(48.8566, 2.3522);
    expect(paris.country, 'France');

    final sydney = map.geographyAt(-33.87, 151.21);
    expect(sydney.country, 'Australia');
    expect(sydney.state, 'New South Wales');
  });

  test('geography names the sea below a position over water', () {
    final bay = map.geographyAt(15.0, 88.0);
    expect(bay.country, isNull);
    expect(bay.onLand, isFalse);
    expect(bay.marine.map((area) => area.name), contains('Bay of Bengal'));

    final pacific = map.geographyAt(0.0, -140.0);
    expect(pacific.country, isNull);
    expect(pacific.marine, isNotEmpty);
  });

  test('worldwide places cover countries outside India', () {
    expect(world.length, greaterThan(50000));
    final countries = world.map((p) => p.country).toSet();
    expect(countries.length, greaterThan(200));
    expect(world.map((p) => p.name),
        containsAll(<String>['Tokyo', 'New York City', 'Sydney', 'Paris']));
  });

  test('merged places keep curated places and add worldwide places once', () {
    final merged = mergePlaces(bundled, world);
    expect(merged.length, greaterThan(world.length));
    expect(merged.where((p) => p.name == 'Gurugram').length, 1);
    expect(merged.map((p) => p.name), contains('Taj Mahal'));
    final gurugram = describeBelow(28.479, 76.9755, merged);
    expect(gurugram.nearby.map((m) => m.place.name), contains('Gurugram'));
    final tokyo = describeBelow(35.6895, 139.6917, merged);
    expect(tokyo.nearest, isNotNull);
    expect(tokyo.nearest!.place.country, 'Japan');
    expect(tokyo.nearest!.distanceKm, lessThan(15));
  });

  test('headline over the sea names the sea from the offline map', () {
    final tracker = BelowTracker(
        watcher: () => const Stream<LiveLocationEvent>.empty(),
        permission: () async => true);
    tracker.usePlaces(mergePlaces(bundled, world), 'test');
    tracker.useOfflineMap(map);
    final now = DateTime.utc(2026, 12, 22, 8);
    tracker.handle(LiveLocationEvent.fix(LiveFix(
      latitude: 15.0,
      longitude: 88.0,
      accuracyM: 20,
      timestamp: now,
      provider: 'gps',
    )));
    final view = tracker.view(now);
    expect(view.geography, isNotNull);
    expect(
        view.headline,
        anyOf('Over the Bay of Bengal', 'Over Bay of Bengal (central)',
            'Over the Bay of Bengal (central)'));
  });

  test('attribution file names both data sources and their licenses', () {
    final text = File('assets/offline_map/ATTRIBUTION.txt').readAsStringSync();
    expect(text, contains('Natural Earth'));
    expect(text, contains('public domain'));
    expect(text, contains('GeoNames'));
    expect(text, contains('CC BY 4.0'));
  });
}
