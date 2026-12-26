import 'package:intl/intl.dart';

/// A cafe's discount for bookings made in the Hash app.
///
/// For display only: server prices already include it, so never apply
/// [percentOff] to an amount.
class AppOffer {
  const AppOffer({required this.percentOff, required this.endsAt});

  final int percentOff;

  /// India wall-clock time, held as UTC so the phone's time zone never shifts it.
  final DateTime endsAt;

  static AppOffer? fromJson(dynamic json) {
    if (json is! Map) return null;
    final percent = json['percent_off'];
    final ends = DateTime.tryParse('${json['ends_at']}Z');
    if (percent is! num || percent < 1 || ends == null) return null;
    return AppOffer(percentOff: percent.toInt(), endsAt: ends);
  }

  static DateTime nowInIndia() =>
      DateTime.now().toUtc().add(const Duration(hours: 5, minutes: 30));

  bool get isLive => nowInIndia().isBefore(endsAt);

  String get label => '$percentOff% off';

  /// e.g. "31 Dec, 12 noon".
  String get endsAtText {
    final time = endsAt.hour == 12 && endsAt.minute == 0
        ? '12 noon'
        : DateFormat(endsAt.minute == 0 ? 'h a' : 'h:mm a').format(endsAt);
    return '${DateFormat('d MMM').format(endsAt)}, $time';
  }

  /// Whether a slot is fully played before the offer ends. [date] is yyyyMMdd;
  /// [start] and [end] are HH:mm:ss, as getSlots returns them.
  bool covers(String date, String start, String end) {
    final from = DateTime.tryParse('${date}T${start}Z');
    var to = DateTime.tryParse('${date}T${end}Z');
    if (from == null || to == null) return false;
    if (!to.isAfter(from))
      to = to.add(const Duration(days: 1)); // past midnight
    return !to.isAfter(endsAt);
  }
}
