import 'package:flutter/material.dart';
import 'cabin_session.dart';
import 'chat_ui.dart';
import 'flight_group_page.dart';
import 'relay_protocol.dart';
import 'relay_signing.dart';
import 'network_info.dart';
import 'qr_page.dart';
import 'safety_page.dart';
import 'theme.dart';

class RelayPage extends StatefulWidget {
  const RelayPage({super.key, required this.session});

  final CabinSession session;

  @override
  State<RelayPage> createState() => _RelayPageState();
}

class _RelayPageState extends State<RelayPage> {
  final TextEditingController _name = TextEditingController();
  final TextEditingController _code = TextEditingController();
  final TextEditingController _display = TextEditingController();
  String _kind = 'group';
  CurrentNetwork? _network;
  bool _readingNetwork = false;

  RelayEngine get relay => widget.session.relay;

  Future<void> _readNetwork() async {
    if (_readingNetwork) {
      return;
    }
    setState(() => _readingNetwork = true);
    final network = await readCurrentNetwork();
    if (mounted) {
      setState(() {
        _network = network;
        _readingNetwork = false;
      });
    }
  }

  Widget _networkSection() {
    final network = _network;
    final participants = relayParticipants(widget.session);
    final ownId = relay.localHex;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: 16),
        const SectionHeader('Network and participants'),
        const SizedBox(height: 8),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (network == null)
                  const Text(
                    'Check the network to see which Wi-Fi network this device is using.',
                    style: TextStyle(fontSize: 13, color: AeroColors.textSecondary),
                  )
                else ...[
                  Text(
                    network.ssid != null
                        ? 'Wi-Fi network: ${network.ssid}'
                        : network.ssidUnavailable ?? 'Wi-Fi network name unavailable.',
                    style: const TextStyle(color: AeroColors.textPrimary),
                  ),
                  if (network.address != null)
                    Text('This device on the network: ${network.address}', style: const TextStyle(fontSize: 13, color: AeroColors.textSecondary)),
                  if (network.gateway != null)
                    Text('Network gateway: ${network.gateway}', style: const TextStyle(fontSize: 13, color: AeroColors.textSecondary)),
                  const SizedBox(height: 6),
                  Text(
                    network.hostingHotspot
                        ? 'A hotspot interface is active on this device, so this device appears to be providing the local network.'
                        : 'This device does not show a hotspot interface. The gateway address usually belongs to the hotspot or router that provides the network. It does not identify the person who runs it.',
                    style: const TextStyle(fontSize: 13, color: AeroColors.textSecondary, height: 1.4),
                  ),
                ],
                const SizedBox(height: 8),
                OutlinedButton(
                  onPressed: _readingNetwork ? null : _readNetwork,
                  child: Text(_readingNetwork ? 'Checking network' : 'Check current network'),
                ),
                const SizedBox(height: 12),
                Text(
                  'This device: ${relay.displayName}, device ${ownId.substring(0, ownId.length < 8 ? ownId.length : 8)}. '
                  '${relay.enabled && relay.guidelinesAllowRelay ? 'Relay is on, so this device forwards messages for its joined conversations.' : 'Relay is off, so this device is not forwarding messages.'}',
                  style: const TextStyle(fontSize: 13, color: AeroColors.textSecondary, height: 1.4),
                ),
                const SizedBox(height: 8),
                const Text('Devices that sent signed messages in your joined conversations', style: TextStyle(fontWeight: FontWeight.w500)),
                if (participants.isEmpty)
                  const Text(
                    'No other devices have sent messages in your joined conversations yet.',
                    style: TextStyle(fontSize: 13, color: AeroColors.textSecondary),
                  ),
                for (final participant in participants)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Text(
                      '${participant.name}, device ${participant.senderId.substring(0, participant.senderId.length < 8 ? participant.senderId.length : 8)}, in ${participant.roomName}'
                      '${widget.session.blockedSenders.containsKey(participant.senderId) ? ', blocked' : ''}',
                      style: const TextStyle(fontSize: 13, color: AeroColors.textSecondary),
                    ),
                  ),
                const SizedBox(height: 8),
                const Text(
                  'A device id links messages signed by the same key. It does not prove who uses the device. '
                  'Forwarded messages keep the original sender signature, so the devices that passed a message along are not recorded. '
                  'Joining the Wi-Fi network does not join a conversation. A conversation is joined only with its name and code or its QR code.',
                  style: TextStyle(fontSize: 12, color: AeroColors.textTertiary, height: 1.4),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: const [
                Text('Group or family members on a different network', style: TextStyle(fontWeight: FontWeight.w500)),
                SizedBox(height: 6),
                Text(
                  'Relay messages travel only between devices on the same local Wi-Fi network. '
                  'If family or group members are connected to a different hotspot or Wi-Fi network, they cannot receive these messages directly.\n'
                  'To talk together, connect every member to the same Wi-Fi network in the phone settings, when the crew and airline allow it, and join the same conversation with its name and code or QR code.\n'
                  'A participant who joined that conversation may carry some of its stored messages to another network by connecting to that network soon after each message. Each stored message is repeated about once every 20 seconds until it is 30 minutes old. Messages older than 30 minutes are not forwarded, so delivery on the other network is not guaranteed. '
                  'Messages are carried only for conversations that participant joined.',
                  style: TextStyle(fontSize: 13, color: AeroColors.textSecondary, height: 1.4),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  @override
  void initState() {
    super.initState();
    _display.text = relay.displayName;
    relay.addListener(_changed);
  }

  void _changed() {
    if (mounted) {
      setState(() {});
    }
  }

  @override
  void dispose() {
    relay.removeListener(_changed);
    _name.dispose();
    _code.dispose();
    _display.dispose();
    super.dispose();
  }

  void _join() {
    final room = widget.session.joinRelayRoom(_name.text, _code.text, kind: _kind);
    setState(() {
      if (room != null) {
        _name.clear();
        _code.clear();
      }
    });
  }

  Future<void> _leave(RelayRoom room) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Leave ${room.name}?'),
        content: const Text('This device stops forwarding messages for this room. Its chat stays on this device.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          TextButton(onPressed: () => Navigator.pop(context, true), child: const Text('Leave')),
        ],
      ),
    );
    if (confirmed == true) {
      widget.session.leaveRelayRoom(room);
    }
  }

  Widget _peerControls(RelayRoom room) {
    final approved = relay.approvedPeers[room.roomHex];
    final pending = relay.pendingPeers[room.roomHex]?.values.toList() ?? <PendingPeer>[];
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 8, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Your key fingerprint: ${relay.signingPublicKeyHex.isEmpty ? 'Preparing' : fingerprintOf(relay.signingPublicKeyHex)}',
            style: const TextStyle(fontSize: 12, color: AeroColors.textTertiary),
          ),
          if (approved != null)
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Approved person: device ${approved.substring(0, approved.length < 8 ? approved.length : 8)}',
                    style: const TextStyle(fontSize: 13, color: AeroColors.textSecondary),
                  ),
                ),
                TextButton(
                  onPressed: () async {
                    final confirmed = await showDialog<bool>(
                      context: context,
                      builder: (context) => AlertDialog(
                        title: const Text('Remove the approved person?'),
                        content: const Text('The next person who writes in this individual conversation must be approved again.'),
                        actions: [
                          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
                          TextButton(onPressed: () => Navigator.pop(context, true), child: const Text('Remove')),
                        ],
                      ),
                    );
                    if (confirmed == true) {
                      relay.removeApprovedPeer(room.roomHex);
                    }
                  },
                  child: const Text('Remove'),
                ),
              ],
            )
          else if (pending.isEmpty)
            const Text(
              'No person approved yet. When the other person sends a message, approve them here after comparing fingerprints.',
              style: TextStyle(fontSize: 13, color: AeroColors.textSecondary),
            ),
          for (final peer in pending)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('${peer.name} is waiting for approval', style: const TextStyle(color: AeroColors.textPrimary)),
                  Text(
                    'Key fingerprint: ${peer.fingerprint}',
                    style: const TextStyle(fontSize: 12, color: AeroColors.textTertiary),
                  ),
                  const Text(
                    'Compare this fingerprint with the one shown on that person\'s phone before approving.',
                    style: TextStyle(fontSize: 12, color: AeroColors.textSecondary),
                  ),
                  if (approved == null)
                    Wrap(
                      spacing: 8,
                      children: [
                        FilledButton(
                          onPressed: () => widget.session.acceptChatRequest(room.roomHex, peer.senderId),
                          child: Text('Approve ${peer.name}'),
                        ),
                        TextButton(
                          onPressed: () => widget.session.declineChatRequest(room.roomHex, peer.senderId),
                          child: const Text('Decline'),
                        ),
                      ],
                    )
                  else
                    TextButton(
                      onPressed: () => relay.rejectPeer(room.roomHex, peer.senderId),
                      child: const Text('Dismiss'),
                    ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Nearby relay'),
        flexibleSpace: Container(
          decoration: const BoxDecoration(gradient: AeroColors.appBarGradient),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
        children: [
          const Align(
            alignment: Alignment.centerLeft,
            child: Padding(
              padding: EdgeInsets.only(bottom: 12),
              child: RelayLineFigure(),
            ),
          ),
          AeroCard(
            child: Padding(
              padding: const EdgeInsets.all(8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SwitchListTile(
                    title: const Text('Relay chat for joined rooms'),
                    subtitle: const Text('Forwards encrypted messages only for rooms joined on this device.'),
                    value: relay.enabled,
                    onChanged: (value) {
                      if (value && !widget.session.guidelinesAccepted) {
                        setState(() {
                          widget.session.safetyStatus = 'Accept the safety guidelines before turning on relay.';
                          relay.status = widget.session.safetyStatus;
                        });
                        Navigator.of(context).push(
                          AeroPageRoute<void>(builder: (_) => SafetyPage(session: widget.session)),
                        );
                        return;
                      }
                      relay.setEnabled(value);
                    },
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                    child: Text(relay.status, style: const TextStyle(fontSize: 13, color: AeroColors.textSecondary)),
                  ),
                  const Divider(),
                  SwitchListTile(
                    title: const Text('Bluetooth relay'),
                    subtitle: const Text(
                      'Also carries encrypted messages and chat requests for joined conversations over Bluetooth, between nearby AeroVerse devices. Uses Bluetooth only when it is already on.',
                    ),
                    value: widget.session.bluetoothRelayEnabled,
                    onChanged: widget.session.bluetoothLink.available
                        ? (value) async {
                            await widget.session.setBluetoothRelay(value);
                            if (mounted) setState(() {});
                          }
                        : null,
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                    child: Text(
                      widget.session.bluetoothLink.available
                          ? widget.session.bluetoothLink.status
                          : 'Bluetooth relay is available on Android phones.',
                      style: const TextStyle(fontSize: 13, color: AeroColors.textSecondary),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                    child: Text(
                      'Received ${relay.received}. Forwarded ${relay.forwarded}. Stored ${relay.storedCount}. Ignored ${relay.rejected}.',
                      style: const TextStyle(fontSize: 12, color: AeroColors.textTertiary),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          const Text(
            'Each AeroVerse device that joined a room with the same name and code relays that room\'s messages to other participants in range on the same local Wi-Fi network. '
            'Messages for rooms this device has not joined are ignored and are not forwarded. '
            'Relaying uses Wi-Fi local only when carrier confirmation, an already enabled Wi-Fi connection, and crew permission allow it. AeroVerse does not turn Wi-Fi on. When Bluetooth relay is on, the same encrypted messages for joined conversations are also carried over Bluetooth.\n'
            'Message text, sender names, message ids, and sender ids are encrypted. Anyone on the same Wi-Fi network, including the person running a hotspot, can capture packets. '
            'Without the room code they cannot read the message content or change it without the change being rejected. Captured packets still show the room id, hop count, and times, and packets can be dropped or delayed. '
            'Anyone who knows the room name and code can read that conversation, so share the code only with its participants. Use a hotspot password and share it only with people who should join.',
            style: TextStyle(fontSize: 12, color: AeroColors.textTertiary, height: 1.4),
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _display,
            decoration: const InputDecoration(labelText: 'Name shown with your relay messages'),
            onChanged: (value) {
              relay.displayName = value.trim().isEmpty ? 'AeroVerse user' : value.trim();
              widget.session.saveRelaySettings();
            },
          ),
          const SizedBox(height: 16),
          const SectionHeader('Join a conversation'),
          const SizedBox(height: 8),
          if (!widget.session.guidelinesAccepted)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Accept the safety guidelines before joining a conversation or turning on relay.',
                    style: TextStyle(fontSize: 13, color: AeroColors.textSecondary),
                  ),
                  TextButton(
                    onPressed: () async {
                      await Navigator.of(context).push(
                        AeroPageRoute<void>(builder: (_) => SafetyPage(session: widget.session)),
                      );
                      if (mounted) {
                        setState(() {});
                      }
                    },
                    child: const Text('Open Safety and reports'),
                  ),
                ],
              ),
            ),
          Wrap(
            spacing: 8,
            children: [
              ChoiceChip(
                label: const Text('Group chat'),
                selected: _kind == 'group',
                onSelected: (_) => setState(() => _kind = 'group'),
              ),
              ChoiceChip(
                label: const Text('Individual conversation'),
                selected: _kind == 'direct',
                onSelected: (_) => setState(() => _kind = 'direct'),
              ),
            ],
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _name,
            decoration: InputDecoration(labelText: _kind == 'direct' ? 'Conversation name' : 'Room name'),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _code,
            decoration: const InputDecoration(labelText: 'Room code'),
            textCapitalization: TextCapitalization.characters,
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              FilledButton(
                onPressed: _join,
                child: Text(_kind == 'direct' ? 'Join individual conversation' : 'Join room'),
              ),
              OutlinedButton(
                onPressed: () => setState(() => _code.text = generateRoomCode()),
                child: const Text('Create room code'),
              ),
              OutlinedButton.icon(
                onPressed: () async {
                  await Navigator.of(context).push(
                    AeroPageRoute<void>(builder: (_) => QrScanPage(session: widget.session)),
                  );
                  if (mounted) {
                    setState(() {});
                  }
                },
                icon: const Icon(Icons.qr_code_scanner, size: 18),
                label: const Text('Scan QR code'),
              ),
              OutlinedButton.icon(
                onPressed: () async {
                  await Navigator.of(context).push(
                    AeroPageRoute<void>(builder: (_) => FlightGroupPage(session: widget.session)),
                  );
                  if (mounted) {
                    setState(() {});
                  }
                },
                icon: const Icon(Icons.flight, size: 18),
                label: const Text('Flight group chat'),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            _kind == 'direct'
                ? 'Share the conversation name and code only with the one person you want to talk to. Messages from that person stay hidden until you approve their key fingerprint, and messages from anyone else are ignored.'
                : 'Share the room name and code with the participants who should receive and relay its messages.',
            style: TextStyle(fontSize: 12, color: AeroColors.textTertiary),
          ),
          const SizedBox(height: 16),
          const SectionHeader('Joined rooms'),
          if (relay.rooms.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 8),
              child: Text('No joined rooms.', style: TextStyle(color: AeroColors.textSecondary)),
            ),
          for (final room in relay.rooms)
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
            Card(
              child: ListTile(
                title: Text(room.name),
                subtitle: Text(
                  '${relay.isDirectRoom(room.roomHex) ? 'Individual conversation' : 'Group chat'}, room ${room.roomHex.substring(0, 8)}',
                ),
                onTap: () {
                  final chat = widget.session.chats.byId(room.chatId);
                  if (chat == null) {
                    setState(() => relay.status = 'The chat for ${room.name} was deleted. Leave this room to stop forwarding its messages.');
                    return;
                  }
                  Navigator.of(context).push(
                    AeroPageRoute<void>(
                      builder: (_) => ChatThreadPage(session: widget.session, chatId: chat.id),
                    ),
                  );
                },
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      tooltip: 'Show QR code',
                      icon: const Icon(Icons.qr_code_2),
                      onPressed: () => showRoomQr(context, widget.session, room),
                    ),
                    TextButton(onPressed: () => _leave(room), child: const Text('Leave')),
                  ],
                ),
              ),
            ),
          if (relay.isDirectRoom(room.roomHex)) _peerControls(room),
              ],
            ),
          _networkSection(),
        ],
      ),
    );
  }
}
