import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'aead.dart';
import 'below_tracker.dart';
import 'bluetooth_link.dart';
import 'chat_store.dart';
import 'flight_context.dart';
import 'flight_group.dart';
import 'location_fix.dart';
import 'nearby_room.dart';
import 'notifications.dart';
import 'emoji_picker.dart';
import 'offline_map_data.dart';
import 'offline_pack.dart';
import 'places.dart';
import 'radio_policy.dart';
import 'local_file_store.dart';
import 'relay_link.dart';
import 'relay_protocol.dart';
import 'user_profile.dart';
import 'profile_photo.dart';
import 'qr_invite.dart';
import 'safety.dart';
import 'sha256.dart';

class SharedProfileCard {
  SharedProfileCard({
    required this.profile,
    required this.roomName,
    required this.chatId,
    required this.messageId,
    required this.time,
    this.personalQr,
  });

  final UserProfile profile;
  final String roomName;
  final String chatId;
  final String messageId;
  final DateTime time;

  /// Personal QR code included in the card, only when its key matches the key that signed the card message.
  final QrInvite? personalQr;
}

/// Returns the personal invitation in a card message when it belongs to the key that signed that message.
QrInvite? verifiedPersonalInvite(String text, MessageSender? sender) {
  final invite = personalInviteFromCard(text);
  if (invite == null ||
      sender == null ||
      !sender.signatureVerified ||
      sender.publicKey.isEmpty) {
    return null;
  }
  return invite.publicKey == sender.publicKey.toLowerCase() ? invite : null;
}

class DraftRecord {
  DraftRecord(this.id, this.text, this.ciphertext);
  final String id;
  final String text;
  final Uint8List ciphertext;
}

class CabinSession {
  CabinSession({RadioPolicy? policy, this.storeDir, BelowTracker? below})
      : policy = policy ?? RadioPolicy(),
        below = below ?? BelowTracker() {
    key = _loadOrCreateKey();
    bluetoothLink = BluetoothRelayLink();
    combinedLink = CombinedRelayLink(
      wifi: WifiLocalRelayLink(),
      bluetooth: bluetoothLink,
      wifiAllowed: () => this.policy.allows(Transport.wifiLocal),
      bluetoothAllowed: () => bluetoothRelayAllowed,
    );
    relay = RelayEngine(
      localId: _randomBytes(16),
      link: combinedLink,
      allowed: () =>
          this.policy.allows(Transport.wifiLocal) ||
          (bluetoothLink.wanted && bluetoothRelayAllowed),
      onDelivery: _deliverRelayMessage,
      onChanged: _persistRelay,
      blockedSender: (senderHex) => blockedSenders.containsKey(senderHex),
      blockedRoom: (roomHex) {
        for (final room in relay.rooms) {
          if (room.roomHex == roomHex) {
            return blockedChats.contains(room.chatId);
          }
        }
        return false;
      },
    );
    bluetoothLink.onStatus = relay.refreshStatus;
    relay.statusTransport = () => selectedTransportStatusLabel;
    relay.guidelinesAccepted = () => guidelinesAccepted && !guidelinesDeclined;
    relay.requestListeningAllowed = () =>
        guidelinesAccepted &&
        !guidelinesDeclined &&
        this.policy.crewPermission &&
        this.policy.region != Region.other &&
        relay.rooms.isNotEmpty;
    relay.onChatRequest = _notifyChatRequest;
  }

  void _notifyChatRequest(RelayRoom room, PendingPeer peer) {
    if (!guidelinesAccepted ||
        guidelinesDeclined ||
        !notifications.notificationsEnabled) {
      return;
    }
    final id =
        ('request|${room.roomHex}|${peer.senderId}'.hashCode) & 0x7fffffff;
    messageNotifications
        .showChatRequest(
      id: id,
      title: '${peer.name} wants to chat',
      body:
          'Conversation: ${room.name}. Key fingerprint: ${peer.fingerprint}. Accept or decline.',
      sound: notifications.sound,
      roomHex: room.roomHex,
      senderId: peer.senderId,
    )
        .then((posted) {
      if (!posted) {
        messageNotifications.playSound(notifications.sound);
      }
    });
  }

  late final BluetoothRelayLink bluetoothLink;
  late final CombinedRelayLink combinedLink;

  /// The user chose to use Bluetooth for relay between nearby AeroVerse devices. Off by default.
  bool bluetoothRelayEnabled = false;

  bool get bluetoothRelayAllowed =>
      bluetoothRelayEnabled &&
      guidelinesAccepted &&
      !guidelinesDeclined &&
      policy.allows(Transport.bleGatt);

  /// Turns Bluetooth relay on or off. Turning it on asks for the Bluetooth permission when needed,
  /// and confirms the Bluetooth settings for this session. It does not turn Bluetooth on in Android.
  Future<void> setBluetoothRelay(bool value) async {
    if (value && (!guidelinesAccepted || guidelinesDeclined)) {
      bluetoothLink.status =
          'Accept the safety guidelines before turning on Bluetooth relay.';
      relay.refreshStatus();
      return;
    }
    if (value && !await bluetoothLink.hasPermission()) {
      final granted = await bluetoothLink.requestPermission();
      if (!granted) {
        bluetoothLink.status =
            'Bluetooth permission was not allowed, so Bluetooth relay stays off.';
        relay.refreshStatus();
        return;
      }
    }
    bluetoothRelayEnabled = value;
    bluetoothLink.wanted = value;
    if (value) {
      policy.confirmCarrier(Transport.bleGatt, true);
      policy.setOsEnabled(Transport.bleGatt, true);
    }
    saveNotificationSettings();
    if (relay.enabled) {
      await relay.restartLink();
    } else if (relay.requestListening || value) {
      await relay.restartRequestLink();
    }
    if (value && !policy.allows(Transport.bleGatt)) {
      bluetoothLink.status =
          'Bluetooth relay is waiting. Bluetooth is denied by radio policy, for example when crew permission is off or the region does not allow it.';
    }
    relay.refreshStatus();
  }

  /// Turns on the settings that local chat needs, after the user accepts a chat request or a scanned QR code.
  /// It does not turn on Wi-Fi. Crew permission that was turned off stays off.
  Future<void> enableChatSettings() async {
    if (!guidelinesAccepted || guidelinesDeclined) {
      return;
    }
    selectedTransport = Transport.wifiLocal;
    policy.confirmCarrier(Transport.wifiLocal, true);
    policy.setOsEnabled(Transport.wifiLocal, true);
    await relay.setEnabled(true);
    await relay.policyChanged();
  }

  late final RelayEngine relay;

  LocalFileStore? get _relayStore {
    final dir = storeDir;
    return dir == null ? null : LocalFileStore(dir: dir);
  }

  void _persistRelay() {
    try {
      _relayStore?.write('relay.avs', 'relay', relay.toJson());
    } catch (_) {
      relay.status = '${relay.status} Relay state could not be saved.';
    }
  }

  void restoreRelay() {
    try {
      final saved = _relayStore?.read('relay.avs', 'relay');
      if (saved == null) {
        return;
      }
      final seed = RelayEngine.signingSeedFrom(saved);
      if (seed != null) {
        relay.restoreSigningSeed(seed);
      }
      relay.load(saved);
      relay.rooms.removeWhere((room) => chats.byId(room.chatId) == null);
      final joined = relay.rooms.map((room) => room.roomHex).toSet();
      relay.requestedRooms.removeWhere((room) => !joined.contains(room));
      relay.expectedPeers.removeWhere((room, _) => !joined.contains(room));
      relay.pendingPeers.removeWhere((room, _) => !joined.contains(room));
      relay.declinedPeers.removeWhere((room, _) => !joined.contains(room));
      relay.acceptedGroupPeers.removeWhere((room, _) => !joined.contains(room));
      for (final room in relay.rooms) {
        if (chats.byId(room.chatId)?.kind == 'direct') {
          relay.directRooms.add(room.roomHex);
        }
      }
      relay.ensureSigner();
      relay.restoreHeldFrames();
      if (relay.rooms.isNotEmpty) {
        relay.status = relay.enabled
            ? 'Relay settings restored. Open Nearby relay to resume it.'
            : 'Relay settings restored. Relay is off.';
      }
      // Restored relay stays stopped until the user opens the relay page, so a restart does not transmit by itself.
      relay.enabled = false;
    } catch (_) {
      relay.rooms.clear();
      relay.status = 'Stored relay settings could not be opened.';
    }
  }

  /// Joins a relay room as a designated participant and opens its chat.
  RelayRoom? joinRelayRoom(String name, String code, {String kind = 'group'}) {
    final cleanName = name.trim();
    if (cleanName.isEmpty) {
      relay.status = kind == 'direct'
          ? 'Enter a name for the individual conversation.'
          : 'Enter a room name.';
      return null;
    }
    if (kind != 'direct' && kind != 'group') {
      relay.status = 'Choose an individual conversation or a group chat.';
      return null;
    }
    if (!guidelinesAccepted) {
      relay.status =
          'Accept the safety guidelines before joining a conversation.';
      safetyStatus = relay.status;
      return null;
    }
    final codeProblem = roomCodeProblem(code);
    if (codeProblem != null) {
      relay.status = codeProblem;
      return null;
    }
    final probe = RelayRoom.derive(cleanName, code, '');
    for (final room in relay.rooms) {
      if (room.roomHex == probe.roomHex) {
        if (room.code.isEmpty) {
          final index = relay.rooms.indexOf(room);
          final restored = RelayRoom(
            name: room.name,
            roomId: room.roomId,
            key: room.key,
            chatId: room.chatId,
            code: normalizeRoomCode(code),
          );
          relay.rooms[index] = restored;
          relay.status =
              'Already joined ${room.name}. Its code is saved so it can be shown as a QR code.';
          _persistRelay();
          return restored;
        }
        relay.status = 'Already joined ${room.name}.';
        return room;
      }
    }
    final chat = createChat(cleanName, kind);
    if (chat == null) {
      return null;
    }
    final room = RelayRoom(
      name: cleanName,
      roomId: probe.roomId,
      key: probe.key,
      chatId: chat.id,
      code: normalizeRoomCode(code),
    );
    relay.rooms.add(room);
    if (kind == 'direct') {
      relay.directRooms.add(room.roomHex);
    }
    relay.status = kind == 'direct'
        ? 'Joined individual conversation ${room.name}. Share its code only with the person you want to talk to.'
        : 'Joined ${room.name} as a designated participant.';
    _persistRelay();
    relay.startRequestListener();
    return room;
  }

  /// Joins the group chat for a flight number and flight date with its shared room code.
  ///
  /// The same flight number, date, and code open the same group on every device.
  /// Joining turns on the chat settings for local Wi-Fi, as accepting a scanned QR code does.
  Future<RelayRoom?> joinFlightGroup(
      String flightNumber, String flightDate, String code) async {
    if (!guidelinesAccepted || guidelinesDeclined) {
      relay.status =
          'Accept the safety guidelines before joining a flight group chat.';
      safetyStatus = relay.status;
      return null;
    }
    final flightProblem = flightNumberProblem(flightNumber);
    if (flightProblem != null) {
      relay.status = flightProblem;
      return null;
    }
    final date = parseFlightDate(flightDate);
    if (date == null) {
      relay.status =
          'Enter the flight date as YYYY-MM-DD, for example 2026-12-22.';
      return null;
    }
    final name = flightGroupName(flightNumber, date);
    final alreadyJoined = relay.rooms.any(
        (room) => room.name == name && room.code == normalizeRoomCode(code));
    final room = joinRelayRoom(name, code, kind: 'group');
    if (room == null) {
      return null;
    }
    await enableChatSettings();
    relay.status = alreadyJoined
        ? 'Already joined $name. Chat settings for local Wi-Fi are on.'
        : 'Joined $name. Share its room code or QR code only with passengers on this flight who should join. Chat settings for local Wi-Fi are on.';
    if (!policy.allows(Transport.wifiLocal)) {
      relay.status =
          '${relay.status} Chat over local Wi-Fi is still denied by the radio policy, for example when crew permission is off or the region does not allow it.';
    }
    _persistRelay();
    return room;
  }

  void saveRelaySettings() => _persistRelay();

  void leaveRelayRoom(RelayRoom room) {
    relay.removeRoom(room);
  }

