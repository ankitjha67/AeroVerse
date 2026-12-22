import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';

import 'aead.dart';
import 'relay_signing.dart';
import 'sha256.dart';

const int relayPort = 47831;
const int relayMaxFrameBytes = 1200;
const int relayInitialHops = 4;
const int relayMaxTextBytes = 700;
const Duration relayLifetime = Duration(minutes: 30);
const Duration relayRepeatInterval = Duration(seconds: 20);

/// Stored frames keep being repeated until they expire, so a joined device that turns
/// its relay on later can still receive them. 30 minutes at one repeat every 20 seconds is 90 repeats.
const int relayMaxRepeats = 90;
const int relayMaxPendingPerConversation = 20;

/// Signed relay frames. The message id and sender id are inside the encrypted payload.
/// The header positions they used in AVRL2 hold random bytes. AVRL1 and AVRL2 frames are rejected.
final Uint8List _magic = Uint8List.fromList(ascii.encode('AVRL3'));
const int relayMaxIncomingPerMinute = 600;
const int relayMaxIncomingPerSenderPerMinute = 60;
const int relayMaxSeenMessages = 20000;
const int relayMinimumCodeLength = 12;
const int _headerLength = 5 + 16 + 16 + 16 + 1 + 8 + 8 + 12;

String hexOf(List<int> bytes) => bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();

Uint8List _bytesFromHex(String hex) {
  if (hex.length.isOdd || !RegExp(r'^[0-9a-f]*$').hasMatch(hex)) {
    throw const FormatException('relay hex rejected');
  }
  return Uint8List.fromList(<int>[
    for (var i = 0; i < hex.length; i += 2) int.parse(hex.substring(i, i + 2), radix: 16),
  ]);
}

Uint8List randomBytes(int length) {
  final random = Random.secure();
  return Uint8List.fromList(List<int>.generate(length, (_) => random.nextInt(256)));
}

String generateRoomCode() {
  const alphabet = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
  final random = Random.secure();
  final chars = List<String>.generate(12, (_) => alphabet[random.nextInt(alphabet.length)]);
  return '${chars.sublist(0, 4).join()}-${chars.sublist(4, 8).join()}-${chars.sublist(8, 12).join()}';
}

String normalizeRoomCode(String code) => code.trim().toUpperCase().replaceAll(RegExp(r'[\s-]'), '');

/// Returns why a room code is too weak to protect a conversation, or null when it is acceptable.
String? roomCodeProblem(String code) {
  final clean = normalizeRoomCode(code);
  if (clean.length < relayMinimumCodeLength) {
    return 'Enter the room code. It has at least $relayMinimumCodeLength characters. Use Create room code for a random code.';
  }
  if (clean.split('').toSet().length < 6) {
    return 'This room code is easy to guess. Use Create room code for a random code.';
  }
  var sequential = true;
  for (var i = 1; i < clean.length; i++) {
    if (clean.codeUnitAt(i) != clean.codeUnitAt(i - 1) + 1) {
      sequential = false;
      break;
    }
  }
  if (sequential) {
    return 'This room code is easy to guess. Use Create room code for a random code.';
  }
  return null;
}

/// A room this device joined with its shared code. Only joined rooms are relayed.
class RelayRoom {
  RelayRoom({required this.name, required this.roomId, required this.key, required this.chatId, this.code = ''});

  final String name;
  final Uint8List roomId;
  final Uint8List key;
  final String chatId;

  /// Room code used to join, kept so the room can be shown as a QR code.
  /// Empty for rooms joined by a build that did not keep the code.
  final String code;

  String get roomHex => hexOf(roomId);

  static RelayRoom derive(String name, String code, String chatId) {
    final cleanName = name.trim();
    final cleanCode = normalizeRoomCode(code);
    final salt = utf8.encode('aeroverse-relay-v1|$cleanName|');
    var digest = sha256Bytes(<int>[...salt, ...utf8.encode(cleanCode)]);
    for (var i = 0; i < 20000; i++) {
      digest = sha256Bytes(<int>[...digest, ...salt]);
    }
    final id = sha256Bytes(<int>[...utf8.encode('aeroverse-relay-room|'), ...digest]);
    return RelayRoom(
      name: cleanName,
      roomId: Uint8List.fromList(id.sublist(0, 16)),
      key: digest,
      chatId: chatId,
    );
  }

  Map<String, Object?> toJson() => <String, Object?>{
        'name': name,
        'roomId': roomHex,
        'key': hexOf(key),
        'chatId': chatId,
        'code': code,
      };

  static RelayRoom fromJson(Map<String, Object?> json) {
    final name = json['name'];
    final roomId = json['roomId'];
    final key = json['key'];
    final chatId = json['chatId'];
    if (name is! String || roomId is! String || key is! String || chatId is! String) {
      throw const FormatException('relay room rejected');
    }
    final idBytes = _bytesFromHex(roomId);
    final keyBytes = _bytesFromHex(key);
    if (idBytes.length != 16 || keyBytes.length != 32) {
      throw const FormatException('relay room rejected');
    }
    return RelayRoom(
      name: name,
      roomId: idBytes,
      key: keyBytes,
      chatId: chatId,
      code: json['code'] is String ? json['code'] as String : '',
    );
  }
}

class RelayFrame {
  RelayFrame({
    required this.roomId,
    required this.messageId,
    required this.senderId,
    required this.hops,
    required this.created,
    required this.expires,
    required this.text,
    required this.senderName,
    required this.sentAt,
    this.publicKey,
    this.signature,
  });

  final Uint8List roomId;
  final Uint8List messageId;
  final Uint8List senderId;
  final int hops;
  final int created;
  final int expires;
  final String text;
  final String senderName;
  final DateTime sentAt;

  /// Ed25519 public key of the sender. Present on frames that were decoded and verified.
  final Uint8List? publicKey;

  /// Ed25519 signature over [signedBytes]. Present on frames that were decoded and verified.
  final Uint8List? signature;

  String get messageHex => hexOf(messageId);
  String get publicKeyHex => publicKey == null ? '' : hexOf(publicKey!);
  String get signatureHex => signature == null ? '' : hexOf(signature!);

  /// Bytes covered by the sender signature. The hop count is excluded because forwarders change it.
  Uint8List signedBytes(List<int> signerPublicKey) {
    final times = ByteData(16);
    _putInt64(times, 0, created);
    _putInt64(times, 8, expires);
    return canonicalSignedBytes(<List<int>>[
      roomId,
      messageId,
      senderId,
      times.buffer.asUint8List(),
      signerPublicKey,
      utf8.encode(text),
      utf8.encode(senderName),
      utf8.encode(sentAt.toUtc().toIso8601String()),
    ]);
  }
}

