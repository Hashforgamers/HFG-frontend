import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:hash/app/modules/arena/models/app_offer.dart';
import 'package:hash/app/modules/arena/views/arena_detail/app_offer_banner.dart';
import 'package:hash/app/modules/arena/views/booking_screen.dart';
import 'package:hash/core/repositories/remote/remote_repo_interface.dart';
import 'package:hash/core/service/analytics_service.dart';
import 'package:hash/core/service/fb_events_service.dart';
import 'package:hash/core/service/segment_sdk_service.dart';
import 'package:hash/core/service_locator.dart';
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Segment implements SegmentSdkService {
  @override
  dynamic noSuchMethod(Invocation i) => Future<void>.value();
}

class _Fb implements FbEventsService {
  @override
  dynamic noSuchMethod(Invocation i) => Future<void>.value();
}

class _Analytics implements AnalyticsService {
  @override
  dynamic noSuchMethod(Invocation i) => Future<void>.value();
}

/// Answers like production: 3 PCs, Rs 70 until noon and Rs 100 after, 3% off.
class _Repo implements RemoteRepoInterface {
  final asked = <List<int>>[];
  bool fail = false;

  @override
  Future<List<Map<String, dynamic>>> fetchSlots({
    required int vendorId,
    required int gameId,
    required String date,
  }) async => [
    for (final (id, start, end, price) in [
      (11, '11:00:00', '12:00:00', 70),
      (12, '12:00:00', '13:00:00', 100),
    ])
      {
        'slot_id': id,
        'start_time': start,
        'end_time': end,
        'is_available': true,
        'available_slot': 10,
        'single_slot_price': price,
      },
  ];

  @override
  Future<Map<String, dynamic>> fetchBookingPricingEstimate({
    required int vendorId,
    required int gameId,
    required String consoleType,
    required bool squadEnabled,
    required int playerCount,
    int? suggestedExtraControllerQty,
    String? bookDate,
    List<int> slotIds = const [],
  }) async {
    asked.add(slotIds);
    if (fail) throw Exception('offline');
    final slots = slotIds.fold(0, (sum, id) => sum + (id == 11 ? 210 : 300));
    return {
      'squad_details': {'discount_percent': 3.0},
      'pricing_engine': {
        'slot_base_total': 300.0,
        'squad_discount_amount': 9.0,
        'estimated_final_amount': 291.0,
      },
      if (slotIds.isNotEmpty)
        'checkout': {
          'slots_total': slots,
          'squad_discount_total': slots * .03,
          'total': slots * .97,
        },
    };
  }

  @override
  dynamic noSuchMethod(Invocation i) => throw UnimplementedError();
}

