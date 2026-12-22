import 'dart:async';
import 'dart:typed_data';

import 'package:aeroverse/cabin_session.dart';
import 'package:aeroverse/relay_protocol.dart';
import 'package:flutter_test/flutter_test.dart';

import 'signed_frames.dart';

class _Link implements RelayLink {
  _Link(this.network, this.name);

  final _Network network;
  final String name;
  void Function(Uint8List frame)? onFrame;
  final List<Uint8List> sent = <Uint8List>[];
  bool open = false;

  @override
  bool get isOpen => open;

  @override
  Future<void> start(void Function(Uint8List frame) onFrame) async {
    this.onFrame = onFrame;
    open = true;
    if (!network.links.contains(this)) {
      network.links.add(this);
    }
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
      final copy = Uint8List.fromList(frame);
      scheduleMicrotask(() => other.onFrame?.call(copy));
    }
  }

  @override
  Future<void> stop() async {
    open = false;
    network.links.remove(this);
  }
}

class _Network {
  final List<_Link> links = <_Link>[];
  final Set<String> edges = <String>{};

  void connect(String a, String b) {
    edges
      ..add('$a|$b')
      ..add('$b|$a');
  }

  bool connected(String a, String b) => edges.contains('$a|$b');
}

Future<void> settle() async {
  for (var i = 0; i < 30; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

Future<Uint8List> requestFrame(RelayRoom room, int sender, int id) async {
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
      text: chatControlText('request'),
      senderName: 'Request sender',
      sentAt: now,
    ),
    sender,
  );
}

void main() {
  test('a joined participant passes a chat request on to another joined participant', () async {
    const code = 'Q7MX-4KTP-9RWD';
    final network = _Network()
      ..connect('a', 'b')
      ..connect('b', 'c');
    final linkA = _Link(network, 'a');
    final linkB = _Link(network, 'b');
    final linkC = _Link(network, 'c');
    final a = RelayEngine(localId: Uint8List(16)..[0] = 1, link: linkA, allowed: () => true);
    final b = RelayEngine(localId: Uint8List(16)..[0] = 2, link: linkB, allowed: () => true);
    final c = RelayEngine(localId: Uint8List(16)..[0] = 3, link: linkC, allowed: () => true);
    final room = RelayRoom.derive('Family group', code, 'chat');
    for (final engine in [a, b, c]) {
      engine.rooms.add(room);
      await engine.ensureSigner();
      await engine.setEnabled(true);
    }
    final requests = <String>[];
    c.onChatRequest = (room, peer) => requests.add(peer.name);

    await a.sendChatRequest(room);
    await settle();

    expect(b.waitingRequests().map((item) => item.peer.name), contains('AeroVerse user'));
    expect(c.waitingRequests().map((item) => item.peer.name), contains('AeroVerse user'));
    expect(requests, contains('AeroVerse user'));
    expect(c.chatsEmpty, isTrue);

    for (final engine in [a, b, c]) {
      await engine.disposeEngine();
    }
  });

  test('a chat request from a device that has not joined the room is not passed on', () async {
    const code = 'Q7MX-4KTP-9RWD';
    final network = _Network()
      ..connect('a', 'b')
      ..connect('b', 'c');
    final linkB = _Link(network, 'b');
    final linkC = _Link(network, 'c');
    final b = RelayEngine(localId: Uint8List(16)..[0] = 2, link: linkB, allowed: () => true);
    final c = RelayEngine(localId: Uint8List(16)..[0] = 3, link: linkC, allowed: () => true);
    final joined = RelayRoom.derive('Family group', code, 'chat');
    final other = RelayRoom.derive('Other group', 'Z3NH-8WLC-5JQA', 'other');
    b.rooms.add(joined);
    c.rooms.add(joined);
    await b.setEnabled(true);
    await c.setEnabled(true);
    c.requestListening = true;

    await b.receive(await requestFrame(other, 4, 21));
    await settle();
    expect(c.waitingRequests(), isEmpty);
    expect(linkB.sent, isEmpty);

    await b.disposeEngine();
    await c.disposeEngine();
  });

  test('leaving a conversation removes its chat request state', () {
    final session = CabinSession()..acceptGuidelines();
    final room = session.joinRelayRoom('Family group', 'Q7MX-4KTP-9RWD')!;
    session.relay.requestedRooms.add(room.roomHex);
    session.relay.expectedPeers[room.roomHex] = 'abc';
    session.deleteChat(room.chatId);
    expect(session.relay.requestedRooms, isEmpty);
    expect(session.relay.expectedPeers, isEmpty);
    expect(session.relay.rooms, isEmpty);
  });
}

extension on RelayEngine {
  bool get chatsEmpty => received == 0;
}
