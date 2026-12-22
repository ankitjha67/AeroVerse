import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:aeroverse/below_page.dart';
import 'package:aeroverse/below_tracker.dart';
import 'package:aeroverse/cabin_session.dart';
import 'package:aeroverse/flight_context.dart';
import 'package:aeroverse/offline_map_layer.dart';
import 'package:aeroverse/location_stream.dart';
import 'package:aeroverse/places.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

final String bundled = File('assets/places_v1.csv').readAsStringSync();

LiveLocationEvent fixAt(double lat, double lon, DateTime time,
    {double accuracy = 10,
    double? speedMps,
    double? bearing,
    double? altitude}) {
  return LiveLocationEvent.fix(
    LiveFix(
      latitude: lat,
      longitude: lon,
      accuracyM: accuracy,
      timestamp: time,
      provider: 'gps',
      speedMps: speedMps,
      bearingDeg: bearing,
      altitudeM: altitude,
    ),
  );
}

class FakeLocation {
  final StreamController<LiveLocationEvent> controller =
      StreamController<LiveLocationEvent>.broadcast();
  int listens = 0;

  Stream<LiveLocationEvent> watch() {
    listens++;
    return controller.stream;
  }
}

BelowTracker trackerWith(FakeLocation fake, {bool granted = true}) {
  final tracker =
      BelowTracker(watcher: fake.watch, permission: () async => granted);
  tracker.usePlaces(parsePlaces(bundled), 'Built-in places list.');
  return tracker;
}

