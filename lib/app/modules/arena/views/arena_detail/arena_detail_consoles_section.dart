import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:hash/app/modules/home/widgets/home_design.dart';
import 'package:hash/core/localization/app_region.dart';
import 'package:hash/core/repositories/remote/vendor_games_merger.dart';
import 'package:hash/utils/widgets/home_section_title.dart';
import 'package:hash/utils/widgets/loader.dart';

class ArenaDetailConsolesSection extends StatelessWidget {
  final RxBool isLoading;
  final RxList<dynamic> games;

  /// Called with the booking ID of the tapped console.
  final ValueChanged<int>? onConsoleTap;

  const ArenaDetailConsolesSection({
    super.key,
    required this.isLoading,
    required this.games,
    this.onConsoleTap,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const HomeSectionTitle(title: 'Choose your ', accent: 'Setup'),
        const SizedBox(height: 4),
        Text(
          'Tap a console to start booking',
          style: HomeTokens.body(HomeTokens.textTertiary, size: 12.5),
        ),
        const SizedBox(height: 14),
        Obx(() {
          if (isLoading.value) {
            return const SizedBox(
              height: 72,
              child: Center(child: AppLinearLoader()),
            );
          }
          final consoles = bookableConsoles(games);
          if (consoles.isEmpty) {
            return Text(
              'No consoles can be booked here right now.',
              style: HomeTokens.body(HomeTokens.textSecondary, size: 13),
            );
          }
          // One grouped list instead of a grid of separate cards.
          return Container(
            decoration: BoxDecoration(
              color: HomeTokens.surface,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: HomeTokens.hairline),
            ),
            clipBehavior: Clip.antiAlias,
            child: Column(
              children: [
                for (var i = 0; i < consoles.length; i++) ...[
                  if (i > 0)
                    const Divider(
                      height: 1,
                      thickness: 0.5,
                      indent: 60,
                      color: HomeTokens.hairline,
                    ),
                  _consoleRow(consoles[i]),
                ],
              ],
            ),
          );
        }),
      ],
    );
  }

  Widget _consoleRow(BookableConsole console) {
    final label = console.label;
    final fallbackIcon = _getConsoleFallbackIcon(label);
    final imageUrl = _getConsoleImage(label);
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onConsoleTap == null
            ? null
            : () => onConsoleTap!(console.bookingId),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 10, 12),
          child: Row(
            children: [
              SizedBox(
                width: 28,
                height: 28,
                child: imageUrl.isEmpty
                    ? _iconBadge(fallbackIcon, _badgeColor(label))
                    : Image.network(
                        imageUrl,
                        fit: BoxFit.contain,
                        errorBuilder: (_, _, _) =>
                            _iconBadge(fallbackIcon, _badgeColor(label)),
                      ),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.inter(
                    color: HomeTokens.textPrimary,
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              if (console.price > 0)
                Text(
                  'from ${Money.format(console.price)}',
                  style: HomeTokens.body(HomeTokens.textSecondary, size: 13),
                ),
              const SizedBox(width: 4),
              const Icon(
                Icons.chevron_right_rounded,
                color: HomeTokens.textTertiary,
                size: 20,
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// Setups without a brand logo get a filled round badge in the same
  /// style as the PC / Xbox / PlayStation logos.
  Widget _iconBadge(IconData icon, Color color) => Container(
    decoration: BoxDecoration(shape: BoxShape.circle, color: color),
    alignment: Alignment.center,
    child: Icon(icon, color: Colors.white, size: 16),
  );

  Color _badgeColor(String consoleName) {
    final lower = consoleName.toLowerCase();
    if (lower.contains('racing') || lower.contains('rig')) {
      return const Color(0xFFE5533D);
    }
    if (lower.contains('room')) return const Color(0xFF0F9D8A);
    if (lower.contains('vr')) return const Color(0xFF7B4DDB);
    if (lower.contains('arcade')) return const Color(0xFFE8A23A);
    if (lower.contains('switch') || lower.contains('nintendo')) {
      return const Color(0xFFE60012);
    }
    return const Color(0xFF3A3F4A);
  }

  String _getConsoleImage(String consoleName) {
    final lower = consoleName.toLowerCase();
    if (lower.contains('xbox')) {
      return 'https://res.cloudinary.com/dxjjigepf/image/upload/v1755075086/xbox_fmz0bn.png';
    }
    if (lower.contains('playstation') || lower.contains('ps')) {
      return 'https://res.cloudinary.com/dxjjigepf/image/upload/v1755075082/ps_krf4kw.png';
    }
    if (lower.contains('vr')) {
      return 'https://res.cloudinary.com/dxjjigepf/image/upload/v1755075086/vr_rzqkbq.png';
    }
    if (lower.contains('switch') || lower.contains('nintendo')) {
      return 'https://res.cloudinary.com/dxjjigepf/image/upload/v1755075079/gaming-pad-01_byibeu.png';
    }
    if (lower.contains('vip') && lower.contains('room')) {
      return 'https://res.cloudinary.com/dxjjigepf/image/upload/v1755075079/crown_mzzqhy.png';
    }
    if (lower.contains('pc')) {
      return 'https://res.cloudinary.com/dxjjigepf/image/upload/v1755075080/pc_ah5ulv.png';
    }
    return '';
  }

  IconData _getConsoleFallbackIcon(String consoleName) {
    final lower = consoleName.toLowerCase();
    if (lower.contains('xbox')) {
      return Icons.gamepad_rounded;
    }
    if (lower.contains('playstation') || lower.contains('ps')) {
      return Icons.sports_esports_rounded;
    }
    if (lower.contains('vr')) {
      return Icons.view_in_ar_rounded;
    }
    if (lower.contains('switch') || lower.contains('nintendo')) {
      return Icons.gamepad_rounded;
    }
    if (lower.contains('steam') || lower.contains('deck')) {
      return Icons.sports_esports_outlined;
    }
    if (lower.contains('arcade')) {
      return Icons.videogame_asset_rounded;
    }
    if (lower.contains('racing') || lower.contains('rig')) {
      return Icons.sports_motorsports_rounded;
    }
    if (lower.contains('simulator')) {
      return Icons.rocket_launch_rounded;
    }
    if (lower.contains('private') && lower.contains('room')) {
      return Icons.meeting_room_rounded;
    }
    if (lower.contains('vip') && lower.contains('room')) {
      return Icons.workspace_premium_rounded;
    }
    if (lower.contains('bootcamp') && lower.contains('room')) {
      return Icons.groups_2_rounded;
    }
    return Icons.desktop_windows_rounded;
  }
}