  void _deliverRelayMessage(RelayDelivery delivery) {
    final chat = chats.byId(delivery.room.chatId);
    if (chat == null) {
      return;
    }
    final frame = delivery.frame;
    if (chat.messages
        .any((message) => message.id == 'relay-${frame.messageHex}')) {
      return;
    }
    final card = parseProfileCard(frame.text);
    final messageId = 'relay-${frame.messageHex}';
    final senderHex = hexOf(frame.senderId);
    messageSenders[messageId] = MessageSender(
      senderId: senderHex,
      senderName: frame.senderName,
      roomId: delivery.room.roomHex,
      publicKey: frame.publicKeyHex,
      signature: frame.signatureHex,
      signedBytes: frame.publicKey == null
          ? ''
          : hexOf(frame.signedBytes(frame.publicKey!)),
      signedText: frame.text,
      relayMessageId: frame.messageHex,
      signatureVerified: frame.signature != null,
    );
    final senderMuted = mutedSenders.containsKey(senderHex);
    final chatBlocked = blockedChats.contains(chat.id);
    chat.messages.add(ChatMessage(
      id: messageId,
      text: card != null || frame.senderName.isEmpty
          ? frame.text
          : '${frame.senderName}: ${frame.text}',
      direction: 'incoming',
      time: frame.sentAt,
      status: 'received',
      forwardedFrom: null,
    ));
    if (card != null) {
      profileSenders[messageId] =
          '${delivery.room.roomHex}:${hexOf(frame.senderId)}';
      _persistProfiles();
    }
    if (frame.senderName.isNotEmpty &&
        !chat.members.contains(frame.senderName)) {
      chat.members.add(frame.senderName);
    }
    chat.updated = DateTime.now().toUtc();
    if (chats.openChatId != chat.id &&
        !chat.muted &&
        !senderMuted &&
        !chatBlocked) {
      chat.unread += 1;
    }
    if (!chatBlocked) {
      chat.archived = false;
    }
    _persistChats();
    _persistSafety();
    if (!chat.muted &&
        !senderMuted &&
        !chatBlocked &&
        chats.openChatId != chat.id) {
      _notifyIncoming(chat, frame.senderName, frame.text, messageId);
    } else if (chats.openChatId == chat.id) {
      messageNotifications.cancel(_notificationId(chat.id));
    }
  }

  final NotificationSettings notifications = NotificationSettings();
  MessageNotifications messageNotifications = MessageNotifications();

  void saveNotificationSettings() {
    try {
      _relayStore?.write('settings.avs', 'settings', <String, Object?>{
        ...notifications.toJson(),
        'bluetoothRelayEnabled': bluetoothRelayEnabled,
      });
    } catch (_) {
      chats.status = 'Notification settings could not be saved on this device.';
    }
  }

  void restoreNotificationSettings() {
    try {
      final saved = _relayStore?.read('settings.avs', 'settings');
      if (saved == null) {
        return;
      }
      final restored = NotificationSettings.fromJson(saved);
      notifications.notificationsEnabled = restored.notificationsEnabled;
      notifications.sound = restored.sound;
      notifications.showPreview = restored.showPreview;
      bluetoothRelayEnabled =
          saved is Map && saved['bluetoothRelayEnabled'] == true;
      bluetoothLink.wanted = bluetoothRelayEnabled;
      if (bluetoothRelayEnabled) {
        policy.confirmCarrier(Transport.bleGatt, true);
        policy.setOsEnabled(Transport.bleGatt, true);
      }
    } catch (_) {
      chats.status = 'Stored notification settings could not be opened.';
    }
  }

  int _notificationId(String chatId) => chatId.hashCode & 0x7fffffff;

  Future<void> _notifyIncoming(
      ChatThread chat, String senderName, String text, String messageId) async {
    if (!notifications.notificationsEnabled) {
      return;
    }
    final title = senderName.isEmpty ? chat.title : senderName;
    final body = notifications.showPreview
        ? (text.length > 180 ? '${text.substring(0, 180)}...' : text)
        : 'New message in ${chat.title}';
    final posted = await messageNotifications.show(
      id: _notificationId(chat.id),
      title: title,
      body: body,
      sound: notifications.sound,
      chatId: chat.id,
    );
    if (!posted) {
      await messageNotifications.playSound(notifications.sound);
    }
  }

  final RadioPolicy policy;
  final BelowTracker below;
  String flightPlanStatus = 'No flight plan set.';
  final Directory? storeDir;
  late final Uint8List key;
  final List<DraftRecord> drafts = <DraftRecord>[];
  final List<String> queue = <String>[];
  final Map<String, String> queueState = <String, String>{};
  Transport selectedTransport = Transport.bleGatt;
  String flightStatus = 'Enter origin and destination to estimate position.';
  String exportStatus =
      'Position export stays on this device and needs consent.';
  bool exportConsent = false;
  final List<ObservedSample> observedSamples = <ObservedSample>[];
  String observedStatus = 'No observed position recorded.';
  String exportOrigin = '';
  String exportDestination = '';
  String packStatus = 'No pack installed.';
  Uint8List? lastValidPack;
  String installedPackId = '';
  String installedPackVersion = '';
  final Map<String, Uint8List> installedAssets = <String, Uint8List>{};
  String status =
      'Drafts stay on this device. Radios are not enabled by AeroVerse.';
  int? ageYears = 34;
  bool strangerDiscovery = false;
  NearbyRoom? nearby;
  PersistentRoom? persistent;
  String roomStatus = 'No nearby room.';
  String persistentStatus = 'No persistent room.';
  String discoveryStatus =
      'Discovery stays off until carrier confirmation and crew permission.';

  /// The transport name shown for the selection in Settings, used by message send status.
  String get selectedTransportStatusLabel {
    switch (selectedTransport) {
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
        return 'the selected transport';
    }
  }

  String transportLabel() {
    switch (selectedTransport) {
      case Transport.bleGatt:
        return 'Bluetooth';
      case Transport.wifiLocal:
        return 'Wi-Fi Direct';
      case Transport.infrared:
        return 'Infrared';
      case Transport.wifiAware:
        return 'Wi-Fi Aware';
      case Transport.nearbyConnections:
        return 'Nearby Connections';
      case Transport.none:
        return 'None';
    }
  }

  String regionLabel() {
    switch (policy.region) {
      case Region.india:
        return 'Region: India';
      case Region.unitedStates:
        return 'Region: United States';
      case Region.europeanUnion:
        return 'Region: European Union';
      case Region.other:
        return 'Region: Other';
    }
  }

  void selectRegion(Region next) {
    policy.selectRegion(next);
    status = regionLabel();
  }

  final ChatBook chats = ChatBook();

  bool guidelinesAccepted = false;
  DateTime? guidelinesAcceptedAt;

  /// True after the user declines the safety guidelines during this launch.
  /// It is kept only in memory, so opening AeroVerse again shows the guidelines.
  bool guidelinesDeclined = false;
  String safetyStatus = '';
  final Map<String, String> blockedSenders = <String, String>{};
  final Map<String, String> mutedSenders = <String, String>{};
  final Set<String> blockedChats = <String>{};
  final Map<String, MessageSender> messageSenders = <String, MessageSender>{};
  final List<SafetyReport> safetyReports = <SafetyReport>[];
  final List<DateTime> _recentSends = <DateTime>[];
  static const int maxMessagesPerMinute = 30;

  void _persistSafety() {
    try {
      _relayStore?.write('safety.avs', 'safety', <String, Object?>{
        'guidelinesAccepted': guidelinesAccepted,
        'guidelinesAcceptedAt': guidelinesAcceptedAt?.toUtc().toIso8601String(),
        'blockedSenders': blockedSenders,
        'mutedSenders': mutedSenders,
        'blockedChats': blockedChats.toList(),
        'messageSenders':
            messageSenders.map((key, value) => MapEntry(key, value.toJson())),
        'reports': safetyReports.map((report) => report.toJson()).toList(),
      });
    } catch (_) {
      safetyStatus = 'Safety settings could not be saved on this device.';
    }
  }

  void restoreSafety() {
    try {
      final saved = _relayStore?.read('safety.avs', 'safety');
      if (saved is! Map) {
        return;
      }
      guidelinesAccepted = saved['guidelinesAccepted'] == true;
      final acceptedAt = saved['guidelinesAcceptedAt'];
      guidelinesAcceptedAt =
          acceptedAt is String ? DateTime.tryParse(acceptedAt)?.toUtc() : null;
      void loadNames(Object? value, Map<String, String> target) {
        target.clear();
        if (value is Map) {
          value.forEach((key, name) {
            if (key is String && name is String) {
              target[key] = name;
            }
          });
        }
      }

      loadNames(saved['blockedSenders'], blockedSenders);
      loadNames(saved['mutedSenders'], mutedSenders);
      blockedChats.clear();
      final chatsBlocked = saved['blockedChats'];
      if (chatsBlocked is List) {
        blockedChats.addAll(chatsBlocked.whereType<String>());
      }
      messageSenders.clear();
      final senders = saved['messageSenders'];
      if (senders is Map) {
        senders.forEach((key, value) {
          final sender = MessageSender.fromJson(value);
          if (key is String && sender != null) {
            messageSenders[key] = sender;
          }
        });
      }
      safetyReports.clear();
      final reports = saved['reports'];
      if (reports is List) {
        for (final item in reports) {
          final report = SafetyReport.fromJson(item);
          if (report != null) {
            safetyReports.add(report);
          }
        }
      }
    } catch (_) {
      guidelinesAccepted = false;
      safetyStatus =
          'Stored safety settings could not be opened. Accept the safety guidelines again.';
    }
  }

  void acceptGuidelines() {
    if (guidelinesDeclined) {
      safetyStatus =
          'You declined the safety guidelines. Close AeroVerse and open it again to accept them.';
      return;
    }
    guidelinesAccepted = true;
    guidelinesAcceptedAt = DateTime.now().toUtc();
    safetyStatus = 'Safety guidelines accepted.';
    _persistSafety();
    relay.startRequestListener();
  }

  void declineGuidelines() {
    guidelinesDeclined = true;
    guidelinesAccepted = false;
    guidelinesAcceptedAt = null;
    relay.setEnabled(false);
    relay.stopRequestListener();
    bluetoothLink.stop();
    safetyStatus =
        'You declined the safety guidelines. Nothing in AeroVerse is available until you close it, open it again, and accept them.';
    _persistSafety();
  }

  void withdrawGuidelines() {
    guidelinesAccepted = false;
    guidelinesAcceptedAt = null;
    relay.setEnabled(false);
    relay.stopRequestListener();
    bluetoothLink.stop();
    safetyStatus =
        'Safety guidelines acceptance withdrawn. Relay is off and relay messages stay on this device.';
    _persistSafety();
  }

  bool isMessageHidden(ChatMessage message) {
    final sender = messageSenders[message.id];
    return sender != null && blockedSenders.containsKey(sender.senderId);
  }

  bool isSenderMuted(ChatMessage message) {
    final sender = messageSenders[message.id];
    return sender != null && mutedSenders.containsKey(sender.senderId);
  }

  void blockSender(String senderId, String name) {
    if (senderId.isEmpty) {
      safetyStatus = 'This message has no sender device id to block.';
      return;
    }
    if (senderId == relay.localHex) {
      safetyStatus = 'You cannot block this device.';
      return;
    }
    blockedSenders[senderId] = name.isEmpty
        ? 'Sender ${senderId.substring(0, senderId.length < 8 ? senderId.length : 8)}'
        : name;
    mutedSenders.remove(senderId);
    relay.dropStoredFrom(senderId);
    safetyStatus =
        'Blocked ${blockedSenders[senderId]}. Their messages are hidden and this device does not forward them.';
    _persistSafety();
  }

  void unblockSender(String senderId) {
    final name = blockedSenders.remove(senderId);
    safetyStatus = name == null
        ? 'Sender was not blocked.'
        : 'Unblocked $name. New messages from this sender can appear again.';
    _persistSafety();
  }

  void setSenderMuted(String senderId, String name, bool muted) {
    if (senderId.isEmpty) {
      safetyStatus = 'This message has no sender device id to mute.';
      return;
    }
    if (muted) {
      mutedSenders[senderId] = name.isEmpty
          ? 'Sender ${senderId.substring(0, senderId.length < 8 ? senderId.length : 8)}'
          : name;
      safetyStatus =
          'Muted ${mutedSenders[senderId]}. Their messages stay visible and do not add to unread counts.';
    } else {
      final previous = mutedSenders.remove(senderId);
      safetyStatus =
          previous == null ? 'Sender was not muted.' : 'Unmuted $previous.';
    }
    _persistSafety();
  }

  void setChatBlocked(String chatId, bool blocked) {
    final chat = chats.byId(chatId);
    if (chat == null) {
      safetyStatus = 'Chat was not found.';
      return;
    }
    if (blocked) {
      blockedChats.add(chatId);
      final room = relay.roomForChat(chatId);
      if (room != null) {
        relay.dropStoredForRoom(room.roomHex);
      }
      safetyStatus =
          'Blocked ${chat.title}. Messages cannot be sent in this conversation, new messages do not add to unread counts, and this device does not forward its relay messages.';
    } else {
      blockedChats.remove(chatId);
      safetyStatus = 'Unblocked ${chat.title}.';
    }
    _persistSafety();
  }

  /// Reason that sending in this chat is refused by safety rules, or null.
  String? safetySendBlock(String chatId) {
    if (blockedChats.contains(chatId)) {
      return 'This conversation is blocked. Message retained.';
    }
    if (relay.roomForChat(chatId) != null && !guidelinesAccepted) {
      return 'Accept the safety guidelines before sending in a relay conversation. Message retained.';
    }
    final now = DateTime.now();
    _recentSends.removeWhere(
        (time) => now.difference(time) > const Duration(minutes: 1));
    if (_recentSends.length >= maxMessagesPerMinute) {
      return 'Too many messages in one minute. Message retained. Wait before sending again.';
    }
    return null;
  }