void main() {
  test('bundled places list parses and rejects malformed rows', () {
    final places = parsePlaces(bundled);
    expect(places.length, greaterThanOrEqualTo(150));
    expect(places.where((p) => p.country == 'India').length,
        greaterThanOrEqualTo(100));
    expect(() => parsePlaces('bad|header'), throwsA(isA<PlacesException>()));
    expect(() => parsePlaces('$placesHeader\nA|city|R|C|95|10|0|S'),
        throwsA(isA<PlacesException>()));
    expect(() => parsePlaces('$placesHeader\nA|volcano|R|C|10|10|0|S'),
        throwsA(isA<PlacesException>()));
    expect(() => parsePlaces('$placesHeader\nA|area|R|C|10|10|0|S'),
        throwsA(isA<PlacesException>()));
    expect(
      () => parsePlaces(
          '$placesHeader\nA|city|R|C|10|10|0|S\nA|city|R|C|11|11|0|S'),
      throwsA(isA<PlacesException>()),
    );
  });

  test('describeBelow reports nearby places, areas, water, and heading cone',
      () {
    final places = parsePlaces(bundled);
    final agra = describeBelow(27.17, 78.03, places);
    expect(agra.nearby.map((m) => m.place.name),
        containsAll(<String>['Agra', 'Taj Mahal']));
    final thar = describeBelow(27.2, 71.2, places);
    expect(thar.areas.map((a) => a.place.name), contains('Thar Desert'));
    expect(thar.nearest!.place.name, 'Jaisalmer');
    final bay = describeBelow(15.0, 88.0, places);
    expect(bay.areas.single.place.name, 'Bay of Bengal (central)');
    expect(bay.nearby, isEmpty);
    final toward = describeBelow(28.0, 77.6, places, headingDeg: 140);
    expect(toward.ahead.map((m) => m.place.name), contains('Agra'));
    final away = describeBelow(28.0, 77.6, places, headingDeg: 320);
    expect(away.ahead.map((m) => m.place.name), isNot(contains('Agra')));
    expect(compassPoint(0), 'N');
    expect(compassPoint(95), 'E');
    expect(compassPoint(350), 'N');
  });

  test('following labels fresh fixes observed and aging fixes estimated',
      () async {
    final fake = FakeLocation();
    final tracker = trackerWith(fake);
    final t0 = DateTime.utc(2026, 12, 15, 6, 0, 0);
    await tracker.start(crewPermission: true);
    expect(tracker.following, isTrue);
    expect(fake.listens, 1);
    tracker.handle(
        fixAt(27.17, 78.03, t0, altitude: 10600, speedMps: 230, bearing: 140));
    final fresh = tracker.view(t0.add(const Duration(seconds: 10)));
    expect(fresh.source, 'observed');
    expect(fresh.sourceLabel,
        startsWith('Observed device fix from gps, 10 s old'));
    expect(fresh.headline, startsWith('Over '));
    expect(fresh.regionLine, 'Uttar Pradesh, India');
    expect(fresh.altitudeM, 10600);
    expect(fresh.speedKmh!.round(), 828);
    final aging = tracker.view(t0.add(const Duration(seconds: 60)));
    expect(aging.source, 'estimated');
    expect(aging.sourceLabel, contains('This is not a current fix.'));
    final stale = tracker.view(t0.add(const Duration(seconds: 200)));
    expect(stale.source, 'unknown');
    expect(stale.report, isNull);
  });

  test('tracker rejects coarse fixes and impossible jumps and derives motion',
      () async {
    final fake = FakeLocation();
    final tracker = trackerWith(fake);
    final t0 = DateTime.utc(2026, 12, 15, 6, 0, 0);
    await tracker.start(crewPermission: true);
    tracker.handle(fixAt(28.0, 77.6, t0, accuracy: 60000));
    expect(tracker.lastFix, isNull);
    expect(tracker.status, 'Fix ignored. Accuracy was worse than 50 km.');
    tracker.handle(fixAt(28.0, 77.6, t0));
    tracker.handle(fixAt(19.0, 72.8, t0.add(const Duration(seconds: 10))));
    expect(tracker.lastFix!.latitude, 28.0);
    expect(tracker.status,
        'Fix ignored. It implied a jump faster than 1200 km/h.');
    tracker.handle(fixAt(27.97, 77.63, t0.add(const Duration(seconds: 20))));
    final view = tracker.view(t0.add(const Duration(seconds: 25)));
    expect(view.speedKmh, isNotNull);
    expect(view.speedKmh!, inInclusiveRange(600, 900));
    expect(compassPoint(view.headingDeg!), 'SE');
    expect(view.ahead.map((a) => a.place.place.name), contains('Agra'));
    expect(view.ahead.firstWhere((a) => a.place.place.name == 'Agra').minutes,
        isNotNull);
  });

  test('crew stop, missing permission, and provider errors stop following',
      () async {
    final fake = FakeLocation();
    final refused = trackerWith(fake);
    await refused.start(crewPermission: false);
    expect(refused.following, isFalse);
    expect(refused.status,
        startsWith('Crew stop is active. Location following is paused.'));
    expect(fake.listens, 0);

    final denied = trackerWith(fake, granted: false);
    await denied.start(crewPermission: true);
    expect(denied.following, isFalse);
    expect(denied.status, startsWith('Location permission was not granted.'));

    final off = trackerWith(fake);
    await off.start(crewPermission: true);
    off.handle(LiveLocationEvent.error('no_provider'));
    expect(off.following, isFalse);
    expect(off.status, contains('AeroVerse does not turn it on.'));

    final tracker =
        BelowTracker(watcher: fake.watch, permission: () async => true);
    final session = CabinSession(below: tracker);
    session.policy.crewPermission = true;
    await tracker.start(crewPermission: true);
    expect(fake.controller.hasListener, isTrue);
    session.crewStop();
    expect(tracker.following, isFalse);
    expect(tracker.status, 'Crew stop. Location following stopped.');
    expect(fake.controller.hasListener, isFalse);
  });

  test(
      'suspend and resume follow app lifecycle without restarting after crew stop',
      () async {
    final fake = FakeLocation();
    final tracker = trackerWith(fake);
    await tracker.start(crewPermission: true);
    tracker.suspend();
    expect(fake.controller.hasListener, isFalse);
    expect(tracker.following, isTrue);
    tracker.resume(crewPermission: true);
    expect(fake.controller.hasListener, isTrue);
    expect(fake.listens, 2);
    tracker.suspend();
    tracker.resume(crewPermission: false);
    expect(tracker.following, isFalse);
    expect(fake.controller.hasListener, isFalse);
  });

  test('flight plan estimate moves along the route and is labeled estimated',
      () {
    final fake = FakeLocation();
    final tracker = trackerWith(fake);
    final nowLocal = DateTime(2026, 12, 15, 9, 0);
    expect(tracker.setPlan('XXX', 'BOM', '08:00', '120', nowLocal),
        'Use known airport codes such as DEL and BOM.');
    expect(tracker.setPlan('DEL', 'DEL', '08:00', '120', nowLocal),
        'Origin and destination must differ.');
    expect(tracker.setPlan('DEL', 'BOM', '8 am', '120', nowLocal),
        'Enter takeoff time as HH:MM on this phone clock.');
    expect(tracker.setPlan('DEL', 'BOM', '08:00', '5', nowLocal),
        'Enter planned flight time between 10 and 1200 minutes.');
    expect(tracker.setPlan('del', 'bom', '08:00', '120', nowLocal),
        'Flight plan set: DEL to BOM, 120 minutes.');
    final mid = tracker.view(nowLocal.toUtc());
    expect(mid.source, 'estimated');
    expect(mid.sourceLabel, contains('50% of planned flight time.'));
    expect(mid.sourceLabel, endsWith('This is not an observed fix.'));
    expect(mid.latitude!, inInclusiveRange(19.0, 28.6));
    expect(mid.speedKmh, isNotNull);
    expect(compassPoint(mid.headingDeg!), anyOf('S', 'SW'));
    final early = tracker.view(DateTime(2026, 12, 15, 7, 0).toUtc());
    expect(early.sourceLabel, contains('Before planned takeoff.'));
    expect(early.speedKmh, isNull);
    final late = tracker.view(DateTime(2026, 12, 15, 11, 0).toUtc());
    expect(late.sourceLabel, contains('Past planned arrival.'));
  });

  test('a fresh device fix wins over the flight plan estimate', () async {
    final fake = FakeLocation();
    final tracker = trackerWith(fake);
    final nowLocal = DateTime(2026, 12, 15, 9, 0);
    tracker.setPlan('DEL', 'BOM', '08:00', '120', nowLocal);
    await tracker.start(crewPermission: true);
    tracker.handle(fixAt(26.9, 75.8, nowLocal.toUtc()));
    final view = tracker.view(nowLocal.toUtc().add(const Duration(seconds: 5)));
    expect(view.source, 'observed');
    expect(view.report!.nearest!.place.name, 'Jaipur');
    final later =
        tracker.view(nowLocal.toUtc().add(const Duration(seconds: 300)));
    expect(later.sourceLabel, startsWith('Schedule estimate for DEL to BOM.'));
  });

  test('flight plan persists encrypted and a tampered file is rejected', () {
    final dir = Directory.systemTemp.createTempSync('aeroverse-plan');
    final session = CabinSession(storeDir: dir);
    session.setFlightPlan('DEL', 'BOM', '08:00', '120',
        nowLocal: DateTime(2026, 12, 15, 9, 0));
    final file = File('${dir.path}${Platform.pathSeparator}flightplan.avs');
    expect(file.existsSync(), isTrue);
    expect(utf8.decode(file.readAsBytesSync(), allowMalformed: true),
        isNot(contains('DEL')));
    final restored = CabinSession(storeDir: dir)..restore();
    expect(restored.below.plan!.origin, 'DEL');
    expect(restored.flightPlanStatus,
        'Flight plan restored: DEL to BOM, 120 minutes.');
    final bytes = file.readAsBytesSync();
    bytes[bytes.length - 1] ^= 0x01;
    file.writeAsBytesSync(bytes);
    final tampered = CabinSession(storeDir: dir)..restore();
    expect(tampered.below.plan, isNull);
    expect(
        tampered.flightPlanStatus, 'Stored flight plan could not be opened.');
    restored.clearFlightPlan();
    expect(file.existsSync(), isFalse);
    dir.deleteSync(recursive: true);
  });

  test('pack places list overrides the built-in list and a bad one is rejected',
      () {
    final session = CabinSession();
    session.loadPlaces(bundled);
    expect(session.below.placesSource, startsWith('Built-in places list,'));
    session.installedPackId = 'places';
    session.installedPackVersion = '2';
    session.installedAssets['places.csv'] = Uint8List.fromList(utf8.encode(
        '$placesHeader\nTestville|city|Region|Country|10|10|0|A real test row.\n'));
    session.loadPlaces(bundled);
    expect(session.below.places.single.name, 'Testville');
    expect(session.below.placesSource,
        'Places list from pack places 2, 1 places.');
    session.installedAssets['places.csv'] =
        Uint8List.fromList(utf8.encode('broken'));
    session.loadPlaces(bundled);
    expect(
        session.below.placesSource, startsWith('Pack places list rejected.'));
    expect(session.below.places.length, greaterThan(100));
  });

  testWidgets('What\'s below page follows live fixes and stops when closed',
      (tester) async {
    final fake = FakeLocation();
    final tracker =
        BelowTracker(watcher: fake.watch, permission: () async => true);
    final session = CabinSession(below: tracker);
    final now = DateTime.utc(2026, 12, 15, 6, 0, 0);
    await tester.pumpWidget(
      MaterialApp(
        home: BelowPage(
            session: session,
            loadBundled: () async => bundled,
            clock: () => now),
      ),
    );
    await tester.pump();
    expect(find.text('Position unknown'), findsOneWidget);
    await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 1500)));
    await tester.pump();
    await tester.scrollUntilVisible(
        find.textContaining('Built-in places list.'), 100,
        scrollable: find.byType(Scrollable).first);
    expect(find.textContaining('Built-in places list.'), findsOneWidget);
    expect(find.textContaining('With worldwide places from GeoNames:'),
        findsOneWidget);
    expect(
        find.textContaining('Offline map from Natural Earth.'), findsOneWidget);
    await tester.drag(find.byType(ListView).first, const Offset(0, 3000));
    await tester.pump();
    await tester.tap(find.text('Follow position'));
    await tester.pump();
    expect(find.text('Stop following'), findsOneWidget);
    fake.controller.add(fixAt(
        26.91, 75.80, now.subtract(const Duration(seconds: 3)),
        altitude: 11000));
    await tester.pump();
    expect(find.text('Over Jaipur'), findsOneWidget);
    expect(find.text('Rajasthan, India'), findsOneWidget);
    expect(find.textContaining('Observed device fix from gps, 3 s old'),
        findsOneWidget);
    await tester.scrollUntilVisible(
        find.textContaining('11000 m (36089 ft)'), 200,
        scrollable: find.byType(Scrollable).first);
    expect(find.textContaining('11000 m (36089 ft)'), findsOneWidget);
    expect(find.text('Where you are', skipOffstage: false), findsOneWidget);
    expect(find.text('Country', skipOffstage: false), findsOneWidget);
    await tester.drag(find.byType(ListView).first, const Offset(0, 3000));
    await tester.pump();
    expect(find.text('Over Jaipur'), findsOneWidget);
    fake.controller
        .add(fixAt(27.17, 78.03, now.subtract(const Duration(seconds: 1))));
    await tester.pump();
    expect(find.text('Over Jaipur'), findsOneWidget);
    await tester.scrollUntilVisible(
        find.textContaining('Fix ignored. It implied a jump'), 100,
        scrollable: find.byType(Scrollable).first);
    expect(
        find.textContaining('Fix ignored. It implied a jump'), findsOneWidget);
    fake.controller.add(fixAt(26.915, 75.805, now));
    await tester.pump();
    await tester.pump();
    await tester.drag(find.byType(ListView).first, const Offset(0, 3000));
    await tester.pump();
    expect(find.text('Over Jaipur'), findsOneWidget);
    expect(find.textContaining('Observed device fix from gps, 0 s old'),
        findsOneWidget);
    await tester.scrollUntilVisible(find.textContaining('Ground speed'), 200,
        scrollable: find.byType(Scrollable).first);
    expect(find.textContaining('Ground speed'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    expect(fake.controller.hasListener, isFalse);
    expect(tracker.following, isFalse);
  });

  test('Follow position records the flight path from accepted device fixes',
      () async {
    final fake = FakeLocation();
    final tracker = trackerWith(fake);
    final start = DateTime.utc(2026, 12, 22, 8);

    tracker.handle(fixAt(28.5562, 77.1000, start));
    expect(tracker.flightPath, isEmpty,
        reason: 'fixes are recorded only while following');

    await tracker.start(crewPermission: true);
    fake.controller
        .add(fixAt(28.5562, 77.1000, start.add(const Duration(seconds: 10))));
    fake.controller
        .add(fixAt(28.4000, 77.0000, start.add(const Duration(seconds: 130))));
    fake.controller
        .add(fixAt(28.2000, 76.9000, start.add(const Duration(seconds: 250))));
    await Future<void>.delayed(Duration.zero);
    expect(tracker.flightPath.length, 3);
    expect(tracker.flightPath.first.latitude, 28.5562);
    final expected = haversineKm(28.5562, 77.1000, 28.4000, 77.0000) +
        haversineKm(28.4000, 77.0000, 28.2000, 76.9000);
    expect(tracker.flightPathDistanceKm, closeTo(expected, 0.001));

    fake.controller
        .add(fixAt(10.0, 10.0, start.add(const Duration(seconds: 251))));
    await Future<void>.delayed(Duration.zero);
    expect(tracker.flightPath.length, 3,
        reason: 'an implausible jump is not added to the path');

    fake.controller
        .add(fixAt(27.0000, 75.0000, start.add(const Duration(minutes: 20))));
    await Future<void>.delayed(Duration.zero);
    expect(tracker.flightPath.length, 4);
    expect(tracker.flightPath.last.startsSegment, isTrue);
    expect(tracker.flightPathDistanceKm, closeTo(expected, 0.001),
        reason: 'distance across a gap in updates is not counted');

    tracker.stop('Stopped following.');
    tracker.handle(fixAt(26.9, 74.9, start.add(const Duration(minutes: 21))));
    expect(tracker.flightPath.length, 4);

    await tracker.start(crewPermission: true);
    fake.controller
        .add(fixAt(26.8, 74.8, start.add(const Duration(minutes: 22))));
    await Future<void>.delayed(Duration.zero);
    expect(tracker.flightPath.length, 5);
    expect(tracker.flightPath.last.startsSegment, isTrue);

    tracker.clearFlightPath();
    expect(tracker.flightPath, isEmpty);
    expect(tracker.flightPathDistanceKm, 0);
    tracker.stop('Stopped following.');
    await fake.controller.close();
  });

  testWidgets(
      'What\'s below shows the recorded flight path and clears it after confirmation',
      (tester) async {
    final fake = FakeLocation();
    final tracker = trackerWith(fake);
    final session = CabinSession(below: tracker);
    final now = DateTime.utc(2026, 12, 22, 8);
    await tester.pumpWidget(MaterialApp(
      home: BelowPage(
        session: session,
        loadBundled: () async => bundled,
        loadWorldPlaces: () async => const <Place>[],
        clock: () => now,
      ),
    ));
    await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 1500)));
    await tester.pump();
    expect(find.text('Flight path'), findsOneWidget);
    expect(find.textContaining('Tap Follow position to record the flight path'),
        findsOneWidget);

    await tester.tap(find.text('Follow position'));
    await tester.pump();
    fake.controller.add(
        fixAt(28.5562, 77.1000, now.subtract(const Duration(seconds: 90))));
    fake.controller
        .add(fixAt(28.4500, 77.0000, now.subtract(const Duration(seconds: 5))));
    await tester.pump();
    await tester.scrollUntilVisible(
        find.textContaining('2 positions recorded'), 100,
        scrollable: find.byType(Scrollable).first);
    expect(find.textContaining('2 positions recorded'), findsOneWidget);
    expect(find.textContaining('Distance along the recorded path:'),
        findsOneWidget);
    final layer =
        tester.widget<OfflinePlacesLayer>(find.byType(OfflinePlacesLayer));
    expect(layer.flightPath.length, 2);

    await tester.scrollUntilVisible(find.text('Clear flight path'), 100,
        scrollable: find
            .descendant(
                of: find.byType(ListView), matching: find.byType(Scrollable))
            .first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Clear flight path'));
    await tester.pumpAndSettle();
    expect(find.text('Clear flight path?'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(tracker.flightPath.length, 2);

    await tester.scrollUntilVisible(find.text('Clear flight path'), 100,
        scrollable: find
            .descendant(
                of: find.byType(ListView), matching: find.byType(Scrollable))
            .first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Clear flight path'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(TextButton, 'Clear'));
    await tester.pumpAndSettle();
    expect(tracker.flightPath, isEmpty);
    expect(find.textContaining('2 positions recorded'), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });
}
