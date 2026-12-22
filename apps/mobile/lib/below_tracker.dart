import 'dart:async';

import 'package:flutter/foundation.dart';

import 'flight_context.dart';
import 'location_fix.dart';
import 'location_stream.dart';
import 'offline_map_data.dart';
import 'places.dart';

/// Live What's below state.
///
/// Position comes from, in order: a fresh device fix (observed, 30 s or less),
/// an aging device fix (estimated, up to 120 s), a schedule estimate from the
/// flight plan (estimated), or nothing (unknown). Labels never upgrade an
/// estimate to observed.

const double maxAccuracyM = 50000;
const double maxGroundSpeedKmh = 1200;

/// A gap longer than this between recorded fixes breaks the drawn flight path,
/// so time spent without location updates is not drawn as a straight flight.
const Duration flightPathGap = Duration(minutes: 10);

class FlightPathPoint {
  const FlightPathPoint(this.latitude, this.longitude, this.time,
      {this.startsSegment = false});

  final double latitude;
  final double longitude;
  final DateTime time;

  /// True when this point follows a gap in location updates.
  final bool startsSegment;
}

class FlightPlan {
  FlightPlan({
    required this.origin,
    required this.destination,
    required this.takeoff,
    required this.minutes,
  });

  final String origin;
  final String destination;
  final DateTime takeoff;
  final int minutes;

  DateTime get arrival => takeoff.add(Duration(minutes: minutes));

  Map<String, Object?> toJson() => <String, Object?>{
        'origin': origin,
        'destination': destination,
        'takeoff': takeoff.toUtc().toIso8601String(),
        'minutes': minutes,
      };

  static FlightPlan? fromJson(Object? json) {
    if (json is! Map) {
      return null;
    }
    final origin = json['origin'];
    final destination = json['destination'];
    final takeoff = json['takeoff'];
    final minutes = json['minutes'];
    if (origin is! String ||
        destination is! String ||
        takeoff is! String ||
        minutes is! int) {
      return null;
    }
    final parsed = DateTime.tryParse(takeoff);
    if (parsed == null ||
        !airports.containsKey(origin) ||
        !airports.containsKey(destination) ||
        origin == destination ||
        minutes < 10 ||
        minutes > 1200) {
      return null;
    }
    return FlightPlan(
        origin: origin,
        destination: destination,
        takeoff: parsed.toUtc(),
        minutes: minutes);
  }
}

class AheadItem {
  const AheadItem(this.place, this.minutes);

  final PlaceDistance place;
  final int? minutes;
}

class BelowView {
  const BelowView({
    required this.source,
    required this.sourceLabel,
    this.latitude,
    this.longitude,
    this.accuracyM,
    this.altitudeM,
    this.speedKmh,
    this.headingDeg,
    this.report,
    this.ahead = const <AheadItem>[],
    this.geography,
  });

  /// Country, state, water, and geographic regions at the position, from the offline map.
  final BelowGeography? geography;

  final String source;
  final String sourceLabel;
  final double? latitude;
  final double? longitude;
  final double? accuracyM;
  final double? altitudeM;
  final double? speedKmh;
  final double? headingDeg;
  final BelowReport? report;
  final List<AheadItem> ahead;

  String get headline {
    final r = report;
    if (r == null) {
      return 'Position unknown';
    }
    final nearest = r.nearest;
    final geo = geography;
    final overWater = geo != null &&
        geo.country == null &&
        !geo.onLand &&
        (geo.lake != null || geo.marine.isNotEmpty);
    if (r.areas.isNotEmpty && (nearest == null || nearest.distanceKm > 15)) {
      final area = r.areas.first.place;
      if (area.kind == 'water' || !overWater) {
        return area.kind == 'water'
            ? 'Over the ${area.name}'
            : 'Over ${area.name}';
      }
    }
    if (nearest == null) {
      return 'No listed place nearby';
    }
    if (nearest.distanceKm <= 15) {
      return 'Over ${nearest.place.name}';
    }
    if (geo != null && geo.country == null) {
      if (geo.lake != null) {
        return 'Over ${geo.lake}';
      }
      if (geo.marine.isNotEmpty) {
        final name = geo.marine.first.name;
        return name.startsWith('The ') ? 'Over $name' : 'Over the $name';
      }
      if (!geo.onLand) {
        return 'Over open water';
      }
    }
    if (nearest.distanceKm <= nearbyKm) {
      return 'Near ${nearest.place.name}';
    }
    if (geo?.country != null) {
      return 'Over ${geo!.state ?? geo.country}';
    }
    return 'No listed place within ${nearbyKm.round()} km';
  }

