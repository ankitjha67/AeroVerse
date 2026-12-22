import 'dart:convert';

import 'relay_protocol.dart';
import 'relay_signing.dart';
import 'user_profile.dart';

const String roomQrPrefix = 'AVROOM1';
const String personalQrPrefix = 'AVUSER1';
const int qrPayloadMaxBytes = 1200;

/// Invitation carried by a room QR code or a personal QR code.
class QrInvite {
  const QrInvite({
    required this.personal,
    required this.roomName,
    required this.code,
    required this.kind,
    this.personName = '',
    this.publicKey = '',
  });

  final bool personal;
  final String roomName;
  final String code;
  final String kind;
  final String personName;

  /// Signing public key of the person whose personal QR code this is.
  final String publicKey;

  String get fingerprint => publicKey.isEmpty ? '' : fingerprintOf(publicKey);

  String get senderId {
    if (publicKey.isEmpty) {
      return '';
    }
    try {
      return senderIdForPublicKey(bytesFromHex(publicKey));
    } catch (_) {
      return '';
    }
  }

  String encode() {
    if (personal) {
      return '$personalQrPrefix\n${jsonEncode(<String, String>{
            'n': personName,
            'r': roomName,
            'c': code,
            'p': publicKey,
          })}';
    }
    return '$roomQrPrefix\n${jsonEncode(<String, String>{
          'n': roomName,
          'c': code,
          'k': kind,
        })}';
  }

  Map<String, String> toCardJson() => <String, String>{
        'n': personName,
        'r': roomName,
        'c': code,
        'p': publicKey,
      };
}

String _field(Map<dynamic, dynamic> json, String key) {
  final value = json[key];
  return value is String ? value : '';
}

bool _validPublicKey(String value) => RegExp(r'^[0-9a-f]{64}$').hasMatch(value);

QrInvite? personalInviteFromJson(Object? json) {
  if (json is! Map) {
    return null;
  }
  final person = _field(json, 'n').trim();
  final room = _field(json, 'r').trim();
  final code = normalizeRoomCode(_field(json, 'c'));
  final key = _field(json, 'p').trim().toLowerCase();
  if (person.isEmpty || person.length > 40 || room.isEmpty || room.length > 80) {
    return null;
  }
  if (roomCodeProblem(code) != null || !_validPublicKey(key)) {
    return null;
  }
  return QrInvite(
    personal: true,
    roomName: room,
    code: code,
    kind: 'direct',
    personName: person,
    publicKey: key,
  );
}

/// Reads an AeroVerse room or personal QR code. Returns null for any other content.
QrInvite? parseQrInvite(String raw) {
  final text = raw.trim();
  if (utf8.encode(text).length > qrPayloadMaxBytes) {
    return null;
  }
  final newline = text.indexOf('\n');
  if (newline < 0) {
    return null;
  }
  final prefix = text.substring(0, newline);
  Object? json;
  try {
    json = jsonDecode(text.substring(newline + 1));
  } catch (_) {
    return null;
  }
  if (json is! Map) {
    return null;
  }
  if (prefix == personalQrPrefix) {
    return personalInviteFromJson(json);
  }
  if (prefix != roomQrPrefix) {
    return null;
  }
  final name = _field(json, 'n').trim();
  final code = normalizeRoomCode(_field(json, 'c'));
  final kind = _field(json, 'k');
  if (name.isEmpty || name.length > 80 || roomCodeProblem(code) != null) {
    return null;
  }
  if (kind != 'group' && kind != 'direct') {
    return null;
  }
  return QrInvite(personal: false, roomName: name, code: code, kind: kind);
}

String roomQrPayload(RelayRoom room, {required bool direct}) => QrInvite(
      personal: false,
      roomName: room.name,
      code: room.code,
      kind: direct ? 'direct' : 'group',
    ).encode();

/// Reads the personal invitation included in a shared profile card, if present.
QrInvite? personalInviteFromCard(String text) {
  final marker = text.indexOf('$profileCardPrefix\n');
  if (marker < 0) {
    return null;
  }
  try {
    final decoded = jsonDecode(text.substring(marker + profileCardPrefix.length + 1));
    if (decoded is! Map || !decoded.containsKey('qr')) {
      return null;
    }
    return personalInviteFromJson(decoded['qr']);
  } catch (_) {
    return null;
  }
}
