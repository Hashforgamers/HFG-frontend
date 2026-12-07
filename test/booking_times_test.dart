import 'package:flutter_test/flutter_test.dart';
import 'package:hash/app/modules/arena/booking_times.dart';

// Times are built in the test machine's local zone and sent as UTC ("Z"),
// like the push, so the expected strings hold in any time zone.
String utc(int d, int h, int m) =>
    DateTime(2026, 12, d, h, m).toUtc().toIso8601String();

// intl puts a narrow no-break space before AM/PM.
String n(String? v) => (v ?? '').replaceAll('\u202F', ' ');

void main() {
  final slot = {
    'time': {'start_time': '15:00:00', 'end_time': '16:00:00'},
  };

  test('no new fields: slot times and book_date, as today', () {
    final t = BookingTimes.from({'slot': slot, 'book_date': '2026-12-07'});
    expect([n(t.start), n(t.end), t.bookDate], ['3:00 PM', '4:00 PM', '2026-12-07']);
    expect(t.exact, isFalse);
    expect(t.showMoved, isFalse);
  });

  test('delayed by 10: new window, original and chip', () {
    final t = BookingTimes.from({
      'slot': slot,
      'book_date': '2026-12-07',
      'start_at': utc(7, 15, 10),
      'end_at': utc(7, 16, 10),
      'delayed': true,
      'delay_minutes': 10,
      'original_start_at': utc(7, 15, 0),
      'original_end_at': utc(7, 16, 0),
      'duration_minutes': 60,
    });
    expect([n(t.start), n(t.end)], ['3:10 PM', '4:10 PM']);
    expect([n(t.originalStart), n(t.originalEnd)], ['3:00 PM', '4:00 PM']);
    expect(t.showMoved, isTrue);
    expect(t.delayMinutes, 10);
    expect(t.durationMinutes, 60);
  });

  test('two delays (+10 then +5): +15, original stays 3:00 PM', () {
    final t = BookingTimes.from({
      'start_at': utc(7, 15, 15),
      'end_at': utc(7, 16, 15),
      'delayed': true,
      'delay_minutes': 15,
      'original_start_at': utc(7, 15, 0),
      'original_end_at': utc(7, 16, 0),
    });
    expect(t.delayMinutes, 15);
    expect(n(t.originalStart), '3:00 PM');
    expect(n(t.start), '3:15 PM');
  });

  test('delay across midnight moves the date to the next day', () {
    final t = BookingTimes.from({
      'book_date': '2026-12-07',
      'start_at': utc(8, 0, 5),
      'end_at': utc(8, 1, 5),
      'delayed': true,
      'delay_minutes': 10,
      'original_start_at': utc(7, 23, 55),
    });
    expect(n(t.start), '12:05 AM');
    expect(t.bookDate, '2026-12-08');
    expect(n(t.originalStart), '11:55 PM');
  });

  test('flex booking at 3:07 PM with no delay shows no chip', () {
    final t = BookingTimes.from({
      'start_at': utc(7, 15, 7),
      'end_at': utc(7, 16, 7),
      'timing_mode': 'flex',
      'delayed': false,
      'delay_minutes': 0,
      'original_start_at': null,
    });
    expect([n(t.start), n(t.end)], ['3:07 PM', '4:07 PM']);
    expect(t.showMoved, isFalse);
    expect(t.durationMinutes, 60);
  });

  test('IST offset from the bookings list parses', () {
    final t = BookingTimes.from({
      'start_at': '2026-12-07T15:10:00+05:30',
      'end_at': '2026-12-07T16:10:00+05:30',
    });
    expect(t.exact, isTrue);
    expect(n(t.start), isNot('N/A'));
  });
}
