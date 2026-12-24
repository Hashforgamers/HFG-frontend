import 'package:dio/dio.dart';

/// Whether the server clearly refused the request, as opposed to a timeout or
/// a 5xx after which the booking may well be confirmed.
bool isClearRefusal(Object error) {
  if (error is! DioException) return false;
  final status = error.response?.statusCode ?? 0;
  return status >= 400 && status < 500 && status != 408 && status != 429;
}

const _confirmedStatuses = {
  'confirmed',
  'checked_in',
  'current',
  'running',
  'completed',
};

/// Sends [confirm] and, while the outcome is unknown, sends it again up to
/// [retries] times. Before giving up it looks for the bookings in
/// [fetchBookings], because a lost reply does not mean a lost booking.
///
/// [confirm] must send the same payment ID every time.
Future<Map<String, dynamic>> confirmWithRetry({
  required List<int> bookingIds,
  required Future<Map<String, dynamic>> Function() confirm,
  required Future<List<Map<String, dynamic>>> Function() fetchBookings,
  int retries = 3,
  Duration retryDelay = const Duration(seconds: 3),
}) async {
  for (var attempt = 0; ; attempt++) {
    try {
      return await confirm();
    } catch (error) {
      final refused = isClearRefusal(error);
      if (refused && attempt == 0) rethrow;
      if (!refused && attempt < retries) {
        await Future.delayed(retryDelay);
        continue;
      }
      try {
        final confirmed = {
          for (final booking in await fetchBookings())
            if (_confirmedStatuses.contains(
              booking['status']?.toString().toLowerCase(),
            ))
              booking['booking_id']?.toString(),
        };
        if (bookingIds.every((id) => confirmed.contains('$id'))) {
          return {'already_confirmed': true};
        }
      } catch (_) {
        // The confirm error below is the one worth reporting.
      }
      rethrow;
    }
  }
}
