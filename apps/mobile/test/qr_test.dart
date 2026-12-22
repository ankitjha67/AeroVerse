import 'dart:convert';
import 'dart:io';

import 'package:aeroverse/cabin_session.dart';
import 'package:aeroverse/profile_page.dart';
import 'package:aeroverse/qr_invite.dart';
import 'package:aeroverse/qr_page.dart';
import 'package:aeroverse/relay_page.dart';
import 'package:aeroverse/relay_protocol.dart';
import 'package:aeroverse/safety.dart';
import 'package:aeroverse/theme.dart';
import 'package:aeroverse/user_profile.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qr_flutter/qr_flutter.dart';

void main() {
  const code = 'ABCD-EFGH-JKLM';

  test('room QR code carries the room name, code, and conversation type', () {
    final room = RelayRoom.derive('Cabin crew', code, 'chat');
    final stored = RelayRoom(name: room.name, roomId: room.roomId, key: room.key, chatId: room.chatId, code: normalizeRoomCode(code));
    final invite = parseQrInvite(roomQrPayload(stored, direct: false))!;
    expect(invite.personal, isFalse);
    expect(invite.roomName, 'Cabin crew');
    expect(invite.code, 'ABCDEFGHJKLM');
    expect(invite.kind, 'group');
    expect(parseQrInvite(roomQrPayload(stored, direct: true))!.kind, 'direct');

    expect(parseQrInvite('https://example.com'), isNull);
    expect(parseQrInvite('AVROOM1\nnot json'), isNull);
    expect(parseQrInvite('AVROOM1\n${jsonEncode({'n': 'Cabin crew', 'c': 'ABCD', 'k': 'group'})}'), isNull);
    expect(parseQrInvite('AVROOM1\n${jsonEncode({'n': 'Cabin crew', 'c': code, 'k': 'other'})}'), isNull);
    expect(parseQrInvite('AVROOM9\n${jsonEncode({'n': 'Cabin crew', 'c': code, 'k': 'group'})}'), isNull);
  });

  test('room code is kept with the joined room and restored', () {
    final dir = Directory.systemTemp.createTempSync('aeroverse-qr-room');
    addTearDown(() => dir.deleteSync(recursive: true));
    final session = CabinSession(storeDir: dir)..restore();
    session.acceptGuidelines();
    final room = session.joinRelayRoom('Cabin crew', code)!;
    expect(room.code, 'ABCDEFGHJKLM');

    final restored = CabinSession(storeDir: dir)..restore();
    expect(restored.relay.rooms.single.code, 'ABCDEFGHJKLM');

    final legacy = RelayRoom.fromJson(<String, Object?>{
      'name': 'Old room',
      'roomId': room.roomHex,
      'key': hexOf(room.key),
      'chatId': 'chat',
    });
    expect(legacy.code, isEmpty);
  });

  test('personal QR code creates an individual conversation and is restored', () async {
    final dir = Directory.systemTemp.createTempSync('aeroverse-qr-person');
    addTearDown(() => dir.deleteSync(recursive: true));
    final session = CabinSession(storeDir: dir)..restore();
    expect(await session.preparePersonalQr(), isNull);
    expect(session.profileStatus, 'Save your profile with a name before showing your personal QR code.');

    session.saveProfile(UserProfile(name: 'Asha', seat: '12A'));
    expect(await session.preparePersonalQr(), isNull);
    expect(session.profileStatus, contains('Accept the safety guidelines'));

    session.acceptGuidelines();
    final invite = (await session.preparePersonalQr())!;
    expect(invite.personal, isTrue);
    expect(invite.personName, 'Asha');
    expect(invite.roomName, 'Chat with Asha');
    expect(invite.publicKey, session.relay.signingPublicKeyHex);
    expect(roomCodeProblem(invite.code), isNull);

    final room = session.relay.rooms.singleWhere((item) => item.name == 'Chat with Asha');
    expect(session.relay.isDirectRoom(room.roomHex), isTrue);
    expect(room.code, invite.code);

    final parsed = parseQrInvite(invite.encode())!;
    expect(parsed.code, invite.code);
    expect(parsed.publicKey, invite.publicKey);
    expect(parsed.fingerprint, invite.fingerprint);

    final again = (await session.preparePersonalQr())!;
    expect(again.code, invite.code);

    final restored = CabinSession(storeDir: dir)..restore();
    expect(restored.personalInvite!.code, invite.code);
    expect(restored.personalInvite!.publicKey, invite.publicKey);

    final renewed = (await session.preparePersonalQr(renew: true))!;
    expect(renewed.code, isNot(invite.code));

    session.clearProfile();
    expect(session.personalInvite, isNull);
  });

  test('another device joins the individual conversation from a personal QR code', () async {
    final owner = CabinSession()..acceptGuidelines();
    owner.saveProfile(UserProfile(name: 'Asha'));
    final invite = (await owner.preparePersonalQr())!;

    final scanner = CabinSession();
    expect(await scanner.joinFromQr(parseQrInvite(invite.encode())!), isNull);
    expect(scanner.relay.status, 'Accept the safety guidelines before joining a conversation.');

    scanner.acceptGuidelines();
    final room = (await scanner.joinFromQr(parseQrInvite(invite.encode())!))!;
    expect(room.name, 'Chat with Asha');
    expect(scanner.relay.isDirectRoom(room.roomHex), isTrue);
    expect(room.roomHex, owner.relay.rooms.single.roomHex);
  });

  test('shared card includes the personal QR code and ignores a code from a different signing key', () async {
    final session = CabinSession()..acceptGuidelines();
    session.saveProfile(UserProfile(name: 'Asha', seat: '12A', privateNote: 'private'));
    final room = session.joinRelayRoom('Seat friends', code)!;
    final invite = (await session.preparePersonalQr())!;
    final message = session.shareProfileCard(room.roomHex)!;
    expect(message.text, isNot(contains('private')));
    expect(parseProfileCard(message.text)!.name, 'Asha');
    expect(personalInviteFromCard(message.text)!.code, invite.code);

    final matching = MessageSender(
      senderId: invite.senderId,
      senderName: 'Asha',
      roomId: room.roomHex,
      publicKey: invite.publicKey,
      signature: '00',
      signedBytes: '',
      signedText: message.text,
      relayMessageId: '1',
      signatureVerified: true,
    );
    expect(verifiedPersonalInvite(message.text, matching)!.code, invite.code);

    final otherKey = MessageSender(
      senderId: 'aa',
      senderName: 'Asha',
      roomId: room.roomHex,
      publicKey: '11' * 32,
      signature: '00',
      signedBytes: '',
      signedText: message.text,
      relayMessageId: '1',
      signatureVerified: true,
    );
    expect(verifiedPersonalInvite(message.text, otherKey), isNull);
    expect(verifiedPersonalInvite(message.text, null), isNull);
  });

  testWidgets('joined room offers its QR code and the relay page offers scanning', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.5;
    addTearDown(tester.view.reset);
    final session = CabinSession()..acceptGuidelines();
    session.joinRelayRoom('Cabin crew', code);
    await tester.pumpWidget(MaterialApp(theme: AeroTheme.light(), home: RelayPage(session: session)));
    await tester.pumpAndSettle();

    await tester.scrollUntilVisible(find.text('Scan QR code'), 200, scrollable: find.byType(Scrollable).first);
    expect(find.text('Scan QR code'), findsOneWidget);
    await tester.scrollUntilVisible(find.byTooltip('Show QR code'), 200, scrollable: find.byType(Scrollable).first);
    await tester.tap(find.byTooltip('Show QR code'));
    await tester.pumpAndSettle();
    expect(find.text('QR code for Cabin crew'), findsOneWidget);
    expect(find.byType(QrImageView), findsOneWidget);
    expect(find.text('Room code: ABCDEFGHJKLM'), findsOneWidget);
    expect(
      tester.widgetList<QrCodeView>(find.byType(QrCodeView)).map((view) => view.label),
      contains('QR code for room Cabin crew'),
    );
  });

  testWidgets('user card shows the personal QR code', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.5;
    addTearDown(tester.view.reset);
    final session = CabinSession()..acceptGuidelines();
    session.saveProfile(UserProfile(name: 'Asha', seat: '12A'));
    await tester.pumpWidget(MaterialApp(theme: AeroTheme.light(), home: ProfilePage(session: session)));
    await tester.pumpAndSettle();

    expect(find.text('Show my personal QR code'), findsOneWidget);
    expect(find.text('Scan QR code'), findsOneWidget);
    await tester.tap(find.text('Show my personal QR code'));
    await tester.pumpAndSettle();

    expect(session.personalInvite, isNotNull);
    expect(find.byType(Dialog), findsOneWidget);
    expect(find.text('Personal QR code for Asha'), findsOneWidget);
    expect(find.byType(QrImageView), findsNWidgets(2));
    await tester.tap(find.text('Close'));
    await tester.pumpAndSettle();
    expect(find.byType(Dialog), findsNothing);
    expect(find.byType(QrImageView), findsOneWidget);
    expect(find.byType(PersonalQrOnCard), findsOneWidget);
    expect(find.textContaining('Personal QR code. Key fingerprint:'), findsOneWidget);
    expect(find.text('Create new personal QR code'), findsOneWidget);
  });

  testWidgets('personal QR button explains a missing name beside the button and focuses the name field', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.5;
    addTearDown(tester.view.reset);
    final session = CabinSession()..acceptGuidelines();
    await tester.pumpWidget(MaterialApp(theme: AeroTheme.light(), home: ProfilePage(session: session)));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Show my personal QR code'));
    await tester.pumpAndSettle();

    expect(session.personalInvite, isNull);
    expect(find.text('Add your name first'), findsOneWidget);
    expect(
      find.text('Your personal QR code uses the name shown on your card. Enter that name, then tap Show my personal QR code.'),
      findsOneWidget,
    );
    await tester.tap(find.text('Enter name'));
    await tester.pumpAndSettle();
    final nameField = tester.widget<TextField>(
      find.byWidgetPredicate((widget) => widget is TextField && widget.decoration?.labelText == 'Name shown on your card'),
    );
    expect(nameField.focusNode?.hasFocus, isTrue);

    await tester.enterText(
      find.byWidgetPredicate((widget) => widget is TextField && widget.decoration?.labelText == 'Name shown on your card'),
      'Meera',
    );
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('Show my personal QR code'),
      -200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.ensureVisible(find.text('Show my personal QR code'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Show my personal QR code'));
    await tester.pumpAndSettle();
    expect(find.byType(Dialog), findsOneWidget);
    expect(find.text('Personal QR code for Meera'), findsOneWidget);
    expect(session.personalInvite?.personName, 'Meera');
  });

  test('QR view is available for a personal invitation', () {
    const view = QrCodeView(data: 'AVUSER1', label: 'Personal QR code');
    expect(view.label, 'Personal QR code');
  });
}
