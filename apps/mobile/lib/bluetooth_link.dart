import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'relay_protocol.dart';

const MethodChannel bluetoothChannel = MethodChannel('in.aeroverse.aeroverse/bluetooth');
const EventChannel bluetoothFramesChannel = EventChannel('in.aeroverse.aeroverse/bluetooth_frames');
const EventChannel bluetoothStatusChannel = EventChannel('in.aeroverse.aeroverse/bluetooth_status');

/// Sends and receives encrypted relay frames over Bluetooth Low Energy through the Android side.
/// It only uses Bluetooth that is already turned on.
class BluetoothRelayLink implements RelayLink {
  BluetoothRelayLink({MethodChannel? channel, this.supported})
      : _channel = channel ?? bluetoothChannel;

  final MethodChannel _channel;
  final bool Function()? supported;
  StreamSubscription<dynamic>? _frames;
  StreamSubscription<dynamic>? _statusEvents;
  void Function(Uint8List frame)? _onFrame;
  bool _open = false;
  bool wanted = false;
  bool started = false;
  Timer? _retry;

  void _scheduleRetry() {
    _retry ??= Timer.periodic(const Duration(seconds: 15), (_) async {
      if (!started || _open || !wanted) {
        return;
      }
      final callback = _onFrame;
      if (callback != null) {
        await start(callback);
      }
    });
  }
  String status = 'Bluetooth relay is off.';

  /// Called when the Bluetooth status text changes.
  void Function()? onStatus;

  bool get available => supported?.call() ?? (!kIsWeb && Platform.isAndroid);

  @override
  bool get isOpen => _open;

  Future<T?> _call<T>(String method, [Map<String, Object?>? arguments]) async {
    try {
      return await _channel.invokeMethod<T>(method, arguments);
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
  }

  Future<bool> hasPermission() async => await _call<bool>('hasPermission') ?? false;

  Future<bool> requestPermission() async => await _call<bool>('requestPermission') ?? false;

  void _setStatus(String text) {
    if (status == text) return;
    status = text;
    onStatus?.call();
  }

  @override
  Future<void> start(void Function(Uint8List frame) onFrame) async {
    _onFrame = onFrame;
    if (!available || !wanted) {
      _open = false;
      started = false;
      return;
    }
    started = true;
    _scheduleRetry();
    _frames ??= bluetoothFramesChannel.receiveBroadcastStream().listen(
      (event) {
        if (event is Uint8List && event.length <= relayMaxFrameBytes) {
          _onFrame?.call(Uint8List.fromList(event));
        } else if (event is List<int> && event.length <= relayMaxFrameBytes) {
          _onFrame?.call(Uint8List.fromList(event));
        }
      },
      onError: (Object _) {},
    );
    _statusEvents ??= bluetoothStatusChannel.receiveBroadcastStream().listen(
      (event) {
        if (event is String) _setStatus(event);
      },
      onError: (Object _) {},
    );
    final result = await _call<String>('start');
    final text = result ?? 'Bluetooth relay is unavailable on this device.';
    _setStatus(text);
    _open = text.startsWith('Bluetooth relay is on');
  }

  @override
  Future<void> send(Uint8List frame) async {
    if (!_open) {
      throw StateError('Bluetooth relay is not running');
    }
    final accepted = await _call<int>('send', <String, Object?>{'frame': frame}) ?? 0;
    if (accepted <= 0) {
      throw StateError('No nearby AeroVerse device is connected over Bluetooth');
    }
  }

  @override
  Future<void> stop() async {
    _open = false;
    started = false;
    _retry?.cancel();
    _retry = null;
    await _frames?.cancel();
    await _statusEvents?.cancel();
    _frames = null;
    _statusEvents = null;
    if (available) {
      await _call<bool>('stop');
    }
    _setStatus('Bluetooth relay is off.');
  }
}

/// Uses local Wi-Fi and, when the user turned it on, Bluetooth for the same encrypted relay frames.
class CombinedRelayLink implements RelayLink {
  CombinedRelayLink({
    required this.wifi,
    required this.bluetooth,
    required this.wifiAllowed,
    required this.bluetoothAllowed,
  });

  final RelayLink wifi;
  final BluetoothRelayLink bluetooth;
  final bool Function() wifiAllowed;
  final bool Function() bluetoothAllowed;
  bool wifiStarted = false;

  @override
  bool get isOpen => (wifiStarted && wifi.isOpen) || bluetooth.isOpen;

  @override
  Future<void> start(void Function(Uint8List frame) onFrame) async {
    Object? wifiError;
    if (wifiAllowed() || !bluetooth.wanted) {
      try {
        await wifi.start(onFrame);
        wifiStarted = true;
      } catch (error) {
        wifiStarted = false;
        wifiError = error;
      }
    } else {
      try {
        await wifi.stop();
      } catch (_) {}
      wifiStarted = false;
    }
    if (bluetooth.wanted && bluetoothAllowed()) {
      await bluetooth.start(onFrame);
    } else if (bluetooth.isOpen) {
      await bluetooth.stop();
    }
    if (!isOpen && wifiError != null) {
      throw wifiError;
    }
  }

  @override
  Future<void> send(Uint8List frame) async {
    var sent = false;
    if (wifiStarted && wifiAllowed()) {
      try {
        await wifi.send(frame);
        sent = true;
      } catch (_) {}
    }
    if (bluetooth.isOpen && bluetoothAllowed()) {
      try {
        await bluetooth.send(frame);
        sent = true;
      } catch (_) {}
    }
    if (!sent) {
      throw StateError('relay frame was not sent');
    }
  }

  @override
  Future<void> stop() async {
    wifiStarted = false;
    try {
      await wifi.stop();
    } finally {
      await bluetooth.stop();
    }
  }
}
