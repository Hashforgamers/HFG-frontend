import 'dart:async';
import 'dart:math';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:hash/app/data/services/user_controller.dart';
import 'package:hash/app/modules/tournaments/data/tournament_api.dart';
import 'package:hash/app/modules/tournaments/data/tournament_models.dart';
import 'package:hash/app/modules/tournaments/ui/tournament_theme.dart';
import 'package:hash/app/modules/tournaments/ui/tournament_widgets.dart';
import 'package:hash/app/routes/app_routes.dart';
import 'package:hash/core/service/deeplink_service.dart';
import 'package:hash/core/utils/share_origin.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
import 'package:share_plus/share_plus.dart';

import 'cafe_tournament_api.dart';
import 'cafe_tournament_card.dart';
import 'cafe_tournament_models.dart';

/// A tournament hosted by a gaming cafe: enter, invite, check in, bracket and
/// results. The entry fee is only ever paid at the cafe's counter.
///
/// Arguments: `{'id': ..., 'team_id': ...}`; `team_id` comes from an invite.
class CafeTournamentView extends StatefulWidget {
  final CafeTournamentApi api;
  const CafeTournamentView({super.key, this.api = const CafeTournamentApi()});

  @override
  State<CafeTournamentView> createState() => _CafeTournamentViewState();
}

