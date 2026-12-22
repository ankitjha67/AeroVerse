import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/services.dart';

/// Microphone level from the phone microphone. Samples are measured and discarded.
/// The value is dBFS, decibels relative to full scale. It is not a calibrated
/// sound pressure level, because phone microphones are not calibrated for that.

class MicrophoneLevel {
  const MicrophoneLevel(this.dbfs, this.time);

  final double dbfs;
  final DateTime time;
}

class MicrophoneError implements Exception {
  MicrophoneError(this.code);

  final String code;
}

const MethodChannel _microphonePermission = MethodChannel('in.aeroverse.aeroverse/microphone');
const EventChannel _microphoneLevels = EventChannel('in.aeroverse.aeroverse/microphone_levels');
const EventChannel _pressure = EventChannel('in.aeroverse.aeroverse/pressure');

Future<bool> ensureMicrophonePermission() async {
  try {
    final granted = await _microphonePermission.invokeMethod<bool>('hasPermission') ?? false;
    if (granted) {
      return true;
    }
    return await _microphonePermission.invokeMethod<bool>('requestPermission') ?? false;
  } on MissingPluginException {
    return false;
  } on PlatformException {
    return false;
  }
}

MicrophoneLevel? parseMicrophoneLevel(Object? raw) {
  if (raw is! Map) {
    return null;
  }
  final dbfs = raw['dbfs'];
  final time = raw['time'];
  if (dbfs is! num || time is! num || !dbfs.isFinite) {
    return null;
  }
  return MicrophoneLevel(
    dbfs.toDouble().clamp(-120.0, 0.0),
    DateTime.fromMillisecondsSinceEpoch(time.toInt(), isUtc: true),
  );
}

Stream<MicrophoneLevel> watchMicrophoneLevel() {
  return _microphoneLevels.receiveBroadcastStream().transform(
        StreamTransformer<dynamic, MicrophoneLevel>.fromHandlers(
          handleData: (raw, sink) {
            final level = parseMicrophoneLevel(raw);
            if (level != null) {
              sink.add(level);
            }
          },
          handleError: (error, stack, sink) {
            sink.addError(MicrophoneError(error is PlatformException ? error.code : 'unavailable'));
          },
        ),
      );
}

class PressureReading {
  const PressureReading(this.hpa, this.time);

  final double hpa;
  final DateTime time;
}

class PressureError implements Exception {
  PressureError(this.code);

  final String code;
}

PressureReading? parsePressure(Object? raw) {
  if (raw is! Map) {
    return null;
  }
  final hpa = raw['hpa'];
  final time = raw['time'];
  if (hpa is! num || time is! num || !hpa.isFinite || hpa <= 0 || hpa > 1200) {
    return null;
  }
  return PressureReading(
    hpa.toDouble(),
    DateTime.fromMillisecondsSinceEpoch(time.toInt(), isUtc: true),
  );
}

Stream<PressureReading> watchPressure() {
  return _pressure.receiveBroadcastStream().transform(
        StreamTransformer<dynamic, PressureReading>.fromHandlers(
          handleData: (raw, sink) {
            final reading = parsePressure(raw);
            if (reading != null) {
              sink.add(reading);
            }
          },
          handleError: (error, stack, sink) {
            sink.addError(PressureError(error is PlatformException ? error.code : 'unavailable'));
          },
        ),
      );
}

/// Pressure altitude in feet from the International Standard Atmosphere.
/// The sea-level reference is 1013.25 hPa.
double pressureAltitudeFeet(double hpa) {
  if (hpa <= 0) {
    throw ArgumentError.value(hpa, 'hpa', 'Pressure must be positive.');
  }
  return 145366.45 * (1 - math.pow(hpa / 1013.25, 0.190284));
}
