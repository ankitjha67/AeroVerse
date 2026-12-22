import 'dart:io';

import 'package:aeroverse/cabin_session.dart';
import 'package:aeroverse/chat_ui.dart';
import 'package:aeroverse/emoji_picker.dart';
import 'package:aeroverse/main.dart';
import 'package:aeroverse/notifications.dart';
import 'package:aeroverse/relay_protocol.dart';
import 'package:aeroverse/settings_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

class _RecordingNotifications extends MessageNotifications {
  final List<String> played = <String>[];
  final List<Map<String, String>> shown = <Map<String, String>>[];
  bool post = true;

  @override
  Future<bool> hasPermission() async => true;

  @override
  Future<bool> requestPermission() async => true;

  @override
  Future<void> playSound(String sound) async {
    if (sound != 'off') {
      played.add(sound);
    }
  }

  @override
  Future<bool> show({
    required int id,
    required String title,
    required String body,
    required String sound,
    required String chatId,
  }) async {
    shown.add(<String, String>{'title': title, 'body': body, 'sound': sound, 'chatId': chatId});
    return post;
  }

  @override
  Future<void> cancel(int id) async {}
}

void useTallSurface(WidgetTester tester) {
  tester.view.physicalSize = const Size(1080, 4200);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

void main() {
  test('emoji is inserted at the cursor and replaces selected text', () {
    final controller = TextEditingController(text: 'Hello there');
    controller.selection = const TextSelection.collapsed(offset: 5);
    insertEmoji(controller, '😀');
    expect(controller.text, 'Hello😀 there');
    expect(controller.selection.baseOffset, 5 + '😀'.length);

    controller.selection = const TextSelection(baseOffset: 0, extentOffset: 5);
    insertEmoji(controller, '👍');
    expect(controller.text, '👍😀 there');
    controller.dispose();
  });

  test('emoji reactions can be saved and removed, and unknown reactions are refused', () {
    final session = CabinSession();
    session.createChat('Emoji chat', 'direct');
    final chat = session.chats.chats.single;
    final message = session.sendChatMessage(chat.id, 'See you at the gate')!;
    session.reactToMessage(chat.id, message.id, '👍');
    expect(message.reaction, '👍');
    session.reactToMessage(chat.id, message.id, '👍');
    expect(message.reaction, isNull);
    session.reactToMessage(chat.id, message.id, 'Thanks');
    expect(message.reaction, 'Thanks');
    session.reactToMessage(chat.id, message.id, 'not a reaction');
    expect(message.reaction, 'Thanks');
    expect(session.chats.status, 'Unknown reaction.');
  });

  test('notification settings are saved encrypted and restored', () {
    final dir = Directory.systemTemp.createTempSync('aeroverse-settings');
    addTearDown(() {
      if (dir.existsSync()) {
        dir.deleteSync(recursive: true);
      }
    });
    final session = CabinSession(storeDir: dir);
    session.notifications.sound = 'bell';
    session.notifications.showPreview = true;
    session.notifications.notificationsEnabled = false;
    session.saveNotificationSettings();

    final raw = File('${dir.path}${Platform.pathSeparator}settings.avs').readAsBytesSync();
    expect(String.fromCharCodes(raw), isNot(contains('bell')));

    final again = CabinSession(storeDir: dir);
    again.restore();
    expect(again.notifications.sound, 'bell');
    expect(again.notifications.showPreview, isTrue);
    expect(again.notifications.notificationsEnabled, isFalse);
  });

  test('unknown saved notification sound falls back to chime', () {
    final restored = NotificationSettings.fromJson(<String, Object?>{'sound': 'missing'});
    expect(restored.sound, 'chime');
  });

  testWidgets('settings page gathers profile, notifications, region, communication, relay, and safety', (tester) async {
    useTallSurface(tester);
    final session = CabinSession();
    session.acceptGuidelines();
    final notifications = _RecordingNotifications();
    session.messageNotifications = notifications;
    await tester.pumpWidget(MaterialApp(home: SettingsPage(session: session)));
    await tester.pumpAndSettle();

    expect(find.text('Settings'), findsOneWidget);
    expect(find.text('Profile and user cards'), findsOneWidget);
    expect(find.text('Message notifications'), findsOneWidget);
    expect(find.text('Notification sound: Chime'), findsOneWidget);
    expect(find.text('Region: India'), findsOneWidget);
    expect(find.text('Use Wi-Fi local'), findsOneWidget);
    expect(find.text('Carrier permits Bluetooth local send'), findsOneWidget);
    expect(find.text('Age in years'), findsOneWidget);
    expect(find.text('Nearby relay'), findsOneWidget);
    expect(find.text('Safety and reports'), findsOneWidget);

    await tester.tap(find.text('Bell'));
    await tester.pumpAndSettle();
    expect(session.notifications.sound, 'bell');
    expect(notifications.played, <String>['bell']);
    expect(find.text('Notification sound: Bell'), findsOneWidget);

    await tester.tap(find.text('Use Wi-Fi local'));
    await tester.pumpAndSettle();
    expect(session.selectedTransport.name, 'wifiLocal');
    expect(find.text('Carrier permits Wi-Fi local send'), findsOneWidget);
  });

  testWidgets('chat home opens Settings from the app bar', (tester) async {
    useTallSurface(tester);
    final session = CabinSession();
    session.acceptGuidelines();
    await tester.pumpWidget(AeroVerseApp(session: session));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Settings'));
    await tester.pumpAndSettle();
    expect(find.text('Message notifications'), findsOneWidget);
  });

  testWidgets('conversation emoji picker inserts an emoji into the message', (tester) async {
    useTallSurface(tester);
    final session = CabinSession();
    session.acceptGuidelines();
    session.createChat('Emoji chat', 'direct');
    final chat = session.chats.chats.single;
    await tester.pumpWidget(MaterialApp(home: ChatThreadPage(session: session, chatId: chat.id)));
    await tester.pumpAndSettle();

    await tester.enterText(find.widgetWithText(TextField, 'Message'), 'Hello');
    await tester.tap(find.byTooltip('Emoji'));
    await tester.pumpAndSettle();
    expect(find.text('Smileys'), findsOneWidget);
    await tester.tap(find.text('😀'));
    await tester.pumpAndSettle();
    expect(find.text('Hello😀'), findsOneWidget);

    await tester.tap(find.text('Travel'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('✈️'));
    await tester.pumpAndSettle();
    expect(find.text('Hello😀✈️'), findsOneWidget);

    await tester.tap(find.byTooltip('Send message'));
    await tester.pumpAndSettle();
    expect(chat.messages.single.text, 'Hello😀✈️');
  });

  testWidgets('message field grows with a longer message and send is an icon button', (tester) async {
    useTallSurface(tester);
    final session = CabinSession();
    session.acceptGuidelines();
    session.createChat('Composer chat', 'direct');
    final chat = session.chats.chats.single;
    await tester.pumpWidget(MaterialApp(home: ChatThreadPage(session: session, chatId: chat.id)));
    await tester.pumpAndSettle();

    expect(find.text('Send message'), findsNothing);
    expect(find.byTooltip('Send message'), findsOneWidget);
    expect(find.byIcon(Icons.send_rounded), findsOneWidget);
    final field = find.widgetWithText(TextField, 'Message');
    final shortHeight = tester.getSize(field).height;
    final shortWidth = tester.getSize(field).width;

    await tester.enterText(field, 'Line one\nLine two\nLine three\nLine four\nLine five\nLine six');
    await tester.pumpAndSettle();
    final longHeight = tester.getSize(find.byType(TextField).last).height;
    expect(longHeight, greaterThan(shortHeight * 2));
    expect(shortWidth, greaterThan(tester.getSize(find.byTooltip('Send message')).width * 4));

    final widget = tester.widget<TextField>(find.byType(TextField).last);
    expect(widget.maxLines, 8);
    expect(widget.minLines, 1);
  });

  testWidgets('message actions offer emoji reactions', (tester) async {
    useTallSurface(tester);
    final session = CabinSession();
    session.acceptGuidelines();
    session.createChat('Emoji chat', 'direct');
    final chat = session.chats.chats.single;
    session.sendChatMessage(chat.id, 'Landing soon');
    await tester.pumpWidget(MaterialApp(home: ChatThreadPage(session: session, chatId: chat.id)));
    await tester.pumpAndSettle();

    await tester.longPress(find.text('Landing soon'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('❤️'));
    await tester.pumpAndSettle();
    expect(chat.messages.single.reaction, '❤️');
    expect(find.text('❤️'), findsOneWidget);
  });

  test('received relay message requests a notification without message text by default', () async {
    final session = CabinSession();
    session.acceptGuidelines();
    final notifications = _RecordingNotifications();
    session.messageNotifications = notifications;
    final room = session.joinRelayRoom('Cabin crew', 'ABCD-EFGH-JKLM')!;
    final sender = RelayEngine(
      localId: Uint8List.fromList(List<int>.filled(16, 7)),
      allowed: () => true,
    );
    sender.displayName = 'Tanya Jha';
    await sender.ensureSigner();
    final frame = RelayFrame(
      roomId: room.roomId,
      messageId: Uint8List.fromList(List<int>.filled(16, 3)),
      senderId: Uint8List.fromList(List<int>.generate(16, (i) => int.parse(sender.localHex.substring(i * 2, i * 2 + 2), radix: 16))),
      hops: 4,
      created: DateTime.now().toUtc().millisecondsSinceEpoch ~/ 1000,
      expires: DateTime.now().toUtc().millisecondsSinceEpoch ~/ 1000 + 600,
      text: 'Gate changed',
      senderName: 'Tanya Jha',
      sentAt: DateTime.now().toUtc(),
    );
    final bytes = await encodeRelayFrame(room, frame, signer: await sender.ensureSigner());
    session.relay.enabled = true;
    await session.relay.receive(bytes);
    await Future<void>.delayed(const Duration(milliseconds: 50));

    expect(notifications.shown, hasLength(1));
    expect(notifications.shown.single['title'], 'Tanya Jha');
    expect(notifications.shown.single['body'], 'New message in Cabin crew');
    expect(notifications.shown.single['sound'], 'chime');

    notifications.post = false;
    session.notifications.showPreview = true;
    final second = RelayFrame(
      roomId: room.roomId,
      messageId: Uint8List.fromList(List<int>.filled(16, 4)),
      senderId: frame.senderId,
      hops: 4,
      created: frame.created,
      expires: frame.expires,
      text: 'Boarding now',
      senderName: 'Tanya Jha',
      sentAt: DateTime.now().toUtc(),
    );
    await session.relay.receive(await encodeRelayFrame(room, second, signer: await sender.ensureSigner()));
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(notifications.shown.last['body'], 'Boarding now');
    expect(notifications.played, <String>['chime']);

    final chat = session.chats.byId(room.chatId)!;
    session.setChatFlag(chat.id, 'muted', true);
    final third = RelayFrame(
      roomId: room.roomId,
      messageId: Uint8List.fromList(List<int>.filled(16, 5)),
      senderId: frame.senderId,
      hops: 4,
      created: frame.created,
      expires: frame.expires,
      text: 'Muted message',
      senderName: 'Tanya Jha',
      sentAt: DateTime.now().toUtc(),
    );
    await session.relay.receive(await encodeRelayFrame(room, third, signer: await sender.ensureSigner()));
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(notifications.shown, hasLength(2));
    await sender.disposeEngine();
    await session.relay.disposeEngine();
  });
}