Uint8List? roomIdOf(Uint8List frame) {
  if (frame.length < _headerLength + 16 || frame.length > relayMaxFrameBytes) {
    return null;
  }
  for (var i = 0; i < _magic.length; i++) {
    if (frame[i] != _magic[i]) {
      return null;
    }
  }
  return Uint8List.fromList(frame.sublist(5, 21));
}

void _putInt64(ByteData data, int offset, int value) {
  data.setUint32(offset, (value >> 32) & 0xffffffff);
  data.setUint32(offset + 4, value & 0xffffffff);
}

int _getInt64(ByteData data, int offset) {
  return (data.getUint32(offset) << 32) | data.getUint32(offset + 4);
}

/// Encodes a frame. A frame that already carries a verified signature keeps it, so forwarding preserves
/// the original sender signature. A new frame is signed with [signer], and its sender id must be the id of [signer].
Future<Uint8List> encodeRelayFrame(RelayRoom room, RelayFrame frame, {RelaySigner? signer}) async {
  Uint8List publicKey;
  Uint8List signature;
  if (frame.publicKey != null && frame.signature != null) {
    publicKey = frame.publicKey!;
    signature = frame.signature!;
  } else {
    final signing = signer;
    if (signing == null) {
      throw ArgumentError('A relay frame needs a signing key.');
    }
    if (hexOf(frame.senderId) != signing.senderId) {
      throw ArgumentError('The sender id does not match the signing key.');
    }
    publicKey = signing.publicKey;
    signature = await signing.sign(frame.signedBytes(publicKey));
  }
  final nonce = randomBytes(12);
  final header = BytesBuilder(copy: false)
    ..add(_magic)
    ..add(room.roomId)
    ..add(randomBytes(16))
    ..add(randomBytes(16));
  final times = ByteData(17);
  times.setUint8(0, frame.hops);
  _putInt64(times, 1, frame.created);
  _putInt64(times, 9, frame.expires);
  header
    ..add(times.buffer.asUint8List())
    ..add(nonce);
  final headerBytes = header.takeBytes();
  final plain = Uint8List.fromList(utf8.encode(jsonEncode(<String, Object>{
    'text': frame.text,
    'sender': frame.senderName,
    'time': frame.sentAt.toUtc().toIso8601String(),
    'pk': base64Encode(publicKey),
    'sig': base64Encode(signature),
    'mid': hexOf(frame.messageId),
    'sid': hexOf(frame.senderId),
  })));
  final aad = Uint8List.fromList(<int>[...utf8.encode('aeroverse-relay-frame'), ...headerBytes]);
  final sealed = seal(room.key, nonce, aad, plain);
  final out = Uint8List.fromList(<int>[...headerBytes, ...sealed]);
  if (out.length > relayMaxFrameBytes) {
    throw ArgumentError('Message is too long to relay.');
  }
  return out;
}

/// Returns the frame only when it authenticates with the key of a joined room, its Ed25519 signature
/// verifies, and its sender id is derived from the signing public key.
Future<RelayFrame?> decodeRelayFrame(RelayRoom room, Uint8List bytes) async {
  final roomId = roomIdOf(bytes);
  if (roomId == null || hexOf(roomId) != room.roomHex) {
    return null;
  }
  final header = Uint8List.fromList(bytes.sublist(0, _headerLength));
  final nonce = Uint8List.fromList(bytes.sublist(_headerLength - 12, _headerLength));
  final times = ByteData.sublistView(bytes, 53, 70);
  final hops = times.getUint8(0);
  if (hops > relayInitialHops) {
    return null;
  }
  try {
    final aad = Uint8List.fromList(<int>[...utf8.encode('aeroverse-relay-frame'), ...header]);
    final plain = open(room.key, nonce, aad, Uint8List.fromList(bytes.sublist(_headerLength)));
    final json = jsonDecode(utf8.decode(plain));
    if (json is! Map ||
        json['text'] is! String ||
        json['sender'] is! String ||
        json['time'] is! String ||
        json['pk'] is! String ||
        json['sig'] is! String ||
        json['mid'] is! String ||
        json['sid'] is! String) {
      return null;
    }
    final Uint8List messageId;
    final Uint8List senderId;
    try {
      messageId = _bytesFromHex(json['mid'] as String);
      senderId = _bytesFromHex(json['sid'] as String);
    } catch (_) {
      return null;
    }
    if (messageId.length != 16 || senderId.length != 16) {
      return null;
    }
    final sentAt = DateTime.tryParse(json['time'] as String);
    if (sentAt == null) {
      return null;
    }
    final publicKey = Uint8List.fromList(base64Decode(json['pk'] as String));
    final signature = Uint8List.fromList(base64Decode(json['sig'] as String));
    if (publicKey.length != 32 || hexOf(senderId) != senderIdForPublicKey(publicKey)) {
      return null;
    }
    final frame = RelayFrame(
      roomId: roomId,
      messageId: messageId,
      senderId: senderId,
      hops: hops,
      created: _getInt64(times, 1),
      expires: _getInt64(times, 9),
      text: json['text'] as String,
      senderName: json['sender'] as String,
      sentAt: sentAt.toUtc(),
      publicKey: publicKey,
      signature: signature,
    );
    if (!await verifyRelaySignature(frame.signedBytes(publicKey), signature, publicKey)) {
      return null;
    }
    return frame;
  } catch (_) {
    return null;
  }
}

RelayFrame withHops(RelayFrame frame, int hops) => RelayFrame(
      roomId: frame.roomId,
      messageId: frame.messageId,
      senderId: frame.senderId,
      hops: hops,
      created: frame.created,
      expires: frame.expires,
      text: frame.text,
      senderName: frame.senderName,
      sentAt: frame.sentAt,
      publicKey: frame.publicKey,
      signature: frame.signature,
    );

abstract class RelayLink {
  Future<void> start(void Function(Uint8List frame) onFrame);
  Future<void> send(Uint8List frame);
  Future<void> stop();

  /// False when the underlying socket has closed after an error.
  bool get isOpen => true;
}

class RelayPublishResult {
  const RelayPublishResult({required this.queued, required this.messageHex, required this.sent});

  final bool queued;
  final String? messageHex;
  final bool sent;
}

class RelayDelivery {
  RelayDelivery(this.room, this.frame);

  final RelayRoom room;
  final RelayFrame frame;
}

const String chatControlPrefix = 'AVCHAT1';

