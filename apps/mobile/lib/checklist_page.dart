import 'package:flutter/material.dart';

import 'local_file_store.dart';
import 'theme.dart';

class _ChecklistCategory {
  final String name;
  final IconData icon;
  final List<String> items;

  const _ChecklistCategory(this.name, this.icon, this.items);
}

class ChecklistPage extends StatefulWidget {
  const ChecklistPage({super.key, this.store});

  final LocalFileStore? store;

  @override
  State<ChecklistPage> createState() => _ChecklistPageState();
}

class _ChecklistPageState extends State<ChecklistPage> {
  final Set<String> _checked = {};
  final TextEditingController _customCtrl = TextEditingController();
  late final LocalFileStore _store = widget.store ?? LocalFileStore();
  String _storeStatus = '';

  static const _file = 'checklist.avs';
  static const _aad = 'checklist';

  @override
  void initState() {
    super.initState();
    try {
      final saved = _store.read(_file, _aad);
      if (saved is Map) {
        final checked = saved['checked'];
        final custom = saved['custom'];
        if (checked is List) {
          _checked.addAll(checked.whereType<String>());
        }
        if (custom is List) {
          _customItems.addAll(custom.whereType<String>());
        }
        _storeStatus = 'Checklist restored from this device.';
      }
    } catch (_) {
      _storeStatus = 'Stored checklist could not be opened.';
    }
  }

  void _save() {
    try {
      _store.write(_file, _aad, <String, Object>{
        'checked': _checked.toList()..sort(),
        'custom': _customItems,
      });
      _storeStatus = 'Checklist saved on this device.';
    } catch (_) {
      _storeStatus = 'Checklist could not be saved on this device.';
    }
  }

  static const List<_ChecklistCategory> _categories = [
    _ChecklistCategory('Documents', Icons.folder_outlined, [
      'Passport', 'Visa documents', 'Boarding pass', 'Travel insurance',
      'Hotel confirmation', 'ID card', 'Vaccination certificate',
    ]),
    _ChecklistCategory('Electronics', Icons.devices, [
      'Phone charger', 'Power bank', 'Earphones', 'Universal adapter',
      'Laptop and charger', 'Camera',
    ]),
    _ChecklistCategory('Essentials', Icons.backpack_outlined, [
      'Wallet and cash', 'Medications', 'Water bottle', 'Snacks',
      'Neck pillow', 'Eye mask', 'Pen (for forms)',
    ]),
    _ChecklistCategory('Clothing', Icons.checkroom, [
      'Change of clothes', 'Warm layer', 'Comfortable shoes',
      'Socks', 'Sleepwear',
    ]),
    _ChecklistCategory('Toiletries', Icons.wash_outlined, [
      'Toothbrush and paste', 'Deodorant', 'Sunscreen',
      'Hand sanitizer', 'Tissues', 'Lip balm',
    ]),
    _ChecklistCategory('In-cabin', Icons.airline_seat_recline_normal, [
      'Book or e-reader', 'Downloaded entertainment',
      'Noise-cancelling headphones', 'Chewing gum',
      'Motion sickness medicine', 'Blanket or shawl',
    ]),
  ];

  final List<String> _customItems = [];

  int get _totalItems {
    var count = 0;
    for (final c in _categories) {
      count += c.items.length;
    }
    return count + _customItems.length;
  }

  @override
  void dispose() {
    _customCtrl.dispose();
    super.dispose();
  }

  void _addCustomItem() {
    final text = _customCtrl.text.trim();
    if (text.isEmpty) return;
    if (_customItems.contains(text) || _categories.any((c) => c.items.contains(text))) {
      setState(() {
        _storeStatus = 'That item is already on the checklist.';
        _customCtrl.clear();
      });
      return;
    }
    setState(() {
      _customItems.add(text);
      _customCtrl.clear();
      _save();
    });
  }

