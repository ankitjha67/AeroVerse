import 'dart:io';

import 'package:flutter/services.dart';

import 'cabin_session.dart';
import 'relay_link.dart';

class CurrentNetwork {
  const CurrentNetwork({
    this.ssid,
    this.ssidUnavailable,
    this.gateway,
    this.address,
    this.connected = false,
    this.interfaces = const <String>[],
  });

  final String? ssid;
  final String? ssidUnavailable;
  final String? gateway;
  final String? address;
  final bool connected;
  final List<String> interfaces;

  /// True when a local interface name suggests this device is providing a hotspot.
  bool get hostingHotspot => interfaces.any((name) {
        final lower = name.toLowerCase();
        return lower.startsWith('ap') || lower.startsWith('swlan') || lower.startsWith('softap');
      });
}

Future<CurrentNetwork> readCurrentNetwork({MethodChannel channel = relayMulticastChannel}) async {
  final interfaces = <String>[];
  final addresses = <String>[];
  try {
    final list = await NetworkInterface.list(includeLoopback: false, type: InternetAddressType.IPv4);
    for (final interface in list) {
      interfaces.add(interface.name);
      final lower = interface.name.toLowerCase();
      if (lower.startsWith('tun') || lower.startsWith('ppp') || lower.startsWith('rmnet') || lower.startsWith('ccmni')) {
        continue;
      }
      for (final address in interface.addresses) {
        addresses.add('${interface.name}: ${address.address}');
      }
    }
  } catch (_) {
    // Interface details stay empty when the platform cannot list them.
  }
  if (!Platform.isAndroid) {
    return CurrentNetwork(
      ssidUnavailable: 'The Wi-Fi network name is read on Android.',
      interfaces: interfaces,
      address: addresses.isEmpty ? null : addresses.join(', '),
    );
  }
  try {
    final response = await channel.invokeMethod<Object?>('currentNetwork');
    if (response is! Map) {
      return CurrentNetwork(ssidUnavailable: 'The current network could not be read.', interfaces: interfaces);
    }
    String? text(String key) {
      final value = response[key];
      return value is String && value.isNotEmpty ? value : null;
    }

    return CurrentNetwork(
      ssid: text('ssid'),
      ssidUnavailable: text('ssidUnavailable'),
      gateway: text('gateway'),
      address: text('address') ?? (addresses.isEmpty ? null : addresses.join(', ')),
      connected: response['connected'] == true,
      interfaces: interfaces,
    );
  } on PlatformException {
    return CurrentNetwork(ssidUnavailable: 'The current network could not be read.', interfaces: interfaces);
  } on MissingPluginException {
    return CurrentNetwork(ssidUnavailable: 'The current network could not be read.', interfaces: interfaces);
  }
}

class RelayParticipant {
  const RelayParticipant({required this.senderId, required this.name, required this.roomName, required this.publicKey});

  final String senderId;
  final String name;
  final String roomName;
  final String publicKey;
}

/// Devices that sent signed messages in conversations this device joined.
List<RelayParticipant> relayParticipants(CabinSession session) {
  final rooms = <String, String>{
    for (final room in session.relay.rooms) room.roomHex: room.name,
  };
  final found = <String, RelayParticipant>{};
  for (final sender in session.messageSenders.values) {
    final roomName = rooms[sender.roomId];
    if (roomName == null || !sender.signatureVerified || sender.senderId == session.relay.localHex) {
      continue;
    }
    found['${sender.roomId}|${sender.senderId}'] = RelayParticipant(
      senderId: sender.senderId,
      name: sender.senderName.isEmpty ? 'Unnamed sender' : sender.senderName,
      roomName: roomName,
      publicKey: sender.publicKey,
    );
  }
  final list = found.values.toList()
    ..sort((a, b) {
      final byRoom = a.roomName.compareTo(b.roomName);
      return byRoom != 0 ? byRoom : a.name.compareTo(b.name);
    });
  return list;
}
