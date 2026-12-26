import 'package:flutter_test/flutter_test.dart';
import 'package:hash/core/repositories/remote/vendor_games_merger.dart';
import 'package:hash/core/utils/console_type.dart';

void main() {
  test('console models keep their own key', () {
    const keys = {
      'PS4': 'ps4',
      'ps5': 'ps5',
      'PlayStation 5 Pro': 'ps5',
      'PlayStation3': 'ps3',
      'Playstation': 'playstation',
      'PS': 'playstation',
      'Xbox': 'xbox',
      'Xbox One': 'xbox_one',
      'xbox_series_x': 'xbox_series_x',
      'Xbox Series S': 'xbox_series_s',
      'Xbox Series X/S': 'xbox_series',
      'Gaming PC': 'pc',
      'PS VR': 'vr_headset',
      'Racing Rig': 'racing_rig',
    };
    keys.forEach((raw, key) {
      expect(consoleKey(raw), key, reason: raw);
      expect(consoleKey(key), key, reason: '$key must stay the same');
    });
    expect(consoleLabel('xbox_series_x'), 'XBOX SERIES X');
  });

  final games = mergeVendorGames(
    cleanTitle: (t) => '$t',
    bookingGames: [
      {'id': 11, 'game_name': 'PS4', 'total_slots': 2, 'single_slot_price': 80},
      {
        'id': 12,
        'game_name': 'PS5',
        'total_slots': 3,
        'single_slot_price': 120,
      },
      {'id': 13, 'game_name': 'PC', 'total_slots': 10, 'single_slot_price': 50},
      {'id': 14, 'game_name': 'PC Pro', 'total_slots': 4},
      {'id': 15, 'game_name': 'Xbox', 'total_slots': 0},
    ],
    dashboardGames: [
      {
        'game': {'id': 900, 'name': 'FC 26'},
        'consoles': [
          {
            'console_type': 'ps5',
            'vendor_game_id': 502,
            'is_offer': true,
            'price_per_hour': 99,
          },
          {'console_type': 'vr', 'vendor_game_id': 504},
        ],
      },
      {
        'game': {'id': 901, 'name': 'Tekken 8'},
        'consoles': [
          {'console_type': 'ps5', 'vendor_game_id': 505},
        ],
      },
    ],
  );

  test('each console keeps its own booking ID, count and price', () {
    final consoles = bookableConsoles(games);
    expect(consoles.map((c) => c.bookingId), [11, 12, 13, 14]);
    expect(consoles.map((c) => c.label), ['PS4', 'PS5', 'PC', 'PC PRO']);
    expect(consoles.map((c) => c.count), [2, 3, 10, 4]);
    expect(consoles.map((c) => c.price), [80, 99, 50, 0]);
  });

  test('every title is listed and none can be booked by its own ID', () {
    final titles = games.where((g) => g['game_name'] != null);
    expect(titles.map((g) => g['game_name']), ['FC 26', 'Tekken 8']);
    expect(titles.every((g) => g['booking_game_id'] == null), isTrue);
  });
}
