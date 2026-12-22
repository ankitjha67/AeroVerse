import 'package:flutter/material.dart';

import 'theme.dart';

class _CountryEmergency {
  final String country;
  final String police;
  final String ambulance;
  final String fire;
  final String universal;
  final List<String> notes;

  const _CountryEmergency({
    required this.country,
    required this.police,
    required this.ambulance,
    required this.fire,
    this.universal = '',
    this.notes = const [],
  });
}

class EmergencyPage extends StatefulWidget {
  const EmergencyPage({super.key});

  @override
  State<EmergencyPage> createState() => _EmergencyPageState();
}

class _EmergencyPageState extends State<EmergencyPage> {
  String _selectedCountry = 'India';

  static const List<_CountryEmergency> _data = [
    _CountryEmergency(country: 'India', police: '100', ambulance: '102', fire: '101', universal: '112', notes: ['Women helpline: 1091', 'Child helpline: 1098', 'DGCA aviation: 011-24622495']),
    _CountryEmergency(country: 'USA', police: '911', ambulance: '911', fire: '911', universal: '911', notes: ['Poison control: 1-800-222-1222', 'Coast Guard: 1-800-424-8802']),
    _CountryEmergency(country: 'UK', police: '999', ambulance: '999', fire: '999', universal: '112', notes: ['Non-emergency police: 101', 'NHS helpline: 111']),
    _CountryEmergency(country: 'UAE', police: '999', ambulance: '998', fire: '997', notes: ['Tourist police: 901', 'Coast Guard: 996']),
    _CountryEmergency(country: 'Singapore', police: '999', ambulance: '995', fire: '995', notes: ['Non-emergency: 1800-255-0000']),
    _CountryEmergency(country: 'Japan', police: '110', ambulance: '119', fire: '119', notes: ['Japan helpline (English): 0570-064-401']),
    _CountryEmergency(country: 'Thailand', police: '191', ambulance: '1669', fire: '199', notes: ['Tourist police: 1155']),
    _CountryEmergency(country: 'Australia', police: '000', ambulance: '000', fire: '000', universal: '112', notes: ['Poisons info: 13 11 26']),
    _CountryEmergency(country: 'Germany', police: '110', ambulance: '112', fire: '112', universal: '112', notes: ['Poison center: 030-19240']),
    _CountryEmergency(country: 'France', police: '17', ambulance: '15', fire: '18', universal: '112', notes: ['SAMU: 15']),
    _CountryEmergency(country: 'Canada', police: '911', ambulance: '911', fire: '911', notes: ['Poison center: 1-800-268-9017']),
    _CountryEmergency(country: 'Malaysia', police: '999', ambulance: '999', fire: '994', notes: ['Tourist police: 03-2149 6590']),
  ];

  static const List<_TravelTip> _tips = [
    _TravelTip('Keep a photo of your passport on your phone', Icons.badge_outlined),
    _TravelTip('Note the nearest embassy or consulate address', Icons.account_balance_outlined),
    _TravelTip('Share your itinerary with someone you trust', Icons.share_outlined),
    _TravelTip('Carry travel insurance documents offline', Icons.health_and_safety_outlined),
    _TravelTip('Know basic phrases in the local language', Icons.translate),
    _TravelTip('Register with your embassy before travel', Icons.how_to_reg_outlined),
    _TravelTip('Keep emergency cash separate from wallet', Icons.payments_outlined),
    _TravelTip('Save offline maps of your destination', Icons.map_outlined),
  ];

  @override
  Widget build(BuildContext context) {
    final country = _data.firstWhere((c) => c.country == _selectedCountry);
    return Scaffold(
      appBar: AppBar(
        title: const Text('Emergency info'),
        flexibleSpace: Container(
          decoration: const BoxDecoration(gradient: AeroColors.appBarGradient),
        ),
      ),
      body: Container(
        decoration: const BoxDecoration(gradient: AeroColors.surfaceGradient),
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
          children: [
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: _data.map((c) {
                  final selected = c.country == _selectedCountry;
                  return Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: ChoiceChip(
                      label: Text(c.country),
                      selected: selected,
                      onSelected: (_) => setState(() => _selectedCountry = c.country),
                    ),
                  );
                }).toList(),
              ),
            ),
            const SizedBox(height: 16),
            const SectionHeader('Emergency numbers', icon: Icons.phone_in_talk),
            const SizedBox(height: 8),
            _buildNumberRow('Police', country.police, AeroColors.warning),
            _buildNumberRow('Ambulance', country.ambulance, AeroColors.error),
            _buildNumberRow('Fire', country.fire, AeroColors.warning),
            if (country.universal.isNotEmpty)
              _buildNumberRow('Universal', country.universal, AeroColors.sky500),
            if (country.notes.isNotEmpty) ...[
              const SizedBox(height: 16),
              const SectionHeader('Other helplines', icon: Icons.support_agent),
              const SizedBox(height: 8),
              ...country.notes.map((note) => Container(
                margin: const EdgeInsets.only(bottom: 6),
                decoration: BoxDecoration(
                  gradient: AeroColors.cardGradient,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: AeroColors.navy600, width: 0.5),
                ),
                child: ListTile(
                  dense: true,
                  leading: const Icon(Icons.info_outline, size: 18, color: AeroColors.textTertiary),
                  title: Text(note, style: const TextStyle(fontSize: 13, color: AeroColors.textPrimary)),
                ),
              )),
            ],
            const SizedBox(height: 20),
            const SectionHeader('Travel safety tips', icon: Icons.shield_outlined),
            const SizedBox(height: 8),
            ..._tips.map((tip) => Container(
              margin: const EdgeInsets.only(bottom: 6),
              decoration: BoxDecoration(
                gradient: AeroColors.cardGradient,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: AeroColors.navy600, width: 0.5),
              ),
              child: ListTile(
                dense: true,
                leading: Icon(tip.icon, size: 20, color: AeroColors.sky400),
                title: Text(tip.text, style: const TextStyle(fontSize: 13, color: AeroColors.textPrimary)),
              ),
            )),
          ],
        ),
      ),
    );
  }

  Widget _buildNumberRow(String label, String number, Color color) {
    return AeroCard(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        child: Row(
          children: [
            Icon(Icons.call, size: 20, color: color),
            const SizedBox(width: 12),
            Expanded(
              child: Text(label, style: const TextStyle(fontSize: 14, color: AeroColors.textSecondary)),
            ),
            Text(
              number,
              style: TextStyle(fontSize: 24, fontWeight: FontWeight.w300, color: color, fontFeatures: const [FontFeature.tabularFigures()]),
            ),
          ],
        ),
      ),
    );
  }
}

class _TravelTip {
  final String text;
  final IconData icon;
  const _TravelTip(this.text, this.icon);
}
