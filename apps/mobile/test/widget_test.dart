import 'dart:io';
import 'dart:typed_data';

import 'package:aeroverse/flight_tracker.dart';
import 'package:aeroverse/nearby_room.dart';
import 'package:aeroverse/weather_service.dart';
import 'package:aeroverse/location_fix.dart';
import 'package:aeroverse/flight_context.dart';
import 'package:aeroverse/offline_pack.dart';
import 'package:aeroverse/sha256.dart';
import 'dart:convert';
import 'package:aeroverse/aead.dart';
import 'package:aeroverse/cabin_session.dart';
import 'package:aeroverse/chat_store.dart';
import 'package:aeroverse/main.dart';
import 'package:aeroverse/radio_policy.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Future<void> openCabin(WidgetTester tester) async {
  await tester.tap(find.text('Cabin controls'));
  await tester.pumpAndSettle();
}

Future<void> openSettingsFromCabin(WidgetTester tester) async {
  await tester.ensureVisible(find.widgetWithText(TextButton, 'Settings'));
  await tester.tap(find.widgetWithText(TextButton, 'Settings'));
  await tester.pumpAndSettle();
}

Future<void> returnToCabin(WidgetTester tester) async {
  await tester.pageBack();
  await tester.pumpAndSettle();
}

void useTallSurface(WidgetTester tester) {
  tester.view.physicalSize = const Size(1080, 4200);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

void main() {
  test('rfc8439 vector matches', () {
    final key = Uint8List.fromList(List<int>.generate(32, (i) => 0x80 + i));
    final nonce = Uint8List.fromList(<int>[0x07, 0, 0, 0, 0x40, 0x41, 0x42, 0x43, 0x44, 0x45, 0x46, 0x47]);
    final aad = Uint8List.fromList(<int>[0x50, 0x51, 0x52, 0x53, 0xc0, 0xc1, 0xc2, 0xc3, 0xc4, 0xc5, 0xc6, 0xc7]);
    final pt = Uint8List.fromList(
      "Ladies and Gentlemen of the class of '99: If I could offer you only one tip for the future, sunscreen would be it."
          .codeUnits,
    );
    final sealed = seal(key, nonce, aad, pt);
    final hex = sealed.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
    expect(
      hex,
      'd31a8d34648e60db7b86afbc53ef7ec2a4aded51296e08fea9e2b5a736ee62d63dbea45e8ca9671282fafb69da92728b1a71de0a9e060b2905d6a5b67ecd3b3692ddbd7f2d778b8c9803aee328091b58fab324e4fad675945585808b4831d7bc3ff4def08e4b7a9de576d26586cec64b61161ae10b594f09e26a7e902ecbd0600691',
    );
    expect(open(key, nonce, aad, sealed), pt);
  });

  test('india policy fails closed without confirmation', () {
    final policy = RadioPolicy();
    expect(policy.region, Region.india);
    expect(policy.allows(Transport.bleGatt), isFalse);
    policy.userConfirmedCarrierPermit = true;
    policy.osRadioEnabled = true;
    expect(policy.allows(Transport.bleGatt), isTrue);
    expect(policy.allows(Transport.nearbyConnections), isFalse);
    expect(policy.discoveryAllowed(ageYears: null, stranger: true), isFalse);
    expect(policy.discoveryAllowed(ageYears: 12, stranger: true), isFalse);
  });

  test('encrypted draft file hides plaintext and rejects a wrong key', () {
    final dir = Directory.systemTemp.createTempSync('aeroverse-flutter');
    addTearDown(() {
      if (dir.existsSync()) {
        dir.deleteSync(recursive: true);
      }
    });
    final session = CabinSession(storeDir: dir);
    session.saveDraft('seat note confidential');
    final file = File('${dir.path}${Platform.pathSeparator}drafts.avs');
    final raw = file.readAsBytesSync();
    expect(String.fromCharCodes(raw).contains('seat note confidential'), isFalse);
    expect(session.readPersisted(session.key), <String>['seat note confidential']);
    final wrong = Uint8List.fromList(List<int>.filled(32, 9));
    expect(() => session.readPersisted(wrong), throwsStateError);
  });

  testWidgets('the app hides the Flutter debug banner', (tester) async {
    final session = CabinSession();
    await tester.pumpWidget(AeroVerseApp(session: session));
    final app = tester.widget<MaterialApp>(find.byType(MaterialApp));
    expect(app.debugShowCheckedModeBanner, isFalse);
    expect(app.title, 'AeroVerse');
    expect(find.byType(CheckedModeBanner), findsNothing);
    await session.relay.disposeEngine();
  });

  testWidgets('denied send keeps the draft and defaults to India', (tester) async {
    useTallSurface(tester);
    final session = CabinSession();
    session.acceptGuidelines();
    await tester.pumpWidget(AeroVerseApp(session: session));
    await openCabin(tester);
    await openSettingsFromCabin(tester);
    expect(find.text('Region: India'), findsOneWidget);
    await returnToCabin(tester);
    await tester.enterText(find.widgetWithText(TextField, 'Draft'), 'window seat note');
    await tester.ensureVisible(find.text('Save draft'));
    await tester.tap(find.text('Save draft'));
    await tester.pump();
    expect(session.drafts.single.text, 'window seat note');
    await tester.ensureVisible(find.text('Request send'));
    await tester.tap(find.text('Request send'));
    await tester.pump();
    expect(find.text('Send denied. Draft retained.'), findsOneWidget);
    expect(find.text('window seat note'), findsWidgets);
    expect(session.drafts, hasLength(1));
  });

  testWidgets('confirmed send is authorized and crew stop keeps the draft', (tester) async {
    useTallSurface(tester);
    final session = CabinSession();
    session.acceptGuidelines();
    await tester.pumpWidget(AeroVerseApp(session: session));
    await openCabin(tester);
    await openSettingsFromCabin(tester);
    await tester.ensureVisible(find.text('Carrier permits Bluetooth local send'));
    await tester.tap(find.text('Carrier permits Bluetooth local send'));
    await tester.pump();
    await tester.tap(find.text('Bluetooth is already enabled on this device'));
    await tester.pump();
    await returnToCabin(tester);
    await tester.enterText(find.widgetWithText(TextField, 'Draft'), 'crew note');
    await tester.ensureVisible(find.text('Save draft'));
    await tester.tap(find.text('Save draft'));
    await tester.pump();
    await tester.ensureVisible(find.text('Request send'));
    await tester.tap(find.text('Request send'));
    await tester.pump();
    expect(find.text('Authorized for local send. Radio was not enabled by the app.'), findsOneWidget);
    await tester.ensureVisible(find.text('Crew stop'));
    await tester.tap(find.text('Crew stop'));
    await tester.pump();
    expect(find.text('Crew stop. Discovery and sessions stopped. Drafts retained.'), findsOneWidget);
    expect(find.text('crew note'), findsWidgets);
    await tester.tap(find.text('Request send'));
    await tester.pump();
    expect(find.text('Send denied. Draft retained.'), findsOneWidget);
    expect(session.drafts.single.text, 'crew note');
  });

  test('persisted drafts restore in a new session', () {
    final dir = Directory.systemTemp.createTempSync('aeroverse-restore');
    addTearDown(() {
      if (dir.existsSync()) {
        dir.deleteSync(recursive: true);
      }
    });
    final session = CabinSession(storeDir: dir);
    session.saveDraft('kept across restart');
    final again = CabinSession(storeDir: dir);
    again.restore();
    expect(again.drafts.single.text, 'kept across restart');
    expect(again.status, 'Stored drafts restored.');
  });

  testWidgets('age change refreshes stranger discovery state', (tester) async {
    useTallSurface(tester);
    final session = CabinSession();
    session.policy.userConfirmedCarrierPermit = true;
    session.policy.osRadioEnabled = true;
    session.acceptGuidelines();
    await tester.pumpWidget(AeroVerseApp(session: session));
    await openCabin(tester);
    await openSettingsFromCabin(tester);
    await tester.ensureVisible(find.text('Stranger discovery is allowed for this age and consent state.'));
    expect(find.text('Stranger discovery is allowed for this age and consent state.'), findsOneWidget);
    await tester.ensureVisible(find.widgetWithText(TextField, 'Age in years'));
    await tester.enterText(find.widgetWithText(TextField, 'Age in years'), '12');
    await tester.pump();
    expect(find.text('Stranger discovery is closed.'), findsOneWidget);
    expect(session.ageYears, 12);
  });

  test('DEL to BOM midpoint is an estimate between the airports', () {
    final estimate = estimateLeg('DEL', 'BOM', 0.5);
    expect(estimate.source, 'estimated');
    expect(estimate.latitude, greaterThan(19.0));
    expect(estimate.latitude, lessThan(28.7));
    expect(estimate.longitude, greaterThan(72.0));
    expect(estimate.longitude, lessThan(78.0));
    expect(estimateLeg('ZZZ', 'BOM', 0.5).source, 'unknown');
  });

  test('PNQ to JAI and LHR to JFK are labeled estimates', () {
    expect(airports.length, 52);
    final domestic = estimateLeg('PNQ', 'JAI', 0.5);
    expect(domestic.source, 'estimated');
    expect(domestic.latitude, greaterThan(18.5));
    expect(domestic.latitude, lessThan(26.9));
    expect(domestic.longitude, greaterThan(73.0));
    expect(domestic.longitude, lessThan(76.0));
    final atlantic = estimateLeg('LHR', 'JFK', 0.5);
    expect(atlantic.source, 'estimated');
    expect(atlantic.longitude, lessThan(0));
    expect(atlantic.latitude, greaterThan(40.0));
    expect(estimateLeg('ZZZ', 'JAI', 0.5).source, 'unknown');
  });

  testWidgets('flight estimate stays labeled and unknown airports stay unknown', (tester) async {
    useTallSurface(tester);
    final session = CabinSession();
    session.acceptGuidelines();
    await tester.pumpWidget(AeroVerseApp(session: session));
    await openCabin(tester);
    await tester.enterText(find.widgetWithText(TextField, 'Origin airport'), 'DEL');
    await tester.enterText(find.widgetWithText(TextField, 'Destination airport'), 'BOM');
    await tester.ensureVisible(find.text('Show estimate'));
    await tester.tap(find.text('Show estimate'));
    await tester.pump();
    expect(session.flightStatus.startsWith('Estimated position:'), isTrue);
    expect(session.flightStatus.contains('not an observed fix'), isTrue);
    await tester.enterText(find.widgetWithText(TextField, 'Origin airport'), 'ZZZ');
    await tester.tap(find.text('Show estimate'));
    await tester.pump();
    expect(find.text('Position unknown.'), findsOneWidget);
    await tester.enterText(find.widgetWithText(TextField, 'Origin airport'), 'PNQ');
    await tester.enterText(find.widgetWithText(TextField, 'Destination airport'), 'JAI');
    await tester.tap(find.text('Show estimate'));
    await tester.pump();
    expect(session.flightStatus.startsWith('Estimated position:'), isTrue);
    expect(session.flightStatus.contains('not an observed fix'), isTrue);
  });

  testWidgets('infrared selection is used for the send decision', (tester) async {
    useTallSurface(tester);
    final session = CabinSession();
    session.policy.userConfirmedCarrierPermit = true;
    session.policy.osRadioEnabled = true;
    session.acceptGuidelines();
    await tester.pumpWidget(AeroVerseApp(session: session));
    await openCabin(tester);
    await tester.enterText(find.widgetWithText(TextField, 'Draft'), 'ir note');
    await tester.ensureVisible(find.text('Save draft'));
    await tester.tap(find.text('Save draft'));
    await tester.pump();
    await openSettingsFromCabin(tester);
    await tester.ensureVisible(find.text('Use infrared'));
    await tester.tap(find.text('Use infrared'));
    await tester.pump();
    expect(find.text('Selected transport: infrared'), findsOneWidget);
    await returnToCabin(tester);
    await tester.ensureVisible(find.text('Request send'));
    await tester.tap(find.text('Request send'));
    await tester.pump();
    expect(find.text('Send denied. Draft retained.'), findsOneWidget);
    expect(session.drafts.single.text, 'ir note');
    await openSettingsFromCabin(tester);
    await tester.ensureVisible(find.text('Carrier permits infrared local send'));
    await tester.tap(find.text('Carrier permits infrared local send'));
    await tester.pump();
    await tester.ensureVisible(find.text('Infrared is already available on this device'));
    await tester.tap(find.text('Infrared is already available on this device'));
    await tester.pump();
    await returnToCabin(tester);
    await tester.ensureVisible(find.text('Request send'));
    await tester.tap(find.text('Request send'));
    await tester.pump();
    expect(find.text('Authorized for local send. Radio was not enabled by the app.'), findsOneWidget);
    expect(session.queueState.values, contains('authorized'));
  });

  test('other region denies send and region change clears carrier confirmation', () {
    final session = CabinSession();
    session.saveDraft('region note');
    session.policy.confirmCarrier(Transport.bleGatt, true);
    session.policy.setOsEnabled(Transport.bleGatt, true);
    session.selectRegion(Region.other);
    expect(session.regionLabel(), 'Region: Other');
    expect(session.policy.carrierConfirmed(Transport.bleGatt), isFalse);
    session.requestSend(Transport.bleGatt);
    expect(session.status, 'Send denied. Draft retained.');
    expect(session.drafts.single.text, 'region note');
    session.selectRegion(Region.unitedStates);
    expect(session.regionLabel(), 'Region: United States');
    session.policy.confirmCarrier(Transport.infrared, true);
    session.policy.setOsEnabled(Transport.infrared, true);
    session.requestSend(Transport.infrared);
    expect(session.status, 'Send denied. Draft retained.');
    session.selectRegion(Region.india);
    expect(session.regionLabel(), 'Region: India');
    session.policy.confirmCarrier(Transport.bleGatt, true);
    session.policy.setOsEnabled(Transport.bleGatt, true);
    session.requestSend(Transport.bleGatt);
    expect(session.status, 'Authorized for local send. Radio was not enabled by the app.');
    final chat = session.createChat('Crew desk', 'direct');
    final sent = session.sendChatMessage(chat!.id, 'crew chat note');
    expect(sent!.status, 'authorized');
    session.crewStop();
    expect(sent.status, 'retained');
    expect(session.drafts.single.text, 'region note');
  });

  test('Wi-Fi Aware needs its own confirmation and Nearby Connections stays denied', () {
    final session = CabinSession();
    session.saveDraft('aware note');
    session.policy.confirmCarrier(Transport.bleGatt, true);
    session.policy.setOsEnabled(Transport.bleGatt, true);
    session.selectedTransport = Transport.wifiAware;
    session.requestSend(Transport.wifiAware);
    expect(session.status, 'Send denied. Draft retained.');
    expect(session.drafts.single.text, 'aware note');
    session.policy.confirmCarrier(Transport.wifiAware, true);
    session.policy.setOsEnabled(Transport.wifiAware, true);
    session.requestSend(Transport.wifiAware);
    expect(session.status, 'Authorized for local send. Radio was not enabled by the app.');
    session.selectRegion(Region.unitedStates);
    session.policy.confirmCarrier(Transport.wifiAware, true);
    session.policy.setOsEnabled(Transport.wifiAware, true);
    session.requestSend(Transport.wifiAware);
    expect(session.status, 'Send denied. Draft retained.');
    session.selectRegion(Region.india);
    session.policy.confirmCarrier(Transport.nearbyConnections, true);
    session.policy.setOsEnabled(Transport.nearbyConnections, true);
    session.policy.crewPermission = true;
    session.requestSend(Transport.nearbyConnections);
    expect(session.status, 'Send denied. Draft retained.');
    expect(session.drafts.single.text, 'aware note');
  });

  test('Bluetooth carrier confirmation does not authorize infrared', () {
    final session = CabinSession();
    session.saveDraft('transport note');
    session.policy.confirmCarrier(Transport.bleGatt, true);
    session.policy.setOsEnabled(Transport.bleGatt, true);
    session.selectedTransport = Transport.infrared;
    session.requestSend(Transport.infrared);
    expect(session.status, 'Send denied. Draft retained.');
    expect(session.drafts.single.text, 'transport note');
    session.policy.confirmCarrier(Transport.infrared, true);
    session.policy.setOsEnabled(Transport.infrared, true);
    session.requestSend(Transport.infrared);
    expect(session.status, 'Authorized for local send. Radio was not enabled by the app.');
  });

  test('sample pack signature matches the Python local root', () {
    final payload = Uint8List.fromList(utf8.encode('map-bytes-complete'));
    final manifest = sampleManifest(payload);
    expect(manifest.assets.single.sha256, '4777acbe86e8cc6780935194454f1b52ac7eb72b38e7e1e91348aa7f936f90ac');
    expect(manifest.signature, '7c180822787861e57b27f869d45460666de96f4cc8a8b28550312cb53d0e7924');
  });

  test('sha256 abc matches the published vector', () {
    expect(sha256Hex(utf8.encode('abc')), 'ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad');
  });

  test('bad signature and corrupt asset keep the last valid pack', () {
    final dir = Directory.systemTemp.createTempSync('aeroverse-pack');
    addTearDown(() {
      if (dir.existsSync()) {
        dir.deleteSync(recursive: true);
      }
    });
    final session = CabinSession(storeDir: dir);
    session.installSignedPack();
    expect(session.packStatus, 'Pack ready: del-bom version 1');
    final kept = Uint8List.fromList(session.lastValidPack!);
    session.rejectBadSignature();
    expect(session.packStatus, 'Pack signature rejected. Last valid pack remains.');
    expect(session.lastValidPack, kept);
    session.rejectCorruptAsset();
    expect(session.packStatus, 'Pack asset rejected. Last valid pack remains.');
    expect(session.lastValidPack, kept);
    expect(File('${dir.path}${Platform.pathSeparator}map.bin').readAsBytesSync(), kept);
  });

  test('incoming pack file installs and bad updates keep the last valid pack', () {
    final dir = Directory.systemTemp.createTempSync('aeroverse-pack-file');
    addTearDown(() {
      if (dir.existsSync()) {
        dir.deleteSync(recursive: true);
      }
    });
    final session = CabinSession(storeDir: dir);
    session.installSignedPack();
    final incoming = File('${dir.path}${Platform.pathSeparator}incoming.pack');

    final next = Uint8List.fromList(utf8.encode('map-bytes-from-file'));
    incoming.writeAsBytesSync(encodePackFile(sampleManifest(next, version: '2'), <String, Uint8List>{'map.bin': next}));
    session.loadIncomingPack();
    expect(session.packStatus, 'Pack ready: del-bom version 2');
    expect(session.lastValidPack, next);
    expect(File('${dir.path}${Platform.pathSeparator}map.bin').readAsBytesSync(), next);

    final again = CabinSession(storeDir: dir);
    again.restore();
    expect(again.packStatus, 'Pack ready: del-bom version 2');
    expect(again.lastValidPack, next);

    final bad = sampleManifest(next, version: '3');
    bad.signature = '00' * 32;
    incoming.writeAsBytesSync(encodePackFile(bad, <String, Uint8List>{'map.bin': next}));
    session.loadIncomingPack();
    expect(session.packStatus, 'Pack signature rejected. Last valid pack remains.');
    expect(session.lastValidPack, next);
    expect(File('${dir.path}${Platform.pathSeparator}map.bin').readAsBytesSync(), next);

    final corrupt = Uint8List.fromList(next);
    corrupt[0] = corrupt[0] ^ 1;
    incoming.writeAsBytesSync(
      encodePackFile(sampleManifest(next, version: '3'), <String, Uint8List>{'map.bin': corrupt}),
    );
    session.loadIncomingPack();
    expect(session.packStatus, 'Pack asset rejected. Last valid pack remains.');
    expect(File('${dir.path}${Platform.pathSeparator}map.bin').readAsBytesSync(), next);

    final partial = encodePackFile(sampleManifest(next, version: '4'), <String, Uint8List>{'map.bin': next});
    incoming.writeAsBytesSync(partial.sublist(0, partial.length - 2));
    session.loadIncomingPack();
    expect(session.packStatus, 'Pack file is incomplete. Last valid pack remains.');
    expect(session.lastValidPack, next);

    final older = Uint8List.fromList(utf8.encode('older-pack-bytes'));
    incoming.writeAsBytesSync(
      encodePackFile(sampleManifest(older, version: '1'), <String, Uint8List>{'map.bin': older}),
    );
    session.loadIncomingPack();
    expect(session.packStatus, 'Pack version is older. Last valid pack remains.');
    expect(session.lastValidPack, next);

    final expiredManifest = sampleManifest(next, version: '5');
    expiredManifest.assets[0] = PackAsset(
      assetId: 'map.bin',
      sha256: expiredManifest.assets[0].sha256,
      sizeBytes: expiredManifest.assets[0].sizeBytes,
      required: true,
      expiry: '2020-01-01',
    );
    expiredManifest.signature = signManifest(expiredManifest);
    incoming.writeAsBytesSync(encodePackFile(expiredManifest, <String, Uint8List>{'map.bin': next}));
    session.loadIncomingPack(now: DateTime.utc(2026, 12, 14));
    expect(session.packStatus, 'Pack asset expired. Last valid pack remains.');
    expect(File('${dir.path}${Platform.pathSeparator}map.bin').readAsBytesSync(), next);
  });

  testWidgets('load pack file reads the waiting file', (tester) async {
    useTallSurface(tester);
    final dir = Directory.systemTemp.createTempSync('aeroverse-pack-ui');
    addTearDown(() {
      if (dir.existsSync()) {
        dir.deleteSync(recursive: true);
      }
    });
    final session = CabinSession(storeDir: dir);
    session.installSignedPack();
    final next = Uint8List.fromList(utf8.encode('map-bytes-from-file'));
    File('${dir.path}${Platform.pathSeparator}incoming.pack').writeAsBytesSync(
      encodePackFile(sampleManifest(next, version: '2'), <String, Uint8List>{'map.bin': next}),
    );
    session.acceptGuidelines();
    await tester.pumpWidget(AeroVerseApp(session: session));
    await openCabin(tester);
    await tester.ensureVisible(find.text('Load pack file'));
    await tester.tap(find.text('Load pack file'));
    await tester.pump();
    expect(find.text('Pack ready: del-bom version 2'), findsOneWidget);
  });

  test('pending participant removal restores frozen and applies on commit', () {
    final dir = Directory.systemTemp.createTempSync('aeroverse-remove');
    addTearDown(() {
      if (dir.existsSync()) {
        dir.deleteSync(recursive: true);
      }
    });
    final session = CabinSession(storeDir: dir);
    session.saveDraft('remove restore note');
    session.createNearbyRoom();
    session.confirmParticipant(session.nearby!.pendingSafetyNumber);
    session.applyLocalCommit();
    session.removeParticipant();
    expect(session.nearby!.pendingRemoves, isNotEmpty);

    final again = CabinSession(storeDir: dir);
    again.restore();
    expect(again.nearby, isNotNull);
    expect(again.nearby!.members, 2);
    expect(again.nearby!.canSend, isFalse);
    expect(again.nearby!.pendingRemoves, isNotEmpty);
    expect(again.roomStatus, 'Nearby room restored. Send is frozen. Epoch 1. Members 2.');
    again.applyLocalCommit();
    expect(again.nearby!.members, 1);
    expect(again.nearby!.canSend, isTrue);
    expect(again.drafts.single.text, 'remove restore note');
  });

  test('group member removal stays local and keeps the local member', () {
    final session = CabinSession();
    final group = session.createChat('Crew group', 'group');
    session.addGroupMember(group!.id, 'Gate lead');
    session.removeGroupMember(group.id, 'You');
    expect(session.chats.status, 'The local member stays in the group.');
    expect(group.members, contains('You'));
    session.removeGroupMember(group.id, 'Missing');
    expect(session.chats.status, 'Member is not in the group.');
    session.removeGroupMember(group.id, 'Gate lead');
    expect(session.chats.status, 'Member removed.');
    expect(group.members, isNot(contains('Gate lead')));
    expect(group.members, contains('You'));
  });

  test('crew stop closes nearby room and stops persistent session', () {
    final dir = Directory.systemTemp.createTempSync('aeroverse-crew-stop');
    addTearDown(() {
      if (dir.existsSync()) {
        dir.deleteSync(recursive: true);
      }
    });
    final session = CabinSession(storeDir: dir);
    session.saveDraft('crew session note');
    session.policy.confirmCarrier(Transport.bleGatt, true);
    session.policy.setOsEnabled(Transport.bleGatt, true);
    session.createNearbyRoom();
    session.createPersistentRoom();
    session.queuePersistentDraft();
    session.crewStop();
    expect(session.status, 'Crew stop. Discovery and sessions stopped. Drafts retained.');
    expect(session.nearby!.closed, isTrue);
    expect(session.roomStatus, 'Nearby room closed. Drafts retained.');
    expect(session.persistent!.stopped, isTrue);
    expect(session.persistentStatus, 'Persistent session stopped. Drafts retained.');
    expect(session.drafts.single.text, 'crew session note');
    session.requestSend(Transport.bleGatt);
    expect(session.status, 'Send denied. Draft retained.');
    expect(session.drafts.single.text, 'crew session note');
    session.sendPersistent('0', Transport.bleGatt);
    expect(session.persistentStatus, 'Persistent session stopped. Draft retained.');
    session.createNearbyRoom();
    expect(session.roomStatus, 'Crew stop is active. Nearby room was not created.');
    session.createPersistentRoom();
    expect(session.persistentStatus, 'Crew stop is active. Persistent room was not created.');
    session.policy.crewPermission = true;
    session.policy.confirmCarrier(Transport.bleGatt, true);
    session.policy.setOsEnabled(Transport.bleGatt, true);
    session.requestSend(Transport.bleGatt);
    expect(session.status, 'Nearby room is closed. Draft retained.');
    expect(session.drafts.single.text, 'crew session note');

    final again = CabinSession(storeDir: dir);
    again.restore();
    expect(again.nearby!.closed, isTrue);
    expect(again.roomStatus, contains('Room is closed'));
    expect(again.persistent!.stopped, isTrue);
    expect(again.persistentStatus, contains('Session is stopped'));
    expect(again.drafts.single.text, 'crew session note');
  });

  test('airplane mode without crew permission keeps the draft', () {
    final session = CabinSession();
    session.saveDraft('airplane note');
    session.policy.confirmCarrier(Transport.bleGatt, true);
    session.policy.setOsEnabled(Transport.bleGatt, true);
    session.policy.airplaneMode = true;
    session.policy.crewPermission = false;
    session.requestSend(Transport.bleGatt);
    expect(session.status, 'Send denied. Draft retained.');
    expect(session.drafts.single.text, 'airplane note');
    expect(session.queueState[session.drafts.single.id], 'retained');
    session.policy.crewPermission = true;
    session.requestSend(Transport.bleGatt);
    expect(session.status, 'Authorized for local send. Radio was not enabled by the app.');
    expect(session.drafts.single.text, 'airplane note');
  });

  test('United States denies infrared and the European Union denies Nearby Connections', () {
    final session = CabinSession();
    session.saveDraft('region note');
    session.selectRegion(Region.unitedStates);
    session.policy.confirmCarrier(Transport.infrared, true);
    session.policy.setOsEnabled(Transport.infrared, true);
    session.requestSend(Transport.infrared);
    expect(session.status, 'Send denied. Draft retained.');
    expect(session.drafts.single.text, 'region note');
    session.policy.confirmCarrier(Transport.bleGatt, true);
    session.policy.setOsEnabled(Transport.bleGatt, true);
    session.requestSend(Transport.bleGatt);
    expect(session.status, 'Authorized for local send. Radio was not enabled by the app.');

    session.selectRegion(Region.europeanUnion);
    session.policy.confirmCarrier(Transport.infrared, true);
    session.policy.setOsEnabled(Transport.infrared, true);
    session.requestSend(Transport.infrared);
    expect(session.status, 'Authorized for local send. Radio was not enabled by the app.');
    session.policy.confirmCarrier(Transport.nearbyConnections, true);
    session.policy.setOsEnabled(Transport.nearbyConnections, true);
    session.requestSend(Transport.nearbyConnections);
    expect(session.status, 'Send denied. Draft retained.');
    expect(session.drafts.single.text, 'region note');
  });

  test('closed nearby room keeps the draft and stays closed after restore', () {
    final dir = Directory.systemTemp.createTempSync('aeroverse-close');
    addTearDown(() {
      if (dir.existsSync()) {
        dir.deleteSync(recursive: true);
      }
    });
    final session = CabinSession(storeDir: dir);
    session.saveDraft('close note');
    session.policy.confirmCarrier(Transport.bleGatt, true);
    session.policy.setOsEnabled(Transport.bleGatt, true);
    session.createNearbyRoom();
    session.closeNearbyRoom();
    expect(session.roomStatus, 'Nearby room closed. Drafts retained.');
    expect(session.nearby!.closed, isTrue);
    expect(session.nearby!.canSend, isFalse);
    session.requestSend(Transport.bleGatt);
    expect(session.status, 'Nearby room is closed. Draft retained.');
    expect(session.drafts.single.text, 'close note');
    session.applyLocalCommit();
    expect(session.roomStatus, 'Nearby room is closed.');

    final again = CabinSession(storeDir: dir);
    again.restore();
    expect(again.nearby!.closed, isTrue);
    expect(again.nearby!.canSend, isFalse);
    again.policy.confirmCarrier(Transport.bleGatt, true);
    again.policy.setOsEnabled(Transport.bleGatt, true);
    again.requestSend(Transport.bleGatt);
    expect(again.status, 'Nearby room is closed. Draft retained.');
    expect(again.drafts.single.text, 'close note');
  });

  test('participant removal applies on commit and keeps the draft while frozen', () {
    final session = CabinSession();
    session.saveDraft('remove note');
    session.policy.confirmCarrier(Transport.bleGatt, true);
    session.policy.setOsEnabled(Transport.bleGatt, true);
    session.createNearbyRoom();
    session.removeParticipant();
    expect(session.roomStatus, 'No participant is available to remove.');
    session.confirmParticipant(session.nearby!.pendingSafetyNumber);
    session.applyLocalCommit();
    expect(session.nearby!.members, 2);
    expect(session.nearby!.canSend, isTrue);
    session.removeParticipant();
    expect(session.nearby!.members, 2);
    expect(session.nearby!.canSend, isFalse);
    expect(session.roomStatus, 'Participant removal pending. Room is frozen until the local commit. Members 2.');
    session.requestSend(Transport.bleGatt);
    expect(session.status, 'Send frozen. Draft retained.');
    expect(session.drafts.single.text, 'remove note');
    session.applyLocalCommit();
    expect(session.nearby!.members, 1);
    expect(session.nearby!.canSend, isTrue);
    expect(session.roomStatus, 'Local commit applied. Epoch 2. Members 1.');
    session.requestSend(Transport.bleGatt);
    expect(session.status, 'Authorized for local send. Radio was not enabled by the app.');
  });

  test('safety number is order independent and join freezes until commit', () {
    final local = DeviceIdentity(Uint8List.fromList(List<int>.filled(32, 1)));
    final peer = DeviceIdentity(Uint8List.fromList(List<int>.filled(32, 2)));
    expect(safetyNumber(local, peer), safetyNumber(peer, local));
    final room = NearbyRoom(local);
    final expected = room.pendingSafetyNumber;
    expect(room.joinVerified('00' * 16), 'Safety number did not match. Participant was not added.');
    expect(room.members, 1);
    expect(room.joinVerified(expected), isNull);
    expect(room.canSend, isFalse);
    expect(room.applyCommit(9), 'Stale epoch blocked the commit. Room stays frozen.');
    expect(room.canSend, isFalse);
    expect(room.applyCommit(0), isNull);
    expect(room.canSend, isTrue);
    expect(room.epoch, 1);
    room.markCoordinatorLost();
    expect(room.canSend, isFalse);
    expect(room.acceptInbound('m1', <int>[1, 2]), isTrue);
    expect(room.acceptInbound('m1', <int>[1, 2]), isFalse);
  });

  test('frozen nearby room and stale persistent epoch keep the draft', () {
    final session = CabinSession();
    session.saveDraft('room note');
    session.policy.userConfirmedCarrierPermit = true;
    session.policy.osRadioEnabled = true;
    session.createNearbyRoom();
    session.confirmParticipant(session.nearby!.pendingSafetyNumber);
    session.requestSend(Transport.bleGatt);
    expect(session.status, 'Send frozen. Draft retained.');
    expect(session.drafts.single.text, 'room note');
    session.applyLocalCommit();
    session.requestSend(Transport.bleGatt);
    expect(session.status, 'Authorized for local send. Radio was not enabled by the app.');
    session.createPersistentRoom();
    session.queuePersistentDraft();
    session.sendPersistent('4', Transport.bleGatt);
    expect(session.persistentStatus, 'Stale epoch blocked the send. Draft retained.');
    expect(session.drafts.single.text, 'room note');
    session.sendPersistent('0', Transport.bleGatt);
    expect(session.persistentStatus, 'Persistent send authorized. Radio was not enabled by the app.');
    session.prepareDiscoveryToken();
    expect(session.discoveryStatus.startsWith('Discovery token '), isTrue);
    expect(session.discoveryStatus.contains('Identity is omitted'), isTrue);
    session.crewStop();
    session.prepareDiscoveryToken();
    expect(session.discoveryStatus, 'Discovery stayed closed. No scan was started.');
    expect(session.drafts.single.text, 'room note');
  });

  testWidgets('nearby room controls freeze send until the local commit', (tester) async {
    useTallSurface(tester);
    final session = CabinSession();
    session.acceptGuidelines();
    await tester.pumpWidget(AeroVerseApp(session: session));
    await openCabin(tester);
    await tester.enterText(find.widgetWithText(TextField, 'Draft'), 'frozen note');
    await tester.ensureVisible(find.text('Save draft'));
    await tester.tap(find.text('Save draft'));
    await tester.pump();
    await tester.ensureVisible(find.text('Create nearby room'));
    await tester.tap(find.text('Create nearby room'));
    await tester.pump();
    expect(find.text('Nearby room open. Epoch 0. Members 1. Send is local until radio policy allows.'), findsOneWidget);
    final safety = session.nearby!.pendingSafetyNumber;
    await tester.enterText(find.widgetWithText(TextField, 'Confirmed safety number'), safety);
    await tester.ensureVisible(find.text('Confirm participant'));
    await tester.tap(find.text('Confirm participant'));
    await tester.pump();
    expect(find.text('Participant added. Room is frozen until the local commit. Members 2.'), findsOneWidget);
    await openSettingsFromCabin(tester);
    await tester.ensureVisible(find.text('Carrier permits Bluetooth local send'));
    await tester.tap(find.text('Carrier permits Bluetooth local send'));
    await tester.pump();
    await tester.ensureVisible(find.text('Bluetooth is already enabled on this device'));
    await tester.tap(find.text('Bluetooth is already enabled on this device'));
    await tester.pump();
    await returnToCabin(tester);
    await tester.ensureVisible(find.text('Request send'));
    await tester.tap(find.text('Request send'));
    await tester.pump();
    expect(find.text('Send frozen. Draft retained.'), findsOneWidget);
    expect(find.text('frozen note'), findsWidgets);
    await tester.ensureVisible(find.text('Apply local commit'));
    await tester.tap(find.text('Apply local commit'));
    await tester.pump();
    expect(find.text('Local commit applied. Epoch 1. Members 2.'), findsOneWidget);
  });

  test('frozen nearby room and persistent epoch restore from the encrypted store', () {
    final dir = Directory.systemTemp.createTempSync('aeroverse-rooms');
    addTearDown(() {
      if (dir.existsSync()) {
        dir.deleteSync(recursive: true);
      }
    });
    final session = CabinSession(storeDir: dir);
    session.saveDraft('room secret note');
    session.createNearbyRoom();
    session.confirmParticipant(session.nearby!.pendingSafetyNumber);
    session.createPersistentRoom();
    session.queuePersistentDraft();
    session.advancePersistentEpoch();
    final raw = File('${dir.path}${Platform.pathSeparator}rooms.avs').readAsBytesSync();
    expect(String.fromCharCodes(raw).contains('room secret note'), isFalse);
    expect(session.nearby!.canSend, isFalse);

    final again = CabinSession(storeDir: dir);
    again.restore();
    expect(again.roomStatus, 'Nearby room restored. Send is frozen. Epoch 0. Members 2.');
    expect(again.nearby!.canSend, isFalse);
    expect(again.nearby!.members, 2);
    expect(again.persistentStatus, 'Persistent room restored. Epoch 1.');
    expect(again.persistent!.offlineDrafts, <String>['room secret note']);
    expect(again.persistent!.staleAgainst(0), isTrue);
    again.policy.userConfirmedCarrierPermit = true;
    again.policy.osRadioEnabled = true;
    again.requestSend(Transport.bleGatt);
    expect(again.status, 'Send frozen. Draft retained.');
    expect(again.drafts.single.text, 'room secret note');

    final wrong = Uint8List.fromList(List<int>.filled(32, 3));
    expect(() => again.readPersistedRooms(wrong), throwsStateError);

    final tampered = File('${dir.path}${Platform.pathSeparator}rooms.avs');
    final bytes = tampered.readAsBytesSync();
    bytes[bytes.length - 1] = bytes[bytes.length - 1] ^ 1;
    tampered.writeAsBytesSync(bytes);
    final broken = CabinSession(storeDir: dir);
    broken.restore();
    expect(broken.nearby, isNull);
    expect(broken.persistent, isNull);
    expect(broken.roomStatus, 'Stored rooms could not be opened.');
  });

  test('position export refuses without consent and writes a labeled estimate', () {
    final dir = Directory.systemTemp.createTempSync('aeroverse-export');
    addTearDown(() {
      if (dir.existsSync()) {
        dir.deleteSync(recursive: true);
      }
    });
    final session = CabinSession(storeDir: dir);
    final exported = File('${dir.path}${Platform.pathSeparator}position-export.txt');
    session.exportPosition('DEL', 'BOM');
    expect(session.exportStatus, 'Position export needs consent. Nothing was exported.');
    expect(exported.existsSync(), isFalse);

    session.exportConsent = true;
    session.exportPosition('ZZZ', 'BOM');
    expect(session.exportStatus, 'Position unknown. Nothing was exported.');
    expect(exported.existsSync(), isFalse);

    session.exportPosition('DEL', 'BOM');
    expect(
      session.exportStatus,
      'Position exported on this device. This is a schedule estimate, not an observed fix.',
    );
    final text = exported.readAsStringSync();
    expect(text.contains('source=estimated'), isTrue);
    expect(text.contains('not an observed fix'), isTrue);
    expect(text.contains('source=observed'), isFalse);
  });

  testWidgets('export position stays blocked until consent', (tester) async {
    useTallSurface(tester);
    final session = CabinSession();
    session.acceptGuidelines();
    await tester.pumpWidget(AeroVerseApp(session: session));
    await openCabin(tester);
    await tester.enterText(find.widgetWithText(TextField, 'Origin airport'), 'DEL');
    await tester.enterText(find.widgetWithText(TextField, 'Destination airport'), 'BOM');
    await tester.ensureVisible(find.text('Export position'));
    await tester.tap(find.text('Export position'));
    await tester.pump();
    expect(find.text('Position export needs consent. Nothing was exported.'), findsOneWidget);
    await tester.ensureVisible(find.text('I consent to export this position'));
    await tester.tap(find.text('I consent to export this position'));
    await tester.pump();
    await tester.ensureVisible(find.text('Export position'));
    await tester.tap(find.text('Export position'));
    await tester.pump();
    expect(
      find.text('Position exported on this device. This is a schedule estimate, not an observed fix.'),
      findsOneWidget,
    );
  });

  test('observed samples stay observed and implausible jumps are rejected', () {
    final samples = <ObservedSample>[];
    final start = DateTime.utc(2026, 12, 14, 6);
    expect(recordObserved(samples, 28.55, 77.10, 12, start), isTrue);
    expect(recordObserved(samples, 120, 77.10, 12, start.add(const Duration(seconds: 10))), isFalse);
    expect(samples, hasLength(1));
    expect(recordObserved(samples, 12.99, 80.17, 10, start.add(const Duration(seconds: 2))), isFalse);
    expect(samples, hasLength(1));
    expect(recordObserved(samples, 28.56, 77.11, 10, start.add(const Duration(seconds: 20))), isTrue);
    expect(groundSpeedKmh(samples), isNotNull);
    expect(currentPosition(samples, 'DEL', 'BOM', start.add(const Duration(seconds: 25))).source, 'observed');
    expect(currentPosition(samples, 'DEL', 'BOM', start.add(const Duration(seconds: 70))).source, 'estimated');
    expect(currentPosition(samples, 'DEL', 'BOM', start.add(const Duration(seconds: 200))).source, 'estimated');
    expect(currentPosition(samples, 'ZZZ', 'YYY', start.add(const Duration(seconds: 200))).source, 'unknown');

    final session = CabinSession();
    session.recordObservedPosition('28.55', '77.10', '12', now: start);
    expect(session.observedStatus.startsWith('Observed position:'), isTrue);
    session.recordObservedPosition('120', '77.10', '12', now: start.add(const Duration(seconds: 10)));
    expect(session.observedStatus, 'Observed position rejected. Coordinates are out of range.');
    expect(session.observedSamples, hasLength(1));
    session.showCurrentPosition('DEL', 'BOM', now: start.add(const Duration(seconds: 5)));
    expect(session.observedStatus.startsWith('Observed position:'), isTrue);
  });

  testWidgets('record observed position rejects an out of range coordinate', (tester) async {
    useTallSurface(tester);
    final session = CabinSession();
    session.acceptGuidelines();
    await tester.pumpWidget(AeroVerseApp(session: session));
    await openCabin(tester);
    await tester.enterText(find.widgetWithText(TextField, 'Latitude'), '28.55');
    await tester.enterText(find.widgetWithText(TextField, 'Longitude'), '77.10');
    await tester.enterText(find.widgetWithText(TextField, 'Accuracy in meters'), '12');
    await tester.ensureVisible(find.text('Record observed position'));
    await tester.tap(find.text('Record observed position'));
    await tester.pump();
    expect(session.observedStatus.startsWith('Observed position:'), isTrue);
    await tester.enterText(find.widgetWithText(TextField, 'Latitude'), '120');
    await tester.ensureVisible(find.text('Record observed position'));
    await tester.tap(find.text('Record observed position'));
    await tester.pump();
    expect(find.text('Observed position rejected. Coordinates are out of range.'), findsOneWidget);
    expect(session.observedSamples, hasLength(1));
  });

  test('observed samples restore from the encrypted store', () {
    final dir = Directory.systemTemp.createTempSync('aeroverse-samples');
    addTearDown(() {
      if (dir.existsSync()) {
        dir.deleteSync(recursive: true);
      }
    });
    final session = CabinSession(storeDir: dir);
    final start = DateTime.utc(2026, 12, 14, 6);
    session.recordObservedPosition('28.55', '77.10', '12', now: start);
    final raw = File('${dir.path}${Platform.pathSeparator}samples.avs').readAsBytesSync();
    expect(String.fromCharCodes(raw).contains('28.55'), isFalse);

    final again = CabinSession(storeDir: dir);
    again.restore();
    expect(again.observedStatus, 'Observed samples restored.');
    expect(again.observedSamples, hasLength(1));
    expect(again.observedSamples.single.latitude, 28.55);
    expect(again.observedSamples.single.longitude, 77.10);
    again.showCurrentPosition('DEL', 'BOM', now: start.add(const Duration(seconds: 5)));
    expect(again.observedStatus.startsWith('Observed position:'), isTrue);
    again.showCurrentPosition('DEL', 'BOM', now: start.add(const Duration(seconds: 45)));
    expect(again.observedStatus.startsWith('Estimated position:'), isTrue);
    expect(again.observedStatus.contains('not an observed fix'), isTrue);

    final wrong = Uint8List.fromList(List<int>.filled(32, 4));
    expect(() => again.readPersistedSamples(wrong), throwsStateError);

    final tampered = File('${dir.path}${Platform.pathSeparator}samples.avs');
    final bytes = tampered.readAsBytesSync();
    bytes[bytes.length - 1] = bytes[bytes.length - 1] ^ 1;
    tampered.writeAsBytesSync(bytes);
    final broken = CabinSession(storeDir: dir);
    broken.restore();
    expect(broken.observedSamples, isEmpty);
    expect(broken.observedStatus, 'Stored observed samples could not be opened.');
  });

  test('device location records a real fix and does not invent one', () async {
    final session = CabinSession();
    await session.useDeviceLocation(reader: () async => DeviceFixResult(status: 'denied'));
    expect(session.observedStatus, 'Location permission was not granted. No observed position was recorded.');
    expect(session.observedSamples, isEmpty);

    await session.useDeviceLocation(reader: () async => DeviceFixResult(status: 'missing'));
    expect(session.observedStatus, 'No device location fix is available. No observed position was recorded.');
    expect(session.observedSamples, isEmpty);

    await session.useDeviceLocation(
      reader: () async => DeviceFixResult(
        status: 'fix',
        latitude: 28.55,
        longitude: 77.10,
        accuracyM: 12,
        timestamp: DateTime.now().toUtc(),
      ),
    );
    expect(session.observedSamples, hasLength(1));
    expect(session.observedStatus.contains('Source is the device fix.'), isTrue);
    expect(session.observedSamples.single.latitude, 28.55);
    expect(session.observedSamples.single.sourceKind, 'device');

    final stale = CabinSession();
    await stale.useDeviceLocation(
      reader: () async => DeviceFixResult(
        status: 'fix',
        latitude: 28.56,
        longitude: 77.11,
        accuracyM: 15,
        timestamp: DateTime.now().toUtc().subtract(const Duration(seconds: 45)),
      ),
    );
    expect(stale.observedSamples, hasLength(1));
    expect(stale.observedStatus.startsWith('Estimated position:'), isTrue);
    expect(stale.observedStatus.contains('not an observed fix'), isTrue);

    final old = CabinSession();
    await old.useDeviceLocation(
      reader: () async => DeviceFixResult(
        status: 'fix',
        latitude: 28.57,
        longitude: 77.12,
        accuracyM: 18,
        timestamp: DateTime.now().toUtc().subtract(const Duration(seconds: 180)),
      ),
    );
    expect(old.observedSamples, hasLength(1));
    expect(old.observedStatus.contains('not shown as observed'), isTrue);
    expect(old.observedStatus.contains('Observed position:'), isFalse);
  });

  testWidgets('pack controls install and then keep the valid pack', (tester) async {
    useTallSurface(tester);
    final session = CabinSession();
    session.acceptGuidelines();
    await tester.pumpWidget(AeroVerseApp(session: session));
    await openCabin(tester);
    await tester.ensureVisible(find.text('Install signed pack'));
    await tester.tap(find.text('Install signed pack'));
    await tester.pump();
    expect(find.text('Pack ready: del-bom version 1'), findsOneWidget);
    await tester.tap(find.text('Try bad signature'));
    await tester.pump();
    expect(find.text('Pack signature rejected. Last valid pack remains.'), findsOneWidget);
    await tester.tap(find.text('Try corrupt asset'));
    await tester.pump();
    expect(find.text('Pack asset rejected. Last valid pack remains.'), findsOneWidget);
  });

  test('auto-delete removes messages older than one day on this device', () {
    final session = CabinSession();
    final chat = session.createChat('Auto desk', 'direct');
    expect(chat, isNotNull);
    session.policy.confirmCarrier(Transport.bleGatt, true);
    session.policy.setOsEnabled(Transport.bleGatt, true);
    final kept = session.sendChatMessage(chat!.id, 'keep note');
    expect(kept, isNotNull);
    chat.messages.insert(
      0,
      ChatMessage(
        id: 'old-msg',
        text: 'old note',
        direction: 'out',
        time: DateTime.now().toUtc().subtract(const Duration(days: 2)),
        status: 'saved',
      ),
    );
    expect(chat.messages.map((message) => message.text), contains('old note'));
    session.setAutoDelete(chat.id, 1);
    expect(session.chats.status, 'Messages older than 1 day are removed on this device.');
    expect(chat.autoDeleteDays, 1);
    expect(chat.messages.map((message) => message.text), isNot(contains('old note')));
    expect(chat.messages.single.text, 'keep note');
    session.setAutoDelete(chat.id, 0);
    expect(session.chats.status, 'Auto-delete is off.');
    expect(chat.autoDeleteDays, 0);
  });

  test('chat export writes a text file with messages and skips deleted', () {
    final dir = Directory.systemTemp.createTempSync('aeroverse-export');
    addTearDown(() {
      if (dir.existsSync()) {
        dir.deleteSync(recursive: true);
      }
    });
    final session = CabinSession(storeDir: dir);
    session.policy.confirmCarrier(Transport.bleGatt, true);
    session.policy.setOsEnabled(Transport.bleGatt, true);
    final chat = session.createChat('Export desk', 'group');
    expect(chat, isNotNull);
    session.addGroupMember(chat!.id, 'Alice');
    final first = session.sendChatMessage(chat.id, 'first note');
    expect(first, isNotNull);
    final second = session.sendChatMessage(chat.id, 'second note');
    expect(second, isNotNull);
    session.deleteChatMessage(chat.id, second!.id);
    final text = session.exportChat(chat.id);
    expect(text, contains('Chat: Export desk'));
    expect(text, contains('Kind: group'));
    expect(text, contains('Members: You, Alice'));
    expect(text, contains('first note'));
    expect(text, isNot(contains('second note')));
    expect(session.chats.status, 'Chat export is ready to save.');
    final file = File('${dir.path}${Platform.pathSeparator}chat-export.txt');
    expect(file.existsSync(), false);
    final empty = session.exportChat('nonexistent');
    expect(empty, '');
    expect(session.chats.status, 'Chat was not found.');
    final emptyChat = session.createChat('Empty chat', 'direct');
    final emptyExport = session.exportChat(emptyChat!.id);
    expect(emptyExport, '');
    expect(session.chats.status, 'No messages to export.');
  });

  test('chat messages stay local, retain when radio policy denies, and restore encrypted', () {
    final dir = Directory.systemTemp.createTempSync('aeroverse-chats');
    addTearDown(() {
      if (dir.existsSync()) {
        dir.deleteSync(recursive: true);
      }
    });
    final session = CabinSession(storeDir: dir);
    final chat = session.createChat('Cabin desk', 'direct');
    expect(chat, isNotNull);
    final denied = session.sendChatMessage(chat!.id, 'window seat note');
    expect(denied, isNotNull);
    expect(denied!.status, 'retained');
    expect(session.chats.status, 'Send denied. Message retained.');
    session.retryRetainedMessages(chat.id);
    expect(denied.status, 'retained');
    expect(session.chats.status, 'Send denied. Message retained.');
    session.beginReply(chat.id, denied.id);
    session.policy.confirmCarrier(Transport.bleGatt, true);
    session.policy.setOsEnabled(Transport.bleGatt, true);
    final reply = session.sendChatMessage(chat.id, 'reply note');
    expect(reply!.status, 'authorized');
    expect(reply.replyPreview, 'window seat note');
    session.toggleMessageFlag(chat.id, denied.id, 'starred');
    expect(chat.messages.first.starred, isTrue);
    session.reactToMessage(chat.id, denied.id, 'Thanks');
    expect(chat.messages.first.reaction, 'Thanks');
    session.editChatMessage(chat.id, reply.id, 'edited reply');
    expect(reply.text, 'edited reply');
    expect(reply.edited, isTrue);
    final other = session.createChat('Crew group', 'group');
    session.addGroupMember(other!.id, 'Gate lead');
    expect(other.members, contains('Gate lead'));
    session.forwardChatMessage(chat.id, denied.id, other.id);
    expect(other.messages.single.text, 'window seat note');
    expect(other.messages.single.forwardedFrom, 'Cabin desk');
    expect(other.unread, 1);
    session.openChat(other.id);
    expect(other.unread, 0);
    session.closeChat(other.id);
    session.policy.confirmCarrier(session.selectedTransport, true);
    session.policy.setOsEnabled(session.selectedTransport, true);
    session.retryRetainedMessages(chat.id);
    expect(denied.status, 'authorized');
    expect(session.chats.status, 'Authorized for local send. Radio was not enabled by the app.');
    session.setChatFlag(chat.id, 'pinned', true);
    session.setChatFlag(chat.id, 'muted', true);
    session.setChatFlag(other.id, 'archived', true);
    session.chats.filter = 'archived';
    expect(session.chats.visible().single.title, 'Crew group');
    session.chats.filter = 'all';
    session.chats.query = 'edited';
    expect(session.chats.visible().single.title, 'Cabin desk');
    session.chats.query = '';
    session.saveChatDraft(chat.id, 'unsent draft');
    expect(chat.preview, 'Draft: unsent draft');
    final raw = File('${dir.path}${Platform.pathSeparator}chats.avs').readAsBytesSync();
    expect(String.fromCharCodes(raw).contains('window seat note'), isFalse);
    expect(String.fromCharCodes(raw).contains('edited reply'), isFalse);

    final again = CabinSession(storeDir: dir);
    again.restore();
    expect(again.chats.status, 'Chats restored.');
    expect(again.chats.chats, hasLength(2));
    final restored = again.chats.chats.firstWhere((item) => item.title == 'Cabin desk');
    expect(restored.messages, hasLength(2));
    expect(restored.messages.first.text, 'window seat note');
    expect(restored.messages.first.starred, isTrue);
    expect(restored.draft, 'unsent draft');
    expect(restored.pinned, isTrue);
    expect(restored.muted, isTrue);

    final wrong = Uint8List.fromList(List<int>.filled(32, 7));
    expect(() => again.readPersistedChats(wrong), throwsStateError);

    session.deleteChatMessage(chat.id, reply.id);
    expect(reply.deleted, isTrue);
    expect(reply.text, 'This message was deleted');
    session.sharePositionToChat(chat.id, 'DEL', 'BOM');
    expect(session.chats.status, 'Position sharing needs consent. Nothing was shared.');
    session.exportConsent = true;
    session.exportOrigin = 'DEL';
    session.exportDestination = 'BOM';
    session.sharePositionToChat(chat.id, 'DEL', 'BOM');
    expect(chat.messages.last.text.contains('not an observed fix'), isTrue);
    session.attachWaitingFile(chat.id);
    expect(session.chats.status, 'No attachment file is waiting in the app store.');
    File('${dir.path}${Platform.pathSeparator}outgoing.attach').writeAsStringSync('boarding note');
    session.policy.confirmCarrier(Transport.bleGatt, true);
    session.attachWaitingFile(chat.id);
    expect(chat.messages.last.attachmentName, 'outgoing.attach');
    expect(chat.messages.last.text, 'boarding note');
    session.clearChat(chat.id);
    expect(chat.messages, isEmpty);
    session.deleteChat(other.id);
    expect(session.chats.byId(other.id), isNull);
  });

  testWidgets('chat list creates a chat and retains a denied message', (tester) async {
    useTallSurface(tester);
    final session = CabinSession();
    session.acceptGuidelines();
    await tester.pumpWidget(AeroVerseApp(session: session));
    expect(find.text('Region: India'), findsOneWidget);
    expect(find.text('No chats yet.'), findsWidgets);
    await tester.tap(find.text('New chat'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, 'Chat name'), 'Cabin desk');
    await tester.tap(find.text('Create chat'));
    await tester.pumpAndSettle();
    expect(find.text('Cabin desk'), findsOneWidget);
    await tester.tap(find.text('Cabin desk'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, 'Message'), 'window seat note');
    await tester.tap(find.byTooltip('Send message'));
    await tester.pump();
    expect(find.text('window seat note'), findsOneWidget);
    expect(find.text('Send denied. Message retained.'), findsOneWidget);
    expect(find.textContaining('Retained'), findsOneWidget);
    await tester.longPress(find.text('window seat note'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Star'));
    await tester.pumpAndSettle();
    expect(find.text('Starred'), findsOneWidget);
    await tester.tap(find.text('Info'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Pin chat'));
    await tester.pumpAndSettle();
    expect(session.chats.chats.single.pinned, isTrue);
  });

  testWidgets('chat list shows crew stop notice when crew permission is off', (tester) async {
    useTallSurface(tester);
    final session = CabinSession();
    session.acceptGuidelines();
    await tester.pumpWidget(AeroVerseApp(session: session));
    expect(find.text('Crew stop is active. Messages stay on this device.'), findsNothing);
    await openCabin(tester);
    await tester.ensureVisible(find.text('Crew stop'));
    await tester.tap(find.text('Crew stop'));
    await tester.pump();
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text('Crew stop is active. Messages stay on this device.'), findsOneWidget);
  });

  test('FlightState parses OpenSky JSON array', () {
    final raw = <dynamic>[
      'abc123', 'AI101   ', 'India', 1734300000.0, 1734300000,
      77.1031, 28.5665, 10000.0, false, 250.0,
      90.0, 5.0, null, 10000.0, '1234',
      false, 0,
    ];
    final flight = FlightState.fromJson(raw);
    expect(flight, isNotNull);
    expect(flight!.callsign, 'AI101');
    expect(flight.originCountry, 'India');
    expect(flight.latitude, 28.5665);
    expect(flight.longitude, 77.1031);
    expect(flight.altitude, 10000.0);
    expect(flight.velocity, 250.0);
    expect(flight.heading, 90.0);
    expect(flight.onGround, false);
    expect(flight.headingLabel, 'E');
    expect(flight.squawk, '1234');
  });

  test('FlightState returns null for missing coordinates', () {
    final raw = <dynamic>[
      'abc123', 'AI101   ', 'India', 1734300000.0, 1734300000,
      null, null, 10000.0, false, 250.0,
      90.0, 5.0, null, 10000.0, '1234',
      false, 0,
    ];
    expect(FlightState.fromJson(raw), isNull);
  });

  test('OpenSkyService.distanceKm computes haversine distance', () {
    final d = OpenSkyService.distanceKm(28.5665, 77.1031, 19.0896, 72.8656);
    expect(d, greaterThan(1100));
    expect(d, lessThan(1200));
  });

  test('FlightState heading labels cover all cardinal directions', () {
    expect(FlightState.fromJson(_flightRaw(heading: 0))!.headingLabel, 'N');
    expect(FlightState.fromJson(_flightRaw(heading: 45))!.headingLabel, 'NE');
    expect(FlightState.fromJson(_flightRaw(heading: 90))!.headingLabel, 'E');
    expect(FlightState.fromJson(_flightRaw(heading: 135))!.headingLabel, 'SE');
    expect(FlightState.fromJson(_flightRaw(heading: 180))!.headingLabel, 'S');
    expect(FlightState.fromJson(_flightRaw(heading: 225))!.headingLabel, 'SW');
    expect(FlightState.fromJson(_flightRaw(heading: 270))!.headingLabel, 'W');
    expect(FlightState.fromJson(_flightRaw(heading: 315))!.headingLabel, 'NW');
  });

  test('FlightState altitude and speed conversions', () {
    final f = FlightState.fromJson(_flightRaw())!;
    expect(f.altitudeFeet, '32808');
    expect(f.speedKnots, '486');
  });

  test('FlightState trims callsign whitespace', () {
    final f = FlightState.fromJson(_flightRaw())!;
    expect(f.callsign, 'TEST');
  });

  test('FlightState vertical rate formatting', () {
    final raw = <dynamic>[
      'abc123', 'CLB1', 'India', 1734300000.0, 1734300000,
      77.0, 28.0, 5000.0, false, 200.0,
      180.0, 10.5, null, 5000.0, '7700',
      false, 0,
    ];
    final f = FlightState.fromJson(raw)!;
    expect(f.verticalRate, 10.5);
    expect(f.squawk, '7700');
    expect(f.headingLabel, 'S');
  });

  test('OpenSkyService haversine zero distance', () {
    final d = OpenSkyService.distanceKm(28.0, 77.0, 28.0, 77.0);
    expect(d, closeTo(0.0, 0.01));
  });

  test('AirportFlight parses JSON and formats times', () {
    final f = AirportFlight.fromJson(<String, dynamic>{
      'icao24': 'abc123',
      'callsign': '  AI101  ',
      'estDepartureAirport': 'VIDP',
      'estArrivalAirport': 'VABB',
      'firstSeen': 1734300000,
      'lastSeen': 1734310800,
    });
    expect(f.icao24, 'abc123');
    expect(f.callsign, 'AI101');
    expect(f.departureAirport, 'VIDP');
    expect(f.arrivalAirport, 'VABB');
    expect(f.departureTime.contains(':'), isTrue);
    expect(f.arrivalTime.contains(':'), isTrue);
  });

  test('AirportFlight handles missing fields', () {
    final f = AirportFlight.fromJson(<String, dynamic>{});
    expect(f.icao24, '');
    expect(f.callsign, '');
    expect(f.departureAirport, '');
    expect(f.arrivalAirport, '');
    expect(f.arrivalTime, '--:--');
  });

// --- Weather service tests ---

  test('WeatherData weatherLabel maps codes correctly', () {
    WeatherData makeW(int code) => WeatherData(
      temperature: 25, feelsLike: 26, humidity: 60, windSpeed: 10,
      windDirection: 90, weatherCode: code, precipitation: 0,
      visibility: 10000, pressure: 1013, cityName: 'Test',
      latitude: 0, longitude: 0,
    );
    expect(makeW(0).weatherLabel, 'Clear sky');
    expect(makeW(3).weatherLabel, 'Overcast');
    expect(makeW(61).weatherLabel, 'Rain');
    expect(makeW(95).weatherLabel, 'Thunderstorm');
    expect(makeW(999).weatherLabel, 'Unknown');
  });

  test('WeatherData windDirectionLabel maps degrees', () {
    WeatherData makeW(int dir) => WeatherData(
      temperature: 0, feelsLike: 0, humidity: 0, windSpeed: 0,
      windDirection: dir, weatherCode: 0, precipitation: 0,
      visibility: 0, pressure: 0, cityName: '', latitude: 0, longitude: 0,
    );
    expect(makeW(0).windDirectionLabel, 'N');
    expect(makeW(90).windDirectionLabel, 'E');
    expect(makeW(180).windDirectionLabel, 'S');
    expect(makeW(270).windDirectionLabel, 'W');
    expect(makeW(45).windDirectionLabel, 'NE');
  });

  test('WeatherService presets contain Indian cities', () {
    expect(WeatherService.presets.containsKey('Delhi'), true);
    expect(WeatherService.presets.containsKey('Mumbai'), true);
    expect(WeatherService.presets.containsKey('Bangalore'), true);
    expect(WeatherService.presets['Delhi']!.latitude, closeTo(28.61, 0.1));
  });

  test('CityLocation stores fields correctly', () {
    final city = CityLocation(
      name: 'TestCity', country: 'TC',
      latitude: 12.5, longitude: 77.5, timezone: 'Asia/Kolkata',
    );
    expect(city.name, 'TestCity');
    expect(city.country, 'TC');
    expect(city.timezone, 'Asia/Kolkata');
  });

  test('HourlyForecast weatherLabel delegates to WeatherData', () {
    final h = HourlyForecast(
      time: DateTime(2026, 12, 17, 14),
      temperature: 30,
      weatherCode: 2,
      precipitation: 0,
      windSpeed: 15,
    );
    expect(h.weatherLabel, 'Partly cloudy');
  });
}

List<dynamic> _flightRaw({double heading = 0}) {
  return <dynamic>[
    'abc123', 'TEST    ', 'India', 1734300000.0, 1734300000,
    77.0, 28.0, 10000.0, false, 250.0,
    heading, 0.0, null, 10000.0, '',
    false, 0,
  ];
}
