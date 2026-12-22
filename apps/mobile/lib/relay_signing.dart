import 'dart:convert';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';
import 'package:cryptography/dart.dart';

import 'sha256.dart';

final DartEd25519 relaySignatureAlgorithm = DartEd25519();

/// Sender id bound to an Ed25519 public key: the first 16 bytes of its SHA-256.
String senderIdForPublicKey(List<int> publicKey) => hexOfBytes(sha256Bytes(publicKey).sublist(0, 16));

String hexOfBytes(List<int> bytes) => bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();

Uint8List bytesFromHex(String hex) {
  if (hex.length.isOdd || !RegExp(r'^[0-9a-f]*$').hasMatch(hex)) {
    throw const FormatException('hex rejected');
  }
  return Uint8List.fromList(<int>[
    for (var i = 0; i < hex.length; i += 2) int.parse(hex.substring(i, i + 2), radix: 16),
  ]);
}

/// A device signing identity for relay messages.
class RelaySigner {
  RelaySigner._(this.seed, this.keyPair, this.publicKey);

  final Uint8List seed;
  final SimpleKeyPairData keyPair;
  final Uint8List publicKey;

  late final String senderId = senderIdForPublicKey(publicKey);
  String get publicKeyHex => hexOfBytes(publicKey);

  static Future<RelaySigner> fromSeed(List<int> seed) async {
    if (seed.length != 32) {
      throw ArgumentError('Signing seed must have 32 bytes.');
    }
    final pair = await relaySignatureAlgorithm.newKeyPairFromSeed(seed) as SimpleKeyPairData;
    final publicKey = await pair.extractPublicKey();
    return RelaySigner._(Uint8List.fromList(seed), pair, Uint8List.fromList(publicKey.bytes));
  }

  Future<Uint8List> sign(List<int> message) async {
    final signature = await relaySignatureAlgorithm.sign(message, keyPair: keyPair);
    return Uint8List.fromList(signature.bytes);
  }
}

Future<bool> verifyRelaySignature(List<int> message, List<int> signature, List<int> publicKey) async {
  if (signature.length != 64 || publicKey.length != 32) {
    return false;
  }
  try {
    return await relaySignatureAlgorithm.verify(
      message,
      signature: Signature(
        signature,
        publicKey: SimplePublicKey(publicKey, type: KeyPairType.ed25519),
      ),
    );
  } catch (_) {
    return false;
  }
}

/// Length-prefixed encoding so different field splits cannot produce the same signed bytes.
Uint8List canonicalSignedBytes(List<List<int>> fields) {
  final out = BytesBuilder(copy: false)..add(utf8.encode('aeroverse-relay-signature-v2'));
  for (final field in fields) {
    final length = ByteData(4)..setUint32(0, field.length);
    out
      ..add(length.buffer.asUint8List())
      ..add(field);
  }
  return out.takeBytes();
}

String fingerprintOf(String publicKeyHex) {
  try {
    final digest = hexOfBytes(sha256Bytes(bytesFromHex(publicKeyHex))).substring(0, 16).toUpperCase();
    return <String>[
      for (var i = 0; i < digest.length; i += 4) digest.substring(i, i + 4),
    ].join(' ');
  } catch (_) {
    return 'Unavailable';
  }
}
