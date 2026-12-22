import 'dart:io';
import 'dart:typed_data';

import 'package:aeroverse/cabin_session.dart';
import 'package:aeroverse/main.dart';
import 'package:aeroverse/network_info.dart';
import 'package:aeroverse/relay_protocol.dart';
import 'package:aeroverse/safety.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'signed_frames.dart';

void main() {
  testWidgets('the app shows only the safety guidelines until they are accepted', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.5;
    addTearDown(tester.view.reset);
    final session = CabinSession();
    await tester.pumpWidget(AeroVerseApp(session: session));
    await tester.pumpAndSettle();

    expect(find.text('Accept the safety guidelines to use AeroVerse. Until you accept them, the other features of the app stay unavailable.'), findsOneWidget);
    expect(find.text('New chat'), findsNothing);
    expect(find.text('Cabin controls'), findsNothing);
    expect(find.text(safetyGuidelines.first), findsOneWidget);

    await tester.scrollUntilVisible(find.text('I accept the safety guidelines'), 200, scrollable: find.byType(Scrollable).first);
    await tester.tap(find.text('I accept the safety guidelines'));
    await tester.pumpAndSettle();

    expect(session.guidelinesAccepted, isTrue);
    expect(find.text('New chat'), findsOneWidget);
    expect(find.text('Cabin controls'), findsOneWidget);

    session.withdrawGuidelines();
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pumpAndSettle();
    expect(find.text('New chat'), findsNothing);
    await tester.scrollUntilVisible(find.text('I accept the safety guidelines'), 200, scrollable: find.byType(Scrollable).first);
    expect(find.text('I accept the safety guidelines'), findsOneWidget);
  });

  test('accepted guidelines stay accepted after restart', () {
    final dir = Directory.systemTemp.createTempSync('aeroverse-gate');
    addTearDown(() => dir.deleteSync(recursive: true));
    final session = CabinSession(storeDir: dir)..restore();
    expect(session.guidelinesAccepted, isFalse);
    session.acceptGuidelines();
    final restored = CabinSession(storeDir: dir)..restore();
    expect(restored.guidelinesAccepted, isTrue);
  });

  test('relay cannot turn on or receive messages before the guidelines are accepted', () async {
    final session = CabinSession();
    final room = RelayRoom.derive('Cabin crew', 'ABCD-EFGH-JKLM', 'chat');
    session.relay.rooms.add(room);
    await session.relay.setEnabled(true);
    expect(session.relay.enabled, isFalse);
    expect(session.relay.status, 'Accept the safety guidelines before turning on relay.');

    session.relay.enabled = true;
    final now = DateTime.now().toUtc();
    final seconds = now.millisecondsSinceEpoch ~/ 1000;
    final bytes = await signedTestFrame(
      room,
      RelayFrame(
        roomId: room.roomId,
        messageId: Uint8List.fromList(List<int>.filled(16, 3)),
        senderId: Uint8List(16),
        hops: relayInitialHops,
        created: seconds,
        expires: seconds + relayLifetime.inSeconds,
        text: 'Before acceptance',
        senderName: 'Seat 2A',
        sentAt: now,
      ),
      4,
    );
    await session.relay.receive(bytes);
    expect(session.relay.received, 0);
    expect(session.chats.byId('chat'), isNull);
    await session.relay.disposeEngine();
  });

  test('participants list includes signed senders from joined conversations', () {
    final session = CabinSession()..acceptGuidelines();
    final room = session.joinRelayRoom('Family', 'ABCD-EFGH-JKLM')!;
    session.messageSenders['relay-a'] = MessageSender(
      senderId: 'aabbccdd00112233',
      senderName: 'Seat 14C',
      roomId: room.roomHex,
      publicKey: '11' * 32,
      signatureVerified: true,
    );
    session.messageSenders['relay-b'] = MessageSender(
      senderId: 'ffeeddcc00112233',
      senderName: 'Other room sender',
      roomId: '00112233445566778899aabbccddeeff',
      signatureVerified: true,
    );
    session.messageSenders['relay-c'] = MessageSender(
      senderId: '1234567800112233',
      senderName: 'Unverified',
      roomId: room.roomHex,
      signatureVerified: false,
    );
    final participants = relayParticipants(session);
    expect(participants, hasLength(1));
    expect(participants.single.name, 'Seat 14C');
    expect(participants.single.roomName, 'Family');
  });

  test('hotspot interface names mark this device as providing the network', () {
    expect(const CurrentNetwork(interfaces: <String>['wlan0']).hostingHotspot, isFalse);
    expect(const CurrentNetwork(interfaces: <String>['wlan0', 'ap0']).hostingHotspot, isTrue);
    expect(const CurrentNetwork(interfaces: <String>['swlan0']).hostingHotspot, isTrue);
  });
}
