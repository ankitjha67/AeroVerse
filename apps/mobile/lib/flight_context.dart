import 'dart:math';

class FlightEstimate {
  FlightEstimate({required this.source, this.latitude, this.longitude});

  final String source;
  final double? latitude;
  final double? longitude;
}

class ObservedSample {
  ObservedSample({
    required this.latitude,
    required this.longitude,
    required this.accuracyM,
    required this.timestamp,
    this.sourceKind = 'entered',
  });

  final double latitude;
  final double longitude;
  final double accuracyM;
  final DateTime timestamp;
  final String sourceKind;
}

class CurrentPosition {
  CurrentPosition({required this.source, this.latitude, this.longitude});

  final String source;
  final double? latitude;
  final double? longitude;
}

double haversineKm(double lat1, double lon1, double lat2, double lon2) {
  const radius = 6371.0;
  final phi1 = lat1 * pi / 180;
  final phi2 = lat2 * pi / 180;
  final dPhi = (lat2 - lat1) * pi / 180;
  final dLambda = (lon2 - lon1) * pi / 180;
  final a = pow(sin(dPhi / 2), 2) + cos(phi1) * cos(phi2) * pow(sin(dLambda / 2), 2);
  return 2 * radius * asin(min(1.0, sqrt(a)));
}

bool validCoord(double lat, double lon) {
  return lat >= -90 && lat <= 90 && lon >= -180 && lon <= 180;
}

bool recordObserved(
  List<ObservedSample> samples,
  double lat,
  double lon,
  double accuracyM,
  DateTime timestamp, {
  String sourceKind = 'entered',
}) {
  if (!validCoord(lat, lon) || accuracyM < 0) {
    return false;
  }
  if (samples.isNotEmpty) {
    final last = samples.last;
    final dist = haversineKm(last.latitude, last.longitude, lat, lon);
    final dtS = timestamp.difference(last.timestamp).inMilliseconds / 1000.0;
    if (dtS > 0 && dist / (dtS / 3600) > 1200) {
      return false;
    }
  }
  samples.add(
    ObservedSample(
      latitude: lat,
      longitude: lon,
      accuracyM: accuracyM,
      timestamp: timestamp,
      sourceKind: sourceKind,
    ),
  );
  return true;
}

CurrentPosition currentPosition(
  List<ObservedSample> samples,
  String origin,
  String destination,
  DateTime now,
) {
  if (samples.isEmpty) {
    final estimate = estimateLeg(origin, destination, 0.5);
    return CurrentPosition(
      source: estimate.source,
      latitude: estimate.latitude,
      longitude: estimate.longitude,
    );
  }
  final last = samples.last;
  final age = now.difference(last.timestamp).inMilliseconds / 1000.0;
  if (age > 120) {
    final estimate = estimateLeg(origin, destination, 0.5);
    if (estimate.source == 'estimated') {
      return CurrentPosition(
        source: 'estimated',
        latitude: estimate.latitude,
        longitude: estimate.longitude,
      );
    }
    return CurrentPosition(source: 'unknown');
  }
  if (age > 30) {
    return CurrentPosition(source: 'estimated', latitude: last.latitude, longitude: last.longitude);
  }
  return CurrentPosition(source: 'observed', latitude: last.latitude, longitude: last.longitude);
}

double? groundSpeedKmh(List<ObservedSample> samples) {
  if (samples.length < 2) {
    return null;
  }
  final a = samples[samples.length - 2];
  final b = samples[samples.length - 1];
  final dist = haversineKm(a.latitude, a.longitude, b.latitude, b.longitude);
  final dtH = b.timestamp.difference(a.timestamp).inMilliseconds / 3600000.0;
  if (dtH <= 0) {
    return null;
  }
  return dist / dtH;
}

