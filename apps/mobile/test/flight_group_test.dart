import 'dart:io';

import 'package:aeroverse/cabin_session.dart';
import 'package:aeroverse/chat_ui.dart';
import 'package:aeroverse/flight_group.dart';
import 'package:aeroverse/flight_group_page.dart';
import 'package:aeroverse/main.dart';
import 'package:aeroverse/radio_policy.dart';
import 'package:aeroverse/qr_invite.dart';
import 'package:aeroverse/relay_protocol.dart';
import 'package:aeroverse/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const code = 'ABCD-EFGH-JKLM';

  Directory tempDir(String name) {
    final dir = Directory.systemTemp.createTempSync(name);
    addTearDown(() => dir.deleteSync(recursive: true));
    return dir;
  }

  test('flight group name uses the normalized flight number and the flight date', () {
    expect(normalizeFlightNumber(' ai 101 '), 'AI101');
    expect(flightGroupName('ai 101', DateTime(2026, 12, 22)), 'Flight AI101 on 2026-12-22');
    expect(flightGroupName('AI101', DateTime(2026, 12, 22)), flightGroupName('AI 101', DateTime(2026, 12, 22)));
    expect(isFlightGroupName('Flight AI101 on 2026-12-22'), isTrue);
    expect(isFlightGroupName('Flight AI101 on 2026-02-30'), isFalse);
    expect(isFlightGroupName('Chat with Ankit Kumar'), isFalse);
    expect(flightNumberProblem(''), 'Enter the flight number, for example AI 101.');
    expect(flightNumberProblem('flight'), 'Enter a flight number such as AI 101.');
    expect(flightNumberProblem('6E 234'), isNull);
    expect(parseFlightDate('2026-02-30'), isNull);
    expect(parseFlightDate('22-12-2026'), isNull);
    expect(parseFlightDate('2026-12-22'), DateTime(2026, 12, 22));
  });

  test('the same flight number, date, and code join the same group on two devices', () async {
    final first = CabinSession(storeDir: tempDir('aeroverse-flight-a'))..restore();
    final second = CabinSession(storeDir: tempDir('aeroverse-flight-b'))..restore();
    first.acceptGuidelines();
    second.acceptGuidelines();

    final a = await first.joinFlightGroup('AI 101', '2026-12-22', code);
    final b = await second.joinFlightGroup('ai101', '2026-12-22', 'abcdefghjklm');
    expect(a, isNotNull);
    expect(b, isNotNull);
    expect(a!.name, 'Flight AI101 on 2026-12-22');
    expect(a.roomHex, b!.roomHex);
    expect(hexOf(a.key), hexOf(b.key));
    expect(first.relay.isDirectRoom(a.roomHex), isFalse);
    expect(first.chats.byId(a.chatId)!.kind, 'group');
    expect(first.chats.byId(a.chatId)!.title, 'Flight AI101 on 2026-12-22');

    final invite = parseQrInvite(roomQrPayload(a, direct: false))!;
    expect(invite.kind, 'group');
    final third = CabinSession(storeDir: tempDir('aeroverse-flight-c'))..restore();
    third.acceptGuidelines();
    final c = await third.joinFromQr(invite);
    expect(c!.roomHex, a.roomHex);

    expect(first.relay.enabled, isTrue);
    expect(first.selectedTransport, Transport.wifiLocal);
    expect(first.policy.allows(Transport.wifiLocal), isTrue);

    await first.relay.disposeEngine();
    await second.relay.disposeEngine();
    await third.relay.disposeEngine();
  });

  test('a different date or a different code opens a different flight group', () async {
    final session = CabinSession(storeDir: tempDir('aeroverse-flight-diff'))..restore();
    session.acceptGuidelines();
    final a = await session.joinFlightGroup('AI 101', '2026-12-22', code);
    final otherDate = await session.joinFlightGroup('AI 101', '2026-12-23', code);
    final otherCode = await session.joinFlightGroup('AI 101', '2026-12-22', 'QRST-UVWX-YZ23');
    expect({a!.roomHex, otherDate!.roomHex, otherCode!.roomHex}, hasLength(3));
    expect(otherDate.name, 'Flight AI101 on 2026-12-23');

    final again = await session.joinFlightGroup('AI101', '2026-12-22', code);
    expect(again!.roomHex, a.roomHex);
    expect(session.relay.rooms, hasLength(3));
    expect(session.relay.status, startsWith('Already joined Flight AI101 on 2026-12-22.'));
    await session.relay.disposeEngine();
  });

  test('flight group chat rejects invalid input and requires accepted guidelines', () async {
    final session = CabinSession(storeDir: tempDir('aeroverse-flight-invalid'))..restore();
    expect(await session.joinFlightGroup('AI 101', '2026-12-22', code), isNull);
    expect(session.relay.status, 'Accept the safety guidelines before joining a flight group chat.');

    session.acceptGuidelines();
    expect(await session.joinFlightGroup('', '2026-12-22', code), isNull);
    expect(session.relay.status, 'Enter the flight number, for example AI 101.');
    expect(await session.joinFlightGroup('AI 101', '2026-13-01', code), isNull);
    expect(session.relay.status, 'Enter the flight date as YYYY-MM-DD, for example 2026-12-22.');
    expect(await session.joinFlightGroup('AI 101', '2026-12-22', 'AI101'), isNull);
    expect(session.relay.status, contains('at least 12 characters'));
    expect(session.relay.rooms, isEmpty);

    session.declineGuidelines();
    expect(await session.joinFlightGroup('AI 101', '2026-12-22', code), isNull);
    expect(session.relay.rooms, isEmpty);
    await session.relay.disposeEngine();
  });

  testWidgets('flight group chat page joins the group from the profile flight number and shows its QR code', (tester) async {
    tester.view.physicalSize = const Size(1080, 2600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final dir = Directory.systemTemp.createTempSync('aeroverse-flight-page');
    addTearDown(() => dir.deleteSync(recursive: true));
    final session = CabinSession(storeDir: dir)..restore();
    session.acceptGuidelines();
    session.profile.flightNumber = 'AI 101';

    await tester.pumpWidget(MaterialApp(
      theme: AeroTheme.light(),
      home: FlightGroupPage(session: session, today: DateTime(2026, 12, 22)),
    ));
    expect(find.text('Flight group chat'), findsOneWidget);
    expect(find.widgetWithText(TextField, 'AI 101'), findsOneWidget);
    expect(find.widgetWithText(TextField, '2026-12-22'), findsOneWidget);
    expect(find.text('Group name: Flight AI101 on 2026-12-22'), findsOneWidget);
    expect(find.text('No flight group chats joined.'), findsOneWidget);

    await tester.tap(find.text('Create room code'));
    await tester.pump();
    await tester.tap(find.text('Join flight group chat'));
    for (var i = 0; i < 100 && find.text('Joining').evaluate().isNotEmpty; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
      await tester.pump(const Duration(milliseconds: 100));
    }

    expect(session.relay.rooms.single.name, 'Flight AI101 on 2026-12-22');
    expect(session.relay.rooms.single.name, 'Flight AI101 on 2026-12-22');
    await tester.scrollUntilVisible(find.textContaining('Joined Flight AI101 on 2026-12-22.'), 200,
        scrollable: find.byType(Scrollable).first);
    expect(find.textContaining('Joined Flight AI101 on 2026-12-22.'), findsOneWidget);
    expect(find.text('Show group QR code'), findsOneWidget);
    expect(find.text('Open flight group chat'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('Group chat, room code ${session.relay.rooms.single.code}'), 200,
        scrollable: find.byType(Scrollable).first);
    expect(find.text('Group chat, room code ${session.relay.rooms.single.code}'), findsOneWidget);
    expect(find.text('No flight group chats joined.'), findsNothing);
    await tester.scrollUntilVisible(find.text('Show group QR code'), -200, scrollable: find.byType(Scrollable).first);

    await tester.tap(find.text('Show group QR code'));
    await tester.pumpAndSettle();
    expect(find.text('QR code for Flight AI101 on 2026-12-22'), findsOneWidget);
    expect(find.text('Room code: ${session.relay.rooms.single.code}'), findsOneWidget);
    await tester.tap(find.text('Close'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Open flight group chat'));
    await tester.pumpAndSettle();
    expect(find.byType(ChatThreadPage), findsOneWidget);
    expect(find.text('Flight AI101 on 2026-12-22'), findsWidgets);
    await tester.runAsync(() => session.relay.disposeEngine());
  });

  testWidgets('New chat offers Flight group chat and opens its page', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final session = CabinSession();
    session.acceptGuidelines();
    await tester.pumpWidget(AeroVerseApp(session: session));
    await tester.pumpAndSettle();
    await tester.tap(find.text('New chat'));
    await tester.pumpAndSettle();
    expect(find.text('Flight group chat'), findsOneWidget);
    await tester.tap(find.text('Flight group chat'));
    await tester.pumpAndSettle();
    expect(find.text('Chat name'), findsNothing);
    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();
    expect(find.byType(FlightGroupPage), findsOneWidget);
    expect(find.text('Join flight group chat'), findsOneWidget);
    await tester.runAsync(() => session.relay.disposeEngine());
  });
}