  SafetyReport? reportMessage(
    String chatId,
    String messageId, {
    required String reason,
    String details = '',
    bool blockSenderToo = false,
  }) {
    final chat = chats.byId(chatId);
    final message = chat == null ? null : chats.messageById(chat, messageId);
    if (chat == null || message == null) {
      safetyStatus = 'Message was not found.';
      return null;
    }
    if (!reportReasons.contains(reason)) {
      safetyStatus = 'Choose a reason for the report.';
      return null;
    }
    if (details.length > 500) {
      safetyStatus = 'Keep report details to 500 characters.';
      return null;
    }
    final sender = messageSenders[messageId];
    final index = chat.messages.indexOf(message);
    final start = index - 2 < 0 ? 0 : index - 2;
    final end =
        index + 3 > chat.messages.length ? chat.messages.length : index + 3;
    final context = <String>[];
    for (var i = start; i < end; i++) {
      final item = chat.messages[i];
      if (item.id == messageId) {
        continue;
      }
      final who = item.direction == 'outgoing'
          ? 'You'
          : (messageSenders[item.id]?.senderName ?? 'Received');
      final text = item.deleted ? 'This message was deleted' : item.text;
      context.add('${item.time.toUtc().toIso8601String()} $who: $text');
    }
    RelayRoom? room;
    for (final candidate in relay.rooms) {
      if (candidate.chatId == chatId) {
        room = candidate;
      }
    }
    final senderId = sender?.senderId ?? '';
    if (blockSenderToo && senderId.isNotEmpty) {
      blockSender(senderId, sender?.senderName ?? '');
    }
    final now = DateTime.now().toUtc();
    final report = SafetyReport(
      id: sha256Hex(
              utf8.encode('$chatId|$messageId|${now.microsecondsSinceEpoch}'))
          .substring(0, 16),
      createdAt: now,
      reason: reason,
      details: details.trim(),
      chatId: chatId,
      chatTitle: chat.title,
      chatKind: chat.kind,
      roomId: room?.roomHex ?? sender?.roomId ?? '',
      messageId: messageId,
      relayMessageId: messageId.startsWith('relay-')
          ? messageId.substring(6)
          : (relay.outgoing[messageId] ?? ''),
      senderId: message.direction == 'outgoing'
          ? (senderId.isEmpty ? relay.localHex : senderId)
          : senderId,
      senderName: message.direction == 'outgoing'
          ? relay.displayName
          : (sender?.senderName ?? ''),
      messageTime: message.time,
      messageText: message.deleted ? 'This message was deleted' : message.text,
      context: context,
      blockedSender: blockSenderToo && senderId.isNotEmpty,
      senderPublicKey: sender?.publicKey ?? '',
      signature: sender?.signature ?? '',
      signedBytes: sender?.signedBytes ?? '',
      signedText: sender?.signedText ?? '',
      signatureVerified: sender?.signatureVerified ?? false,
    );
    safetyReports.add(report);
    safetyStatus =
        'Report saved on this device. Export it to give it to the cabin crew or the authorities.';
    _persistSafety();
    return report;
  }

  void deleteSafetyReport(String id) {
    safetyReports.removeWhere((report) => report.id == id);
    safetyStatus = 'Report deleted from this device.';
    _persistSafety();
  }

  String exportSafetyReport(String id) {
    SafetyReport? report;
    for (final item in safetyReports) {
      if (item.id == id) {
        report = item;
      }
    }
    if (report == null) {
      safetyStatus = 'Report was not found.';
      return '';
    }
    final text = report.exportText();
    final dir = storeDir;
    if (dir != null) {
      try {
        dir.createSync(recursive: true);
        File('${dir.path}${Platform.pathSeparator}safety-report-${report.id}.txt')
            .writeAsStringSync(text, flush: true);
        safetyStatus =
            'Report exported to safety-report-${report.id}.txt on this device.';
      } catch (_) {
        safetyStatus =
            'Report file could not be written. You can copy the report text instead.';
      }
    } else {
      safetyStatus = 'Report text is ready to copy.';
    }
    return text;
  }

  UserProfile profile = UserProfile();
  String profileStatus = '';
  final Map<String, String> profileSenders = <String, String>{};

  /// Prepared JPEG profile photo, saved encrypted on this device. It is not included in shared cards.
  Uint8List? profilePhoto;

  void _persistProfilePhoto() {
    try {
      if (profilePhoto == null) {
        _relayStore?.delete('photo.avs');
        return;
      }
      _relayStore?.write('photo.avs', 'photo',
          <String, Object?>{'jpeg': base64Encode(profilePhoto!)});
    } catch (_) {
      profileStatus = 'Profile photo could not be saved on this device.';
    }
  }

  void restoreProfilePhoto() {
    try {
      final saved = _relayStore?.read('photo.avs', 'photo');
      if (saved is! Map || saved['jpeg'] is! String) {
        return;
      }
      final bytes = Uint8List.fromList(base64Decode(saved['jpeg'] as String));
      profilePhoto = profilePhotoProblem(bytes) == null ? bytes : null;
    } catch (_) {
      profilePhoto = null;
      profileStatus = 'Stored profile photo could not be opened.';
    }
  }

  bool saveProfilePhoto(Uint8List jpeg) {
    final problem = profilePhotoProblem(jpeg);
    if (problem != null) {
      profileStatus = problem;
      return false;
    }
    profilePhoto = Uint8List.fromList(jpeg);
    _persistProfilePhoto();
    if (profileStatus != 'Profile photo could not be saved on this device.') {
      profileStatus =
          'Profile photo saved on this device. It is not included in shared cards.';
    }
    return profileStatus.startsWith('Profile photo saved');
  }

  void removeProfilePhoto() {
    profilePhoto = null;
    _persistProfilePhoto();
    profileStatus = 'Profile photo removed from this device.';
  }

  void _persistProfiles() {
    try {
      _relayStore?.write('profile.avs', 'profile', <String, Object?>{
        'profile': profile.toJson(includePrivate: true),
        'senders': profileSenders,
        if (personalInvite != null) 'personalQr': personalInvite!.toCardJson(),
      });
    } catch (_) {
      profileStatus = 'Profile could not be saved on this device.';
    }
  }

  void restoreProfiles() {
    try {
      final saved = _relayStore?.read('profile.avs', 'profile');
      if (saved is! Map) {
        return;
      }
      final stored = saved['profile'];
      if (stored is Map) {
        profile = UserProfile.fromJson(stored);
      }
      final senders = saved['senders'];
      if (senders is Map) {
        profileSenders.clear();
        senders.forEach((key, value) {
          if (key is String && value is String) {
            profileSenders[key] = value;
          }
        });
      }
      personalInvite = personalInviteFromJson(saved['personalQr']);
    } catch (_) {
      profile = UserProfile();
      profileSenders.clear();
      profileStatus = 'Stored profile could not be opened.';
    }
  }

  bool saveProfile(UserProfile next) {
    final problem = validateProfile(next);
    if (problem != null) {
      profileStatus = problem;
      return false;
    }
    profile = normalizedProfile(next);
    relay.displayName = profile.name;
    saveRelaySettings();
    profileStatus = 'Profile saved on this device.';
    _persistProfiles();
    return true;
  }

  void clearProfile() {
    profile = UserProfile();
    profilePhoto = null;
    personalInvite = null;
    _persistProfilePhoto();
    profileStatus =
        'Profile, profile photo, and personal QR code cleared on this device.';
    _persistProfiles();
  }

  /// Shares the saved card with participants of one joined relay room.
  ChatMessage? shareProfileCard(String roomHex) {
    if (profile.name.trim().isEmpty) {
      profileStatus = 'Save your profile before sharing your card.';
      return null;
    }
    RelayRoom? room;
    for (final candidate in relay.rooms) {
      if (candidate.roomHex == roomHex) {
        room = candidate;
      }
    }
    if (room == null || chats.byId(room.chatId) == null) {
      profileStatus = 'Choose a joined relay room to share your card.';
      return null;
    }
    var cardText = profile.encodeCard(personalQr: personalInvite?.toCardJson());
    var includedQr = personalInvite != null;
    if (utf8.encode(cardText).length > profileCardMaxBytes) {
      cardText = profile.encodeCard();
      includedQr = false;
    }
    final message = sendChatMessage(room.chatId, cardText);
    if (message == null) {
      profileStatus = 'Card could not be added. ${chats.status}';
      return null;
    }
    profileStatus = message.status == 'retained' || message.status == 'frozen'
        ? 'Card kept in ${room.name}. ${chats.status}'
        : 'Card added to ${room.name}. ${relay.enabled ? relay.status : 'Relay is off, so the card stays on this device until it is sent.'}';
    if (personalInvite != null && !includedQr) {
      profileStatus =
          '$profileStatus The personal QR code was left out because the card is too long to share. Shorten the bio or other details to include it.';
    }
    return message;
  }

  /// Personal invitation shown as the user's own QR code. It opens an individual conversation with this device.
  QrInvite? personalInvite;

  /// Creates the personal invitation if needed and joins its individual conversation on this device.
  Future<QrInvite?> preparePersonalQr({bool renew = false}) async {
    if (profile.name.trim().isEmpty) {
      profileStatus =
          'Save your profile with a name before showing your personal QR code.';
      return null;
    }
    if (!guidelinesAccepted) {
      profileStatus =
          'Accept the safety guidelines before creating a personal QR code for an individual conversation.';
      safetyStatus = profileStatus;
      return null;
    }
    final signer = await relay.ensureSigner();
    final previous = personalInvite;
    if (previous == null ||
        renew ||
        previous.publicKey != signer.publicKeyHex) {
      final name = profile.name.trim();
      final conversation =
          'Chat with ${name.length > 40 ? name.substring(0, 40) : name}';
      personalInvite = QrInvite(
        personal: true,
        roomName: conversation,
        code: normalizeRoomCode(generateRoomCode()),
        kind: 'direct',
        personName: name.length > 40 ? name.substring(0, 40) : name,
        publicKey: signer.publicKeyHex,
      );
      if (renew && previous != null) {
        profileStatus =
            'New personal QR code created. It opens a new individual conversation. The earlier code still opens the earlier conversation while you remain in it.';
      } else {
        profileStatus =
            'Personal QR code is ready. Anyone who scans it can ask to start an individual conversation with you.';
      }
      _persistProfiles();
    }
    final invite = personalInvite!;
    final joined = relay.rooms.any(
        (room) => room.name == invite.roomName && room.code == invite.code);
    if (!joined) {
      final room = joinRelayRoom(invite.roomName, invite.code, kind: 'direct');
      if (room == null) {
        profileStatus = relay.status;
        return invite;
      }
    }
    return invite;
  }

  /// Joins the conversation carried by a scanned AeroVerse QR code after the user accepts it.
  /// Chat settings are turned on, and a chat request is sent so the other person can accept or decline.
  Future<RelayRoom?> joinFromQr(QrInvite invite) async {
    if (invite.personal &&
        invite.publicKey == relay.signingPublicKeyHex &&
        relay.signingPublicKeyHex.isNotEmpty) {
      relay.status =
          'This is your own personal QR code. It was not used to start a conversation.';
      return null;
    }
    final room = joinRelayRoom(invite.roomName, invite.code,
        kind: invite.personal ? 'direct' : invite.kind);
    if (room == null) {
      return null;
    }
    if (invite.personal &&
        invite.senderId.isNotEmpty &&
        relay.isDirectRoom(room.roomHex)) {
      relay.expectedPeers[room.roomHex] = invite.senderId;
      if (!relay.approvedPeers.containsKey(room.roomHex)) {
        await relay.approvePeer(room.roomHex, invite.senderId);
      }
    }
    await enableChatSettings();
    await relay.sendChatRequest(room);
    relay.status =
        '${relay.chatRequestStatus} Chat settings for local Wi-Fi are on.';
    if (!policy.allows(Transport.wifiLocal)) {
      relay.status =
          '${relay.chatRequestStatus} Chat over local Wi-Fi is still denied by the radio policy, for example when crew permission is off or the region does not allow it.';
    }
    _persistRelay();
    return room;
  }

  Future<void> acceptChatRequest(String roomHex, String senderId) async {
    final room =
        relay.rooms.where((item) => item.roomHex == roomHex).firstOrNull;
    final peer = relay.pendingPeers[roomHex]?[senderId];
    if (room == null ||
        peer == null ||
        !guidelinesAccepted ||
        guidelinesDeclined) {
      return;
    }
    await enableChatSettings();
    if (relay.isDirectRoom(roomHex)) {
      await relay.approvePeer(roomHex, senderId);
    } else {
      relay.pendingPeers[roomHex]?.remove(senderId);
      relay.acceptedGroupPeers
          .putIfAbsent(roomHex, () => <String>{})
          .add(senderId);
    }
    relay.declinedPeers[roomHex]?.remove(senderId);
    await relay.sendChatControl(room, 'accept', to: senderId);
    relay.chatRequestStatus =
        'Accepted ${peer.name} for ${room.name}. Chat settings for local Wi-Fi are on.';
    relay.status = relay.chatRequestStatus;
    if (!policy.allows(Transport.wifiLocal)) {
      relay.status =
          'Accepted ${peer.name} for ${room.name}. Chat over local Wi-Fi is still denied by the radio policy.';
    }
    await messageNotifications
        .cancel(('request|$roomHex|$senderId'.hashCode) & 0x7fffffff);
    _persistRelay();
  }

