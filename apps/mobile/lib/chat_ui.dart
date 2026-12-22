import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'airport_info_page.dart';
import 'below_page.dart';
import 'cabin_pressure_page.dart';
import 'cabin_session.dart';
import 'checklist_page.dart';
import 'emergency_page.dart';
import 'emoji_picker.dart';
import 'settings_page.dart';
import 'file_picker.dart';
import 'chat_store.dart';
import 'comfort_page.dart';
import 'converter_page.dart';
import 'flight_group_page.dart';
import 'flight_page.dart';
import 'jetlag_page.dart';
import 'meeting_planner_page.dart';
import 'noise_page.dart';
import 'phrasebook_page.dart';
import 'profile_page.dart';
import 'qr_invite.dart';
import 'qr_page.dart';
import 'user_profile.dart';
import 'relay_page.dart';
import 'safety_page.dart';
import 'theme.dart';
import 'travel_tools_page.dart';
import 'weather_page.dart';

/// Saves one conversation through the Android save dialog, to a location the user chooses outside the app.
Future<void> saveChatExport(CabinSession session, String chatId) async {
  final text = session.exportChat(chatId);
  if (text.isEmpty) {
    return;
  }
  final chat = session.chats.byId(chatId);
  final title = (chat?.title ?? 'chat').replaceAll(RegExp(r'[^A-Za-z0-9._-]+'), '_');
  final safeTitle = title.isEmpty ? 'chat' : title;
  try {
    final name = await saveDeviceTextFile(name: 'aeroverse-chat-$safeTitle.txt', text: text);
    session.chats.status = name == null
        ? 'Chat was not saved.'
        : 'Chat saved as $name. A file saved outside the app stays there if AeroVerse is uninstalled.';
  } on PlatformException {
    session.chats.status = 'The chat could not be saved to the chosen location.';
  } on MissingPluginException {
    session.chats.status = 'Saving to a file is not available on this device.';
  }
}

String chatTime(DateTime time) {
  final local = time.toLocal();
  final hour = local.hour.toString().padLeft(2, '0');
  final minute = local.minute.toString().padLeft(2, '0');
  return '$hour:$minute';
}

String chatDay(DateTime time) {
  final local = time.toLocal();
  final month = local.month.toString().padLeft(2, '0');
  final day = local.day.toString().padLeft(2, '0');
  return '${local.year}-$month-$day';
}

String chatStatusLabel(String status) {
  switch (status) {
    case 'retained':
      return 'Retained';
    case 'frozen':
      return 'Frozen';
    case 'authorized':
      return 'Authorized';
    case 'saved':
      return 'Saved';
    case 'relayed':
      return 'Sent to relay';
    case 'received':
      return 'Received';
    default:
      return status;
  }
}

class ChatHomePage extends StatefulWidget {
  const ChatHomePage({super.key, required this.session, required this.cabinBuilder});

  final CabinSession session;
  final WidgetBuilder cabinBuilder;

  @override
  State<ChatHomePage> createState() => _ChatHomePageState();
}

class _ChatHomePageState extends State<ChatHomePage> {
  final TextEditingController _search = TextEditingController();

  CabinSession get session => widget.session;

  @override
  void initState() {
    super.initState();
    session.relay.addListener(_relayChanged);
  }

  void _relayChanged() {
    if (mounted) {
      setState(() {});
    }
  }

  @override
  void dispose() {
    session.relay.removeListener(_relayChanged);
    _search.dispose();
    super.dispose();
  }

  void _refresh(VoidCallback action) {
    setState(action);
  }

  Future<void> _newChat() async {
    final created = await showDialog<List<String>>(
      context: context,
      builder: (context) => const _NewChatDialog(),
    );
    if (!mounted) {
      return;
    }
    if (created != null && created.length == 2 && created[1] == 'flight') {
      await Navigator.of(context).push(
        AeroPageRoute<void>(builder: (_) => FlightGroupPage(session: session)),
      );
      if (mounted) {
        _refresh(() {});
      }
      return;
    }
    if (created != null && created.length == 2) {
      _refresh(() => session.createChat(created[0], created[1]));
    }
  }

