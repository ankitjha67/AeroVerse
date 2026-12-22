import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'cabin_session.dart';
import 'flight_tracker.dart';
import 'theme.dart';

class FlightTrackerPage extends StatefulWidget {
  const FlightTrackerPage({super.key, required this.session});

  final CabinSession session;

  @override
  State<FlightTrackerPage> createState() => _FlightTrackerPageState();
}

class _FlightTrackerPageState extends State<FlightTrackerPage>
    with TickerProviderStateMixin {
  final OpenSkyService _sky = OpenSkyService();
  late final AnimationController _radarController;
  late final AnimationController _fadeController;
  late final Animation<double> _fadeIn;
  late final TabController _tabController;

  String _searchQuery = '';
  bool _searching = false;
  List<AirportFlight> _departures = <AirportFlight>[];
  List<AirportFlight> _arrivals = <AirportFlight>[];
  String _departureStatus = '';
  String _arrivalStatus = '';
  bool _departuresLoaded = false;
  bool _arrivalsLoaded = false;
  int _nearbyRequest = 0;
  int _departureRequest = 0;
  int _arrivalRequest = 0;

  static const _presets = <String, List<double>>{
    'Delhi (DEL)': [28.5665, 77.1031],
    'Mumbai (BOM)': [19.0896, 72.8656],
    'Bangalore (BLR)': [13.1986, 77.7066],
    'Chennai (MAA)': [12.9941, 80.1709],
    'Kolkata (CCU)': [22.6547, 88.4467],
    'Hyderabad (HYD)': [17.2403, 78.4294],
    'London (LHR)': [51.4700, -0.4543],
    'New York (JFK)': [40.6413, -73.7781],
  };

  static const _icaoPresets = <String, String>{
    'Delhi (VIDP)': 'VIDP',
    'Mumbai (VABB)': 'VABB',
    'Bangalore (VOBL)': 'VOBL',
    'Chennai (VOMM)': 'VOMM',
    'Kolkata (VECC)': 'VECC',
    'Hyderabad (VOHS)': 'VOHS',
    'London (EGLL)': 'EGLL',
    'New York (KJFK)': 'KJFK',
  };

  String _selectedPreset = 'Delhi (DEL)';
  String _selectedIcao = 'Delhi (VIDP)';

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 3, vsync: this);
    _radarController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 3),
    )..repeat();
    _fadeController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 600),
    );
    _fadeIn = CurvedAnimation(parent: _fadeController, curve: Curves.easeOut);
    _fadeController.forward();
  }

  @override
  void dispose() {
    _tabController.dispose();
    _radarController.dispose();
    _fadeController.dispose();
    _sky.dispose();
    super.dispose();
  }

  Future<void> _fetchNearby() async {
    final coords = _presets[_selectedPreset]!;
    final request = ++_nearbyRequest;
    setState(() => _searching = true);
    await _sky.fetchFlightsNearby(lat: coords[0], lon: coords[1]);
    if (mounted && request == _nearbyRequest) setState(() => _searching = false);
  }

  Future<void> _fetchDepartures() async {
    final icao = _icaoPresets[_selectedIcao]!;
    final request = ++_departureRequest;
    setState(() {
      _searching = true;
      _departures = <AirportFlight>[];
      _departureStatus = '';
    });
    final result = await _sky.fetchAirportFlights('departure', icao);
    if (!mounted || request != _departureRequest) return;
    setState(() {
      _departures = result.flights;
      _departureStatus = result.status;
      _departuresLoaded = true;
      _searching = false;
    });
  }

  Future<void> _fetchArrivals() async {
    final icao = _icaoPresets[_selectedIcao]!;
    final request = ++_arrivalRequest;
    setState(() {
      _searching = true;
      _arrivals = <AirportFlight>[];
      _arrivalStatus = '';
    });
    final result = await _sky.fetchAirportFlights('arrival', icao);
    if (!mounted || request != _arrivalRequest) return;
    setState(() {
      _arrivals = result.flights;
      _arrivalStatus = result.status;
      _arrivalsLoaded = true;
      _searching = false;
    });
  }

  List<FlightState> get _filtered {
    if (_searchQuery.trim().isEmpty) return _sky.flights;
    final q = _searchQuery.trim().toUpperCase();
    return _sky.flights.where((f) =>
        f.callsign.toUpperCase().contains(q) ||
        f.icao24.toUpperCase().contains(q) ||
        f.originCountry.toUpperCase().contains(q)).toList();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Flight tracker'),
        flexibleSpace: Container(
          decoration: const BoxDecoration(gradient: AeroColors.appBarGradient),
        ),
        bottom: TabBar(
          controller: _tabController,
          tabs: const [
            Tab(text: 'Nearby'),
            Tab(text: 'Departures'),
            Tab(text: 'Arrivals'),
          ],
        ),
      ),
      body: Container(
        decoration: const BoxDecoration(gradient: AeroColors.surfaceGradient),
        child: FadeTransition(
        opacity: _fadeIn,
        child: Column(
          children: <Widget>[
            _RadarHeader(controller: _radarController, loading: _searching),
            AnimatedBuilder(
              animation: _tabController,
              builder: (context, _) {
                final status = switch (_tabController.index) {
                  1 => _departureStatus,
                  2 => _arrivalStatus,
                  _ => _sky.status,
                };
                if (status.isEmpty) {
                  return const SizedBox.shrink();
                }
                return Padding(
                  padding: const EdgeInsets.all(12),
                  child: Text(
                    status,
                    style: const TextStyle(fontSize: 13, color: AeroColors.textSecondary),
                  ),
                );
              },
            ),
            const Padding(
              padding: EdgeInsets.fromLTRB(16, 0, 16, 4),
              child: Text(
                'Flight data comes from OpenSky Network over the internet and is unavailable offline.',
                style: TextStyle(fontSize: 11, color: AeroColors.textTertiary),
              ),
            ),
            Expanded(
              child: TabBarView(
                controller: _tabController,
                children: [
                  _buildNearbyTab(),
                  _buildAirportTab(isDepartures: true),
                  _buildAirportTab(isDepartures: false),
                ],
              ),
            ),
          ],
        ),
      ),
      ),
    );
  }

  Widget _buildNearbyTab() {
    return Column(
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          child: Row(
            children: <Widget>[
              Expanded(
                child: DropdownButtonFormField<String>(
                  initialValue: _selectedPreset,
                  decoration: const InputDecoration(
                    labelText: 'Airport',
                    isDense: true,
                    contentPadding: EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  ),
                  items: _presets.keys.map((name) => DropdownMenuItem(
                    value: name,
                    child: Text(name, style: const TextStyle(fontSize: 13)),
                  )).toList(),
                  onChanged: (v) {
                    if (v != null) setState(() => _selectedPreset = v);
                  },
                ),
              ),
              const SizedBox(width: 8),
              FilledButton(
                onPressed: _searching ? null : _fetchNearby,
                child: const Text('Load flights'),
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: TextField(
            decoration: const InputDecoration(
              labelText: 'Filter by callsign, ICAO, or country',
              isDense: true,
              contentPadding: EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            ),
            onChanged: (v) => setState(() => _searchQuery = v),
          ),
        ),
        Expanded(
          child: _filtered.isEmpty && !_searching
              ? Center(
                  child: Text(
                    _sky.flights.isEmpty
                        ? 'Tap Load flights to list flights near the selected airport.'
                        : 'No flights match the filter.',
                    style: const TextStyle(color: AeroColors.textTertiary),
                  ),
                )
              : ListView.builder(
                  padding: const EdgeInsets.only(bottom: 24),
                  itemCount: _filtered.length,
                  itemBuilder: (context, index) {
                    final f = _filtered[index];
                    return _FlightCard(flight: f, index: index);
                  },
                ),
        ),
      ],
    );
  }

  Widget _buildAirportTab({required bool isDepartures}) {
    return Column(
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          child: Row(
            children: <Widget>[
              Expanded(
                child: DropdownButtonFormField<String>(
                  initialValue: _selectedIcao,
                  decoration: InputDecoration(
                    labelText: isDepartures ? 'Departure airport' : 'Arrival airport',
                    isDense: true,
                    contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  ),
                  items: _icaoPresets.keys.map((name) => DropdownMenuItem(
                    value: name,
                    child: Text(name, style: const TextStyle(fontSize: 13)),
                  )).toList(),
                  onChanged: (v) {
                    if (v != null) setState(() => _selectedIcao = v);
                  },
                ),
              ),
              const SizedBox(width: 8),
              FilledButton(
                onPressed: _searching
                    ? null
                    : isDepartures
                        ? _fetchDepartures
                        : _fetchArrivals,
                child: const Text('Fetch'),
              ),
            ],
          ),
        ),
        Expanded(
          child: (isDepartures ? _departures : _arrivals).isEmpty
              ? Center(
                  child: Text(
                    (isDepartures ? _departuresLoaded : _arrivalsLoaded)
                        ? 'No ${isDepartures ? "departures" : "arrivals"} to show.'
                        : 'Tap Fetch to load ${isDepartures ? "departures" : "arrivals"}.',
                    style: const TextStyle(color: AeroColors.textTertiary),
                  ),
                )
              : ListView.builder(
                  padding: const EdgeInsets.only(bottom: 24),
                  itemCount: (isDepartures ? _departures : _arrivals).length,
                  itemBuilder: (context, index) {
                    final f = (isDepartures ? _departures : _arrivals)[index];
                    return _AirportFlightCard(flight: f, index: index);
                  },
                ),
        ),
      ],
    );
  }
}

