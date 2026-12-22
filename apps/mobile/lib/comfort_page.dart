import 'dart:async';

import 'package:flutter/material.dart';

import 'theme.dart';

class _Exercise {
  final String name;
  final String description;
  final int durationSec;
  const _Exercise(this.name, this.description, this.durationSec);
}

const _exercises = <_Exercise>[
  _Exercise('Ankle circles', 'Rotate each ankle clockwise, then counter-clockwise, 10 times each', 30),
  _Exercise('Seated march', 'Lift knees alternately as if marching in place', 30),
  _Exercise('Shoulder rolls', 'Roll shoulders forward 10 times, then backward 10 times', 20),
  _Exercise('Neck stretches', 'Tilt head slowly to each side, hold 5 seconds', 20),
  _Exercise('Calf raises', 'While seated, raise heels off the floor, hold, lower slowly', 30),
  _Exercise('Arm stretches', 'Extend arms overhead, interlace fingers, stretch upward', 15),
  _Exercise('Seated twist', 'Twist torso gently to each side, hold 5 seconds', 20),
  _Exercise('Foot pumps', 'Point toes down then pull up, alternating like pressing a pedal', 30),
  _Exercise('Deep breathing', 'Inhale slowly for 4 counts, hold 4, exhale 4', 30),
  _Exercise('Quad stretch', 'Extend one leg straight, hold for 10 seconds, switch', 20),
];

const _comfortTips = <String>[
  'Stand up and walk the aisle every 1-2 hours when the seatbelt sign is off',
  'Stay hydrated: drink water regularly, avoid excess caffeine and alcohol',
  'Wear compression socks on flights over 4 hours to reduce swelling',
  'Adjust your seat recline and lumbar support when available',
  'Use a neck pillow to prevent neck strain while sleeping',
  'Set the air vent above you to keep air circulating',
  'Loosen shoes or switch to flight socks for comfort',
  'Avoid crossing legs for long periods to maintain circulation',
  'Use noise-cancelling headphones or earplugs for rest',
  'Adjust the window shade to reduce eye strain and regulate light',
];

class ComfortPage extends StatefulWidget {
  const ComfortPage({super.key});

  @override
  State<ComfortPage> createState() => _ComfortPageState();
}

class _ComfortPageState extends State<ComfortPage> {
  Timer? _reminderTimer;
  DateTime? _reminderStart;
  int _reminderMinutes = 60;
  Duration _elapsed = Duration.zero;
  int _exerciseIndex = 0;
  int _exerciseCountdown = 0;
  Timer? _exerciseTimer;
  bool _exerciseRunning = false;

  @override
  void dispose() {
    _reminderTimer?.cancel();
    _exerciseTimer?.cancel();
    super.dispose();
  }

