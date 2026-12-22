import 'dart:io';
import 'dart:typed_data';

import 'package:aeroverse/cabin_session.dart';
import 'package:aeroverse/main.dart';
import 'package:aeroverse/qr_invite.dart';
import 'package:aeroverse/radio_policy.dart';
import 'package:aeroverse/relay_protocol.dart';
import 'package:aeroverse/user_profile.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'signed_frames.dart';

Future<Uint8List> controlFrame(RelayRoom room, String text, int sender, int id, {String name = 'Tanya Jha'}) async {
  final now = DateTime.now().toUtc();
  final seconds = now.millisecondsSinceEpoch ~/ 1000;
  return signedTestFrame(
    room,
    RelayFrame(
      roomId: room.roomId,
      messageId: Uint8List.fromList(List<int>.filled(16, id)),
      senderId: Uint8List(16),
      hops: relayInitialHops,
      created: seconds,
      expires: seconds + relayLifetime.inSeconds,
      text: text,
      senderName: name,
      sentAt: now,
    ),
    sender,
  );
}

void main() {
  test('chat settings start off', () {
    final session = CabinSession();
    expect(session.relay.enabled, isFalse);
    expect(session.policy.carrierConfirmed(Transport.wifiLocal), isFalse);
    expect(session.policy.osEnabled(Transport.wifiLocal), isFalse);
    expect(session.policy.allows(Transport.wifiLocal), isFalse);
  });

  test('accepting a scanned personal QR code turns on chat settings and stores a chat request', () async {
    final owner = CabinSession()..acceptGuidelines();
    owner.saveProfile(UserProfile(name: 'Ankit Kumar'));
    final invite = (await owner.preparePersonalQr())!;
    await owner.relay.ensureSigner();

    final scanner = CabinSession()..acceptGuidelines();
    addTearDown(scanner.relay.disposeEngine);
    addTearDown(owner.relay.disposeEngine);
    expect(scanner.relay.enabled, isFalse);
    final room = await scanner.joinFromQr(parseQrInvite(invite.encode())!);
    expect(room, isNotNull);
    expect(scanner.relay.enabled, isTrue);
    expect(scanner.selectedTransport, Transport.wifiLocal);
    expect(scanner.policy.carrierConfirmed(Transport.wifiLocal), isTrue);
    expect(scanner.policy.osEnabled(Transport.wifiLocal), isTrue);
    expect(scanner.relay.requestedRooms, contains(room!.roomHex));
    expect(scanner.relay.approvedPeers[room.roomHex], invite.senderId);
    expect(scanner.relay.storedCount, greaterThan(0));
    await scanner.relay.disposeEngine();
    await owner.relay.disposeEngine();
  });

  test('a chat request becomes a pending request that can be accepted or declined', () async {
    final owner = CabinSession()..acceptGuidelines();
    addTearDown(owner.relay.disposeEngine);
    final room = owner.joinRelayRoom('Chat with Ankit Kumar', 'ABCD-EFGH-JKLM', kind: 'direct')!;
    owner.relay.requestListening = true;
    final requests = <String>[];
    owner.relay.onChatRequest = (room, peer) => requests.add(peer.name);

    final signer = await testSigner(5);
    await owner.relay.receive(await controlFrame(room, chatControlText('request'), 5, 1));
    expect(owner.relay.pendingPeers[room.roomHex]?[signer.senderId]?.name, 'Tanya Jha');
    expect(requests, <String>['Tanya Jha']);
    expect(owner.chats.byId(room.chatId)!.messages, isEmpty);
    expect(owner.relay.enabled, isFalse);

    await owner.acceptChatRequest(room.roomHex, signer.senderId);
    expect(owner.relay.approvedPeers[room.roomHex], signer.senderId);
    expect(owner.relay.enabled, isTrue);
    expect(owner.policy.allows(Transport.wifiLocal), isTrue);
    expect(owner.relay.pendingPeers[room.roomHex] ?? <String, PendingPeer>{}, isEmpty);

    final other = owner.joinRelayRoom('Chat with someone else', 'MN7P-Q2ST-U9WX', kind: 'direct')!;
    final otherSigner = await testSigner(6);
    await owner.relay.receive(await controlFrame(other, chatControlText('request'), 6, 2, name: 'Other person'));
    await owner.declineChatRequest(other.roomHex, otherSigner.senderId);
    expect(owner.relay.isDeclined(other.roomHex, otherSigner.senderId), isTrue);
    expect(owner.relay.approvedPeers.containsKey(other.roomHex), isFalse);

    await owner.relay.receive(await controlFrame(other, 'Hello after decline', 6, 3, name: 'Other person'));
    expect(owner.chats.byId(other.chatId)!.messages, isEmpty);
    await owner.relay.disposeEngine();
  });

  test('the person who scanned learns whether the chat request was accepted', () async {
    final scanner = CabinSession()..acceptGuidelines();
    addTearDown(scanner.relay.disposeEngine);
    final room = scanner.joinRelayRoom('Chat with Ankit Kumar', 'ABCD-EFGH-JKLM', kind: 'direct')!;
    await scanner.relay.ensureSigner();
    await scanner.relay.sendChatRequest(room);
    await scanner.relay.setEnabled(true);

    final ownerSigner = await testSigner(8);
    await scanner.relay.receive(
      await controlFrame(room, chatControlText('accept', to: scanner.relay.localHex), 8, 4, name: 'Ankit Kumar'),
    );
    expect(scanner.relay.approvedPeers[room.roomHex], ownerSigner.senderId);
    expect(scanner.relay.chatRequestStatus, 'Ankit Kumar accepted your chat request for Chat with Ankit Kumar.');
    expect(scanner.chats.byId(room.chatId)!.messages, isEmpty);
    await scanner.relay.disposeEngine();
  });

  testWidgets('declining the safety guidelines blocks the app until it is opened again', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.5;
    addTearDown(tester.view.reset);
    final dir = Directory.systemTemp.createTempSync('aeroverse-decline');
    addTearDown(() => dir.deleteSync(recursive: true));
    final session = CabinSession(storeDir: dir)..restore();
    await tester.pumpWidget(AeroVerseApp(session: session));
    await tester.pumpAndSettle();

    await tester.scrollUntilVisible(
      find.text('Decline the safety guidelines'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.text('Decline the safety guidelines'));
    await tester.pumpAndSettle();

    expect(session.guidelinesDeclined, isTrue);
    expect(session.guidelinesAccepted, isFalse);
    expect(find.text('You declined the safety guidelines.'), findsOneWidget);
    expect(find.text('I accept the safety guidelines'), findsNothing);
    expect(find.text('New chat'), findsNothing);
    expect(find.text('Close AeroVerse'), findsOneWidget);

    session.acceptGuidelines();
    expect(session.guidelinesAccepted, isFalse);

    final reopened = CabinSession(storeDir: dir)..restore();
    expect(reopened.guidelinesDeclined, isFalse);
    expect(reopened.guidelinesAccepted, isFalse);
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(AeroVerseApp(session: reopened));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('I accept the safety guidelines'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('I accept the safety guidelines'), findsOneWidget);
    expect(find.text('Decline the safety guidelines'), findsOneWidget);
    await reopened.relay.disposeEngine();
    await session.relay.disposeEngine();
  });

  testWidgets('a pending chat request opens a dialog with Accept and Decline', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.5;
    addTearDown(tester.view.reset);
    final session = CabinSession()..acceptGuidelines();
    addTearDown(session.relay.disposeEngine);
    final room = session.joinRelayRoom('Chat with Ankit Kumar', 'ABCD-EFGH-JKLM', kind: 'direct')!;
    session.relay.requestListening = true;
    await tester.pumpWidget(AeroVerseApp(session: session));
    await tester.pump();

    final signer = await testSigner(9);
    await session.relay.receive(await controlFrame(room, chatControlText('request'), 9, 5));
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(milliseconds: 500));

    expect(find.text('Tanya Jha wants to chat'), findsOneWidget);
    expect(find.text('Accept'), findsOneWidget);
    expect(find.text('Decline'), findsOneWidget);

    await tester.tap(find.text('Decline'));
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump(const Duration(seconds: 1));
    expect(session.relay.isDeclined(room.roomHex, signer.senderId), isTrue);
    expect(session.relay.approvedPeers.containsKey(room.roomHex), isFalse);
    expect(session.relay.enabled, isFalse);
    expect(find.text('Tanya Jha wants to chat'), findsNothing);
    await tester.pumpWidget(const SizedBox());
    await session.relay.disposeEngine();
  });
}
