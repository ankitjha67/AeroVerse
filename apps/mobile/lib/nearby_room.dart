import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'sha256.dart';

class DeviceIdentity {
  DeviceIdentity(this.publicKey) : fingerprint = sha256Bytes(publicKey);

  final Uint8List publicKey;
  final Uint8List fingerprint;
}

DeviceIdentity randomIdentity() {
  final random = Random.secure();
  return DeviceIdentity(Uint8List.fromList(List<int>.generate(32, (_) => random.nextInt(256))));
}

int _compareFingerprint(Uint8List left, Uint8List right) {
  final length = left.length < right.length ? left.length : right.length;
  for (var i = 0; i < length; i++) {
    if (left[i] != right[i]) {
      return left[i] - right[i];
    }
  }
  return left.length - right.length;
}

String safetyNumber(DeviceIdentity local, DeviceIdentity remote) {
  final ordered = _compareFingerprint(local.fingerprint, remote.fingerprint) <= 0
      ? <int>[...local.fingerprint, ...remote.fingerprint]
      : <int>[...remote.fingerprint, ...local.fingerprint];
  final digest = sha256Bytes(ordered);
  return digest.sublist(0, 16).map((b) => b.toRadixString(16).padLeft(2, '0')).join();
}

String normalizeSafetyNumber(String value) {
  return value.trim().toLowerCase().replaceAll(' ', '');
}

class NearbyRoom {
  NearbyRoom(this.local, {DeviceIdentity? pendingPeer}) : pendingPeer = pendingPeer ?? randomIdentity();

  final DeviceIdentity local;
  DeviceIdentity pendingPeer;
  int epoch = 0;
  int members = 1;
  final int maxMembers = 12;
  bool frozen = false;
  bool closed = false;
  bool coordinatorLost = false;
  final List<int> pendingLeaves = <int>[];
  final List<int> pendingRemoves = <int>[];
  final Set<String> seen = <String>{};

  String get pendingSafetyNumber => safetyNumber(local, pendingPeer);

  bool get canSend => !closed && !frozen && !coordinatorLost;

  String? joinVerified(String presented) {
    if (closed) {
      return 'Nearby room is closed.';
    }
    if (members >= maxMembers) {
      return 'Nearby room is full.';
    }
    final expected = pendingSafetyNumber;
    if (!constantTimeEquals(normalizeSafetyNumber(presented), expected)) {
      return 'Safety number did not match. Participant was not added.';
    }
    members += 1;
    pendingLeaves.add(members - 1);
    frozen = true;
    pendingPeer = randomIdentity();
    return null;
  }

  String? proposeRemove() {
    if (closed) {
      return 'Nearby room is closed.';
    }
    if (members <= 1) {
      return 'No participant is available to remove.';
    }
    final target = members - 1;
    if (!pendingRemoves.contains(target)) {
      pendingRemoves.add(target);
    }
    frozen = true;
    return null;
  }

  String? applyCommit(int expectedEpoch) {
    if (closed) {
      return 'Nearby room is closed.';
    }
    if (expectedEpoch != epoch) {
      return 'Stale epoch blocked the commit. Room stays frozen.';
    }
    epoch += 1;
    for (final _ in pendingRemoves) {
      if (members > 1) {
        members -= 1;
      }
    }
    pendingRemoves.clear();
    pendingLeaves.clear();
    frozen = false;
    coordinatorLost = false;
    return null;
  }

  void markCoordinatorLost() {
    frozen = true;
    coordinatorLost = true;
  }

  void close() {
    frozen = true;
    closed = true;
  }

  bool acceptInbound(String messageId, List<int> ciphertext) {
    if (!seen.add(messageId)) {
      return false;
    }
    return ciphertext.isNotEmpty;
  }

  Map<String, Object?> toJson() {
    return <String, Object?>{
      'local': base64Encode(local.publicKey),
      'pending': base64Encode(pendingPeer.publicKey),
      'epoch': epoch,
      'members': members,
      'frozen': frozen,
      'closed': closed,
      'coordinatorLost': coordinatorLost,
      'pendingLeaves': pendingLeaves,
      'pendingRemoves': pendingRemoves,
      'seen': seen.toList(),
    };
  }

  static NearbyRoom fromJson(Map<String, Object?> json) {
    final local = _identityFrom(json['local']);
    final pending = _identityFrom(json['pending']);
    final epoch = json['epoch'];
    final members = json['members'];
    if (epoch is! int || members is! int || epoch < 0 || members < 1 || members > 12) {
      throw const FormatException('nearby room state rejected');
    }
    final room = NearbyRoom(local, pendingPeer: pending);
    room.epoch = epoch;
    room.members = members;
    room.frozen = json['frozen'] == true;
    room.closed = json['closed'] == true;
    room.coordinatorLost = json['coordinatorLost'] == true;
    final leaves = json['pendingLeaves'];
    if (leaves is List) {
      for (final leaf in leaves) {
        if (leaf is! int || leaf < 0) {
          throw const FormatException('nearby room state rejected');
        }
        room.pendingLeaves.add(leaf);
      }
    }
    final removes = json['pendingRemoves'];
    if (removes is List) {
      for (final leaf in removes) {
        if (leaf is! int || leaf < 0) {
          throw const FormatException('nearby room state rejected');
        }
        room.pendingRemoves.add(leaf);
      }
    }
    final seenIds = json['seen'];
    if (seenIds is List) {
      for (final id in seenIds) {
        if (id is! String) {
          throw const FormatException('nearby room state rejected');
        }
        room.seen.add(id);
      }
    }
    return room;
  }
}

DeviceIdentity _identityFrom(Object? value) {
  if (value is! String) {
    throw const FormatException('identity rejected');
  }
  final bytes = base64Decode(value);
  if (bytes.length != 32) {
    throw const FormatException('identity rejected');
  }
  return DeviceIdentity(Uint8List.fromList(bytes));
}

class PersistentRoom {
  int epoch = 0;
  bool stopped = false;
  final List<String> offlineDrafts = <String>[];

  void queueDraft(String text) {
    offlineDrafts.add(text);
  }

  bool staleAgainst(int serverEpoch) => epoch != serverEpoch;

  void stop() {
    stopped = true;
  }

  void applyCommit() {
    if (stopped) {
      return;
    }
    epoch += 1;
  }

  Map<String, Object?> toJson() {
    return <String, Object?>{
      'epoch': epoch,
      'stopped': stopped,
      'offlineDrafts': offlineDrafts.map((text) => base64Encode(utf8.encode(text))).toList(),
    };
  }

  static PersistentRoom fromJson(Map<String, Object?> json) {
    final epoch = json['epoch'];
    if (epoch is! int || epoch < 0) {
      throw const FormatException('persistent room state rejected');
    }
    final room = PersistentRoom();
    room.epoch = epoch;
    room.stopped = json['stopped'] == true;
    final drafts = json['offlineDrafts'];
    if (drafts is List) {
      for (final item in drafts) {
        if (item is! String) {
          throw const FormatException('persistent room state rejected');
        }
        room.offlineDrafts.add(utf8.decode(base64Decode(item)));
      }
    }
    return room;
  }
}