  void _startReminder() {
    _reminderTimer?.cancel();
    setState(() {
      _reminderStart = DateTime.now();
      _elapsed = Duration.zero;
    });
    _reminderTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      final e = DateTime.now().difference(_reminderStart!);
      setState(() => _elapsed = e);
      if (e.inMinutes >= _reminderMinutes) {
        _reminderTimer?.cancel();
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Time to stand up and stretch'),
            duration: Duration(seconds: 5),
            backgroundColor: AeroColors.sky500,
          ),
        );
        _startReminder();
      }
    });
  }

  void _stopReminder() {
    _reminderTimer?.cancel();
    setState(() {
      _reminderStart = null;
      _elapsed = Duration.zero;
    });
  }

  void _startExercise(int index) {
    _exerciseTimer?.cancel();
    final ex = _exercises[index];
    setState(() {
      _exerciseIndex = index;
      _exerciseCountdown = ex.durationSec;
      _exerciseRunning = true;
    });
    _exerciseTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      if (_exerciseCountdown <= 1) {
        _exerciseTimer?.cancel();
        setState(() {
          _exerciseRunning = false;
          _exerciseCountdown = 0;
        });
      } else {
        setState(() => _exerciseCountdown--);
      }
    });
  }

  void _stopExercise() {
    _exerciseTimer?.cancel();
    setState(() {
      _exerciseRunning = false;
      _exerciseCountdown = 0;
    });
  }

  String _fmtDuration(Duration d) {
    final m = d.inMinutes.toString().padLeft(2, '0');
    final s = (d.inSeconds % 60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  @override
  Widget build(BuildContext context) {
    final reminderActive = _reminderStart != null;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Seat comfort'),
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
              glowColor: reminderActive ? AeroColors.sky500 : null,
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const SectionHeader('Movement reminder'),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Icon(reminderActive ? Icons.notifications_active : Icons.notifications_outlined,
                          color: reminderActive ? AeroColors.sky400 : AeroColors.textTertiary, size: 22),
                        const SizedBox(width: 12),
                        Expanded(child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              reminderActive ? 'Next reminder in ${_reminderMinutes - _elapsed.inMinutes} min' : 'Set a reminder to move',
                              style: const TextStyle(fontSize: 14, color: AeroColors.textPrimary),
                            ),
                            if (reminderActive)
                              Text(_fmtDuration(_elapsed), style: const TextStyle(fontSize: 11, color: AeroColors.textTertiary)),
                          ],
                        )),
                        if (!reminderActive) ...[
                          DropdownButton<int>(
                            value: _reminderMinutes,
                            underline: const SizedBox.shrink(),
                            dropdownColor: AeroColors.surfaceCard,
                            style: const TextStyle(fontSize: 13, color: AeroColors.textPrimary),
                            items: const [
                              DropdownMenuItem(value: 30, child: Text('30 min')),
                              DropdownMenuItem(value: 45, child: Text('45 min')),
                              DropdownMenuItem(value: 60, child: Text('60 min')),
                              DropdownMenuItem(value: 90, child: Text('90 min')),
                            ],
                            onChanged: (v) => setState(() => _reminderMinutes = v!),
                          ),
                          const SizedBox(width: 8),
                        ],
                        FilledButton(
                          onPressed: reminderActive ? _stopReminder : _startReminder,
                          child: Text(reminderActive ? 'Stop' : 'Start'),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 16),
            const SectionHeader('In-seat exercises'),
            const SizedBox(height: 8),
            ...List.generate(_exercises.length, (i) {
              final ex = _exercises[i];
              final isActive = _exerciseRunning && _exerciseIndex == i;
              return Container(
                margin: const EdgeInsets.only(bottom: 6),
                decoration: BoxDecoration(
                  gradient: isActive ? null : AeroColors.cardGradient,
                  color: isActive ? AeroColors.sky500.withValues(alpha: 0.1) : null,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: isActive ? AeroColors.sky500.withValues(alpha: 0.4) : AeroColors.navy600,
                    width: 0.5,
                  ),
                ),
                child: ListTile(
                  dense: true,
                  title: Text(ex.name, style: TextStyle(
                    fontSize: 14,
                    fontWeight: isActive ? FontWeight.w600 : FontWeight.w500,
                    color: isActive ? AeroColors.sky400 : AeroColors.textPrimary,
                  )),
                  subtitle: Text(ex.description, style: const TextStyle(fontSize: 12, color: AeroColors.textTertiary)),
                  trailing: isActive
                    ? Row(mainAxisSize: MainAxisSize.min, children: [
                        Text('${_exerciseCountdown}s', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: AeroColors.sky400)),
                        const SizedBox(width: 8),
                        IconButton(icon: const Icon(Icons.stop, color: AeroColors.sky400, size: 20), onPressed: _stopExercise),
                      ])
                    : IconButton(
                        icon: const Icon(Icons.play_arrow_outlined, color: AeroColors.textTertiary, size: 20),
                        onPressed: () => _startExercise(i),
                      ),
                ),
              );
            }),
            const SizedBox(height: 16),
            const SectionHeader('Comfort tips'),
            const SizedBox(height: 8),
            ...List.generate(_comfortTips.length, (i) {
              return Container(
                margin: const EdgeInsets.only(bottom: 4),
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                decoration: BoxDecoration(
                  gradient: AeroColors.cardGradient,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: AeroColors.navy600, width: 0.5),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('${i + 1}.', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: AeroColors.sky400)),
                    const SizedBox(width: 10),
                    Expanded(child: Text(_comfortTips[i], style: const TextStyle(fontSize: 13, color: AeroColors.textPrimary))),
                  ],
                ),
              );
            }),
          ],
        ),
      ),
    );
  }
}