  Future<void> declineChatRequest(String roomHex, String senderId) async {
    final room =
        relay.rooms.where((item) => item.roomHex == roomHex).firstOrNull;
    final peer = relay.pendingPeers[roomHex]?[senderId];
    if (room == null ||
        peer == null ||
        !guidelinesAccepted ||
        guidelinesDeclined) {
      return;
    }
    relay.rejectPeer(roomHex, senderId);
    await relay.sendChatControl(room, 'decline', to: senderId);
    relay.chatRequestStatus = relay.lastPublishSent
        ? 'Declined ${peer.name} for ${room.name}. The decline was sent on the local Wi-Fi link.'
        : 'Declined ${peer.name} for ${room.name}. The decline is saved and is sent when local Wi-Fi sending is allowed by radio policy.';
    relay.status = relay.chatRequestStatus;
    await messageNotifications
        .cancel(('request|$roomHex|$senderId'.hashCode) & 0x7fffffff);
    _persistRelay();
  }

  /// Sends a seat swap request to the joined room that holds the other card.
  ChatMessage? requestSeatSwap(SharedProfileCard card) {
    final mine = profile.seat;
    if (mine.isEmpty) {
      profileStatus = 'Add your seat number before requesting a seat swap.';
      return null;
    }
    if (card.profile.seat.isEmpty) {
      profileStatus = '${card.profile.name} has not shared a seat number.';
      return null;
    }
    final chat = chats.byId(card.chatId);
    if (chat == null) {
      profileStatus = 'The room chat for this card was not found.';
      return null;
    }
    final message = sendChatMessage(
      card.chatId,
      'Seat swap request for ${card.profile.name}: may I swap my seat $mine for seat ${card.profile.seat}? Reply in this room if you agree.',
    );
    profileStatus = 'Seat swap request added to ${chat.title}. ${chats.status}';
    return message;
  }

  /// Latest cards shared by other participants in rooms this device has joined.
  List<SharedProfileCard> sharedProfileCards() {
    final latest = <String, SharedProfileCard>{};
    for (final room in relay.rooms) {
      final chat = chats.byId(room.chatId);
      if (chat == null) {
        continue;
      }
      for (final message in chat.messages) {
        if (message.deleted || message.direction != 'incoming') {
          continue;
        }
        final card = parseProfileCard(message.text);
        if (card == null) {
          continue;
        }
        final sender =
            profileSenders[message.id] ?? '${room.roomHex}:name:${card.name}';
        final key = '${room.roomHex}|$sender';
        final existing = latest[key];
        if (existing == null || !message.time.isBefore(existing.time)) {
          latest[key] = SharedProfileCard(
            profile: card,
            roomName: room.name,
            chatId: chat.id,
            messageId: message.id,
            time: message.time,
            personalQr: verifiedPersonalInvite(
                message.text, messageSenders[message.id]),
          );
        }
      }
    }
    final cards = latest.values.toList()
      ..sort((a, b) {
        final bySeat = compareSeats(a.profile.seat, b.profile.seat);
        return bySeat != 0 ? bySeat : a.profile.name.compareTo(b.profile.name);
      });
    return cards;
  }

  String _chatId() => DateTime.now().microsecondsSinceEpoch.toRadixString(16);

  ChatThread? createChat(String title, String kind) {
    final name = title.trim();
    if (name.isEmpty) {
      chats.status = 'Enter a chat name.';
      return null;
    }
    if (kind != 'direct' && kind != 'group') {
      chats.status = 'Choose a direct chat or a group.';
      return null;
    }
    final chat = ChatThread(
      id: _chatId(),
      title: name,
      kind: kind,
      updated: DateTime.now().toUtc(),
      members: kind == 'group' ? <String>['You'] : <String>[],
    );
    chats.chats.add(chat);
    chats.status = kind == 'group' ? 'Group created.' : 'Chat created.';
    _persistChats();
    return chat;
  }

  void renameChat(String id, String title) {
    final chat = chats.byId(id);
    final name = title.trim();
    if (chat == null) {
      chats.status = 'Chat was not found.';
      return;
    }
    if (name.isEmpty) {
      chats.status = 'Enter a chat name.';
      return;
    }
    chat.title = name;
    chats.status = 'Chat renamed.';
    _persistChats();
  }

  void deleteChat(String id) {
    final before = chats.chats.length;
    final room = relay.roomForChat(id);
    if (room != null && chats.byId(id) != null) {
      relay.removeRoom(room);
    }
    blockedChats.remove(id);
    chats.chats.removeWhere((chat) => chat.id == id);
    chats.status =
        chats.chats.length == before ? 'Chat was not found.' : 'Chat deleted.';
    _persistChats();
  }

  void setChatFlag(String id, String flag, bool value) {
    final chat = chats.byId(id);
    if (chat == null) {
      chats.status = 'Chat was not found.';
      return;
    }
    switch (flag) {
      case 'pinned':
        chat.pinned = value;
        chats.status = value ? 'Chat pinned.' : 'Chat unpinned.';
      case 'muted':
        chat.muted = value;
        chats.status = value ? 'Chat muted.' : 'Chat unmuted.';
      case 'archived':
        chat.archived = value;
        chats.status = value ? 'Chat archived.' : 'Chat unarchived.';
      default:
        chats.status = 'Unknown chat setting.';
        return;
    }
    _persistChats();
  }

  void openChat(String id) {
    final chat = chats.byId(id);
    if (chat == null) {
      chats.status = 'Chat was not found.';
      return;
    }
    chats.applyAutoDelete(DateTime.now().toUtc());
    messageNotifications.cancel(_notificationId(id));
    chat.unread = 0;
    chats.openChatId = id;
    _persistChats();
  }

  void closeChat(String id) {
    if (chats.openChatId == id) {
      chats.openChatId = null;
    }
  }

  void retryRetainedMessages(String chatId) {
    final chat = chats.byId(chatId);
    if (chat == null) {
      chats.status = 'Chat was not found.';
      return;
    }
    if (blockedChats.contains(chatId)) {
      chats.status = 'This conversation is blocked. Message retained.';
      return;
    }
    if (relay.roomForChat(chatId) != null) {
      if (!guidelinesAccepted) {
        chats.status =
            'Accept the safety guidelines before sending in a relay conversation. Message retained.';
        return;
      }
      final pending = chat.messages
          .where((message) =>
              !message.deleted &&
              message.direction == 'outgoing' &&
              message.status == 'retained')
          .toList();
      if (pending.isEmpty) {
        chats.status = 'No retained messages to retry.';
      } else if (!relay.canTransmit) {
        chats.status = 'Relay cannot send now. Message retained.';
      } else {
        _retryRelayMessages(relay.roomForChat(chatId)!, pending);
        return;
      }
      _persistChats();
      return;
    }
    var authorized = 0;
    var retained = 0;
    var frozen = 0;
    for (final message in chat.messages) {
      if (message.deleted) {
        continue;
      }
      if (message.status != 'retained' && message.status != 'frozen') {
        continue;
      }
      if (policy.denyReason(selectedTransport) != null) {
        message.status = 'retained';
        retained += 1;
        continue;
      }
      if (nearby != null && nearby!.closed) {
        message.status = 'frozen';
        frozen += 1;
        continue;
      }
      if (nearby != null && !nearby!.canSend) {
        message.status = 'frozen';
        frozen += 1;
        continue;
      }
      message.status = 'authorized';
      authorized += 1;
    }
    if (authorized == 0 && retained == 0 && frozen == 0) {
      chats.status = 'No retained messages to retry.';
    } else if (retained > 0) {
      chats.status = 'Send denied. Message retained.';
    } else if (frozen > 0) {
      chats.status = nearby != null && nearby!.closed
          ? 'Nearby room is closed. Message retained.'
          : 'Send frozen. Message retained.';
    } else {
      chats.status =
          'Authorized for local send. Radio was not enabled by the app.';
    }
    _persistChats();
  }

  void saveChatDraft(String id, String text) {
    final chat = chats.byId(id);
    if (chat == null) {
      return;
    }
    chat.draft = text;
    _persistChats();
  }

  void beginReply(String chatId, String messageId) {
    final chat = chats.byId(chatId);
    final message = chat == null ? null : chats.messageById(chat, messageId);
    if (chat == null || message == null || message.deleted) {
      chats.status = 'Message was not found.';
      return;
    }
    chats.replyChatId = chatId;
    chats.replyMessageId = messageId;
    chats.status = 'Replying to message.';
  }

  void cancelReply() {
    chats.replyChatId = null;
    chats.replyMessageId = null;
  }

  ChatMessage? sendChatMessage(String chatId, String text,
      {String? attachmentName}) {
    final chat = chats.byId(chatId);
    final body = text.trim();
    if (chat == null) {
      chats.status = 'Chat was not found.';
      return null;
    }
    if (body.isEmpty) {
      chats.status = 'Message is empty.';
      return null;
    }
    String? replyTo;
    String? preview;
    if (chats.replyChatId == chatId && chats.replyMessageId != null) {
      final original = chats.messageById(chat, chats.replyMessageId!);
      if (original != null && !original.deleted) {
        replyTo = original.id;
        preview = original.text;
      }
    }
    var status = 'saved';
    final reason = policy.denyReason(selectedTransport);
    final safetyBlock = safetySendBlock(chatId);
    if (safetyBlock != null) {
      status = 'retained';
      chats.status = safetyBlock;
    } else if (reason != null) {
      status = 'retained';
      chats.status = 'Send denied. Message retained.';
    } else if (nearby != null && nearby!.closed) {
      status = 'frozen';
      chats.status = 'Nearby room is closed. Message retained.';
    } else if (nearby != null && !nearby!.canSend) {
      status = 'frozen';
      chats.status = 'Send frozen. Message retained.';
    } else {
      status = 'authorized';
      chats.status =
          'Authorized for local send. Radio was not enabled by the app.';
    }
    final message = ChatMessage(
      id: _chatId(),
      text: body,
      direction: 'outgoing',
      time: DateTime.now().toUtc(),
      status: status,
      replyToId: replyTo,
      replyPreview: preview,
      attachmentName: attachmentName,
    );
    chat.messages.add(message);
    chat.draft = '';
    chat.updated = message.time;
    chat.archived = false;
    cancelReply();
    _persistChats();
    _recentSends.add(DateTime.now());
    final room = relay.roomForChat(chatId);
    if (room != null && safetyBlock == null) {
      _publishRelay(room, message);
    }
    return message;
  }

  String _relayBody(ChatMessage message) {
    final name = message.attachmentName;
    if (name == null || name.isEmpty) {
      return message.text;
    }
    return 'Attachment $name:\n${message.text}';
  }

  Future<void> _publishQueue = Future<void>.value();

  Future<RelayPublishResult> _publishInOrder(RelayRoom room, String body) {
    final result = _publishQueue.then((_) => relay.publishTracked(room, body));
    _publishQueue = result.then<void>((_) {}, onError: (Object _) {});
    return result;
  }

  Future<void> _publishRelay(RelayRoom room, ChatMessage message) async {
    final result = await _publishInOrder(room, _relayBody(message));
    final relayId = result.messageHex;
    if (result.queued && relayId != null) {
      relay.outgoing[message.id] = relayId;
      await _recordOutgoingSignature(room, message.id, relayId);
    }
    message.status = result.sent ? 'relayed' : 'retained';
    chats.status = relay.status;
    _persistChats();
    _persistRelay();
  }

  Future<void> _recordOutgoingSignature(
      RelayRoom room, String messageId, String relayId) async {
    final bytes = relay.storedBytes(relayId);
    if (bytes == null) {
      return;
    }
    final frame = await decodeRelayFrame(room, bytes);
    if (frame == null) {
      return;
    }
    messageSenders[messageId] = MessageSender(
      senderId: hexOf(frame.senderId),
      senderName: frame.senderName,
      roomId: room.roomHex,
      publicKey: frame.publicKeyHex,
      signature: frame.signatureHex,
      signedBytes: frame.publicKey == null
          ? ''
          : hexOf(frame.signedBytes(frame.publicKey!)),
      signedText: frame.text,
      relayMessageId: frame.messageHex,
      signatureVerified: true,
    );
    _persistSafety();
  }

  Future<void> _retryRelayMessages(
      RelayRoom room, List<ChatMessage> pending) async {
    var sent = 0;
    var kept = 0;
    var limited = false;
    for (final message in pending) {
      final now = DateTime.now();
      _recentSends.removeWhere(
          (time) => now.difference(time) > const Duration(minutes: 1));
      if (_recentSends.length >= maxMessagesPerMinute) {
        limited = true;
        kept += 1;
        continue;
      }
      _recentSends.add(now);
      final relayId = relay.outgoing[message.id];
      var delivered = false;
      if (relayId != null && relay.hasStored(relayId)) {
        delivered = await relay.resendStored(relayId);
      } else {
        final result = await _publishInOrder(room, _relayBody(message));
        final nextId = result.messageHex;
        if (result.queued && nextId != null) {
          relay.outgoing[message.id] = nextId;
          await _recordOutgoingSignature(room, message.id, nextId);
          delivered = result.sent;
        }
      }
      if (delivered) {
        message.status = 'relayed';
        sent += 1;
      } else {
        kept += 1;
      }
    }
    chats.status = kept == 0
        ? 'Retained messages sent over $selectedTransportStatusLabel. Delivery is not confirmed.'
        : '$sent sent over $selectedTransportStatusLabel. $kept stayed retained. ${limited ? 'Too many messages in one minute. Wait before retrying again.' : relay.status}';
    _persistChats();
    _persistRelay();
  }

