import 'package:flutter_test/flutter_test.dart';
import 'package:hash/app/modules/arena/utils/booking_status.dart';

void main() {
  test('every server status lands in its own state', () {
    const cases = {
      'confirmed': BookingState.confirmed,
      'pending_verification': BookingState.pending,
      'pending_acceptance': BookingState.pending,
      'pending_verified': BookingState.hidden,
      'verification_failed': BookingState.hidden,
      'cancelled': BookingState.cancelled,
      'Canceled': BookingState.cancelled,
      'rejected': BookingState.cancelled,
      'no_show': BookingState.cancelled,
      'discarded': BookingState.cancelled,
      'checked_in': BookingState.checkedIn,
      'completed': BookingState.completed,
      'something_new': BookingState.other,
    };
    cases.forEach((status, state) => expect(bookingState(status), state));
  });

  test('cancels the bookings of one checkout together', () {
    Map<String, dynamic> booking(
      int id,
      String createdAt, {
      int game = 7,
      String date = '2026-10-02',
    }) => {
      'booking_id': id,
      'book_date': date,
      'created_at': createdAt,
      'slot': {
        'gaming_type_id': {'vendor_id': 1, 'game_id': game},
      },
    };
    final first = booking(1, '2026-10-01T10:00:00');
    List<dynamic> ids(Map<String, dynamic> of, {Set<int> skip = const {}}) =>
        bookingsOfSameCheckout(of, [
              first,
              booking(2, '2026-10-01T10:00:01'),
              booking(3, '2026-10-01T10:09:00'),
              booking(4, '2026-10-01T10:00:01', game: 8),
              booking(5, '2026-10-01T10:00:01', date: '2026-10-03'),
            ], canCancel: (b) => !skip.contains(b['booking_id']))
            .map((b) => b['booking_id'])
            .toList();

    expect(ids(first), [1, 2]);
    expect(ids(first, skip: {2}), [1]);
    expect(ids({...first, 'created_at': null}), [1]);
  });

  test('says what happened to the money', () {
    expect(
      cancellationMessage({
        'cancelled_ids': [1],
        'refund_total': 95,
        'cancellation_fee_total': 5,
        'bookings': [
          {'wallet_credit_amount': 95},
        ],
      }),
      'Booking cancelled. Refund: ₹95 to your Hash Wallet. '
      'Cancellation fee: ₹5.',
    );
    expect(
      cancellationMessage({
        'cancelled_ids': [1, 2],
        'skipped_ids': [3],
      }),
      '2 bookings cancelled. 1 could not be cancelled.',
    );
  });
}
