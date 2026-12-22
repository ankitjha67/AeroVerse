import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart' show LatLng;

import 'below_tracker.dart';
import 'offline_map_data.dart';
import 'places.dart';
import 'theme.dart';

/// Draws the offline world map bundled with the app: land, lakes, rivers,
/// country and state borders, and names of places, countries, seas, and regions.
/// It needs no network, so the map works without Wi-Fi or mobile data.
class OfflinePlacesLayer extends StatelessWidget {
  const OfflinePlacesLayer({
    super.key,
    required this.places,
    this.map,
    this.latitude,
    this.longitude,
    this.route = const <LatLng>[],
    this.flightPath = const <FlightPathPoint>[],
  });

  final List<Place> places;
  final OfflineMapData? map;
  final double? latitude;
  final double? longitude;
  final List<LatLng> route;
  final List<FlightPathPoint> flightPath;

  @override
  Widget build(BuildContext context) {
    final camera = MapCamera.of(context);
    return IgnorePointer(
      child: CustomPaint(
        size: Size.infinite,
        painter: OfflinePlacesPainter(
          camera: camera,
          places: places,
          map: map,
          latitude: latitude,
          longitude: longitude,
          route: route,
          flightPath: flightPath,
        ),
      ),
    );
  }
}

class _Label {
  _Label(this.text, this.at, this.style, this.priority, {this.centered = true});

  final String text;
  final Offset at;
  final TextStyle style;
  final double priority;
  final bool centered;
}

class OfflinePlacesPainter extends CustomPainter {
  OfflinePlacesPainter({
    required this.camera,
    required this.places,
    required this.map,
    required this.latitude,
    required this.longitude,
    required this.route,
    this.flightPath = const <FlightPathPoint>[],
  });

  final MapCamera camera;
  final List<Place> places;
  final OfflineMapData? map;
  final double? latitude;
  final double? longitude;
  final List<LatLng> route;
  final List<FlightPathPoint> flightPath;

  static const Color _water = Color(0xFF101820);
  static const Color _land = Color(0xFF2A2D2A);
  static const Color _lake = Color(0xFF16232E);
  static const Color _river = Color(0xFF2C4356);
  static const Color _countryBorder = Color(0xFF6E6A60);
  static const Color _stateBorder = Color(0xFF45443F);
  static const Color _coast = Color(0xFF4E5650);

  Offset _point(double lat, double lon) =>
      camera.latLngToScreenOffset(LatLng(lat, lon));

  double get _gridStep {
    final zoom = camera.zoom;
    if (zoom < 3) return 30;
    if (zoom < 5) return 10;
    if (zoom < 7) return 5;
    if (zoom < 9) return 1;
    if (zoom < 11) return 0.5;
    return 0.1;
  }

  /// Longitude shifted by whole turns so it is close to the map center.
  double _nearCenter(double lon) {
    final center = camera.center.longitude;
    var value = lon;
    while (value - center > 180) {
      value -= 360;
    }
    while (value - center < -180) {
      value += 360;
    }
    return value;
  }

  bool _visible(MapFeature feature, LatLngBounds bounds, double margin) {
    final west = bounds.west - margin;
    final east = bounds.east + margin;
    if (feature.maxLat < bounds.south - margin ||
        feature.minLat > bounds.north + margin) {
      return false;
    }
    for (final shift in const [-360.0, 0.0, 360.0]) {
      if (feature.maxLon + shift >= west && feature.minLon + shift <= east) {
        return true;
      }
    }
    return false;
  }

