import 'dart:convert';

const String profileCardPrefix = 'AVCARD1';
const int profileCardMaxBytes = 700;

const List<String> cabinStatuses = <String>[
  'Open to chat',
  'Resting',
  'Working',
  'Do not disturb',
];

class UserProfile {
  UserProfile({
    this.name = '',
    this.bio = '',
    this.seat = '',
    this.flightNumber = '',
    this.origin = '',
    this.destination = '',
    this.languages = '',
    this.interests = '',
    this.homeCity = '',
    this.status = 'Open to chat',
    this.travelPurpose = '',
    this.mealPreference = '',
    this.privateNote = '',
  });

  String name;
  String bio;
  String seat;
  String flightNumber;
  String origin;
  String destination;
  String languages;
  String interests;
  String homeCity;
  String status;
  String travelPurpose;
  String mealPreference;

  /// Stays on this device and is never included in a shared card.
  String privateNote;

  UserProfile copy() => UserProfile.fromJson(toJson(includePrivate: true));

  List<String> get interestList => interests
      .split(',')
      .map((item) => item.trim())
      .where((item) => item.isNotEmpty)
      .toList();

  String get route {
    final from = origin.trim();
    final to = destination.trim();
    if (from.isEmpty && to.isEmpty) {
      return '';
    }
    if (from.isEmpty) {
      return to;
    }
    if (to.isEmpty) {
      return from;
    }
    return '$from to $to';
  }

  Map<String, Object?> toJson({bool includePrivate = false}) {
    return <String, Object?>{
      'name': name,
      'bio': bio,
      'seat': seat,
      'flightNumber': flightNumber,
      'origin': origin,
      'destination': destination,
      'languages': languages,
      'interests': interests,
      'homeCity': homeCity,
      'status': status,
      'travelPurpose': travelPurpose,
      'mealPreference': mealPreference,
      if (includePrivate) 'privateNote': privateNote,
    };
  }

  static String _text(Map<dynamic, dynamic> json, String key) {
    final value = json[key];
    return value is String ? value : '';
  }

  static UserProfile fromJson(Map<dynamic, dynamic> json) {
    final status = _text(json, 'status');
    return UserProfile(
      name: _text(json, 'name'),
      bio: _text(json, 'bio'),
      seat: _text(json, 'seat'),
      flightNumber: _text(json, 'flightNumber'),
      origin: _text(json, 'origin'),
      destination: _text(json, 'destination'),
      languages: _text(json, 'languages'),
      interests: _text(json, 'interests'),
      homeCity: _text(json, 'homeCity'),
      status: cabinStatuses.contains(status) ? status : cabinStatuses.first,
      travelPurpose: _text(json, 'travelPurpose'),
      mealPreference: _text(json, 'mealPreference'),
      privateNote: _text(json, 'privateNote'),
    );
  }

  String encodeCard({Map<String, String>? personalQr}) {
    final json = toJson();
    if (personalQr != null) {
      json['qr'] = personalQr;
    }
    return '$profileCardPrefix\n${jsonEncode(json)}';
  }

  String readableCard() {
    final lines = <String>['Profile card: ${name.trim().isEmpty ? 'AeroVerse user' : name.trim()}'];
    void add(String label, String value) {
      if (value.trim().isNotEmpty) {
        lines.add('$label: ${value.trim()}');
      }
    }

    add('Seat', seat);
    add('Flight', flightNumber);
    add('Route', route);
    add('Status', status);
    add('Bio', bio);
    add('Languages', languages);
    add('Interests', interests);
    add('Home city', homeCity);
    add('Travel purpose', travelPurpose);
    add('Meal preference', mealPreference);
    return lines.join('\n');
  }
}

final RegExp seatPattern = RegExp(r'^[1-9][0-9]{0,2}[A-K]$');
final RegExp flightPattern = RegExp(r'^[A-Z0-9]{2,3} ?[0-9]{1,4}[A-Z]?$');

String normalizeSeat(String value) => value.trim().toUpperCase().replaceAll(' ', '');

/// Returns a message describing invalid profile input, or null when it is valid.
String? validateProfile(UserProfile profile) {
  if (profile.name.trim().isEmpty) {
    return 'Enter the name shown on your card.';
  }
  if (profile.name.trim().length > 40) {
    return 'Keep the name to 40 characters.';
  }
  if (profile.bio.trim().length > 240) {
    return 'Keep the bio to 240 characters.';
  }
  final seat = normalizeSeat(profile.seat);
  if (seat.isNotEmpty && !seatPattern.hasMatch(seat)) {
    return 'Enter a seat such as 12A, with a row from 1 to 999 and a letter from A to K.';
  }
  final flight = profile.flightNumber.trim().toUpperCase();
  if (flight.isNotEmpty && !flightPattern.hasMatch(flight)) {
    return 'Enter a flight number such as AI 101.';
  }
  for (final entry in <String, String>{
    'Languages': profile.languages,
    'Interests': profile.interests,
    'Home city': profile.homeCity,
    'Travel purpose': profile.travelPurpose,
    'Meal preference': profile.mealPreference,
    'Origin': profile.origin,
    'Destination': profile.destination,
  }.entries) {
    if (entry.value.trim().length > 80) {
      return 'Keep ${entry.key.toLowerCase()} to 80 characters.';
    }
  }
  if (profile.privateNote.length > 500) {
    return 'Keep the private note to 500 characters.';
  }
  if (utf8.encode(profile.encodeCard()).length > profileCardMaxBytes) {
    return 'The card is too long to share. Shorten the bio or other details.';
  }
  return null;
}

UserProfile normalizedProfile(UserProfile profile) {
  final next = profile.copy();
  next.name = next.name.trim();
  next.bio = next.bio.trim();
  next.seat = normalizeSeat(next.seat);
  next.flightNumber = next.flightNumber.trim().toUpperCase();
  next.origin = next.origin.trim().toUpperCase();
  next.destination = next.destination.trim().toUpperCase();
  next.languages = next.languages.trim();
  next.interests = next.interests.trim();
  next.homeCity = next.homeCity.trim();
  next.travelPurpose = next.travelPurpose.trim();
  next.mealPreference = next.mealPreference.trim();
  next.privateNote = next.privateNote.trim();
  return next;
}

/// Reads a profile card from chat text. Incoming relay messages may start with the sender name.
UserProfile? parseProfileCard(String text) {
  final marker = text.indexOf('$profileCardPrefix\n');
  if (marker < 0) {
    return null;
  }
  final before = text.substring(0, marker);
  if (before.isNotEmpty && !before.endsWith(': ')) {
    return null;
  }
  try {
    final decoded = jsonDecode(text.substring(marker + profileCardPrefix.length + 1));
    if (decoded is! Map) {
      return null;
    }
    final profile = UserProfile.fromJson(decoded);
    if (profile.name.trim().isEmpty || validateProfile(profile..privateNote = '') != null) {
      return null;
    }
    profile.privateNote = '';
    return normalizedProfile(profile);
  } catch (_) {
    return null;
  }
}

List<String> commonInterests(UserProfile mine, UserProfile other) {
  final own = mine.interestList.map((item) => item.toLowerCase()).toSet();
  return other.interestList.where((item) => own.contains(item.toLowerCase())).toList();
}

int compareSeats(String a, String b) {
  int row(String seat) => int.tryParse(seat.replaceAll(RegExp(r'[^0-9]'), '')) ?? 1000;
  final byRow = row(a).compareTo(row(b));
  if (byRow != 0) {
    return byRow;
  }
  return a.compareTo(b);
}
