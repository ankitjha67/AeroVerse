import 'user_profile.dart';

/// Uppercase flight number without spaces, for example `AI101`.
String normalizeFlightNumber(String value) => value.toUpperCase().replaceAll(RegExp(r'\s+'), '');

/// Returns why a flight number cannot name a flight group chat, or null when it is valid.
String? flightNumberProblem(String value) {
  final clean = value.trim().toUpperCase();
  if (clean.isEmpty) {
    return 'Enter the flight number, for example AI 101.';
  }
  if (!flightPattern.hasMatch(clean)) {
    return 'Enter a flight number such as AI 101.';
  }
  return null;
}

String formatFlightDate(DateTime date) {
  final month = date.month.toString().padLeft(2, '0');
  final day = date.day.toString().padLeft(2, '0');
  return '${date.year.toString().padLeft(4, '0')}-$month-$day';
}

/// Reads a flight date written as YYYY-MM-DD. Returns null for any other text or an impossible date.
DateTime? parseFlightDate(String value) {
  final match = RegExp(r'^(\d{4})-(\d{2})-(\d{2})$').firstMatch(value.trim());
  if (match == null) {
    return null;
  }
  final year = int.parse(match.group(1)!);
  final month = int.parse(match.group(2)!);
  final day = int.parse(match.group(3)!);
  final date = DateTime(year, month, day);
  if (date.year != year || date.month != month || date.day != day) {
    return null;
  }
  return date;
}

/// The group chat name shared by everyone who joins the same flight on the same date.
///
/// The room key also depends on the shared room code, so the flight number and date alone do not open the group.
String flightGroupName(String flightNumber, DateTime date) =>
    'Flight ${normalizeFlightNumber(flightNumber)} on ${formatFlightDate(date)}';

final RegExp _flightGroupName = RegExp(r'^Flight ([A-Z0-9]{3,8}) on (\d{4}-\d{2}-\d{2})$');

bool isFlightGroupName(String name) {
  final match = _flightGroupName.firstMatch(name.trim());
  return match != null && parseFlightDate(match.group(2)!) != null;
}
