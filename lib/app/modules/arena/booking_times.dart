import 'package:intl/intl.dart';

/// Display times for one item of GET /users/bookings.
///
/// Prefers the exact `start_at`/`end_at` (which include staff delays) and
/// falls back to `slot.time`, so bookings from an older backend look as before.
class BookingTimes {
  const BookingTimes({
    required this.start,
    required this.end,
    required this.bookDate,
    required this.exact,
    required this.delayed,
    required this.delayMinutes,
    this.originalStart,
    this.originalEnd,
    this.durationMinutes,
  });

  /// Formatted with `DateFormat.jm()`, e.g. "3:10 PM", or "N/A".
  final String start, end;

  /// `yyyy-MM-dd`, the local date of `start_at` (a delay can cross midnight).
  final String? bookDate;

  /// True when the times came from `start_at`/`end_at`.
  final bool exact;
  final bool delayed;
  final int delayMinutes;
  final String? originalStart, originalEnd;
  final int? durationMinutes;

  /// "Moved +10 min" chip is shown only for a real delay.
  bool get showMoved => delayed && delayMinutes > 0;

  factory BookingTimes.from(Map<String, dynamic> b) {
    final slotTime = b['slot']?['time'];
    final startAt = _parse(b['start_at']);
    final endAt = _parse(b['end_at']);
    final exact = startAt != null && endAt != null;
    final origStart = _parse(b['original_start_at']);
    final origEnd = _parse(b['original_end_at']);
    return BookingTimes(
      start: exact ? _jm(startAt) : _slot(slotTime?['start_time']),
      end: exact ? _jm(endAt) : _slot(slotTime?['end_time']),
      bookDate: exact
          ? DateFormat('yyyy-MM-dd').format(startAt)
          : b['book_date']?.toString(),
      exact: exact,
      delayed: b['delayed'] == true,
      delayMinutes: int.tryParse('${b['delay_minutes'] ?? ''}') ?? 0,
      originalStart: origStart == null ? null : _jm(origStart),
      originalEnd: origEnd == null ? null : _jm(origEnd),
      durationMinutes: int.tryParse('${b['duration_minutes'] ?? ''}') ??
          (exact ? endAt.difference(startAt).inMinutes : null),
    );
  }

  static DateTime? _parse(dynamic v) =>
      v == null ? null : DateTime.tryParse(v.toString())?.toLocal();

  static String _jm(DateTime t) => DateFormat.jm().format(t);

  static String _slot(dynamic t) {
    if (t == null) return 'N/A';
    try {
      return _jm(DateFormat.Hms().parse(t.toString()));
    } catch (_) {
      return 'N/A';
    }
  }
}
