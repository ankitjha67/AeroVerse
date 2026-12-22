import 'package:flutter/material.dart';

import 'cabin_session.dart';
import 'chat_ui.dart';
import 'flight_group.dart';
import 'qr_page.dart';
import 'radio_policy.dart';
import 'relay_protocol.dart';
import 'theme.dart';

/// Creates or joins the group chat for a flight number and flight date with a shared room code.
class FlightGroupPage extends StatefulWidget {
  const FlightGroupPage({super.key, required this.session, this.today});

  final CabinSession session;

  /// Date used as the default flight date. Tests can set it.
  final DateTime? today;

  @override
  State<FlightGroupPage> createState() => _FlightGroupPageState();
}

class _FlightGroupPageState extends State<FlightGroupPage> {
  late final TextEditingController _flight;
  late final TextEditingController _date;
  final TextEditingController _code = TextEditingController();
  String _status = '';
  bool _joining = false;
  RelayRoom? _joined;

  CabinSession get session => widget.session;

  @override
  void initState() {
    super.initState();
    _flight = TextEditingController(text: session.profile.flightNumber);
    _date = TextEditingController(text: formatFlightDate(widget.today ?? DateTime.now()));
    session.relay.addListener(_changed);
  }

  void _changed() {
    if (mounted) {
      setState(() {});
    }
  }

  @override
  void dispose() {
    session.relay.removeListener(_changed);
    _flight.dispose();
    _date.dispose();
    _code.dispose();
    super.dispose();
  }

  Future<void> _pickDate() async {
    final initial = parseFlightDate(_date.text) ?? widget.today ?? DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: DateTime(initial.year - 1),
      lastDate: DateTime(initial.year + 2, 12, 31),
      helpText: 'Flight date',
    );
    if (picked != null && mounted) {
      setState(() => _date.text = formatFlightDate(picked));
    }
  }

  Future<void> _join() async {
    if (_joining) {
      return;
    }
    setState(() {
      _joining = true;
      _status = '';
    });
    final room = await session.joinFlightGroup(_flight.text, _date.text, _code.text);
    if (!mounted) {
      return;
    }
    setState(() {
      _joining = false;
      _joined = room;
      _status = room == null
          ? session.relay.status
          : 'Joined ${room.name}. Share its room code or QR code only with passengers on this flight who should join.'
              '${session.policy.allows(Transport.wifiLocal) ? ' Chat settings for local Wi-Fi are on.' : ' Chat over local Wi-Fi is still denied by the radio policy, for example when crew permission is off or the region does not allow it.'}';
      if (room != null && room.code.isNotEmpty) {
        _code.text = room.code;
      }
    });
  }

  Future<void> _scan() async {
    await Navigator.of(context).push(
      AeroPageRoute<void>(builder: (_) => QrScanPage(session: session)),
    );
    if (mounted) {
      setState(() => _status = session.relay.status);
    }
  }

  void _openChat(RelayRoom room) {
    final chat = session.chats.byId(room.chatId);
    if (chat == null) {
      setState(() => _status = 'The chat for ${room.name} was deleted. Leave this group on the Nearby relay page.');
      return;
    }
    Navigator.of(context).push(
      AeroPageRoute<void>(builder: (_) => ChatThreadPage(session: session, chatId: chat.id)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final joined = session.relay.rooms.where((room) => isFlightGroupName(room.name)).toList();
    final previewDate = parseFlightDate(_date.text);
    final preview = flightNumberProblem(_flight.text) == null && previewDate != null
        ? flightGroupName(_flight.text, previewDate)
        : '';
    return Scaffold(
      appBar: AppBar(
        title: const Text('Flight group chat'),
        flexibleSpace: Container(decoration: const BoxDecoration(gradient: AeroColors.appBarGradient)),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
        children: [
          const Text(
            'Create or join a group chat for passengers on the same flight. The group is named after the flight number and flight date. '
            'Everyone joins with the same room code, or by scanning the group QR code.',
            style: TextStyle(fontSize: 14, color: AeroColors.textPrimary, height: 1.4),
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _flight,
            textCapitalization: TextCapitalization.characters,
            decoration: const InputDecoration(
              labelText: 'Flight number',
              helperText: 'For example AI 101. Filled from your profile when it has a flight number.',
            ),
            onChanged: (_) => setState(() {}),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _date,
            keyboardType: TextInputType.datetime,
            decoration: InputDecoration(
              labelText: 'Flight date',
              helperText: 'YYYY-MM-DD. The same flight number on another date is a separate group.',
              suffixIcon: IconButton(
                tooltip: 'Choose flight date',
                icon: const Icon(Icons.calendar_today_outlined),
                onPressed: _pickDate,
              ),
            ),
            onChanged: (_) => setState(() {}),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _code,
            textCapitalization: TextCapitalization.characters,
            decoration: const InputDecoration(
              labelText: 'Room code',
              helperText: 'Enter the code shared for this flight, or create one and share it.',
            ),
          ),
          if (preview.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Text(
                'Group name: $preview',
                style: const TextStyle(fontSize: 13, color: AeroColors.textSecondary),
              ),
            ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              FilledButton(
                onPressed: _joining ? null : _join,
                child: Text(_joining ? 'Joining' : 'Join flight group chat'),
              ),
              OutlinedButton(
                onPressed: () => setState(() => _code.text = generateRoomCode()),
                child: const Text('Create room code'),
              ),
              OutlinedButton.icon(
                onPressed: _scan,
                icon: const Icon(Icons.qr_code_scanner, size: 18),
                label: const Text('Scan QR code'),
              ),
            ],
          ),
          const SizedBox(height: 8),
          const Text(
            'The flight number and date are public, so the room code keeps the group limited to people who received it. '
            'Anyone who has the room code or QR code can join and read the group. Share it only with passengers on this flight who should join. '
            'Messages travel over the local Wi-Fi network or Bluetooth between devices that joined this group, when the radio policy allows it.',
            style: TextStyle(fontSize: 12, color: AeroColors.textTertiary, height: 1.4),
          ),
          if (_status.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Semantics(
                liveRegion: true,
                child: Text(_status, style: const TextStyle(fontSize: 13, color: AeroColors.textPrimary, height: 1.4)),
              ),
            ),
          if (_joined != null) ...[
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                OutlinedButton.icon(
                  onPressed: () => showRoomQr(context, session, _joined!),
                  icon: const Icon(Icons.qr_code_2, size: 18),
                  label: const Text('Show group QR code'),
                ),
                FilledButton(
                  onPressed: () => _openChat(_joined!),
                  child: const Text('Open flight group chat'),
                ),
              ],
            ),
          ],
          const SizedBox(height: 16),
          const SectionHeader('Joined flight group chats'),
          if (joined.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 8),
              child: Text('No flight group chats joined.', style: TextStyle(color: AeroColors.textSecondary)),
            ),
          for (final room in joined)
            Card(
              child: ListTile(
                title: Text(room.name),
                subtitle: Text(room.code.isEmpty ? 'Group chat' : 'Group chat, room code ${room.code}'),
                onTap: () => _openChat(room),
                trailing: IconButton(
                  tooltip: 'Show QR code',
                  icon: const Icon(Icons.qr_code_2),
                  onPressed: () => showRoomQr(context, session, room),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
