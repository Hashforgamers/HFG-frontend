import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart' hide Response;
import 'package:google_fonts/google_fonts.dart';
import 'package:hash/app/modules/cafe_tournaments/cafe_tournament_api.dart';
import 'package:hash/app/modules/cafe_tournaments/cafe_tournament_models.dart';
import 'package:hash/app/modules/cafe_tournaments/cafe_tournament_view.dart';

class _FakeApi extends CafeTournamentApi {
  _FakeApi(this.event, {this.current, this.games = const [], this.user = true});
  Map<String, dynamic> event;
  Map<String, dynamic>? current;
  List<Map<String, dynamic>> games;
  bool user;
  Map<String, dynamic>? failure;
  final calls = <String>[];
  int loads = 0;

  CupEntry? get _entry => current == null ? null : CupEntry(current!);

  @override
  Future<bool> get isSignedIn async => user;
  @override
  Future<CafeTournament> details(String id) async {
    loads++;
    return CafeTournament(event);
  }

  @override
  Future<List<CupMatch>> matches(String id) async =>
      games.map(CupMatch.new).toList();
  @override
  Future<CupEntry?> entry(String id) async => _entry;
  @override
  Future<CupEntry?> enter(
    String id, {
    required String teamName,
    required String phone,
    List<String> players = const [],
  }) async {
    calls.add('enter $teamName $phone $players');
    if (failure != null) {
      final request = RequestOptions();
      throw DioException(
        requestOptions: request,
        response: Response(
          requestOptions: request,
          statusCode: 409,
          data: failure,
        ),
      );
    }
    current = {'team_id': 't1', 'team_name': teamName, 'payment_due': 500};
    return _entry;
  }

  @override
  Future<CupEntry?> join(String id, String teamId) async {
    calls.add('join $teamId');
    current = {'team_id': teamId, 'team_name': 'Wolves'};
    return _entry;
  }
}

