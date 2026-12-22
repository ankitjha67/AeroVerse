import 'package:flutter/material.dart';

import 'theme.dart';
import 'time_zones.dart';

class _TzOption {
  final String label;
  final double standard;
  final DstRule rule;
  const _TzOption(this.label, this.standard, [this.rule = DstRule.none]);

  double get offset => zoneOffset(
        Duration(minutes: (standard * 60).round()),
        rule,
        DateTime.now().toUtc(),
      ).inMinutes /
      60.0;

  String get display => '$label, today ${offsetLabel(Duration(minutes: (offset * 60).round()))}';
}

const _timezones = <_TzOption>[
  _TzOption('India', 5.5),
  _TzOption('Dubai', 4),
  _TzOption('Singapore', 8),
  _TzOption('Tokyo', 9),
  _TzOption('Sydney', 10, DstRule.sydney),
  _TzOption('London', 0, DstRule.europe),
  _TzOption('Paris', 1, DstRule.europe),
  _TzOption('New York', -5, DstRule.unitedStates),
  _TzOption('Chicago', -6, DstRule.unitedStates),
  _TzOption('Los Angeles', -8, DstRule.unitedStates),
  _TzOption('Bangkok', 7),
  _TzOption('Hong Kong', 8),
  _TzOption('Seoul', 9),
  _TzOption('Auckland', 12, DstRule.auckland),
];

class JetLagPage extends StatefulWidget {
  const JetLagPage({super.key});

  @override
  State<JetLagPage> createState() => _JetLagPageState();
}

class _JetLagPageState extends State<JetLagPage> {
  int _fromIndex = 0;
  int _toIndex = 7;

  double get _hourDiff => (_timezones[_toIndex].offset - _timezones[_fromIndex].offset).abs();
  int get _recoveryDays => (_hourDiff * 0.75).ceil().clamp(1, 14);
  String get _direction {
    final diff = _timezones[_toIndex].offset - _timezones[_fromIndex].offset;
    if (diff > 0) return 'Eastward';
    if (diff < 0) return 'Westward';
    return 'Same timezone';
  }

  String get _severity {
    if (_hourDiff <= 2) return 'Minimal';
    if (_hourDiff <= 5) return 'Moderate';
    if (_hourDiff <= 8) return 'Significant';
    return 'Severe';
  }

  Color get _severityColor {
    if (_hourDiff <= 2) return AeroColors.success;
    if (_hourDiff <= 5) return AeroColors.sky400;
    if (_hourDiff <= 8) return AeroColors.warning;
    return AeroColors.error;
  }

  List<String> get _tips {
    final tips = <String>[];
    if (_hourDiff <= 2) {
      tips.add('Minimal jet lag expected. Stay hydrated and maintain your schedule.');
      return tips;
    }
    final east = _timezones[_toIndex].offset > _timezones[_fromIndex].offset;
    if (east) {
      tips.add('Eastward travel is harder to adjust to. Start going to bed 30 min earlier a few days before departure.');
      tips.add('Seek morning light at your destination to advance your body clock.');
      tips.add('Avoid bright light in the evening at your destination for the first few days.');
    } else {
      tips.add('Westward travel is generally easier. Start going to bed 30 min later a few days before departure.');
      tips.add('Seek evening light at your destination to delay your body clock.');
      tips.add('Avoid bright morning light at your destination for the first few days.');
    }
    tips.add('Stay hydrated during the flight. Avoid alcohol and caffeine close to sleep time.');
    tips.add('Use melatonin (consult a doctor) to help reset your sleep cycle.');
    if (_hourDiff > 5) {
      tips.add('Consider a stopover if traveling more than 5 time zones to ease adjustment.');
      tips.add('Nap for no more than 20 minutes if drowsy during the day at your destination.');
    }
    if (_hourDiff > 8) {
      tips.add('Full recovery may take ${_recoveryDays} days. Plan light activities for the first 2-3 days.');
      tips.add('Eat meals at local times immediately upon arrival to help reset your internal clock.');
    }
    return tips;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Jet lag calculator'),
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
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const SectionHeader('Departure'),
                    const SizedBox(height: 8),
                    DropdownButtonFormField<int>(
                      initialValue: _fromIndex,
                      decoration: const InputDecoration(isDense: true),
                      dropdownColor: AeroColors.surfaceCard,
                      style: const TextStyle(fontSize: 13, color: AeroColors.textPrimary),
                      items: List.generate(_timezones.length, (i) =>
                        DropdownMenuItem(value: i, child: Text(_timezones[i].display))),
                      onChanged: (v) => setState(() => _fromIndex = v!),
                    ),
                    const SizedBox(height: 16),
                    const SectionHeader('Arrival'),
                    const SizedBox(height: 8),
                    DropdownButtonFormField<int>(
                      initialValue: _toIndex,
                      decoration: const InputDecoration(isDense: true),
                      dropdownColor: AeroColors.surfaceCard,
                      style: const TextStyle(fontSize: 13, color: AeroColors.textPrimary),
                      items: List.generate(_timezones.length, (i) =>
                        DropdownMenuItem(value: i, child: Text(_timezones[i].display))),
                      onChanged: (v) => setState(() => _toIndex = v!),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),
            AeroCard(
              glowColor: _severityColor,
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: Column(
                  children: [
                    Text(
                      '${_hourDiff.toStringAsFixed(_hourDiff == _hourDiff.roundToDouble() ? 0 : 1)} hours',
                      style: TextStyle(fontSize: 36, fontWeight: FontWeight.w200, color: _severityColor),
                    ),
                    Text(_direction, style: const TextStyle(fontSize: 13, color: AeroColors.textSecondary)),
                    const SizedBox(height: 8),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        _badge('Severity', _severity, _severityColor),
                        const SizedBox(width: 16),
                        _badge('Recovery', '$_recoveryDays days', AeroColors.textPrimary),
                      ],
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 16),
            const SectionHeader('Adjustment tips'),
            const SizedBox(height: 8),
            ..._tips.asMap().entries.map((e) => Container(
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
                  Text('${e.key + 1}.', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: _severityColor)),
                  const SizedBox(width: 10),
                  Expanded(child: Text(e.value, style: const TextStyle(fontSize: 13, color: AeroColors.textPrimary))),
                ],
              ),
            )),
          ],
        ),
      ),
    );
  }

  Widget _badge(String label, String value, Color color) {
    return Column(
      children: [
        Text(label, style: const TextStyle(fontSize: 11, color: AeroColors.textTertiary)),
        const SizedBox(height: 2),
        Text(value, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: color)),
      ],
    );
  }
}