  /// Longitudes of one ring, kept continuous across the antimeridian and moved
  /// as a whole by whole turns so the ring sits close to the map center.
  /// Moving each point on its own would tear rings that reach past the
  /// antimeridian relative to the center, and the torn outline would fill
  /// oceans or leave land unfilled.
  List<double> _ringLongitudes(List<double> c, double shift) {
    final count = c.length ~/ 2;
    final lons = List<double>.filled(count, 0);
    var offset = 0.0;
    var minLon = double.infinity;
    var maxLon = double.negativeInfinity;
    for (var i = 0; i < count; i++) {
      var lon = c[i * 2] + offset;
      if (i > 0) {
        final previous = lons[i - 1];
        if (lon - previous > 180) {
          offset -= 360;
          lon -= 360;
        } else if (lon - previous < -180) {
          offset += 360;
          lon += 360;
        }
      }
      lons[i] = lon;
      if (lon < minLon) minLon = lon;
      if (lon > maxLon) maxLon = lon;
    }
    final middle = (minLon + maxLon) / 2;
    final turns = ((camera.center.longitude - middle) / 360).round();
    final move = turns * 360.0 + shift;
    if (move != 0) {
      for (var i = 0; i < count; i++) {
        lons[i] += move;
      }
    }
    return lons;
  }

  Path _path(MapFeature feature, Size size,
      {required bool close, double shift = 0, bool? holes}) {
    final path = Path();
    final zoom = camera.zoom;
    // Skip points closer together than about half a pixel.
    final minPixels = 0.5;
    for (final ring in feature.rings) {
      if (holes != null && ring.hole != holes) {
        continue;
      }
      final c = ring.coordinates;
      final lons = _ringLongitudes(c, shift);
      Offset? last;
      var started = false;
      var previousLon = double.nan;
      for (var i = 0; i < c.length; i += 2) {
        final lon = lons[i ~/ 2];
        final lat = c[i + 1];
        // The cut from the Antarctic coast to the south pole along the
        // antimeridian is not a coastline, so it is left out of the outline.
        if (close && lat <= -89.9) {
          continue;
        }
        if (!close && !previousLon.isNaN && (lon - previousLon).abs() > 180) {
          started = false;
        }
        previousLon = lon;
        final p = _point(lat, lon);
        if (last != null &&
            i + 2 < c.length &&
            (p - last).distance < minPixels &&
            zoom < 12) {
          continue;
        }
        if (!started) {
          path.moveTo(p.dx, p.dy);
          started = true;
        } else {
          path.lineTo(p.dx, p.dy);
        }
        last = p;
      }
      if (close) {
        // Antarctica reaches the south pole and runs all the way around it.
        // Its outline crosses the antimeridian along the pole, so after the
        // longitudes are made continuous the outline is closed along the
        // bottom edge of the map. Otherwise the pole and the land around it
        // would be drawn as water.
        var touchesSouthPole = false;
        var minLon = double.infinity;
        var maxLon = double.negativeInfinity;
        for (var i = 0; i < c.length; i += 2) {
          if (c[i + 1] <= -89.9) {
            touchesSouthPole = true;
          }
          final lon = lons[i ~/ 2];
          if (lon < minLon) minLon = lon;
          if (lon > maxLon) maxLon = lon;
        }
        if (touchesSouthPole && maxLon - minLon >= 350 && started) {
          final end = _point(-90, lons[lons.length - 1]);
          final start = _point(-90, lons[0]);
          path.lineTo(end.dx, end.dy);
          path.lineTo(start.dx, start.dy);
        }
        path.close();
      }
    }
    return path;
  }

  Iterable<double> _shifts(MapFeature feature, LatLngBounds bounds) sync* {
    // Rings are placed next to the map center before drawing, so one copy is
    // enough unless the view itself reaches across more than one world.
    final wide = bounds.east - bounds.west > 300 ||
        feature.maxLon - feature.minLon >= 359;
    for (final shift in wide ? const [-360.0, 0.0, 360.0] : const [0.0]) {
      // A feature that spans the whole world, such as the land outline that
      // includes Antarctica, can appear in the view through a copy shifted by
      // a whole turn even when its shifted bounding box lies elsewhere.
      if (feature.maxLon - feature.minLon >= 359 ||
          (feature.maxLon + shift >= bounds.west - 1 &&
              feature.minLon + shift <= bounds.east + 1)) {
        yield shift;
      }
    }
  }

