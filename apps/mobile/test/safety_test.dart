import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:aeroverse/cabin_session.dart';
import 'package:aeroverse/relay_protocol.dart';
import 'package:aeroverse/relay_signing.dart';
import 'signed_frames.dart';
import 'package:aeroverse/safety_page.dart';
import 'package:aeroverse/store_location.dart';
import 'package:aeroverse/sha256.dart';
import 'package:aeroverse/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

RelayFrame _frame(RelayRoom room, {required int message, required int sender, required String text, String name = 'Seat 9C'}) {
  final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
  return RelayFrame(
    roomId: room.roomId,
    messageId: Uint8List(16)..[0] = message,
    senderId: Uint8List(16)..[0] = sender,
    hops: 2,
    created: now,
    expires: now + 600,
    text: text,
    senderName: name,
    sentAt: DateTime.now(),
  );
}

void main() {
  const code = 'ABCD-EFGH-JKLM';

  test('joining a relay conversation requires accepting the safety guidelines', () {
    final session = CabinSession();
    expect(session.joinRelayRoom('Cabin crew', code), isNull);
    expect(session.relay.status, 'Accept the safety guidelines before joining a conversation.');
    session.acceptGuidelines();
    final direct = session.joinRelayRoom('Seat 12A', code, kind: 'direct')!;
    expect(session.chats.byId(direct.chatId)!.kind, 'direct');
    expect(session.relay.status, contains('Share its code only with the person'));
  });

  test('relay messages stay retained until guidelines are accepted and blocked conversations refuse sending', () async {
    final session = CabinSession()..acceptGuidelines();
    final room = session.joinRelayRoom('Cabin crew', code)!;
    session.withdrawGuidelines();
    final kept = session.sendChatMessage(room.chatId, 'hello')!;
    expect(kept.status, 'retained');
    expect(session.chats.status, 'Accept the safety guidelines before sending in a relay conversation. Message retained.');
    session.retryRetainedMessages(room.chatId);
    expect(kept.status, 'retained');

    session.acceptGuidelines();
    session.setChatBlocked(room.chatId, true);
    final blocked = session.sendChatMessage(room.chatId, 'again')!;
    expect(blocked.status, 'retained');
    expect(session.chats.status, 'This conversation is blocked. Message retained.');
    await session.relay.disposeEngine();
  });

  test('blocked sender messages are hidden and not forwarded, and muted senders do not add unread', () async {
    final session = CabinSession()..acceptGuidelines();
    final room = session.joinRelayRoom('Cabin crew', code)!;
    await session.relay.setEnabled(true);
    await session.relay.receive(await signedTestFrame(room, _frame(room, message: 1, sender: 8, text: 'First message'), 8));
    final chat = session.chats.byId(room.chatId)!;
    final first = chat.messages.single;
    final sender = session.messageSenders[first.id]!;
    expect(sender.senderName, 'Seat 9C');
    expect(chat.unread, 1);

    session.setSenderMuted(sender.senderId, sender.senderName, true);
    await session.relay.receive(await signedTestFrame(room, _frame(room, message: 2, sender: 8, text: 'Second message'), 8));
    expect(chat.messages.length, 2);
    expect(chat.unread, 1);

    final forwardedBefore = session.relay.forwarded;
    session.blockSender(sender.senderId, sender.senderName);
    expect(session.isMessageHidden(first), isTrue);
    await session.relay.receive(await signedTestFrame(room, _frame(room, message: 3, sender: 8, text: 'Third message'), 8));
    expect(chat.messages.length, 2);
    expect(session.relay.forwarded, forwardedBefore);
    expect(session.relay.status, 'Ignored a message from a blocked sender. It was not shown or forwarded.');

    await session.relay.receive(await signedTestFrame(room, _frame(room, message: 4, sender: 9, text: 'Other sender', name: 'Seat 2A'), 9));
    expect(chat.messages.length, 3);
    await session.relay.disposeEngine();
  });

  test('reports keep evidence after deletion, export with a digest, and restore encrypted', () async {
    final dir = Directory.systemTemp.createTempSync('aeroverse-safety');
    addTearDown(() => dir.deleteSync(recursive: true));
    final session = CabinSession(storeDir: dir)..acceptGuidelines();
    final room = session.joinRelayRoom('Cabin crew', code)!;
    await session.relay.setEnabled(true);
    await session.relay.receive(await signedTestFrame(room, _frame(room, message: 5, sender: 8, text: 'Threatening text'), 8));
    final chat = session.chats.byId(room.chatId)!;
    final message = chat.messages.single;

    final report = session.reportMessage(
      chat.id,
      message.id,
      reason: 'Threat or violence',
      details: 'Sent during boarding',
      blockSenderToo: true,
    )!;
    expect(report.senderName, 'Seat 9C');
    expect(report.senderId, isNotEmpty);
    expect(report.blockedSender, isTrue);
    expect(session.blockedSenders.values, contains('Seat 9C'));

    session.deleteChatMessage(chat.id, message.id);
    expect(report.messageText, contains('Threatening text'));

    final exported = session.exportSafetyReport(report.id);
    expect(exported, contains('Threatening text'));
    expect(exported, contains('SHA-256 checksum of the evidence above: ${sha256Hex(utf8.encode(report.evidenceBody()))}'));
    expect(report.signatureVerified, isTrue);
    expect(
      await verifyRelaySignature(
        bytesFromHex(report.signedBytes),
        bytesFromHex(report.signature),
        bytesFromHex(report.senderPublicKey),
      ),
      isTrue,
    );
    expect(senderIdForPublicKey(bytesFromHex(report.senderPublicKey)), report.senderId);
    expect(exported, contains('does not by itself prove who used that device'));
    final file = File('${dir.path}${Platform.pathSeparator}safety-report-${report.id}.txt');
    expect(file.readAsStringSync(), exported);

    final stored = File('${dir.path}${Platform.pathSeparator}safety.avs').readAsBytesSync();
    expect(utf8.decode(stored, allowMalformed: true), isNot(contains('Threatening text')));

    final restored = CabinSession(storeDir: dir)..restore();
    expect(restored.guidelinesAccepted, isTrue);
    expect(restored.safetyReports.single.messageText, contains('Threatening text'));
    expect(restored.safetyReports.single.digest, report.digest);
    expect(restored.blockedSenders.values, contains('Seat 9C'));
    expect(restored.messageSenders[message.id]!.senderName, 'Seat 9C');
    await session.relay.disposeEngine();
    await restored.relay.disposeEngine();
  });

  test('sending more than 30 messages in a minute keeps later messages retained', () {
    final session = CabinSession();
    final chat = session.createChat('Notes', 'direct')!;
    for (var i = 0; i < CabinSession.maxMessagesPerMinute; i++) {
      session.sendChatMessage(chat.id, 'message $i');
    }
    final extra = session.sendChatMessage(chat.id, 'one more')!;
    expect(extra.status, 'retained');
    expect(session.chats.status, 'Too many messages in one minute. Message retained. Wait before sending again.');
  });

  test('a frame whose sender id claims another signing key is rejected', () async {
    final room = RelayRoom.derive('Cabin crew', code, 'chat');
    final victim = await testSigner(8);
    final impostor = await testSigner(9);
    final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    final forged = RelayFrame(
      roomId: room.roomId,
      messageId: Uint8List(16)..[0] = 21,
      senderId: bytesFromHex(victim.senderId),
      hops: 2,
      created: now,
      expires: now + 600,
      text: 'Pretending to be Seat 9C',
      senderName: 'Seat 9C',
      sentAt: DateTime.now(),
    );
    final bytes = await encodeRelayFrame(
      room,
      RelayFrame(
        roomId: forged.roomId,
        messageId: forged.messageId,
        senderId: forged.senderId,
        hops: forged.hops,
        created: forged.created,
        expires: forged.expires,
        text: forged.text,
        senderName: forged.senderName,
        sentAt: forged.sentAt,
        publicKey: impostor.publicKey,
        signature: await impostor.sign(forged.signedBytes(impostor.publicKey)),
      ),
    );
    expect(await decodeRelayFrame(room, bytes), isNull);

    final genuine = await signedTestFrame(room, forged, 8);
    final decoded = await decodeRelayFrame(room, genuine);
    expect(decoded, isNotNull);
    expect(hexOf(decoded!.senderId), victim.senderId);

    final unsigned = Uint8List.fromList(genuine)..setRange(0, 5, 'AVRL1'.codeUnits);
    expect(await decodeRelayFrame(room, unsigned), isNull);
  });

  test('individual conversation holds messages until the person is approved and ignores other senders', () async {
    final session = CabinSession()..acceptGuidelines();
    final room = session.joinRelayRoom('Seat 12A', code, kind: 'direct')!;
    await session.relay.setEnabled(true);
    final chat = session.chats.byId(room.chatId)!;

    await session.relay.receive(await signedTestFrame(room, _frame(room, message: 31, sender: 8, text: 'Hello from 9C'), 8));
    expect(chat.messages, isEmpty);
    expect(session.relay.pendingPeers[room.roomHex]!.values.single.name, 'Seat 9C');
    expect(session.relay.forwarded, 0);

    final peer = (await testSigner(8)).senderId;
    await session.relay.approvePeer(room.roomHex, peer);
    expect(chat.messages.single.text, 'Seat 9C: Hello from 9C');

    await session.relay.receive(await signedTestFrame(room, _frame(room, message: 32, sender: 9, text: 'Third person', name: 'Seat 2A'), 9));
    expect(chat.messages.length, 1);
    expect(session.relay.status, contains('someone other than the approved person'));

    await session.relay.receive(await signedTestFrame(room, _frame(room, message: 33, sender: 8, text: 'Still here'), 8));
    expect(chat.messages.length, 2);
    await session.relay.disposeEngine();
  });

  test('deleting a relay chat leaves its room so it stops forwarding', () {
    final session = CabinSession()..acceptGuidelines();
    final room = session.joinRelayRoom('Seat 12A', code, kind: 'direct')!;
    expect(session.relay.isDirectRoom(room.roomHex), isTrue);
    session.deleteChat(room.chatId);
    expect(session.relay.rooms, isEmpty);
    expect(session.relay.isDirectRoom(room.roomHex), isFalse);
  });

  test('blocked conversation messages are not delivered or forwarded', () async {
    final session = CabinSession()..acceptGuidelines();
    final room = session.joinRelayRoom('Cabin crew', code)!;
    await session.relay.setEnabled(true);
    session.setChatBlocked(room.chatId, true);
    await session.relay.receive(await signedTestFrame(room, _frame(room, message: 41, sender: 8, text: 'Unwanted'), 8));
    expect(session.chats.byId(room.chatId)!.messages, isEmpty);
    expect(session.relay.forwarded, 0);
    expect(session.relay.storedCount, 0);
    expect(session.relay.status, contains('blocked conversation'));
    await session.relay.disposeEngine();
  });

  test('signing key and approved person restore after restart', () async {
    final dir = Directory.systemTemp.createTempSync('aeroverse-signing');
    addTearDown(() => dir.deleteSync(recursive: true));
    final session = CabinSession(storeDir: dir)..acceptGuidelines();
    session.restore();
    await session.relay.ensureSigner();
    final room = session.joinRelayRoom('Seat 12A', code, kind: 'direct')!;
    final peer = (await testSigner(8)).senderId;
    await session.relay.approvePeer(room.roomHex, peer);
    session.saveRelaySettings();
    final local = session.relay.localHex;

    final restored = CabinSession(storeDir: dir)..restore();
    await restored.relay.ensureSigner();
    expect(restored.relay.localHex, local);
    expect(restored.relay.isDirectRoom(room.roomHex), isTrue);
    expect(restored.relay.approvedPeers[room.roomHex], peer);
    await session.relay.disposeEngine();
    await restored.relay.disposeEngine();
  });

  test('store files in the cache location move to the persistent location with their key', () {
    final root = Directory.systemTemp.createTempSync('aeroverse-location');
    addTearDown(() => root.deleteSync(recursive: true));
    final cache = Directory('${root.path}${Platform.pathSeparator}code_cache')..createSync();
    final legacy = Directory('${cache.path}${Platform.pathSeparator}aeroverse-store')..createSync();
    File('${legacy.path}${Platform.pathSeparator}store.key').writeAsBytesSync(List<int>.filled(32, 7));
    File('${legacy.path}${Platform.pathSeparator}safety.avs').writeAsStringSync('encrypted report');

    final target = aeroverseStoreDirectory(temp: cache, android: true);
    expect(target.path, '${root.path}${Platform.pathSeparator}no_backup${Platform.pathSeparator}aeroverse-store');
    expect(File('${target.path}${Platform.pathSeparator}store.key').readAsBytesSync(), List<int>.filled(32, 7));
    expect(File('${target.path}${Platform.pathSeparator}safety.avs').readAsStringSync(), 'encrypted report');
    expect(File('${legacy.path}${Platform.pathSeparator}safety.avs').existsSync(), isFalse);

    final again = aeroverseStoreDirectory(temp: cache, android: true);
    expect(File('${again.path}${Platform.pathSeparator}safety.avs').readAsStringSync(), 'encrypted report');
  });

  test('iOS store files are kept in Application Support instead of the temporary directory', () {
    final root = Directory.systemTemp.createTempSync('aeroverse-ios-location');
    addTearDown(() => root.deleteSync(recursive: true));
    final cache = Directory('${root.path}${Platform.pathSeparator}tmp')..createSync();
    final legacy = Directory('${cache.path}${Platform.pathSeparator}aeroverse-store')..createSync();
    File('${legacy.path}${Platform.pathSeparator}store.key').writeAsBytesSync(List<int>.filled(32, 9));
    File('${legacy.path}${Platform.pathSeparator}chats.avs').writeAsStringSync('encrypted chats');

    final target = aeroverseStoreDirectory(temp: cache, android: false, ios: true);
    final sep = Platform.pathSeparator;
    expect(
      target.path,
      '${root.path}${sep}Library${sep}Application Support${sep}aeroverse-store',
    );
    expect(File('${target.path}${sep}store.key').readAsBytesSync(), List<int>.filled(32, 9));
    expect(File('${target.path}${sep}chats.avs').readAsStringSync(), 'encrypted chats');
    expect(File('${legacy.path}${sep}chats.avs').existsSync(), isFalse);
  });

  testWidgets('safety page shows guidelines and records acceptance', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final session = CabinSession();
    await tester.pumpWidget(MaterialApp(theme: AeroTheme.light(), home: SafetyPage(session: session)));
    expect(find.text('Safety guidelines'), findsOneWidget);
    expect(find.textContaining('Crew instructions always come first.'), findsOneWidget);
    await tester.tap(find.text('I accept the safety guidelines'));
    await tester.pump();
    expect(session.guidelinesAccepted, isTrue);
    expect(find.text('You accepted the safety guidelines.'), findsOneWidget);
    expect(find.text('No blocked senders.'), findsOneWidget);
  });
}
