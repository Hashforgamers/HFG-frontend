import 'package:hash/app/modules/tournaments/data/tournament_models.dart';

// Models for tournaments hosted by gaming cafes (`/api/events`). Community
// tournaments (`/api/v1/community`) have their own ids and models.

/// The website page of a cafe tournament. With [teamId] it invites a teammate.
String cupLink(String id, {String? teamId}) => Uri.https(
  'www.hashforgamers.com',
  '/cup/$id',
  teamId == null ? null : {'team_id': teamId},
).toString();

/// The brand behind a tournament; [presenter] is shown under the title.
class CupSponsor {
  final Map<String, dynamic> raw;
  const CupSponsor(this.raw);
  String get name => jsonStr(raw['name']) ?? '';
  String? get logoUrl => jsonStr(raw['logo_url']);
  String? get url => jsonStr(raw['url']);
  bool get presenter => raw['presenter'] == true;
}

class CupPrize {
  final Map<String, dynamic> raw;
  const CupPrize(this.raw);
  int? get rank => jsonInt(raw['rank']);
  String? get label => jsonStr(raw['label']);
  double get amount => jsonDouble(raw['amount']);
}

class CupTeam {
  final Map<String, dynamic> raw;
  const CupTeam(this.raw);
  String get id => jsonStr(raw['id']) ?? '';
  String get name => jsonStr(raw['name']) ?? 'Team';
  int? get rank => jsonInt(raw['rank']);

  /// Set only once the cafe publishes the results.
  int? get finalRank => jsonInt(raw['final_rank']);
  num get points => num.tryParse('${raw['points']}') ?? 0;
}

class CafeTournament {
  final Map<String, dynamic> raw;
  const CafeTournament(this.raw);

  String get id => jsonStr(raw['id']) ?? '';
  String get title => jsonStr(raw['title']) ?? 'Tournament';
  String get game => humanizeGame(jsonStr(raw['game']) ?? '');
  String? get description => jsonStr(raw['description']);
  String? get bannerUrl => jsonStr(raw['banner_image_url']);
  String? get hostedBy => jsonStr(raw['hosted_by']);
  String get flag => jsonStr(raw['flag']) ?? '';
  bool get isCompleted => flag == 'completed';
  bool get isLive => flag == 'live';
  bool get canceled => raw['canceled'] == true;
  String? get cancelReason => jsonStr(raw['cancel_reason']);
  bool get isOver => canceled || isCompleted;

  bool get isPointsTable => raw['format'] == 'points_table';
  bool get isSolo => '${raw['team_mode']}'.toLowerCase() == 'solo';
  int get teamSize => jsonInt(raw['team_size']) ?? 1;
  int get maxTeamSize => jsonInt(raw['max_team_size']) ?? teamSize;

  double get fee => jsonDouble(raw['registration_fee']);
  int? get capacity => jsonInt(raw['capacity_team']);
  int get entries => jsonInt(raw['entries_count']) ?? 0;
  int? get spotsLeft => jsonInt(raw['spots_left']);
  bool get registrationOpen => raw['registration_open'] == true;
  DateTime? get registrationDeadline => jsonDate(raw['registration_deadline']);
  DateTime? get startAt => jsonDate(raw['start_at']);
  DateTime? get checkInStartsAt => jsonDate(raw['check_in_starts_at']);

  String? get rules => jsonStr(raw['match_rules']);
  String? get server => jsonStr(raw['server']);
  String? get mapPool => raw['map_pool'] is List
      ? jsonStr((raw['map_pool'] as List).join(', '))
      : jsonStr(raw['map_pool']);

  List<CupPrize> get prizes => _byRank(
    jsonList(raw['prize_breakdown']).map(CupPrize.new).toList(),
    (p) => p.rank,
  );
  CupPrize? prizeFor(int? rank) {
    for (final p in prizes) {
      if (rank != null && p.rank == rank) return p;
    }
    return null;
  }

  /// Named only when a sponsor, not the cafe, gives the prizes.
  String? get prizeSponsor =>
      raw['prize_source'] == 'sponsor' ? jsonStr(raw['sponsor_name']) : null;

  List<CupSponsor> get sponsors =>
      jsonList(raw['sponsors']).map(CupSponsor.new).toList();
  String? get presenter {
    for (final s in sponsors) {
      if (s.presenter && s.name.isNotEmpty) return s.name;
    }
    return null;
  }

  List<CupTeam> get teams => jsonList(raw['teams']).map(CupTeam.new).toList();

  /// Final placings, or empty until the cafe publishes them.
  List<CupTeam> get results => _byRank(
    teams.where((t) => t.finalRank != null).toList(),
    (t) => t.finalRank,
  );
  List<CupTeam> get standings => _byRank(teams, (t) => t.rank);

