import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:http/http.dart' as http;

class FlightState {
  FlightState({
    required this.icao24,
    required this.callsign,
    required this.originCountry,
    required this.latitude,
    required this.longitude,
    required this.altitude,
    required this.velocity,
    required this.heading,
    required this.onGround,
    required this.lastContact,
    required this.verticalRate,
    required this.squawk,
  });

  final String icao24;
  final String callsign;
  final String originCountry;
  final double latitude;
  final double longitude;
  final double? altitude;
  final double? velocity;
  final double? heading;
  final bool onGround;
  final int lastContact;
  final double? verticalRate;
  final String squawk;

  String get altitudeFeet => altitude == null ? 'Not reported' : (altitude! * 3.28084).round().toString();
  String get speedKnots => velocity == null ? 'Not reported' : (velocity! * 1.94384).round().toString();
  String get headingLabel {
    final value = heading;
    if (value == null) return '';
    const labels = ['N', 'NE', 'E', 'SE', 'S', 'SW', 'W', 'NW'];
    final index = ((value + 22.5) / 45).floor() % 8;
    return labels[index < 0 ? index + 8 : index];
  }

  static double? _optional(Object? value) => value is num ? value.toDouble() : null;

  static FlightState? fromJson(List<dynamic> state) {
    if (state.length < 17) return null;
    final lat = state[6];
    final lon = state[5];
    if (lat is! num || lon is! num) return null;
    return FlightState(
      icao24: (state[0] ?? '').toString().trim(),
      callsign: (state[1] ?? '').toString().trim(),
      originCountry: (state[2] ?? '').toString(),
      latitude: lat.toDouble(),
      longitude: lon.toDouble(),
      altitude: _optional(state[7] ?? state[13]),
      velocity: _optional(state[9]),
      heading: _optional(state[10]),
      onGround: state[8] == true,
      lastContact: ((state[4] ?? 0) as num).toInt(),
      verticalRate: _optional(state[11]),
      squawk: (state[14] ?? '').toString(),
    );
  }
}

class AirportFlight {
  AirportFlight({
    required this.icao24,
    required this.callsign,
    required this.departureAirport,
    required this.arrivalAirport,
    required this.firstSeen,
    required this.lastSeen,
  });

  final String icao24;
  final String callsign;
  final String departureAirport;
  final String arrivalAirport;
  final int firstSeen;
  final int lastSeen;

  String get departureTime {
    final dt = DateTime.fromMillisecondsSinceEpoch(firstSeen * 1000);
    return '${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}';
  }

  String get arrivalTime {
    if (lastSeen <= 0) return '--:--';
    final dt = DateTime.fromMillisecondsSinceEpoch(lastSeen * 1000);
    return '${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}';
  }

  static AirportFlight fromJson(Map<String, dynamic> json) {
    return AirportFlight(
      icao24: (json['icao24'] ?? '').toString(),
      callsign: (json['callsign'] ?? '').toString().trim(),
      departureAirport: (json['estDepartureAirport'] ?? '').toString(),
      arrivalAirport: (json['estArrivalAirport'] ?? '').toString(),
      firstSeen: (json['firstSeen'] as num?)?.toInt() ?? 0,
      lastSeen: (json['lastSeen'] as num?)?.toInt() ?? 0,
    );
  }
}

class AirportFlightsResult {
  AirportFlightsResult(this.flights, this.status);

  final List<AirportFlight> flights;
  final String status;
}

class OpenSkyService {
  static const _baseUrl = 'https://opensky-network.org/api';

  OpenSkyService({http.Client? client}) : _client = client ?? http.Client();

  final http.Client _client;
  Timer? _pollTimer;
  List<FlightState> _flights = <FlightState>[];
  String _status = '';
  bool _loading = false;
  DateTime? _receivedAt;
  bool _stale = false;
  String _area = '';
  List<FlightState> get flights => _flights;
  String get status => _status;
  bool get loading => _loading;
  DateTime? get receivedAt => _receivedAt;
  bool get stale => _stale;

