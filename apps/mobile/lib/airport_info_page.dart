import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

import 'local_file_store.dart';
import 'theme.dart';
import 'weather_service.dart' show formatSavedTime;

class _Airport {
  final String icao;
  final String iata;
  final String name;
  final String city;
  final String country;
  final double lat;
  final double lon;
  final int elevationFt;
  final String timezone;

  const _Airport({
    required this.icao,
    required this.iata,
    required this.name,
    required this.city,
    required this.country,
    required this.lat,
    required this.lon,
    required this.elevationFt,
    required this.timezone,
  });
}

const _presetAirports = <_Airport>[
  _Airport(icao: 'VIDP', iata: 'DEL', name: 'Indira Gandhi International', city: 'New Delhi', country: 'India', lat: 28.5665, lon: 77.1031, elevationFt: 777, timezone: 'Asia/Kolkata'),
  _Airport(icao: 'VABB', iata: 'BOM', name: 'Chhatrapati Shivaji Maharaj International', city: 'Mumbai', country: 'India', lat: 19.0896, lon: 72.8656, elevationFt: 39, timezone: 'Asia/Kolkata'),
  _Airport(icao: 'VOBL', iata: 'BLR', name: 'Kempegowda International', city: 'Bangalore', country: 'India', lat: 13.1979, lon: 77.7063, elevationFt: 3000, timezone: 'Asia/Kolkata'),
  _Airport(icao: 'VOMM', iata: 'MAA', name: 'Chennai International', city: 'Chennai', country: 'India', lat: 12.9941, lon: 80.1709, elevationFt: 52, timezone: 'Asia/Kolkata'),
  _Airport(icao: 'VECC', iata: 'CCU', name: 'Netaji Subhas Chandra Bose International', city: 'Kolkata', country: 'India', lat: 22.6547, lon: 88.4467, elevationFt: 16, timezone: 'Asia/Kolkata'),
  _Airport(icao: 'VOHS', iata: 'HYD', name: 'Rajiv Gandhi International', city: 'Hyderabad', country: 'India', lat: 17.2403, lon: 78.4294, elevationFt: 2024, timezone: 'Asia/Kolkata'),
  _Airport(icao: 'VOGO', iata: 'GOI', name: 'Manohar International', city: 'Goa', country: 'India', lat: 15.3808, lon: 73.8314, elevationFt: 184, timezone: 'Asia/Kolkata'),
  _Airport(icao: 'VAJJ', iata: 'JAI', name: 'Jaipur International', city: 'Jaipur', country: 'India', lat: 26.8242, lon: 75.8122, elevationFt: 1263, timezone: 'Asia/Kolkata'),
  _Airport(icao: 'EGLL', iata: 'LHR', name: 'Heathrow', city: 'London', country: 'United Kingdom', lat: 51.4700, lon: -0.4543, elevationFt: 83, timezone: 'Europe/London'),
  _Airport(icao: 'KJFK', iata: 'JFK', name: 'John F Kennedy International', city: 'New York', country: 'United States', lat: 40.6413, lon: -73.7781, elevationFt: 13, timezone: 'America/New_York'),
  _Airport(icao: 'OMDB', iata: 'DXB', name: 'Dubai International', city: 'Dubai', country: 'United Arab Emirates', lat: 25.2532, lon: 55.3657, elevationFt: 62, timezone: 'Asia/Dubai'),
  _Airport(icao: 'WSSS', iata: 'SIN', name: 'Changi', city: 'Singapore', country: 'Singapore', lat: 1.3502, lon: 103.9944, elevationFt: 22, timezone: 'Asia/Singapore'),
];

class AirportInfoPage extends StatefulWidget {
  const AirportInfoPage({super.key, this.client, this.store});

  final http.Client? client;
  final LocalFileStore? store;

  @override
  State<AirportInfoPage> createState() => _AirportInfoPageState();
}