/// Reads a chat request, acceptance, or decline carried in a relay frame.
/// Returns null when the text is an ordinary message.
Map<String, String>? parseChatControl(String text) {
  if (!text.startsWith('$chatControlPrefix\n')) {
    return null;
  }
  try {
    final decoded = jsonDecode(text.substring(chatControlPrefix.length + 1));
    if (decoded is! Map) {
      return null;
    }
    final type = decoded['type'];
    if (type != 'request' && type != 'accept' && type != 'decline') {
      return null;
    }
    final to = decoded['to'];
    return <String, String>{
      'type': type as String,
      'to': to is String ? to : '',
    };
  } catch (_) {
    return null;
  }
}

String chatControlText(String type, {String to = ''}) =>
    '$chatControlPrefix\n${jsonEncode(<String, String>{'type': type, 'to': to})}';

class PendingPeer {
  PendingPeer({required this.senderId, required this.name, required this.publicKey});

  final String senderId;
  final String name;
  final String publicKey;

  String get fingerprint => fingerprintOf(publicKey);
}

class _HeldFrame {
  _HeldFrame(this.senderHex, this.frame, this.bytes, this.expires);

  final String senderHex;
  final RelayFrame frame;
  final Uint8List bytes;
  final int expires;
}

class _StoredFrame {
  _StoredFrame(this.roomHex, this.messageHex, this.bytes, this.expires, this.repeats, this.lastSent, this.senderHex);

  final String roomHex;
  final String messageHex;
  final String senderHex;
  Uint8List bytes;
  final int expires;
  int repeats;
  int lastSent;

  /// Set once the stored bytes have been opened and checked for a chat request or response.
  bool? control;

  Map<String, Object?> toJson() => <String, Object?>{
        'room': roomHex,
        'id': messageHex,
        'bytes': base64Encode(bytes),
        'expires': expires,
        'repeats': repeats,
        'lastSent': lastSent,
        'sender': senderHex,
      };
}

/// Store-and-forward relay for rooms this device joined as a designated participant.
class RelayEngine extends ChangeNotifier {
  RelayEngine({
    required this.localId,
    this.link,
    this.allowed,
    DateTime Function()? clock,
    this.onDelivery,
    this.onChanged,
    this.blockedSender,
    this.blockedRoom,
    Uint8List? signingSeed,
  })  : _clock = clock ?? (() => DateTime.now()),
        _seed = signingSeed ?? randomBytes(32);

  /// True when this device has blocked the sender. Blocked messages are neither shown nor forwarded.
  bool Function(String senderHex)? blockedSender;

  /// True when the conversation of this room is blocked. Its messages are neither delivered nor forwarded.
  bool Function(String roomHex)? blockedRoom;

  /// Names the transport selected in Settings, used in send status messages.
  String Function()? statusTransport;

  String get _statusTransport => statusTransport?.call() ?? 'local Wi-Fi';

  Uint8List _seed;
  Future<RelaySigner>? _signerFuture;

  /// Restores the saved signing seed. Only valid before the signing key is first used.
  void restoreSigningSeed(Uint8List seed) {
    if (seed.length != 32 || _signerFuture != null) {
      return;
    }
    _seed = Uint8List.fromList(seed);
  }
  RelaySigner? signer;

  /// Loads this device's signing key. The sender id is derived from its public key.
  Future<RelaySigner> ensureSigner() {
    return _signerFuture ??= RelaySigner.fromSeed(_seed).then((value) {
      signer = value;
      localId = bytesFromHex(value.senderId);
      _changed();
      return value;
    });
  }

  String get signingPublicKeyHex => signer?.publicKeyHex ?? '';

  /// Relay room ids of individual conversations. Only one approved peer can send in each.
  final Set<String> directRooms = <String>{};

  /// Individual conversation room id to the approved peer sender id.
  final Map<String, String> approvedPeers = <String, String>{};

  /// Individual conversation room id to senders waiting for approval: sender id to name and public key.
  final Map<String, Map<String, PendingPeer>> pendingPeers = <String, Map<String, PendingPeer>>{};

  /// Room id to senders whose chat request was declined in that room.
  final Map<String, Set<String>> declinedPeers = <String, Set<String>>{};

  /// Rooms in which this device sent a chat request after scanning a QR code.
  final Set<String> requestedRooms = <String>{};

  /// Room id to the sender id expected from a scanned personal QR code.
  final Map<String, String> expectedPeers = <String, String>{};

  /// Group room id to senders whose chat request was accepted.
  final Map<String, Set<String>> acceptedGroupPeers = <String, Set<String>>{};

  /// Called when a person asks to chat and is waiting for accept or decline.
  void Function(RelayRoom room, PendingPeer peer)? onChatRequest;

  /// True when this device may listen for chat requests while relay chat is off.
  bool Function()? requestListeningAllowed;

  bool requestListening = false;
  String chatRequestStatus = '';

  final Map<String, List<_HeldFrame>> _held = <String, List<_HeldFrame>>{};

  bool isDirectRoom(String roomHex) => directRooms.contains(roomHex);

  /// Returns a reason to hold or reject a sender in an individual conversation, or null when accepted.
  String? _directDecision(String roomHex, String senderHex) {
    if (!directRooms.contains(roomHex)) {
      return null;
    }
    final approved = approvedPeers[roomHex];
    if (approved == null) {
      return 'pending';
    }
    return approved == senderHex ? null : 'other';
  }

  Future<void> approvePeer(String roomHex, String senderHex) async {
    if (!directRooms.contains(roomHex)) {
      return;
    }
    if (approvedPeers.containsKey(roomHex) && approvedPeers[roomHex] != senderHex) {
      status = 'This individual conversation already has an approved person. Remove that person before approving another.';
      _changed();
      return;
    }
    approvedPeers[roomHex] = senderHex;
    final waiting = pendingPeers[roomHex];
    final name = waiting?[senderHex]?.name ?? 'the person';
    waiting?.remove(senderHex);
    final held = _held[roomHex] ?? <_HeldFrame>[];
    _held[roomHex] = <_HeldFrame>[];
    status = 'Approved $name for this individual conversation.';
    for (final item in held) {
      if (item.senderHex != senderHex) {
        _held[roomHex]!.add(item);
        continue;
      }
      final room = _roomByHex(roomHex);
      if (room == null || item.expires <= _nowSeconds()) {
        continue;
      }
      await _acceptFrame(room, item.frame, item.bytes);
    }
    _changed();
  }