  String get regionLine {
    final r = report;
    if (r == null) {
      return '';
    }
    final nearest = r.nearest;
    final geo = geography;
    final overWater = geo != null &&
        geo.country == null &&
        !geo.onLand &&
        (geo.lake != null || geo.marine.isNotEmpty);
    if (r.areas.isNotEmpty && (nearest == null || nearest.distanceKm > 15)) {
      if (r.areas.first.place.kind == 'water' || !overWater) {
        return r.areas.first.place.regionLine;
      }
    }
    if (geo != null) {
      if (geo.country != null || geo.marine.isNotEmpty) {
        return geo.locationLine;
      }
    }
    if (nearest != null && nearest.distanceKm <= nearbyKm) {
      return nearest.place.regionLine;
    }
    return '';
  }
}

class BelowTracker extends ChangeNotifier {
  BelowTracker({LocationWatcher? watcher, Future<bool> Function()? permission})
      : _watcher = watcher ?? watchDeviceLocation,
        _permission = permission ?? ensureLocationPermission;

  final LocationWatcher _watcher;
  final Future<bool> Function() _permission;

  List<Place> places = <Place>[];
  String placesSource = 'Places list not loaded.';
  OfflineMapData? offlineMap;
  String mapStatus = 'Loading the offline map.';

  void useOfflineMap(OfflineMapData data) {
    offlineMap = data;
    mapStatus =
        'Offline map from Natural Earth. It works without Wi-Fi or mobile data.';
    notifyListeners();
  }

  void offlineMapFailed(String message) {
    mapStatus = message;
    notifyListeners();
  }

  String status =
      'Tap Follow position to listen to a location provider that is already on.';
  bool following = false;
  bool _suspended = false;
  LiveFix? lastFix;
  double? _derivedSpeedKmh;
  double? _derivedHeadingDeg;
  FlightPlan? plan;
  StreamSubscription<LiveLocationEvent>? _subscription;

  /// Positions recorded from accepted device fixes while Follow position is on.
  /// They stay in memory on this device and are not written to disk.
  final List<FlightPathPoint> flightPath = <FlightPathPoint>[];
  bool _pathBreak = false;
  double flightPathKm = 0;

  static const int _maxPathPoints = 20000;

  double get flightPathDistanceKm => flightPathKm;

  void _recordPath(LiveFix fix) {
    final previous = flightPath.isEmpty ? null : flightPath.last;
    var startsSegment = _pathBreak;
    if (previous != null) {
      final moved = haversineKm(
          previous.latitude, previous.longitude, fix.latitude, fix.longitude);
      if (moved < 0.02 && !startsSegment) {
        return;
      }
      if (fix.timestamp.difference(previous.time) > flightPathGap) {
        startsSegment = true;
      }
      if (!startsSegment) {
        flightPathKm += moved;
      }
    }
    flightPath.add(FlightPathPoint(fix.latitude, fix.longitude, fix.timestamp,
        startsSegment: startsSegment));
    _pathBreak = false;
    if (flightPath.length > _maxPathPoints) {
      _thinPath();
    }
  }

  void _thinPath() {
    final kept = <FlightPathPoint>[flightPath.first];
    for (var i = 1; i < flightPath.length - 1; i++) {
      final point = flightPath[i];
      if (i.isEven || point.startsSegment || flightPath[i + 1].startsSegment) {
        kept.add(point);
      }
    }
    kept.add(flightPath.last);
    flightPath
      ..clear()
      ..addAll(kept);
  }

  void clearFlightPath() {
    flightPath.clear();
    flightPathKm = 0;
    _pathBreak = false;
    notifyListeners();
  }

  void usePlaces(List<Place> loaded, String sourceLabel) {
    places = loaded;
    placesSource = sourceLabel;
    notifyListeners();
  }

  Future<void> start({required bool crewPermission}) async {
    if (!crewPermission) {
      status =
          'Crew stop is active. Location following is paused. The flight plan estimate still works.';
      notifyListeners();
      return;
    }
    if (following) {
      return;
    }
    final granted = await _permission();
    if (!granted) {
      status =
          'Location permission was not granted. The flight plan estimate still works.';
      notifyListeners();
      return;
    }
    following = true;
    _suspended = false;
    status = 'Waiting for a fix from the location provider that is already on.';
    _listen();
    notifyListeners();
  }

