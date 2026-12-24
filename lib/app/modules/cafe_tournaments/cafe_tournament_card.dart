import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:hash/app/modules/tournaments/ui/tournament_theme.dart';
import 'package:hash/app/modules/tournaments/ui/tournament_widgets.dart';
import 'package:hash/app/routes/app_routes.dart';

import 'cafe_tournament_api.dart';
import 'cafe_tournament_models.dart';

Future<void> openCafeTournament(String id, {String? teamId}) async {
  await Get.toNamed(
    AppRoutes.CAFE_TOURNAMENT,
    arguments: {'id': id, 'team_id': ?teamId},
    preventDuplicates: false,
  );
}

String cupFee(CafeTournament t) =>
    t.fee <= 0 ? 'Free' : '${money(t.fee)} a ${t.isSolo ? 'player' : 'team'}';

String cupPrize(CupPrize p) => p.label ?? money(p.amount);

/// "Live" / "Finished" / "Canceled"; nothing for an upcoming tournament.
Widget? cupFlag(String flag, {bool canceled = false}) => canceled
    ? const TPill('Canceled', color: CT.error)
    : switch (flag) {
        'live' => const TPill('Live', color: CT.error),
        'completed' => const TPill('Finished', color: CT.muted),
        _ => null,
      };

class CafeTournamentCard extends StatelessWidget {
  final CafeTournament t;
  const CafeTournamentCard(this.t, {super.key});

  @override
  Widget build(BuildContext context) {
    final prizes = t.prizes;
    final flag = cupFlag(t.flag, canceled: t.canceled);
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Material(
        color: CT.surface,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: const BorderSide(color: CT.outline),
        ),
        child: InkWell(
          onTap: () => openCafeTournament(t.id),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Text(
                        t.title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: CT.headline(16),
                      ),
                    ),
                    if (flag != null) ...[const SizedBox(width: 8), flag],
                  ],
                ),
                const SizedBox(height: 2),
                Text(
                  [
                    if (t.game.isNotEmpty) t.game,
                    fmtDateTime(t.startAt),
                    ?t.hostedBy,
                  ].join(' · '),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: CT.body(13),
                ),
                const SizedBox(height: 8),
                Text(
                  [
                    cupFee(t),
                    if (prizes.isNotEmpty) '1st: ${cupPrize(prizes.first)}',
                    t.spotsLabel,
                  ].join(' · '),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: CT.body(13, color: CT.onSurface, w: FontWeight.w600),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Cafe tournaments under a heading: those of one cafe with [vendorId], else
/// of all cafes. Takes no space while loading, when empty or on a failure.
class CafeTournamentsSection extends StatefulWidget {
  final Widget title;
  final int? vendorId;
  final EdgeInsets padding;
  final CafeTournamentApi api;
  const CafeTournamentsSection({
    super.key,
    required this.title,
    this.vendorId,
    this.padding = EdgeInsets.zero,
    this.api = const CafeTournamentApi(),
  });

  @override
  State<CafeTournamentsSection> createState() => _CafeTournamentsSectionState();
}

class _CafeTournamentsSectionState extends State<CafeTournamentsSection> {
  /// The rest stay behind "Show all", so they do not push the page away.
  static const _preview = 3;
  List<CafeTournament> _items = const [];
  bool _showAll = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final items = await widget.api.list(
        vendorId: widget.vendorId,
        limit: widget.vendorId == null ? 30 : 20,
      );
      if (!mounted) return;
      setState(
        () =>
            _items = items.where((t) => t.id.isNotEmpty && !t.isOver).toList(),
      );
    } catch (e) {
      debugPrint('Cafe tournaments not loaded: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_items.isEmpty) return const SizedBox.shrink();
    final shown = _showAll ? _items : _items.take(_preview);
    return Padding(
      padding: widget.padding,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          widget.title,
          const SizedBox(height: 12),
          for (final t in shown) CafeTournamentCard(t),
          if (shown.length < _items.length)
            TextButton(
              onPressed: () => setState(() => _showAll = true),
              child: Text(
                'Show all ${_items.length}',
                style: CT.headline(14, color: CT.primary),
              ),
            ),
        ],
      ),
    );
  }
}
