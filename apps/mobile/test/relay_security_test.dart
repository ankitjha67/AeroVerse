import 'dart:convert';
import 'dart:typed_data';

import 'package:aeroverse/cabin_session.dart';
import 'package:aeroverse/relay_protocol.dart';
import 'package:flutter_test/flutter_test.dart';

import 'signed_frames.dart';

RelayFrame _frame(RelayRoom room, int number, DateTime now, {String text = 'Cabin message', String name = 'Seat 4C'}) {
  final seconds = now.millisecondsSinceEpoch ~/ 1000;
  return RelayFrame(
    roomId: room.roomId,
    messageId: Uint8List.fromList(List<int>.generate(16, (i) => i == 0 ? number & 0xff : (i == 1 ? number >> 8 : 0xA0 + i))),
    senderId: Uint8List(16),
    hops: relayInitialHops,
    created: seconds,
    expires: seconds + relayLifetime.inSeconds,
    text: text,
    senderName: name,
    sentAt: now,
  );
}

void main() {
  const code = 'ABCD-EFGH-JKLM';

  test('captured packets do not show the message id or sender id', () async {
    final room = RelayRoom.derive('Cabin crew', code, 'chat');
    final now = DateTime.now().toUtc();
    final bytes = await signedTestFrame(room, _frame(room, 7, now, text: 'Private cabin note', name: 'Seat 9F'), 3);
    final decoded = await decodeRelayFrame(room, bytes);
    expect(decoded, isNotNull);
    expect(ascii.decode(bytes.sublist(0, 5)), 'AVRL3');

    final headerIds = hexOf(bytes.sublist(21, 53));
    expect(headerIds, isNot(contains(hexOf(decoded!.messageId))));
    expect(headerIds, isNot(contains(hexOf(decoded.senderId))));
    expect(hexOf(bytes.sublist(21, 37)), isNot(hexOf(decoded.messageId)));
    expect(hexOf(bytes.sublist(37, 53)), isNot(hexOf(decoded.senderId)));

    final wire = utf8.decode(bytes, allowMalformed: true);
    expect(wire, isNot(contains('Private cabin note')));
    expect(wire, isNot(contains('Seat 9F')));

    final again = await encodeRelayFrame(room, decoded);
    expect(hexOf(again.sublist(21, 53)), isNot(hexOf(bytes.sublist(21, 53))));
    final forwarded = await decodeRelayFrame(room, again);
    expect(hexOf(forwarded!.messageId), hexOf(decoded.messageId));
    expect(hexOf(forwarded.senderId), hexOf(decoded.senderId));
  });

  test('changed packets and earlier frame formats are rejected', () async {
    final room = RelayRoom.derive('Cabin crew', code, 'chat');
    final bytes = await signedTestFrame(room, _frame(room, 1, DateTime.now().toUtc()), 4);

    final changedContent = Uint8List.fromList(bytes)..[bytes.length - 1] ^= 0x01;
    expect(await decodeRelayFrame(room, changedContent), isNull);

    final changedHeader = Uint8List.fromList(bytes)..[30] ^= 0x01;
    expect(await decodeRelayFrame(room, changedHeader), isNull);

    final changedHops = Uint8List.fromList(bytes)..[53] = 1;
    expect(await decodeRelayFrame(room, changedHops), isNull);

    for (final old in ['AVRL1', 'AVRL2']) {
      final earlier = Uint8List.fromList(bytes)..setRange(0, 5, old.codeUnits);
      expect(await decodeRelayFrame(room, earlier), isNull);
      expect(roomIdOf(earlier), isNull);
    }

    final otherRoom = RelayRoom.derive('Cabin crew', 'QRST-UVWX-YZ23', 'chat');
    expect(await decodeRelayFrame(otherRoom, bytes), isNull);
  });

  test('a replayed message stays ignored after restart and after it expires', () async {
    var now = DateTime.utc(2026, 12, 21, 8);
    final room = RelayRoom.derive('Cabin crew', code, 'chat');
    final delivered = <RelayDelivery>[];
    final engine = RelayEngine(localId: Uint8List(16)..[0] = 1, allowed: () => true, clock: () => now, onDelivery: delivered.add)
      ..enabled = true;
    engine.rooms.add(room);

    final original = await signedTestFrame(room, _frame(room, 0, now), 5);
    await engine.receive(original);
    expect(delivered, hasLength(1));

    final saved = jsonDecode(jsonEncode(engine.toJson()));
    final restoredDelivered = <RelayDelivery>[];
    final restored = RelayEngine(
      localId: Uint8List(16)..[0] = 1,
      allowed: () => true,
      clock: () => now,
      onDelivery: restoredDelivered.add,
    )..load(saved);
    restored.enabled = true;
    await restored.receive(original);
    expect(restoredDelivered, isEmpty);

    await engine.receive(Uint8List.fromList(original));
    expect(delivered, hasLength(1));

    now = now.add(relayLifetime + const Duration(seconds: 1));
    await engine.receive(original);
    expect(delivered, hasLength(1));

    await engine.disposeEngine();
    await restored.disposeEngine();
  });

  test('copies received at the same time are delivered once', () async {
    final room = RelayRoom.derive('Cabin crew', code, 'chat');
    final delivered = <RelayDelivery>[];
    final engine = RelayEngine(localId: Uint8List(16)..[0] = 1, allowed: () => true, onDelivery: delivered.add)..enabled = true;
    engine.rooms.add(room);
    final bytes = await signedTestFrame(room, _frame(room, 2, DateTime.now().toUtc()), 6);
    await Future.wait(<Future<void>>[
      engine.receive(Uint8List.fromList(bytes)),
      engine.receive(Uint8List.fromList(bytes)),
      engine.receive(Uint8List.fromList(bytes)),
    ]);
    expect(delivered, hasLength(1));
    await engine.disposeEngine();
  });

  test('one sender cannot flood a conversation beyond the per-minute limit', () async {
    final now = DateTime.now().toUtc();
    final room = RelayRoom.derive('Cabin crew', code, 'chat');
    final delivered = <RelayDelivery>[];
    final engine = RelayEngine(localId: Uint8List(16)..[0] = 1, allowed: () => true, clock: () => now, onDelivery: delivered.add)
      ..enabled = true;
    engine.rooms.add(room);
    for (var i = 1; i <= relayMaxIncomingPerSenderPerMinute + 5; i++) {
      await engine.receive(await signedTestFrame(room, _frame(room, i, now), 7));
    }
    expect(delivered, hasLength(relayMaxIncomingPerSenderPerMinute));
    expect(engine.limited, 5);
    expect(engine.status, contains('too many messages'));
    await engine.disposeEngine();
  });

  test('incoming packets for a joined room are limited per minute', () async {
    final now = DateTime.now().toUtc();
    final room = RelayRoom.derive('Cabin crew', code, 'chat');
    final engine = RelayEngine(localId: Uint8List(16)..[0] = 1, allowed: () => true, clock: () => now)..enabled = true;
    engine.rooms.add(room);
    final bytes = await signedTestFrame(room, _frame(room, 3, now), 8);
    final invalid = Uint8List.fromList(bytes)..[bytes.length - 1] ^= 0x01;
    for (var i = 0; i < relayMaxIncomingPerMinute + 3; i++) {
      await engine.receive(invalid);
    }
    expect(engine.limited, 3);
    expect(engine.status, contains('too many packets'));
    await engine.disposeEngine();
  });

  test('weak room codes are refused and generated codes are accepted', () {
    expect(roomCodeProblem(generateRoomCode()), isNull);
    expect(roomCodeProblem(code), isNull);
    expect(roomCodeProblem('ABCD-EFGH'), contains('at least 12'));
    expect(roomCodeProblem('AAAA-AAAA-AAAA'), contains('easy to guess'));
    expect(roomCodeProblem('ABCDEFGHIJKL'), contains('easy to guess'));

    final session = CabinSession()..acceptGuidelines();
    expect(session.joinRelayRoom('Cabin crew', 'ABCD-EFGH'), isNull);
    expect(session.relay.status, contains('at least 12'));
    expect(session.joinRelayRoom('Cabin crew', generateRoomCode()), isNotNull);
  });

  test('a message at the text limit still fits in one frame', () async {
    final room = RelayRoom.derive('Cabin crew', code, 'chat');
    final text = 'x' * relayMaxTextBytes;
    final bytes = await signedTestFrame(room, _frame(room, 9, DateTime.now().toUtc(), text: text, name: 'Passenger with a longer display name'), 9);
    expect(bytes.length, lessThanOrEqualTo(relayMaxFrameBytes));
    expect((await decodeRelayFrame(room, bytes))!.text, text);
  });
}
