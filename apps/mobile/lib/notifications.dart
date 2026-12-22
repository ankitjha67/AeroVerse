import 'package:flutter/services.dart';

const MethodChannel notificationChannel = MethodChannel('in.aeroverse.aeroverse/notifications');

/// Notification sounds bundled with the Android app.
const Map<String, String> notificationSounds = <String, String>{
  'chime': 'Chime',
  'bell': 'Bell',
  'soft': 'Soft',
  'off': 'Off',
};

class NotificationSettings {
  NotificationSettings({
    this.notificationsEnabled = true,
    this.sound = 'chime',
    this.showPreview = false,
  });

  bool notificationsEnabled;
  String sound;

  /// When false, the notification shows the sender and says that a new message arrived, without the message text.
  bool showPreview;

  String get soundLabel => notificationSounds[sound] ?? notificationSounds['chime']!;

  Map<String, Object?> toJson() => <String, Object?>{
        'notificationsEnabled': notificationsEnabled,
        'sound': sound,
        'showPreview': showPreview,
      };

  static NotificationSettings fromJson(Object? json) {
    final settings = NotificationSettings();
    if (json is! Map) {
      return settings;
    }
    if (json['notificationsEnabled'] is bool) {
      settings.notificationsEnabled = json['notificationsEnabled'] as bool;
    }
    final sound = json['sound'];
    if (sound is String && notificationSounds.containsKey(sound)) {
      settings.sound = sound;
    }
    if (json['showPreview'] is bool) {
      settings.showPreview = json['showPreview'] as bool;
    }
    return settings;
  }
}

/// Calls the Android notification and sound support. On platforms without it, calls do nothing.
class MessageNotifications {
  MessageNotifications({MethodChannel? channel}) : _channel = channel ?? notificationChannel;

  final MethodChannel _channel;

  Future<T?> _call<T>(String method, [Map<String, Object?>? arguments]) async {
    try {
      return await _channel.invokeMethod<T>(method, arguments);
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
  }

  Future<bool> hasPermission() async => await _call<bool>('hasPermission') ?? false;

  Future<bool> requestPermission() async => await _call<bool>('requestPermission') ?? false;

  Future<void> playSound(String sound) async {
    if (sound == 'off' || !notificationSounds.containsKey(sound)) {
      return;
    }
    await _call<bool>('playSound', <String, Object?>{'sound': sound});
  }

  /// Shows a notification for a received message. Returns true when Android posted it.
  Future<bool> show({
    required int id,
    required String title,
    required String body,
    required String sound,
    required String chatId,
  }) async {
    return await _call<bool>('show', <String, Object?>{
          'id': id,
          'title': title,
          'body': body,
          'sound': sound,
          'chatId': chatId,
        }) ??
        false;
  }

  /// Shows a chat request notification with Accept and Decline actions.
  Future<bool> showChatRequest({
    required int id,
    required String title,
    required String body,
    required String sound,
    required String roomHex,
    required String senderId,
  }) async {
    return await _call<bool>('showChatRequest', <String, Object?>{
          'id': id,
          'title': title,
          'body': body,
          'sound': sound,
          'roomHex': roomHex,
          'senderId': senderId,
        }) ??
        false;
  }

  /// Returns and clears an Accept or Decline chosen from a chat request notification.
  Future<Map<String, String>?> takeRequestAction() async {
    final value = await _call<Map<Object?, Object?>>('takeRequestAction');
    if (value == null) {
      return null;
    }
    final action = value['action'];
    final roomHex = value['roomHex'];
    final senderId = value['senderId'];
    if (action is! String || roomHex is! String || senderId is! String) {
      return null;
    }
    return <String, String>{'action': action, 'roomHex': roomHex, 'senderId': senderId};
  }

  Future<void> openSystemSettings() async {
    await _call<bool>('openSettings');
  }

  /// Lists chat request notifications that Android is currently showing for this app.
  Future<List<Map<String, Object?>>> activeChatRequests() async {
    Object? value;
    try {
      value = await _channel.invokeMethod<Object?>('activeChatRequests');
    } on MissingPluginException {
      return const <Map<String, Object?>>[];
    } on PlatformException {
      return const <Map<String, Object?>>[];
    }
    if (value is! List) {
      return const <Map<String, Object?>>[];
    }
    return value
        .whereType<Map<Object?, Object?>>()
        .map((item) => item.map((key, entry) => MapEntry(key.toString(), entry)))
        .toList();
  }

  Future<void> cancel(int id) async {
    await _call<bool>('cancel', <String, Object?>{'id': id});
  }

  Future<void> cancelTagged(int id, String tag) async {
    await _call<bool>('cancel', <String, Object?>{'id': id, 'tag': tag});
  }
}
