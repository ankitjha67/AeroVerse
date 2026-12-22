import 'package:flutter/material.dart';

import 'theme.dart';
import 'weather_service.dart';

class WeatherPage extends StatefulWidget {
  const WeatherPage({super.key, this.service});

  final WeatherService? service;

  @override
  State<WeatherPage> createState() => _WeatherPageState();
}

class _WeatherPageState extends State<WeatherPage> with SingleTickerProviderStateMixin {
  late final WeatherService _service = widget.service ?? WeatherService();
  final TextEditingController _searchCtrl = TextEditingController();
  CityLocation? _selectedCity;
  WeatherReport? _report;
  List<CityLocation> _matches = [];
  bool _loading = false;
  int _request = 0;
  String _searchStatus = '';

  late final AnimationController _fadeCtrl;
  late final Animation<double> _fadeIn;

  @override
  void initState() {
    super.initState();
    _fadeCtrl = AnimationController(vsync: this, duration: const Duration(milliseconds: 400));
    _fadeIn = CurvedAnimation(parent: _fadeCtrl, curve: Curves.easeOut);
    _selectCity(WeatherService.presets['Delhi']!);
  }

  @override
  void dispose() {
    _fadeCtrl.dispose();
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _selectCity(CityLocation city) async {
    final request = ++_request;
    setState(() {
      _selectedCity = city;
      _loading = true;
      _report = null;
      _matches = [];
    });
    final report = await _service.load(city);
    if (!mounted || request != _request) {
      return;
    }
    setState(() {
      _report = report;
      _loading = false;
    });
    _fadeCtrl.forward(from: 0);
  }

  Future<void> _searchCity() async {
    final request = ++_request;
    setState(() {
      _loading = true;
      _searchStatus = '';
      _matches = [];
    });
    final cities = await _service.searchCity(_searchCtrl.text);
    if (!mounted || request != _request) {
      return;
    }
    if (cities.length == 1) {
      await _selectCity(cities.first);
      return;
    }
    setState(() {
      _loading = false;
      _matches = cities;
      _searchStatus = cities.isEmpty ? _service.status : 'Choose a city.';
    });
  }

  @override
  Widget build(BuildContext context) {
    final report = _report;
    final weather = report?.weather;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Weather'),
        flexibleSpace: Container(
          decoration: const BoxDecoration(gradient: AeroColors.appBarGradient),
        ),
        actions: [
          IconButton(
            tooltip: 'Refresh weather',
            onPressed: _selectedCity == null || _loading ? null : () => _selectCity(_selectedCity!),
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: Container(
        decoration: const BoxDecoration(gradient: AeroColors.surfaceGradient),
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _searchCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Search city',
                        prefixIcon: Icon(Icons.search, size: 20),
                      ),
                      onSubmitted: (_) => _searchCity(),
                    ),
                  ),
                  const SizedBox(width: 8),
                  FilledButton(onPressed: _loading ? null : _searchCity, child: const Text('Go')),
                ],
              ),
            ),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              child: Row(
                children: WeatherService.presets.entries.map((e) {
                  final selected = _selectedCity?.name == e.value.name &&
                      _selectedCity?.latitude == e.value.latitude;
                  return Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: ChoiceChip(
                      label: Text(e.key),
                      selected: selected,
                      onSelected: (_) => _selectCity(e.value),
                    ),
                  );
                }).toList(),
              ),
            ),
            if (_matches.isNotEmpty || _searchStatus.isNotEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (_searchStatus.isNotEmpty)
                      Text(_searchStatus, style: const TextStyle(color: AeroColors.textSecondary)),
                    for (final city in _matches)
                      ListTile(
                        title: Text(city.label),
                        onTap: () => _selectCity(city),
                      ),
                  ],
                ),
              ),
            if (_loading)
              const Expanded(child: Center(child: CircularProgressIndicator()))
            else if (weather != null && report != null)
              Expanded(
                child: FadeTransition(
                  opacity: _fadeIn,
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 32),
                    children: [
                      _buildCurrentCard(weather),
                      const SizedBox(height: 8),
                      Text(
                        report.note,
                        style: TextStyle(
                          fontSize: 12,
                          color: report.fromCache ? AeroColors.textSecondary : AeroColors.textTertiary,
                        ),
                      ),
                      const SizedBox(height: 16),
                      _buildDetailsGrid(weather),
                      const SizedBox(height: 16),
                      if (report.hourly.isNotEmpty) ...[
                        const SectionHeader('Hourly forecast', icon: Icons.schedule),
                        const SizedBox(height: 8),
                        _buildHourlyScroller(report.hourly),
                      ],
                    ],
                  ),
                ),
              )
            else
              Expanded(
                child: Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Text(
                      report?.note ?? 'Select a city',
                      textAlign: TextAlign.center,
                      style: const TextStyle(color: AeroColors.textSecondary),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildCurrentCard(WeatherData w) {
    return AeroCard(
      glowColor: AeroColors.sky500,
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          children: [
            Text(
              w.cityName,
              style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w600, color: AeroColors.textPrimary),
            ),
            const SizedBox(height: 4),
            Text(
              w.weatherLabel,
              style: const TextStyle(fontSize: 14, color: AeroColors.sky400),
            ),
            const SizedBox(height: 12),
            Text(
              '${w.temperature.toStringAsFixed(1)} C',
              style: const TextStyle(fontSize: 48, fontWeight: FontWeight.w300, color: AeroColors.textPrimary),
            ),
            Text(
              w.feelsLike == null ? 'Feels like temperature not reported' : 'Feels like ${w.feelsLike!.toStringAsFixed(1)} C',
              style: const TextStyle(fontSize: 14, color: AeroColors.textSecondary),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildDetailsGrid(WeatherData w) {
    final wind = w.windSpeed == null
        ? 'Not reported'
        : '${w.windSpeed!.toStringAsFixed(1)} km/h${w.windDirection == null ? '' : ' ${w.windDirectionLabel}'}';
    final items = <_DetailItem>[
      _DetailItem('Humidity', w.humidity == null ? 'Not reported' : '${w.humidity}%', Icons.water_drop_outlined),
      _DetailItem('Wind', wind, Icons.air),
      _DetailItem('Pressure', w.pressure == null ? 'Not reported' : '${w.pressure!.toStringAsFixed(0)} hPa', Icons.compress),
      _DetailItem(
        'Visibility',
        w.visibility == null ? 'Not reported' : '${(w.visibility! / 1000).toStringAsFixed(1)} km',
        Icons.visibility_outlined,
      ),
      _DetailItem(
        'Precipitation',
        w.precipitation == null ? 'Not reported' : '${w.precipitation!.toStringAsFixed(1)} mm',
        Icons.grain,
      ),
    ];
    return Wrap(
      spacing: 12,
      runSpacing: 12,
      children: items.map((item) => SizedBox(
        width: (MediaQuery.of(context).size.width - 44) / 2,
        child: AeroCard(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Row(
              children: [
                Icon(item.icon, size: 20, color: AeroColors.sky400),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(item.label, style: const TextStyle(fontSize: 11, color: AeroColors.textTertiary)),
                      const SizedBox(height: 2),
                      Text(item.value, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w500, color: AeroColors.textPrimary)),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      )).toList(),
    );
  }

  Widget _buildHourlyScroller(List<HourlyForecast> hourly) {
    return SizedBox(
      height: 110,
      child: ListView.builder(
        scrollDirection: Axis.horizontal,
        itemCount: hourly.length,
        itemBuilder: (context, i) {
          final h = hourly[i];
          return Container(
            width: 72,
            margin: const EdgeInsets.only(right: 8),
            decoration: BoxDecoration(
              gradient: AeroColors.cardGradient,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: AeroColors.navy600, width: 0.5),
            ),
            padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 6),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  '${h.time.hour.toString().padLeft(2, '0')}:00',
                  style: const TextStyle(fontSize: 12, color: AeroColors.textSecondary),
                ),
                Text(
                  '${h.temperature.toStringAsFixed(0)} C',
                  style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: AeroColors.textPrimary),
                ),
                Text(
                  h.windSpeed == null ? '' : '${h.windSpeed!.toStringAsFixed(0)} km/h',
                  style: const TextStyle(fontSize: 10, color: AeroColors.textTertiary),
                ),
                if (h.precipitation != null && h.precipitation! > 0)
                  Text(
                    '${h.precipitation!.toStringAsFixed(1)} mm',
                    style: const TextStyle(fontSize: 10, color: AeroColors.sky400),
                  ),
              ],
            ),
          );
        },
      ),
    );
  }
}

class _DetailItem {
  final String label;
  final String value;
  final IconData icon;
  _DetailItem(this.label, this.value, this.icon);
}
