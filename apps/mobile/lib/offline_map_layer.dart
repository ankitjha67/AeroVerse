import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart' show LatLng;

import 'places.dart';
import 'theme.dart';

/// Draws a coordinate grid and the bundled places list.
/// It needs no network, so the map still shows where you are when map imagery
/// cannot be downloaded.
class OfflinePlacesLayer extends StatelessWidget {
  const OfflinePlacesLayer({
    super.key,
    required this.places,
    this.latitude,
    this.longitude,
    this.route = const <LatLng>[],
  });

  final List<Place> places;
  final double? latitude;
  final double? longitude;
  final List<LatLng> route;

  @override
  Widget build(BuildContext context) {
    final camera = MapCamera.of(context);
    return IgnorePointer(
      child: CustomPaint(
        size: Size.infinite,
        painter: OfflinePlacesPainter(
          camera: camera,
          places: places,
          latitude: latitude,
          longitude: longitude,
          route: route,
        ),
      ),
    );
  }
}

class OfflinePlacesPainter extends CustomPainter {
  OfflinePlacesPainter({
    required this.camera,
    required this.places,
    required this.latitude,
    required this.longitude,
    required this.route,
  });

  final MapCamera camera;
  final List<Place> places;
  final double? latitude;
  final double? longitude;
  final List<LatLng> route;

  Offset _point(double lat, double lon) => camera.latLngToScreenOffset(LatLng(lat, lon));

  double get _gridStep {
    final zoom = camera.zoom;
    if (zoom < 3) return 30;
    if (zoom < 5) return 10;
    if (zoom < 7) return 5;
    if (zoom < 9) return 1;
    if (zoom < 11) return 0.5;
    return 0.1;
  }

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size, Paint()..color = AeroColors.earthDark);
    final bounds = camera.visibleBounds;
    final grid = Paint()
      ..color = AeroColors.earthBorder.withValues(alpha: 0.6)
      ..strokeWidth = 0.6;
    final step = _gridStep;
    final text = TextStyle(fontSize: 9, color: AeroColors.earthTextDim);

    void label(String value, Offset at) {
      final painter = TextPainter(
        text: TextSpan(text: value, style: text),
        textDirection: TextDirection.ltr,
      )..layout();
      painter.paint(canvas, at);
    }

    for (var lat = (bounds.south / step).floor() * step; lat <= bounds.north; lat += step) {
      final y = _point(lat, bounds.west).dy;
      canvas.drawLine(Offset(0, y), Offset(size.width, y), grid);
      label('${lat.abs().toStringAsFixed(step < 1 ? 1 : 0)} ${lat >= 0 ? 'N' : 'S'}', Offset(4, y + 2));
    }
    for (var lon = (bounds.west / step).floor() * step; lon <= bounds.east; lon += step) {
      final x = _point(bounds.south, lon).dx;
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), grid);
      label('${lon.abs().toStringAsFixed(step < 1 ? 1 : 0)} ${lon >= 0 ? 'E' : 'W'}', Offset(x + 2, size.height - 14));
    }

    if (route.length >= 2) {
      final path = Path();
      for (var i = 0; i < route.length; i++) {
        final p = _point(route[i].latitude, route[i].longitude);
        if (i == 0) {
          path.moveTo(p.dx, p.dy);
        } else {
          path.lineTo(p.dx, p.dy);
        }
      }
      canvas.drawPath(
        path,
        Paint()
          ..color = AeroColors.earthAccentCyan.withValues(alpha: 0.5)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5,
      );
    }

    final areaPaint = Paint()
      ..color = AeroColors.earthAccentAmber.withValues(alpha: 0.10)
      ..style = PaintingStyle.fill;
    final dotPaint = Paint()..color = AeroColors.earthAccentAmber;
    final labels = <(Offset, String)>[];
    for (final place in places) {
      if (!bounds.contains(LatLng(place.latitude, place.longitude)) && place.radiusKm == 0) {
        continue;
      }
      final p = _point(place.latitude, place.longitude);
      if (place.isArea) {
        final edge = _point(place.latitude + place.radiusKm / 111.0, place.longitude);
        final radius = (edge - p).distance;
        if (place.radiusKm > 0) {
          canvas.drawCircle(p, radius, areaPaint);
        }
        continue;
      }
      canvas.drawCircle(p, place.kind == 'city' ? 3 : 2, dotPaint);
      labels.add((p, place.name));
    }
    labels.sort((a, b) {
      if (latitude == null || longitude == null) return 0;
      final c = _point(latitude!, longitude!);
      return (a.$1 - c).distanceSquared.compareTo((b.$1 - c).distanceSquared);
    });
    final drawn = <Rect>[];
    for (final entry in labels) {
      final painter = TextPainter(
        text: TextSpan(
          text: entry.$2,
          style: const TextStyle(fontSize: 10, color: AeroColors.earthTextSecondary),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      final origin = entry.$1 + const Offset(5, -6);
      final rect = origin & Size(painter.width, painter.height);
      if (drawn.any(rect.overlaps)) {
        continue;
      }
      if (drawn.length >= 25) {
        break;
      }
      drawn.add(rect);
      painter.paint(canvas, origin);
    }

    if (latitude != null && longitude != null) {
      final p = _point(latitude!, longitude!);
      canvas.drawCircle(p, 9, Paint()..color = AeroColors.earthAccentCyan.withValues(alpha: 0.25));
      canvas.drawCircle(p, 4.5, Paint()..color = AeroColors.earthAccentCyan);
    }
  }

  @override
  bool shouldRepaint(covariant OfflinePlacesPainter oldDelegate) => true;
}