  void rejectPeer(String roomHex, String senderHex) {
    pendingPeers[roomHex]?.remove(senderHex);
    _held[roomHex]?.removeWhere((item) => item.senderHex == senderHex);
    declinedPeers.putIfAbsent(roomHex, () => <String>{}).add(senderHex);
    status = 'Declined that person. Their messages for this individual conversation were discarded.';
    _changed();
  }

  bool isDeclined(String roomHex, String senderHex) => declinedPeers[roomHex]?.contains(senderHex) ?? false;

  List<({RelayRoom room, PendingPeer peer})> waitingRequests() {
    final result = <({RelayRoom room, PendingPeer peer})>[];
    for (final entry in pendingPeers.entries) {
      final room = _roomByHex(entry.key);
      if (room == null) {
        continue;
      }
      for (final peer in entry.value.values) {
        if (directRooms.contains(room.roomHex) && approvedPeers.containsKey(room.roomHex)) {
          continue;
        }
        result.add((room: room, peer: peer));
      }
    }
    return result;
  }

  Future<void> sendChatControl(RelayRoom room, String type, {String to = ''}) async {
    await publish(room, chatControlText(type, to: to));
  }

  Future<void> sendChatRequest(RelayRoom room) async {
    requestedRooms.add(room.roomHex);
    await sendChatControl(room, 'request');
    if (!lastPublishSent) {
      chatRequestStatus = 'Chat request for ${room.name} is saved. It is sent when the local Wi-Fi link allows it.';
    } else {
      chatRequestStatus = 'Chat request sent for ${room.name}. The other person can accept or decline it.';
    }
    _changed();
  }

  bool _canListenForRequests() =>
      (Platform.isAndroid || Platform.isIOS) && (requestListeningAllowed?.call() ?? false);

  Future<void> startRequestListener() async {
    if (enabled || !_canListenForRequests()) {
      if (!_canListenForRequests() && !enabled) {
        await stopRequestListener();
      }
      return;
    }
    requestListening = true;
    _ensureTimer();
    if (linkOpen && link?.isOpen != false) {
      return;
    }
    final current = link;
    if (current == null) {
      return;
    }
    try {
      await current.start(receive);
      linkOpen = true;
    } catch (_) {
      linkOpen = false;
    }
    _changed();
  }

  /// Opens the link again so a change to the transports in use, such as Bluetooth relay, takes effect.
  Future<void> restartLink() async {
    if (!enabled) {
      return;
    }
    await _closeLink();
    await start();
  }

  Future<void> restartRequestLink() async {
    if (enabled) {
      return;
    }
    await _closeLink();
    requestListening = false;
    await startRequestListener();
  }

  Future<void> stopRequestListener() async {
    requestListening = false;
    if (!enabled) {
      await _closeLink();
      if (!_timerActiveForRelay) {
        _timer?.cancel();
        _timer = null;
      }
    }
  }

  bool get _timerActiveForRelay => enabled;

  void removeApprovedPeer(String roomHex) {
    approvedPeers.remove(roomHex);
    status = 'Removed the approved person. The next person who writes must be approved again.';
    _changed();
  }

  Uint8List localId;
  RelayLink? link;
  bool Function()? allowed;
  final DateTime Function() _clock;
  void Function(RelayDelivery delivery)? onDelivery;
  void Function()? onChanged;

  final List<RelayRoom> rooms = <RelayRoom>[];
  final List<_StoredFrame> _stored = <_StoredFrame>[];
  /// Seen message keys, scoped to the room, with the time each message expires.
  final Map<String, int> _seen = <String, int>{};

  final List<int> _incomingTimes = <int>[];
  final Map<String, List<int>> _senderTimes = <String, List<int>>{};
  int limited = 0;

  String _seenKey(String roomHex, String messageHex) => '$roomHex|$messageHex';

  bool _incomingAllowed() {
    final now = _nowSeconds();
    _incomingTimes.removeWhere((time) => now - time >= 60);
    if (_incomingTimes.length >= relayMaxIncomingPerMinute) {
      return false;
    }
    _incomingTimes.add(now);
    return true;
  }

  bool _senderAllowed(String senderHex) {
    final now = _nowSeconds();
    final times = _senderTimes.putIfAbsent(senderHex, () => <int>[]);
    times.removeWhere((time) => now - time >= 60);
    if (times.length >= relayMaxIncomingPerSenderPerMinute) {
      return false;
    }
    times.add(now);
    return true;
  }

  /// Chat message id on this device to the relay message id it was published as.
  final Map<String, String> outgoing = <String, String>{};
  bool enabled = false;
  bool linkOpen = false;
  String displayName = 'AeroVerse user';
  String status = 'Relay is off.';
  int forwarded = 0;
  int received = 0;
  int rejected = 0;
  Timer? _timer;

  void _ensureTimer() {
    _timer ??= Timer.periodic(const Duration(seconds: 5), (_) async {
      if (!enabled) {
        if (requestListening) {
          if (!_canListenForRequests()) {
            await stopRequestListener();
          } else if (!linkOpen || link?.isOpen == false) {
            linkOpen = false;
            await startRequestListener();
          } else {
            await repeatDue();
          }
        }
        return;
      }
      final shouldOpen = allowed?.call() ?? false;
      if (shouldOpen != linkOpen) {
        await policyChanged();
      } else if (shouldOpen && linkOpen && link?.isOpen == false) {
        linkOpen = false;
        await start();
      }
      await repeatDue();
    });
  }

  int get storedCount => _stored.length;
  String get localHex => hexOf(localId);

  int _nowSeconds() => _clock().toUtc().millisecondsSinceEpoch ~/ 1000;

  /// False until the safety guidelines are accepted. While false, relay cannot be turned on and incoming frames are ignored.
  bool Function()? guidelinesAccepted;

  bool get guidelinesAllowRelay => guidelinesAccepted?.call() ?? true;

  bool get canTransmit => enabled && linkOpen && guidelinesAllowRelay && (allowed?.call() ?? false);

  RelayRoom? roomForChat(String chatId) {
    for (final room in rooms) {
      if (room.chatId == chatId) {
        return room;
      }
    }
    return null;
  }

  RelayRoom? _roomByHex(String hex) {
    for (final room in rooms) {
      if (room.roomHex == hex) {
        return room;
      }
    }
    return null;
  }

  void _changed() {
    onChanged?.call();
    notifyListeners();
  }

  /// Refreshes screens that show relay information after a transport status changes.
  void refreshStatus() => notifyListeners();

