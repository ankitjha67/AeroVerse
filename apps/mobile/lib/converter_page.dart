import 'package:flutter/material.dart';

import 'theme.dart';

class _ConversionCategory {
  final String name;
  final IconData icon;
  final List<_UnitPair> pairs;
  const _ConversionCategory(this.name, this.icon, this.pairs);
}

class _UnitPair {
  final String from;
  final String to;
  final double Function(double) convert;
  final double Function(double) reverse;
  const _UnitPair(this.from, this.to, this.convert, this.reverse);
}

final _categories = <_ConversionCategory>[
  _ConversionCategory('Temperature', Icons.thermostat_outlined, [
    _UnitPair('Celsius', 'Fahrenheit', (v) => v * 9 / 5 + 32, (v) => (v - 32) * 5 / 9),
    _UnitPair('Celsius', 'Kelvin', (v) => v + 273.15, (v) => v - 273.15),
  ]),
  _ConversionCategory('Distance', Icons.straighten, [
    _UnitPair('km', 'miles', (v) => v * 0.621371, (v) => v / 0.621371),
    _UnitPair('km', 'nautical miles', (v) => v * 0.539957, (v) => v / 0.539957),
    _UnitPair('meters', 'feet', (v) => v * 3.28084, (v) => v / 3.28084),
    _UnitPair('cm', 'inches', (v) => v * 0.393701, (v) => v / 0.393701),
  ]),
  _ConversionCategory('Weight', Icons.scale_outlined, [
    _UnitPair('kg', 'lbs', (v) => v * 2.20462, (v) => v / 2.20462),
    _UnitPair('kg', 'oz', (v) => v * 35.274, (v) => v / 35.274),
    _UnitPair('grams', 'oz', (v) => v * 0.035274, (v) => v / 0.035274),
  ]),
  _ConversionCategory('Speed', Icons.speed, [
    _UnitPair('km/h', 'mph', (v) => v * 0.621371, (v) => v / 0.621371),
    _UnitPair('km/h', 'knots', (v) => v * 0.539957, (v) => v / 0.539957),
    _UnitPair('m/s', 'km/h', (v) => v * 3.6, (v) => v / 3.6),
  ]),
  _ConversionCategory('Pressure', Icons.compress, [
    _UnitPair('hPa', 'inHg', (v) => v * 0.02953, (v) => v / 0.02953),
    _UnitPair('hPa', 'psi', (v) => v * 0.0145038, (v) => v / 0.0145038),
    _UnitPair('atm', 'hPa', (v) => v * 1013.25, (v) => v / 1013.25),
  ]),
  _ConversionCategory('Volume', Icons.water_drop_outlined, [
    _UnitPair('liters', 'gallons (US)', (v) => v * 0.264172, (v) => v / 0.264172),
    _UnitPair('ml', 'fl oz', (v) => v * 0.033814, (v) => v / 0.033814),
  ]),
];

class ConverterPage extends StatefulWidget {
  const ConverterPage({super.key});

  @override
  State<ConverterPage> createState() => _ConverterPageState();
}

class _ConverterPageState extends State<ConverterPage> {
  int _catIndex = 0;
  int _pairIndex = 0;
  bool _reversed = false;
  final TextEditingController _input = TextEditingController(text: '1');

  _ConversionCategory get _cat => _categories[_catIndex];
  _UnitPair get _pair => _cat.pairs[_pairIndex];

  String get _fromLabel => _reversed ? _pair.to : _pair.from;
  String get _toLabel => _reversed ? _pair.from : _pair.to;

  String _convert() {
    final v = double.tryParse(_input.text);
    if (v == null) return '--';
    final result = _reversed ? _pair.reverse(v) : _pair.convert(v);
    if (result == result.roundToDouble()) return result.toInt().toString();
    return result.toStringAsFixed(4).replaceAll(RegExp(r'0+$'), '').replaceAll(RegExp(r'\.$'), '');
  }