  void deleteChatMessage(String chatId, String messageId) {
    final chat = chats.byId(chatId);
    final message = chat == null ? null : chats.messageById(chat, messageId);
    if (chat == null || message == null) {
      chats.status = 'Message was not found.';
      return;
    }
    message.deleted = true;
    message.text = 'This message was deleted';
    message.reaction = null;
    message.starred = false;
    message.pinned = false;
    chats.status = 'Message deleted.';
    _persistChats();
  }

  void toggleMessageFlag(String chatId, String messageId, String flag) {
    final chat = chats.byId(chatId);
    final message = chat == null ? null : chats.messageById(chat, messageId);
    if (chat == null || message == null || message.deleted) {
      chats.status = 'Message was not found.';
      return;
    }
    if (flag == 'starred') {
      message.starred = !message.starred;
      chats.status =
          message.starred ? 'Message starred.' : 'Message unstarred.';
    } else if (flag == 'pinned') {
      message.pinned = !message.pinned;
      chats.status = message.pinned ? 'Message pinned.' : 'Message unpinned.';
    } else {
      chats.status = 'Unknown message setting.';
      return;
    }
    _persistChats();
  }

  void reactToMessage(String chatId, String messageId, String reaction) {
    final chat = chats.byId(chatId);
    final message = chat == null ? null : chats.messageById(chat, messageId);
    if (chat == null || message == null || message.deleted) {
      chats.status = 'Message was not found.';
      return;
    }
    if (!isAllowedReaction(reaction)) {
      chats.status = 'Unknown reaction.';
      return;
    }
    message.reaction = message.reaction == reaction ? null : reaction;
    chats.status =
        message.reaction == null ? 'Reaction removed.' : 'Reaction saved.';
    _persistChats();
  }

  void editChatMessage(String chatId, String messageId, String text) {
    final chat = chats.byId(chatId);
    final message = chat == null ? null : chats.messageById(chat, messageId);
    final body = text.trim();
    if (chat == null ||
        message == null ||
        message.deleted ||
        message.direction != 'outgoing') {
      chats.status = 'Message cannot be edited.';
      return;
    }
    if (body.isEmpty) {
      chats.status = 'Message is empty.';
      return;
    }
    message.text = body;
    message.edited = true;
    chats.status = 'Message edited.';
    _persistChats();
  }

  void forwardChatMessage(String chatId, String messageId, String targetId) {
    final chat = chats.byId(chatId);
    final target = chats.byId(targetId);
    final message = chat == null ? null : chats.messageById(chat, messageId);
    if (chat == null || target == null || message == null || message.deleted) {
      chats.status = 'Message cannot be forwarded.';
      return;
    }
    final copy = ChatMessage(
      id: _chatId(),
      text: message.text,
      direction: 'outgoing',
      time: DateTime.now().toUtc(),
      status: 'saved',
      forwardedFrom: chat.title,
      attachmentName: message.attachmentName,
    );
    target.messages.add(copy);
    target.updated = copy.time;
    if (chats.openChatId != target.id) {
      target.unread += 1;
    }
    chats.status = 'Message forwarded.';
    _persistChats();
    final room = relay.roomForChat(targetId);
    if (room != null) {
      _publishRelay(room, copy);
    }
  }

  void clearChat(String id) {
    final chat = chats.byId(id);
    if (chat == null) {
      chats.status = 'Chat was not found.';
      return;
    }
    chat.messages.clear();
    chat.draft = '';
    chats.status = 'Chat cleared.';
    _persistChats();
  }

  void addGroupMember(String id, String name) {
    final chat = chats.byId(id);
    final member = name.trim();
    if (chat == null || chat.kind != 'group') {
      chats.status = 'Open a group to add a member.';
      return;
    }
    if (member.isEmpty) {
      chats.status = 'Enter a member name.';
      return;
    }
    if (chat.members.contains(member)) {
      chats.status = 'Member is already in the group.';
      return;
    }
    chat.members.add(member);
    chats.status = 'Member added.';
    _persistChats();
  }

  void removeGroupMember(String id, String name) {
    final chat = chats.byId(id);
    final member = name.trim();
    if (chat == null || chat.kind != 'group') {
      chats.status = 'Open a group to remove a member.';
      return;
    }
    if (member.isEmpty) {
      chats.status = 'Enter a member name.';
      return;
    }
    if (member == 'You') {
      chats.status = 'The local member stays in the group.';
      return;
    }
    if (!chat.members.remove(member)) {
      chats.status = 'Member is not in the group.';
      return;
    }
    chats.status = 'Member removed.';
    _persistChats();
  }

  void setAutoDelete(String id, int days) {
    final chat = chats.byId(id);
    if (chat == null) {
      chats.status = 'Chat was not found.';
      return;
    }
    if (days != 0 && days != 1) {
      chats.status = 'Auto-delete accepts off or 1 day.';
      return;
    }
    chat.autoDeleteDays = days;
    chats.applyAutoDelete(DateTime.now().toUtc());
    chats.status = days == 0
        ? 'Auto-delete is off.'
        : 'Messages older than 1 day are removed on this device.';
    _persistChats();
  }

  void attachWaitingFile(String chatId) {
    final dir = storeDir;
    if (dir == null) {
      chats.status = 'No attachment file is waiting in the app store.';
      return;
    }
    final file = File('${dir.path}${Platform.pathSeparator}outgoing.attach');
    if (!file.existsSync()) {
      chats.status = 'No attachment file is waiting in the app store.';
      return;
    }
    final bytes = file.readAsBytesSync();
    if (bytes.isEmpty || bytes.length > 64 * 1024) {
      chats.status = 'Attachment file was rejected.';
      return;
    }
    String text;
    try {
      text = utf8.decode(bytes);
    } catch (_) {
      chats.status = 'Attachment file was rejected.';
      return;
    }
    if (text.trim().isEmpty) {
      chats.status = 'Attachment file was rejected.';
      return;
    }
    sendChatMessage(chatId, text, attachmentName: 'outgoing.attach');
  }

  /// Attaches a text file the user chose in the system file picker.
  void attachPickedFile(String chatId, String name, Uint8List bytes) {
    if (bytes.isEmpty || bytes.length > 64 * 1024) {
      chats.status =
          'Attachment file was rejected. Choose a text file up to 64 KB.';
      return;
    }
    String text;
    try {
      text = utf8.decode(bytes);
    } catch (_) {
      chats.status = 'Attachment file was rejected. Choose a text file.';
      return;
    }
    if (text.trim().isEmpty || text.contains('\u0000')) {
      chats.status = 'Attachment file was rejected. Choose a text file.';
      return;
    }
    final safeName = name.replaceAll(RegExp(r'[\r\n]'), ' ').trim();
    sendChatMessage(chatId, text,
        attachmentName: safeName.isEmpty ? 'selected file' : safeName);
  }

  void sharePositionToChat(String chatId, String origin, String destination) {
    if (!exportConsent) {
      chats.status = 'Position sharing needs consent. Nothing was shared.';
      return;
    }
    final estimate = estimateLeg(origin, destination, 0.5);
    if (estimate.source != 'estimated' ||
        estimate.latitude == null ||
        estimate.longitude == null) {
      chats.status = 'Position unknown. Nothing was shared.';
      return;
    }
    final lat = estimate.latitude!.toStringAsFixed(2);
    final lon = estimate.longitude!.toStringAsFixed(2);
    sendChatMessage(
      chatId,
      'Estimated position: $lat, $lon. This is a schedule estimate, not an observed fix.',
    );
  }

  String exportChat(String chatId) {
    final chat = chats.byId(chatId);
    if (chat == null) {
      chats.status = 'Chat was not found.';
      return '';
    }
    if (chat.messages.isEmpty) {
      chats.status = 'No messages to export.';
      return '';
    }
    final buffer = StringBuffer();
    buffer.writeln('Chat: ${chat.title}');
    buffer.writeln('Kind: ${chat.kind}');
    if (chat.kind == 'group' && chat.members.isNotEmpty) {
      buffer.writeln('Members: ${chat.members.join(', ')}');
    }
    buffer.writeln('Exported: ${DateTime.now().toUtc().toIso8601String()}');
    buffer.writeln('---');
    for (final message in chat.messages) {
      if (message.deleted) {
        continue;
      }
      final day =
          '${message.time.year}-${message.time.month.toString().padLeft(2, '0')}-${message.time.day.toString().padLeft(2, '0')}';
      final time =
          '${message.time.hour.toString().padLeft(2, '0')}:${message.time.minute.toString().padLeft(2, '0')}';
      final direction = message.direction == 'outgoing' ? 'You' : 'Received';
      final card = parseProfileCard(message.text);
      buffer.writeln(
          '[$day $time] $direction: ${card == null ? message.text : card.readableCard().replaceAll('\n', '; ')}');
      if (message.replyPreview != null) {
        buffer.writeln('  (reply to: ${message.replyPreview})');
      }
      if (message.forwardedFrom != null) {
        buffer.writeln('  (forwarded from: ${message.forwardedFrom})');
      }
      if (message.attachmentName != null) {
        buffer.writeln('  (attachment: ${message.attachmentName})');
      }
      if (message.edited) {
        buffer.writeln('  (edited)');
      }
      if (message.reaction != null) {
        buffer.writeln('  (reaction: ${message.reaction})');
      }
    }
    final text = buffer.toString();
    chats.status = 'Chat export is ready to save.';
    return text;
  }

  /// Text containing every conversation, including archived conversations, and every saved safety report.
  /// It leaves out the store key and the relay signing key.
  String exportAllData() {
    final buffer = StringBuffer()
      ..writeln('AeroVerse data export')
      ..writeln('Exported (UTC): ${DateTime.now().toUtc().toIso8601String()}')
      ..writeln(
          'Uninstalling AeroVerse removes the chats and reports stored inside the app.')
      ..writeln(
          'This file stays in the location you chose after the app is uninstalled, unless you delete the file.')
      ..writeln(
          'Updating AeroVerse without uninstalling it keeps the data stored inside the app.')
      ..writeln(
          'Attachment contents and profile photos are not included. Attachment names are included.')
      ..writeln('Deleted messages are listed without their text.')
      ..writeln('The store key and the relay signing key are not included.')
      ..writeln(
          'Sender device ids link messages signed by the same key. They do not prove who used a device.')
      ..writeln();

    buffer.writeln('Conversations: ${chats.chats.length}');
    for (final chat in chats.chats) {
      buffer
        ..writeln()
        ..writeln('=== Conversation ===')
        ..writeln('Chat: ${chat.title}')
        ..writeln('Kind: ${chat.kind}')
        ..writeln('Conversation id: ${chat.id}')
        ..writeln('Archived: ${chat.archived ? 'Yes' : 'No'}')
        ..writeln('Blocked: ${blockedChats.contains(chat.id) ? 'Yes' : 'No'}');
      if (chat.members.isNotEmpty) {
        buffer.writeln('Members: ${chat.members.join(', ')}');
      }
      if (chat.draft.trim().isNotEmpty) {
        buffer.writeln('Unsent draft: ${chat.draft}');
      }
      final room = relay.roomForChat(chat.id);
      if (room != null) {
        buffer.writeln('Relay room id: ${room.roomHex}');
        buffer.writeln('Relay room name: ${room.name}');
      }
      buffer.writeln('---');
      if (chat.messages.isEmpty) {
        buffer.writeln('No messages.');
      }
      for (final message in chat.messages) {
        final direction = message.direction == 'outgoing' ? 'You' : 'Received';
        if (message.deleted) {
          buffer.writeln(
              '[${message.time.toUtc().toIso8601String()}] $direction: (deleted message)');
          continue;
        }
        final card = parseProfileCard(message.text);
        buffer.writeln(
          '[${message.time.toUtc().toIso8601String()}] $direction: ${card == null ? message.text : card.readableCard().replaceAll('\n', '; ')}',
        );
        buffer.writeln('  Message id on this device: ${message.id}');
        buffer.writeln('  Status: ${message.status}');
        if (message.replyPreview != null) {
          buffer.writeln('  (reply to: ${message.replyPreview})');
        }
        if (message.forwardedFrom != null) {
          buffer.writeln('  (forwarded from: ${message.forwardedFrom})');
        }
        if (message.attachmentName != null) {
          buffer.writeln('  (attachment: ${message.attachmentName})');
        }
        if (message.edited) {
          buffer.writeln('  (edited)');
        }
        if (message.reaction != null) {
          buffer.writeln('  (reaction: ${message.reaction})');
        }
        final sender = messageSenders[message.id];
        if (sender != null) {
          buffer
            ..writeln('  Sender device id: ${sender.senderId}')
            ..writeln(
                '  Sender name shown: ${sender.senderName.isEmpty ? 'Not recorded' : sender.senderName}')
            ..writeln(
                '  Relay message id: ${sender.relayMessageId.isEmpty ? 'None' : sender.relayMessageId}')
            ..writeln(
                '  Sender signing public key (Ed25519): ${sender.publicKey.isEmpty ? 'Not recorded' : sender.publicKey}')
            ..writeln(
                '  Sender signature (Ed25519): ${sender.signature.isEmpty ? 'Not recorded' : sender.signature}')
            ..writeln(
                '  Signed content (hex): ${sender.signedBytes.isEmpty ? 'Not recorded' : sender.signedBytes}')
            ..writeln(
                '  Text as signed: ${sender.signedText.isEmpty ? 'Not recorded' : sender.signedText}')
            ..writeln(
              '  Signature check on this device: ${sender.signature.isEmpty ? 'No signature recorded' : sender.signatureVerified ? 'Verified when the message was received or created' : 'Not verified'}',
            );
        }
      }
    }

    buffer
      ..writeln()
      ..writeln('Safety reports: ${safetyReports.length}');
    for (final report in safetyReports) {
      buffer
        ..writeln()
        ..writeln('=== Safety report ===')
        ..write(report.exportText());
    }

    buffer
      ..writeln()
      ..writeln('Blocked senders: ${blockedSenders.length}');
    for (final entry in blockedSenders.entries) {
      buffer.writeln('${entry.value}, device ${entry.key}');
    }
    buffer.writeln('Muted senders: ${mutedSenders.length}');
    for (final entry in mutedSenders.entries) {
      buffer.writeln('${entry.value}, device ${entry.key}');
    }
    return buffer.toString();
  }

