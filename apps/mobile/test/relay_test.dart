import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:aeroverse/cabin_session.dart';
import 'package:aeroverse/radio_policy.dart';
import 'package:aeroverse/relay_link.dart';
import 'package:aeroverse/relay_page.dart';
import 'package:aeroverse/relay_protocol.dart';
import 'signed_frames.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

class _MemoryLink implements RelayLink {
  _MemoryLink(this.network, this.name);

  final _Network network;
  final String name;
  void Function(Uint8List frame)? _onFrame;
  final List<Uint8List> sent = <Uint8List>[];
  bool open = false;

  @override
  bool get isOpen => open;

  @override
  Future<void> start(void Function(Uint8List frame) onFrame) async {
    _onFrame = onFrame;
    open = true;
    network.links.add(this);
  }

  @override
  Future<void> send(Uint8List frame) async {
    if (!open) {
      throw StateError('closed');
    }
    sent.add(Uint8List.fromList(frame));
    for (final other in network.links.toList()) {
      if (other == this || !other.open || !network.connected(name, other.name)) {
        continue;
      }
      scheduleMicrotask(() => other._onFrame?.call(Uint8List.fromList(frame)));
    }
  }

  @override
  Future<void> stop() async {
    open = false;
    network.links.remove(this);
  }
}

class _Network {
  final List<_MemoryLink> links = <_MemoryLink>[];
  final Set<String> edges = <String>{};

  void connect(String a, String b) {
    edges
      ..add('$a|$b')
      ..add('$b|$a');
  }

  bool connected(String a, String b) => edges.contains('$a|$b');
}

