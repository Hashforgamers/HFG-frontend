enum CafeOpenState {
  open('Open'),
  closed('Closed'),
  closedToday('Closed today'),

  /// The cafe has not told us its hours.
  unknown('');

  const CafeOpenState(this.label);
  final String label;

  bool get isOpen => this == open;
}

/// Whether a cafe from the cafe list is open right now. The account `status`
/// says nothing about this: an `active` cafe can be shut.
CafeOpenState cafeOpenState(Map cafe, {DateTime? now}) {
  if (cafe['open_now'] == true) return CafeOpenState.open;
  if (cafe['closed_today'] == true) return CafeOpenState.closedToday;
  if (cafe.containsKey('open_now')) {
    return cafe['open_now'] == false
        ? CafeOpenState.closed
        : CafeOpenState.unknown;
  }

  // Older servers send only the hours.
  final opens = _minutes(cafe['opening_time']);
  final closes = _minutes(cafe['closing_time']);
  if (opens == null || closes == null) return CafeOpenState.unknown;
  final india = (now ?? DateTime.now()).toUtc().add(
    const Duration(hours: 5, minutes: 30),
  );
  final minute = india.hour * 60 + india.minute;
  final isOpen = opens == closes
      ? true // round the clock
      : opens < closes
      ? minute >= opens && minute < closes
      : minute >= opens || minute < closes;
  return isOpen ? CafeOpenState.open : CafeOpenState.closed;
}

/// Minutes since midnight for "09:00", "9:00:00" or "9:00 PM".
int? _minutes(dynamic raw) {
  final match = RegExp(
    r'^\s*(\d{1,2}):(\d{2})(?::\d{2})?\s*([AaPp][Mm])?',
  ).firstMatch('${raw ?? ''}');
  if (match == null) return null;
  var hour = int.parse(match.group(1)!);
  final period = match.group(3)?.toLowerCase();
  if (period != null) hour = hour % 12 + (period == 'pm' ? 12 : 0);
  return hour * 60 + int.parse(match.group(2)!);
}
