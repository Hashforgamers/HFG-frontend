import 'package:flutter/material.dart';
import 'package:hash/app/modules/arena/models/app_offer.dart';
import 'package:hash/app/modules/arena/views/booking_design.dart';
import 'package:google_fonts/google_fonts.dart';

/// Tells the gamer about the cafe's app-only offer. Draws nothing without one.
class AppOfferBanner extends StatelessWidget {
  const AppOfferBanner({super.key, required this.offer});

  final AppOffer? offer;

  @override
  Widget build(BuildContext context) {
    final offer = this.offer;
    if (offer == null || !offer.isLive) return const SizedBox.shrink();
    return BookingCard(
      margin: const EdgeInsets.only(bottom: 16),
      padding: const EdgeInsets.all(14),
      child: Row(
        children: [
          const Icon(
            Icons.local_offer_rounded,
            color: BookingColors.success,
            size: 22,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${offer.label} in the Hash app',
                  style: GoogleFonts.inter(
                    color: BookingColors.textPrimary,
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  'Valid till ${offer.endsAtText}, for slots that end by then.',
                  style: GoogleFonts.inter(
                    color: BookingColors.textSecondary,
                    fontSize: 13,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