  /// Draws a line through latitude and longitude points. Longitudes stay
  /// continuous across the antimeridian, and the line is moved next to the map
  /// center. A point marked as a segment start begins a new line.
  void _drawLine(
      Canvas canvas, List<(double, double, bool)> points, Paint paint) {
    final segments = <List<(double, double)>>[];
    var current = <(double, double)>[];
    var offset = 0.0;
    double? previous;
    for (final point in points) {
      if (point.$3 && current.isNotEmpty) {
        segments.add(current);
        current = <(double, double)>[];
        offset = 0;
        previous = null;
      }
      var lon = point.$2 + offset;
      if (previous != null) {
        if (lon - previous > 180) {
          offset -= 360;
          lon -= 360;
        } else if (lon - previous < -180) {
          offset += 360;
          lon += 360;
        }
      }
      previous = lon;
      current.add((point.$1, lon));
    }
    if (current.isNotEmpty) {
      segments.add(current);
    }
    for (final segment in segments) {
      if (segment.length < 2) {
        continue;
      }
      var minLon = double.infinity;
      var maxLon = double.negativeInfinity;
      for (final point in segment) {
        minLon = min(minLon, point.$2);
        maxLon = max(maxLon, point.$2);
      }
      final turns =
          ((camera.center.longitude - (minLon + maxLon) / 2) / 360).round();
      for (final copy in const [-360.0, 0.0, 360.0]) {
        final move = turns * 360.0 + copy;
        final path = Path();
        for (var i = 0; i < segment.length; i++) {
          final p = _point(segment[i].$1, segment[i].$2 + move);
          if (i == 0) {
            path.moveTo(p.dx, p.dy);
          } else {
            path.lineTo(p.dx, p.dy);
          }
        }
        canvas.drawPath(path, paint);
      }
    }
  }

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size,
        Paint()..color = map == null ? AeroColors.earthDark : _water);
    final bounds = camera.visibleBounds;
    final zoom = camera.zoom;
    final labels = <_Label>[];

    final grid = Paint()
      ..color =
          AeroColors.earthBorder.withValues(alpha: map == null ? 0.6 : 0.25)
      ..strokeWidth = 0.6;
    final gridText = TextStyle(
        fontFamily: AeroTheme.fontFamily,
        fontSize: 9,
        color: AeroColors.earthTextDim.withValues(alpha: 0.8));

    void gridLabel(String value, Offset at) {
      final painter = TextPainter(
          text: TextSpan(text: value, style: gridText),
          textDirection: TextDirection.ltr)
        ..layout();
      painter.paint(canvas, at);
    }

    final step = _gridStep;
    for (var lat = (bounds.south / step).floor() * step;
        lat <= bounds.north;
        lat += step) {
      final y = _point(lat, bounds.west).dy;
      canvas.drawLine(Offset(0, y), Offset(size.width, y), grid);
      gridLabel(
          '${lat.abs().toStringAsFixed(step < 1 ? 1 : 0)} ${lat >= 0 ? 'N' : 'S'}',
          Offset(4, y + 2));
    }
    for (var lon = (bounds.west / step).floor() * step;
        lon <= bounds.east;
        lon += step) {
      final x = _point(bounds.south, lon).dx;
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), grid);
      final shown = ((lon + 180) % 360 + 360) % 360 - 180;
      gridLabel(
          '${shown.abs().toStringAsFixed(step < 1 ? 1 : 0)} ${shown >= 0 ? 'E' : 'W'}',
          Offset(x + 2, size.height - 14));
    }

    final data = map;
    if (data != null) {
      final landFill = Paint()
        ..color = _land
        ..style = PaintingStyle.fill;
      final coast = Paint()
        ..color = _coast
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.7;
      // Outer outlines and holes are filled separately. Combining overlapping
      // outlines in one even-odd path would cancel the overlap and show water on land.
      final landHole = Paint()
        ..color = _water
        ..style = PaintingStyle.fill;
      final landFeatures = data.layer(layerLand).where((feature) {
        return feature.minZoom <= zoom + 1 && _visible(feature, bounds, 1);
      }).toList();
      for (final feature in landFeatures) {
        for (final shift in _shifts(feature, bounds)) {
          final land =
              _path(feature, size, close: true, shift: shift, holes: false)
                ..fillType = PathFillType.evenOdd;
          canvas.drawPath(land, landFill);
          canvas.drawPath(land, coast);
        }
      }
      for (final feature in landFeatures) {
        if (!feature.rings.any((ring) => ring.hole)) {
          continue;
        }
        for (final shift in _shifts(feature, bounds)) {
          final hole =
              _path(feature, size, close: true, shift: shift, holes: true)
                ..fillType = PathFillType.evenOdd;
          canvas.drawPath(hole, landHole);
          canvas.drawPath(hole, coast);
        }
      }

      final lakeFill = Paint()
        ..color = _lake
        ..style = PaintingStyle.fill;
      final lakeIsland = Paint()
        ..color = _land
        ..style = PaintingStyle.fill;
      final lakeFeatures = data.layer(layerLakes).where((feature) {
        return feature.minZoom <= zoom + 1.5 && _visible(feature, bounds, 1);
      }).toList();
      for (final feature in lakeFeatures) {
        for (final shift in _shifts(feature, bounds)) {
          final lake =
              _path(feature, size, close: true, shift: shift, holes: false)
                ..fillType = PathFillType.evenOdd;
          canvas.drawPath(lake, lakeFill);
        }
      }
      for (final feature in lakeFeatures) {
        if (!feature.rings.any((ring) => ring.hole)) {
          continue;
        }
        for (final shift in _shifts(feature, bounds)) {
          final island =
              _path(feature, size, close: true, shift: shift, holes: true)
                ..fillType = PathFillType.evenOdd;
          canvas.drawPath(island, lakeIsland);
        }
      }
      for (final feature in lakeFeatures) {
        if (feature.name.isNotEmpty &&
            zoom >= max(feature.minZoom, 5) &&
            feature.extent * pow(2, zoom) > 0.6) {
          labels.add(_Label(
            feature.name,
            _point(feature.labelLat, _nearCenter(feature.labelLon)),
            TextStyle(
                fontFamily: AeroTheme.fontFamily,
                fontSize: 10,
                color: const Color(0xFF7FA3BF),
                fontStyle: FontStyle.italic),
            40 + feature.rank.toDouble(),
          ));
        }
      }
      if (zoom >= 4) {
        final riverPaint = Paint()
          ..color = _river
          ..style = PaintingStyle.stroke
          ..strokeWidth = zoom >= 7 ? 1.1 : 0.7;
        final rivers = Path();
        for (final feature in data.layer(layerRivers)) {
          if (feature.minZoom > zoom + 1 || !_visible(feature, bounds, 1)) {
            continue;
          }
          for (final shift in _shifts(feature, bounds)) {
            rivers.addPath(
                _path(feature, size, close: false, shift: shift), Offset.zero);
          }
        }
        canvas.drawPath(rivers, riverPaint);
      }

      if (zoom >= 4.5) {
        final statePaint = Paint()
          ..color = _stateBorder
          ..style = PaintingStyle.stroke
          ..strokeWidth = 0.6;
        final states = Path();
        for (final feature in data.layer(layerStates)) {
          if (!_visible(feature, bounds, 1)) {
            continue;
          }
          for (final shift in _shifts(feature, bounds)) {
            states.addPath(
                _path(feature, size, close: true, shift: shift), Offset.zero);
          }
          if (zoom >= 6 && feature.name.isNotEmpty && feature.rank <= 6) {
            labels.add(_Label(
              feature.name,
              _point(feature.labelLat, _nearCenter(feature.labelLon)),
              TextStyle(
                  fontFamily: AeroTheme.fontFamily,
                  fontSize: 10,
                  color: AeroColors.earthTextDim,
                  letterSpacing: 0.4),
              60 + feature.rank.toDouble(),
            ));
          }
        }
        canvas.drawPath(states, statePaint);
      }

      final borderPaint = Paint()
        ..color = _countryBorder
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.9;
      final borders = Path();
      for (final feature in data.layer(layerCountries)) {
        if (!_visible(feature, bounds, 1)) {
          continue;
        }
        for (final shift in _shifts(feature, bounds)) {
          borders.addPath(
              _path(feature, size, close: true, shift: shift), Offset.zero);
        }
        if (feature.name.isNotEmpty &&
            zoom >= 2 &&
            (zoom >= 4 || feature.rank <= 4) &&
            zoom < 8) {
          labels.add(_Label(
            feature.name.toUpperCase(),
            _point(feature.labelLat, _nearCenter(feature.labelLon)),
            TextStyle(
              fontFamily: AeroTheme.fontFamily,
              fontSize: zoom < 4 ? 9 : 11,
              fontWeight: FontWeight.w600,
              color: AeroColors.earthTextSecondary,
              letterSpacing: 0.8,
            ),
            20 + feature.rank.toDouble(),
          ));
        }
      }
      canvas.drawPath(borders, borderPaint);

      for (final feature in data.layer(layerMarine)) {
        if (feature.name.isEmpty || !_visible(feature, bounds, 0)) {
          continue;
        }
        final show = feature.rank <= 1
            ? zoom < 6
            : (zoom >= 3 + feature.rank * 0.5 && zoom < 11);
        if (!show) {
          continue;
        }
        labels.add(_Label(
          feature.name,
          _point(feature.labelLat, _nearCenter(feature.labelLon)),
          TextStyle(
            fontFamily: AeroTheme.fontFamily,
            fontSize: feature.rank <= 1 ? 12 : 10,
            color: const Color(0xFF6F93AE),
            fontStyle: FontStyle.italic,
            letterSpacing: feature.rank <= 1 ? 1.2 : 0.3,
          ),
          30 + feature.rank.toDouble(),
        ));
      }

      for (final feature in data.layer(layerRegions)) {
        if (feature.name.isEmpty || !_visible(feature, bounds, 0)) {
          continue;
        }
        if (feature.kindName == 'Continent') {
          if (zoom < 3) {
            labels.add(_Label(
              feature.name.toUpperCase(),
              _point(feature.labelLat, _nearCenter(feature.labelLon)),
              TextStyle(
                  fontFamily: AeroTheme.fontFamily,
                  fontSize: 11,
                  color: AeroColors.earthTextDim,
                  letterSpacing: 2,
                  fontWeight: FontWeight.w600),
              10,
            ));
          }
          continue;
        }
        if (zoom >= 4 + feature.rank * 0.4 && zoom < 10) {
          labels.add(_Label(
            feature.name,
            _point(feature.labelLat, _nearCenter(feature.labelLon)),
            TextStyle(
                fontFamily: AeroTheme.fontFamily,
                fontSize: 10,
                color: const Color(0xFF9C9480),
                fontStyle: FontStyle.italic),
            50 + feature.rank.toDouble(),
          ));
        }
      }
    }

    if (route.length >= 2) {
      _drawLine(
        canvas,
        [for (final point in route) (point.latitude, point.longitude, false)],
        Paint()
          ..color = AeroColors.earthAccentCyan.withValues(alpha: 0.5)
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round
          ..strokeWidth = 1.5,
      );
    }

    if (flightPath.length >= 2) {
      _drawLine(
        canvas,
        [
          for (final point in flightPath)
            (point.latitude, point.longitude, point.startsSegment)
        ],
        Paint()
          ..color = AeroColors.earthAccentAmber
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round
          ..strokeWidth = 2.5,
      );
      final first = flightPath.first;
      canvas.drawCircle(
        _point(first.latitude, _nearCenter(first.longitude)),
        3.5,
        Paint()..color = AeroColors.earthAccentAmber,
      );
    }

    final areaPaint = Paint()
      ..color = AeroColors.earthAccentAmber.withValues(alpha: 0.10)
      ..style = PaintingStyle.fill;
    final dotPaint = Paint()..color = AeroColors.earthAccentAmber;
    final visiblePlaces = <(Offset, Place)>[];
    for (final place in places) {
      final lon = _nearCenter(place.longitude);
      if (place.isArea) {
        if (data == null) {
          final p = _point(place.latitude, lon);
          final edge = _point(place.latitude + place.radiusKm / 111.0, lon);
          if (place.radiusKm > 0) {
            canvas.drawCircle(p, (edge - p).distance, areaPaint);
          }
        }
        continue;
      }
      if (!bounds.contains(LatLng(place.latitude, lon)) &&
          !bounds.contains(LatLng(place.latitude, lon + 360)) &&
          !bounds.contains(LatLng(place.latitude, lon - 360))) {
        continue;
      }
      visiblePlaces.add((_point(place.latitude, lon), place));
    }
    if (latitude != null && longitude != null) {
      final c = _point(latitude!, _nearCenter(longitude!));
      visiblePlaces.sort((a, b) =>
          (a.$1 - c).distanceSquared.compareTo((b.$1 - c).distanceSquared));
    }
    final placeLimit = zoom < 5 ? 12 : 30;
    final dotLimit = zoom < 6 ? 30 : 70;
    final minDotGap = zoom < 8 ? 22.0 : 14.0;
    final dotPositions = <Offset>[];
    for (final entry in visiblePlaces) {
      if (dotPositions.length >= dotLimit) {
        break;
      }
      if (dotPositions.any((p) => (p - entry.$1).distance < minDotGap)) {
        continue;
      }
      dotPositions.add(entry.$1);
      canvas.drawCircle(entry.$1, entry.$2.kind == 'city' ? 2.4 : 2, dotPaint);
    }
    for (var i = 0; i < visiblePlaces.length && i < placeLimit; i++) {
      final entry = visiblePlaces[i];
      labels.add(_Label(
        entry.$2.name,
        entry.$1 + const Offset(5, -6),
        const TextStyle(
            fontFamily: AeroTheme.fontFamily,
            fontSize: 10,
            color: AeroColors.earthTextSecondary),
        i < 8 ? 5 + i.toDouble() : 70 + i.toDouble(),
        centered: false,
      ));
    }

    labels.sort((a, b) => a.priority.compareTo(b.priority));
    final drawn = <Rect>[];
    final maxLabels = zoom < 4 ? 30 : 60;
    for (final label in labels) {
      if (drawn.length >= maxLabels) {
        break;
      }
      if (label.at.dx < -50 ||
          label.at.dy < -20 ||
          label.at.dx > size.width + 50 ||
          label.at.dy > size.height + 20) {
        continue;
      }
      final painter = TextPainter(
        text: TextSpan(
          text: label.text,
          style: label.style.copyWith(
            shadows: const [ui.Shadow(color: Color(0xCC000000), blurRadius: 2)],
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      final origin = label.centered
          ? label.at - Offset(painter.width / 2, painter.height / 2)
          : label.at;
      final rect = (origin & Size(painter.width, painter.height)).inflate(2);
      if (drawn.any(rect.overlaps)) {
        continue;
      }
      drawn.add(rect);
      painter.paint(canvas, origin);
    }

    if (latitude != null && longitude != null) {
      final p = _point(latitude!, _nearCenter(longitude!));
      canvas.drawCircle(p, 9,
          Paint()..color = AeroColors.earthAccentCyan.withValues(alpha: 0.25));
      canvas.drawCircle(p, 4.5, Paint()..color = AeroColors.earthAccentCyan);
      canvas.drawCircle(
        p,
        4.5,
        Paint()
          ..color = Colors.white
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1,
      );
    }
  }

  @override
  bool shouldRepaint(covariant OfflinePlacesPainter oldDelegate) => true;
}