  @override
  Widget build(BuildContext context) {
    final shown = session.chats.visible();
    return Scaffold(
      appBar: AppBar(
        title: const Text('AeroVerse'),
        flexibleSpace: Container(
          decoration: const BoxDecoration(gradient: AeroColors.appBarGradient),
        ),
        actions: <Widget>[
          IconButton(
            tooltip: 'Settings',
            icon: const Icon(Icons.settings_outlined),
            onPressed: () async {
              await Navigator.of(context).push(
                AeroPageRoute<void>(builder: (_) => SettingsPage(session: session)),
              );
              if (mounted) _refresh(() {});
            },
          ),
          PopupMenuButton<String>(
            tooltip: 'More tools',
            color: AeroColors.surfaceCard,
            onSelected: (v) async {
              Widget? page;
              if (v == 'flight') page = FlightTrackerPage(session: session);
              if (v == 'weather') page = const WeatherPage();
              if (v == 'tools') page = const TravelToolsPage();
              if (v == 'checklist') page = const ChecklistPage();
              if (v == 'emergency') page = const EmergencyPage();
              if (v == 'airport') page = const AirportInfoPage();
              if (v == 'converter') page = const ConverterPage();
              if (v == 'comfort') page = const ComfortPage();
              if (v == 'meeting') page = const MeetingPlannerPage();
              if (v == 'noise') page = const NoisePage();
              if (v == 'phrasebook') page = const PhrasebookPage();
              if (v == 'jetlag') page = const JetLagPage();
              if (v == 'pressure') page = const CabinPressurePage();
              if (v == 'relay') page = RelayPage(session: session);
              if (v == 'settings') page = SettingsPage(session: session);
              if (page != null) {
                await Navigator.of(context).push(AeroPageRoute<void>(builder: (_) => page!));
                if (mounted) _refresh(() {});
              }
            },
            itemBuilder: (_) => const [
              PopupMenuItem(value: 'flight', child: Text('Flight tracker')),
              PopupMenuItem(value: 'weather', child: Text('Weather')),
              PopupMenuItem(value: 'tools', child: Text('Travel tools')),
              PopupMenuItem(value: 'checklist', child: Text('Packing checklist')),
              PopupMenuItem(value: 'emergency', child: Text('Emergency info')),
              PopupMenuItem(value: 'airport', child: Text('Airport info')),
              PopupMenuItem(value: 'converter', child: Text('Unit converter')),
              PopupMenuItem(value: 'comfort', child: Text('Seat comfort')),
              PopupMenuItem(value: 'meeting', child: Text('Meeting planner')),
              PopupMenuItem(value: 'noise', child: Text('Noise level')),
              PopupMenuItem(value: 'phrasebook', child: Text('Phrasebook')),
              PopupMenuItem(value: 'jetlag', child: Text('Jet lag calculator')),
              PopupMenuItem(value: 'pressure', child: Text('Cabin pressure')),
              PopupMenuItem(value: 'relay', child: Text('Nearby relay')),
              PopupMenuItem(value: 'settings', child: Text('Settings')),
            ],
            child: const Padding(
              padding: EdgeInsets.symmetric(horizontal: 12, vertical: 12),
              child: Text('More', style: TextStyle(color: AeroColors.sky300)),
            ),
          ),
        ],
      ),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          _BelowSummary(
            session: session,
            onOpen: () async {
              await Navigator.of(context).push(
                AeroPageRoute<void>(builder: (_) => BelowPage(session: session)),
              );
              if (mounted) {
                _refresh(() {});
              }
            },
          ),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
            decoration: const BoxDecoration(
              color: AeroColors.surface,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text(
                      session.regionLabel(),
                      style: const TextStyle(fontSize: 12, color: AeroColors.textSecondary, fontWeight: FontWeight.w500),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        session.canDiscoverStrangers()
                            ? 'Stranger discovery is allowed for this age and consent state.'
                            : 'Stranger discovery is closed.',
                        style: TextStyle(
                          fontSize: 12,
                          color: AeroColors.textOnDark.withValues(alpha: 0.6),
                        ),
                      ),
                    ),
                  ],
                ),
                if (!session.policy.crewPermission)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                      decoration: BoxDecoration(
                        color: AeroColors.warning.withValues(alpha: 0.15),
                        borderRadius: BorderRadius.circular(4),
                      ),
                      child: const Text(
                        'Crew stop is active. Messages stay on this device.',
                        style: TextStyle(fontSize: 12, color: AeroColors.warning, fontWeight: FontWeight.w500),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
            child: TextField(
              controller: _search,
              decoration: const InputDecoration(
                labelText: 'Search chats',
                prefixIcon: Icon(Icons.search, size: 20, color: AeroColors.textTertiary),
              ),
              onChanged: (value) => _refresh(() => session.chats.query = value),
            ),
          ),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            child: Row(
              children: <Widget>[
                for (final entry in <List<String>>[
                  <String>['all', 'All'],
                  <String>['unread', 'Unread'],
                  <String>['groups', 'Groups'],
                  <String>['starred', 'Starred'],
                  <String>['archived', 'Archived'],
                ])
                  Padding(
                    padding: const EdgeInsets.only(right: 20),
                    child: InkWell(
                      onTap: () => _refresh(() => session.chats.filter = entry[0]),
                      child: Container(
                        padding: const EdgeInsets.only(top: 8, bottom: 8),
                        decoration: BoxDecoration(
                          border: Border(
                            bottom: BorderSide(
                              color: session.chats.filter == entry[0] ? AeroColors.accent : Colors.transparent,
                              width: 2,
                            ),
                          ),
                        ),
                        child: Text(
                          entry[1],
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: session.chats.filter == entry[0] ? FontWeight.w500 : FontWeight.w400,
                            color: session.chats.filter == entry[0] ? AeroColors.textPrimary : AeroColors.textTertiary,
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          if (session.chats.status.isNotEmpty && !(shown.isEmpty && session.chats.status == 'No chats yet.'))
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Text(
                session.chats.status,
                style: const TextStyle(fontSize: 13, color: AeroColors.textSecondary),
              ),
            ),
          Expanded(
            child: shown.isEmpty
                ? Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.chat_outlined, size: 48, color: AeroColors.textTertiary.withValues(alpha: 0.5)),
                        const SizedBox(height: 12),
                        const Text(
                          'No chats yet.',
                          style: TextStyle(color: AeroColors.textTertiary, fontSize: 15),
                        ),
                      ],
                    ),
                  )
                : ListView.separated(
                    itemCount: shown.length,
                    separatorBuilder: (_, __) => const Divider(indent: 16, endIndent: 16),
                    itemBuilder: (context, index) {
                      final chat = shown[index];
                      return ListTile(
                        leading: Container(
                          width: 48,
                          height: 48,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: AeroColors.surfaceRaised,
                            borderRadius: BorderRadius.circular(14),
                          ),
                          child: Text(
                            chat.title.isNotEmpty ? chat.title[0].toUpperCase() : '?',
                            style: const TextStyle(
                              fontWeight: FontWeight.w500,
                              fontSize: 17,
                              color: AeroColors.textSecondary,
                            ),
                          ),
                        ),
                        title: Text(
                          chat.title,
                          style: TextStyle(
                            fontWeight: chat.unread > 0 ? FontWeight.w600 : FontWeight.w500,
                            fontSize: 15,
                          ),
                        ),
                        subtitle: Text(
                          parseProfileCard(chat.preview) == null
                              ? chat.preview
                              : 'Profile card: ${parseProfileCard(chat.preview)!.name}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 13, color: AeroColors.textSecondary),
                        ),
                        trailing: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: <Widget>[
                            Text(
                              chatTime(chat.updated),
                              style: TextStyle(
                                fontSize: 12,
                                color: chat.unread > 0 ? AeroColors.sky500 : AeroColors.textTertiary,
                              ),
                            ),
                            if (chat.unread > 0)
                              Container(
                                margin: const EdgeInsets.only(top: 4),
                                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                                decoration: BoxDecoration(
                                  color: AeroColors.sky500,
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                child: Text(
                                  '${chat.unread}',
                                  style: const TextStyle(color: AeroColors.accentInk, fontSize: 11, fontWeight: FontWeight.w600),
                                ),
                              ),
                            if (chat.pinned)
                              const Padding(
                                padding: EdgeInsets.only(top: 2),
                                child: Text('Pinned', style: TextStyle(fontSize: 11, color: AeroColors.textTertiary)),
                              ),
                            if (chat.muted)
                              const Padding(
                                padding: EdgeInsets.only(top: 2),
                                child: Text('Muted', style: TextStyle(fontSize: 11, color: AeroColors.textTertiary)),
                              ),
                          ],
                        ),
                        onTap: () async {
                          session.openChat(chat.id);
                          await Navigator.of(context).push(
                            AeroPageRoute<void>(
                              builder: (_) => ChatThreadPage(session: session, chatId: chat.id),
                            ),
                          );
                          if (mounted) {
                            setState(() {});
                          }
                        },
                        onLongPress: () async {
                          await showModalBottomSheet<void>(
                            context: context,
                            builder: (ctx) => SafeArea(
                              child: ListView(
                                shrinkWrap: true,
                                children: <Widget>[
                                  ListTile(
                                    title: Text(chat.pinned ? 'Unpin chat' : 'Pin chat'),
                                    onTap: () {
                                      session.setChatFlag(chat.id, 'pinned', !chat.pinned);
                                      Navigator.pop(ctx);
                                    },
                                  ),
                                  ListTile(
                                    title: Text(chat.muted ? 'Unmute chat' : 'Mute chat'),
                                    onTap: () {
                                      session.setChatFlag(chat.id, 'muted', !chat.muted);
                                      Navigator.pop(ctx);
                                    },
                                  ),
                                  ListTile(
                                    title: Text(chat.archived ? 'Unarchive chat' : 'Archive chat'),
                                    onTap: () {
                                      session.setChatFlag(chat.id, 'archived', !chat.archived);
                                      Navigator.pop(ctx);
                                    },
                                  ),
                                  ListTile(
                                    title: const Text('Export chat'),
                                    onTap: () async {
                                      Navigator.pop(ctx);
                                      await saveChatExport(session, chat.id);
                                      if (mounted) {
                                        setState(() {});
                                      }
                                    },
                                  ),
                                  ListTile(
                                    title: const Text('Clear messages'),
                                    onTap: () {
                                      session.clearChat(chat.id);
                                      Navigator.pop(ctx);
                                    },
                                  ),
                                ],
                              ),
                            ),
                          );
                          if (mounted) {
                            setState(() {});
                          }
                        },
                      );
                    },
                  ),
          ),
        ],
      ),
      drawer: _AppDrawer(session: session),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _newChat,
        tooltip: 'New chat',
        icon: const Icon(Icons.add),
        label: const Text('New chat', style: TextStyle(fontWeight: FontWeight.w500)),
      ),
      bottomNavigationBar: _CabinNavigation(
        onSelected: (index) async {
          if (index == 1) {
            await Navigator.of(context).push(
              AeroPageRoute<void>(builder: (_) => BelowPage(session: session)),
            );
          } else if (index == 2) {
            await Navigator.of(context).push(
              AeroPageRoute<void>(builder: widget.cabinBuilder),
            );
          } else if (index == 3) {
            await Navigator.of(context).push(
              AeroPageRoute<void>(builder: (_) => _ToolsPage(session: session)),
            );
          }
          if (mounted) {
            _refresh(() {});
          }
        },
      ),
    );
  }
}

