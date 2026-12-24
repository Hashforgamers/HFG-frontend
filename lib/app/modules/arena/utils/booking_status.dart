import 'package:hash/core/localization/app_region.dart';

enum BookingState {
  confirmed,
  pending,
  checkedIn,
  completed,
  cancelled,

  /// A status this app version does not know; shown under All only.
  other,

  /// Not a booking the gamer ever had, so never listed.
  hidden,
}

BookingState bookingState(dynamic rawStatus) {
  final status = '${rawStatus ?? ''}'.toLowerCase().trim();
  if (status.contains('pending_verified') || status == 'verification_failed') {
    return BookingState.hidden;
  }
  switch (status) {
    case 'cancelled':
    case 'canceled':
    case 'rejected':
    case 'no_show':
    case 'discarded':
      return BookingState.cancelled;
    case 'checked_in':
    case 'current':
    case 'started':
    case 'running':
    case 'in_progress':
      return BookingState.checkedIn;
    case 'completed':
    case 'session_completed':
      return BookingState.completed;
    case '':
      return BookingState.pending;
  }
  if (status.contains('confirm') || status.contains('success')) {
    return BookingState.confirmed;
  }
  if (status.contains('pend') ||
      status.contains('await') ||
      status.contains('unpaid')) {
    return BookingState.pending;
  }
  return BookingState.other;
}

/// The bookings made in the same checkout as [booking] that can still be
/// cancelled, itself included.
///
/// shortcut: the list has no checkout ID, so this goes by cafe, console, day
/// and creation time. Use the ID once the server sends one.
List<Map<String, dynamic>> bookingsOfSameCheckout(
  Map<String, dynamic> booking,
  Iterable<Map<String, dynamic>> all, {
  required bool Function(Map<String, dynamic>) canCancel,
}) {
  final createdAt = DateTime.tryParse('${booking['created_at'] ?? ''}');
  String key(Map<String, dynamic> b) {
    final slot = b['slot'];
    final type = slot is Map ? slot['gaming_type_id'] : null;
    return type is Map
        ? '${type['vendor_id']}|${type['game_id']}|${b['book_date']}'
        : '';
  }

  final own = key(booking);
  return [
    booking,
    if (createdAt != null && own.isNotEmpty)
      for (final other in all)
        if (other['booking_id'] != booking['booking_id'] &&
            key(other) == own &&
            canCancel(other))
          if (DateTime.tryParse('${other['created_at'] ?? ''}')
              case final otherCreatedAt?
              when otherCreatedAt.difference(createdAt).abs() <
                  const Duration(seconds: 30))
            other,
  ];
}

/// What the server says happened to the money of a cancelled checkout.
String cancellationMessage(Map<String, dynamic> reply) {
  double amount(String key) => double.tryParse('${reply[key] ?? 0}') ?? 0;
  final refund = amount('refund_total');
  final fee = amount('cancellation_fee_total');
  final passHours = amount('pass_hours_restored_total');
  final bookings = (reply['bookings'] as List? ?? const []).whereType<Map>();
  final toWallet = bookings.any(
    (b) => (double.tryParse('${b['wallet_credit_amount'] ?? 0}') ?? 0) > 0,
  );
  final cancelled = (reply['cancelled_ids'] as List? ?? const []).length;
  final skipped = (reply['skipped_ids'] as List? ?? const []).length;
  return [
    cancelled > 1 ? '$cancelled bookings cancelled.' : 'Booking cancelled.',
    if (skipped > 0) '$skipped could not be cancelled.',
    if (refund > 0)
      'Refund: ${Money.format(refund)}${toWallet ? ' to your Hash Wallet' : ''}.',
    if (fee > 0) 'Cancellation fee: ${Money.format(fee)}.',
    if (passHours > 0)
      '${passHours.toStringAsFixed(passHours % 1 == 0 ? 0 : 1)} pass hours returned.',
  ].join(' ');
}
