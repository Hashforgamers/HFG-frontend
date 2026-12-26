/// What the gamer pays for a booking, line by line.
typedef BookingBill = ({
  double slots,
  double controllers,
  double squadDiscount,
  double voucherDiscount,
  double total,
});

double _num(dynamic value) => value is num
    ? value.toDouble()
    : double.tryParse(value?.toString() ?? '') ?? 0;

/// Prices a booking from the server's [estimate].
///
/// `checkout` is the exact bill for these slots on this day and is used as is.
/// Older servers leave it out; then the per-slot estimate is multiplied by
/// [timeBlocks], or [listedSlots] is used when there is no estimate at all.
BookingBill bookingBill({
  required Map<String, dynamic> estimate,
  required int timeBlocks,
  required double listedSlots,
  required double food,
  required num voucherPercent,
}) {
  final checkout = estimate['checkout'];
  final double slots, controllers, squadDiscount, gaming, discountable;
  if (checkout is Map) {
    slots = _num(checkout['slots_total']);
    controllers = _num(checkout['extra_controller_total']);
    squadDiscount = _num(checkout['squad_discount_total']);
    gaming = _num(checkout['total']);
    discountable = slots + food;
  } else {
    final engine = estimate['pricing_engine'];
    final perSlot = engine is Map ? _num(engine['slot_base_total']) : 0.0;
    slots = perSlot > 0 && timeBlocks > 0 ? perSlot * timeBlocks : listedSlots;
    // Charged once per booking, not per slot.
    controllers = engine is Map ? _num(engine['extra_controller_total']) : 0.0;
    squadDiscount = engine is Map
        ? _num(engine['squad_discount_amount']) * timeBlocks
        : 0.0;
    gaming = slots + controllers - squadDiscount;
    discountable = slots + controllers + food;
  }
  final voucherDiscount = discountable * voucherPercent.clamp(0, 100) / 100;
  final total = gaming + food - voucherDiscount;
  return (
    slots: slots,
    controllers: controllers,
    squadDiscount: squadDiscount,
    voucherDiscount: voucherDiscount,
    total: total < 0 ? 0.0 : double.parse(total.toStringAsFixed(2)),
  );
}

/// Hash Wallet refuses amounts with paise.
bool isWholeRupees(double amount) => (amount * 100).round() % 100 == 0;