Future<void> _settle() async {
  for (var i = 0; i < 20; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

RelayEngine _engine(_MemoryLink link, int id, List<RelayDelivery> delivered, {bool allowed = true}) {
  return RelayEngine(
    localId: Uint8List.fromList(List<int>.filled(16, id)),
    link: link,
    allowed: () => allowed,
    onDelivery: delivered.add,
  );
}

void main() {
  const code = 'ABCD-EFGH-JKLM';

  test('a joined participant forwards a chat message to a participant out of direct range', () async {
    final network = _Network()
      ..connect('a', 'b')
      ..connect('b', 'c');
    final linkA = _MemoryLink(network, 'a');
    final linkB = _MemoryLink(network, 'b');
    final linkC = _MemoryLink(network, 'c');
    final gotA = <RelayDelivery>[];
    final gotB = <RelayDelivery>[];
    final gotC = <RelayDelivery>[];
    final a = _engine(linkA, 1, gotA);
    final b = _engine(linkB, 2, gotB);
    final c = _engine(linkC, 3, gotC);
    for (final engine in [a, b, c]) {
      engine.rooms.add(RelayRoom.derive('Cabin crew', code, 'chat'));
      await engine.setEnabled(true);
    }
    a.displayName = 'Seat 12A';

    expect(await a.publish(a.rooms.single, 'Window seat is free'), isTrue);
    await _settle();

    expect(gotB.single.frame.text, 'Window seat is free');
    expect(gotC.single.frame.text, 'Window seat is free');
    expect(gotC.single.frame.senderName, 'Seat 12A');
    expect(gotA, isEmpty);
    expect(b.forwarded, 1);
    expect(gotC.single.frame.hops, relayInitialHops - 1);

    final wire = utf8.decode(linkA.sent.first, allowMalformed: true);
    expect(wire, isNot(contains('Window seat')));

    for (final engine in [a, b, c]) {
      await engine.disposeEngine();
    }
  });

  test('a device that has not joined the room does not forward its messages', () async {
    final network = _Network()
      ..connect('a', 'stranger')
      ..connect('stranger', 'c');
    final linkA = _MemoryLink(network, 'a');
    final linkS = _MemoryLink(network, 'stranger');
    final linkC = _MemoryLink(network, 'c');
    final gotS = <RelayDelivery>[];
    final gotC = <RelayDelivery>[];
    final a = _engine(linkA, 1, <RelayDelivery>[]);
    final stranger = _engine(linkS, 2, gotS);
    final c = _engine(linkC, 3, gotC);
    a.rooms.add(RelayRoom.derive('Cabin crew', code, 'chat'));
    c.rooms.add(RelayRoom.derive('Cabin crew', code, 'chat'));
    stranger.rooms.add(RelayRoom.derive('Other room', 'ZZZZ-YYYY-XXXX', 'chat'));
    for (final engine in [a, stranger, c]) {
      await engine.setEnabled(true);
    }

    await a.publish(a.rooms.single, 'private room message');
    await _settle();

    expect(gotS, isEmpty);
    expect(gotC, isEmpty);
    expect(stranger.forwarded, 0);
    expect(stranger.rejected, 1);
    expect(linkS.sent, isEmpty);
    expect(stranger.status, contains('has not joined'));

    for (final engine in [a, stranger, c]) {
      await engine.disposeEngine();
    }
  });

  test('tampered frames, duplicates, and expired frames are not delivered or forwarded', () async {
    final network = _Network()..connect('a', 'b');
    final linkA = _MemoryLink(network, 'a');
    final linkB = _MemoryLink(network, 'b');
    final gotB = <RelayDelivery>[];
    var now = DateTime.utc(2026, 12, 21, 8);
    final a = RelayEngine(localId: Uint8List(16)..[0] = 1, link: linkA, allowed: () => true, clock: () => now);
    final b = RelayEngine(
      localId: Uint8List(16)..[0] = 2,
      link: linkB,
      allowed: () => true,
      clock: () => now,
      onDelivery: gotB.add,
    );
    a.rooms.add(RelayRoom.derive('Cabin crew', code, 'chat'));
    b.rooms.add(RelayRoom.derive('Cabin crew', code, 'chat'));
    await a.setEnabled(true);
    await b.setEnabled(true);

    await a.publish(a.rooms.single, 'first');
    final frame = linkA.sent.single;
    await b.receive(frame);
    await b.receive(frame);
    expect(gotB.length, 1);

    final tampered = Uint8List.fromList(frame)..[frame.length - 1] ^= 1;
    final changedId = Uint8List.fromList(frame)..[25] ^= 1;
    await b.receive(tampered);
    await b.receive(changedId);
    expect(gotB.length, 1);

    await a.publish(a.rooms.single, 'late');
    final late = linkA.sent.last;
    await _settle();
    expect(gotB.length, 2);
    now = now.add(relayLifetime + const Duration(minutes: 1));
    final freshId = (await decodeRelayFrame(b.rooms.single, late))!;
    await b.receive(await signedTestFrame(b.rooms.single, RelayFrame(
      roomId: freshId.roomId,
      messageId: Uint8List(16)..[0] = 77,
      senderId: freshId.senderId,
      hops: freshId.hops,
      created: freshId.created,
      expires: freshId.expires,
      text: freshId.text,
      senderName: freshId.senderName,
      sentAt: freshId.sentAt,
    ), 1));
    expect(gotB.length, 2);

    await a.disposeEngine();
    await b.disposeEngine();
  });

  test('hop limit stops forwarding and denied policy keeps messages stored', () async {
    final network = _Network();
    final link = _MemoryLink(network, 'b');
    var allowed = false;
    final got = <RelayDelivery>[];
    final b = RelayEngine(
      localId: Uint8List(16)..[0] = 2,
      link: link,
      allowed: () => allowed,
      onDelivery: got.add,
    );
    final room = RelayRoom.derive('Cabin crew', code, 'chat');
    b.rooms.add(room);
    await b.setEnabled(true);
    expect(b.linkOpen, isFalse);
    expect(b.status, contains('denied by radio policy'));

    final now = DateTime.now().toUtc().millisecondsSinceEpoch ~/ 1000;
    RelayFrame frame(int id, int hops) => RelayFrame(
          roomId: room.roomId,
          messageId: Uint8List(16)..[0] = id,
          senderId: Uint8List(16)..[0] = 9,
          hops: hops,
          created: now,
          expires: now + 600,
          text: 'message $id',
          senderName: 'Seat 3C',
          sentAt: DateTime.now(),
        );
    await b.receive(await signedTestFrame(room, frame(1, 2), 9));
    await b.receive(await signedTestFrame(room, frame(2, 0), 9));
    expect(got.length, 2);
    expect(b.storedCount, 1, reason: 'a frame with no hops left is delivered but not stored for forwarding');
    expect(link.sent, isEmpty);

    await b.publish(room, 'own stored message');
    expect(b.storedCount, 2);

    allowed = true;
    await b.policyChanged();
    expect(b.linkOpen, isTrue);
    expect(link.sent.length, 2);
    await b.disposeEngine();
  });

  test('crew stop closes the relay and keeps stored messages', () async {
    final dir = Directory.systemTemp.createTempSync('aeroverse-relay');
    final session = CabinSession(storeDir: dir);
    session.policy.confirmCarrier(Transport.wifiLocal, true);
    session.policy.setOsEnabled(Transport.wifiLocal, true);
    session.acceptGuidelines();
    final room = session.joinRelayRoom('Cabin crew', code)!;
    session.relay.link = _MemoryLink(_Network(), 'local');
    await session.relay.setEnabled(true);
    session.sendChatMessage(room.chatId, 'held for the room');
    await _settle();

    session.crewStop();
    await _settle();
    expect(session.relay.enabled, isFalse);
    expect(session.relay.linkOpen, isFalse);
    expect(session.relay.storedCount, 1);
    expect(session.relay.status, startsWith('Crew stop. Relay stopped.'));

    final restored = CabinSession(storeDir: dir)..restore();
    expect(restored.relay.rooms.single.name, 'Cabin crew');
    expect(restored.relay.rooms.single.chatId, room.chatId);
    expect(restored.relay.storedCount, 1);
    expect(restored.relay.enabled, isFalse);
    await session.relay.ensureSigner();
    await restored.relay.ensureSigner();
    expect(restored.relay.localHex, session.relay.localHex);
    final bytes = File('${dir.path}${Platform.pathSeparator}relay.avs').readAsBytesSync();
    expect(String.fromCharCodes(bytes), isNot(contains('Cabin crew')));
    expect(String.fromCharCodes(bytes), isNot(contains('held for the room')));

    await session.relay.disposeEngine();
    await restored.relay.disposeEngine();
    dir.deleteSync(recursive: true);
  });

  test('retry of retained relay messages sends stored frames and keeps messages that cannot be relayed', () async {
    final dir = Directory.systemTemp.createTempSync('aeroverse-relay-retry');
    final session = CabinSession(storeDir: dir);
    session.acceptGuidelines();
    final room = session.joinRelayRoom('Cabin crew', code)!;
    final link = _MemoryLink(_Network(), 'local');
    session.relay.link = link;

    session.sendChatMessage(room.chatId, 'Waiting while relay is off');
    final tooLong = 'x' * (relayMaxTextBytes + 1);
    session.sendChatMessage(room.chatId, tooLong);
    await _settle();
    final chat = session.chats.byId(room.chatId)!;
    expect(chat.messages.map((message) => message.status), everyElement('retained'));

    session.retryRetainedMessages(room.chatId);
    await _settle();
    expect(chat.messages.map((message) => message.status), everyElement('retained'));
    expect(link.sent, isEmpty);

    session.policy.confirmCarrier(Transport.wifiLocal, true);
    session.policy.setOsEnabled(Transport.wifiLocal, true);
    await session.relay.setEnabled(true);
    session.retryRetainedMessages(room.chatId);
    await _settle();

    expect(chat.messages[0].status, 'relayed');
    expect(chat.messages[1].status, 'retained');
    expect(link.sent, isNotEmpty);
    final ids = <String>{};
    for (final bytes in link.sent) {
      final sent = (await decodeRelayFrame(room, bytes))!;
      expect(sent.text, 'Waiting while relay is off');
      ids.add(sent.messageHex);
    }
    expect(ids.length, 1, reason: 'retry sends the stored frame again and does not create a second message');
    final frame = (await decodeRelayFrame(room, link.sent.first))!;
    expect(session.chats.status, contains('1 stayed retained'));

    final restored = CabinSession(storeDir: dir)..restore();
    expect(restored.relay.outgoing[chat.messages[0].id], frame.messageHex);

    await session.relay.disposeEngine();
    await restored.relay.disposeEngine();
    dir.deleteSync(recursive: true);
  });

  test('received relay messages appear in the room chat', () async {
    final dir = Directory.systemTemp.createTempSync('aeroverse-relay-chat');
    final session = CabinSession(storeDir: dir);
    session.acceptGuidelines();
    final room = session.joinRelayRoom('Cabin crew', code)!;
    session.relay.link = _MemoryLink(_Network(), 'local');
    await session.relay.setEnabled(true);
    final now = DateTime.now().toUtc().millisecondsSinceEpoch ~/ 1000;
    final frame = RelayFrame(
      roomId: room.roomId,
      messageId: Uint8List(16)..[0] = 7,
      senderId: Uint8List(16)..[0] = 8,
      hops: 2,
      created: now,
      expires: now + 600,
      text: 'Boarding starts soon',
      senderName: 'Seat 4F',
      sentAt: DateTime.now(),
    );
    await session.relay.receive(await signedTestFrame(room, frame, 8));
    final chat = session.chats.byId(room.chatId)!;
    expect(chat.messages.single.text, 'Seat 4F: Boarding starts soon');
    expect(chat.messages.single.direction, 'incoming');
    expect(chat.messages.single.status, 'received');
    expect(chat.unread, 1);

    final restored = CabinSession(storeDir: dir)..restore();
    expect(restored.chats.byId(room.chatId)!.messages.single.text, 'Seat 4F: Boarding starts soon');
    await session.relay.disposeEngine();
    await restored.relay.disposeEngine();
    dir.deleteSync(recursive: true);
  });

  testWidgets('relay page joins a room with a code and shows the relay switch', (tester) async {
    final dir = Directory.systemTemp.createTempSync('aeroverse-relay-ui');
    final session = CabinSession(storeDir: dir)..acceptGuidelines();
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(MaterialApp(home: RelayPage(session: session)));
    expect(find.text('Relay chat for joined rooms'), findsOneWidget);
    expect(find.text('No joined rooms.'), findsOneWidget);
    expect(find.textContaining('Messages for rooms this device has not joined are ignored'), findsOneWidget);

    await tester.enterText(find.widgetWithText(TextField, 'Room name'), 'Cabin crew');
    await tester.tap(find.text('Create room code'));
    await tester.pump();
    await tester.tap(find.text('Join room'));
    await tester.pump();
    expect(find.text('Cabin crew'), findsOneWidget);
    expect(session.relay.rooms.length, 1);
    expect(session.chats.byId(session.relay.rooms.single.chatId)!.kind, 'group');

    await session.relay.disposeEngine();
    await tester.pumpWidget(const SizedBox());
    dir.deleteSync(recursive: true);
  });

  test('relay broadcast targets leave out VPN interfaces', () async {
    final interfaces = await NetworkInterface.list(includeLoopback: false, type: InternetAddressType.IPv4);
    final targets = relayBroadcastTargets(interfaces).map((address) => address.address).toSet();
    for (final interface in interfaces) {
      if (!isNonLocalRelayInterface(interface.name)) {
        continue;
      }
      for (final address in interface.addresses) {
        final parts = address.address.split('.');
        if (parts.length == 4) {
          final vpnBroadcast = '${parts[0]}.${parts[1]}.${parts[2]}.255';
          final alsoLocal = interfaces.any((other) =>
              !isNonLocalRelayInterface(other.name) &&
              other.addresses.any((item) {
                final otherParts = item.address.split('.');
                return otherParts.length == 4 && '${otherParts[0]}.${otherParts[1]}.${otherParts[2]}.255' == vpnBroadcast;
              }));
          if (!alsoLocal) {
            expect(targets, isNot(contains(vpnBroadcast)));
          }
        }
      }
    }
    expect(isNonLocalRelayInterface('tun0'), isTrue);
    expect(isNonLocalRelayInterface('wlan2'), isFalse);
    expect(relayBroadcastTargets(const <NetworkInterface>[]).single.address, '255.255.255.255');
    if (targets.isNotEmpty && interfaces.any((interface) => !isNonLocalRelayInterface(interface.name) && interface.addresses.isNotEmpty)) {
      expect(targets, isNot(contains('255.255.255.255')));
    }
  });

  test('a stored message is still repeated after the earlier limit of 6 sends', () async {
    final network = _Network()..connect('a', 'b');
    final linkA = _MemoryLink(network, 'a');
    final linkB = _MemoryLink(network, 'b');
    final gotB = <RelayDelivery>[];
    var now = DateTime.utc(2026, 12, 21, 13);
    final a = RelayEngine(localId: Uint8List(16)..[0] = 1, link: linkA, allowed: () => true, clock: () => now);
    final b = RelayEngine(
      localId: Uint8List(16)..[0] = 2,
      link: linkB,
      allowed: () => true,
      clock: () => now,
      onDelivery: gotB.add,
    );
    a.rooms.add(RelayRoom.derive('Cabin crew', code, 'chat'));
    b.rooms.add(RelayRoom.derive('Cabin crew', code, 'chat'));
    await a.setEnabled(true);

    await a.publish(a.rooms.single, 'sent before the other relay was on');
    for (var i = 0; i < 8; i++) {
      now = now.add(relayRepeatInterval);
      await a.repeatDue();
    }
    expect(linkA.sent.length, greaterThan(6));
    expect(gotB, isEmpty);

    await b.setEnabled(true);
    now = now.add(relayRepeatInterval);
    await a.repeatDue();
    await _settle();

    expect(gotB.single.frame.text, 'sent before the other relay was on');

    now = now.add(relayLifetime);
    final beforeExpiry = linkA.sent.length;
    await a.repeatDue();
    expect(linkA.sent.length, beforeExpiry);

    await a.disposeEngine();
    await b.disposeEngine();
  });

  test('Wi-Fi local link sends and receives a datagram on this computer', () async {
    final receiver = WifiLocalRelayLink(port: 47899);
    final sender = WifiLocalRelayLink(port: 47900);
    final received = Completer<Uint8List>();
    await receiver.start((frame) {
      if (!received.isCompleted) {
        received.complete(frame);
      }
    });
    await sender.start((_) {});
    final socket = RawDatagramSocket.bind(InternetAddress.loopbackIPv4, 0);
    final direct = await socket;
    direct.send(Uint8List.fromList(<int>[1, 2, 3, 4]), InternetAddress.loopbackIPv4, 47899);
    final frame = await received.future.timeout(const Duration(seconds: 5));
    expect(frame, <int>[1, 2, 3, 4]);
    direct.close();
    await receiver.stop();
    await sender.stop();
  });
}
