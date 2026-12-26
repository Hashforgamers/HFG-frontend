import 'package:get/get.dart';
import 'package:hash/app/modules/arena/controllers/cafe_controller.dart';
import 'package:hash/app/modules/arena/utils/arena_games_extractor.dart';
import 'package:hash/app/modules/arena/views/arena_detail/arena_detail_info_section.dart';
import 'package:hash/app/modules/arena/views/arena_view_detailed.dart';
import 'package:hash/core/repositories/remote/remote_repo_interface.dart';
import 'package:hash/core/service_locator.dart';
import 'package:hash/core/utils/app_snackbar.dart';

/// The address of a cafe from the cafe list, whichever shape it comes in.
String cafeAddress(Map cafe) {
  final location = cafe['location'];
  if (location is Map && '${location['address'] ?? ''}'.trim().isNotEmpty) {
    return '${location['address']}'.trim();
  }
  final address = cafe['address'];
  final text = address is Map
      ? [
          for (final key in const [
            'addressLine1',
            'addressLine2',
            'city',
            'state',
            'pincode',
          ])
            if ('${address[key] ?? ''}'.trim().isNotEmpty)
              '${address[key]}'.trim(),
        ].join(', ')
      : '${address ?? ''}'.trim();
  return text.isEmpty ? 'Address not available' : text;
}

/// Opens the cafe page for an entry of the cafe list, with only what the
/// server sent. [images] overrides the cafe's own photos. With [startBooking]
/// it goes straight on to picking a console.
Future<void>? openCafe(
  Map cafe, {
  List<dynamic>? images,
  bool startBooking = false,
}) {
  final vendorId = int.tryParse('${cafe['vendor_id'] ?? ''}');
  if (vendorId == null) return null;
  final photos = cafe['images'];
  return Get.to(
    () => ArenaDetailView(
      images:
          images ??
          (photos is List
              ? photos
              : [
                  if ('${photos ?? ''}'.isNotEmpty) {'url': '$photos'},
                ]),
      title: '${cafe['cafe_name'] ?? 'Gaming cafe'}',
      address: cafeAddress(cafe),
      openingHours: cafeHoursFromApi(cafe),
      availableGames: extractArenaAvailableGames(Map.from(cafe)),
      amenities: cafe['amenities'] is List ? cafe['amenities'] as List : [],
      phone:
          '${cafe['phone'] ?? cafe['contact_number'] ?? 'Phone not available'}',
      email: '${cafe['email'] ?? 'Email not available'}',
      ownerName: '${cafe['owner_name'] ?? 'Owner not available'}',
      reviews: cafe['reviews'] is List ? cafe['reviews'] as List : const [],
      vendorId: vendorId,
      startBooking: startBooking,
    ),
    preventDuplicates: false,
  );
}

/// Opens a cafe known only by its ID, e.g. from a shared link or a chat card.
Future<void> openCafeById(int vendorId, {bool startBooking = false}) async {
  final controller = Get.isRegistered<CybercafesController>()
      ? Get.find<CybercafesController>()
      : Get.put(
          CybercafesController(remoteRepo: locator<RemoteRepoInterface>()),
        );
  Map? find() {
    for (final cafe in controller.cybercafes) {
      if (cafe is Map && '${cafe['vendor_id']}' == '$vendorId') return cafe;
    }
    return null;
  }

  if (find() == null) await controller.fetchCybercafes(forceRefresh: true);
  final cafe = find();
  if (cafe == null) {
    AppSnackbar.show(
      'Cafe not found',
      'This cafe is not taking bookings in the app right now.',
    );
    return;
  }
  await openCafe(cafe, startBooking: startBooking);
}