  String _failed(String message) {
    if (_flights.isEmpty || _receivedAt == null) {
      return message;
    }
    _stale = true;
    final at = _receivedAt!.toLocal();
    final time = '${at.hour.toString().padLeft(2, '0')}:${at.minute.toString().padLeft(2, '0')}';
    return '$message Showing ${_flights.length} flights received at $time. They are no longer current.';
  }

  void dispose() {
    _pollTimer?.cancel();
    _client.close();
  }

  Future<List<FlightState>> fetchFlightsInArea({
    required double latMin,
    required double latMax,
    required double lonMin,
    required double lonMax,
  }) async {
    _loading = true;
    final area = '$latMin,$latMax,$lonMin,$lonMax';
    if (area != _area) {
      _flights = <FlightState>[];
      _receivedAt = null;
      _stale = false;
      _area = area;
    }
    try {
      final uri = Uri.parse(
        '$_baseUrl/states/all?lamin=$latMin&lamax=$latMax&lomin=$lonMin&lomax=$lonMax',
      );
      final response = await _client.get(uri).timeout(const Duration(seconds: 15));
      if (response.statusCode == 200) {
        final data = json.decode(response.body) as Map<String, dynamic>;
        final states = data['states'] as List<dynamic>?;
        if (states == null || states.isEmpty) {
          _flights = <FlightState>[];
          _status = 'No flights in this area right now.';
        } else {
          _flights = states
              .whereType<List<dynamic>>()
              .map(FlightState.fromJson)
              .whereType<FlightState>()
              .toList();
          _status = '${_flights.length} flights tracked.';
        }
        _receivedAt = DateTime.now();
        _stale = false;
      } else if (response.statusCode == 429) {
        _status = _failed('Rate limited. Wait a moment before refreshing.');
      } else {
        _status = _failed('Flight data service returned ${response.statusCode}.');
      }
    } on TimeoutException {
      _status = _failed('Request timed out.');
    } catch (e) {
      _status = _failed('Offline or no connection.');
    }
    _loading = false;
    return _flights;
  }

  Future<List<FlightState>> fetchFlightsNearby({
    required double lat,
    required double lon,
    double radiusDeg = 2.0,
  }) {
    return fetchFlightsInArea(
      latMin: lat - radiusDeg,
      latMax: lat + radiusDeg,
      lonMin: lon - radiusDeg,
      lonMax: lon + radiusDeg,
    );
  }

  Future<List<FlightState>> fetchAllFlights() async {
    _loading = true;
    try {
      final uri = Uri.parse('$_baseUrl/states/all');
      final response = await _client.get(uri).timeout(const Duration(seconds: 20));
      if (response.statusCode == 200) {
        final data = json.decode(response.body) as Map<String, dynamic>;
        final states = data['states'] as List<dynamic>?;
        if (states != null) {
          _flights = states
              .whereType<List<dynamic>>()
              .map(FlightState.fromJson)
              .whereType<FlightState>()
              .toList();
          _status = '${_flights.length} flights worldwide.';
        }
        _receivedAt = DateTime.now();
        _stale = false;
      } else if (response.statusCode == 429) {
        _status = _failed('Rate limited. Anonymous access allows 1 request per 10 seconds.');
      } else {
        _status = _failed('Flight data service returned ${response.statusCode}.');
      }
    } on TimeoutException {
      _status = _failed('Request timed out.');
    } catch (e) {
      _status = _failed('Offline or no connection.');
    }
    _loading = false;
    return _flights;
  }

  Future<Map<String, dynamic>?> fetchFlightByIcao(String icao24) async {
    try {
      final uri = Uri.parse('$_baseUrl/states/all?icao24=$icao24');
      final response = await _client.get(uri).timeout(const Duration(seconds: 15));
      if (response.statusCode == 200) {
        final data = json.decode(response.body) as Map<String, dynamic>;
        final states = data['states'] as List<dynamic>?;
        if (states != null && states.isNotEmpty) {
          final flight = FlightState.fromJson(states[0] as List<dynamic>);
          if (flight != null) {
            return <String, dynamic>{
              'flight': flight,
              'time': data['time'],
            };
          }
        }
      }
    } catch (_) {}
    return null;
  }

