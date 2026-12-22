import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import 'below_tracker.dart';
import 'cabin_session.dart';
import 'flight_context.dart';
import 'offline_map_data.dart';
import 'offline_map_layer.dart';
import 'places.dart';
import 'theme.dart';

Future<String> loadBundledPlaces() =>
    rootBundle.loadString('assets/places_v1.csv');

String formatCoordinate(double lat, double lon) {
  final ns = lat >= 0 ? 'N' : 'S';
  final ew = lon >= 0 ? 'E' : 'W';
  return '${lat.abs().toStringAsFixed(4)} $ns, ${lon.abs().toStringAsFixed(4)} $ew';
}

String formatDistance(double km) =>
    km < 10 ? '${km.toStringAsFixed(1)} km' : '${km.round()} km';

class BelowPage extends StatefulWidget {
  const BelowPage({
    super.key,
    required this.session,
    this.loadBundled = loadBundledPlaces,
    this.loadWorldPlaces = loadBundledWorldPlaces,
    this.loadOfflineMap = loadBundledOfflineMap,
    this.clock,
  });

  final CabinSession session;
  final Future<String> Function() loadBundled;
  final Future<List<Place>> Function() loadWorldPlaces;
  final Future<OfflineMapData> Function() loadOfflineMap;
  final DateTime Function()? clock;

  @override
  State<BelowPage> createState() => _BelowPageState();
}

class _BelowPageState extends State<BelowPage> with WidgetsBindingObserver {
  final TextEditingController _origin = TextEditingController();
  final TextEditingController _destination = TextEditingController();
  final TextEditingController _takeoff = TextEditingController();
  final TextEditingController _minutes = TextEditingController();
  final MapController _mapController = MapController();
  Timer? _ticker;
  String _loadError = '';
  double _mapZoom = 7.0;
  String _worldPlacesError = '';

  List<LatLng> _route() {
    final plan = tracker.plan;
    if (plan == null) {
      return const <LatLng>[];
    }
    final points = <LatLng>[];
    for (var i = 0; i <= 40; i++) {
      final estimate = estimateLeg(plan.origin, plan.destination, i / 40);
      if (estimate.latitude != null && estimate.longitude != null) {
        points.add(LatLng(estimate.latitude!, estimate.longitude!));
      }
    }
    return points;
  }