  List<ChatMessage> searchMessages(String chatId, String query) {
    final chat = chats.byId(chatId);
    final needle = query.trim().toLowerCase();
    if (chat == null || needle.isEmpty) {
      return <ChatMessage>[];
    }
    return chat.messages
        .where((message) =>
            !message.deleted && message.text.toLowerCase().contains(needle))
        .toList();
  }

  void _persistChats() {
    final dir = storeDir;
    if (dir == null) {
      return;
    }
    dir.createSync(recursive: true);
    final payload = utf8.encode(jsonEncode(chats.toJson()));
    final nonce = _nonce();
    final sealed = seal(key, nonce, Uint8List.fromList(utf8.encode('chats')),
        Uint8List.fromList(payload));
    final file = File('${dir.path}${Platform.pathSeparator}chats.avs');
    final tmp = File('${file.path}.tmp');
    final out = BytesBuilder(copy: false);
    out.add(nonce);
    out.add(sealed);
    tmp.writeAsBytesSync(out.takeBytes(), flush: true);
    if (file.existsSync()) {
      file.deleteSync();
    }
    tmp.renameSync(file.path);
  }

  List<ChatThread> readPersistedChats(Uint8List fileKey) {
    final dir = storeDir;
    if (dir == null) {
      return <ChatThread>[];
    }
    final file = File('${dir.path}${Platform.pathSeparator}chats.avs');
    if (!file.existsSync()) {
      return <ChatThread>[];
    }
    final bytes = file.readAsBytesSync();
    if (bytes.length < 12 + 16) {
      throw StateError('chats file too short');
    }
    final nonce = Uint8List.fromList(bytes.sublist(0, 12));
    final plain = open(
      fileKey,
      nonce,
      Uint8List.fromList(utf8.encode('chats')),
      Uint8List.fromList(bytes.sublist(12)),
    );
    final book = ChatBook();
    book.load(jsonDecode(utf8.decode(plain)));
    return book.chats;
  }

  void restoreChats() {
    final dir = storeDir;
    if (dir == null) {
      return;
    }
    final file = File('${dir.path}${Platform.pathSeparator}chats.avs');
    if (!file.existsSync()) {
      return;
    }
    try {
      final restored = readPersistedChats(key);
      chats.chats
        ..clear()
        ..addAll(restored);
      chats.applyAutoDelete(DateTime.now().toUtc());
      if (chats.chats.isNotEmpty) {
        chats.status = 'Chats restored.';
      }
    } catch (_) {
      chats.chats.clear();
      chats.status = 'Stored chats could not be opened.';
    }
  }

  void saveDraft(String text) {
    final trimmed = text.trim();
    if (trimmed.isEmpty) {
      status = 'Draft is empty.';
      return;
    }
    final id = DateTime.now().microsecondsSinceEpoch.toRadixString(16);
    final nonce = _nonce();
    final plain = Uint8List.fromList(utf8.encode(trimmed));
    final sealed = seal(key, nonce, Uint8List.fromList(utf8.encode(id)), plain);
    final blob = Uint8List(nonce.length + sealed.length);
    blob.setAll(0, nonce);
    blob.setAll(nonce.length, sealed);
    drafts.add(DraftRecord(id, trimmed, blob));
    queue.add(id);
    queueState[id] = 'queued';
    status = 'Draft saved.';
    _persist();
  }

  void requestSend(Transport transport) {
    if (drafts.isEmpty) {
      status = 'No draft to send.';
      return;
    }
    final reason = policy.denyReason(transport);
    if (reason != null) {
      for (final id in queue) {
        queueState[id] = 'retained';
      }
      status = 'Send denied. Draft retained.';
      _persist();
      return;
    }
    final room = nearby;
    if (room != null && room.closed) {
      for (final id in queue) {
        queueState[id] = 'retained';
      }
      status = 'Nearby room is closed. Draft retained.';
      _persist();
      return;
    }
    if (room != null && !room.canSend) {
      for (final id in queue) {
        queueState[id] = 'retained';
      }
      status = 'Send frozen. Draft retained.';
      _persist();
      return;
    }
    for (final id in queue) {
      queueState[id] = 'authorized';
    }
    status = 'Authorized for local send. Radio was not enabled by the app.';
  }

  void createNearbyRoom() {
    if (!policy.crewPermission) {
      roomStatus = 'Crew stop is active. Nearby room was not created.';
      return;
    }
    nearby = NearbyRoom(randomIdentity());
    roomStatus =
        'Nearby room open. Epoch 0. Members 1. Send is local until radio policy allows.';
    _persistRooms();
  }

  void confirmParticipant(String presented) {
    final room = nearby;
    if (room == null) {
      roomStatus = 'Create a nearby room first.';
      return;
    }
    if (presented.trim().isEmpty) {
      roomStatus = 'Enter the confirmed safety number.';
      return;
    }
    final error = room.joinVerified(presented);
    if (error != null) {
      roomStatus = error;
      return;
    }
    roomStatus =
        'Participant added. Room is frozen until the local commit. Members ${room.members}.';
    _persistRooms();
  }

  void removeParticipant() {
    final room = nearby;
    if (room == null) {
      roomStatus = 'Create a nearby room first.';
      return;
    }
    final error = room.proposeRemove();
    if (error != null) {
      roomStatus = error;
      return;
    }
    roomStatus =
        'Participant removal pending. Room is frozen until the local commit. Members ${room.members}.';
    _persistRooms();
  }

  void applyLocalCommit() {
    final room = nearby;
    if (room == null) {
      roomStatus = 'Create a nearby room first.';
      return;
    }
    final error = room.applyCommit(room.epoch);
    if (error != null) {
      roomStatus = error;
      return;
    }
    roomStatus =
        'Local commit applied. Epoch ${room.epoch}. Members ${room.members}.';
    _persistRooms();
  }

  void closeNearbyRoom() {
    final room = nearby;
    if (room == null) {
      roomStatus = 'Create a nearby room first.';
      return;
    }
    if (room.closed) {
      roomStatus = 'Nearby room is closed. Drafts retained.';
      return;
    }
    room.close();
    roomStatus = 'Nearby room closed. Drafts retained.';
    _persistRooms();
  }

  void markCoordinatorLost() {
    final room = nearby;
    if (room == null) {
      roomStatus = 'Create a nearby room first.';
      return;
    }
    room.markCoordinatorLost();
    roomStatus = 'Coordinator lost. Send is frozen. Drafts retained.';
    _persistRooms();
  }

  void createPersistentRoom() {
    if (!policy.crewPermission) {
      persistentStatus =
          'Crew stop is active. Persistent room was not created.';
      return;
    }
    persistent = PersistentRoom();
    persistentStatus =
        'Persistent room open. Epoch 0. Drafts stay local until the epoch matches.';
    _persistRooms();
  }

  void queuePersistentDraft() {
    final room = persistent;
    if (room == null) {
      persistentStatus = 'Create a persistent room first.';
      return;
    }
    if (drafts.isEmpty) {
      persistentStatus = 'No draft to queue.';
      return;
    }
    room.queueDraft(drafts.last.text);
    persistentStatus = 'Persistent draft queued. Epoch ${room.epoch}.';
    _persistRooms();
  }

  void sendPersistent(String serverEpochText, Transport transport) {
    final room = persistent;
    if (room == null) {
      persistentStatus = 'Create a persistent room first.';
      return;
    }
    if (room.stopped) {
      persistentStatus = 'Persistent session stopped. Draft retained.';
      return;
    }
    final serverEpoch = int.tryParse(serverEpochText.trim());
    if (serverEpoch == null) {
      persistentStatus = 'Enter the current room epoch.';
      return;
    }
    if (room.staleAgainst(serverEpoch)) {
      persistentStatus = 'Stale epoch blocked the send. Draft retained.';
      return;
    }
    if (policy.denyReason(transport) != null) {
      persistentStatus = 'Send denied. Draft retained.';
      return;
    }
    persistentStatus =
        'Persistent send authorized. Radio was not enabled by the app.';
  }

  void advancePersistentEpoch() {
    final room = persistent;
    if (room == null) {
      persistentStatus = 'Create a persistent room first.';
      return;
    }
    if (room.stopped) {
      persistentStatus = 'Persistent session stopped. Drafts retained.';
      return;
    }
    room.applyCommit();
    persistentStatus = 'Persistent epoch is ${room.epoch}.';
    _persistRooms();
  }

  void prepareDiscoveryToken() {
    if (!policy.crewPermission ||
        !policy.discoveryAllowed(ageYears: ageYears, stranger: true)) {
      discoveryStatus = 'Discovery stayed closed. No scan was started.';
      return;
    }
    final random = Random.secure();
    final token =
        Uint8List.fromList(List<int>.generate(8, (_) => random.nextInt(256)));
    final hex = token.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
    discoveryStatus =
        'Discovery token $hex. Identity is omitted. No scan was started.';
  }

  void crewStop() {
    policy.crewPermission = false;
    discoveryStatus = 'Discovery stayed closed. No scan was started.';
    final room = nearby;
    if (room != null && !room.closed) {
      room.close();
      roomStatus = 'Nearby room closed. Drafts retained.';
    }
    final persistentRoom = persistent;
    if (persistentRoom != null && !persistentRoom.stopped) {
      persistentRoom.stop();
      persistentStatus = 'Persistent session stopped. Drafts retained.';
    }
    for (final id in queue) {
      queueState[id] = 'retained';
    }
    for (final chat in chats.chats) {
      for (final message in chat.messages) {
        if (!message.deleted &&
            (message.status == 'authorized' ||
                message.status == 'frozen' ||
                message.status == 'saved')) {
          message.status = 'retained';
        }
      }
    }
    below.stop('Crew stop. Location following stopped.');
    relay.stopForCrew();
    bluetoothLink.stop();
    status = 'Crew stop. Discovery and sessions stopped. Drafts retained.';
    _persist();
    _persistChats();
    _persistRooms();
  }

  void installSignedPack() {
    final payload = Uint8List.fromList(utf8.encode('map-bytes-complete'));
    final pack = OfflinePack(sampleManifest(payload));
    if (!pack.verifySignature() ||
        !pack.ingest('map.bin', payload) ||
        !pack.isReady) {
      packStatus = lastValidPack == null
          ? 'Pack signature rejected. No pack installed.'
          : 'Pack signature rejected. Last valid pack remains.';
      return;
    }
    _acceptPack('del-bom', '1', <String, Uint8List>{'map.bin': payload});
  }

  void _acceptPack(
      String packId, String version, Map<String, Uint8List> assets) {
    installedAssets
      ..clear()
      ..addAll(assets);
    lastValidPack = assets['map.bin'] ?? assets.values.first;
    installedPackId = packId;
    installedPackVersion = version;
    packStatus = 'Pack ready: $packId version $version';
    final dir = storeDir;
    if (dir == null) {
      return;
    }
    for (final entry in assets.entries) {
      writePackAtomic(dir, entry.key, entry.value);
    }
    final names = assets.keys.toList()..sort();
    writePackAtomic(
      dir,
      'pack.meta',
      Uint8List.fromList(
          utf8.encode('$packId\n$version\n${names.join('\n')}\n')),
    );
  }

  String _kept(String reason) {
    if (lastValidPack == null) {
      return '$reason No pack installed.';
    }
    return '$reason Last valid pack remains.';
  }

  /// Stores a pack file chosen in the system file picker, then checks it with the same rules as the waiting file.
  void loadPickedPack(String name, Uint8List bytes, {DateTime? now}) {
    final dir = storeDir;
    if (dir == null) {
      packStatus = _kept('Pack file location is unavailable.');
      return;
    }
    if (bytes.isEmpty || bytes.length > maxPackFileBytes) {
      packStatus = _kept('Pack file rejected.');
      return;
    }
    try {
      dir.createSync(recursive: true);
      writePackAtomic(dir, 'incoming.pack', bytes);
    } catch (_) {
      packStatus = _kept('Pack file could not be saved.');
      return;
    }
    loadIncomingPack(now: now);
  }

