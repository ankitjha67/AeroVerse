import 'dart:async';

import 'package:flutter/material.dart';

import 'device_sensors.dart';
import 'theme.dart';

/// Ambient pressure measured by the phone barometer.
/// Inside an aircraft cabin, the air around the phone is cabin air, so the
/// reading describes cabin pressure. Pressure altitude uses the standard
/// atmosphere and is an estimate.
class CabinPressurePage extends StatefulWidget {
  const CabinPressurePage({super.key, this.readings = watchPressure});

  final Stream<PressureReading> Function() readings;

  @override
  State<CabinPressurePage> createState() => _CabinPressurePageState();
}

class _CabinPressurePageState extends State<CabinPressurePage> with WidgetsBindingObserver {
  StreamSubscription<PressureReading>? _subscription;
  bool _reading = false;
  PressureReading? _latest;
  double? _lowest;
  double? _highest;
  String _status = 'Tap Start reading to use the phone pressure sensor.';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _subscription?.cancel();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if ((state == AppLifecycleState.paused || state == AppLifecycleState.hidden) && _reading) {
      _stop('Reading stopped while the app was in the background.');
    }
  }

  void _start() {
    if (_reading) {
      return;
    }
    setState(() {
      _reading = true;
      _latest = null;
      _lowest = null;
      _highest = null;
      _status = 'Waiting for the pressure sensor.';
    });
    _subscription = widget.readings().listen(
      (reading) {
        if (!mounted || !_reading) {
          return;
        }
        setState(() {
          _latest = reading;
          _lowest = _lowest == null || reading.hpa < _lowest! ? reading.hpa : _lowest;
          _highest = _highest == null || reading.hpa > _highest! ? reading.hpa : _highest;
          _status = 'Reading from the phone pressure sensor.';
        });
      },
      onError: (Object error) {
        final code = error is PressureError ? error.code : 'unavailable';
        _stop(
          code == 'no_sensor'
              ? 'This phone has no pressure sensor. No pressure is shown.'
              : 'The pressure sensor is not available. No pressure is shown.',
        );
      },
      onDone: () {
        if (_reading) {
          _stop('Pressure readings ended.');
        }
      },
    );
  }

  void _stop(String status) {
    _subscription?.cancel();
    _subscription = null;
    if (!mounted) {
      return;
    }
    setState(() {
      _reading = false;
      _status = status;
    });
  }

  @override
  Widget build(BuildContext context) {
    final latest = _latest;
    final altitudeFt = latest == null ? null : pressureAltitudeFeet(latest.hpa);
    return Scaffold(
      appBar: AppBar(
        title: const Text('Cabin pressure'),
        flexibleSpace: Container(
          decoration: const BoxDecoration(gradient: AeroColors.appBarGradient),
        ),
      ),
      body: Container(
        decoration: const BoxDecoration(gradient: AeroColors.surfaceGradient),
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
          children: [
            AeroCard(
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: Column(
                  children: [
                    Text(
                      latest == null ? '-- hPa' : '${latest.hpa.toStringAsFixed(1)} hPa',
                      style: const TextStyle(
                        fontSize: 42,
                        fontWeight: FontWeight.w300,
                        color: AeroColors.textPrimary,
                      ),
                    ),
                    if (altitudeFt != null)
                      Text(
                        'Pressure altitude about ${altitudeFt.round()} ft (${(altitudeFt * 0.3048).round()} m), standard atmosphere',
                        style: const TextStyle(fontSize: 12, color: AeroColors.textSecondary),
                        textAlign: TextAlign.center,
                      ),
                    const SizedBox(height: 16),
                    FilledButton(
                      onPressed: _reading ? () => _stop('Reading stopped.') : _start,
                      child: Text(_reading ? 'Stop' : 'Start reading'),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      _status,
                      style: const TextStyle(fontSize: 12, color: AeroColors.textSecondary),
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 6),
                    const Text(
                      'The sensor measures the air around the phone. Inside the cabin this is cabin air. '
                      'Pressure altitude is calculated from that pressure and can differ from the cabin altitude shown by the aircraft.',
                      style: TextStyle(fontSize: 11, color: AeroColors.textTertiary),
                      textAlign: TextAlign.center,
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: _metricCard(
                    'Lowest',
                    _lowest == null ? '--' : '${_lowest!.toStringAsFixed(1)} hPa',
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _metricCard(
                    'Highest',
                    _highest == null ? '--' : '${_highest!.toStringAsFixed(1)} hPa',
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            const SectionHeader('Cabin environment info'),
            const SizedBox(height: 8),
            ..._infoItems(),
          ],
        ),
      ),
    );
  }

  Widget _metricCard(String label, String value) {
    return AeroCard(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          children: [
            Text(label, style: const TextStyle(fontSize: 11, color: AeroColors.textTertiary)),
            const SizedBox(height: 4),
            Text(
              value,
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: AeroColors.sky400),
            ),
          ],
        ),
      ),
    );
  }

  List<Widget> _infoItems() {
    const items = <(String, String)>[
      (
        'Cabin altitude',
        'Aircraft cabins are pressurized to a cabin altitude of about 6000 to 8000 ft, not sea level.',
      ),
      (
        'Pressure effects',
        'Lower cabin pressure can cause ear discomfort, mild fatigue, and slight bloating. Swallow or yawn to equalize ear pressure.',
      ),
      (
        'Humidity',
        'Cabin air is usually dry during cruise. Drink water regularly.',
      ),
      (
        'Ear pressure',
        'During climb and descent, pressure changes can cause ear pain. Chew gum, swallow, or pinch your nose and blow gently.',
      ),
      (
        'Oxygen and humidity',
        'This phone cannot measure cabin oxygen or humidity, so those values are not shown.',
      ),
    ];
    return items
        .map(
          (item) => Container(
            margin: const EdgeInsets.only(bottom: 6),
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              gradient: AeroColors.cardGradient,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: AeroColors.navy600, width: 0.5),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  item.$1,
                  style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: AeroColors.sky400),
                ),
                const SizedBox(height: 4),
                Text(
                  item.$2,
                  style: const TextStyle(fontSize: 12, color: AeroColors.textSecondary, height: 1.4),
                ),
              ],
            ),
          ),
        )
        .toList();
  }
}
