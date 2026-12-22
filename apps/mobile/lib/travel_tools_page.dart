import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

import 'local_file_store.dart';
import 'theme.dart';
import 'time_zones.dart' as time_zones;
import 'time_zones.dart' show DstRule, zoneOffset;

class TravelToolsPage extends StatefulWidget {
  const TravelToolsPage({super.key});

  @override
  State<TravelToolsPage> createState() => _TravelToolsPageState();
}

class _TravelToolsPageState extends State<TravelToolsPage> with TickerProviderStateMixin {
  late final TabController _tabCtrl;

  @override
  void initState() {
    super.initState();
    _tabCtrl = TabController(length: 2, vsync: this);
  }

  @override
  void dispose() {
    _tabCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Travel tools'),
        flexibleSpace: Container(
          decoration: const BoxDecoration(gradient: AeroColors.appBarGradient),
        ),
        bottom: TabBar(
          controller: _tabCtrl,
          tabs: const [
            Tab(text: 'World clock'),
            Tab(text: 'Currency'),
          ],
        ),
      ),
      body: Container(
        decoration: const BoxDecoration(gradient: AeroColors.surfaceGradient),
        child: TabBarView(
          controller: _tabCtrl,
          children: const [
            _WorldClockTab(),
            _CurrencyTab(),
          ],
        ),
      ),
    );
  }
}

class _TimeZoneCity {
  final String city;
  final String country;
  final Duration standard;
  final DstRule rule;
  _TimeZoneCity(this.city, this.country, this.standard, [this.rule = DstRule.none]);

  Duration get offset => zoneOffset(standard, rule, DateTime.now().toUtc());

  String get timeString {
    final now = DateTime.now().toUtc().add(offset);
    final h = now.hour.toString().padLeft(2, '0');
    final m = now.minute.toString().padLeft(2, '0');
    return '$h:$m';
  }

  String get dateString {
    final now = DateTime.now().toUtc().add(offset);
    const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
    return '${now.day} ${months[now.month - 1]}';
  }

  String get offsetLabel {
    final daylight = offset != standard ? ', daylight saving' : '';
    return '${time_zones.offsetLabel(offset)}$daylight';
  }
}

class _WorldClockTab extends StatefulWidget {
  const _WorldClockTab();

  @override
  State<_WorldClockTab> createState() => _WorldClockTabState();
}

class _WorldClockTabState extends State<_WorldClockTab> {
  late Timer _timer;

  static final List<_TimeZoneCity> _cities = [
    _TimeZoneCity('New Delhi', 'India', const Duration(hours: 5, minutes: 30)),
    _TimeZoneCity('Mumbai', 'India', const Duration(hours: 5, minutes: 30)),
    _TimeZoneCity('London', 'UK', Duration.zero, DstRule.europe),
    _TimeZoneCity('New York', 'USA', const Duration(hours: -5), DstRule.unitedStates),
    _TimeZoneCity('Los Angeles', 'USA', const Duration(hours: -8), DstRule.unitedStates),
    _TimeZoneCity('Dubai', 'UAE', const Duration(hours: 4)),
    _TimeZoneCity('Singapore', 'Singapore', const Duration(hours: 8)),
    _TimeZoneCity('Tokyo', 'Japan', const Duration(hours: 9)),
    _TimeZoneCity('Sydney', 'Australia', const Duration(hours: 10), DstRule.sydney),
    _TimeZoneCity('Paris', 'France', const Duration(hours: 1), DstRule.europe),
    _TimeZoneCity('Hong Kong', 'China', const Duration(hours: 8)),
    _TimeZoneCity('Bangkok', 'Thailand', const Duration(hours: 7)),
  ];

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 30), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _timer.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
      itemCount: _cities.length,
      itemBuilder: (context, i) {
        final c = _cities[i];
        return AnimatedContainer(
          duration: const Duration(milliseconds: 300),
          margin: const EdgeInsets.only(bottom: 8),
          decoration: BoxDecoration(
            gradient: AeroColors.cardGradient,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: AeroColors.navy600, width: 0.5),
          ),
          child: ListTile(
            leading: Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                color: AeroColors.sky500.withValues(alpha: 0.15),
                borderRadius: BorderRadius.circular(8),
              ),
              child: const Icon(Icons.access_time, color: AeroColors.sky400, size: 22),
            ),
            title: Text(c.city, style: const TextStyle(fontWeight: FontWeight.w500, color: AeroColors.textPrimary)),
            subtitle: Text('${c.country}  ${c.offsetLabel}', style: const TextStyle(fontSize: 12, color: AeroColors.textTertiary)),
            trailing: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(c.timeString, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w300, color: AeroColors.textPrimary, fontFeatures: [FontFeature.tabularFigures()])),
                Text(c.dateString, style: const TextStyle(fontSize: 11, color: AeroColors.textSecondary)),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _CurrencyTab extends StatefulWidget {
  const _CurrencyTab();

  @override
  State<_CurrencyTab> createState() => _CurrencyTabState();
}