  String get spotsLabel {
    final team = isSolo ? 'player' : 'team';
    return capacity == null
        ? '$entries $team${entries == 1 ? '' : 's'}'
        : '$entries of $capacity ${team}s';
  }

  static List<T> _byRank<T>(List<T> items, int? Function(T) rank) =>
      items..sort((a, b) => (rank(a) ?? 1 << 30).compareTo(rank(b) ?? 1 << 30));
}

/// `street_fighter` / `valorant` as a name.
String humanizeGame(String slug) => slug
    .split(RegExp(r'[_\-\s]+'))
    .where((w) => w.isNotEmpty)
    .map((w) => w[0].toUpperCase() + w.substring(1))
    .join(' ');

/// This player's entry in a tournament.
class CupEntry {
  final Map<String, dynamic> raw;
  const CupEntry(this.raw);

  /// From `{"entered": bool, "entry": {...}}`; null when not entered.
  static CupEntry? parse(dynamic body) {
    final j = jsonMap(body);
    final entry = jsonMap(j['entry']);
    return j['entered'] == true && entry.isNotEmpty ? CupEntry(entry) : null;
  }

  String get teamId => jsonStr(raw['team_id']) ?? '';
  String get teamName => jsonStr(raw['team_name']) ?? '';
  bool get removed => raw['status'] == 'canceled';
  double get due => jsonDouble(raw['payment_due']);
  bool get checkedIn => raw['checked_in_at'] != null;
  bool get canCheckIn => raw['can_check_in'] == true;
  bool get canLeave => raw['can_leave'] == true;
  int get openSeats => jsonInt(raw['open_seats']) ?? 0;
  List<String> get players => [
    for (final p in jsonList(raw['players'])) ?jsonStr(p['name']),
    ...jsonStrings(raw['guest_players']),
  ];
}

class CupMatch {
  final Map<String, dynamic> raw;
  const CupMatch(this.raw);
  int get round => jsonInt(raw['round_number']) ?? 1;
  int get number => jsonInt(raw['match_number']) ?? 1;
  String? get teamAId => jsonStr(raw['team_a_id']);
  String? get teamBId => jsonStr(raw['team_b_id']);
  String? get teamAName => jsonStr(raw['team_a_name']);
  String? get teamBName => jsonStr(raw['team_b_name']);
  int? get scoreA => jsonInt(raw['team_a_score']);
  int? get scoreB => jsonInt(raw['team_b_score']);
  String? get winnerId => jsonStr(raw['winner_team_id']);
  bool get isBye => raw['is_bye'] == true;
  bool has(String teamId) => teamAId == teamId || teamBId == teamId;
}

/// The bracket as a full tree: match n of a round feeds match ceil(n / 2) of
/// the next. Places the server has not sent (yet) are null.
List<List<CupMatch?>> bracketRounds(List<CupMatch> all) {
  final matches = all.where((m) => m.round >= 1 && m.number >= 1).toList();
  if (matches.isEmpty) return const [];
  // Size of round 1 that has room for every match sent.
  var slots = 1;
  for (final m in matches) {
    while (slots < m.number << (m.round - 1)) {
      slots *= 2;
    }
  }
  final rounds = [
    for (var size = slots; size >= 1; size ~/= 2)
      List<CupMatch?>.filled(size, null),
  ];
  for (final m in matches) {
    rounds[m.round - 1][m.number - 1] = m;
  }
  return rounds;
}

/// The team's next undecided match; [CupMatch.isBye] ones are never played.
CupMatch? nextMatch(List<CupMatch> matches, String teamId) {
  final open =
      matches
          .where((m) => !m.isBye && m.winnerId == null && m.has(teamId))
          .toList()
        ..sort((a, b) => a.round.compareTo(b.round));
  return open.isEmpty ? null : open.first;
}

/// What the card at the top of the tournament shows. The order matters: the
/// first that applies wins.
enum CupState {
  canceled,
  removed,
  unpaid,
  checkIn,
  bracket,
  entered,
  open,
  full,
  closed;

  static CupState of(
    CafeTournament t,
    CupEntry? entry,
    List<CupMatch> matches,
  ) {
    if (t.canceled) return canceled;
    if (entry != null) {
      if (entry.removed) return removed;
      if (entry.due > 0) return unpaid;
      if (entry.canCheckIn) return checkIn;
      return matches.isNotEmpty ? bracket : entered;
    }
    if (t.registrationOpen) return open;
    return t.spotsLeft == 0 ? full : closed;
  }
}