void main() {
  GoogleFonts.config.allowRuntimeFetching = false;

  AppOffer? parse(Object? ends, {Object? percent = 30}) =>
      AppOffer.fromJson({'percent_off': percent, 'ends_at': ends});

  group('AppOffer', () {
    test('reads the server reply and ignores anything unusable', () {
      final offer = parse('2026-12-31T12:00')!;
      expect(offer.percentOff, 30);
      expect(offer.endsAtText, '31 Dec, 12 noon');
      expect(parse('2027-01-02T21:30')!.endsAtText, '2 Jan, 9:30 PM');
      expect(AppOffer.fromJson(null), isNull);
      expect(parse(null), isNull);
      expect(parse('soon'), isNull);
      expect(parse('2026-12-31T12:00', percent: null), isNull);
      expect(parse('2026-12-31T12:00', percent: 0), isNull);
    });

    test('covers only slots fully played before the end', () {
      final offer = parse('2026-12-31T12:00')!;
      expect(offer.covers('20261231', '11:00:00', '12:00:00'), isTrue);
      expect(offer.covers('20261231', '11:30:00', '12:30:00'), isFalse);
      expect(offer.covers('20261231', '12:00:00', '13:00:00'), isFalse);
      expect(offer.covers('20261230', '23:00:00', '00:00:00'), isTrue);
      expect(offer.covers('20261231', '23:00:00', '00:00:00'), isFalse);
      expect(offer.covers('20261231', '', 'null'), isFalse);
    });

    test('is live by India time, whatever the phone says', () {
      String inIndia(Duration d) =>
          DateFormat("yyyy-MM-dd'T'HH:mm").format(AppOffer.nowInIndia().add(d));
      expect(parse(inIndia(const Duration(minutes: 5)))!.isLive, isTrue);
      expect(parse(inIndia(const Duration(minutes: -5)))!.isLive, isFalse);
    });
  });

  testWidgets('banner shows a running offer only', (tester) async {
    Future<void> show(AppOffer? offer) => tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: AppOfferBanner(offer: offer)),
      ),
    );
    await show(null);
    expect(find.byType(Text), findsNothing);
    await show(parse('2020-01-01T12:00'));
    expect(find.byType(Text), findsNothing);
    await show(parse('2099-12-31T12:00'));
    expect(find.text('30% off in the Hash app'), findsOneWidget);
    expect(
      find.text('Valid till 31 Dec, 12 noon, for slots that end by then.'),
      findsOneWidget,
    );
  });

  group('slot screen', () {
    late _Repo repo;

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      Get.testMode = true;
      repo = _Repo();
      await locator.reset();
      locator
        ..registerSingleton<RemoteRepoInterface>(repo)
        ..registerSingleton<SegmentSdkService>(_Segment())
        ..registerSingleton<FbEventsService>(_Fb())
        ..registerSingleton<AnalyticsService>(_Analytics());
    });
    tearDown(() async {
      Get.reset();
      await locator.reset();
    });

    Future<Rxn<AppOffer>> open(WidgetTester tester, {bool squad = true}) async {
      final offer = Rxn<AppOffer>();
      await tester.pumpWidget(
        MaterialApp(
          home: BookingScreen(
            email: '',
            consoleType: 'pc',
            title: 'EPlayy',
            gameId: 277,
            vendorId: 115,
            cartItems: const [],
            // Tomorrow, so neither slot has already passed.
            closedToday: true,
            isSquadBooking: squad,
            requiredConsoleCount: squad ? 3 : 1,
            appOffer: offer,
          ),
        ),
      );
      await tester.pumpAndSettle();
      return offer;
    }

    Future<void> tapSlot(WidgetTester tester, String label, int i) async {
      await tester.tap(find.text(label).at(i));
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pumpAndSettle();
    }

    testWidgets('tags covered slots, even when the offer loads late', (
      tester,
    ) async {
      final offer = await open(tester, squad: false);
      expect(find.text('30% off'), findsNothing);
      final now = DateTime.now();
      offer.value = AppOffer(
        percentOff: 30,
        endsAt: DateTime.utc(now.year, now.month, now.day + 1, 12),
      );
      await tester.pumpAndSettle();
      expect(find.text('30% off'), findsOneWidget);
      expect(
        tester.getCenter(find.text('30% off')).dy,
        lessThan(tester.getCenter(find.text('12:00 PM – 1:00 PM')).dy),
      );
      await tapSlot(tester, 'Any PC', 0);
      expect(find.text('₹70'), findsOneWidget);
    });

    testWidgets('squad total is the bill for the picked slots', (tester) async {
      await open(tester);
      expect(find.text('Squad -3%'), findsOneWidget);
      await tapSlot(tester, '3 PCs', 1);
      expect(repo.asked.last, [12]);
      expect(find.text('₹291'), findsOneWidget);
      await tapSlot(tester, '3 PCs', 0);
      expect(repo.asked.last, [11, 12]);
      expect(find.text('₹494.70'), findsOneWidget);
      expect(find.text('Save ₹15.3'), findsOneWidget);
    });

    testWidgets('squad total falls back to list prices', (tester) async {
      repo.fail = true;
      await open(tester);
      await tapSlot(tester, '3 PCs', 0);
      expect(find.text('₹210'), findsOneWidget);
    });
  });
}