class _CurrencyTabState extends State<_CurrencyTab> {
  final TextEditingController _amountCtrl = TextEditingController(text: '1000');
  String _fromCurrency = 'INR';
  String _toCurrency = 'USD';
  double? _rate;
  bool _loading = false;
  String _status = '';

  static const _currencies = ['INR', 'USD', 'EUR', 'GBP', 'AED', 'SGD', 'JPY', 'AUD', 'CAD', 'THB', 'MYR', 'CNY'];

  @override
  void initState() {
    super.initState();
    _fetchRate();
  }

  @override
  void dispose() {
    _amountCtrl.dispose();
    super.dispose();
  }

  String _rateNote = '';
  int _request = 0;
  final LocalFileStore _store = LocalFileStore();

  void _useSavedRate(String reason) {
    final pair = '${_fromCurrency}_$_toCurrency'.toLowerCase();
    try {
      final saved = _store.read('rates-$pair.avs', 'rates');
      if (saved is Map && saved['rate'] is num && saved['fetched'] is String) {
        final fetched = DateTime.tryParse(saved['fetched'] as String)?.toLocal();
        if (mounted) {
          setState(() {
            _rate = (saved['rate'] as num).toDouble();
            _loading = false;
            _status = '';
            _rateNote = fetched == null
                ? '$reason Showing the last saved rate.'
                : '$reason Showing the rate saved on ${fetched.year}-${fetched.month.toString().padLeft(2, '0')}-${fetched.day.toString().padLeft(2, '0')} '
                    'at ${fetched.hour.toString().padLeft(2, '0')}:${fetched.minute.toString().padLeft(2, '0')}.';
          });
        }
        return;
      }
    } catch (_) {
      // A damaged cache is ignored and reported as unavailable.
    }
    if (mounted) {
      setState(() {
        _rate = null;
        _loading = false;
        _status = '$reason No saved rate is available for $_fromCurrency to $_toCurrency.';
        _rateNote = '';
      });
    }
  }

  Future<void> _fetchRate() async {
    final request = ++_request;
    final from = _fromCurrency;
    final to = _toCurrency;
    setState(() {
      _loading = true;
      _status = '';
      _rateNote = '';
      _rate = null;
    });
    try {
      final uri = Uri.parse(
        'https://cdn.jsdelivr.net/npm/@fawazahmed0/currency-api@latest/v1/currencies/${from.toLowerCase()}.json',
      );
      final response = await http.get(uri).timeout(const Duration(seconds: 10));
      if (request != _request) {
        return;
      }
      if (response.statusCode != 200) {
        _useSavedRate('Rate update failed (${response.statusCode}).');
        return;
      }
      final data = json.decode(response.body);
      final rates = data is Map ? data[from.toLowerCase()] : null;
      final rate = rates is Map ? rates[to.toLowerCase()] : null;
      if (rate is! num || rate <= 0) {
        _useSavedRate('No rate was returned for $from to $to.');
        return;
      }
      final fetched = DateTime.now().toUtc();
      final sourceDate = data is Map && data['date'] is String ? data['date'] as String : '';
      try {
        _store.write('rates-${from}_$to.avs'.toLowerCase(), 'rates', <String, Object>{
          'rate': rate.toDouble(),
          'fetched': fetched.toIso8601String(),
          'date': sourceDate,
        });
      } catch (_) {
        // The rate is still shown even if it cannot be saved.
      }
      if (!mounted) {
        return;
      }
      setState(() {
        _rate = rate.toDouble();
        _loading = false;
        _status = '';
        _rateNote = sourceDate.isEmpty
            ? 'Rate from the online currency service.'
            : 'Rate from the online currency service, dated $sourceDate.';
      });
    } catch (_) {
      if (request != _request) {
        return;
      }
      _useSavedRate('Offline or no connection.');
    }
  }