  Future<void> start() async {
    if (!enabled) {
      status = 'Relay is off.';
      _changed();
      return;
    }
    if (!(allowed?.call() ?? false)) {
      await _closeLink();
      status = 'Relay is waiting. Wi-Fi local send is denied by radio policy. Stored messages are kept.';
      _changed();
      return;
    }
    if (linkOpen) {
      return;
    }
    final current = link;
    if (current == null) {
      status = 'Relay link is unavailable on this device.';
      _changed();
      return;
    }
    try {
      await current.start(receive);
      linkOpen = true;
      status = rooms.isEmpty
          ? 'Relay is on. Join a room with its code to take part.'
          : 'Relay is on for ${rooms.length} joined ${rooms.length == 1 ? 'room' : 'rooms'} over Wi-Fi local.';
      await repeatDue(force: true);
    } catch (_) {
      linkOpen = false;
      status = 'Relay could not open the local Wi-Fi link. Stored messages are kept.';
    }
    _changed();
  }

  Future<void> _closeLink() async {
    if (!linkOpen) {
      return;
    }
    linkOpen = false;
    try {
      await link?.stop();
    } catch (_) {
      // The link is treated as closed.
    }
  }

  Future<void> setEnabled(bool value) async {
    if (value && !guidelinesAllowRelay) {
      enabled = false;
      status = 'Accept the safety guidelines before turning on relay.';
      _changed();
      return;
    }
    enabled = value;
    if (value) {
      _ensureTimer();
    } else {
      _timer?.cancel();
      _timer = null;
    }
    if (!value) {
      if (_canListenForRequests()) {
        requestListening = true;
        _ensureTimer();
        if (!linkOpen) {
          try {
            await link?.start(receive);
            linkOpen = link != null;
          } catch (_) {
            linkOpen = false;
          }
        }
      } else {
        requestListening = false;
        await _closeLink();
      }
      status = 'Relay is off. Stored messages are kept.';
      _changed();
      return;
    }
    await start();
  }

  Future<void> stopForCrew() async {
    _timer?.cancel();
    _timer = null;
    requestListening = false;
    await _closeLink();
    enabled = false;
    status = 'Crew stop. Relay stopped. Stored messages are kept.';
    _changed();
  }

  Future<void> policyChanged() async {
    if (!enabled) {
      return;
    }
    if (!(allowed?.call() ?? false)) {
      await _closeLink();
      status = 'Relay is waiting. Wi-Fi local send is denied by radio policy. Stored messages are kept.';
      _changed();
      return;
    }
    if (!linkOpen) {
      await start();
    }
  }

  /// Queues a message written on this device for a joined room.
  String? lastPublishedHex;
  bool lastPublishSent = false;

  /// Publishes and returns the relay message id of this call.
  Future<RelayPublishResult> publishTracked(RelayRoom room, String text) async {
    final queued = await publish(room, text);
    return RelayPublishResult(queued: queued, messageHex: queued ? lastPublishedHex : null, sent: queued && lastPublishSent);
  }

  /// True when [messageHex] is still stored and has not expired.
  bool hasStored(String messageHex) {
    _prune();
    return _stored.any((stored) => stored.messageHex == messageHex);
  }

  /// Bytes of a stored frame, used to keep its signature with a safety report.
  Uint8List? storedBytes(String messageHex) {
    for (final stored in _stored) {
      if (stored.messageHex == messageHex) {
        return Uint8List.fromList(stored.bytes);
      }
    }
    return null;
  }

  /// Sends a stored frame again after the user asks to retry.
  Future<bool> resendStored(String messageHex) async {
    _prune();
    if (!canTransmit) {
      return false;
    }
    for (final stored in _stored) {
      if (stored.messageHex == messageHex) {
        final sent = await _transmit(stored);
        _changed();
        return sent;
      }
    }
    return false;
  }

  Future<bool> publish(RelayRoom room, String text) async {
    lastPublishedHex = null;
    lastPublishSent = false;
    final body = text.trim();
    if (body.isEmpty) {
      status = 'Message is empty.';
      _changed();
      return false;
    }
    if (utf8.encode(body).length > relayMaxTextBytes) {
      status = 'Message is too long to relay. Keep it under $relayMaxTextBytes bytes.';
      _changed();
      return false;
    }
    final now = _nowSeconds();
    final signing = await ensureSigner();
    final frame = RelayFrame(
      roomId: room.roomId,
      messageId: randomBytes(16),
      senderId: bytesFromHex(signing.senderId),
      hops: relayInitialHops,
      created: now,
      expires: now + relayLifetime.inSeconds,
      text: body,
      senderName: displayName,
      sentAt: _clock().toUtc(),
    );
    final bytes = await encodeRelayFrame(room, frame, signer: signing);
    _seen[_seenKey(room.roomHex, frame.messageHex)] = frame.expires;
    lastPublishedHex = frame.messageHex;
    final stored = _StoredFrame(room.roomHex, frame.messageHex, bytes, frame.expires, 0, 0, hexOf(frame.senderId));
    _stored.add(stored);
    _prune();
    final control = parseChatControl(body) != null;
    stored.control = control;
    if (canTransmit || (control && canSendControlsWhileListening)) {
      lastPublishSent = await _transmit(stored);
      if (lastPublishSent) {
        status = 'Message sent over $_statusTransport for ${room.name}. Delivery is not confirmed.';
      }
    } else {
      status = 'Message stored for ${room.name}. It is sent when the relay is on and radio policy allows Wi-Fi local.';
    }
    _changed();
    return true;
  }

  Future<bool> _transmit(_StoredFrame stored) async {
    final current = link;
    if (current == null || (!canTransmit && !canSendControlsWhileListening)) {
      return false;
    }
    try {
      await current.send(stored.bytes);
      stored.repeats += 1;
      stored.lastSent = _nowSeconds();
      return true;
    } catch (_) {
      status = 'Relay could not send over $_statusTransport. Stored messages are kept.';
      return false;
    }
  }

  Future<void> _receiveQueue = Future<void>.value();
  int _queuedIncoming = 0;

  /// Handles one frame received from the local link. Frames are handled one at a time,
  /// so copies of the same message cannot both pass the duplicate check.
  Future<void> receive(Uint8List bytes) {
    if (_queuedIncoming >= relayMaxIncomingPerMinute) {
      limited += 1;
      rejected += 1;
      return Future<void>.value();
    }
    _queuedIncoming += 1;
    final next = _receiveQueue.then((_) => _receiveOne(bytes)).catchError((Object _) {}).whenComplete(() {
      _queuedIncoming -= 1;
    });
    _receiveQueue = next;
    return next;
  }