void main() {
  GoogleFonts.config.allowRuntimeFetching = false;

  const team = {
    'id': 'e1',
    'title': 'Friday Cup',
    'game': 'valorant',
    'team_mode': 'Team',
    'team_size': 2,
    'max_team_size': 3,
    'registration_fee': 500,
    'registration_open': true,
    'capacity_team': 8,
    'entries_count': 5,
  };

  Future<void> open(WidgetTester t, _FakeApi api, {String? teamId}) async {
    t.view.physicalSize = const Size(390, 2600);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(
      GetMaterialApp(
        key: UniqueKey(),
        home: const SizedBox(),
        getPages: [
          GetPage(
            name: '/cup',
            page: () => CafeTournamentView(api: api),
          ),
        ],
      ),
    );
    Get.toNamed('/cup', arguments: {'id': 'e1', 'team_id': ?teamId});
    await t.pumpAndSettle();
  }

  Future<void> close(WidgetTester t) async {
    await t.pumpWidget(const SizedBox());
    Get.reset();
  }

  testWidgets('entering a team checks the form, then shows what to pay', (
    t,
  ) async {
    final api = _FakeApi(team);
    await open(t, api);
    expect(find.textContaining('Nothing is charged here'), findsOneWidget);
    await t.tap(find.text('Enter'));
    await t.pump();
    expect(find.text('Enter a team name.'), findsOneWidget);
    expect(api.calls, isEmpty);

    final fields = find.byType(TextField);
    await t.enterText(fields.at(0), 'Alpha');
    await t.enterText(fields.at(1), 'Rohan\n Asha ');
    await t.enterText(fields.at(2), '+91 98765 43210');
    await t.tap(find.text('Enter'));
    await t.pumpAndSettle();
    expect(api.calls, ['enter Alpha 919876543210 [Rohan, Asha]']);
    expect(find.text('Entered, not paid yet'), findsOneWidget);
    expect(find.textContaining('₹500 at the cafe'), findsOneWidget);
    await close(t);
  });

  testWidgets('a taken team name shows under its field and reloads', (t) async {
    final api = _FakeApi({...team, 'team_mode': 'Solo'})
      ..failure = {
        'error': 'team name already exists',
        'message': 'That name is taken.',
        'field': 'team_name',
      };
    await open(t, api);
    await t.enterText(find.byType(TextField).at(0), 'Alpha');
    await t.enterText(find.byType(TextField).at(1), '9876543210');
    await t.tap(find.text('Enter'));
    await t.pumpAndSettle();
    expect(find.text('That name is taken.'), findsOneWidget);
    expect(api.loads, 2);
    expect(find.text('Alpha'), findsOneWidget);
    await close(t);
  });

  testWidgets('an invite joins the team', (t) async {
    final api = _FakeApi({
      ...team,
      'teams': [
        {'id': 't9', 'name': 'Wolves'},
      ],
    });
    await open(t, api, teamId: 't9');
    expect(find.text('Join Wolves'), findsOneWidget);
    await t.tap(find.text('Join the team'));
    await t.pumpAndSettle();
    expect(api.calls, ['join t9']);
    expect(find.text('You are in'), findsOneWidget);
    await close(t);
  });

  testWidgets('check in and leave only when the server allows them', (t) async {
    await open(t, _FakeApi(team, current: {'team_id': 't1'}));
    expect(find.text('I am at the cafe, check in'), findsNothing);
    expect(find.text('I cannot play'), findsNothing);
    await close(t);
    await open(
      t,
      _FakeApi(
        team,
        current: {'team_id': 't1', 'can_check_in': true, 'can_leave': true},
      ),
    );
    expect(find.text('I am at the cafe, check in'), findsOneWidget);
    expect(find.text('I cannot play'), findsOneWidget);
    await close(t);
  });

  testWidgets('bracket with byes, sponsors and the next opponent', (t) async {
    Map<String, dynamic> match(int n, String a, [String? b]) => {
      'round_number': 1,
      'match_number': n,
      'team_a_id': a,
      'team_a_name': 'Team $a',
      'team_b_id': b,
      'team_b_name': b == null ? null : 'Team $b',
      'winner_team_id': b == null ? a : null,
      'is_bye': b == null,
    };
    await open(
      t,
      _FakeApi(
        {
          ...team,
          'sponsors': [
            {'name': 'Red Bull', 'logo_url': '', 'url': '', 'presenter': true},
          ],
        },
        current: {'team_id': 'b', 'team_name': 'Team b'},
        games: [
          match(1, 'a'),
          match(2, 'b', 'c'),
          match(3, 'd'),
          match(4, 'e'),
        ],
      ),
    );
    expect(find.text('Your next match is against Team c'), findsOneWidget);
    expect(find.text('Goes to the next round'), findsNWidgets(3));
    expect(find.text('Final'), findsOneWidget);
    expect(find.text('Presented by Red Bull'), findsOneWidget);
    expect(find.text('Red Bull'), findsOneWidget);
    expect(t.takeException(), isNull);
    await close(t);
  });

  testWidgets('a canceled tournament shows only the reason and stops asking', (
    t,
  ) async {
    final api = _FakeApi({
      ...team,
      'canceled': true,
      'cancel_reason': 'Power cut',
      'flag': 'completed',
    });
    await open(t, api);
    expect(find.text('Power cut'), findsOneWidget);
    expect(find.text('Enter'), findsNothing);
    await t.pump(const Duration(seconds: 61));
    expect(api.loads, 1);
    await close(t);
  });

  testWidgets('results, points table, and a refresh every 30 seconds', (
    t,
  ) async {
    final api = _FakeApi({
      ...team,
      'format': 'points_table',
      'registration_open': false,
      'teams': [
        {'id': '1', 'name': 'Second', 'rank': 2, 'points': 7},
        {'id': '2', 'name': 'First', 'rank': 1, 'points': 12},
      ],
    }, user: false);
    await open(t, api);
    expect(find.text('Online entries are closed'), findsOneWidget);
    expect(find.text('1.  First'), findsOneWidget);
    api.event = {
      ...api.event,
      'flag': 'completed',
      'teams': [
        {'id': '2', 'name': 'First', 'rank': 1, 'final_rank': 1},
      ],
      'prize_breakdown': [
        {'rank': 1, 'label': 'Mouse'},
      ],
    };
    await t.pump(const Duration(seconds: 31));
    await t.pumpAndSettle();
    expect(api.loads, 2);
    expect(find.text('#1  First'), findsOneWidget);
    expect(find.text('Points table'), findsNothing);
    await close(t);
  });
}
