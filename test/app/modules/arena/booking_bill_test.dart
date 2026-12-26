import 'package:flutter_test/flutter_test.dart';
import 'package:hash/app/modules/arena/views/booking_summary/booking_bill.dart';

void main() {
  test('uses the exact checkout bill when the server sends one', () {
    final bill = bookingBill(
      estimate: {
        'checkout': {
          'slots_total': 200,
          'extra_controller_total': 40,
          'squad_discount_total': 20,
          'total': 220,
        },
        'pricing_engine': {'slot_base_total': 999},
      },
      timeBlocks: 2,
      listedSlots: 150,
      food: 50,
      voucherPercent: 10,
    );
    expect(bill.voucherDiscount, 25);
    expect(bill.total, 245);
  });

  test('charges controllers once per booking on older servers', () {
    final bill = bookingBill(
      estimate: {
        'pricing_engine': {
          'slot_base_total': 100,
          'extra_controller_total': 30,
          'squad_discount_amount': 5,
        },
      },
      timeBlocks: 3,
      listedSlots: 0,
      food: 0,
      voucherPercent: 0,
    );
    expect(bill.controllers, 30);
    expect(bill.total, 315);
  });

  test('falls back to the listed prices and never goes below zero', () {
    BookingBill bill(num percent) => bookingBill(
      estimate: const {},
      timeBlocks: 1,
      listedSlots: 66.5,
      food: 0,
      voucherPercent: percent,
    );
    expect(bill(0).total, 66.5);
    expect(bill(150).total, 0);
    expect(isWholeRupees(66.5), isFalse);
    expect(isWholeRupees(66), isTrue);
  });
}