  Future<void> _receiveOne(Uint8List bytes) async {
    if (!guidelinesAllowRelay || (!enabled && !requestListening)) {
      return;
    }
    final roomId = roomIdOf(bytes);
    if (roomId == null) {
      rejected += 1;
      return;
    }
    final room = _roomByHex(hexOf(roomId));
    if (room == null) {
      rejected += 1;
      status = 'Ignored a message for a room this device has not joined. It was not forwarded.';
      _changed();
      return;
    }
    if (!_incomingAllowed()) {
      limited += 1;
      rejected += 1;
      status = 'Ignored incoming relay traffic because too many packets arrived in one minute.';
      _changed();
      return;
    }
    await ensureSigner();
    final frame = await decodeRelayFrame(room, bytes);
    if (frame == null) {
      rejected += 1;
      status = 'Ignored a message that failed authentication or sender signature checks for ${room.name}.';
      _changed();
      return;
    }
    final now = _nowSeconds();
    if (frame.expires <= now || frame.created > now + 300) {
      rejected += 1;
      return;
    }
    final seenKey = _seenKey(room.roomHex, frame.messageHex);
    if (hexOf(frame.senderId) == localHex || _seen.containsKey(seenKey)) {
      return;
    }
    if (_seen.length >= relayMaxSeenMessages) {
      rejected += 1;
      status = 'Ignored a message because the duplicate list is full. It was not shown or forwarded.';
      _changed();
      return;
    }
    _seen[seenKey] = frame.expires;
    final senderHex = hexOf(frame.senderId);
    final control = parseChatControl(frame.text);
    if (!enabled && control == null) {
      _seen.remove(seenKey);
      return;
    }
    if (isDeclined(room.roomHex, senderHex)) {
      rejected += 1;
      status = 'Ignored a message from a person whose chat request was declined.';
      _changed();
      return;
    }
    if (control != null) {
      final forward = await _handleChatControl(room, frame, senderHex, control);
      if (forward && enabled) {
        await _forwardControl(room, frame);
      }
      return;
    }
    if (!_senderAllowed(senderHex)) {
      limited += 1;
      rejected += 1;
      status = 'Ignored a message because this sender sent too many messages in one minute.';
      _changed();
      return;
    }
    if (blockedSender?.call(senderHex) ?? false) {
      rejected += 1;
      status = 'Ignored a message from a blocked sender. It was not shown or forwarded.';
      _changed();
      return;
    }
    if (blockedRoom?.call(room.roomHex) ?? false) {
      rejected += 1;
      status = 'Ignored a message for blocked conversation ${room.name}. It was not shown or forwarded.';
      _changed();
      return;
    }
    final decision = _directDecision(room.roomHex, senderHex);
    if (decision == 'other') {
      rejected += 1;
      status = 'Ignored a message in individual conversation ${room.name} from someone other than the approved person. It was not shown or forwarded.';
      _changed();
      return;
    }
    if (decision == 'pending') {
      final waiting = pendingPeers.putIfAbsent(room.roomHex, () => <String, PendingPeer>{});
      final isNewPending = !waiting.containsKey(senderHex);
      waiting.putIfAbsent(
        senderHex,
        () => PendingPeer(
          senderId: senderHex,
          name: frame.senderName.isEmpty ? 'Unnamed sender' : frame.senderName,
          publicKey: frame.publicKeyHex,
        ),
      );
      final held = _held.putIfAbsent(room.roomHex, () => <_HeldFrame>[]);
      if (held.length < relayMaxPendingPerConversation * 4) {
        held.add(_HeldFrame(senderHex, frame, Uint8List.fromList(bytes), frame.expires));
      }
      status = '${frame.senderName.isEmpty ? 'Someone' : frame.senderName} wants to join individual conversation ${room.name}. Approve them only if you recognise them.';
      final pendingPeer = waiting[senderHex];
      if (pendingPeer != null && isNewPending) {
        onChatRequest?.call(room, pendingPeer);
      }
      _changed();
      return;
    }
    await _acceptFrame(room, frame, bytes);
  }

  /// Passes a chat request or response on to other designated participants of the same joined room,
  /// so a request can reach a person through another joined device. The control text is not shown as a message.
  Future<void> _forwardControl(RelayRoom room, RelayFrame frame) async {
    if (frame.hops <= 0 || blockedRoom?.call(room.roomHex) == true || blockedSender?.call(hexOf(frame.senderId)) == true) {
      return;
    }
    final next = await encodeRelayFrame(room, withHops(frame, frame.hops - 1));
    final stored = _StoredFrame(room.roomHex, frame.messageHex, next, frame.expires, 0, 0, hexOf(frame.senderId))
      ..control = true;
    _stored.add(stored);
    if (canTransmit) {
      final before = stored.repeats;
      await _transmit(stored);
      if (stored.repeats > before) {
        forwarded += 1;
      }
    }
    _prune();
    _changed();
  }

  Future<bool> _isControlFrame(_StoredFrame stored) async {
    final known = stored.control;
    if (known != null) {
      return known;
    }
    final room = _roomByHex(stored.roomHex);
    if (room == null) {
      stored.control = false;
      return false;
    }
    final frame = await decodeRelayFrame(room, stored.bytes);
    final control = frame != null && parseChatControl(frame.text) != null;
    stored.control = control;
    return control;
  }

