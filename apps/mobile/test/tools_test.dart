import 'dart:async';
import 'dart:io';

import 'package:aeroverse/cabin_pressure_page.dart';
import 'package:aeroverse/cabin_session.dart';
import 'package:aeroverse/chat_ui.dart';
import 'package:aeroverse/checklist_page.dart';
import 'package:aeroverse/device_sensors.dart';
import 'package:aeroverse/local_file_store.dart';
import 'package:aeroverse/noise_page.dart';
import 'package:aeroverse/time_zones.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('daylight saving offsets follow regional rules', () {
    const london = Duration.zero;
    expect(zoneOffset(london, DstRule.europe, DateTime.utc(2026, 1, 15)), Duration.zero);
    expect(zoneOffset(london, DstRule.europe, DateTime.utc(2026, 7, 15)), const Duration(hours: 1));
    // 2026: Europe starts 29 March 01:00 UTC and ends 25 October 01:00 UTC.
    expect(zoneOffset(london, DstRule.europe, DateTime.utc(2026, 3, 29, 0, 59)), Duration.zero);
    expect(zoneOffset(london, DstRule.europe, DateTime.utc(2026, 3, 29, 1)), const Duration(hours: 1));
    expect(zoneOffset(london, DstRule.europe, DateTime.utc(2026, 10, 25, 1)), Duration.zero);

    const newYork = Duration(hours: -5);
    expect(zoneOffset(newYork, DstRule.unitedStates, DateTime.utc(2026, 1, 15)), newYork);
    expect(zoneOffset(newYork, DstRule.unitedStates, DateTime.utc(2026, 7, 15)), const Duration(hours: -4));
    // 2026: United States starts 8 March at 07:00 UTC and ends 1 November at 06:00 UTC.
    expect(zoneOffset(newYork, DstRule.unitedStates, DateTime.utc(2026, 3, 8, 6, 59)), newYork);
    expect(zoneOffset(newYork, DstRule.unitedStates, DateTime.utc(2026, 3, 8, 7)), const Duration(hours: -4));
    expect(zoneOffset(newYork, DstRule.unitedStates, DateTime.utc(2026, 11, 1, 6)), newYork);

    const sydney = Duration(hours: 10);
    expect(zoneOffset(sydney, DstRule.sydney, DateTime.utc(2026, 12, 21)), const Duration(hours: 11));
    expect(zoneOffset(sydney, DstRule.sydney, DateTime.utc(2026, 6, 21)), sydney);

    const auckland = Duration(hours: 12);
    expect(zoneOffset(auckland, DstRule.auckland, DateTime.utc(2026, 12, 21)), const Duration(hours: 13));
    expect(zoneOffset(auckland, DstRule.auckland, DateTime.utc(2026, 6, 21)), auckland);

    const india = Duration(hours: 5, minutes: 30);
    expect(zoneOffset(india, DstRule.none, DateTime.utc(2026, 7, 1)), india);
    expect(offsetLabel(india), 'UTC+5:30');
    expect(offsetLabel(newYork), 'UTC-5');
  });

  test('pressure altitude follows the standard atmosphere', () {
    expect(pressureAltitudeFeet(1013.25), closeTo(0, 0.01));
    expect(pressureAltitudeFeet(812), closeTo(6000, 60));
    expect(pressureAltitudeFeet(226.32), closeTo(36089, 100));
    expect(() => pressureAltitudeFeet(0), throwsArgumentError);
  });

  test('sensor events reject malformed readings', () {
    expect(parseMicrophoneLevel(<String, Object>{'dbfs': -32.5, 'time': 1000})!.dbfs, -32.5);
    expect(parseMicrophoneLevel(<String, Object>{'dbfs': 'x', 'time': 1000}), isNull);
    expect(parsePressure(<String, Object>{'hpa': 812.4, 'time': 1000})!.hpa, 812.4);
    expect(parsePressure(<String, Object>{'hpa': 0, 'time': 1000}), isNull);
    expect(parsePressure('bad'), isNull);
  });

  test('encrypted local file hides content and rejects tampering', () {
    final dir = Directory.systemTemp.createTempSync('aeroverse-local');
    final store = LocalFileStore(dir: dir);
    expect(store.read('checklist.avs', 'checklist'), isNull);
    store.write('checklist.avs', 'checklist', <String, Object>{
      'checked': <String>['Documents:Passport'],
    });
    final bytes = File('${dir.path}${Platform.pathSeparator}checklist.avs').readAsBytesSync();
    expect(String.fromCharCodes(bytes), isNot(contains('Passport')));
    expect((store.read('checklist.avs', 'checklist') as Map)['checked'], <String>['Documents:Passport']);
    expect(() => store.read('checklist.avs', 'other'), throwsA(anything));
    bytes[bytes.length - 1] ^= 1;
    File('${dir.path}${Platform.pathSeparator}checklist.avs').writeAsBytesSync(bytes);
    expect(() => store.read('checklist.avs', 'checklist'), throwsA(anything));
    dir.deleteSync(recursive: true);
  });

  testWidgets('noise page shows microphone readings and stops on error', (tester) async {
    final controller = StreamController<MicrophoneLevel>();
    await tester.pumpWidget(
      MaterialApp(
        home: NoisePage(permission: () async => true, levels: () => controller.stream),
      ),
    );
    expect(find.text('-- dBFS'), findsOneWidget);
    expect(find.textContaining('Simulated'), findsNothing);
    await tester.tap(find.text('Start measuring'));
    await tester.pump();
    expect(controller.hasListener, isTrue);
    controller.add(MicrophoneLevel(-32.4, DateTime.utc(2026, 12, 21)));
    await tester.pump();
    await tester.pump();
    expect(find.text('-32.4 dBFS'), findsWidgets);
    expect(find.text('Moderate'), findsOneWidget);
    controller.addError(MicrophoneError('unavailable'));
    await tester.pump();
    await tester.pump();
    expect(find.text('The microphone is not available. No level is shown.'), findsOneWidget);
    expect(find.text('Start measuring'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('noise page reports denied microphone permission', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: NoisePage(permission: () async => false, levels: () => const Stream<MicrophoneLevel>.empty()),
      ),
    );
    await tester.tap(find.text('Start measuring'));
    await tester.pump();
    await tester.pump();
    expect(find.text('Microphone permission was not granted. No level is shown.'), findsOneWidget);
  });

  testWidgets('cabin pressure page shows barometer readings', (tester) async {
    final controller = StreamController<PressureReading>();
    await tester.pumpWidget(MaterialApp(home: CabinPressurePage(readings: () => controller.stream)));
    expect(find.text('-- hPa'), findsOneWidget);
    expect(find.textContaining('Simulated'), findsNothing);
    await tester.tap(find.text('Start reading'));
    await tester.pump();
    controller.add(PressureReading(812.0, DateTime.utc(2026, 12, 21)));
    await tester.pump();
    await tester.pump();
    expect(find.text('812.0 hPa'), findsWidgets);
    expect(find.textContaining('Pressure altitude about'), findsOneWidget);
    await tester.tap(find.text('Stop'));
    await tester.pump();
    expect(controller.hasListener, isFalse);
    expect(find.text('Reading stopped.'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('cabin pressure page reports a missing sensor', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: CabinPressurePage(readings: () => Stream<PressureReading>.error(PressureError('no_sensor'))),
      ),
    );
    await tester.tap(find.text('Start reading'));
    await tester.pump();
    await tester.pump();
    expect(find.text('This phone has no pressure sensor. No pressure is shown.'), findsOneWidget);
  });

  testWidgets('checklist keeps checked and custom items after reopening', (tester) async {
    final dir = Directory.systemTemp.createTempSync('aeroverse-checklist');
    final store = LocalFileStore(dir: dir);
    await tester.pumpWidget(MaterialApp(home: ChecklistPage(store: store)));
    await tester.tap(find.text('Passport'));
    await tester.pump();
    await tester.scrollUntilVisible(find.byType(TextField), 300, scrollable: find.byType(Scrollable).last);
    await tester.enterText(find.byType(TextField), 'Neck wallet');
    await tester.tap(find.text('Add'));
    await tester.pump();
    final saved = store.read('checklist.avs', 'checklist') as Map;
    expect(saved['checked'], contains('Documents:Passport'));
    expect(saved['custom'], contains('Neck wallet'));
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(MaterialApp(home: ChecklistPage(store: store)));
    final passport = tester.widget<CheckboxListTile>(
      find.ancestor(of: find.text('Passport'), matching: find.byType(CheckboxListTile)),
    );
    expect(passport.value, isTrue);
    final list = find.descendant(of: find.byType(ListView), matching: find.byType(Scrollable)).first;
    await tester.scrollUntilVisible(find.text('Neck wallet'), 300, scrollable: list);
    expect(find.text('Neck wallet'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('Checklist restored from this device.'), 300, scrollable: list);
    expect(find.text('Checklist restored from this device.'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    dir.deleteSync(recursive: true);
  });

  testWidgets('chat home keeps the title and reaches every tool through More', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final session = CabinSession();
    await tester.pumpWidget(
      MaterialApp(
        home: ChatHomePage(session: session, cabinBuilder: (_) => const Scaffold(body: Text('Cabin'))),
      ),
    );
    expect(tester.takeException(), isNull);
    expect(find.text('AeroVerse'), findsOneWidget);
    expect(find.text('No chats yet.'), findsOneWidget);
    await tester.tap(find.text('More'));
    await tester.pumpAndSettle();
    expect(find.text('What\'s below'), findsOneWidget);
    expect(find.text('Cabin controls'), findsOneWidget);
    for (final item in <String>[
      'Flight tracker',
      'Weather',
      'Travel tools',
      'Packing checklist',
      'Emergency info',
      'Airport info',
      'Unit converter',
      'Seat comfort',
      'Meeting planner',
      'Noise level',
      'Phrasebook',
      'Jet lag calculator',
      'Cabin pressure',
    ]) {
      await tester.scrollUntilVisible(find.text(item), 100, scrollable: find.byType(Scrollable).last);
      expect(find.text(item), findsOneWidget);
    }
  });
}