  void loadIncomingPack({DateTime? now}) {
    final dir = storeDir;
    if (dir == null) {
      packStatus = _kept('Pack file location is unavailable.');
      return;
    }
    final file = File('${dir.path}${Platform.pathSeparator}incoming.pack');
    if (!file.existsSync()) {
      packStatus = _kept('No pack file is waiting.');
      return;
    }
    final length = file.lengthSync();
    if (length > maxPackFileBytes) {
      packStatus = _kept('Pack file rejected.');
      return;
    }
    DecodedPack decoded;
    try {
      decoded = decodePackFile(file.readAsBytesSync());
    } on PackFileException catch (error) {
      if (error.reason == 'incomplete') {
        packStatus = _kept('Pack file is incomplete.');
      } else {
        packStatus = _kept('Pack file rejected.');
      }
      return;
    } catch (_) {
      packStatus = _kept('Pack file rejected.');
      return;
    }
    final manifest = decoded.manifest;
    if (manifest.schemaVersion != 1) {
      packStatus = _kept('Pack file rejected.');
      return;
    }
    final incomingVersion = packVersionNumber(manifest.version);
    if (incomingVersion == null || manifest.packId.isEmpty) {
      packStatus = _kept('Pack file rejected.');
      return;
    }
    final currentVersion = packVersionNumber(installedPackVersion);
    if (currentVersion != null &&
        installedPackId == manifest.packId &&
        incomingVersion < currentVersion) {
      packStatus = _kept('Pack version is older.');
      return;
    }
    final pack = OfflinePack(manifest);
    if (!pack.verifySignature()) {
      packStatus = _kept('Pack signature rejected.');
      return;
    }
    final clock = now ?? DateTime.now().toUtc();
    for (final asset in manifest.assets) {
      if (assetExpired(asset.expiry, clock)) {
        packStatus = _kept('Pack asset expired.');
        return;
      }
      final data = decoded.assets[asset.assetId];
      if (data == null) {
        if (asset.required) {
          packStatus = _kept('Pack asset rejected.');
          return;
        }
        continue;
      }
      if (!pack.ingest(asset.assetId, data)) {
        packStatus = _kept('Pack asset rejected.');
        return;
      }
    }
    if (!pack.isReady) {
      packStatus = _kept('Pack asset rejected.');
      return;
    }
    final accepted = <String, Uint8List>{};
    for (final asset in manifest.assets) {
      final data = pack.downloaded[asset.assetId];
      if (data != null) {
        accepted[asset.assetId] = data;
      }
    }
    _acceptPack(manifest.packId, manifest.version, accepted);
  }

  void restorePack() {
    final dir = storeDir;
    if (dir == null) {
      return;
    }
    final meta = File('${dir.path}${Platform.pathSeparator}pack.meta');
    if (!meta.existsSync()) {
      return;
    }
    try {
      final lines = meta
          .readAsStringSync()
          .split('\n')
          .where((line) => line.isNotEmpty)
          .toList();
      if (lines.length < 3) {
        packStatus = 'Stored pack could not be opened.';
        return;
      }
      final packId = lines[0];
      final version = lines[1];
      final restored = <String, Uint8List>{};
      for (final name in lines.skip(2)) {
        if (!safeAssetName(name)) {
          packStatus = 'Stored pack could not be opened.';
          return;
        }
        final asset = File('${dir.path}${Platform.pathSeparator}$name');
        if (!asset.existsSync()) {
          packStatus = 'Stored pack could not be opened.';
          return;
        }
        restored[name] = asset.readAsBytesSync();
      }
      installedAssets
        ..clear()
        ..addAll(restored);
      lastValidPack = restored['map.bin'] ?? restored.values.first;
      installedPackId = packId;
      installedPackVersion = version;
      packStatus = 'Pack ready: $packId version $version';
    } catch (_) {
      packStatus = 'Stored pack could not be opened.';
    }
  }

  void rejectBadSignature() {
    final payload = Uint8List.fromList(utf8.encode('map-bytes-complete'));
    final manifest = sampleManifest(payload, version: '2');
    manifest.signature = '00' * 32;
    final pack = OfflinePack(manifest);
    final accepted = pack.verifySignature() &&
        pack.ingest('map.bin', payload) &&
        pack.isReady;
    if (accepted) {
      lastValidPack = payload;
      packStatus = 'Pack ready: del-bom version 2';
      return;
    }
    packStatus = _kept('Pack signature rejected.');
  }

  void rejectCorruptAsset() {
    final payload = Uint8List.fromList(utf8.encode('map-bytes-complete'));
    final pack = OfflinePack(sampleManifest(payload, version: '3'));
    final bad = Uint8List.fromList(payload);
    bad[0] = bad[0] ^ 1;
    final accepted = pack.verifySignature() && pack.ingest('map.bin', bad);
    if (accepted) {
      lastValidPack = bad;
      packStatus = 'Pack ready: del-bom version 3';
      return;
    }
    packStatus = _kept('Pack asset rejected.');
  }

  void showEstimate(String origin, String destination) {
    exportOrigin = origin;
    exportDestination = destination;
    if (origin.trim().isEmpty || destination.trim().isEmpty) {
      flightStatus = 'Enter origin and destination to estimate position.';
      return;
    }
    final estimate = estimateLeg(origin, destination, 0.5);
    if (estimate.source != 'estimated' ||
        estimate.latitude == null ||
        estimate.longitude == null) {
      flightStatus = 'Position unknown.';
      return;
    }
    final lat = estimate.latitude!.toStringAsFixed(2);
    final lon = estimate.longitude!.toStringAsFixed(2);
    flightStatus =
        'Estimated position: $lat, $lon. This is a schedule estimate, not an observed fix.';
  }

  void recordObservedPosition(
      String latText, String lonText, String accuracyText,
      {DateTime? now}) {
    final lat = double.tryParse(latText.trim());
    final lon = double.tryParse(lonText.trim());
    final accuracy = double.tryParse(accuracyText.trim());
    if (lat == null || lon == null || accuracy == null) {
      observedStatus = 'Enter latitude, longitude, and accuracy.';
      return;
    }
    if (!validCoord(lat, lon) || accuracy < 0) {
      observedStatus =
          'Observed position rejected. Coordinates are out of range.';
      return;
    }
    final accepted = recordObserved(
        observedSamples, lat, lon, accuracy, now ?? DateTime.now().toUtc());
    if (!accepted) {
      observedStatus = 'Observed position rejected. The jump is not plausible.';
      return;
    }
    final speed = groundSpeedKmh(observedSamples);
    final speedText = speed == null
        ? ''
        : ' Ground speed ${speed.toStringAsFixed(1)} km/h from observed samples.';
    observedStatus =
        'Observed position: ${lat.toStringAsFixed(2)}, ${lon.toStringAsFixed(2)}. Source is the entered fix.$speedText';
    _persistSamples();
  }

  Future<void> useDeviceLocation(
      {Future<DeviceFixResult> Function()? reader}) async {
    final result = await (reader ?? readDeviceFix)();
    if (result.status == 'denied') {
      observedStatus =
          'Location permission was not granted. No observed position was recorded.';
      return;
    }
    if (result.status != 'fix' ||
        result.latitude == null ||
        result.longitude == null ||
        result.accuracyM == null ||
        result.timestamp == null) {
      observedStatus =
          'No device location fix is available. No observed position was recorded.';
      return;
    }
    if (!validCoord(result.latitude!, result.longitude!) ||
        result.accuracyM! < 0) {
      observedStatus =
          'Observed position rejected. Coordinates are out of range.';
      return;
    }
    final now = DateTime.now().toUtc();
    final ageSeconds =
        now.difference(result.timestamp!).inMilliseconds / 1000.0;
    if (ageSeconds < -30) {
      observedStatus =
          'Device location time is ahead of this device. No observed position was recorded.';
      return;
    }
    final accepted = recordObserved(
      observedSamples,
      result.latitude!,
      result.longitude!,
      result.accuracyM!,
      result.timestamp!,
      sourceKind: 'device',
    );
    if (!accepted) {
      observedStatus = 'Observed position rejected. The jump is not plausible.';
      return;
    }
    final lat = result.latitude!.toStringAsFixed(2);
    final lon = result.longitude!.toStringAsFixed(2);
    if (ageSeconds <= 30) {
      observedStatus =
          'Observed position: $lat, $lon. Source is the device fix.';
    } else if (ageSeconds <= 120) {
      observedStatus =
          'Estimated position: $lat, $lon. This is not an observed fix.';
    } else {
      observedStatus =
          'Device fix is older than 120 seconds. It is stored with its time and is not shown as observed.';
    }
    _persistSamples();
  }

  void showCurrentPosition(String origin, String destination, {DateTime? now}) {
    final current = currentPosition(
        observedSamples, origin, destination, now ?? DateTime.now().toUtc());
    if (current.source == 'observed' &&
        current.latitude != null &&
        current.longitude != null) {
      final fromDevice = observedSamples.isNotEmpty &&
          observedSamples.last.sourceKind == 'device';
      final sourceText = fromDevice
          ? 'Source is the device fix.'
          : 'Source is the entered fix.';
      observedStatus =
          'Observed position: ${current.latitude!.toStringAsFixed(2)}, ${current.longitude!.toStringAsFixed(2)}. $sourceText';
      return;
    }
    if (current.source == 'estimated' &&
        current.latitude != null &&
        current.longitude != null) {
      observedStatus =
          'Estimated position: ${current.latitude!.toStringAsFixed(2)}, ${current.longitude!.toStringAsFixed(2)}. This is not an observed fix.';
      return;
    }
    observedStatus = 'Position unknown.';
  }

  void exportPosition(String origin, String destination) {
    exportOrigin = origin;
    exportDestination = destination;
    if (!exportConsent) {
      exportStatus = 'Position export needs consent. Nothing was exported.';
      return;
    }
    if (observedSamples.isEmpty &&
        (origin.trim().isEmpty || destination.trim().isEmpty)) {
      exportStatus = 'Enter origin and destination to export position.';
      return;
    }
    final current = observedSamples.isEmpty
        ? CurrentPosition(
            source: estimateLeg(origin, destination, 0.5).source,
            latitude: estimateLeg(origin, destination, 0.5).latitude,
            longitude: estimateLeg(origin, destination, 0.5).longitude,
          )
        : currentPosition(
            observedSamples, origin, destination, DateTime.now().toUtc());
    if (current.latitude == null ||
        current.longitude == null ||
        current.source == 'unknown') {
      exportStatus = 'Position unknown. Nothing was exported.';
      return;
    }
    final lat = current.latitude!.toStringAsFixed(2);
    final lon = current.longitude!.toStringAsFixed(2);
    final observed = current.source == 'observed';
    final fromDevice = observedSamples.isNotEmpty &&
        observedSamples.last.sourceKind == 'device';
    final observedNote = fromDevice ? 'device fix' : 'entered fix';
    final body = observed
        ? 'source=observed\nlatitude=$lat\nlongitude=$lon\nnote=$observedNote\n'
        : current.source == 'estimated' && observedSamples.isNotEmpty
            ? 'source=estimated\nlatitude=$lat\nlongitude=$lon\nnote=aged sample, not an observed fix\n'
            : 'source=estimated\nlatitude=$lat\nlongitude=$lon\nnote=schedule estimate, not an observed fix\n';
    final dir = storeDir;
    if (dir != null) {
      dir.createSync(recursive: true);
      final target =
          File('${dir.path}${Platform.pathSeparator}position-export.txt');
      final tmp = File('${target.path}.tmp');
      tmp.writeAsStringSync(body, flush: true);
      if (target.existsSync()) {
        target.deleteSync();
      }
      tmp.renameSync(target.path);
    }
    exportStatus = observed
        ? (fromDevice
            ? 'Position exported on this device. Source is the device fix.'
            : 'Position exported on this device. Source is the entered fix.')
        : current.source == 'estimated' && observedSamples.isNotEmpty
            ? 'Position exported on this device. This is an aged sample, not an observed fix.'
            : 'Position exported on this device. This is a schedule estimate, not an observed fix.';
  }

  bool canDiscoverStrangers() {
    return policy.discoveryAllowed(ageYears: ageYears, stranger: true);
  }

  void restore() {
    final dir = storeDir;
    if (dir == null) {
      relay.ensureSigner();
      return;
    }
    restorePack();
    restoreRooms();
    restoreSamples();
    restoreChats();
    restoreFlightPlan();
    restoreRelay();
    restoreProfiles();
    restoreProfilePhoto();
    restoreSafety();
    restoreNotificationSettings();
    relay.ensureSigner().then((_) => _persistRelay());
    if (guidelinesAccepted) {
      relay.startRequestListener();
    }
    final file = File('${dir.path}${Platform.pathSeparator}drafts.avs');
    if (!file.existsSync()) {
      return;
    }
    try {
      final texts = readPersisted(key);
      drafts.clear();
      queue.clear();
      for (final text in texts) {
        if (text.isEmpty) {
          continue;
        }
        final id = DateTime.now().microsecondsSinceEpoch.toRadixString(16);
        drafts.add(DraftRecord(id, text, Uint8List(0)));
        queue.add(id);
        queueState[id] = 'retained';
      }
      if (drafts.isNotEmpty) {
        status = 'Stored drafts restored.';
      }
    } catch (_) {
      status = 'Stored drafts could not be opened.';
    }
  }

  Uint8List _loadOrCreateKey() {
    final dir = storeDir;
    if (dir == null) {
      return _randomBytes(32);
    }
    dir.createSync(recursive: true);
    final file = File('${dir.path}${Platform.pathSeparator}store.key');
    if (file.existsSync()) {
      final bytes = file.readAsBytesSync();
      if (bytes.length == 32) {
        return Uint8List.fromList(bytes);
      }
      return Uint8List(32);
    }
    final created = _randomBytes(32);
    file.writeAsBytesSync(created, flush: true);
    return created;
  }