  /// Returns true when the control frame may be passed on to other joined participants.
  Future<bool> _handleChatControl(
    RelayRoom room,
    RelayFrame frame,
    String senderHex,
    Map<String, String> control,
  ) async {
    final type = control['type'];
    final name = frame.senderName.isEmpty ? 'Someone' : frame.senderName;
    if (type == 'request') {
      final alreadyApproved = directRooms.contains(room.roomHex)
          ? approvedPeers[room.roomHex] == senderHex
          : acceptedGroupPeers[room.roomHex]?.contains(senderHex) ?? false;
      if (alreadyApproved) {
        return false;
      }
      if (directRooms.contains(room.roomHex) &&
          approvedPeers.containsKey(room.roomHex) &&
          approvedPeers[room.roomHex] != senderHex) {
        rejected += 1;
        status = 'Ignored a chat request in individual conversation ${room.name} from someone other than the approved person.';
        _changed();
        return false;
      }
      final waiting = pendingPeers.putIfAbsent(room.roomHex, () => <String, PendingPeer>{});
      final isNew = !waiting.containsKey(senderHex);
      final peer = waiting.putIfAbsent(
        senderHex,
        () => PendingPeer(
          senderId: senderHex,
          name: name == 'Someone' ? 'Unnamed sender' : name,
          publicKey: frame.publicKeyHex,
        ),
      );
      status = '$name wants to chat in ${room.name}. Accept or decline.';
      chatRequestStatus = status;
      if (isNew) {
        onChatRequest?.call(room, peer);
      }
      _changed();
      return true;
    }
    if (control['to'] != localHex || !requestedRooms.contains(room.roomHex)) {
      return true;
    }
    final expected = expectedPeers[room.roomHex];
    if (expected != null && expected.isNotEmpty && expected != senderHex) {
      rejected += 1;
      status = 'Ignored a chat response that did not come from the person whose QR code was scanned.';
      _changed();
      return false;
    }
    if (type == 'accept') {
      if (directRooms.contains(room.roomHex)) {
        if (!approvedPeers.containsKey(room.roomHex) || approvedPeers[room.roomHex] == senderHex) {
          await approvePeer(room.roomHex, senderHex);
        }
      } else {
        acceptedGroupPeers.putIfAbsent(room.roomHex, () => <String>{}).add(senderHex);
      }
      chatRequestStatus = '$name accepted your chat request for ${room.name}.';
      status = chatRequestStatus;
    } else {
      chatRequestStatus = '$name declined your chat request for ${room.name}.';
      status = chatRequestStatus;
    }
    _changed();
    return true;
  }

  Future<void> _acceptFrame(RelayRoom room, RelayFrame frame, Uint8List bytes) async {
    received += 1;
    onDelivery?.call(RelayDelivery(room, frame));

    if (frame.hops > 0) {
      final next = await encodeRelayFrame(room, withHops(frame, frame.hops - 1));
      final stored = _StoredFrame(room.roomHex, frame.messageHex, next, frame.expires, 0, 0, hexOf(frame.senderId));
      _stored.add(stored);
      if (canTransmit) {
        final before = stored.repeats;
        await _transmit(stored);
        if (stored.repeats > before) {
          forwarded += 1;
        }
        status = 'Forwarded a message for ${room.name} to designated participants in range.';
      } else {
        status = 'Stored a message for ${room.name}. It is forwarded when radio policy allows Wi-Fi local.';
      }
    } else {
      status = 'Received a message for ${room.name}. Its hop limit was reached, so it was not forwarded.';
    }
    _prune();
    _changed();
  }

  /// True when relay chat is off, this device listens for chat requests, and radio policy allows Wi-Fi local.
  /// Only stored chat requests and responses are sent in that state.
  bool get canSendControlsWhileListening =>
      !enabled &&
      requestListening &&
      linkOpen &&
      guidelinesAllowRelay &&
      _canListenForRequests() &&
      (allowed?.call() ?? false);

  Future<void> repeatDue({bool force = false}) async {
    _prune();
    final controlsOnly = !canTransmit && canSendControlsWhileListening;
    if (!canTransmit && !controlsOnly) {
      return;
    }
    final now = _nowSeconds();
    for (final stored in List<_StoredFrame>.from(_stored)) {
      if (stored.repeats >= relayMaxRepeats && !force) {
        continue;
      }
      if (blockedRoom?.call(stored.roomHex) ?? false) {
        continue;
      }
      if (blockedSender?.call(stored.senderHex) ?? false) {
        continue;
      }
      final control = await _isControlFrame(stored);
      if (controlsOnly && !control) {
        continue;
      }
      if (!control && !_storedFrameAllowedForDirect(stored)) {
        continue;
      }
      if (force || now - stored.lastSent >= relayRepeatInterval.inSeconds) {
        if (stored.repeats < relayMaxRepeats) {
          await _transmit(stored);
        }
      }
    }
  }

  bool _storedFrameAllowedForDirect(_StoredFrame stored) {
    if (!directRooms.contains(stored.roomHex)) {
      return true;
    }
    final sender = stored.senderHex;
    return sender == localHex || sender == approvedPeers[stored.roomHex];
  }

  void _prune() {
    final now = _nowSeconds();
    _stored.removeWhere((stored) => stored.expires <= now || _roomByHex(stored.roomHex) == null);
    for (final held in _held.values) {
      held.removeWhere((item) => item.expires <= now);
    }
    _seen.removeWhere((_, expires) => expires <= now);
    _senderTimes.removeWhere((_, times) {
      times.removeWhere((time) => now - time >= 60);
      return times.isEmpty;
    });
  }

  /// Removes stored frames sent by [senderHex] so they are not repeated.
  void dropStoredFrom(String senderHex) {
    _stored.removeWhere((stored) => stored.senderHex == senderHex);
    _changed();
  }

  void removeRoom(RelayRoom room) {
    rooms.remove(room);
    _stored.removeWhere((stored) => stored.roomHex == room.roomHex);
    directRooms.remove(room.roomHex);
    approvedPeers.remove(room.roomHex);
    pendingPeers.remove(room.roomHex);
    _held.remove(room.roomHex);
    declinedPeers.remove(room.roomHex);
    requestedRooms.remove(room.roomHex);
    expectedPeers.remove(room.roomHex);
    acceptedGroupPeers.remove(room.roomHex);
    status = 'Left ${room.name}. Its stored relay messages were removed.';
    _changed();
  }

  /// Drops stored frames for one room, used when its conversation is blocked.
  void dropStoredForRoom(String roomHex) {
    _stored.removeWhere((stored) => stored.roomHex == roomHex);
    _changed();
  }

  Map<String, Object?> toJson() => <String, Object?>{
        'localId': localHex,
        'signingSeed': base64Encode(_seed),
        'directRooms': directRooms.toList(),
        'approvedPeers': approvedPeers,
        'pendingPeers': pendingPeers.map(
          (room, peers) => MapEntry(
            room,
            peers.values
                .map((peer) => <String, String>{'senderId': peer.senderId, 'name': peer.name, 'publicKey': peer.publicKey})
                .toList(),
          ),
        ),
        'held': _held.map(
          (room, frames) => MapEntry(
            room,
            frames
                .map((item) => <String, Object>{
                      'sender': item.senderHex,
                      'bytes': base64Encode(item.bytes),
                      'expires': item.expires,
                    })
                .toList(),
          ),
        ),
        'enabled': enabled,
        'displayName': displayName,
        'declinedPeers': declinedPeers.map((room, peers) => MapEntry(room, peers.toList())),
        'requestedRooms': requestedRooms.toList(),
        'expectedPeers': expectedPeers,
        'acceptedGroupPeers': acceptedGroupPeers.map((room, peers) => MapEntry(room, peers.toList())),
        'rooms': rooms.map((room) => room.toJson()).toList(),
        'stored': _stored.map((stored) => stored.toJson()).toList(),
        'seen': _seen,
        'outgoing': outgoing,
        'forwarded': forwarded,
        'received': received,
      };