class _CabinNavigation extends StatelessWidget {
  const _CabinNavigation({required this.onSelected});

  final ValueChanged<int> onSelected;

  static const List<(String, IconData)> _items = <(String, IconData)>[
    ('Chats', Icons.chat_bubble),
    ('What\'s below', Icons.public),
    ('Cabin controls', Icons.airline_seat_recline_normal),
    ('Tools', Icons.grid_view_outlined),
  ];

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AeroColors.surfaceCard,
      child: SafeArea(
        top: false,
        child: SizedBox(
          height: 72,
          child: Row(
            children: [
              for (var index = 0; index < _items.length; index++)
                Expanded(
                  child: Semantics(
                    label: _items[index].$1,
                    button: true,
                    selected: index == 0,
                    excludeSemantics: true,
                    child: InkWell(
                      onTap: () => onSelected(index),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(
                            _items[index].$2,
                            size: 22,
                            color: index == 0 ? AeroColors.accent : AeroColors.textTertiary,
                          ),
                          const SizedBox(height: 4),
                          Text(
                            _items[index].$1,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: index == 0 ? FontWeight.w500 : FontWeight.w400,
                              color: index == 0 ? AeroColors.textPrimary : AeroColors.textTertiary,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _BelowSummary extends StatelessWidget {
  const _BelowSummary({required this.session, required this.onOpen});

  final CabinSession session;
  final Future<void> Function() onOpen;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: session.below,
      builder: (context, _) {
        final view = session.below.view(DateTime.now().toUtc());
        return Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
          child: Material(
            color: AeroColors.surfaceCard,
            borderRadius: BorderRadius.circular(16),
            child: InkWell(
              borderRadius: BorderRadius.circular(16),
              onTap: onOpen,
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Row(
                  children: [
                    const Icon(Icons.public, color: AeroColors.textSecondary),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            view.headline,
                            style: const TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.w500,
                              color: AeroColors.textPrimary,
                            ),
                          ),
                          if (view.regionLine.isNotEmpty)
                            Text(
                              view.regionLine,
                              style: const TextStyle(fontSize: 13, color: AeroColors.textSecondary),
                            ),
                        ],
                      ),
                    ),
                    const Icon(Icons.chevron_right, color: AeroColors.textTertiary),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _ToolsPage extends StatelessWidget {
  const _ToolsPage({required this.session});

  final CabinSession session;

  @override
  Widget build(BuildContext context) {
    final items = <(String, IconData, WidgetBuilder)>[
      ('Flight tracker', Icons.flight, (_) => FlightTrackerPage(session: session)),
      ('Weather', Icons.cloud_outlined, (_) => const WeatherPage()),
      ('Travel tools', Icons.schedule, (_) => const TravelToolsPage()),
      ('Packing checklist', Icons.checklist, (_) => const ChecklistPage()),
      ('Emergency info', Icons.emergency_outlined, (_) => const EmergencyPage()),
      ('Airport info', Icons.local_airport, (_) => const AirportInfoPage()),
      ('Unit converter', Icons.swap_horiz, (_) => const ConverterPage()),
      ('Seat comfort', Icons.airline_seat_recline_extra, (_) => const ComfortPage()),
      ('Meeting planner', Icons.groups_outlined, (_) => const MeetingPlannerPage()),
      ('Noise level', Icons.graphic_eq, (_) => const NoisePage()),
      ('Phrasebook', Icons.translate, (_) => const PhrasebookPage()),
      ('Jet lag calculator', Icons.bedtime_outlined, (_) => const JetLagPage()),
      ('Cabin pressure', Icons.speed, (_) => const CabinPressurePage()),
      ('Nearby relay', Icons.hub_outlined, (_) => RelayPage(session: session)),
      ('Settings', Icons.settings_outlined, (_) => SettingsPage(session: session)),
    ];
    return Scaffold(
      appBar: AppBar(title: const Text('Tools')),
      body: ListView.separated(
        padding: const EdgeInsets.symmetric(vertical: 8),
        itemCount: items.length,
        separatorBuilder: (_, __) => const Divider(indent: 56),
        itemBuilder: (context, index) {
          final item = items[index];
          return ListTile(
            leading: Icon(item.$2),
            title: Text(item.$1),
            trailing: const Icon(Icons.chevron_right, color: AeroColors.textTertiary),
            onTap: () => Navigator.of(context).push(AeroPageRoute<void>(builder: item.$3)),
          );
        },
      ),
    );
  }
}

class _NewChatDialog extends StatefulWidget {
  const _NewChatDialog();

  @override
  State<_NewChatDialog> createState() => _NewChatDialogState();
}

class _NewChatDialogState extends State<_NewChatDialog> {
  final TextEditingController _name = TextEditingController();
  String _kind = 'direct';

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final flight = _kind == 'flight';
    return AlertDialog(
      title: const Text('New chat'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: <Widget>[
              ChoiceChip(
                label: const Text('Direct'),
                selected: _kind == 'direct',
                onSelected: (_) => setState(() => _kind = 'direct'),
              ),
              ChoiceChip(
                label: const Text('Group'),
                selected: _kind == 'group',
                onSelected: (_) => setState(() => _kind = 'group'),
              ),
              ChoiceChip(
                label: const Text('Flight group chat'),
                selected: flight,
                onSelected: (_) => setState(() => _kind = 'flight'),
              ),
            ],
          ),
          const SizedBox(height: 12),
          if (flight)
            const Text(
              'A flight group chat is named after the flight number and flight date. Passengers join it with a shared room code or its QR code.',
              style: TextStyle(fontSize: 13, color: AeroColors.textSecondary, height: 1.4),
            )
          else
            TextField(
              controller: _name,
              decoration: const InputDecoration(labelText: 'Chat name'),
            ),
        ],
      ),
      actions: <Widget>[
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        FilledButton(
          onPressed: () => Navigator.pop(context, <String>[_name.text, _kind]),
          child: Text(flight ? 'Continue' : 'Create chat'),
        ),
      ],
    );
  }
}

class ChatThreadPage extends StatefulWidget {
  const ChatThreadPage({super.key, required this.session, required this.chatId});

  final CabinSession session;
  final String chatId;

  @override
  State<ChatThreadPage> createState() => _ChatThreadPageState();
}

class _ChatThreadPageState extends State<ChatThreadPage> {
  late final TextEditingController _composer;
  final TextEditingController _search = TextEditingController();
  bool _searching = false;
  bool _emojiOpen = false;
  String _messageQuery = '';

  CabinSession get session => widget.session;

  ChatThread? get chat => session.chats.byId(widget.chatId);

  Widget? _chatCardQr(ChatMessage message) {
    final outgoing = message.direction == 'outgoing';
    final QrInvite? invite;
    if (outgoing) {
      final included = personalInviteFromCard(message.text);
      invite = included != null && included.publicKey == session.relay.signingPublicKeyHex ? included : null;
    } else {
      invite = verifiedPersonalInvite(message.text, session.messageSenders[message.id]);
    }
    if (invite == null) {
      return null;
    }
    final selected = invite;
    return PersonalQrOnCard(
      invite: selected,
      owner: outgoing,
      size: 96,
      onStart: outgoing
          ? null
          : () async {
              await confirmAndJoinQr(context, session, selected);
              if (mounted) {
                setState(() {});
              }
            },
    );
  }

  @override
  void initState() {
    super.initState();
    _composer = TextEditingController(text: chat?.draft ?? '');
    session.relay.addListener(_relayChanged);
  }

  void _relayChanged() {
    if (mounted) {
      setState(() {});
    }
  }

  @override
  void dispose() {
    session.relay.removeListener(_relayChanged);
    session.saveChatDraft(widget.chatId, _composer.text);
    session.closeChat(widget.chatId);
    _composer.dispose();
    _search.dispose();
    super.dispose();
  }

  void _refresh(VoidCallback action) {
    setState(action);
  }

  bool _pickingAttachment = false;

  Future<void> _attachPickedFile(String chatId) async {
    if (_pickingAttachment) {
      return;
    }
    _pickingAttachment = true;
    try {
      final picked = await pickDeviceFile(maxBytes: 64 * 1024);
      if (!mounted) {
        return;
      }
      if (picked == null) {
        _refresh(() => session.chats.status = 'No attachment was chosen.');
        return;
      }
      _refresh(() => session.attachPickedFile(chatId, picked.name, picked.bytes));
    } on PickedFileTooLarge {
      if (mounted) {
        _refresh(() => session.chats.status = 'Attachment file was rejected. Choose a text file up to 64 KB.');
      }
    } on PlatformException catch (error) {
      if (mounted) {
        _refresh(() => session.chats.status = error.message ?? 'The selected file could not be read.');
      }
    } on MissingPluginException {
      if (mounted) {
        _refresh(() => session.chats.status = 'File picker is not available on this device.');
      }
    } on FormatException {
      if (mounted) {
        _refresh(() => session.chats.status = 'The selected file could not be read.');
      }
    } finally {
      _pickingAttachment = false;
    }
  }

  Future<void> _messageActions(ChatMessage message) async {
    await showModalBottomSheet<void>(
      context: context,
      builder: (context) {
        return SafeArea(
          child: ListView(
            shrinkWrap: true,
            children: <Widget>[
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                child: Wrap(
                  spacing: 4,
                  runSpacing: 4,
                  children: <Widget>[
                    for (final reaction in emojiReactions)
                      Semantics(
                        button: true,
                        label: 'React $reaction',
                        child: InkWell(
                          borderRadius: BorderRadius.circular(20),
                          onTap: () {
                            session.reactToMessage(widget.chatId, message.id, reaction);
                            Navigator.pop(context);
                          },
                          child: Container(
                            padding: const EdgeInsets.all(6),
                            decoration: BoxDecoration(
                              color: message.reaction == reaction ? AeroColors.sky200 : Colors.transparent,
                              borderRadius: BorderRadius.circular(20),
                            ),
                            child: Text(reaction, style: const TextStyle(fontSize: 24)),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              ListTile(
                title: const Text('Reply'),
                onTap: () {
                  session.beginReply(widget.chatId, message.id);
                  Navigator.pop(context);
                },
              ),
              ListTile(
                title: const Text('Copy'),
                onTap: () async {
                  await Clipboard.setData(ClipboardData(text: message.text));
                  session.chats.status = 'Message copied.';
                  if (context.mounted) {
                    Navigator.pop(context);
                  }
                },
              ),
              ListTile(
                title: Text(message.starred ? 'Unstar' : 'Star'),
                onTap: () {
                  session.toggleMessageFlag(widget.chatId, message.id, 'starred');
                  Navigator.pop(context);
                },
              ),
              ListTile(
                title: Text(message.pinned ? 'Unpin message' : 'Pin message'),
                onTap: () {
                  session.toggleMessageFlag(widget.chatId, message.id, 'pinned');
                  Navigator.pop(context);
                },
              ),
              ListTile(
                title: const Text('Edit'),
                onTap: () {
                  Navigator.pop(context);
                  _edit(message);
                },
              ),
              ListTile(
                title: const Text('Forward'),
                onTap: () {
                  Navigator.pop(context);
                  _forward(message);
                },
              ),
              ListTile(
                title: const Text('Delete'),
                onTap: () {
                  session.deleteChatMessage(widget.chatId, message.id);
                  Navigator.pop(context);
                },
              ),
              ListTile(
                title: const Text('Report message'),
                onTap: () async {
                  Navigator.pop(context);
                  final sender = session.messageSenders[message.id];
                  await showReportDialog(
                    this.context,
                    session,
                    widget.chatId,
                    ChatMessageForReport(
                      id: message.id,
                      text: message.text,
                      canBlock: message.direction == 'incoming' && sender != null,
                    ),
                  );
                  if (mounted) {
                    setState(() {});
                  }
                },
              ),
              if (message.direction == 'incoming' && session.messageSenders[message.id] != null) ...[
                ListTile(
                  title: Text(session.isSenderMuted(message) ? 'Unmute sender' : 'Mute sender'),
                  onTap: () {
                    final sender = session.messageSenders[message.id]!;
                    session.setSenderMuted(sender.senderId, sender.senderName, !session.isSenderMuted(message));
                    Navigator.pop(context);
                  },
                ),
                ListTile(
                  title: const Text('Block sender', style: TextStyle(color: AeroColors.error)),
                  onTap: () async {
                    Navigator.pop(context);
                    final sender = session.messageSenders[message.id]!;
                    final confirmed = await showDialog<bool>(
                      context: this.context,
                      builder: (context) => AlertDialog(
                        title: Text('Block ${sender.senderName.isEmpty ? 'this sender' : sender.senderName}?'),
                        content: const Text('Messages from this sender are hidden on this device, and this device stops forwarding them.'),
                        actions: [
                          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
                          TextButton(onPressed: () => Navigator.pop(context, true), child: const Text('Block sender')),
                        ],
                      ),
                    );
                    if (confirmed == true && mounted) {
                      setState(() => session.blockSender(sender.senderId, sender.senderName));
                    }
                  },
                ),
              ],
              ListTile(
                title: const Text('Message info'),
                onTap: () {
                  Navigator.pop(context);
                  showDialog<void>(
                    context: this.context,
                    builder: (context) => AlertDialog(
                      title: const Text('Message info'),
                      content: Text(
                        'Status: ${chatStatusLabel(message.status)}\nTime: ${chatDay(message.time)} ${chatTime(message.time)}\nThis status stays on this device. It is not a delivery receipt.',
                      ),
                      actions: <Widget>[
                        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Close')),
                      ],
                    ),
                  );
                },
              ),
              for (final reaction in wordReactions)
                ListTile(
                  title: Text('React $reaction'),
                  onTap: () {
                    session.reactToMessage(widget.chatId, message.id, reaction);
                    Navigator.pop(context);
                  },
                ),
            ],
          ),
        );
      },
    );
    if (mounted) {
      setState(() {});
    }
  }

  Future<void> _edit(ChatMessage message) async {
    final controller = TextEditingController(text: message.text);
    final saved = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Edit message'),
        content: TextField(
          controller: controller,
          decoration: const InputDecoration(labelText: 'Edited message'),
        ),
        actions: <Widget>[
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Save edit')),
        ],
      ),
    );
    if (saved == true) {
      _refresh(() => session.editChatMessage(widget.chatId, message.id, controller.text));
    }
    controller.dispose();
  }

  Future<void> _forward(ChatMessage message) async {
    final targets = session.chats.chats.where((chat) => chat.id != widget.chatId).toList();
    if (targets.isEmpty) {
      _refresh(() => session.chats.status = 'Create another chat before forwarding.');
      return;
    }
    final target = await showDialog<String>(
      context: context,
      builder: (context) => SimpleDialog(
        title: const Text('Forward to'),
        children: <Widget>[
          for (final chat in targets)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(context, chat.id),
              child: Text(chat.title),
            ),
        ],
      ),
    );
    if (target != null) {
      _refresh(() => session.forwardChatMessage(widget.chatId, message.id, target));
    }
  }

  @override
  Widget build(BuildContext context) {
    final current = chat;
    if (current == null) {
      return Scaffold(
        appBar: AppBar(
          title: const Text('Chat'),
          flexibleSpace: Container(decoration: const BoxDecoration(gradient: AeroColors.appBarGradient)),
        ),
        body: const Center(child: Text('Chat was not found.')),
      );
    }
    final visibleMessages = session.blockedChats.contains(current.id)
        ? <ChatMessage>[]
        : current.messages.where((message) => !session.isMessageHidden(message)).toList();
    final messages = _messageQuery.trim().isEmpty
        ? visibleMessages
        : session
            .searchMessages(current.id, _messageQuery)
            .where((message) => visibleMessages.contains(message))
            .toList();
    final blockedConversation = session.blockedChats.contains(current.id);
    ChatMessage? reply;
    if (session.chats.replyChatId == current.id && session.chats.replyMessageId != null) {
      reply = session.chats.messageById(current, session.chats.replyMessageId!);
    }
    return Scaffold(
      backgroundColor: AeroColors.threadBackground,
      appBar: AppBar(
        title: Text(current.title),
        flexibleSpace: Container(decoration: const BoxDecoration(gradient: AeroColors.appBarGradient)),
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(48),
          child: Row(
            children: <Widget>[
              TextButton(
                onPressed: () => _refresh(() => session.retryRetainedMessages(current.id)),
                child: const Text('Retry retained'),
              ),
              TextButton(
                onPressed: () => setState(() => _searching = !_searching),
                child: const Text('Search'),
              ),
              TextButton(
                onPressed: () async {
                  await Navigator.of(context).push(
                    AeroPageRoute<void>(
                      builder: (_) => ChatInfoPage(session: session, chatId: current.id),
                    ),
                  );
                  if (mounted) {
                    setState(() {});
                  }
                },
                child: const Text('Info'),
              ),
            ],
          ),
        ),
      ),
      body: Column(
        children: <Widget>[
          if (_searching)
            Padding(
              padding: const EdgeInsets.all(8),
              child: TextField(
                controller: _search,
                decoration: const InputDecoration(
                  labelText: 'Search messages',
                  prefixIcon: Icon(Icons.search, size: 20),
                ),
                onChanged: (value) => setState(() => _messageQuery = value),
              ),
            ),
          if (session.chats.status.isNotEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              child: Text(
                session.chats.status,
                style: const TextStyle(fontSize: 13, color: AeroColors.textSecondary),
              ),
            ),
          if (blockedConversation)
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              child: Text(
                'This conversation is blocked. Its messages are hidden and sending is off. Unblock it in Chat info or Safety and reports.',
                style: TextStyle(fontSize: 13, color: AeroColors.textSecondary),
              ),
            ),
          if (!blockedConversation && visibleMessages.any((message) => message.pinned && !message.deleted))
            Container(
              width: double.infinity,
              margin: const EdgeInsets.symmetric(horizontal: 12),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: AeroColors.sky50,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: AeroColors.sky200, width: 0.5),
              ),
              child: Text(
                'Pinned: ${visibleMessages.lastWhere((message) => message.pinned && !message.deleted).text}',
                style: const TextStyle(fontSize: 13, color: AeroColors.textPrimary),
              ),
            ),
          Expanded(
            child: messages.isEmpty
                ? Center(
                    child: Text(
                      blockedConversation ? 'Messages are hidden while this conversation is blocked.' : 'No messages yet.',
                      style: const TextStyle(color: AeroColors.textTertiary),
                    ),
                  )
                : ListView.builder(
                    padding: const EdgeInsets.all(12),
                    itemCount: messages.length,
                    itemBuilder: (context, index) {
                      final message = messages[index];
                      final showDay = index == 0 || chatDay(messages[index - 1].time) != chatDay(message.time);
                      final outgoing = message.direction == 'outgoing';
                      return Column(
                        crossAxisAlignment: outgoing ? CrossAxisAlignment.end : CrossAxisAlignment.start,
                        children: <Widget>[
                          if (showDay)
                            Center(
                              child: Container(
                                margin: const EdgeInsets.symmetric(vertical: 10),
                                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                                decoration: BoxDecoration(
                                  color: AeroColors.navy800.withValues(alpha: 0.08),
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                child: Text(
                                  chatDay(message.time),
                                  style: const TextStyle(fontSize: 12, color: AeroColors.textSecondary),
                                ),
                              ),
                            ),
                          Align(
                            alignment: outgoing ? Alignment.centerRight : Alignment.centerLeft,
                            child: GestureDetector(
                              onLongPress: message.deleted ? null : () => _messageActions(message),
                              child: Container(
                                margin: const EdgeInsets.symmetric(vertical: 3),
                                padding: const EdgeInsets.fromLTRB(12, 8, 12, 6),
                                constraints: const BoxConstraints(maxWidth: 320),
                                decoration: BoxDecoration(
                                  color: outgoing ? AeroColors.outgoingBubble : AeroColors.incomingBubble,
                                  borderRadius: BorderRadius.only(
                                    topLeft: const Radius.circular(12),
                                    topRight: const Radius.circular(12),
                                    bottomLeft: Radius.circular(outgoing ? 12 : 4),
                                    bottomRight: Radius.circular(outgoing ? 4 : 12),
                                  ),
                                ),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: <Widget>[
                                    if (message.forwardedFrom != null)
                                      Text(
                                        'Forwarded from ${message.forwardedFrom}',
                                        style: const TextStyle(fontSize: 11, color: AeroColors.textTertiary, fontStyle: FontStyle.italic),
                                      ),
                                    if (message.replyPreview != null)
                                      Container(
                                        margin: const EdgeInsets.only(bottom: 4),
                                        padding: const EdgeInsets.all(6),
                                        decoration: BoxDecoration(
                                          color: AeroColors.sky50,
                                          borderRadius: BorderRadius.circular(6),
                                          border: Border(left: BorderSide(color: AeroColors.sky500, width: 2)),
                                        ),
                                        child: Text(
                                          'Reply: ${message.replyPreview}',
                                          style: const TextStyle(fontSize: 12, color: AeroColors.textSecondary),
                                        ),
                                      ),
                                    if (message.attachmentName != null)
                                      Text(
                                        'Attachment: ${message.attachmentName}',
                                        style: const TextStyle(fontSize: 12, color: AeroColors.sky500),
                                      ),
                                    if (!message.deleted && parseProfileCard(message.text) != null)
                                      UserCard(
                                        profile: parseProfileCard(message.text)!,
                                        caption: message.direction == 'outgoing' ? 'Your shared card' : 'Shared profile card',
                                        compact: true,
                                        photo: message.direction == 'outgoing' ? session.profilePhoto : null,
                                        qr: _chatCardQr(message),
                                      )
                                    else
                                    Text(
                                      message.deleted ? 'This message was deleted' : message.text,
                                      style: TextStyle(
                                        fontSize: 15,
                                        color: message.deleted ? AeroColors.textTertiary : AeroColors.textPrimary,
                                        fontStyle: message.deleted ? FontStyle.italic : FontStyle.normal,
                                      ),
                                    ),
                                    if (message.edited && !message.deleted)
                                      const Text('Edited', style: TextStyle(fontSize: 11, color: AeroColors.textTertiary)),
                                    if (message.starred)
                                      const Text('Starred', style: TextStyle(fontSize: 11, color: AeroColors.warning)),
                                    if (message.reaction != null)
                                      Container(
                                        margin: const EdgeInsets.only(top: 2),
                                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                        decoration: BoxDecoration(
                                          color: AeroColors.surfaceDim,
                                          borderRadius: BorderRadius.circular(10),
                                        ),
                                        child: Text(
                                          message.reaction!,
                                          style: const TextStyle(fontSize: 12, color: AeroColors.textSecondary),
                                        ),
                                      ),
                                    const SizedBox(height: 2),
                                    Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Text(
                                          chatTime(message.time),
                                          style: const TextStyle(fontSize: 11, color: AeroColors.textTertiary),
                                        ),
                                        const SizedBox(width: 6),
                                        StatusChip(message.status),
                                      ],
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ],
                      );
                    },
                  ),
          ),
          if (reply != null)
            Container(
              width: double.infinity,
              color: AeroColors.surfaceCard,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              child: Row(
                children: <Widget>[
                  Container(width: 3, height: 24, color: AeroColors.sky500),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Replying to: ${reply.text}',
                      style: const TextStyle(fontSize: 13, color: AeroColors.textSecondary),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  TextButton(onPressed: () => _refresh(session.cancelReply), child: const Text('Cancel reply')),
                ],
              ),
            ),
          Container(
            decoration: const BoxDecoration(
              color: AeroColors.surfaceCard,
              border: Border(top: BorderSide(color: AeroColors.border, width: 0.5)),
            ),
            padding: const EdgeInsets.fromLTRB(8, 6, 8, 10),
            child: Column(
              children: <Widget>[
                Wrap(
                  children: <Widget>[
                    TextButton(
                      onPressed: () => _attachPickedFile(current.id),
                      child: const Text('Attach file'),
                    ),
                    TextButton(
                      onPressed: () => _refresh(() => session.attachWaitingFile(current.id)),
                      child: const Text('Attach waiting file'),
                    ),
                    TextButton(
                      onPressed: () => _refresh(() => session.sharePositionToChat(current.id, session.exportOrigin, session.exportDestination)),
                      child: const Text('Share position'),
                    ),
                  ],
                ),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: <Widget>[
                    IconButton(
                      tooltip: _emojiOpen ? 'Hide emoji' : 'Emoji',
                      onPressed: blockedConversation
                          ? null
                          : () {
                              if (!_emojiOpen) {
                                FocusScope.of(context).unfocus();
                              }
                              setState(() => _emojiOpen = !_emojiOpen);
                            },
                      icon: Icon(
                        _emojiOpen ? Icons.keyboard_outlined : Icons.emoji_emotions_outlined,
                        color: AeroColors.textSecondary,
                      ),
                    ),
                    Expanded(
                      child: TextField(
                        controller: _composer,
                        enabled: !blockedConversation,
                        onTap: () {
                          if (_emojiOpen) {
                            setState(() => _emojiOpen = false);
                          }
                        },
                        minLines: 1,
                        maxLines: 8,
                        keyboardType: TextInputType.multiline,
                        textInputAction: TextInputAction.newline,
                        decoration: InputDecoration(
                          hintText: blockedConversation ? 'Conversation blocked' : 'Message',
                          contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                        ),
                        onChanged: (value) => session.saveChatDraft(current.id, value),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Padding(
                      padding: const EdgeInsets.only(bottom: 2),
                      child: IconButton.filled(
                        tooltip: 'Send message',
                        onPressed: blockedConversation
                            ? null
                            : () {
                                _refresh(() => session.sendChatMessage(current.id, _composer.text));
                                if (session.chats.status != 'Message is empty.') {
                                  _composer.clear();
                                }
                              },
                        style: IconButton.styleFrom(
                          backgroundColor: AeroColors.accent,
                          foregroundColor: AeroColors.accentInk,
                          disabledBackgroundColor: AeroColors.surfaceCard,
                          minimumSize: const Size(48, 48),
                          shape: const CircleBorder(),
                        ),
                        icon: const Icon(Icons.send_rounded, size: 20, semanticLabel: 'Send message'),
                      ),
                    ),
                  ],
                ),
                if (_emojiOpen && !blockedConversation)
                  EmojiPicker(
                    onSelected: (emoji) {
                      insertEmoji(_composer, emoji);
                      session.saveChatDraft(current.id, _composer.text);
                      setState(() {});
                    },
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class ChatInfoPage extends StatefulWidget {
  const ChatInfoPage({super.key, required this.session, required this.chatId});

  final CabinSession session;
  final String chatId;

  @override
  State<ChatInfoPage> createState() => _ChatInfoPageState();
}

class _ChatInfoPageState extends State<ChatInfoPage> {
  late final TextEditingController _name;
  final TextEditingController _member = TextEditingController();

  CabinSession get session => widget.session;

  @override
  void initState() {
    super.initState();
    _name = TextEditingController(text: session.chats.byId(widget.chatId)?.title ?? '');
  }

  @override
  void dispose() {
    _name.dispose();
    _member.dispose();
    super.dispose();
  }

  void _refresh(VoidCallback action) {
    setState(action);
  }

  Future<bool> _confirm(String title, String action) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        actions: <Widget>[
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            style: FilledButton.styleFrom(backgroundColor: AeroColors.error),
            child: Text(action),
          ),
        ],
      ),
    );
    return ok == true;
  }

  @override
  Widget build(BuildContext context) {
    final chat = session.chats.byId(widget.chatId);
    if (chat == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Chat info')),
        body: const Center(child: Text('Chat was not found.')),
      );
    }
    final starred = chat.messages.where((message) => message.starred && !message.deleted).toList();
    return Scaffold(
      appBar: AppBar(title: const Text('Chat info')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: <Widget>[
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(
                      color: AeroColors.sky100,
                      borderRadius: BorderRadius.circular(4),
                    ),
                    child: Text(
                      chat.kind == 'group' ? 'Group chat' : 'Direct chat',
                      style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w500, color: AeroColors.textPrimary),
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _name,
                    decoration: const InputDecoration(labelText: 'Chat name'),
                  ),
                  const SizedBox(height: 8),
                  OutlinedButton(
                    onPressed: () => _refresh(() => session.renameChat(chat.id, _name.text)),
                    child: const Text('Rename chat'),
                  ),
                ],
              ),
            ),
          ),
          const SectionHeader('Conversation options'),
          Card(
            child: Column(
              children: [
                SwitchListTile(
                  title: const Text('Pin chat'),
                  value: chat.pinned,
                  onChanged: (value) => _refresh(() => session.setChatFlag(chat.id, 'pinned', value)),
                ),
                const Divider(),
                SwitchListTile(
                  title: const Text('Mute chat'),
                  value: chat.muted,
                  onChanged: (value) => _refresh(() => session.setChatFlag(chat.id, 'muted', value)),
                ),
                const Divider(),
                SwitchListTile(
                  title: const Text('Block conversation'),
                  subtitle: const Text('Hides its messages and stops sending in it.'),
                  value: session.blockedChats.contains(chat.id),
                  onChanged: (value) => _refresh(() => session.setChatBlocked(chat.id, value)),
                ),
                const Divider(),
                SwitchListTile(
                  title: const Text('Archive chat'),
                  value: chat.archived,
                  onChanged: (value) => _refresh(() => session.setChatFlag(chat.id, 'archived', value)),
                ),
                const Divider(),
                SwitchListTile(
                  title: const Text('Auto-delete after 1 day'),
                  value: chat.autoDeleteDays == 1,
                  onChanged: (value) => _refresh(() => session.setAutoDelete(chat.id, value ? 1 : 0)),
                ),
              ],
            ),
          ),
          if (chat.kind == 'group') ...<Widget>[
            const SectionHeader('Members'),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    for (final member in chat.members)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 6),
                        child: Row(
                          children: [
                            CircleAvatar(
                              radius: 14,
                              backgroundColor: AeroColors.sky100,
                              child: Text(
                                member.isNotEmpty ? member[0].toUpperCase() : '?',
                                style: const TextStyle(fontSize: 12, color: AeroColors.textPrimary),
                              ),
                            ),
                            const SizedBox(width: 10),
                            Text(member),
                          ],
                        ),
                      ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: _member,
                      decoration: const InputDecoration(labelText: 'Member name'),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      children: [
                        OutlinedButton(
                          onPressed: () => _refresh(() => session.addGroupMember(chat.id, _member.text)),
                          child: const Text('Add member'),
                        ),
                        OutlinedButton(
                          onPressed: () => _refresh(() => session.removeGroupMember(chat.id, _member.text)),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: AeroColors.error,
                            side: BorderSide(color: AeroColors.error.withValues(alpha: 0.5)),
                          ),
                          child: const Text('Remove member'),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ],
          if (starred.isNotEmpty) ...[
            const SectionHeader('Starred messages'),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    for (final message in starred)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 4),
                        child: Text(message.text),
                      ),
                  ],
                ),
              ),
            ),
          ],
          const SectionHeader('Actions'),
          Card(
            child: Column(
              children: [
                ListTile(
                  title: const Text('Export chat'),
                  subtitle: const Text('Save a copy outside the app, where it stays if AeroVerse is uninstalled.'),
                  trailing: const Icon(Icons.chevron_right, color: AeroColors.textTertiary),
                  onTap: () async {
                    await saveChatExport(session, chat.id);
                    if (context.mounted) {
                      _refresh(() {});
                    }
                  },
                ),
                const Divider(),
                ListTile(
                  title: const Text('Clear chat'),
                  onTap: () async {
                    if (await _confirm('Clear this chat?', 'Clear chat')) {
                      _refresh(() => session.clearChat(chat.id));
                    }
                  },
                ),
                const Divider(),
                ListTile(
                  title: const Text('Delete chat', style: TextStyle(color: AeroColors.error)),
                  onTap: () async {
                    if (await _confirm('Delete this chat?', 'Delete chat')) {
                      session.deleteChat(chat.id);
                      if (context.mounted) {
                        Navigator.of(context).popUntil((route) => route.isFirst);
                      }
                    }
                  },
                ),
              ],
            ),
          ),
          if (session.chats.status.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Text(
                session.chats.status,
                style: const TextStyle(fontSize: 13, color: AeroColors.textSecondary),
              ),
            ),
        ],
      ),
    );
  }
}

class _AppDrawer extends StatelessWidget {
  const _AppDrawer({required this.session});

  final CabinSession session;

  @override
  Widget build(BuildContext context) {
    final chatCount = session.chats.chats.length;
    final messageCount = session.chats.chats.fold<int>(0, (sum, chat) => sum + chat.messages.length);
    final draftCount = session.drafts.length;
    return Drawer(
      child: ListView(
        padding: EdgeInsets.zero,
        children: <Widget>[
          DrawerHeader(
            decoration: const BoxDecoration(color: AeroColors.navy800),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                const Text(
                  'AeroVerse',
                  style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700, color: AeroColors.textOnDark),
                ),
                const SizedBox(height: 4),
                Text(
                  'Cabin companion - v0.1.2',
                  style: TextStyle(fontSize: 13, color: AeroColors.textOnDark.withValues(alpha: 0.7)),
                ),
                const SizedBox(height: 8),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: AeroColors.sky500.withValues(alpha: 0.2),
                    borderRadius: BorderRadius.circular(4),
                  ),
                  child: Text(
                    session.regionLabel(),
                    style: const TextStyle(fontSize: 12, color: AeroColors.sky300, fontWeight: FontWeight.w500),
                  ),
                ),
              ],
            ),
          ),
          ListTile(
            leading: const Icon(Icons.chat_outlined, size: 20),
            title: Text('$chatCount chats, $messageCount messages'),
            subtitle: Text('$draftCount retained drafts'),
          ),
          ListTile(
            leading: const Icon(Icons.flight_outlined, size: 20),
            title: Text('Transport: ${session.transportLabel()}'),
            subtitle: Text(session.policy.crewPermission ? 'Crew permission granted' : 'Crew permission not granted'),
          ),
          if (session.installedPackId.isNotEmpty)
            ListTile(
              leading: const Icon(Icons.inventory_2_outlined, size: 20),
              title: Text('Pack: ${session.installedPackId}'),
              subtitle: Text('Version ${session.installedPackVersion}'),
            ),
          const Divider(),
          ListTile(
            leading: const Icon(Icons.flight, size: 20),
            title: const Text('Flight tracker'),
            subtitle: const Text('Live ADS-B data from OpenSky'),
            onTap: () {
              Navigator.pop(context);
              Navigator.of(context).push(
                PageRouteBuilder<void>(
                  pageBuilder: (context, animation, secondaryAnimation) =>
                      FlightTrackerPage(session: session),
                  transitionsBuilder: (context, animation, secondaryAnimation, child) {
                    return SlideTransition(
                      position: Tween<Offset>(
                        begin: const Offset(0, 1),
                        end: Offset.zero,
                      ).animate(CurvedAnimation(parent: animation, curve: Curves.easeOutCubic)),
                      child: child,
                    );
                  },
                  transitionDuration: const Duration(milliseconds: 350),
                ),
              );
            },
          ),
          ListTile(
            leading: const Icon(Icons.settings_outlined, size: 20),
            title: const Text('Settings'),
            subtitle: const Text('Profile, notifications, region, communication, relay, and safety'),
            onTap: () {
              Navigator.pop(context);
              Navigator.of(context).push(
                AeroPageRoute<void>(builder: (_) => SettingsPage(session: session)),
              );
            },
          ),
        ],
      ),
    );
  }
}
