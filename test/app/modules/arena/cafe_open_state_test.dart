import 'package:flutter_test/flutter_test.dart';
import 'package:hash/app/modules/arena/utils/cafe_open_state.dart';

void main() {
  // 14:30 in India.
  final now = DateTime.utc(2026, 10, 2, 9);
  CafeOpenState state(Map cafe) => cafeOpenState(cafe, now: now);

  test('goes by what the server says about right now', () {
    expect(state({'open_now': true}), CafeOpenState.open);
    expect(
      state({'open_now': false, 'status': 'active'}),
      CafeOpenState.closed,
    );
    expect(
      state({'open_now': false, 'closed_today': true}),
      CafeOpenState.closedToday,
    );
    expect(state({'open_now': null}), CafeOpenState.unknown);
  });

  test('falls back to the hours, never to the account status', () {
    expect(state({'status': 'active'}), CafeOpenState.unknown);
    expect(
      state({'opening_time': '10:00:00', 'closing_time': '22:00:00'}),
      CafeOpenState.open,
    );
    expect(
      state({'opening_time': '6:00 PM', 'closing_time': '2:00 AM'}),
      CafeOpenState.closed,
    );
    expect(
      state({'opening_time': '12:00 PM', 'closing_time': '02:00'}),
      CafeOpenState.open,
    );
    expect(
      state({'opening_time': '00:00', 'closing_time': '00:00'}),
      CafeOpenState.open,
    );
  });
}
