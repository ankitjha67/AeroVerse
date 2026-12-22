import 'dart:async';
import 'dart:io';
import 'package:flutter/services.dart';

import 'relay_protocol.dart';

const MethodChannel relayMulticastChannel =
    MethodChannel('in.aeroverse.aeroverse/relay');

/// Interfaces that are not the local Wi-Fi network used by relay.
bool isNonLocalRelayInterface(String name) {
  final lower = name.toLowerCase();
  return lower.startsWith('tun') ||
      lower.startsWith('ppp') ||
      lower.startsWith('rmnet') ||
      lower.startsWith('ccmni') ||
      lower.startsWith('dummy') ||
      lower.startsWith('ipsec') ||
      lower.startsWith('wg');
}

/// Broadcast destinations on local Wi-Fi interfaces.
///
/// VPN interfaces are left out. On a phone with a VPN, the limited broadcast
/// address 255.255.255.255 can be routed into the VPN tunnel, and a send to an
/// unreachable VPN broadcast address can close the UDP socket. When a local
/// subnet broadcast address is available, only those addresses are used.
List<InternetAddress> relayBroadcastTargets(
    Iterable<NetworkInterface> interfaces) {
  final targets = <String>{};
  for (final interface in interfaces) {
    if (isNonLocalRelayInterface(interface.name)) {
      continue;
    }
    for (final address in interface.addresses) {
      if (address.type != InternetAddressType.IPv4) {
        continue;
      }
      final parts = address.address.split('.');
      if (parts.length == 4) {
        targets.add('${parts[0]}.${parts[1]}.${parts[2]}.255');
      }
    }
  }
  if (targets.isEmpty) {
    return <InternetAddress>[InternetAddress('255.255.255.255')];
  }
  return targets.map(InternetAddress.new).toList();
}

/// UDP broadcast on the Wi-Fi network the device is already connected to.
/// It does not enable, switch, or join any network.
class WifiLocalRelayLink implements RelayLink {
  WifiLocalRelayLink({this.port = relayPort});

  final int port;
  RawDatagramSocket? _socket;
  StreamSubscription<RawSocketEvent>? _subscription;
  void Function(Uint8List frame)? _onFrame;
  bool _closedByError = false;

  /// False after the socket reports an error or closes, so the relay can open it again.
  @override
  bool get isOpen => _socket != null && !_closedByError;

  /// Android filters broadcast packets unless a multicast lock is held.
  /// The lock only changes packet filtering for this app. It does not enable Wi-Fi.
  Future<void> _multicast(String method) async {
    if (!Platform.isAndroid) {
      return;
    }
    try {
      await relayMulticastChannel.invokeMethod<bool>(method);
    } catch (_) {
      // Reception continues without the lock when the platform call is unavailable.
    }
  }

  /// Runs socket open and close operations one at a time. Overlapping starts could
  /// otherwise leave an earlier socket bound to the relay port after a later start replaced it.
  Future<void> _operations = Future<void>.value();

  Future<void> _serial(Future<void> Function() operation) {
    final next = _operations.then((_) => operation());
    _operations = next.catchError((Object _) {});
    return next;
  }

  @override
  Future<void> start(void Function(Uint8List frame) onFrame) =>
      _serial(() => _start(onFrame));

  Future<void> _start(void Function(Uint8List frame) onFrame) async {
    await _stop();
    _onFrame = onFrame;
    _closedByError = false;
    final socket = await RawDatagramSocket.bind(
      InternetAddress.anyIPv4,
      port,
      reuseAddress: true,
      reusePort: false,
    );
    socket.broadcastEnabled = true;
    await _multicast('acquireMulticastLock');
    _subscription = socket.listen(
      (event) {
        if (event != RawSocketEvent.read) {
          return;
        }
        Datagram? datagram;
        while ((datagram = socket.receive()) != null) {
          final data = datagram!.data;
          if (data.length <= relayMaxFrameBytes) {
            onFrame(Uint8List.fromList(data));
          }
        }
      },
      onError: (Object _) {
        _closedByError = true;
      },
      onDone: () {
        if (identical(_socket, socket)) {
          _closedByError = true;
        }
      },
    );
    _socket = socket;
  }

  @override
  Future<void> send(Uint8List frame) async {
    var socket = _socket;
    if ((socket == null || _closedByError) && _onFrame != null) {
      await start(_onFrame!);
      socket = _socket;
    }
    if (socket == null || _closedByError) {
      throw StateError('relay link is closed');
    }
    var targets = <InternetAddress>[InternetAddress('255.255.255.255')];
    try {
      final interfaces = await NetworkInterface.list(
        includeLoopback: false,
        type: InternetAddressType.IPv4,
      );
      targets = relayBroadcastTargets(interfaces);
    } catch (_) {
      // The limited broadcast address is still used.
    }
    var sent = 0;
    for (var attempt = 0; attempt < 3 && sent == 0; attempt++) {
      if (attempt > 0) {
        await Future<void>.delayed(const Duration(milliseconds: 40));
      }
      for (final target in targets) {
        try {
          sent += socket.send(frame, target, port);
        } catch (_) {
          // Try the remaining broadcast addresses.
        }
      }
    }
    if (sent == 0) {
      throw StateError('relay frame was not sent');
    }
  }

  @override
  Future<void> stop() => _serial(_stop);

  Future<void> _stop() async {
    await _subscription?.cancel();
    _subscription = null;
    _socket?.close();
    _socket = null;
    _onFrame = null;
    _closedByError = false;
    await _multicast('releaseMulticastLock');
  }
}