  Uint8List _randomBytes(int length) {
    final random = Random.secure();
    return Uint8List.fromList(
        List<int>.generate(length, (_) => random.nextInt(256)));
  }

  Uint8List _nonce() {
    final random = Random.secure();
    return Uint8List.fromList(
        List<int>.generate(12, (_) => random.nextInt(256)));
  }

  /// Picks the places list. A valid places.csv in the installed signed pack
  /// wins. A malformed pack list is rejected and the built-in list is used.
  void loadPlaces(String bundledText) {
    final packed = installedAssets['places.csv'];
    if (packed != null) {
      try {
        final parsed = parsePlaces(utf8.decode(packed));
        _basePlaces = parsed;
        _basePlacesSource =
            'Places list from pack $installedPackId $installedPackVersion, ${parsed.length} places.';
        _applyPlaces();
        return;
      } on PlacesException {
        // Fall through to the built-in list with a visible note.
      } on FormatException {
        // Fall through to the built-in list with a visible note.
      }
      final parsed = parsePlaces(bundledText);
      _basePlaces = parsed;
      _basePlacesSource =
          'Pack places list rejected. Built-in list, ${parsed.length} places.';
      _applyPlaces();
      return;
    }
    final parsed = parsePlaces(bundledText);
    _basePlaces = parsed;
    _basePlacesSource = 'Built-in places list, ${parsed.length} places.';
    _applyPlaces();
  }

  List<Place> _basePlaces = <Place>[];
  String _basePlacesSource = '';
  List<Place> _worldPlaces = <Place>[];

  /// Adds the worldwide GeoNames places bundled with the app to the places list.
  void loadWorldPlaces(List<Place> world) {
    _worldPlaces = world;
    _applyPlaces();
  }

  void _applyPlaces() {
    if (_basePlaces.isEmpty && _worldPlaces.isEmpty) {
      return;
    }
    final merged = mergePlaces(_basePlaces, _worldPlaces);
    final source = _worldPlaces.isEmpty
        ? _basePlacesSource
        : '${_basePlacesSource.isEmpty ? 'Offline places.' : _basePlacesSource.replaceFirst(RegExp(r', \d+ places\.$'), '.')} With worldwide places from GeoNames: ${merged.length} places, offline.';
    below.usePlaces(merged, source);
  }

  void setFlightPlan(
      String origin, String destination, String takeoff, String minutes,
      {DateTime? nowLocal}) {
    final before = below.plan;
    flightPlanStatus = below.setPlan(
        origin, destination, takeoff, minutes, nowLocal ?? DateTime.now());
    if (!identical(before, below.plan)) {
      _persistFlightPlan();
    }
  }

  void clearFlightPlan() {
    below.clearPlan();
    flightPlanStatus = 'Flight plan cleared.';
    final dir = storeDir;
    if (dir == null) {
      return;
    }
    final file = File('${dir.path}${Platform.pathSeparator}flightplan.avs');
    if (file.existsSync()) {
      file.deleteSync();
    }
  }

  void _persistFlightPlan() {
    final dir = storeDir;
    final current = below.plan;
    if (dir == null || current == null) {
      return;
    }
    dir.createSync(recursive: true);
    final payload =
        Uint8List.fromList(utf8.encode(jsonEncode(current.toJson())));
    final nonce = _nonce();
    final sealed = seal(
        key, nonce, Uint8List.fromList(utf8.encode('flightplan')), payload);
    final file = File('${dir.path}${Platform.pathSeparator}flightplan.avs');
    final tmp = File('${file.path}.tmp');
    final out = BytesBuilder(copy: false);
    out.add(nonce);
    out.add(sealed);
    tmp.writeAsBytesSync(out.takeBytes(), flush: true);
    if (file.existsSync()) {
      file.deleteSync();
    }
    tmp.renameSync(file.path);
  }

  void restoreFlightPlan() {
    final dir = storeDir;
    if (dir == null) {
      return;
    }
    final file = File('${dir.path}${Platform.pathSeparator}flightplan.avs');
    if (!file.existsSync()) {
      return;
    }
    try {
      final bytes = file.readAsBytesSync();
      if (bytes.length < 12 + 16) {
        throw StateError('flight plan file too short');
      }
      final plain = open(
        key,
        Uint8List.fromList(bytes.sublist(0, 12)),
        Uint8List.fromList(utf8.encode('flightplan')),
        Uint8List.fromList(bytes.sublist(12)),
      );
      final restored = FlightPlan.fromJson(jsonDecode(utf8.decode(plain)));
      if (restored == null) {
        throw const FormatException('flight plan rejected');
      }
      below.plan = restored;
      flightPlanStatus =
          'Flight plan restored: ${restored.origin} to ${restored.destination}, ${restored.minutes} minutes.';
    } catch (_) {
      below.plan = null;
      flightPlanStatus = 'Stored flight plan could not be opened.';
    }
  }

  void _persistSamples() {
    final dir = storeDir;
    if (dir == null) {
      return;
    }
    dir.createSync(recursive: true);
    final payload = utf8.encode(
      jsonEncode(
        observedSamples
            .map(
              (sample) => <String, Object?>{
                'lat': sample.latitude,
                'lon': sample.longitude,
                'accuracy': sample.accuracyM,
                'time': sample.timestamp.toUtc().toIso8601String(),
                'source': sample.sourceKind,
              },
            )
            .toList(),
      ),
    );
    final nonce = _nonce();
    final sealed = seal(key, nonce, Uint8List.fromList(utf8.encode('samples')),
        Uint8List.fromList(payload));
    final file = File('${dir.path}${Platform.pathSeparator}samples.avs');
    final tmp = File('${file.path}.tmp');
    final out = BytesBuilder(copy: false);
    out.add(nonce);
    out.add(sealed);
    tmp.writeAsBytesSync(out.takeBytes(), flush: true);
    if (file.existsSync()) {
      file.deleteSync();
    }
    tmp.renameSync(file.path);
  }

  List<ObservedSample> readPersistedSamples(Uint8List fileKey) {
    final dir = storeDir;
    if (dir == null) {
      return <ObservedSample>[];
    }
    final file = File('${dir.path}${Platform.pathSeparator}samples.avs');
    if (!file.existsSync()) {
      return <ObservedSample>[];
    }
    final bytes = file.readAsBytesSync();
    if (bytes.length < 12 + 16) {
      throw StateError('samples file too short');
    }
    final nonce = Uint8List.fromList(bytes.sublist(0, 12));
    final plain = open(
      fileKey,
      nonce,
      Uint8List.fromList(utf8.encode('samples')),
      Uint8List.fromList(bytes.sublist(12)),
    );
    final decoded = jsonDecode(utf8.decode(plain));
    if (decoded is! List) {
      throw const FormatException('samples rejected');
    }
    final restored = <ObservedSample>[];
    for (final item in decoded) {
      if (item is! Map) {
        throw const FormatException('samples rejected');
      }
      final lat = item['lat'];
      final lon = item['lon'];
      final accuracy = item['accuracy'];
      final time = item['time'];
      if (lat is! num || lon is! num || accuracy is! num || time is! String) {
        throw const FormatException('samples rejected');
      }
      if (!validCoord(lat.toDouble(), lon.toDouble()) || accuracy < 0) {
        throw const FormatException('samples rejected');
      }
      final source = item['source'];
      final sourceKind = source == 'device' ? 'device' : 'entered';
      restored.add(
        ObservedSample(
          latitude: lat.toDouble(),
          longitude: lon.toDouble(),
          accuracyM: accuracy.toDouble(),
          timestamp: DateTime.parse(time).toUtc(),
          sourceKind: sourceKind,
        ),
      );
    }
    return restored;
  }

  void restoreSamples() {
    final dir = storeDir;
    if (dir == null) {
      return;
    }
    final file = File('${dir.path}${Platform.pathSeparator}samples.avs');
    if (!file.existsSync()) {
      return;
    }
    try {
      final restored = readPersistedSamples(key);
      observedSamples
        ..clear()
        ..addAll(restored);
      if (observedSamples.isNotEmpty) {
        observedStatus = 'Observed samples restored.';
      }
    } catch (_) {
      observedSamples.clear();
      observedStatus = 'Stored observed samples could not be opened.';
    }
  }

  void _persistRooms() {
    final dir = storeDir;
    if (dir == null) {
      return;
    }
    dir.createSync(recursive: true);
    final payload = utf8.encode(
      jsonEncode(<String, Object?>{
        'nearby': nearby?.toJson(),
        'persistent': persistent?.toJson(),
      }),
    );
    final nonce = _nonce();
    final sealed = seal(key, nonce, Uint8List.fromList(utf8.encode('rooms')),
        Uint8List.fromList(payload));
    final file = File('${dir.path}${Platform.pathSeparator}rooms.avs');
    final tmp = File('${file.path}.tmp');
    final out = BytesBuilder(copy: false);
    out.add(nonce);
    out.add(sealed);
    tmp.writeAsBytesSync(out.takeBytes(), flush: true);
    if (file.existsSync()) {
      file.deleteSync();
    }
    tmp.renameSync(file.path);
  }

  Map<String, Object?> readPersistedRooms(Uint8List fileKey) {
    final dir = storeDir;
    if (dir == null) {
      return <String, Object?>{};
    }
    final file = File('${dir.path}${Platform.pathSeparator}rooms.avs');
    if (!file.existsSync()) {
      return <String, Object?>{};
    }
    final bytes = file.readAsBytesSync();
    if (bytes.length < 12 + 16) {
      throw StateError('rooms file too short');
    }
    final nonce = Uint8List.fromList(bytes.sublist(0, 12));
    final plain = open(
      fileKey,
      nonce,
      Uint8List.fromList(utf8.encode('rooms')),
      Uint8List.fromList(bytes.sublist(12)),
    );
    final decoded = jsonDecode(utf8.decode(plain));
    if (decoded is! Map) {
      throw const FormatException('rooms state rejected');
    }
    return decoded.map((key, value) => MapEntry(key.toString(), value));
  }

  void restoreRooms() {
    final dir = storeDir;
    if (dir == null) {
      return;
    }
    final file = File('${dir.path}${Platform.pathSeparator}rooms.avs');
    if (!file.existsSync()) {
      return;
    }
    try {
      final decoded = readPersistedRooms(key);
      final nearbyJson = decoded['nearby'];
      if (nearbyJson is Map) {
        nearby = NearbyRoom.fromJson(
            nearbyJson.map((key, value) => MapEntry(key.toString(), value)));
        final room = nearby!;
        if (room.closed) {
          roomStatus =
              'Nearby room restored. Room is closed. Epoch ${room.epoch}. Members ${room.members}.';
        } else if (room.canSend) {
          roomStatus =
              'Nearby room restored. Epoch ${room.epoch}. Members ${room.members}.';
        } else {
          roomStatus =
              'Nearby room restored. Send is frozen. Epoch ${room.epoch}. Members ${room.members}.';
        }
      }
      final persistentJson = decoded['persistent'];
      if (persistentJson is Map) {
        persistent = PersistentRoom.fromJson(
          persistentJson.map((key, value) => MapEntry(key.toString(), value)),
        );
        persistentStatus = persistent!.stopped
            ? 'Persistent room restored. Session is stopped. Epoch ${persistent!.epoch}.'
            : 'Persistent room restored. Epoch ${persistent!.epoch}.';
      }
    } catch (_) {
      nearby = null;
      persistent = null;
      roomStatus = 'Stored rooms could not be opened.';
      persistentStatus = 'Stored rooms could not be opened.';
    }
  }

  void _persist() {
    final dir = storeDir;
    if (dir == null) {
      return;
    }
    dir.createSync(recursive: true);
    final payload = utf8.encode(
        drafts.map((d) => base64Encode(utf8.encode(d.text))).join('\n'));
    final nonce = _nonce();
    final sealed = seal(key, nonce, Uint8List.fromList(utf8.encode('drafts')),
        Uint8List.fromList(payload));
    final file = File('${dir.path}${Platform.pathSeparator}drafts.avs');
    final tmp = File('${file.path}.tmp');
    final out = BytesBuilder(copy: false);
    out.add(nonce);
    out.add(sealed);
    tmp.writeAsBytesSync(out.takeBytes(), flush: true);
    if (file.existsSync()) {
      file.deleteSync();
    }
    tmp.renameSync(file.path);
  }

  List<String> readPersisted(Uint8List fileKey) {
    final dir = storeDir;
    if (dir == null) {
      return <String>[];
    }
    final file = File('${dir.path}${Platform.pathSeparator}drafts.avs');
    if (!file.existsSync()) {
      return <String>[];
    }
    final bytes = file.readAsBytesSync();
    final nonce = Uint8List.fromList(bytes.sublist(0, 12));
    final plain = open(
      fileKey,
      nonce,
      Uint8List.fromList(utf8.encode('drafts')),
      Uint8List.fromList(bytes.sublist(12)),
    );
    final text = utf8.decode(plain);
    if (text.isEmpty) {
      return <String>[];
    }
    return text
        .split('\n')
        .where((line) => line.isNotEmpty)
        .map((line) => utf8.decode(base64Decode(line)))
        .toList();
  }
}
