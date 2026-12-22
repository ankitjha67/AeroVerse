import 'package:flutter/material.dart';

import 'cabin_session.dart';
import 'notifications.dart';
import 'profile_page.dart';
import 'radio_policy.dart';
import 'relay_page.dart';
import 'safety_page.dart';
import 'theme.dart';

String carrierPermissionLabel(Transport transport) {
  switch (transport) {
    case Transport.wifiLocal:
      return 'Carrier permits Wi-Fi local send';
    case Transport.infrared:
      return 'Carrier permits infrared local send';
    case Transport.wifiAware:
      return 'Carrier permits Wi-Fi Aware send';
    case Transport.nearbyConnections:
      return 'Carrier permits Nearby Connections send';
    case Transport.bleGatt:
    case Transport.none:
      return 'Carrier permits Bluetooth local send';
  }
}

String deviceRadioLabel(Transport transport) {
  switch (transport) {
    case Transport.wifiLocal:
      return 'Wi-Fi is already enabled on this device';
    case Transport.infrared:
      return 'Infrared is already available on this device';
    case Transport.wifiAware:
      return 'Wi-Fi Aware is already enabled on this device';
    case Transport.nearbyConnections:
      return 'Nearby Connections is already available on this device';
    case Transport.bleGatt:
    case Transport.none:
      return 'Bluetooth is already enabled on this device';
  }
}

String transportChoiceLabel(Transport transport) {
  switch (transport) {
    case Transport.bleGatt:
      return 'Bluetooth';
    case Transport.wifiLocal:
      return 'Wi-Fi local';
    case Transport.infrared:
      return 'infrared';
    case Transport.wifiAware:
      return 'Wi-Fi Aware';
    case Transport.nearbyConnections:
      return 'Nearby Connections';
    case Transport.none:
      return 'none';
  }
}