  void load(Object? json) {
    if (json is! Map) {
      return;
    }
    enabled = json['enabled'] == true;
    if (json['displayName'] is String && (json['displayName'] as String).trim().isNotEmpty) {
      displayName = json['displayName'] as String;
    }
    rooms.clear();
    final rawRooms = json['rooms'];
    if (rawRooms is List) {
      for (final item in rawRooms) {
        if (item is Map) {
          rooms.add(RelayRoom.fromJson(item.map((key, value) => MapEntry(key.toString(), value))));
        }
      }
    }
    _stored.clear();
    final rawStored = json['stored'];
    if (rawStored is List) {
      for (final item in rawStored) {
        if (item is! Map) {
          continue;
        }
        final room = item['room'];
        final id = item['id'];
        final bytes = item['bytes'];
        final expires = item['expires'];
        if (room is! String || id is! String || bytes is! String || expires is! int) {
          continue;
        }
        final storedBytes = Uint8List.fromList(base64Decode(bytes));
        if (roomIdOf(storedBytes) == null || item['sender'] is! String) {
          continue;
        }
        _stored.add(_StoredFrame(
          room,
          id,
          storedBytes,
          expires,
          item['repeats'] is int ? item['repeats'] as int : 0,
          item['lastSent'] is int ? item['lastSent'] as int : 0,
          item['sender'] as String,
        ));
      }
    }
    _seen.clear();
    final rawSeen = json['seen'];
    if (rawSeen is Map) {
      rawSeen.forEach((key, value) {
        if (key is String && value is int) {
          _seen[key] = value;
        }
      });
    }
    outgoing.clear();
    final rawOutgoing = json['outgoing'];
    if (rawOutgoing is Map) {
      rawOutgoing.forEach((key, value) {
        if (key is String && value is String) {
          outgoing[key] = value;
        }
      });
    }
    forwarded = json['forwarded'] is int ? json['forwarded'] as int : 0;
    received = json['received'] is int ? json['received'] as int : 0;
    directRooms.clear();
    final rawDirect = json['directRooms'];
    if (rawDirect is List) {
      directRooms.addAll(rawDirect.whereType<String>());
    }
    approvedPeers.clear();
    final rawApproved = json['approvedPeers'];
    if (rawApproved is Map) {
      rawApproved.forEach((key, value) {
        if (key is String && value is String) {
          approvedPeers[key] = value;
        }
      });
    }
    pendingPeers.clear();
    final rawPending = json['pendingPeers'];
    if (rawPending is Map) {
      rawPending.forEach((key, value) {
        if (key is! String || value is! List) {
          return;
        }
        final peers = <String, PendingPeer>{};
        for (final item in value) {
          if (item is Map && item['senderId'] is String && item['name'] is String && item['publicKey'] is String) {
            peers[item['senderId'] as String] = PendingPeer(
              senderId: item['senderId'] as String,
              name: item['name'] as String,
              publicKey: item['publicKey'] as String,
            );
          }
        }
        pendingPeers[key] = peers;
      });
    }
    declinedPeers.clear();
    final rawDeclined = json['declinedPeers'];
    if (rawDeclined is Map) {
      rawDeclined.forEach((key, value) {
        if (key is String && value is List) {
          declinedPeers[key] = value.whereType<String>().toSet();
        }
      });
    }
    requestedRooms
      ..clear()
      ..addAll(json['requestedRooms'] is List ? (json['requestedRooms'] as List).whereType<String>() : const <String>[]);
    expectedPeers.clear();
    final rawExpected = json['expectedPeers'];
    if (rawExpected is Map) {
      rawExpected.forEach((key, value) {
        if (key is String && value is String) {
          expectedPeers[key] = value;
        }
      });
    }
    acceptedGroupPeers.clear();
    final rawGroup = json['acceptedGroupPeers'];
    if (rawGroup is Map) {
      rawGroup.forEach((key, value) {
        if (key is String && value is List) {
          acceptedGroupPeers[key] = value.whereType<String>().toSet();
        }
      });
    }
    _held.clear();
    final rawHeld = json['held'];
    if (rawHeld is Map) {
      for (final entry in rawHeld.entries) {
        final roomHex = entry.key;
        final value = entry.value;
        if (roomHex is! String || value is! List) {
          continue;
        }
        final room = _roomByHex(roomHex);
        if (room == null) {
          continue;
        }
        _heldToRestore[roomHex] = <Map<String, Object?>>[
          for (final item in value)
            if (item is Map && item['sender'] is String && item['bytes'] is String && item['expires'] is int)
              <String, Object?>{
                'sender': item['sender'],
                'bytes': item['bytes'],
                'expires': item['expires'],
              },
        ];
      }
    }
    _prune();
  }

  final Map<String, List<Map<String, Object?>>> _heldToRestore = <String, List<Map<String, Object?>>>{};

  /// Verifies held frames restored from storage before they can be approved.
  Future<void> restoreHeldFrames() async {
    for (final entry in _heldToRestore.entries) {
      final room = _roomByHex(entry.key);
      if (room == null) {
        continue;
      }
      for (final item in entry.value) {
        try {
          final bytes = Uint8List.fromList(base64Decode(item['bytes'] as String));
          final frame = await decodeRelayFrame(room, bytes);
          if (frame == null || hexOf(frame.senderId) != item['sender']) {
            continue;
          }
          _held.putIfAbsent(entry.key, () => <_HeldFrame>[]).add(
                _HeldFrame(item['sender'] as String, frame, bytes, item['expires'] as int),
              );
        } catch (_) {
          continue;
        }
      }
    }
    _heldToRestore.clear();
    _prune();
  }

  static Uint8List? signingSeedFrom(Object? json) {
    if (json is Map && json['signingSeed'] is String) {
      try {
        final seed = Uint8List.fromList(base64Decode(json['signingSeed'] as String));
        return seed.length == 32 ? seed : null;
      } catch (_) {
        return null;
      }
    }
    return null;
  }

  static Uint8List? localIdFrom(Object? json) {
    if (json is Map && json['localId'] is String) {
      try {
        final id = _bytesFromHex(json['localId'] as String);
        return id.length == 16 ? id : null;
      } catch (_) {
        return null;
      }
    }
    return null;
  }

  Future<void> disposeEngine() async {
    _timer?.cancel();
    _timer = null;
    await _closeLink();
  }
}