  void startPolling({
    required double lat,
    required double lon,
    double radiusDeg = 2.0,
    Duration interval = const Duration(seconds: 15),
    void Function()? onUpdate,
  }) {
    _pollTimer?.cancel();
    _pollTimer = Timer.periodic(interval, (_) async {
      await fetchFlightsNearby(lat: lat, lon: lon, radiusDeg: radiusDeg);
      onUpdate?.call();
    });
    fetchFlightsNearby(lat: lat, lon: lon, radiusDeg: radiusDeg).then((_) {
      onUpdate?.call();
    });
  }

  void stopPolling() {
    _pollTimer?.cancel();
    _pollTimer = null;
  }

  Future<List<AirportFlight>> fetchDepartures(String icaoAirport, {int hoursAgo = 2}) async {
    return _fetchAirportFlights('departure', icaoAirport, hoursAgo);
  }

  Future<List<AirportFlight>> fetchArrivals(String icaoAirport, {int hoursAgo = 2}) async {
    return _fetchAirportFlights('arrival', icaoAirport, hoursAgo);
  }

  Future<List<AirportFlight>> _fetchAirportFlights(String type, String icaoAirport, int hoursAgo) async {
    final result = await fetchAirportFlights(type, icaoAirport, hoursAgo: hoursAgo);
    _status = result.status;
    return result.flights;
  }

  Future<AirportFlightsResult> fetchAirportFlights(String type, String icaoAirport, {int hoursAgo = 2}) async {
    try {
      final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
      final begin = now - (hoursAgo * 3600);
      final uri = Uri.parse(
        '$_baseUrl/flights/$type?airport=$icaoAirport&begin=$begin&end=$now',
      );
      final response = await _client.get(uri).timeout(const Duration(seconds: 15));
      if (response.statusCode == 200) {
        final data = json.decode(response.body);
        if (data is! List) {
          return AirportFlightsResult(const <AirportFlight>[], 'Flight data service returned an unexpected response.');
        }
        final result = data
            .whereType<Map<String, dynamic>>()
            .map(AirportFlight.fromJson)
            .toList();
        if (result.isEmpty) {
          return AirportFlightsResult(result, 'No ${type}s found for $icaoAirport in the last $hoursAgo hours.');
        }
        return AirportFlightsResult(result, '${result.length} ${type}s found for $icaoAirport.');
      } else if (response.statusCode == 429) {
        return AirportFlightsResult(const <AirportFlight>[], 'Rate limited. Wait a moment.');
      } else if (response.statusCode == 404) {
        return AirportFlightsResult(const <AirportFlight>[], 'No ${type}s found for $icaoAirport in the last $hoursAgo hours.');
      }
      return AirportFlightsResult(const <AirportFlight>[], 'Flight data service returned ${response.statusCode}.');
    } on TimeoutException {
      return AirportFlightsResult(const <AirportFlight>[], 'Request timed out.');
    } catch (e) {
      return AirportFlightsResult(const <AirportFlight>[], 'Offline or no connection.');
    }
  }

  static double distanceKm(double lat1, double lon1, double lat2, double lon2) {
    const r = 6371.0;
    final dLat = _toRad(lat2 - lat1);
    final dLon = _toRad(lon2 - lon1);
    final a = sin(dLat / 2) * sin(dLat / 2) +
        cos(_toRad(lat1)) * cos(_toRad(lat2)) * sin(dLon / 2) * sin(dLon / 2);
    return r * 2 * atan2(sqrt(a), sqrt(1 - a));
  }

  static double _toRad(double deg) => deg * pi / 180;
}