const Map<String, List<double>> airports = <String, List<double>>{
  'DEL': <double>[28.5562, 77.1000],
  'BOM': <double>[19.0896, 72.8656],
  'BLR': <double>[13.1986, 77.7066],
  'MAA': <double>[12.9941, 80.1709],
  'CCU': <double>[22.6547, 88.4467],
  'HYD': <double>[17.2403, 78.4294],
  'COK': <double>[10.1520, 76.4019],
  'GOI': <double>[15.3808, 73.8314],
  'AMD': <double>[23.0772, 72.6347],
  'PNQ': <double>[18.5822, 73.9197],
  'JAI': <double>[26.8242, 75.8122],
  'LKO': <double>[26.7606, 80.8893],
  'GAU': <double>[26.1061, 91.5859],
  'IXC': <double>[30.6735, 76.7885],
  'TRV': <double>[8.4821, 76.9200],
  'SXR': <double>[33.9871, 74.7742],
  'PAT': <double>[25.5913, 85.0880],
  'BBI': <double>[20.2444, 85.8178],
  'IDR': <double>[22.7218, 75.8011],
  'NAG': <double>[21.0922, 79.0472],
  'VNS': <double>[25.4524, 82.8593],
  'IXB': <double>[26.6812, 88.3286],
  'VTZ': <double>[17.7212, 83.2245],
  'IXE': <double>[12.9613, 74.8901],
  'CJB': <double>[11.0300, 77.0434],
  'CCJ': <double>[11.1368, 75.9553],
  'IXM': <double>[9.8345, 78.0934],
  'ATQ': <double>[31.7096, 74.7973],
  'IXJ': <double>[32.6891, 74.8374],
  'IXL': <double>[34.1359, 77.5465],
  'DED': <double>[30.1897, 78.1803],
  'BDQ': <double>[22.3362, 73.2263],
  'IXR': <double>[23.3143, 85.3217],
  'RPR': <double>[21.1804, 81.7388],
  'IMF': <double>[24.7600, 93.8967],
  'IXA': <double>[23.8870, 91.2404],
  'VGA': <double>[16.5304, 80.7968],
  'TIR': <double>[13.6325, 79.5433],
  'MYQ': <double>[12.2300, 76.6550],
  'STV': <double>[21.1141, 72.7418],
  'UDR': <double>[24.6177, 73.8961],
  'JDH': <double>[26.2511, 73.0489],
  'DXB': <double>[25.2532, 55.3657],
  'SIN': <double>[1.3644, 103.9915],
  'LHR': <double>[51.4700, -0.4543],
  'JFK': <double>[40.6413, -73.7781],
  'DOH': <double>[25.2731, 51.6081],
  'AUH': <double>[24.4330, 54.6511],
  'BKK': <double>[13.6900, 100.7501],
  'FRA': <double>[50.0379, 8.5622],
  'CDG': <double>[49.0097, 2.5479],
  'AMS': <double>[52.3105, 4.7683],
};

FlightEstimate estimateLeg(String origin, String destination, double fraction) {
  final start = airports[origin.trim().toUpperCase()];
  final end = airports[destination.trim().toUpperCase()];
  if (start == null || end == null) {
    return FlightEstimate(source: 'unknown');
  }
  final clamped = fraction.clamp(0.0, 1.0);
  final point = _interpolate(start[0], start[1], end[0], end[1], clamped);
  return FlightEstimate(source: 'estimated', latitude: point[0], longitude: point[1]);
}

List<double> _interpolate(double lat1, double lon1, double lat2, double lon2, double fraction) {
  final phi1 = lat1 * pi / 180;
  final lam1 = lon1 * pi / 180;
  final phi2 = lat2 * pi / 180;
  final lam2 = lon2 * pi / 180;
  final delta = 2 *
      asin(
        min(
          1.0,
          sqrt(
            pow(sin((phi2 - phi1) / 2), 2) + cos(phi1) * cos(phi2) * pow(sin((lam2 - lam1) / 2), 2),
          ),
        ),
      );
  if (delta == 0) {
    return <double>[lat1, lon1];
  }
  final a = sin((1 - fraction) * delta) / sin(delta);
  final b = sin(fraction * delta) / sin(delta);
  final x = a * cos(phi1) * cos(lam1) + b * cos(phi2) * cos(lam2);
  final y = a * cos(phi1) * sin(lam1) + b * cos(phi2) * sin(lam2);
  final z = a * sin(phi1) + b * sin(phi2);
  final lat = atan2(z, sqrt(x * x + y * y)) * 180 / pi;
  final lon = atan2(y, x) * 180 / pi;
  return <double>[lat, lon];
}