class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key, required this.session});

  final CabinSession session;

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  late final TextEditingController _age;
  String _notice = '';
  bool _checkingPermission = false;
  bool? _permissionAllowed;

  CabinSession get session => widget.session;

  @override
  void initState() {
    super.initState();
    _age = TextEditingController(text: session.ageYears?.toString() ?? '');
    session.relay.addListener(_changed);
    _readPermission();
  }

  Future<void> _readPermission() async {
    final allowed = await session.messageNotifications.hasPermission();
    if (mounted) {
      setState(() => _permissionAllowed = allowed);
    }
  }

  Future<void> _allowNotifications() async {
    if (_checkingPermission) {
      return;
    }
    _checkingPermission = true;
    final granted = await session.messageNotifications.requestPermission();
    _checkingPermission = false;
    if (!granted && !await session.messageNotifications.hasPermission()) {
      await session.messageNotifications.openSystemSettings();
    }
    await _readPermission();
    if (mounted) {
      setState(() {
        _notice = _permissionAllowed == true
            ? ''
            : 'Android notifications are still off for AeroVerse. New messages play the selected sound while AeroVerse is open.';
      });
    }
  }

  void _changed() {
    if (mounted) {
      setState(() {});
    }
  }

  @override
  void dispose() {
    session.relay.removeListener(_changed);
    _age.dispose();
    super.dispose();
  }

  void _refresh(VoidCallback action) {
    setState(action);
  }

  Future<void> _open(Widget page) async {
    await Navigator.of(context).push(AeroPageRoute<void>(builder: (_) => page));
    if (mounted) {
      setState(() {});
    }
  }

  Future<void> _setNotifications(bool value) async {
    setState(() {
      session.notifications.notificationsEnabled = value;
      _notice = '';
    });
    session.saveNotificationSettings();
    if (!value || _checkingPermission) {
      return;
    }
    _checkingPermission = true;
    final granted = await session.messageNotifications.hasPermission() ||
        await session.messageNotifications.requestPermission();
    _checkingPermission = false;
    if (!mounted) {
      return;
    }
    setState(() {
      if (!granted) {
        _notice = 'Android notification permission is not allowed. New messages still play the selected sound while AeroVerse is open.';
      }
    });
  }

  Future<void> _chooseSound(String sound) async {
    setState(() {
      session.notifications.sound = sound;
      _notice = '';
    });
    session.saveNotificationSettings();
    await session.messageNotifications.playSound(sound);
  }

  Widget _link({
    required IconData icon,
    required String title,
    required String subtitle,
    required VoidCallback onTap,
  }) {
    return ListTile(
      leading: Icon(icon, color: AeroColors.textSecondary),
      title: Text(title),
      subtitle: Text(subtitle),
      trailing: const Icon(Icons.chevron_right, color: AeroColors.textTertiary),
      onTap: onTap,
    );
  }

  @override
  Widget build(BuildContext context) {
    final policy = session.policy;
    final notifications = session.notifications;
    final profile = session.profile;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Settings'),
        flexibleSpace: Container(decoration: const BoxDecoration(gradient: AeroColors.appBarGradient)),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
        children: <Widget>[
          const SectionHeader('Profile'),
          Card(
            child: _link(
              icon: Icons.badge_outlined,
              title: 'Profile and user cards',
              subtitle: profile.name.isEmpty
                  ? 'Set up your name, bio, seat number, and photo'
                  : profile.seat.isEmpty
                      ? profile.name
                      : '${profile.name}, seat ${profile.seat}',
              onTap: () => _open(ProfilePage(session: session)),
            ),
          ),
          const SectionHeader('Notifications'),
          Card(
            child: Column(
              children: <Widget>[
                SwitchListTile(
                  title: const Text('Message notifications'),
                  subtitle: const Text('Show a notification when a new message arrives.'),
                  value: notifications.notificationsEnabled,
                  onChanged: _setNotifications,
                ),
                const Divider(),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: Text(
                      'Notification sound: ${notifications.soundLabel}',
                      style: const TextStyle(fontWeight: FontWeight.w500),
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                  child: Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: <Widget>[
                      for (final entry in notificationSounds.entries)
                        ChoiceChip(
                          label: Text(entry.value),
                          selected: notifications.sound == entry.key,
                          onSelected: (_) => _chooseSound(entry.key),
                        ),
                    ],
                  ),
                ),
                const Padding(
                  padding: EdgeInsets.fromLTRB(16, 0, 16, 8),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: Text(
                      'Choosing a sound plays it. Muted chats and muted senders stay silent.',
                      style: TextStyle(fontSize: 12, color: AeroColors.textTertiary),
                    ),
                  ),
                ),
                const Divider(),
                SwitchListTile(
                  title: const Text('Show message text in notifications'),
                  subtitle: const Text('When off, the notification shows who sent the message without its text.'),
                  value: notifications.showPreview,
                  onChanged: (value) => _refresh(() {
                    notifications.showPreview = value;
                    session.saveNotificationSettings();
                  }),
                ),
                if (notifications.notificationsEnabled && _permissionAllowed == false) ...[
                  const Divider(),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        const Text(
                          'Android notifications are off for AeroVerse',
                          style: TextStyle(fontWeight: FontWeight.w500),
                        ),
                        const SizedBox(height: 4),
                        const Text(
                          'Allow them to see new message notifications. Until then, new messages play the selected sound while AeroVerse is open.',
                          style: TextStyle(fontSize: 13, color: AeroColors.textSecondary),
                        ),
                        const SizedBox(height: 8),
                        OutlinedButton(
                          onPressed: _allowNotifications,
                          child: const Text('Allow notifications'),
                        ),
                      ],
                    ),
                  ),
                ],
                if (_notice.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                    child: Text(_notice, style: const TextStyle(fontSize: 13, color: AeroColors.textSecondary)),
                  ),
              ],
            ),
          ),
          const SectionHeader('Region'),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(session.regionLabel(), style: const TextStyle(fontWeight: FontWeight.w500)),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: <Widget>[
                      for (final entry in <(Region, String)>[
                        (Region.india, 'Use India'),
                        (Region.unitedStates, 'Use United States'),
                        (Region.europeanUnion, 'Use European Union'),
                        (Region.other, 'Use other region'),
                      ])
                        ChoiceChip(
                          label: Text(entry.$2),
                          selected: policy.region == entry.$1,
                          onSelected: (_) => _refresh(() => session.selectRegion(entry.$1)),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          const SectionHeader('Communication'),
          Card(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                  child: Text(
                    'Selected transport: ${transportChoiceLabel(session.selectedTransport)}',
                    style: const TextStyle(fontWeight: FontWeight.w500),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
                  child: Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: <Widget>[
                      for (final entry in <(Transport, String)>[
                        (Transport.bleGatt, 'Use Bluetooth'),
                        (Transport.wifiLocal, 'Use Wi-Fi local'),
                        (Transport.infrared, 'Use infrared'),
                        (Transport.wifiAware, 'Use Wi-Fi Aware'),
                        (Transport.nearbyConnections, 'Use Nearby Connections'),
                      ])
                        ChoiceChip(
                          label: Text(entry.$2),
                          selected: session.selectedTransport == entry.$1,
                          onSelected: (_) => _refresh(() => session.selectedTransport = entry.$1),
                        ),
                    ],
                  ),
                ),
                const Divider(),
                const Padding(
                  padding: EdgeInsets.fromLTRB(16, 12, 16, 0),
                  child: Text(
                    'Radio policy. This app does not enable, switch, or probe radios.',
                    style: TextStyle(fontSize: 12, color: AeroColors.textTertiary),
                  ),
                ),
                const Padding(
                  padding: EdgeInsets.fromLTRB(16, 2, 16, 4),
                  child: Text(
                    'Confirm the carrier permits the selected local transport for this flight.',
                    style: TextStyle(fontSize: 12, color: AeroColors.textTertiary),
                  ),
                ),
                SwitchListTile(
                  title: Text(carrierPermissionLabel(session.selectedTransport)),
                  value: policy.carrierConfirmed(session.selectedTransport),
                  onChanged: (value) => _refresh(() {
                    policy.confirmCarrier(session.selectedTransport, value);
                    session.relay.policyChanged();
                  }),
                ),
                const Divider(),
                SwitchListTile(
                  title: Text(deviceRadioLabel(session.selectedTransport)),
                  value: policy.osEnabled(session.selectedTransport),
                  onChanged: (value) => _refresh(() {
                    policy.setOsEnabled(session.selectedTransport, value);
                    session.relay.policyChanged();
                  }),
                ),
                const Divider(),
                SwitchListTile(
                  title: const Text('Crew permits local communication'),
                  value: policy.crewPermission,
                  onChanged: (value) => _refresh(() {
                    policy.crewPermission = value;
                    session.relay.policyChanged();
                  }),
                ),
                const Divider(),
                SwitchListTile(
                  title: const Text('Airplane mode is on'),
                  value: policy.airplaneMode,
                  onChanged: (value) => _refresh(() {
                    policy.airplaneMode = value;
                    session.relay.policyChanged();
                  }),
                ),
                const Divider(),
                ListTile(
                  title: const Text('Crew stop'),
                  subtitle: const Text('Stops nearby discovery and sessions. Drafts stay on this device.'),
                  trailing: OutlinedButton(
                    onPressed: () => _refresh(session.crewStop),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: AeroColors.error,
                      side: BorderSide(color: AeroColors.error.withValues(alpha: 0.5)),
                    ),
                    child: const Text('Crew stop'),
                  ),
                ),
              ],
            ),
          ),
          const SectionHeader('Discovery'),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    session.canDiscoverStrangers()
                        ? 'Stranger discovery is allowed for this age and consent state.'
                        : 'Stranger discovery is closed.',
                    style: TextStyle(
                      fontSize: 13,
                      color: session.canDiscoverStrangers() ? AeroColors.success : AeroColors.textTertiary,
                    ),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: _age,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(labelText: 'Age in years'),
                    onChanged: (value) => _refresh(() => session.ageYears = int.tryParse(value)),
                  ),
                ],
              ),
            ),
          ),
          const SectionHeader('Chats and relay'),
          Card(
            child: Column(
              children: <Widget>[
                _link(
                  icon: Icons.hub_outlined,
                  title: 'Nearby relay',
                  subtitle: session.relay.enabled
                      ? 'Relay is on for joined conversations'
                      : 'Relay is off. Turn it on here to send and receive relay messages.',
                  onTap: () => _open(RelayPage(session: session)),
                ),
                const Divider(),
                const ListTile(
                  leading: Icon(Icons.chat_outlined, color: AeroColors.textSecondary),
                  title: Text('Conversation options'),
                  subtitle: Text('Pin, mute, archive, block, and auto-delete are in each conversation under Info.'),
                ),
              ],
            ),
          ),
          const SectionHeader('Privacy and safety'),
          Card(
            child: _link(
              icon: Icons.shield_outlined,
              title: 'Safety and reports',
              subtitle: session.guidelinesAccepted
                  ? 'Guidelines, blocked and muted senders, reports, and export outside the app'
                  : 'Read and accept the safety guidelines',
              onTap: () => _open(SafetyPage(session: session)),
            ),
          ),
          const SectionHeader('About'),
          Card(
            child: ListTile(
              leading: const Icon(Icons.info_outline, color: AeroColors.textSecondary),
              title: const Text('AeroVerse 0.1.3'),
              subtitle: const Text('Offline-first cabin companion. Local encryption with ChaCha20-Poly1305.'),
              onTap: () {
                showAboutDialog(
                  context: context,
                  applicationName: 'AeroVerse',
                  applicationVersion: '0.1.3',
                  children: const <Widget>[
                    Text('Offline-first cabin companion for air travelers.'),
                    SizedBox(height: 8),
                    Text('India primary market. Local encryption with ChaCha20-Poly1305.'),
                    SizedBox(height: 8),
                    Text('This app does not enable, switch, or probe radios. '
                        'It does not invent GNSS fixes or aircraft telemetry.'),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
