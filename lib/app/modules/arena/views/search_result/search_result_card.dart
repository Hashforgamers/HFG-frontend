import 'dart:ui';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:hash/app/modules/arena/utils/cafe_open_state.dart';
import 'package:hash/app/modules/arena/views/search_result/search_result_feature_chips.dart';
import 'package:hash/core/utils/haptics.dart';

/// Search result in the Home cafe-card style: photo with frosted status
/// pills, then name, rating, address, distance, features and one action.
class SearchResultCard extends StatelessWidget {
  final String title;
  final String type;
  final String imageUrl;
  final String address;
  final List<String> features;
  final CafeOpenState openState;
  final String distanceLabel;
  final String? etaLabel;
  final VoidCallback onViewDetails;

  const SearchResultCard({
    super.key,
    required this.title,
    required this.type,
    required this.imageUrl,
    required this.address,
    required this.features,
    required this.openState,
    required this.distanceLabel,
    required this.etaLabel,
    required this.onViewDetails,
  });

  static const _green = Color(0xFF30D158);
  static const _red = Color(0xFFFF453A);
  static const _card = Color(0xFF1C1C1E);
  static const _secondary = Color(0x99EBEBF5);

  TextStyle _text(double size, Color color, {FontWeight? weight}) =>
      GoogleFonts.inter(
        color: color,
        fontSize: size,
        fontWeight: weight ?? FontWeight.w400,
        letterSpacing: size >= 16 ? -0.35 : -0.1,
        height: 1.25,
      );

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width - 32;
    final dpr = MediaQuery.devicePixelRatioOf(context);
    const imgH = 156.0;
    final distance = etaLabel == null
        ? distanceLabel
        : '$distanceLabel · $etaLabel';

    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Material(
        color: Colors.transparent,
        clipBehavior: Clip.antiAlias,
        shape: const ContinuousRectangleBorder(
          borderRadius: BorderRadius.all(Radius.circular(44)),
        ),
        child: Ink(
          decoration: const ShapeDecoration(
            shape: ContinuousRectangleBorder(
              borderRadius: BorderRadius.all(Radius.circular(44)),
              side: BorderSide(color: Color(0x5900DC00), width: 0.8),
            ),
            color: _card,
          ),
          child: InkWell(
            onTap: () {
              Haptics.selection();
              onViewDetails();
            },
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SizedBox(
                  height: imgH,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      imageUrl.isEmpty
                          ? const ColoredBox(color: Color(0xFF2C2C2E))
                          : CachedNetworkImage(
                              imageUrl: imageUrl,
                              fit: BoxFit.cover,
                              memCacheWidth: (width * dpr).round(),
                              placeholder: (_, _) =>
                                  const ColoredBox(color: Color(0xFF2C2C2E)),
                              errorWidget: (_, _, _) => const ColoredBox(
                                color: Color(0xFF2C2C2E),
                                child: Center(
                                  child: Icon(
                                    Icons.storefront_rounded,
                                    color: Colors.white38,
                                    size: 44,
                                  ),
                                ),
                              ),
                            ),

                      const DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: [
                              Color(0x59000000),
                              Color(0x00000000),
                              Color(0x00000000),
                              Color(0x8C1C1C1E),
                            ],
                            stops: [0, 0.35, 0.6, 1],
                          ),
                        ),
                      ),
                      Positioned(
                        top: 10,
                        left: 10,
                        right: 10,
                        child: Row(
                          children: [
                            if (openState != CafeOpenState.unknown)
                              _glassPill(
                                Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Container(
                                      width: 7,
                                      height: 7,
                                      decoration: BoxDecoration(
                                        color: openState.isOpen ? _green : _red,
                                        shape: BoxShape.circle,
                                      ),
                                    ),
                                    const SizedBox(width: 6),
                                    Text(
                                      openState.label,
                                      style: _text(
                                        12,
                                        Colors.white,
                                        weight: FontWeight.w600,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            const Spacer(),
                            if (type.isNotEmpty)
                              _glassPill(
                                Text(
                                  type,
                                  style: _text(
                                    12,
                                    Colors.white,
                                    weight: FontWeight.w600,
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(
                            child: Text(
                              title,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: _text(
                                18,
                                Colors.white,
                                weight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Text(
                        address,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: _text(13, _secondary),
                      ),
                      const SizedBox(height: 6),
                      Row(
                        children: [
                          const Icon(
                            Icons.near_me_rounded,
                            size: 13,
                            color: _green,
                          ),
                          const SizedBox(width: 5),
                          Flexible(
                            child: Text(
                              distance,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: _text(13, _green, weight: FontWeight.w600),
                            ),
                          ),
                        ],
                      ),
                      if (features.isNotEmpty) ...[
                        const SizedBox(height: 11),
                        SearchResultFeatureChips(features: features),
                      ],
                      const SizedBox(height: 13),
                      _action(),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _action() {
    return Material(
      color: _green,
      shape: const StadiumBorder(),
      child: InkWell(
        customBorder: const StadiumBorder(),
        onTap: () {
          Haptics.selection();
          onViewDetails();
        },
        child: SizedBox(
          height: 44,
          child: Center(
            child: Text(
              openState == CafeOpenState.closedToday
                  ? 'Book another day'
                  : 'Book Now',
              style: _text(15.5, Colors.black, weight: FontWeight.w700),
            ),
          ),
        ),
      ),
    );
  }

  Widget _glassPill(Widget child) => ClipRRect(
    borderRadius: BorderRadius.circular(999),
    child: BackdropFilter(
      filter: ImageFilter.blur(sigmaX: 14, sigmaY: 14),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(
          color: Colors.black.withValues(alpha: 0.35),
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: const Color(0x33FFFFFF), width: 0.5),
        ),
        child: child,
      ),
    ),
  );
}