  @override
  Widget build(BuildContext context) {
    final progress = _totalItems > 0 ? _checked.length / _totalItems : 0.0;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Packing checklist'),
        flexibleSpace: Container(
          decoration: const BoxDecoration(gradient: AeroColors.appBarGradient),
        ),
        actions: [
          if (_checked.isNotEmpty)
            TextButton(
              onPressed: () => setState(() {
                _checked.clear();
                _save();
              }),
              child: const Text('Reset', style: TextStyle(color: AeroColors.sky300)),
            ),
        ],
      ),
      body: Container(
        decoration: const BoxDecoration(gradient: AeroColors.surfaceGradient),
        child: Column(
          children: [
            Container(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
              decoration: const BoxDecoration(
                color: AeroColors.surfaceCard,
                border: Border(bottom: BorderSide(color: AeroColors.navy600, width: 0.5)),
              ),
              child: Column(
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        '${_checked.length} of $_totalItems packed',
                        style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w500, color: AeroColors.textPrimary),
                      ),
                      Text(
                        '${(progress * 100).toInt()}%',
                        style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: AeroColors.sky400),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(4),
                    child: LinearProgressIndicator(
                      value: progress,
                      minHeight: 6,
                      backgroundColor: AeroColors.navy600,
                      valueColor: AlwaysStoppedAnimation<Color>(
                        progress == 1.0 ? AeroColors.success : AeroColors.sky500,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
                children: [
                  ..._categories.map(_buildCategory),
                  if (_customItems.isNotEmpty)
                    _buildCategory(_ChecklistCategory('Custom items', Icons.add_box_outlined, _customItems)),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _customCtrl,
                          decoration: const InputDecoration(
                            labelText: 'Add custom item',
                            prefixIcon: Icon(Icons.add, size: 20),
                          ),
                          onSubmitted: (_) => _addCustomItem(),
                        ),
                      ),
                      const SizedBox(width: 8),
                      FilledButton(onPressed: _addCustomItem, child: const Text('Add')),
                    ],
                  ),
                  if (_storeStatus.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Text(_storeStatus, style: const TextStyle(fontSize: 12, color: AeroColors.textTertiary)),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildCategory(_ChecklistCategory cat) {
    final catChecked = cat.items.where((i) => _checked.contains('${cat.name}:$i')).length;
    final allDone = catChecked == cat.items.length && cat.items.isNotEmpty;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: 12),
        Row(
          children: [
            Icon(cat.icon, size: 18, color: allDone ? AeroColors.success : AeroColors.sky400),
            const SizedBox(width: 8),
            Text(
              cat.name,
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w600,
                color: allDone ? AeroColors.success : AeroColors.textPrimary,
              ),
            ),
            const SizedBox(width: 8),
            Text(
              '$catChecked/${cat.items.length}',
              style: const TextStyle(fontSize: 12, color: AeroColors.textTertiary),
            ),
          ],
        ),
        const SizedBox(height: 6),
        ...cat.items.map((item) {
          final key = '${cat.name}:$item';
          final done = _checked.contains(key);
          return AnimatedContainer(
            duration: const Duration(milliseconds: 200),
            margin: const EdgeInsets.only(bottom: 4),
            decoration: BoxDecoration(
              gradient: done ? null : AeroColors.cardGradient,
              color: done ? AeroColors.successSoft : null,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(
                color: done ? AeroColors.success.withValues(alpha: 0.3) : AeroColors.navy600,
                width: 0.5,
              ),
            ),
            child: Material(
              type: MaterialType.transparency,
              child: CheckboxListTile(
              dense: true,
              value: done,
              onChanged: (v) {
                setState(() {
                  if (v == true) {
                    _checked.add(key);
                  } else {
                    _checked.remove(key);
                  }
                  _save();
                });
              },
              title: Text(
                item,
                style: TextStyle(
                  fontSize: 13,
                  color: done ? AeroColors.success : AeroColors.textPrimary,
                  decoration: done ? TextDecoration.lineThrough : null,
                ),
              ),
              controlAffinity: ListTileControlAffinity.leading,
              activeColor: AeroColors.success,
            ),
            ),
          );
        }),
      ],
    );
  }
}