class _AirportInfoPageState extends State<AirportInfoPage> {
  _Airport? _selected;
  bool _loading = false;
  String? _metar;
  String _metarNote = '';
  bool _metarFromCache = false;
  int _request = 0;
  late final http.Client _client = widget.client ?? http.Client();
  late final LocalFileStore _store = widget.store ?? LocalFileStore();
  final TextEditingController _search = TextEditingController();
  List<_Airport> _filtered = _presetAirports;

  @override
  void initState() {
    super.initState();
    _selectAirport(_presetAirports.first);
  }

  @override
  void dispose() {
    _search.dispose();
    if (widget.client == null) {
      _client.close();
    }
    super.dispose();
  }

  static String _cacheName(String icao) => 'metar-${icao.toLowerCase()}.avs';

  void _showSavedMetar(_Airport airport, String failure, int request) {
    String? metar;
    DateTime? savedAt;
    try {
      final saved = _store.read(_cacheName(airport.icao), 'metar');
      if (saved is Map && saved['metar'] is String && (saved['metar'] as String).isNotEmpty) {
        metar = saved['metar'] as String;
        if (saved['saved'] is String) {
          savedAt = DateTime.tryParse(saved['saved'] as String);
        }
      }
    } catch (_) {
      // A damaged cache is treated as unavailable.
    }
    if (!mounted || request != _request) {
      return;
    }
    setState(() {
      _metarFromCache = metar != null;
      if (metar == null) {
        _metar = '$failure No saved METAR is available for ${airport.icao}.';
        _metarNote = '';
      } else {
        _metar = metar;
        _metarNote = savedAt == null
            ? '$failure Showing the last saved METAR.'
            : '$failure Showing the METAR saved on ${formatSavedTime(savedAt)}.';
      }
      _loading = false;
    });
  }

  void _filter(String query) {
    final q = query.toLowerCase();
    setState(() {
      if (q.isEmpty) {
        _filtered = _presetAirports;
      } else {
        _filtered = _presetAirports.where((a) =>
          a.iata.toLowerCase().contains(q) ||
          a.icao.toLowerCase().contains(q) ||
          a.name.toLowerCase().contains(q) ||
          a.city.toLowerCase().contains(q)
        ).toList();
      }
    });
  }

