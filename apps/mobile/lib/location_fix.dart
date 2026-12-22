import 'package:flutter/services.dart';

class DeviceFixResult {
  DeviceFixResult({
    required this.status,
    this.latitude,
    this.longitude,
    this.accuracyM,
    this.timestamp,
  });

  final String status;
  final double? latitude;
  final double? longitude;
  final double? accuracyM;
  final DateTime? timestamp;
}

/// Asks for location permission only when the user taps a location action.
Future<bool> ensureLocationPermission() async {
  const channel = MethodChannel('in.aeroverse.aeroverse/location');
  try {
    final granted = await channel.invokeMethod<bool>('hasPermission') ?? false;
    if (granted) {
      return true;
    }
    return await channel.invokeMethod<bool>('requestPermission') ?? false;
  } on MissingPluginException {
    return false;
  } on PlatformException {
    return false;
  }
}

Future<DeviceFixResult> readDeviceFix() async {
  const channel = MethodChannel('in.aeroverse.aeroverse/location');
  try {
    final granted = await channel.invokeMethod<bool>('hasPermission') ?? false;
    if (!granted) {
      final asked = await channel.invokeMethod<bool>('requestPermission') ?? false;
      if (!asked) {
        return DeviceFixResult(status: 'denied');
      }
    }
    final raw = await channel.invokeMethod<dynamic>('readLastFix');
    if (raw is! Map) {
      return DeviceFixResult(status: 'missing');
    }
    final lat = raw['latitude'];
    final lon = raw['longitude'];
    final accuracy = raw['accuracy'];
    final time = raw['time'];
    if (lat is! num || lon is! num || accuracy is! num || time is! num || accuracy < 0) {
      return DeviceFixResult(status: 'missing');
    }
    return DeviceFixResult(
      status: 'fix',
      latitude: lat.toDouble(),
      longitude: lon.toDouble(),
      accuracyM: accuracy.toDouble(),
      timestamp: DateTime.fromMillisecondsSinceEpoch(time.toInt(), isUtc: true),
    );
  } on MissingPluginException {
    return DeviceFixResult(status: 'missing');
  } on PlatformException {
    return DeviceFixResult(status: 'missing');
  }
}
