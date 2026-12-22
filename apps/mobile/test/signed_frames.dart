import 'dart:typed_data';

import 'package:aeroverse/relay_protocol.dart';
import 'package:aeroverse/relay_signing.dart';

final Map<int, Future<RelaySigner>> _signers = <int, Future<RelaySigner>>{};

/// Stable test signing identity for a sender number.
Future<RelaySigner> testSigner(int sender) {
  return _signers.putIfAbsent(sender, () => RelaySigner.fromSeed(Uint8List(32)..[0] = sender));
}

/// Encodes [frame] signed by the test identity [sender], with the sender id of that identity.
Future<Uint8List> signedTestFrame(RelayRoom room, RelayFrame frame, int sender) async {
  final signer = await testSigner(sender);
  final signed = RelayFrame(
    roomId: frame.roomId,
    messageId: frame.messageId,
    senderId: bytesFromHex(signer.senderId),
    hops: frame.hops,
    created: frame.created,
    expires: frame.expires,
    text: frame.text,
    senderName: frame.senderName,
    sentAt: frame.sentAt,
  );
  return encodeRelayFrame(room, signed, signer: signer);
}