  void _listen() {
    _subscription?.cancel();
    _subscription = _watcher().listen(
      handle,
      onError: (Object error) => handle(LiveLocationEvent.error('unavailable')),
      onDone: () {
        if (following && !_suspended) {
          following = false;
          status =
              'Location updates ended. The flight plan estimate still works.';
          notifyListeners();
        }
      },
    );
  }

  void stop(String message) {
    _subscription?.cancel();
    _subscription = null;
    final wasFollowing = following;
    following = false;
    _suspended = false;
    _pathBreak = true;
    if (wasFollowing || message.startsWith('Crew stop')) {
      status = message;
      notifyListeners();
    }
  }

  /// App went to the background. Stop listening but remember the choice.
  void suspend() {
    if (!following) {
      return;
    }
    _suspended = true;
    _pathBreak = true;
    _subscription?.cancel();
    _subscription = null;
  }

  /// App returned to the foreground. Resume only if the user was following.
  void resume({required bool crewPermission}) {
    if (!following || !_suspended) {
      return;
    }
    _suspended = false;
    if (!crewPermission) {
      following = false;
      status =
          'Crew stop is active. Location following is paused. The flight plan estimate still works.';
      notifyListeners();
      return;
    }
    _listen();
  }

  void handle(LiveLocationEvent event) {
    switch (event.kind) {
      case 'fix':
        _accept(event.fix!);
        break;
      case 'provider_disabled':
        status =
            'Location provider ${event.code} was turned off. Showing the last fix or the flight plan estimate.';
        break;
      default:
        _subscription?.cancel();
        _subscription = null;
        following = false;
        switch (event.code) {
          case 'denied':
            status =
                'Location permission was not granted. The flight plan estimate still works.';
            break;
          case 'no_provider':
            status =
                'Location is off on this phone. AeroVerse does not turn it on. The flight plan estimate still works.';
            break;
          default:
            status =
                'Location updates are not available. The flight plan estimate still works.';
        }
    }
    notifyListeners();
  }

  void _accept(LiveFix fix) {
    if (!validCoord(fix.latitude, fix.longitude) || fix.accuracyM < 0) {
      status = 'Fix ignored. Coordinates were not valid.';
      return;
    }
    if (fix.accuracyM > maxAccuracyM) {
      status = 'Fix ignored. Accuracy was worse than 50 km.';
      return;
    }
    final previous = lastFix;
    if (previous != null) {
      final dtS =
          fix.timestamp.difference(previous.timestamp).inMilliseconds / 1000.0;
      if (dtS <= 0) {
        return;
      }
      final distKm = haversineKm(
          previous.latitude, previous.longitude, fix.latitude, fix.longitude);
      final speed = distKm / (dtS / 3600);
      if (speed > maxGroundSpeedKmh) {
        status = 'Fix ignored. It implied a jump faster than 1200 km/h.';
        return;
      }
      if (distKm >= 0.05) {
        _derivedSpeedKmh = speed;
        _derivedHeadingDeg = bearingDeg(
            previous.latitude, previous.longitude, fix.latitude, fix.longitude);
      }
    }
    lastFix = fix;
    if (following) {
      _recordPath(fix);
    }
    status =
        following ? 'Following the device location.' : 'Device fix received.';
  }

  /// Validates and sets a flight plan. Takeoff is HH:MM on the device clock.
  String setPlan(String origin, String destination, String takeoffText,
      String minutesText, DateTime nowLocal) {
    final from = origin.trim().toUpperCase();
    final to = destination.trim().toUpperCase();
    if (!airports.containsKey(from) || !airports.containsKey(to)) {
      return 'Use known airport codes such as DEL and BOM.';
    }
    if (from == to) {
      return 'Origin and destination must differ.';
    }
    final match = RegExp(r'^(\d{1,2}):(\d{2})$').firstMatch(takeoffText.trim());
    final hour = match == null ? null : int.parse(match.group(1)!);
    final minute = match == null ? null : int.parse(match.group(2)!);
    if (hour == null || minute == null || hour > 23 || minute > 59) {
      return 'Enter takeoff time as HH:MM on this phone clock.';
    }
    final minutes = int.tryParse(minutesText.trim());
    if (minutes == null || minutes < 10 || minutes > 1200) {
      return 'Enter planned flight time between 10 and 1200 minutes.';
    }
    var takeoff =
        DateTime(nowLocal.year, nowLocal.month, nowLocal.day, hour, minute);
    if (takeoff.difference(nowLocal).inHours >= 12) {
      takeoff = takeoff.subtract(const Duration(days: 1));
    }
    plan = FlightPlan(
        origin: from,
        destination: to,
        takeoff: takeoff.toUtc(),
        minutes: minutes);
    notifyListeners();
    return 'Flight plan set: $from to $to, $minutes minutes.';
  }

