import 'dart:async';

import 'package:flutter/material.dart';

import 'device_sensors.dart';
import 'theme.dart';

/// Shows the level measured by the phone microphone, in dBFS.
/// dBFS is relative to the microphone's full scale and is not a calibrated
/// sound level in dB SPL.
class NoisePage extends StatefulWidget {
  const NoisePage({
    super.key,
    this.permission = ensureMicrophonePermission,
    this.levels = watchMicrophoneLevel,
  });

  final Future<bool> Function() permission;
  final Stream<MicrophoneLevel> Function() levels;

  @override
  State<NoisePage> createState() => _NoisePageState();
}

class _NoisePageState extends State<NoisePage> with WidgetsBindingObserver {
  StreamSubscription<MicrophoneLevel>? _subscription;
  bool _measuring = false;
  bool _starting = false;
  double? _current;
  double? _peak;
  double? _average;
  double _sum = 0;
  int _count = 0;
  final List<double> _history = <double>[];
  String _status = 'Microphone is used only while measuring. Audio is not recorded or stored.';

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
    if (state == AppLifecycleState.paused || state == AppLifecycleState.hidden) {
      if (_measuring) {
        _stop('Measuring stopped while the app was in the background.');
      }
    }
  }

  Future<void> _start() async {
    if (_starting || _measuring) {
      return;
    }
    setState(() {
      _starting = true;
      _status = 'Requesting microphone access.';
    });
    final granted = await widget.permission();
    if (!mounted) {
      return;
    }
    if (!granted) {
      setState(() {
        _starting = false;
        _status = 'Microphone permission was not granted. No level is shown.';
      });
      return;
    }
    setState(() {
      _starting = false;
      _measuring = true;
      _peak = null;
      _average = null;
      _current = null;
      _sum = 0;
      _count = 0;
      _history.clear();
      _status = 'Measuring from the phone microphone. Waiting for the first reading.';
    });
    _subscription = widget.levels().listen(
      _onLevel,
      onError: (Object error) {
        final code = error is MicrophoneError ? error.code : 'unavailable';
        _stop(
          code == 'denied'
              ? 'Microphone permission was not granted. No level is shown.'
              : 'The microphone is not available. No level is shown.',
        );
      },
      onDone: () {
        if (_measuring) {
          _stop('Microphone readings ended.');
        }
      },
    );
  }

  void _onLevel(MicrophoneLevel level) {
    if (!mounted || !_measuring) {
      return;
    }
    setState(() {
      _current = level.dbfs;
      _peak = _peak == null || level.dbfs > _peak! ? level.dbfs : _peak;
      _sum += level.dbfs;
      _count += 1;
      _average = _sum / _count;
      _history.add(level.dbfs);
      if (_history.length > 120) {
        _history.removeAt(0);
      }
      _status = 'Measuring from the phone microphone.';
    });
  }

  void _stop(String status) {
    _subscription?.cancel();
    _subscription = null;
    if (!mounted) {
      return;
    }
    setState(() {
      _measuring = false;
      _status = status;
    });
  }

  String _category(double dbfs) {
    if (dbfs < -60) return 'Very quiet';
    if (dbfs < -45) return 'Quiet';
    if (dbfs < -30) return 'Moderate';
    if (dbfs < -15) return 'Loud';
    return 'Very loud';
  }

  String _format(double? value) => value == null ? '-- dBFS' : '${value.toStringAsFixed(1)} dBFS';

  @override
  Widget build(BuildContext context) {
    final current = _current;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Noise level'),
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
                      _format(current),
                      style: const TextStyle(
                        fontSize: 42,
                        fontWeight: FontWeight.w300,
                        color: AeroColors.textPrimary,
                      ),
                    ),
                    if (current != null && _measuring) ...[
                      const SizedBox(height: 4),
                      Text(_category(current), style: const TextStyle(fontSize: 14, color: AeroColors.sky400)),
                    ],
                    const SizedBox(height: 16),
                    FilledButton(
                      onPressed: _starting
                          ? null
                          : _measuring
                              ? () => _stop('Measuring stopped. Audio was not recorded or stored.')
                              : _start,
                      child: Text(_measuring ? 'Stop' : 'Start measuring'),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      _status,
                      style: const TextStyle(fontSize: 12, color: AeroColors.textSecondary),
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 6),
                    const Text(
                      'Readings are in dBFS, relative to the microphone full scale. '
                      '0 dBFS is the loudest signal the microphone can capture. '
                      'This is not a calibrated sound level in dB SPL.',
                      style: TextStyle(fontSize: 11, color: AeroColors.textTertiary),
                      textAlign: TextAlign.center,
                    ),
                  ],
                ),
              ),
            ),
            if (_history.isNotEmpty) ...[
              const SizedBox(height: 12),
              AeroCard(
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceAround,
                    children: [
                      _stat('Current', _current),
                      _stat('Average', _average),
                      _stat('Peak', _peak),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 12),
              AeroCard(
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const SectionHeader('History'),
                      const SizedBox(height: 8),
                      SizedBox(
                        height: 100,
                        child: CustomPaint(
                          size: const Size(double.infinity, 100),
                          painter: _GraphPainter(_history),
                        ),
                      ),
                      const Text(
                        'Scale from -90 dBFS at the bottom to 0 dBFS at the top.',
                        style: TextStyle(fontSize: 11, color: AeroColors.textTertiary),
                      ),
                    ],
                  ),
                ),
              ),
            ],
            const SizedBox(height: 16),
            const SectionHeader('Typical cabin sound levels'),
            const SizedBox(height: 4),
            const Text(
              'Reference values in dB SPL from published cabin descriptions. '
              'They use a different scale from the dBFS reading above.',
              style: TextStyle(fontSize: 12, color: AeroColors.textTertiary),
            ),
            const SizedBox(height: 8),
            ..._referenceItems(),
          ],
        ),
      ),
    );
  }

  Widget _stat(String label, double? value) {
    return Column(
      children: [
        Text(label, style: const TextStyle(fontSize: 11, color: AeroColors.textTertiary)),
        const SizedBox(height: 4),
        Text(
          _format(value),
          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: AeroColors.sky400),
        ),
      ],
    );
  }

  List<Widget> _referenceItems() {
    const items = <(String, String)>[
      ('40-50 dB', 'Quiet office, library'),
      ('50-60 dB', 'Normal conversation'),
      ('60-70 dB', 'Background music, busy office'),
      ('70-80 dB', 'Cabin during cruise'),
      ('80-85 dB', 'Cabin during takeoff and landing'),
      ('85-90 dB', 'Loud engine noise'),
      ('100+ dB', 'Prolonged exposure can harm hearing'),
    ];
    return items
        .map(
          (item) => Container(
            margin: const EdgeInsets.only(bottom: 4),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: BoxDecoration(
              gradient: AeroColors.cardGradient,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: AeroColors.navy600, width: 0.5),
            ),
            child: Row(
              children: [
                SizedBox(
                  width: 80,
                  child: Text(
                    item.$1,
                    style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: AeroColors.textPrimary),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(item.$2, style: const TextStyle(fontSize: 12, color: AeroColors.textSecondary)),
                ),
              ],
            ),
          ),
        )
        .toList();
  }
}

class _GraphPainter extends CustomPainter {
  _GraphPainter(this.data);

  final List<double> data;

  @override
  void paint(Canvas canvas, Size size) {
    if (data.isEmpty) return;
    final paint = Paint()
      ..color = AeroColors.sky400
      ..strokeWidth = 1.5
      ..style = PaintingStyle.stroke;
    const minDb = -90.0;
    const maxDb = 0.0;
    final path = Path();
    final last = data.length > 1 ? data.length - 1 : 1;
    for (var i = 0; i < data.length; i++) {
      final x = i / last * size.width;
      final normalized = ((data[i] - minDb) / (maxDb - minDb)).clamp(0.0, 1.0);
      final y = size.height - normalized * size.height;
      if (i == 0) {
        path.moveTo(x, y);
      } else {
        path.lineTo(x, y);
      }
    }
    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(covariant _GraphPainter oldDelegate) => true;
}