  Future<void> _selectAirport(_Airport airport) async {
    final request = ++_request;
    setState(() {
      _selected = airport;
      _metar = null;
      _metarNote = '';
      _metarFromCache = false;
      _loading = true;
    });
    try {
      final uri = Uri.https('aviationweather.gov', '/api/data/metar', <String, String>{
        'ids': airport.icao,
        'format': 'json',
      });
      final resp = await _client.get(uri).timeout(const Duration(seconds: 8));
      if (request != _request) {
        return;
      }
      if (resp.statusCode == 204) {
        if (mounted) {
          setState(() {
            _metar = 'No METAR data for ${airport.icao}.';
            _loading = false;
          });
        }
        return;
      }
      if (resp.statusCode != 200) {
        _showSavedMetar(airport, 'METAR update failed (${resp.statusCode}).', request);
        return;
      }
      final data = resp.body.trim().isEmpty ? null : jsonDecode(resp.body);
      String? raw;
      if (data is List && data.isNotEmpty && data[0] is Map && data[0]['rawOb'] is String) {
        raw = (data[0]['rawOb'] as String).trim();
      }
      if (raw == null || raw.isEmpty) {
        if (mounted) {
          setState(() {
            _metar = 'No METAR data for ${airport.icao}.';
            _loading = false;
          });
        }
        return;
      }
      final savedAt = DateTime.now().toUtc();
      try {
        _store.write(_cacheName(airport.icao), 'metar', <String, Object>{
          'metar': raw,
          'saved': savedAt.toIso8601String(),
        });
      } catch (_) {
        // The downloaded METAR is still shown if it cannot be saved.
      }
      if (!mounted || request != _request) {
        return;
      }
      setState(() {
        _metar = raw;
        _metarNote = 'Downloaded on ${formatSavedTime(savedAt)}.';
        _loading = false;
      });
    } catch (_) {
      _showSavedMetar(airport, 'Offline or no connection.', request);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Airport info'),
        flexibleSpace: Container(
          decoration: const BoxDecoration(gradient: AeroColors.appBarGradient),
        ),
      ),
      body: Container(
        decoration: const BoxDecoration(gradient: AeroColors.surfaceGradient),
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
          children: [
            TextField(
              controller: _search,
              decoration: const InputDecoration(
                labelText: 'Search airport (IATA, ICAO, city)',
                prefixIcon: Icon(Icons.search, size: 20),
              ),
              onChanged: _filter,
            ),
            const SizedBox(height: 10),
            SizedBox(
              height: 42,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: _filtered.length,
                separatorBuilder: (_, __) => const SizedBox(width: 8),
                itemBuilder: (_, i) {
                  final a = _filtered[i];
                  final sel = a.icao == _selected?.icao;
                  return ChoiceChip(
                    label: Text('${a.iata} - ${a.city}'),
                    selected: sel,
                    onSelected: (_) => _selectAirport(a),
                    selectedColor: AeroColors.sky500,
                    labelStyle: TextStyle(
                      fontSize: 12,
                      color: sel ? AeroColors.navy900 : AeroColors.textSecondary,
                    ),
                  );
                },
              ),
            ),
            if (_selected != null) ...[
              const SizedBox(height: 16),
              AeroCard(
                glowColor: AeroColors.sky500,
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Text(
                            _selected!.iata,
                            style: const TextStyle(fontSize: 28, fontWeight: FontWeight.w700, color: AeroColors.sky400),
                          ),
                          const SizedBox(width: 8),
                          Text(
                            _selected!.icao,
                            style: const TextStyle(fontSize: 16, color: AeroColors.textTertiary),
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Text(
                        _selected!.name,
                        style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: AeroColors.textPrimary),
                      ),
                      Text(
                        '${_selected!.city}, ${_selected!.country}',
                        style: const TextStyle(fontSize: 13, color: AeroColors.textSecondary),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 8),
              AeroCard(
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const SectionHeader('Details'),
                      const SizedBox(height: 8),
                      _row('Coordinates', '${_selected!.lat.toStringAsFixed(4)}, ${_selected!.lon.toStringAsFixed(4)}'),
                      _row('Elevation', '${_selected!.elevationFt} ft (${(_selected!.elevationFt * 0.3048).round()} m)'),
                      _row('Timezone', _selected!.timezone),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 8),
              AeroCard(
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const SectionHeader('Live METAR'),
                      const SizedBox(height: 8),
                      if (_loading)
                        const Center(child: Padding(
                          padding: EdgeInsets.all(12),
                          child: CircularProgressIndicator(strokeWidth: 2),
                        ))
                      else
                        Text(
                          _metar ?? 'Tap an airport to load METAR',
                          style: const TextStyle(
                            fontSize: 13,
                            fontFamily: 'monospace',
                            color: AeroColors.textPrimary,
                            height: 1.5,
                          ),
                        ),
                      if (_metarNote.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(top: 6),
                          child: Text(
                            _metarNote,
                            style: TextStyle(
                              fontSize: 12,
                              color: _metarFromCache ? AeroColors.textSecondary : AeroColors.textTertiary,
                            ),
                          ),
                        ),
                      const SizedBox(height: 8),
                      const Text(
                        'METAR from aviationweather.gov. Data for pilots and aviation enthusiasts.',
                        style: TextStyle(fontSize: 11, color: AeroColors.textTertiary),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _row(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 100,
            child: Text(label, style: const TextStyle(fontSize: 12, color: AeroColors.textTertiary)),
          ),
          Expanded(child: Text(value, style: const TextStyle(fontSize: 13, color: AeroColors.textPrimary))),
        ],
      ),
    );
  }
}
