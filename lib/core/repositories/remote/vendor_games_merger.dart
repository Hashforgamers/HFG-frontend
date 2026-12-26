import 'package:hash/core/utils/console_type.dart';

/// Joins the booking service's consoles with the dashboard's game titles.
///
/// The booking service owns what can be booked: its `games` are the consoles,
/// each with the ID that slots and bookings use. Dashboard rows only add
/// titles, artwork and today's offer price; their IDs are from another table
/// and must never be booked.
List<Map<String, dynamic>> mergeVendorGames({
  required List<dynamic> bookingGames,
  required List<dynamic> dashboardGames,
  required String Function(dynamic title) cleanTitle,
}) {
  final titles = dashboardGames
      .whereType<Map>()
      .where((row) => row['game'] is Map)
      .toList();
  final offerPrices = <String, num>{
    for (final row in titles)
      for (final console
          in (row['consoles'] as List? ?? const []).whereType<Map>())
        if (console['is_offer'] == true && console['price_per_hour'] is num)
          consoleKey('${console['console_type']}'):
              console['price_per_hour'] as num,
  };

  return [
    for (final console in bookingGames.whereType<Map>())
      if (console['id'] is num)
        {
          'console_type': console['game_name'],
          'booking_game_id': (console['id'] as num).toInt(),
          'total_slots': console['total_slots'],
          'single_slot_price':
              offerPrices[consoleKey('${console['game_name'] ?? ''}')] ??
              console['single_slot_price'],
        },
    for (final row in titles)
      {
        'game_id': row['game']['id'],
        'game_name': cleanTitle(row['game']['name'] ?? row['game']['title']),
        'genre': row['game']['genre'],
        'image_url': row['game']['image_url'],
      },
  ];
}

/// A console the gamer can book. [bookingId] is what slots are fetched with.
typedef BookableConsole = ({
  int bookingId,
  String type,
  String label,
  int count,
  double price,
});

/// The bookable consoles in the result of [mergeVendorGames].
List<BookableConsole> bookableConsoles(List<dynamic> games) {
  final rows = games
      .whereType<Map>()
      .where(
        (game) =>
            game['booking_game_id'] is int &&
            consoleKey('${game['console_type'] ?? ''}').isNotEmpty &&
            game['total_slots'] is num &&
            (game['total_slots'] as num) > 0,
      )
      .toList();
  final perType = <String, int>{};
  for (final row in rows) {
    perType.update(
      consoleKey('${row['console_type']}'),
      (n) => n + 1,
      ifAbsent: () => 1,
    );
  }
  return [
    for (final row in rows)
      (
        bookingId: row['booking_game_id'] as int,
        type: consoleKey('${row['console_type']}'),
        // Two kinds of PC would both read "PC", so those keep the cafe's name.
        label: perType[consoleKey('${row['console_type']}')]! > 1
            ? '${row['console_type']}'.toUpperCase()
            : consoleLabel('${row['console_type']}'),
        count: (row['total_slots'] as num).toInt(),
        price: double.tryParse('${row['single_slot_price']}') ?? 0,
      ),
  ];
}