  @override
  void dispose() {
    _input.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Unit converter'),
        flexibleSpace: Container(
          decoration: const BoxDecoration(gradient: AeroColors.appBarGradient),
        ),
      ),
      body: Container(
        decoration: const BoxDecoration(gradient: AeroColors.surfaceGradient),
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
          children: [
            SizedBox(
              height: 42,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: _categories.length,
                separatorBuilder: (_, __) => const SizedBox(width: 8),
                itemBuilder: (_, i) {
                  final c = _categories[i];
                  final sel = i == _catIndex;
                  return ChoiceChip(
                    avatar: Icon(c.icon, size: 16, color: sel ? AeroColors.navy900 : AeroColors.textTertiary),
                    label: Text(c.name),
                    selected: sel,
                    onSelected: (_) => setState(() {
                      _catIndex = i;
                      _pairIndex = 0;
                      _reversed = false;
                    }),
                    selectedColor: AeroColors.sky500,
                    labelStyle: TextStyle(fontSize: 12, color: sel ? AeroColors.navy900 : AeroColors.textSecondary),
                  );
                },
              ),
            ),
            if (_cat.pairs.length > 1) ...[
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                children: List.generate(_cat.pairs.length, (i) {
                  final p = _cat.pairs[i];
                  final sel = i == _pairIndex;
                  return FilterChip(
                    label: Text('${p.from} / ${p.to}'),
                    selected: sel,
                    onSelected: (_) => setState(() { _pairIndex = i; _reversed = false; }),
                    selectedColor: AeroColors.sky500.withValues(alpha: 0.3),
                    labelStyle: TextStyle(fontSize: 11, color: sel ? AeroColors.sky400 : AeroColors.textTertiary),
                  );
                }),
              ),
            ],
            const SizedBox(height: 20),
            AeroCard(
              glowColor: AeroColors.sky500,
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: Column(
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(_fromLabel, style: const TextStyle(fontSize: 12, color: AeroColors.textTertiary)),
                              const SizedBox(height: 4),
                              TextField(
                                controller: _input,
                                keyboardType: const TextInputType.numberWithOptions(decimal: true, signed: true),
                                style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w300, color: AeroColors.textPrimary,
                                  fontFeatures: [FontFeature.tabularFigures()]),
                                onChanged: (_) => setState(() {}),
                                decoration: const InputDecoration(
                                  border: InputBorder.none,
                                  contentPadding: EdgeInsets.zero,
                                  isDense: true,
                                ),
                              ),
                            ],
                          ),
                        ),
                        IconButton(
                          onPressed: () => setState(() => _reversed = !_reversed),
                          icon: const Icon(Icons.swap_horiz, color: AeroColors.sky400),
                          tooltip: 'Swap',
                        ),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.end,
                            children: [
                              Text(_toLabel, style: const TextStyle(fontSize: 12, color: AeroColors.textTertiary)),
                              const SizedBox(height: 4),
                              Text(
                                _convert(),
                                style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w600, color: AeroColors.sky400,
                                  fontFeatures: [FontFeature.tabularFigures()]),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 16),
            const SectionHeader('Quick reference'),
            const SizedBox(height: 8),
            ..._buildQuickTable(),
          ],
        ),
      ),
    );
  }

  List<Widget> _buildQuickTable() {
    final values = [1.0, 5.0, 10.0, 50.0, 100.0, 500.0, 1000.0];
    return values.map((v) {
      final result = _reversed ? _pair.reverse(v) : _pair.convert(v);
      final resultStr = result == result.roundToDouble()
          ? result.toInt().toString()
          : result.toStringAsFixed(2);
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        margin: const EdgeInsets.only(bottom: 4),
        decoration: BoxDecoration(
          gradient: AeroColors.cardGradient,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: AeroColors.navy600, width: 0.5),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text('${v == v.roundToDouble() ? v.toInt() : v} $_fromLabel',
              style: const TextStyle(fontSize: 13, color: AeroColors.textSecondary)),
            Text('$resultStr $_toLabel',
              style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w500, color: AeroColors.textPrimary)),
          ],
        ),
      );
    }).toList();
  }
}
