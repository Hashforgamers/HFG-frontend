import 'package:flutter_test/flutter_test.dart';
import 'package:hash/app/modules/cafe_tournaments/cafe_tournament_models.dart';

CupMatch _m(int round, int number, {String? a, String? b, String? won}) =>
    CupMatch({
      'round_number': round,
      'match_number': number,
      'team_a_id': a,
      'team_b_id': b,
      'winner_team_id': won,
      'is_bye': b == null && a != null && round == 1,
    });

void main() {
  test('a 5-team bracket has three byes in a tree of 4, 2 and 1', () {
    final rounds = bracketRounds([
      _m(1, 1, a: 'a', won: 'a'),
      _m(1, 2, a: 'b', b: 'c'),
      _m(1, 3, a: 'd', won: 'd'),
      _m(1, 4, a: 'e', won: 'e'),
      _m(2, 1, a: 'a'),
    ]);
    expect(rounds.map((r) => r.length), [4, 2, 1]);
    expect(rounds[0].where((m) => m!.isBye).length, 3);
    expect(rounds[1][0]!.teamAId, 'a');
    // Not sent yet, so shown as still to be decided.
    expect(rounds[1][1], isNull);
    expect(rounds[2][0], isNull);
    expect(bracketRounds(const []), isEmpty);
  });

  test('a later round alone still sizes the first one', () {
    expect(bracketRounds([_m(2, 3)]).map((r) => r.length), [8, 4, 2, 1]);
  });

  test('the next match skips byes and decided ones', () {
    final matches = [
      _m(1, 1, a: 'a', won: 'a'),
      _m(1, 2, a: 'b', b: 'c', won: 'b'),
      _m(2, 1, a: 'a', b: 'b'),
    ];
    expect(nextMatch(matches, 'a')!.round, 2);
    expect(nextMatch(matches, 'c'), isNull);
  });

  test('the first state that applies wins', () {
    CupState state(
      Map<String, dynamic> t, [
      Map<String, dynamic>? entry,
      bool bracket = false,
    ]) => CupState.of(
      CafeTournament(t),
      entry == null ? null : CupEntry(entry),
      [if (bracket) _m(1, 1)],
    );
    expect(state({'canceled': true}, {'payment_due': 5}), CupState.canceled);
    expect(state({}, {'status': 'canceled'}), CupState.removed);
    expect(
      state({}, {'payment_due': 500, 'can_check_in': true}),
      CupState.unpaid,
    );
    expect(state({}, {'can_check_in': true}, true), CupState.checkIn);
    expect(state({}, {}, true), CupState.bracket);
    expect(state({}, {}), CupState.entered);
    expect(state({'registration_open': true}), CupState.open);
    expect(state({'spots_left': 0}), CupState.full);
    expect(state({'spots_left': null}), CupState.closed);
  });

  test('results wait for the cafe to publish them', () {
    final t = CafeTournament({
      'teams': [
        {'id': '1', 'name': 'A', 'rank': 2, 'final_rank': 2},
        {'id': '2', 'name': 'B', 'rank': 1, 'final_rank': 1},
        {'id': '3', 'name': 'C', 'rank': 3},
      ],
      'prize_breakdown': [
        {'rank': 2, 'amount': 500},
        {'rank': 1, 'label': 'Gaming mouse', 'amount': 0},
      ],
    });
    expect(t.results.map((x) => x.name), ['B', 'A']);
    expect(t.prizeFor(1)!.label, 'Gaming mouse');
    expect(t.prizeFor(3), isNull);
    expect(
      CafeTournament({
        'teams': [
          {'id': '1', 'rank': 1},
        ],
      }).results,
      isEmpty,
    );
  });

  test('the entry comes only from an entered reply', () {
    expect(CupEntry.parse({'entered': false, 'entry': null}), isNull);
    final entry = CupEntry.parse({
      'entered': true,
      'entry': {
        'players': [
          {'user_id': 2, 'name': 'Player 2'},
        ],
        'guest_players': ['Rohan'],
      },
    })!;
    expect(entry.players, ['Player 2', 'Rohan']);
  });

  test('share and invite links', () {
    expect(cupLink('e1'), 'https://www.hashforgamers.com/cup/e1');
    expect(
      cupLink('e1', teamId: 't 1'),
      'https://www.hashforgamers.com/cup/e1?team_id=t+1',
    );
  });
}