class _RadarHeader extends StatelessWidget {
  const _RadarHeader({required this.controller, required this.loading});

  final AnimationController controller;
  final bool loading;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 100,
      width: double.infinity,
      decoration: const BoxDecoration(
        color: AeroColors.surfaceCard,
      ),
      child: Stack(
        alignment: Alignment.center,
        children: <Widget>[
          AnimatedBuilder(
            animation: controller,
            builder: (context, child) {
              return CustomPaint(
                size: const Size(80, 80),
                painter: _RadarPainter(controller.value),
              );
            },
          ),
          if (loading)
            const SizedBox(
              width: 24,
              height: 24,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                color: AeroColors.sky300,
              ),
            ),
          Positioned(
            bottom: 8,
            child: Text(
              loading ? 'Scanning airspace...' : 'ADS-B Flight Tracker',
              style: const TextStyle(
                fontSize: 12,
                color: AeroColors.sky300,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _RadarPainter extends CustomPainter {
  _RadarPainter(this.sweep);

  final double sweep;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = size.width / 2;

    final ringPaint = Paint()
      ..color = AeroColors.sky500.withValues(alpha: 0.3)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.5;
    for (var i = 1; i <= 3; i++) {
      canvas.drawCircle(center, radius * i / 3, ringPaint);
    }

    final crossPaint = Paint()
      ..color = AeroColors.sky500.withValues(alpha: 0.2)
      ..strokeWidth = 0.5;
    canvas.drawLine(Offset(0, center.dy), Offset(size.width, center.dy), crossPaint);
    canvas.drawLine(Offset(center.dx, 0), Offset(center.dx, size.height), crossPaint);

    final sweepAngle = sweep * 2 * 3.14159;
    final sweepPaint = Paint()
      ..color = AeroColors.accent.withValues(alpha: 0.7)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    canvas.drawLine(
      center,
      Offset(
        center.dx + radius * math.cos(sweepAngle),
        center.dy + radius * math.sin(sweepAngle),
      ),
      sweepPaint,
    );
  }

  @override
  bool shouldRepaint(_RadarPainter old) => old.sweep != sweep;
}

class _FlightCard extends StatefulWidget {
  const _FlightCard({required this.flight, required this.index});

  final FlightState flight;
  final int index;

  @override
  State<_FlightCard> createState() => _FlightCardState();
}

class _FlightCardState extends State<_FlightCard>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<Offset> _slideIn;
  late final Animation<double> _fadeIn;
  bool _expanded = false;

  @override
  void initState() {
    super.initState();
    final delay = (widget.index * 0.05).clamp(0.0, 0.5);
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 400),
    );
    _slideIn = Tween<Offset>(
      begin: const Offset(0.3, 0),
      end: Offset.zero,
    ).animate(CurvedAnimation(
      parent: _controller,
      curve: Interval(delay, (delay + 0.5).clamp(0.0, 1.0), curve: Curves.easeOut),
    ));
    _fadeIn = Tween<double>(begin: 0, end: 1).animate(CurvedAnimation(
      parent: _controller,
      curve: Interval(delay, (delay + 0.5).clamp(0.0, 1.0), curve: Curves.easeOut),
    ));
    _controller.forward();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final f = widget.flight;
    return SlideTransition(
      position: _slideIn,
      child: FadeTransition(
        opacity: _fadeIn,
        child: Card(
          margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
          child: InkWell(
            onTap: () => setState(() => _expanded = !_expanded),
            borderRadius: BorderRadius.circular(12),
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Row(
                    children: <Widget>[
                      _HeadingIndicator(heading: f.heading),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            Text(
                              f.callsign.isNotEmpty ? f.callsign : f.icao24,
                              style: const TextStyle(
                                fontWeight: FontWeight.w600,
                                fontSize: 15,
                              ),
                            ),
                            Text(
                              f.originCountry,
                              style: const TextStyle(
                                fontSize: 12,
                                color: AeroColors.textSecondary,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: <Widget>[
                          Text(
                            f.altitude == null ? 'Altitude not reported' : '${f.altitudeFeet} ft',
                            style: const TextStyle(
                              fontWeight: FontWeight.w600,
                              fontSize: 13,
                              color: AeroColors.sky500,
                            ),
                          ),
                          Text(
                            '${f.velocity == null ? 'Speed not reported' : '${f.speedKnots} kts'} ${f.headingLabel}'.trim(),
                            style: const TextStyle(
                              fontSize: 12,
                              color: AeroColors.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                  AnimatedCrossFade(
                    duration: const Duration(milliseconds: 250),
                    crossFadeState: _expanded
                        ? CrossFadeState.showSecond
                        : CrossFadeState.showFirst,
                    firstChild: const SizedBox.shrink(),
                    secondChild: Padding(
                      padding: const EdgeInsets.only(top: 10),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          const Divider(height: 1),
                          const SizedBox(height: 8),
                          _DetailRow('ICAO24', f.icao24),
                          _DetailRow('Position', '${f.latitude.toStringAsFixed(4)}, ${f.longitude.toStringAsFixed(4)}'),
                          _DetailRow(
                            'Altitude',
                            f.altitude == null ? 'Not reported' : '${f.altitudeFeet} ft (${f.altitude!.round()} m)',
                          ),
                          _DetailRow(
                            'Ground speed',
                            f.velocity == null ? 'Not reported' : '${f.speedKnots} kts (${f.velocity!.round()} m/s)',
                          ),
                          _DetailRow(
                            'Heading',
                            f.heading == null ? 'Not reported' : '${f.heading!.round()} deg ${f.headingLabel}',
                          ),
                          _DetailRow(
                            'Vertical rate',
                            f.verticalRate == null
                                ? 'Not reported'
                                : '${f.verticalRate! > 0 ? "+" : ""}${f.verticalRate!.round()} m/s',
                          ),
                          if (f.squawk.isNotEmpty)
                            _DetailRow('Squawk', f.squawk),
                          _DetailRow('On ground', f.onGround ? 'Yes' : 'No'),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _HeadingIndicator extends StatelessWidget {
  const _HeadingIndicator({required this.heading});

  final double? heading;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 36,
      height: 36,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: AeroColors.sky50,
        border: Border.all(color: AeroColors.sky200),
      ),
      child: heading == null
          ? const Icon(Icons.flight, size: 18, color: AeroColors.textTertiary)
          : Transform.rotate(
              angle: heading! * 3.14159 / 180,
              child: const Icon(Icons.navigation, size: 18, color: AeroColors.sky500),
            ),
    );
  }
}

class _DetailRow extends StatelessWidget {
  const _DetailRow(this.label, this.value);

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        children: <Widget>[
          SizedBox(
            width: 110,
            child: Text(
              label,
              style: const TextStyle(fontSize: 12, color: AeroColors.textTertiary),
            ),
          ),
          Expanded(
            child: Text(
              value,
              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w500),
            ),
          ),
        ],
      ),
    );
  }
}

class _AirportFlightCard extends StatelessWidget {
  const _AirportFlightCard({required this.flight, required this.index});
  final AirportFlight flight;
  final int index;

  @override
  Widget build(BuildContext context) {
    return AnimatedContainer(
      duration: Duration(milliseconds: 300 + index * 50),
      curve: Curves.easeOut,
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      child: Card(
        elevation: 1,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(
            children: <Widget>[
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      flight.callsign.isNotEmpty ? flight.callsign : flight.icao24.toUpperCase(),
                      style: const TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 15,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '${flight.departureAirport.isNotEmpty ? flight.departureAirport : "?"}'
                      ' -> '
                      '${flight.arrivalAirport.isNotEmpty ? flight.arrivalAirport : "?"}',
                      style: const TextStyle(
                        fontSize: 13,
                        color: AeroColors.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: <Widget>[
                  Text(
                    flight.departureTime,
                    style: const TextStyle(
                      fontWeight: FontWeight.w600,
                      fontSize: 14,
                      color: AeroColors.sky500,
                    ),
                  ),
                  Text(
                    flight.arrivalTime,
                    style: const TextStyle(
                      fontSize: 12,
                      color: AeroColors.textSecondary,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