  CabinSession get session => widget.session;
  BelowTracker get tracker => widget.session.below;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    tracker.addListener(_changed);
    final plan = tracker.plan;
    _origin.text = plan?.origin ?? session.exportOrigin;
    _destination.text = plan?.destination ?? session.exportDestination;
    if (plan != null) {
      final local = plan.takeoff.toLocal();
      _takeoff.text =
          '${local.hour.toString().padLeft(2, '0')}:${local.minute.toString().padLeft(2, '0')}';
      _minutes.text = plan.minutes.toString();
    }
    _ticker = Timer.periodic(const Duration(seconds: 5), (_) => _changed());
    _loadPlaces();
    _loadOfflineMap();
  }

  Future<void> _loadOfflineMap() async {
    if (tracker.offlineMap != null) {
      return;
    }
    try {
      final map = await widget.loadOfflineMap();
      if (mounted) {
        tracker.useOfflineMap(map);
      }
    } catch (error) {
      if (mounted) {
        tracker.offlineMapFailed(
            'The offline map could not be loaded. The places list is still shown.');
      }
    }
  }

  Future<void> _loadPlaces() async {
    try {
      final text = await widget.loadBundled();
      if (!mounted) {
        return;
      }
      setState(() {
        session.loadPlaces(text);
        _loadError = '';
      });
      try {
        final world = await widget.loadWorldPlaces();
        if (mounted) {
          setState(() {
            session.loadWorldPlaces(world);
            _worldPlacesError = '';
          });
        }
      } catch (error) {
        if (mounted) {
          setState(() => _worldPlacesError =
              'Worldwide places could not be loaded. The built-in places list is still used.');
        }
      }
    } on PlacesException catch (error) {
      if (mounted) {
        setState(() => _loadError =
            'Built-in places list was rejected: ${error.message}.');
      }
    } on FlutterError {
      if (mounted) {
        setState(
            () => _loadError = 'Built-in places list could not be loaded.');
      }
    }
  }

  void _changed() {
    if (mounted) {
      final now = (widget.clock ?? DateTime.now)().toUtc();
      final v = tracker.view(now);
      if (v.latitude != null && v.longitude != null) {
        try {
          _mapController.move(LatLng(v.latitude!, v.longitude!), _mapZoom);
        } catch (_) {}
      }
      setState(() {});
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden) {
      tracker.suspend();
    } else if (state == AppLifecycleState.resumed) {
      tracker.resume(crewPermission: session.policy.crewPermission);
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    tracker.removeListener(_changed);
    tracker.stop('Stopped following when What\'s below was closed.');
    _ticker?.cancel();
    _origin.dispose();
    _destination.dispose();
    _takeoff.dispose();
    _minutes.dispose();
    super.dispose();
  }

  Widget _flightPathCard() {
    final path = tracker.flightPath;
    final String summary;
    if (path.isEmpty) {
      summary = tracker.following
          ? 'Recording the flight path from device location. Waiting for the first position.'
          : 'Tap Follow position to record the flight path from device location. It works without Wi-Fi or mobile data.';
    } else {
      final start = path.first.time.toLocal();
      final end = path.last.time.toLocal();
      String clock(DateTime t) =>
          '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';
      summary =
          '${path.length} ${path.length == 1 ? 'position' : 'positions'} recorded from '
          '${clock(start)} to ${clock(end)}. Distance along the recorded path: ${formatDistance(tracker.flightPathDistanceKm)}.';
    }
    return _earthCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Flight path',
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w600,
              color: AeroColors.earthTextPrimary,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            summary,
            style: const TextStyle(
                fontSize: 12, color: AeroColors.earthTextSecondary),
          ),
          const SizedBox(height: 4),
          const Text(
            'The amber line on the map is the path recorded from this device. '
            'The cyan line is the planned route from the flight plan. '
            'The recorded path stays in memory on this device while AeroVerse is open.',
            style: TextStyle(fontSize: 11, color: AeroColors.earthTextDim),
          ),
          if (path.isNotEmpty)
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton(
                onPressed: () async {
                  final confirmed = await showDialog<bool>(
                    context: context,
                    builder: (context) => AlertDialog(
                      title: const Text('Clear flight path?'),
                      content: const Text(
                          'The recorded flight path will be removed from this device.'),
                      actions: [
                        TextButton(
                          onPressed: () => Navigator.of(context).pop(false),
                          child: const Text('Cancel'),
                        ),
                        TextButton(
                          onPressed: () => Navigator.of(context).pop(true),
                          child: const Text('Clear'),
                        ),
                      ],
                    ),
                  );
                  if (confirmed == true) {
                    tracker.clearFlightPath();
                  }
                },
                child: const Text('Clear flight path'),
              ),
            ),
        ],
      ),
    );
  }

  Widget _hudLabel(String title) {
    return Padding(
      padding: const EdgeInsets.only(top: 24, bottom: 8),
      child: Row(
        children: [
          Text(
            title,
            style: const TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w500,
              color: AeroColors.earthTextSecondary,
            ),
          ),
        ],
      ),
    );
  }

  Widget _dataRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          SizedBox(
            width: 110,
            child: Text(
              label,
              style: const TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w500,
                color: AeroColors.earthTextDim,
                letterSpacing: 0.3,
              ),
            ),
          ),
          Expanded(
            child: Text(
              value,
              style: const TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w500,
                color: AeroColors.earthTextPrimary,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _earthCard({required Widget child, Color? accentColor}) {
    return Container(
      margin: const EdgeInsets.symmetric(vertical: 4),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AeroColors.earthCard,
        borderRadius: BorderRadius.circular(16),
      ),
      child: child,
    );
  }

  Widget _placeTile(PlaceDistance item, {String? trailing}) {
    final place = item.place;
    return _earthCard(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 8,
            height: 8,
            margin: const EdgeInsets.only(top: 5, right: 10),
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: AeroColors.earthAccentCyan,
            ),
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${place.name}, ${formatDistance(item.distanceKm)} ${item.direction}',
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: AeroColors.earthTextPrimary,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  '${place.kindLabel}. ${place.regionLine}. ${place.summary}',
                  style: const TextStyle(
                      fontSize: 12, color: AeroColors.earthTextSecondary),
                ),
              ],
            ),
          ),
          if (trailing != null)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(
                color: AeroColors.earthAccentAmber.withValues(alpha: 0.15),
                borderRadius: BorderRadius.circular(6),
              ),
              child: Text(
                trailing,
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: AeroColors.earthAccentAmber,
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _satelliteMap(double? lat, double? lon, List<PlaceDistance> nearby) {
    final center = (lat != null && lon != null)
        ? LatLng(lat, lon)
        : const LatLng(20.5937, 78.9629);
    final markers = <Marker>[];
    if (lat != null && lon != null) {
      markers.add(Marker(
        point: LatLng(lat, lon),
        width: 20,
        height: 20,
        child: Container(
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: AeroColors.earthAccentCyan,
            border: Border.all(color: Colors.white, width: 2),
          ),
        ),
      ));
    }
    for (final item in nearby.take(8)) {
      markers.add(Marker(
        point: LatLng(item.place.latitude, item.place.longitude),
        width: 10,
        height: 10,
        child: Container(
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: AeroColors.earthAccentAmber,
            border: Border.all(color: Colors.white, width: 1),
          ),
        ),
      ));
    }
    return Container(
      decoration: const BoxDecoration(color: AeroColors.earthDark),
      clipBehavior: Clip.antiAlias,
      child: Stack(
        children: [
          FlutterMap(
            mapController: _mapController,
            options: MapOptions(
              initialCenter: center,
              initialZoom: _mapZoom,
              minZoom: 2,
              maxZoom: 18,
              backgroundColor: AeroColors.earthDark,
              onPositionChanged: (pos, _) {
                _mapZoom = pos.zoom;
              },
            ),
            children: [
              OfflinePlacesLayer(
                places: tracker.places,
                map: tracker.offlineMap,
                latitude: lat,
                longitude: lon,
                route: _route(),
                flightPath: tracker.flightPath,
              ),
              MarkerLayer(markers: markers),
            ],
          ),
          Positioned(
            right: 8,
            bottom: 8,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                _mapButton(Icons.add, () {
                  _mapController.move(
                      _mapController.camera.center, _mapZoom + 1);
                }),
                const SizedBox(height: 4),
                _mapButton(Icons.remove, () {
                  _mapController.move(
                      _mapController.camera.center, _mapZoom - 1);
                }),
              ],
            ),
          ),
          Positioned(
            left: 8,
            bottom: 8,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              decoration: BoxDecoration(
                color: AeroColors.earthDark.withValues(alpha: 0.7),
                borderRadius: BorderRadius.circular(4),
              ),
              child: Text(
                tracker.offlineMap == null
                    ? 'Offline places map'
                    : 'Offline map. $offlineMapAttribution',
                style: const TextStyle(
                    fontSize: 9, color: AeroColors.earthTextDim),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _mapButton(IconData icon, VoidCallback onPressed) {
    return Material(
      color: AeroColors.earthDark.withValues(alpha: 0.7),
      borderRadius: BorderRadius.circular(4),
      child: InkWell(
        onTap: onPressed,
        borderRadius: BorderRadius.circular(4),
        child: Padding(
          padding: const EdgeInsets.all(6),
          child: Icon(icon, size: 18, color: AeroColors.earthTextPrimary),
        ),
      ),
    );
  }

  InputDecoration _earthInput(String label) {
    return InputDecoration(
      labelText: label,
      labelStyle: const TextStyle(color: AeroColors.earthTextDim, fontSize: 13),
      filled: true,
      fillColor: AeroColors.earthCard,
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(8),
        borderSide: const BorderSide(color: AeroColors.earthBorder),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(8),
        borderSide: const BorderSide(color: AeroColors.earthBorder),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(8),
        borderSide:
            const BorderSide(color: AeroColors.earthAccentCyan, width: 1.5),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final now = (widget.clock ?? DateTime.now)().toUtc();
    final view = tracker.view(now);
    final report = view.report;
    final sourceColor = view.source == 'observed'
        ? AeroColors.earthAccentGreen
        : view.source == 'estimated'
            ? AeroColors.earthGlow
            : AeroColors.earthTextDim;

    return Theme(
      data: Theme.of(context).copyWith(
        textSelectionTheme: const TextSelectionThemeData(
          cursorColor: AeroColors.earthAccentCyan,
          selectionColor: Color(0x4422D3EE),
        ),
      ),
      child: Scaffold(
        backgroundColor: AeroColors.earthDark,
        appBar: AppBar(
          backgroundColor: AeroColors.earthDark,
          foregroundColor: AeroColors.earthTextPrimary,
          elevation: 0,
          title: const Text(
            'What\'s below',
            style: TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.w600,
              color: AeroColors.earthTextPrimary,
            ),
          ),
          bottom: PreferredSize(
            preferredSize: const Size.fromHeight(1),
            child: Container(
              height: 1,
              color: AeroColors.border,
            ),
          ),
        ),
        body: ListView(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
          children: <Widget>[
            ClipRRect(
              borderRadius: BorderRadius.circular(20),
              child: ColoredBox(
                color: AeroColors.earthMid,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    SizedBox(
                      height: 280,
                      child: _satelliteMap(
                        view.latitude,
                        view.longitude,
                        report?.nearby ?? [],
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            view.headline,
                            style: const TextStyle(
                              fontSize: 26,
                              fontWeight: FontWeight.w500,
                              color: AeroColors.earthTextPrimary,
                              letterSpacing: -0.4,
                            ),
                          ),
                          if (view.regionLine.isNotEmpty)
                            Padding(
                              padding: const EdgeInsets.only(top: 4),
                              child: Text(
                                view.regionLine,
                                style: const TextStyle(
                                    fontSize: 14,
                                    color: AeroColors.earthTextSecondary),
                              ),
                            ),
                          const SizedBox(height: 10),
                          Align(
                            alignment: Alignment.centerLeft,
                            child: SourceBadge(
                                source: view.source, label: view.sourceLabel),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 16),
            Row(
              children: <Widget>[
                if (!tracker.following)
                  Expanded(
                    child: FilledButton(
                      onPressed: () => tracker.start(
                          crewPermission: session.policy.crewPermission),
                      style: FilledButton.styleFrom(
                        backgroundColor: AeroColors.earthAccentCyan,
                        foregroundColor: AeroColors.earthDark,
                        minimumSize: const Size(0, 44),
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(8)),
                      ),
                      child: const Text('Follow position',
                          style: TextStyle(fontWeight: FontWeight.w700)),
                    ),
                  )
                else
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () => tracker.stop(
                          'Stopped following. The last fix ages out after 2 minutes.'),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: AeroColors.earthTextSecondary,
                        minimumSize: const Size(0, 44),
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(8)),
                        side: const BorderSide(color: AeroColors.earthBorder),
                      ),
                      child: const Text('Stop following'),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 8),
            _flightPathCard(),
            Text(tracker.status,
                style: const TextStyle(
                    fontSize: 12, color: AeroColors.earthTextSecondary)),
            if (_loadError.isNotEmpty)
              Text(_loadError,
                  style: const TextStyle(
                      fontSize: 12, color: AeroColors.earthAccentAmber))
            else
              Text(tracker.placesSource,
                  style: const TextStyle(
                      fontSize: 11, color: AeroColors.earthTextDim)),
            if (_worldPlacesError.isNotEmpty)
              Text(_worldPlacesError,
                  style: const TextStyle(
                      fontSize: 11, color: AeroColors.earthAccentAmber)),
            Text(tracker.mapStatus,
                style: const TextStyle(
                    fontSize: 11, color: AeroColors.earthTextDim)),
            if (view.latitude == null)
              const Padding(
                padding: EdgeInsets.only(top: 6),
                child: Text(
                  'The map and places are stored in the app and work without Wi-Fi or mobile data. '
                  'To follow the aircraft, tap Follow position with location already turned on, or enter a flight plan below.',
                  style: TextStyle(
                      fontSize: 12, color: AeroColors.earthTextSecondary),
                ),
              ),
            if (view.latitude != null) ...<Widget>[
              _hudLabel('Position'),
              _earthCard(
                accentColor: sourceColor,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _dataRow('Coordinates',
                        formatCoordinate(view.latitude!, view.longitude!)),
                    if (view.accuracyM != null)
                      _dataRow('Accuracy', '${view.accuracyM!.round()} m'),
                    if (view.altitudeM != null)
                      _dataRow('Altitude',
                          '${view.altitudeM!.round()} m (${(view.altitudeM! * 3.28084).round()} ft)'),
                    if (view.speedKmh != null)
                      _dataRow(
                        'Ground speed',
                        '${view.speedKmh!.round()} km/h (${(view.speedKmh! / 1.852).round()} kn)'
                            '${view.source == 'observed' ? '' : ', estimated'}',
                      ),
                    if (view.headingDeg != null)
                      _dataRow('Heading',
                          '${view.headingDeg!.round()} deg ${compassPoint(view.headingDeg!)}'),
                  ],
                ),
              ),
            ],
            if (view.geography != null) ...<Widget>[
              _hudLabel('Where you are'),
              _earthCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (view.geography!.country != null)
                      _dataRow('Country', view.geography!.country!),
                    if (view.geography!.state != null)
                      _dataRow('State or region', view.geography!.state!),
                    if (view.geography!.country == null &&
                        view.geography!.marine.isNotEmpty)
                      _dataRow(
                          'Water',
                          view.geography!.marine
                              .map((area) => area.name)
                              .take(3)
                              .join(', ')),
                    if (view.geography!.lake != null)
                      _dataRow('Lake', view.geography!.lake!),
                    if (view.geography!.regions.isNotEmpty)
                      _dataRow(
                        'Geographic area',
                        view.geography!.regions
                            .take(3)
                            .map((area) => area.name)
                            .join(', '),
                      ),
                    if (view.geography!.continent != null)
                      _dataRow('Continent', view.geography!.continent!),
                    if (view.geography!.country == null &&
                        view.geography!.marine.isEmpty &&
                        !view.geography!.onLand)
                      _dataRow('Surface', 'Open water'),
                  ],
                ),
              ),
            ],
            if (report != null) ...<Widget>[
              if (report.areas.isNotEmpty) ...<Widget>[
                _hudLabel('Below you'),
                for (final area in report.areas)
                  _earthCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          area.place.name,
                          style: const TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w600,
                            color: AeroColors.earthTextPrimary,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '${area.place.regionLine}. ${area.place.summary}',
                          style: const TextStyle(
                              fontSize: 12,
                              color: AeroColors.earthTextSecondary),
                        ),
                      ],
                    ),
                  ),
              ],
              if (report.nearest != null) ...<Widget>[
                _hudLabel('Nearest listed place'),
                _placeTile(report.nearest!),
              ],
              if (view.ahead.isNotEmpty) ...<Widget>[
                _hudLabel('Coming up'),
                for (final item in view.ahead)
                  _placeTile(item.place,
                      trailing: item.minutes == null
                          ? null
                          : 'about ${item.minutes} min'),
              ],
              _hudLabel('Other places nearby'),
              if (report.nearby
                  .where((item) => item.place != report.nearest?.place)
                  .isEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(
                    'No other listed place within ${nearbyKm.round()} km.',
                    style: const TextStyle(
                        fontSize: 12, color: AeroColors.earthTextDim),
                  ),
                )
              else
                for (final item in report.nearby
                    .where((item) => item.place != report.nearest?.place))
                  _placeTile(item),
            ],
            _hudLabel('Flight plan for estimates'),
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Text(
                'Used when no current device fix is available. Takeoff uses this phone clock.',
                style: const TextStyle(
                    fontSize: 12, color: AeroColors.earthTextDim),
              ),
            ),
            TextField(
              controller: _origin,
              textCapitalization: TextCapitalization.characters,
              style: const TextStyle(
                  color: AeroColors.earthTextPrimary, fontSize: 14),
              decoration: _earthInput('Origin airport code'),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _destination,
              textCapitalization: TextCapitalization.characters,
              style: const TextStyle(
                  color: AeroColors.earthTextPrimary, fontSize: 14),
              decoration: _earthInput('Destination airport code'),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _takeoff,
              keyboardType: TextInputType.datetime,
              style: const TextStyle(
                  color: AeroColors.earthTextPrimary, fontSize: 14),
              decoration: _earthInput('Takeoff time HH:MM'),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _minutes,
              keyboardType: TextInputType.number,
              style: const TextStyle(
                  color: AeroColors.earthTextPrimary, fontSize: 14),
              decoration: _earthInput('Planned flight minutes'),
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: <Widget>[
                OutlinedButton(
                  onPressed: () => setState(
                    () => session.setFlightPlan(_origin.text, _destination.text,
                        _takeoff.text, _minutes.text),
                  ),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: AeroColors.earthAccentCyan,
                    minimumSize: const Size(0, 40),
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(8)),
                    side: const BorderSide(
                        color: AeroColors.earthAccentCyan, width: 0.5),
                  ),
                  child: const Text('Use flight plan'),
                ),
                OutlinedButton(
                  onPressed: tracker.plan == null
                      ? null
                      : () => setState(session.clearFlightPlan),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: AeroColors.earthTextSecondary,
                    disabledForegroundColor: AeroColors.earthTextDim,
                    minimumSize: const Size(0, 40),
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(8)),
                    side: const BorderSide(
                        color: AeroColors.earthBorder, width: 0.5),
                  ),
                  child: const Text('Clear flight plan'),
                ),
              ],
            ),
            Text(session.flightPlanStatus,
                style: const TextStyle(
                    fontSize: 12, color: AeroColors.earthTextSecondary)),
            const SizedBox(height: 20),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: AeroColors.earthMid,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: AeroColors.earthBorder, width: 0.5),
              ),
              child: const Text(
                'AeroVerse only listens to a location provider that is already on. '
                'It never turns location, GPS, or any radio on. Positions stay on this device.',
                style: TextStyle(
                    fontSize: 11, color: AeroColors.earthTextDim, height: 1.5),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
