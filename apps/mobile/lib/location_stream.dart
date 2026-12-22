import 'dart:async';

import 'package:flutter/services.dart';

/// Continuous location from a provider the user already turned on.
///
/// The Android side only listens to GPS or network providers that are
/// already enabled. It never enables a provider, switches a radio, or probes.

class LiveFix {
  LiveFix({
    required this.latitude,
    required this.longitude,
    required this.accuracyM,
    required this.timestamp,
    required this.provider,
    this.altitudeM,
    this.speedMps,
    this.bearingDeg,
  });

  final double latitude;
  final double longitude;
  final double accuracyM;
  final DateTime timestamp;
  final String provider;
  final double? altitudeM;
  final double? speedMps;
  final double? bearingDeg;
}

class LiveLocationEvent {
  LiveLocationEvent.fix(LiveFix this.fix)
      : kind = 'fix',
        code = null;
  LiveLocationEvent.providerDisabled(String this.code)
      : kind = 'provider_disabled',
        fix = null;
  LiveLocationEvent.error(String this.code)
      : kind = 'error',
        fix = null;

  final String kind;
  final LiveFix? fix;
  final String? code;
}

typedef LocationWatcher = Stream<LiveLocationEvent> Function();

const EventChannel _updates = EventChannel('in.aeroverse.aeroverse/location_updates');

double? _optionalNum(Object? value) => value is num ? value.toDouble() : null;

LiveLocationEvent? parseLiveEvent(Object? raw) {
  if (raw is! Map) {
    return null;
  }
  final event = raw['event'];
  if (event == 'provider_disabled') {
    final provider = raw['provider'];
    return LiveLocationEvent.providerDisabled(provider is String ? provider : 'unknown');
  }
  if (event != 'fix') {
    return null;
  }
  final lat = raw['latitude'];
  final lon = raw['longitude'];
  final accuracy = raw['accuracy'];
  final time = raw['time'];
  final provider = raw['provider'];
  if (lat is! num || lon is! num || accuracy is! num || time is! num || accuracy < 0) {
    return null;
  }
  final speed = _optionalNum(raw['speed']);
  final bearing = _optionalNum(raw['bearing']);
  return LiveLocationEvent.fix(
    LiveFix(
      latitude: lat.toDouble(),
      longitude: lon.toDouble(),
      accuracyM: accuracy.toDouble(),
      timestamp: DateTime.fromMillisecondsSinceEpoch(time.toInt(), isUtc: true),
      provider: provider is String ? provider : 'unknown',
      altitudeM: _optionalNum(raw['altitude']),
      speedMps: speed != null && speed >= 0 ? speed : null,
      bearingDeg: bearing != null && bearing >= 0 && bearing < 360 ? bearing : null,
    ),
  );
}

Stream<LiveLocationEvent> watchDeviceLocation() {
  return _updates.receiveBroadcastStream().transform(
        StreamTransformer<dynamic, LiveLocationEvent>.fromHandlers(
          handleData: (raw, sink) {
            final event = parseLiveEvent(raw);
            if (event != null) {
              sink.add(event);
            }
          },
          handleError: (error, stack, sink) {
            sink.add(LiveLocationEvent.error(error is PlatformException ? error.code : 'unavailable'));
          },
        ),
      );
}
