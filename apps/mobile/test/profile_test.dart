import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:aeroverse/cabin_session.dart';
import 'package:aeroverse/chat_store.dart';
import 'package:aeroverse/profile_page.dart';
import 'package:aeroverse/profile_photo.dart';
import 'package:aeroverse/theme.dart';
import 'package:aeroverse/user_profile.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('profile card round trips and leaves out the private note', () {
    final profile = UserProfile(
      name: 'Asha',
      bio: 'Flying to Delhi for a conference.',
      seat: '14c',
      flightNumber: 'ai 101',
      origin: 'bom',
      destination: 'del',
      interests: 'Photography, Chess',
      privateNote: 'passport in the blue pouch',
    );
    expect(validateProfile(profile), isNull);
    final encoded = normalizedProfile(profile).encodeCard();
    expect(encoded, isNot(contains('passport')));
    final parsed = parseProfileCard(encoded)!;
    expect(parsed.name, 'Asha');
    expect(parsed.seat, '14C');
    expect(parsed.flightNumber, 'AI 101');
    expect(parsed.route, 'BOM to DEL');
    expect(parsed.privateNote, isEmpty);
    expect(parseProfileCard('Asha: $encoded')!.name, 'Asha');
    expect(parseProfileCard('hello AVCARD1\n{}'), isNull);
    expect(parseProfileCard('AVCARD1\nnot json'), isNull);
  });

  test('profile validation rejects bad seats, flight numbers, and missing names', () {
    expect(validateProfile(UserProfile()), 'Enter the name shown on your card.');
    expect(validateProfile(UserProfile(name: 'Asha', seat: '12Z')), contains('Enter a seat such as 12A'));
    expect(validateProfile(UserProfile(name: 'Asha', seat: '0A')), contains('Enter a seat such as 12A'));
    expect(validateProfile(UserProfile(name: 'Asha', flightNumber: 'flight')), contains('Enter a flight number'));
    expect(validateProfile(UserProfile(name: 'Asha', bio: 'x' * 241)), 'Keep the bio to 240 characters.');
    expect(validateProfile(UserProfile(name: 'Asha', seat: '999K')), isNull);
  });

  test('common interests ignore case and seats sort by row', () {
    final mine = UserProfile(name: 'Me', interests: 'Chess, Music');
    final other = UserProfile(name: 'Other', interests: 'chess, Hiking');
    expect(commonInterests(mine, other), <String>['chess']);
    final seats = <String>['14C', '2A', '', '14A']..sort(compareSeats);
    expect(seats, <String>['2A', '14A', '14C', '']);
  });

  test('profile saves encrypted, restores, and shares only into a joined room', () {
    final dir = Directory.systemTemp.createTempSync('aeroverse-profile');
    addTearDown(() => dir.deleteSync(recursive: true));
    final session = CabinSession(storeDir: dir)..restore();
    expect(
      session.saveProfile(UserProfile(
        name: 'Asha',
        bio: 'Window seat reader',
        seat: '12a',
        privateNote: 'locker code 4411',
      )),
      isTrue,
    );
    expect(session.profile.seat, '12A');
    expect(session.relay.displayName, 'Asha');
    expect(session.shareProfileCard('missing'), isNull);
    expect(session.profileStatus, 'Choose a joined relay room to share your card.');

    session.acceptGuidelines();
    final room = session.joinRelayRoom('Seat friends', 'ABCD-EFGH-JKLM')!;
    final message = session.shareProfileCard(room.roomHex)!;
    expect(parseProfileCard(message.text)!.seat, '12A');
    expect(message.text, isNot(contains('locker code')));
    expect(message.status, 'retained');

    final stored = File('${dir.path}${Platform.pathSeparator}profile.avs').readAsBytesSync();
    expect(utf8.decode(stored, allowMalformed: true), isNot(contains('Asha')));
    expect(utf8.decode(stored, allowMalformed: true), isNot(contains('locker code')));

    final restored = CabinSession(storeDir: dir)..restore();
    expect(restored.profile.name, 'Asha');
    expect(restored.profile.seat, '12A');
    expect(restored.profile.privateNote, 'locker code 4411');

    expect(session.saveProfile(UserProfile(name: 'Asha', seat: '99Z')), isFalse);
    expect(session.profile.seat, '12A');
  });

  test('received cards show the latest card per sender and follow message deletion', () {
    final session = CabinSession();
    session.acceptGuidelines();
    final room = session.joinRelayRoom('Seat friends', 'ABCD-EFGH-JKLM')!;
    final chat = session.chats.byId(room.chatId)!;
    final first = UserProfile(name: 'Kabir', seat: '18B', interests: 'Chess').encodeCard();
    final second = UserProfile(name: 'Kabir', seat: '19D', interests: 'Chess').encodeCard();
    final other = UserProfile(name: 'Meera', seat: '3A').encodeCard();
    chat.messages.addAll([
      ChatMessage(id: 'relay-1', text: first, direction: 'incoming', time: DateTime.utc(2026, 12, 21, 8), status: 'received'),
      ChatMessage(id: 'relay-2', text: other, direction: 'incoming', time: DateTime.utc(2026, 12, 21, 8, 1), status: 'received'),
      ChatMessage(id: 'relay-3', text: second, direction: 'incoming', time: DateTime.utc(2026, 12, 21, 8, 2), status: 'received'),
    ]);
    session.profileSenders['relay-1'] = '${room.roomHex}:aa';
    session.profileSenders['relay-3'] = '${room.roomHex}:aa';
    session.profileSenders['relay-2'] = '${room.roomHex}:bb';

    var cards = session.sharedProfileCards();
    expect(cards.map((card) => '${card.profile.name} ${card.profile.seat}'), <String>['Meera 3A', 'Kabir 19D']);

    session.saveProfile(UserProfile(name: 'Asha', seat: '12A', interests: 'chess'));
    final request = session.requestSeatSwap(cards.last)!;
    expect(request.text, contains('swap my seat 12A for seat 19D'));

    session.deleteChatMessage(chat.id, 'relay-3');
    cards = session.sharedProfileCards();
    expect(cards.map((card) => '${card.profile.name} ${card.profile.seat}'), <String>['Meera 3A', 'Kabir 18B']);

    session.leaveRelayRoom(room);
    expect(session.sharedProfileCards(), isEmpty);
  });

  test('profile photo saves encrypted, restores, rejects invalid data, and clears with the profile', () {
    final dir = Directory.systemTemp.createTempSync('aeroverse-photo');
    addTearDown(() => dir.deleteSync(recursive: true));
    final session = CabinSession(storeDir: dir)..restore();
    final jpeg = Uint8List.fromList(<int>[0xFF, 0xD8, 0xFF, 0xE0, ...utf8.encode('photo-pixels-marker'), 0xFF, 0xD9]);

    expect(session.saveProfilePhoto(Uint8List.fromList(utf8.encode('not an image'))), isFalse);
    expect(session.profileStatus, 'The selected file is not a readable image.');
    expect(session.profilePhoto, isNull);

    expect(session.saveProfilePhoto(jpeg), isTrue);
    expect(session.profileStatus, contains('Profile photo saved on this device.'));
    final stored = File('${dir.path}${Platform.pathSeparator}photo.avs').readAsBytesSync();
    expect(utf8.decode(stored, allowMalformed: true), isNot(contains('photo-pixels-marker')));
    expect(utf8.decode(stored, allowMalformed: true), isNot(contains(base64Encode(jpeg))));

    final restored = CabinSession(storeDir: dir)..restore();
    expect(restored.profilePhoto, jpeg);

    restored.removeProfilePhoto();
    expect(File('${dir.path}${Platform.pathSeparator}photo.avs').existsSync(), isFalse);
    expect((CabinSession(storeDir: dir)..restore()).profilePhoto, isNull);

    restored.saveProfilePhoto(jpeg);
    restored.clearProfile();
    expect(restored.profilePhoto, isNull);
    expect((CabinSession(storeDir: dir)..restore()).profilePhoto, isNull);

    final oversized = Uint8List(profilePhotoMaxBytes + 3)
      ..[0] = 0xFF
      ..[1] = 0xD8
      ..[2] = 0xFF;
    oversized[oversized.length - 2] = 0xFF;
    oversized[oversized.length - 1] = 0xD9;
    expect(session.saveProfilePhoto(oversized), isFalse);
  });

  testWidgets('profile page offers photo upload and shows the saved photo on the card', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final session = CabinSession();
    await tester.pumpWidget(MaterialApp(theme: AeroTheme.light(), home: ProfilePage(session: session)));
    expect(find.text('Upload profile photo'), findsOneWidget);
    expect(find.text('Remove profile photo'), findsNothing);
    expect(find.byType(Image), findsNothing);

    session.profilePhoto = base64Decode(
      '/9j/4AAQSkZJRgABAQAAAQABAAD/2wBDAAgGBgcGBQgHBwcJCQgKDBQNDAsLDBkSEw8UHRofHh0aHBwgJC4nICIsIxwcKDcpLDAxNDQ0Hyc5PTgyPC4zNDL/wAALCAABAAEBAREA/8QAFAABAAAAAAAAAAAAAAAAAAAACf/EABQQAQAAAAAAAAAAAAAAAAAAAAD/2gAIAQEAAD8AVN//2Q==',
    );
    await tester.pumpWidget(MaterialApp(theme: AeroTheme.light(), home: ProfilePage(session: session, key: const ValueKey('with-photo'))));
    await tester.pump();
    expect(find.text('Change profile photo'), findsOneWidget);
    expect(find.text('Remove profile photo'), findsOneWidget);
    expect(find.byType(Image), findsOneWidget);
    expect(find.textContaining('It is not included in cards shared with a room.'), findsOneWidget);
  });

  testWidgets('profile page edits the profile and seat number', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final session = CabinSession();
    await tester.pumpWidget(MaterialApp(
      theme: AeroTheme.light(),
      home: ProfilePage(session: session),
    ));
    expect(find.text('Profile and user cards'), findsOneWidget);
    expect(find.text('Join a relay room before sharing your card.'), findsNothing);

    await tester.enterText(find.widgetWithText(TextField, 'Name shown on your card'), 'Asha');
    await tester.enterText(find.widgetWithText(TextField, 'Bio'), 'Flying home.');
    await tester.enterText(find.widgetWithText(TextField, 'Seat number'), '21f');
    await tester.ensureVisible(find.text('Save profile'));
    await tester.tap(find.text('Save profile'));
    await tester.pump();

    expect(session.profile.name, 'Asha');
    expect(session.profile.seat, '21F');
    expect(find.text('Profile saved on this device.'), findsOneWidget);
    expect(find.text('Flying home.'), findsWidgets);
    expect(find.text('21F'), findsWidgets);

    await tester.enterText(find.widgetWithText(TextField, 'Seat number'), '22A');
    await tester.ensureVisible(find.text('Save profile'));
    await tester.tap(find.text('Save profile'));
    await tester.pump();
    expect(session.profile.seat, '22A');
  });
}
