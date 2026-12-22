import 'package:flutter/material.dart';

import 'theme.dart';
import 'time_zones.dart';

class _TzCity {
  final String city;
  final String label;
  final int standardMinutes;
  final DstRule rule;
  const _TzCity(this.city, this.label, this.standardMinutes, [this.rule = DstRule.none]);

  /// Offset today, including daylight saving where the city observes it.
  int get offsetMinutes =>
      zoneOffset(Duration(minutes: standardMinutes), rule, DateTime.now().toUtc()).inMinutes;
}

const _cities = <_TzCity>[
  _TzCity('New Delhi', 'IST', 330),
  _TzCity('Mumbai', 'IST', 330),
  _TzCity('London', 'GMT/BST', 0, DstRule.europe),
  _TzCity('New York', 'EST/EDT', -300, DstRule.unitedStates),
  _TzCity('Los Angeles', 'PST/PDT', -480, DstRule.unitedStates),
  _TzCity('Dubai', 'GST', 240),
  _TzCity('Singapore', 'SGT', 480),
  _TzCity('Tokyo', 'JST', 540),
  _TzCity('Sydney', 'AEST/AEDT', 600, DstRule.sydney),
  _TzCity('Paris', 'CET/CEST', 60, DstRule.europe),
  _TzCity('Hong Kong', 'HKT', 480),
  _TzCity('Chicago', 'CST/CDT', -360, DstRule.unitedStates),
  _TzCity('Berlin', 'CET/CEST', 60, DstRule.europe),
  _TzCity('Bangkok', 'ICT', 420),
  _TzCity('Toronto', 'EST/EDT', -300, DstRule.unitedStates),
  _TzCity('Seoul', 'KST', 540),
];

class MeetingPlannerPage extends StatefulWidget {
  const MeetingPlannerPage({super.key});

  @override
  State<MeetingPlannerPage> createState() => _MeetingPlannerPageState();
}

class _MeetingPlannerPageState extends State<MeetingPlannerPage> {
  final Set<int> _selected = {0, 2, 3};
  int _baseHour = 10;
  int _baseCityIndex = 0;

  List<_TzCity> get _selectedCities => _selected.map((i) => _cities[i]).toList();

  int _convertHour(int hour, _TzCity from, _TzCity to) {
    final diff = to.offsetMinutes - from.offsetMinutes;
    return (hour * 60 + diff) ~/ 60;
  }

  Color _hourColor(int hour) {
    final h = ((hour % 24) + 24) % 24;
    if (h >= 9 && h < 18) return AeroColors.success;
    if (h >= 7 && h < 9 || h >= 18 && h < 21) return AeroColors.warning;
    return AeroColors.error;
  }

  String _hourLabel(int hour) {
    final h = ((hour % 24) + 24) % 24;
    if (h == 0) return '12 AM';
    if (h < 12) return '$h AM';
    if (h == 12) return '12 PM';
    return '${h - 12} PM';
  }

  String _suitability(int hour) {
    final h = ((hour % 24) + 24) % 24;
    if (h >= 9 && h < 18) return 'Business hours';
    if (h >= 7 && h < 9 || h >= 18 && h < 21) return 'Early/Late';
    return 'Night time';
  }

