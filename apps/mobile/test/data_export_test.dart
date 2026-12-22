import 'dart:convert';
import 'dart:io';

import 'package:aeroverse/cabin_session.dart';
import 'package:aeroverse/main.dart';
import 'package:aeroverse/safety.dart';
import 'package:aeroverse/safety_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('full export includes conversations, archived chats, signed sender details, and reports', () {
    final dir = Directory.systemTemp.createTempSync('aeroverse-data-export');
    addTearDown(() => dir.deleteSync(recursive: true));
    final session = CabinSession(storeDir: dir)..acceptGuidelines();
    final chat = session.createChat('Family cabin', 'group')!;
    final sent = session.sendChatMessage(chat.id, 'Meet at the gate')!;
    session.messageSenders[sent.id] = MessageSender(
      senderId: 'aabbccdd00112233',
      senderName: 'Seat 14C',
      roomId: '00112233445566778899aabbccddeeff',
      publicKey: '22' * 32,
      signature: '33' * 64,
      signedBytes: 'abcd',
      signedText: 'Meet at the gate',
      relayMessageId: '44556677889900112233445566778899',
      signatureVerified: true,
    );
    final removed = session.sendChatMessage(chat.id, 'Remove this text')!;
    session.deleteChatMessage(chat.id, removed.id);
    final archived = session.createChat('Archived group', 'group')!;
    session.sendChatMessage(archived.id, 'Archived note');
    session.setChatFlag(archived.id, 'archived', true);
    session.reportMessage(chat.id, sent.id, reason: 'Other', details: 'Check this');
    session.blockSender('ffeeddcc00112233', 'Seat 20A');

    final text = session.exportAllData();
    expect(text, contains('AeroVerse data export'));
    expect(text, contains('Uninstalling AeroVerse removes the chats and reports stored inside the app.'));
    expect(text, contains('Chat: Family cabin'));
    expect(text, contains('Meet at the gate'));
    expect(text, contains('Sender device id: aabbccdd00112233'));
    expect(text, contains('Sender signature (Ed25519): ${'33' * 64}'));
    expect(text, contains('(deleted message)'));
    expect(text, isNot(contains('Remove this text')));
    expect(text, contains('Chat: Archived group'));
    expect(text, contains('Archived: Yes'));
    expect(text, contains('Archived note'));
    expect(text, contains('=== Safety report ==='));
    expect(text, contains('Details: Check this'));
    expect(text, contains('Seat 20A, device ffeeddcc00112233'));

    final key = File('${dir.path}${Platform.pathSeparator}store.key');
    if (key.existsSync()) {
      expect(text, isNot(contains(base64Encode(key.readAsBytesSync()))));
      expect(text, isNot(contains(key.readAsBytesSync().map((b) => b.toRadixString(16).padLeft(2, '0')).join())));
    }
  });

  testWidgets('Safety and reports saves all data through the Android save dialog', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.5;
    addTearDown(tester.view.reset);
    final calls = <MethodCall>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('in.aeroverse.aeroverse/files'),
      (call) async {
        calls.add(call);
        final args = call.arguments as Map;
        return <String, Object>{'saved': true, 'name': args['name'] as String};
      },
    );
    addTearDown(() {
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('in.aeroverse.aeroverse/files'),
        null,
      );
    });
    final session = CabinSession()..acceptGuidelines();
    final chat = session.createChat('Cabin group', 'group')!;
    session.sendChatMessage(chat.id, 'Saved before uninstall');
    await tester.pumpWidget(MaterialApp(home: SafetyPage(session: session)));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('Export all chats and reports'), 200, scrollable: find.byType(Scrollable).first);
    expect(find.textContaining('Uninstalling AeroVerse removes the chats, safety reports'), findsOneWidget);
    await tester.ensureVisible(find.text('Export all chats and reports'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Export all chats and reports'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.textContaining('This file stays in the chosen location if AeroVerse is uninstalled.'),
      200,
      scrollable: find.byType(Scrollable).first,
    );

    expect(calls, hasLength(1));
    expect(calls.single.method, 'saveTextFile');
    final args = calls.single.arguments as Map;
    expect(args['name'] as String, startsWith('aeroverse-data-'));
    expect(args['text'] as String, contains('Saved before uninstall'));
    expect(find.textContaining('This file stays in the chosen location if AeroVerse is uninstalled.'), findsOneWidget);
  });

  testWidgets('chat export asks where to save the file', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.5;
    addTearDown(tester.view.reset);
    final calls = <MethodCall>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('in.aeroverse.aeroverse/files'),
      (call) async {
        calls.add(call);
        return <String, Object>{'saved': false};
      },
    );
    addTearDown(() {
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('in.aeroverse.aeroverse/files'),
        null,
      );
    });
    final session = CabinSession()..acceptGuidelines();
    final chat = session.createChat('Export me', 'group')!;
    session.sendChatMessage(chat.id, 'Chat text');
    await tester.pumpWidget(AeroVerseApp(session: session));
    await tester.pumpAndSettle();
    await tester.longPress(find.text('Export me'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Export chat'));
    await tester.pumpAndSettle();
    expect(calls, hasLength(1));
    expect(calls.single.method, 'saveTextFile');
    expect((calls.single.arguments as Map)['text'] as String, contains('Chat text'));
    expect(session.chats.status, 'Chat was not saved.');
  });
}