class _CafeTournamentViewState extends State<CafeTournamentView>
    with WidgetsBindingObserver {
  final _args = jsonMap(Get.arguments);
  late final String _id = jsonStr(_args['id']) ?? '';
  late final String? _inviteTeamId = jsonStr(_args['team_id']);

  final _teamName = TextEditingController();
  final _players = TextEditingController();
  final _phone = TextEditingController();
  Map<String, String> _fieldErrors = const {};

  Timer? _timer;
  CafeTournament? _t;
  List<CupMatch> _matches = const [];
  CupEntry? _entry;
  bool _signedIn = false;
  bool _busy = false;
  bool _ownTeam = false;
  bool _prefilled = false;
  Object? _error;

  /// Bumped by every load and action, so an older reply never overwrites a
  /// newer one.
  int _version = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _load();
    _timer = Timer.periodic(const Duration(seconds: 30), (_) {
      final state = WidgetsBinding.instance.lifecycleState;
      if (state == null || state == AppLifecycleState.resumed) _refresh();
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _timer?.cancel();
    _teamName.dispose();
    _players.dispose();
    _phone.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _refresh();
  }

  void _refresh() {
    if (!_busy && _t?.isOver != true) _load();
  }

  Future<void> _load() async {
    final version = ++_version;
    try {
      final signedIn = await widget.api.isSignedIn;
      final (t, matches, entry) = await (
        widget.api.details(_id),
        widget.api.matches(_id),
        signedIn ? widget.api.entry(_id) : Future<CupEntry?>.value(),
      ).wait;
      if (!mounted || version != _version) return;
      setState(() {
        _t = t;
        _matches = matches;
        _entry = entry;
        _signedIn = signedIn;
        _error = null;
      });
      _prefill(t);
    } catch (e) {
      if (!mounted || version != _version) return;
      // A failed refresh keeps what is on screen.
      if (_t == null) setState(() => _error = _firstError(e));
    }
  }

  static Object _firstError(Object e) => e is ParallelWaitError
      ? switch (e.errors) {
          (final AsyncError a, _, _) => a.error,
          (_, final AsyncError b, _) => b.error,
          (_, _, final AsyncError c) => c.error,
          _ => e,
        }
      : e;

  void _prefill(CafeTournament t) {
    if (_prefilled || !Get.isRegistered<UserController>()) return;
    _prefilled = true;
    final user = Get.find<UserController>().user.value;
    if (_phone.text.isEmpty) {
      _phone.text = user.contact?.electronicAddress?.mobileNo ?? '';
    }
    if (t.isSolo && _teamName.text.isEmpty) {
      _teamName.text = user.gameUserName ?? '';
    }
  }

  // ------------------------------------------------------------------ actions

  /// Runs an entry action. Whatever goes wrong, the player sees the server's
  /// text; a 409 means our state is old, so it is loaded again.
  Future<void> _run(Future<CupEntry?> Function() action) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _fieldErrors = const {};
    });
    _version++;
    try {
      final entry = await action();
      if (!mounted) return;
      setState(() => _entry = entry);
      unawaited(_load());
    } catch (e) {
      final error = TournamentApiException.from(e);
      final body = e is DioException ? e.response?.data : null;
      final field = body is Map ? jsonStr(body['field']) : null;
      if (mounted) {
        if (const {'team_name', 'players', 'contact_phone'}.contains(field)) {
          setState(() => _fieldErrors = {field!: error.message});
        } else {
          toast(error.message, error: true);
        }
        if (error.status == 409 || error.status == 404) unawaited(_load());
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Sends a signed-out player to sign in, then back here.
  Future<bool> _needsSignIn() async {
    if (_signedIn) return false;
    if (Get.isRegistered<DeepLinkService>()) {
      await Get.find<DeepLinkService>().storePendingLink(
        Uri.parse(cupLink(_id, teamId: _inviteTeamId)),
      );
    }
    unawaited(Get.offAllNamed(AppRoutes.LOGIN));
    return true;
  }

  Future<void> _enter(CafeTournament t) async {
    if (await _needsSignIn()) return;
    final name = _teamName.text.trim();
    final phone = _phone.text.replaceAll(RegExp(r'\D'), '');
    final players = t.isSolo
        ? const <String>[]
        : _players.text
              .split(RegExp(r'[\n,]'))
              .map((p) => p.trim())
              .where((p) => p.isNotEmpty)
              .toList();
    final maxPlayers = t.maxTeamSize - 1;
    final errors = {
      if (name.isEmpty)
        'team_name': t.isSolo ? 'Enter your name.' : 'Enter a team name.',
      if (players.length > maxPlayers)
        'players': 'You can add up to $maxPlayers teammates.',
      if (phone.length < 10 || phone.length > 15)
        'contact_phone': 'Enter a phone number with 10 to 15 digits.',
    };
    if (errors.isNotEmpty) {
      setState(() => _fieldErrors = errors);
      return;
    }
    await _run(
      () =>
          widget.api.enter(_id, teamName: name, phone: phone, players: players),
    );
  }

  Future<void> _join() async {
    if (await _needsSignIn()) return;
    await _run(() => widget.api.join(_id, _inviteTeamId!));
  }

  Future<void> _leave() async {
    final sure = await confirmAction(
      'Leave this tournament?',
      'Your place goes to someone else.',
      confirm: 'Leave',
      destructive: true,
    );
    if (!sure) return;
    await _run(() async {
      await widget.api.leave(_id);
      return null;
    });
  }

  void _share(CafeTournament t, BuildContext context) =>
      SharePlus.instance.share(
        ShareParams(
          text: '${t.title}\n${cupFee(t)}\n${cupLink(t.id)}',
          sharePositionOrigin: shareOriginRect(context),
        ),
      );

  void _invite(CafeTournament t, CupEntry entry) => openLink(
    Uri.https('wa.me', '/', {
      'text':
          'Join my team ${entry.teamName} for ${t.title}: '
          '${cupLink(t.id, teamId: entry.teamId)}',
    }).toString(),
  );

  // --------------------------------------------------------------------- view

  @override
  Widget build(BuildContext context) {
    final t = _t;
    return Scaffold(
      backgroundColor: CT.bg,
      appBar: tAppBar(
        'Tournament',
        actions: [
          if (t != null)
            Builder(
              builder: (context) => IconButton(
                tooltip: 'Share',
                icon: const Icon(PhosphorIconsBold.shareNetwork),
                onPressed: () => _share(t, context),
              ),
            ),
        ],
      ),
      body: t == null
          ? _error == null
                ? const TLoading()
                : Center(
                    child: TMessage.error(_error!, () {
                      setState(() => _error = null);
                      _load();
                    }),
                  )
          : RefreshIndicator(
              color: CT.primary,
              backgroundColor: CT.surfaceHigh,
              onRefresh: _load,
              child: ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 48),
                children: _content(t),
              ),
            ),
    );
  }

  List<Widget> _content(CafeTournament t) {
    // A canceled tournament shows only why.
    if (t.canceled) {
      return [
        ..._heading(t),
        _panel('This tournament was canceled', [?t.cancelReason]),
      ];
    }
    final results = t.results;
    return [
      if (t.bannerUrl != null) ...[
        TBanner(t.bannerUrl, height: 170, radius: BorderRadius.circular(20)),
        const SizedBox(height: 16),
      ],
      ..._heading(t),
      if (results.isNotEmpty) ..._results(t, results),
      if (results.isEmpty || _entry != null) _stateCard(t),
      ..._facts(t),
      if (t.prizes.isNotEmpty) ..._prizes(t),
      if (t.sponsors.isNotEmpty) ..._sponsors(t),
      if (t.isPointsTable && t.teams.isNotEmpty && results.isEmpty)
        ..._standings(t),
      if (!t.isPointsTable && _matches.isNotEmpty) ...[
        const TSectionTitle('Bracket'),
        CupBracket(_matches, myTeamId: _entry?.teamId),
      ],
      if (t.description != null) ..._text('About', t.description!),
      if (t.rules != null) ..._text('Rules', t.rules!),
    ];
  }

  List<Widget> _heading(CafeTournament t) {
    final flag = cupFlag(t.flag, canceled: t.canceled);
    return [
      if (flag != null) ...[
        Align(alignment: Alignment.centerLeft, child: flag),
        const SizedBox(height: 8),
      ],
      Text(t.title, style: CT.display(24)),
      if (t.presenter != null)
        Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Text(
            'Presented by ${t.presenter}',
            style: CT.body(14, color: CT.gold, w: FontWeight.w600),
          ),
        ),
      const SizedBox(height: 4),
      Text(
        [if (t.game.isNotEmpty) t.game, ?t.hostedBy].join(' · '),
        style: CT.body(14),
      ),
      const SizedBox(height: 16),
    ];
  }

  Widget _panel(
    String title,
    List<String> lines, {
    List<Widget> actions = const [],
  }) => TPanel(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title, style: CT.headline(16)),
        for (final line in lines)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(line, style: CT.body(14)),
          ),
        for (final action in actions) ...[const SizedBox(height: 12), action],
      ],
    ),
  );

  Widget _stateCard(CafeTournament t) {
    final entry = _entry;
    final leave = [
      if (entry != null && entry.canLeave)
        TButton.secondary('I cannot play', onTap: _busy ? null : _leave),
    ];
    switch (CupState.of(t, entry, _matches)) {
      case CupState.canceled:
        return _panel('This tournament was canceled', [?t.cancelReason]);
      case CupState.removed:
        return _panel('The cafe removed this entry', ['Ask at the counter.']);
      case CupState.unpaid:
        return _panel(
          'Entered, not paid yet',
          [
            'Pay ${money(entry!.due)} at the cafe to confirm your place.',
            ..._team(t, entry),
          ],
          actions: [..._inviteButton(t, entry), ...leave],
        );
      case CupState.checkIn:
        return _panel(
          'Check-in is open',
          _team(t, entry!),
          actions: [
            TButton(
              'I am at the cafe, check in',
              busy: _busy,
              onTap: () => _run(() => widget.api.checkIn(_id)),
            ),
            ..._inviteButton(t, entry),
            ...leave,
          ],
        );
      case CupState.bracket:
        return _panel(_nextMatchText(t, entry!), [
          if (entry.checkedIn) 'You are checked in.',
          ..._team(t, entry),
        ], actions: leave);
      case CupState.entered:
        return _panel(
          t.isCompleted ? 'You played in this tournament' : 'You are in',
          [
            if (entry!.checkedIn)
              'You are checked in.'
            else if (!t.isOver && t.checkInStartsAt != null)
              'Check-in opens ${fmtDateTime(t.checkInStartsAt)}.',
            ..._team(t, entry),
          ],
          actions: [..._inviteButton(t, entry), ...leave],
        );
      case CupState.open:
        return _inviteTeamId != null && !_ownTeam && !t.isSolo
            ? _joinCard(t)
            : _form(t);
      case CupState.full:
        // A full tournament can still have an open seat in the invited team.
        return _inviteTeamId != null && !t.isSolo
            ? _joinCard(t)
            : _panel('All places are taken', const []);
      case CupState.closed:
        return _panel('Online entries are closed', const []);
    }
  }

  String _nextMatchText(CafeTournament t, CupEntry entry) {
    final match = nextMatch(_matches, entry.teamId);
    if (match != null) {
      final rival = match.teamAId == entry.teamId
          ? match.teamBName
          : match.teamAName;
      return rival == null
          ? 'Waiting for your next opponent'
          : 'Your next match is against $rival';
    }
    if (t.isCompleted) return 'You played in this tournament';
    final lost = _matches.any(
      (m) =>
          m.has(entry.teamId) &&
          m.winnerId != null &&
          m.winnerId != entry.teamId,
    );
    return lost ? 'You are out of this tournament' : 'You are in';
  }

  List<String> _team(CafeTournament t, CupEntry entry) => [
    if (entry.teamName.isNotEmpty)
      t.isSolo || entry.players.isEmpty
          ? entry.teamName
          : '${entry.teamName}: ${entry.players.join(', ')}',
  ];

  List<Widget> _inviteButton(CafeTournament t, CupEntry entry) => [
    if (entry.openSeats > 0 && !t.isOver)
      TButton.secondary(
        'Invite on WhatsApp',
        icon: PhosphorIconsBold.whatsappLogo,
        onTap: () => _invite(t, entry),
      ),
  ];

  Widget _joinCard(CafeTournament t) {
    final team = t.teams.firstWhereOrNull((x) => x.id == _inviteTeamId)?.name;
    return _panel(
      team == null ? 'You are invited to a team' : 'Join $team',
      const [],
      actions: [
        TButton('Join the team', busy: _busy, onTap: _join),
        if (t.registrationOpen)
          TButton.secondary(
            'Enter my own team',
            onTap: _busy ? null : () => setState(() => _ownTeam = true),
          ),
      ],
    );
  }

  Widget _form(CafeTournament t) {
    Widget field(
      String key,
      String label,
      TextEditingController controller, {
      String? helper,
      TextInputType? keyboard,
      int lines = 1,
    }) => TextField(
      controller: controller,
      keyboardType: keyboard,
      minLines: lines,
      maxLines: lines,
      style: CT.body(14.5, color: CT.onSurface),
      decoration: tInput('', label: label).copyWith(
        helperText: helper,
        helperMaxLines: 2,
        helperStyle: CT.body(12),
        errorText: _fieldErrors[key],
        errorMaxLines: 3,
      ),
    );
    final maxPlayers = t.maxTeamSize - 1;
    return _panel(
      t.isSolo ? 'Enter this tournament' : 'Enter your team',
      [
        t.fee > 0
            ? '${cupFee(t)}, paid at the cafe. Nothing is charged here.'
            : 'Free to enter.',
        if (t.registrationDeadline != null)
          'Enter until ${fmtDateTime(t.registrationDeadline)}.',
      ],
      actions: [
        field(
          'team_name',
          t.isSolo ? 'Name to show in the bracket' : 'Team name',
          _teamName,
        ),
        if (!t.isSolo && maxPlayers > 0)
          field(
            'players',
            'Teammates (optional)',
            _players,
            helper:
                'One name per line, up to $maxPlayers. You can also invite '
                'them later.',
            keyboard: TextInputType.multiline,
            lines: min(maxPlayers, 4),
          ),
        field(
          'contact_phone',
          'Phone number',
          _phone,
          helper: 'Only the cafe sees it.',
          keyboard: TextInputType.phone,
        ),
        TButton('Enter', busy: _busy, onTap: () => _enter(t)),
      ],
    );
  }

  List<Widget> _facts(CafeTournament t) => [
    const SizedBox(height: 8),
    for (final (icon, label, value) in [
      (PhosphorIconsBold.calendarBlank, 'Starts', fmtDateTime(t.startAt)),
      (PhosphorIconsBold.ticket, 'Entry', cupFee(t)),
      (
        PhosphorIconsBold.users,
        'Teams',
        t.isSolo
            ? 'Solo'
            : t.maxTeamSize > t.teamSize
            ? '${t.teamSize} players, up to ${t.maxTeamSize} with substitutes'
            : '${t.teamSize} players',
      ),
      (PhosphorIconsBold.chartBar, 'Places', t.spotsLabel),
      if (t.server != null) (PhosphorIconsBold.globe, 'Server', t.server!),
      if (t.mapPool != null) (PhosphorIconsBold.mapTrifold, 'Maps', t.mapPool!),
    ])
      Padding(
        padding: const EdgeInsets.only(top: 12),
        child: TFact(icon, label, value),
      ),
  ];

  Widget _line(String left, String right, {bool mine = false}) => Container(
    padding: const EdgeInsets.symmetric(vertical: 12),
    decoration: CT.card(),
    child: Row(
      children: [
        Expanded(
          child: Text(
            left,
            style: CT.body(
              14.5,
              color: mine ? CT.primary : CT.onSurface,
              w: mine ? FontWeight.w700 : FontWeight.w400,
            ),
          ),
        ),
        if (right.isNotEmpty) ...[
          const SizedBox(width: 12),
          Flexible(
            child: Text(
              right,
              textAlign: TextAlign.end,
              style: CT.headline(14.5),
            ),
          ),
        ],
      ],
    ),
  );

  bool _isMine(CupTeam team) => team.id.isNotEmpty && team.id == _entry?.teamId;

  List<Widget> _results(CafeTournament t, List<CupTeam> results) => [
    const TSectionTitle('Results'),
    for (final team in results)
      _line('#${team.finalRank}  ${team.name}', switch (t.prizeFor(
        team.finalRank,
      )) {
        final prize? => cupPrize(prize),
        null => '',
      }, mine: _isMine(team)),
    const SizedBox(height: 16),
  ];

  List<Widget> _standings(CafeTournament t) => [
    const TSectionTitle('Points table'),
    for (final (i, team) in t.standings.indexed)
      _line(
        '${team.rank ?? i + 1}.  ${team.name}',
        '${team.points}',
        mine: _isMine(team),
      ),
  ];

  List<Widget> _prizes(CafeTournament t) => [
    const TSectionTitle('Prizes'),
    for (final p in t.prizes)
      _line(p.rank == null ? 'Prize' : 'Place ${p.rank}', cupPrize(p)),
    if (t.prizeSponsor != null)
      Padding(
        padding: const EdgeInsets.only(top: 8),
        child: Text('Prizes from ${t.prizeSponsor}', style: CT.body(13)),
      ),
  ];

  List<Widget> _sponsors(CafeTournament t) => [
    const TSectionTitle('Sponsors'),
    Wrap(
      spacing: 12,
      runSpacing: 12,
      children: [
        for (final s in t.sponsors)
          Semantics(
            label: s.name,
            button: s.url != null,
            child: Material(
              color: Colors.white,
              borderRadius: BorderRadius.circular(12),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: s.url == null ? null : () => _openSponsor(s.url!),
                child: Container(
                  width: 140,
                  height: 72,
                  padding: const EdgeInsets.all(10),
                  alignment: Alignment.center,
                  child: s.logoUrl == null
                      ? _sponsorName(s)
                      : CachedNetworkImage(
                          imageUrl: s.logoUrl!,
                          fit: BoxFit.contain,
                          errorWidget: (_, _, _) => _sponsorName(s),
                        ),
                ),
              ),
            ),
          ),
      ],
    ),
  ];

  Widget _sponsorName(CupSponsor s) => Text(
    s.name,
    maxLines: 2,
    textAlign: TextAlign.center,
    overflow: TextOverflow.ellipsis,
    style: CT.headline(14, color: Colors.black),
  );

  /// The address is typed in by the cafe, so only web pages are opened.
  void _openSponsor(String url) {
    final uri = Uri.tryParse(url);
    if (uri != null && (uri.isScheme('https') || uri.isScheme('http'))) {
      openLink(url);
    }
  }

  List<Widget> _text(String title, String text) => [
    TSectionTitle(title),
    Text(text, style: CT.body(14.5)),
  ];
}