  @override
  Widget build(BuildContext context) {
    final baseCity = _cities[_baseCityIndex];
    return Scaffold(
      appBar: AppBar(
        title: const Text('Meeting planner'),
        flexibleSpace: Container(
          decoration: const BoxDecoration(gradient: AeroColors.appBarGradient),
        ),
      ),
      body: Container(
        decoration: const BoxDecoration(gradient: AeroColors.surfaceGradient),
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
          children: [
            const SectionHeader('Select cities'),
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: List.generate(_cities.length, (i) {
                final c = _cities[i];
                final sel = _selected.contains(i);
                return FilterChip(
                  label: Text(c.city),
                  selected: sel,
                  onSelected: (v) => setState(() {
                    if (v) { _selected.add(i); } else if (_selected.length > 2) { _selected.remove(i); }
                  }),
                  selectedColor: AeroColors.sky500.withValues(alpha: 0.3),
                  checkmarkColor: AeroColors.sky400,
                  labelStyle: TextStyle(fontSize: 11, color: sel ? AeroColors.sky400 : AeroColors.textTertiary),
                );
              }),
            ),
            const SizedBox(height: 16),
            AeroCard(
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Row(
                  children: [
                    const Text('Base city: ', style: TextStyle(fontSize: 13, color: AeroColors.textSecondary)),
                    Expanded(
                      child: DropdownButtonFormField<int>(
                        initialValue: _baseCityIndex,
                        decoration: const InputDecoration(
                          border: InputBorder.none,
                          isDense: true,
                          contentPadding: EdgeInsets.zero,
                        ),
                        dropdownColor: AeroColors.surfaceCard,
                        style: const TextStyle(fontSize: 13, color: AeroColors.textPrimary),
                        items: _selected.map((i) => DropdownMenuItem(value: i, child: Text(_cities[i].city))).toList(),
                        onChanged: (v) => setState(() => _baseCityIndex = v!),
                      ),
                    ),
                    const SizedBox(width: 12),
                    const Text('Hour: ', style: TextStyle(fontSize: 13, color: AeroColors.textSecondary)),
                    SizedBox(
                      width: 80,
                      child: DropdownButtonFormField<int>(
                        initialValue: _baseHour,
                        decoration: const InputDecoration(
                          border: InputBorder.none,
                          isDense: true,
                          contentPadding: EdgeInsets.zero,
                        ),
                        dropdownColor: AeroColors.surfaceCard,
                        style: const TextStyle(fontSize: 13, color: AeroColors.textPrimary),
                        items: List.generate(24, (h) => DropdownMenuItem(value: h, child: Text(_hourLabel(h)))),
                        onChanged: (v) => setState(() => _baseHour = v!),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 16),
            const SectionHeader('Time comparison'),
            const SizedBox(height: 8),
            ..._selectedCities.map((city) {
              final h = _convertHour(_baseHour, baseCity, city);
              final color = _hourColor(h);
              return Container(
                margin: const EdgeInsets.only(bottom: 6),
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  gradient: AeroColors.cardGradient,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: color.withValues(alpha: 0.3), width: 0.5),
                ),
                child: Row(
                  children: [
                    Container(
                      width: 10, height: 10,
                      decoration: BoxDecoration(shape: BoxShape.circle, color: color),
                    ),
                    const SizedBox(width: 12),
                    Expanded(child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(city.city, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: AeroColors.textPrimary)),
                        Text('${city.label} (UTC${city.offsetMinutes >= 0 ? '+' : ''}${city.offsetMinutes ~/ 60}:${(city.offsetMinutes.abs() % 60).toString().padLeft(2, '0')})',
                          style: const TextStyle(fontSize: 11, color: AeroColors.textTertiary)),
                      ],
                    )),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Text(_hourLabel(h), style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600, color: color)),
                        Text(_suitability(h), style: TextStyle(fontSize: 11, color: color.withValues(alpha: 0.8))),
                      ],
                    ),
                  ],
                ),
              );
            }),
            const SizedBox(height: 16),
            const SectionHeader('Best meeting windows'),
            const SizedBox(height: 8),
            ..._findBestWindows(baseCity),
          ],
        ),
      ),
    );
  }

  List<Widget> _findBestWindows(_TzCity baseCity) {
    final windows = <Widget>[];
    for (var h = 0; h < 24; h++) {
      var allGood = true;
      for (final city in _selectedCities) {
        final ch = _convertHour(h, baseCity, city);
        final norm = ((ch % 24) + 24) % 24;
        if (norm < 9 || norm >= 18) { allGood = false; break; }
      }
      if (allGood) {
        windows.add(Container(
          margin: const EdgeInsets.only(bottom: 4),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          decoration: BoxDecoration(
            color: AeroColors.successSoft,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: AeroColors.success.withValues(alpha: 0.3), width: 0.5),
          ),
          child: Row(
            children: [
              const Icon(Icons.check_circle_outline, size: 16, color: AeroColors.success),
              const SizedBox(width: 10),
              Text('${_hourLabel(h)} ${baseCity.city}', style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w500, color: AeroColors.success)),
              const Spacer(),
              ..._selectedCities.where((c) => c.city != baseCity.city).map((c) {
                final ch = _convertHour(h, baseCity, c);
                return Padding(
                  padding: const EdgeInsets.only(left: 12),
                  child: Text('${_hourLabel(ch)} ${c.city.split(' ').first}',
                    style: const TextStyle(fontSize: 11, color: AeroColors.textSecondary)),
                );
              }),
            ],
          ),
        ));
      }
    }
    if (windows.isEmpty) {
      windows.add(Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          gradient: AeroColors.cardGradient,
          borderRadius: BorderRadius.circular(8),
        ),
        child: const Text('No overlapping business hours found for selected cities. Consider early morning or late evening slots.',
          style: TextStyle(fontSize: 13, color: AeroColors.textTertiary)),
      ));
    }
    return windows;
  }
}