  void _swap() {
    setState(() {
      final tmp = _fromCurrency;
      _fromCurrency = _toCurrency;
      _toCurrency = tmp;
      _rate = null;
    });
    _fetchRate();
  }

  @override
  Widget build(BuildContext context) {
    final amount = double.tryParse(_amountCtrl.text) ?? 0;
    final converted = _rate != null ? (amount * _rate!) : null;

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
      children: [
        AeroCard(
          glowColor: AeroColors.sky500,
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              children: [
                TextField(
                  controller: _amountCtrl,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: const InputDecoration(labelText: 'Amount'),
                  onChanged: (_) => setState(() {}),
                ),
                const SizedBox(height: 16),
                Row(
                  children: [
                    Expanded(
                      child: DropdownButtonFormField<String>(
                        initialValue: _fromCurrency,
                        decoration: const InputDecoration(labelText: 'From'),
                        items: _currencies.map((c) => DropdownMenuItem(value: c, child: Text(c))).toList(),
                        onChanged: (v) {
                          if (v != null) { setState(() => _fromCurrency = v); _fetchRate(); }
                        },
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      child: IconButton(
                        icon: const Icon(Icons.swap_horiz, color: AeroColors.sky400),
                        onPressed: _swap,
                      ),
                    ),
                    Expanded(
                      child: DropdownButtonFormField<String>(
                        initialValue: _toCurrency,
                        decoration: const InputDecoration(labelText: 'To'),
                        items: _currencies.map((c) => DropdownMenuItem(value: c, child: Text(c))).toList(),
                        onChanged: (v) {
                          if (v != null) { setState(() => _toCurrency = v); _fetchRate(); }
                        },
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 20),
                if (_loading)
                  const CircularProgressIndicator()
                else if (converted != null) ...[
                  Text(
                    '${converted.toStringAsFixed(2)} $_toCurrency',
                    style: const TextStyle(fontSize: 32, fontWeight: FontWeight.w300, color: AeroColors.textPrimary),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '1 $_fromCurrency = ${_rate!.toStringAsFixed(4)} $_toCurrency',
                    style: const TextStyle(fontSize: 13, color: AeroColors.textSecondary),
                  ),
                  if (_rateNote.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Text(
                        _rateNote,
                        style: const TextStyle(fontSize: 11, color: AeroColors.textTertiary),
                        textAlign: TextAlign.center,
                      ),
                    ),
                ] else if (_status.isNotEmpty)
                  Text(_status, style: const TextStyle(color: AeroColors.warning)),
              ],
            ),
          ),
        ),
        const SizedBox(height: 20),
        const SectionHeader('Quick conversions', icon: Icons.currency_exchange),
        const SizedBox(height: 8),
        if (_rate != null)
          ...[100, 500, 1000, 5000, 10000].map((v) => Container(
            margin: const EdgeInsets.only(bottom: 6),
            decoration: BoxDecoration(
              gradient: AeroColors.cardGradient,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: AeroColors.navy600, width: 0.5),
            ),
            child: ListTile(
              dense: true,
              title: Text('$v $_fromCurrency', style: const TextStyle(color: AeroColors.textPrimary)),
              trailing: Text(
                '${(v * _rate!).toStringAsFixed(2)} $_toCurrency',
                style: const TextStyle(fontWeight: FontWeight.w500, color: AeroColors.sky400),
              ),
            ),
          )),
      ],
    );
  }
}