  void clearPlan() {
    plan = null;
    notifyListeners();
  }

  BelowView view(DateTime nowUtc) {
    final fix = lastFix;
    if (fix != null) {
      final ageS = nowUtc.difference(fix.timestamp).inMilliseconds / 1000.0;
      if (ageS <= 120) {
        final observed = ageS <= 30;
        final age = ageS < 0 ? 0 : ageS.round();
        final speedKmh =
            fix.speedMps != null ? fix.speedMps! * 3.6 : _derivedSpeedKmh;
        final heading = fix.bearingDeg ?? _derivedHeadingDeg;
        final label = observed
            ? 'Observed device fix from ${fix.provider}, $age s old, accuracy ${fix.accuracyM.round()} m.'
            : 'Last device fix from ${fix.provider}, $age s old. This is not a current fix.';
        return _build(
          observed ? 'observed' : 'estimated',
          label,
          fix.latitude,
          fix.longitude,
          accuracyM: fix.accuracyM,
          altitudeM: fix.altitudeM,
          speedKmh: speedKmh,
          headingDeg: heading,
        );
      }
    }
    final current = plan;
    if (current != null) {
      final elapsed = nowUtc.difference(current.takeoff).inSeconds / 60.0;
      final fraction = (elapsed / current.minutes).clamp(0.0, 1.0);
      final estimate =
          estimateLeg(current.origin, current.destination, fraction);
      if (estimate.source == 'estimated') {
        final end = airports[current.destination]!;
        final start = airports[current.origin]!;
        final routeKm = haversineKm(start[0], start[1], end[0], end[1]);
        final inFlight = elapsed > 0 && elapsed < current.minutes;
        final heading = fraction < 1
            ? bearingDeg(
                estimate.latitude!, estimate.longitude!, end[0], end[1])
            : null;
        final phase = elapsed <= 0
            ? 'Before planned takeoff. Showing the origin.'
            : elapsed >= current.minutes
                ? 'Past planned arrival. Showing the destination.'
                : '${(fraction * 100).round()}% of planned flight time.';
        return _build(
          'estimated',
          'Schedule estimate for ${current.origin} to ${current.destination}. $phase This is not an observed fix.',
          estimate.latitude!,
          estimate.longitude!,
          speedKmh: inFlight ? routeKm / (current.minutes / 60.0) : null,
          headingDeg: inFlight ? heading : null,
        );
      }
    }
    return const BelowView(
      source: 'unknown',
      sourceLabel: 'Position unknown. Follow position or set a flight plan.',
    );
  }

  BelowView _build(
    String source,
    String label,
    double lat,
    double lon, {
    double? accuracyM,
    double? altitudeM,
    double? speedKmh,
    double? headingDeg,
  }) {
    final report = places.isEmpty
        ? null
        : describeBelow(lat, lon, places, headingDeg: headingDeg);
    final geography = offlineMap?.geographyAt(lat, lon);
    final ahead = <AheadItem>[];
    if (report != null) {
      for (final item in report.ahead) {
        final minutes = speedKmh != null && speedKmh >= 50
            ? (item.distanceKm / speedKmh * 60).round()
            : null;
        ahead.add(AheadItem(item, minutes));
      }
    }
    return BelowView(
      source: source,
      sourceLabel: label,
      latitude: lat,
      longitude: lon,
      accuracyM: accuracyM,
      altitudeM: altitudeM,
      speedKmh: speedKmh,
      headingDeg: headingDeg,
      report: report,
      ahead: ahead,
      geography: geography,
    );
  }

  @override
  void dispose() {
    _subscription?.cancel();
    super.dispose();
  }
}