/// Rounds side by side, each match level with the two that feed it.
class CupBracket extends StatelessWidget {
  final List<CupMatch> matches;
  final String? myTeamId;
  const CupBracket(this.matches, {super.key, this.myTeamId});

  @override
  Widget build(BuildContext context) {
    final rounds = bracketRounds(matches);
    if (rounds.isEmpty) return const SizedBox.shrink();
    final slot = MediaQuery.textScalerOf(context).scale(66) + 26;
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final (r, round) in rounds.indexed)
            Container(
              width: 210,
              margin: const EdgeInsets.only(right: 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    r == rounds.length - 1
                        ? 'Final'
                        : r == rounds.length - 2
                        ? 'Semi-finals'
                        : 'Round ${r + 1}',
                    style: CT.headline(13, color: CT.muted),
                  ),
                  SizedBox(
                    height: slot * rounds.first.length,
                    child: Column(
                      children: [
                        for (final m in round)
                          Expanded(
                            child: Center(
                              // An empty first-round place has no match.
                              child: m == null && r == 0 ? null : _match(m),
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _match(CupMatch? m) {
    Widget row(String? id, String? name, int? score) {
      final won = id != null && id == m?.winnerId;
      return Row(
        children: [
          Expanded(
            child: Text(
              name ?? 'To be decided',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: CT.body(
                13,
                color: id != null && id == myTeamId
                    ? CT.primary
                    : name == null
                    ? CT.muted
                    : CT.onSurface,
                w: won ? FontWeight.w700 : FontWeight.w400,
              ),
            ),
          ),
          if (score != null) Text('$score', style: CT.headline(13)),
          if (won)
            const Padding(
              padding: EdgeInsets.only(left: 6),
              child: Icon(
                PhosphorIconsBold.check,
                size: 14,
                color: CT.success,
                semanticLabel: 'Winner',
              ),
            ),
        ],
      );
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: CT.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: CT.outline),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (m != null && m.isBye) ...[
            row(m.teamAId ?? m.teamBId, m.teamAName ?? m.teamBName, null),
            Text('Goes to the next round', style: CT.body(12, color: CT.muted)),
          ] else ...[
            row(m?.teamAId, m?.teamAName, m?.scoreA),
            const SizedBox(height: 4),
            row(m?.teamBId, m?.teamBName, m?.scoreB),
          ],
        ],
      ),
    );
  }
}
