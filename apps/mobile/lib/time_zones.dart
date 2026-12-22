/// UTC offsets that follow daylight saving rules for the cities in the travel tools.

enum DstRule { none, europe, unitedStates, sydney, auckland }

DateTime _nthSunday(int year, int month, int n) {
  final first = DateTime.utc(year, month, 1);
  final offset = (DateTime.sunday - first.weekday + 7) % 7;
  return DateTime.utc(year, month, 1 + offset + (n - 1) * 7);
}

DateTime _lastSunday(int year, int month) {
  final last = DateTime.utc(year, month + 1, 0);
  final offset = (last.weekday - DateTime.sunday + 7) % 7;
  return DateTime.utc(year, month, last.day - offset);
}

/// Offset from UTC at [utc] for a zone with standard offset [standard] and [rule].
Duration zoneOffset(Duration standard, DstRule rule, DateTime utc) {
  final t = utc.toUtc();
  final year = t.year;
  switch (rule) {
    case DstRule.none:
      return standard;
    case DstRule.europe:
      final start = _lastSunday(year, 3).add(const Duration(hours: 1));
      final end = _lastSunday(year, 10).add(const Duration(hours: 1));
      return !t.isBefore(start) && t.isBefore(end) ? standard + const Duration(hours: 1) : standard;
    case DstRule.unitedStates:
      // 02:00 local standard time at the start, 02:00 local daylight time at the end.
      final start = _nthSunday(year, 3, 2).add(const Duration(hours: 2)).subtract(standard);
      final end = _nthSunday(year, 11, 1).add(const Duration(hours: 2)).subtract(standard).subtract(const Duration(hours: 1));
      return !t.isBefore(start) && t.isBefore(end) ? standard + const Duration(hours: 1) : standard;
    case DstRule.sydney:
      // Starts first Sunday in October at 02:00 standard, ends first Sunday in April at 03:00 daylight.
      final start = _nthSunday(year, 10, 1).add(const Duration(hours: 2)).subtract(standard);
      final end = _nthSunday(year, 4, 1).add(const Duration(hours: 3)).subtract(standard).subtract(const Duration(hours: 1));
      return t.isBefore(end) || !t.isBefore(start) ? standard + const Duration(hours: 1) : standard;
    case DstRule.auckland:
      // Starts last Sunday in September at 02:00 standard, ends first Sunday in April at 03:00 daylight.
      final start = _lastSunday(year, 9).add(const Duration(hours: 2)).subtract(standard);
      final end = _nthSunday(year, 4, 1).add(const Duration(hours: 3)).subtract(standard).subtract(const Duration(hours: 1));
      return t.isBefore(end) || !t.isBefore(start) ? standard + const Duration(hours: 1) : standard;
  }
}

String offsetLabel(Duration offset) {
  final sign = offset.isNegative ? '-' : '+';
  final minutes = offset.inMinutes.abs();
  final h = minutes ~/ 60;
  final m = minutes % 60;
  return 'UTC$sign$h${m > 0 ? ':${m.toString().padLeft(2, '0')}' : ''}';
}
