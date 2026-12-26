import 'package:hash/app/modules/tournaments/data/tournament_api.dart';
import 'package:hash/app/modules/tournaments/data/tournament_models.dart';
import 'package:hash/core/network/api_endpoints.dart';
import 'package:hash/core/network/network_config.dart';
import 'package:hash/core/service_locator.dart';

import 'cafe_tournament_models.dart';

/// Client for tournaments hosted by gaming cafes. Calls fail with a
/// `DioException`; `TournamentApiException.from` has the text for the player.
class CafeTournamentApi {
  const CafeTournamentApi();

  NetworkProvider get _net => locator<NetworkProvider>();

  Future<bool> get isSignedIn => TournamentApi().isSignedIn;

  // Public reads use their own Dio: the shared one would drop the token of a
  // signed-in call made at the same time.
  Future<List<CafeTournament>> list({int? vendorId, int limit = 30}) async {
    final res = await _net.noAuthQuiet().get(
      ApiEndpoints.eventsPublic,
      queryParameters: {
        'source': 'cafe',
        'vendor_id': ?vendorId,
        'limit': limit,
      },
    );
    return jsonList(res.data).map(CafeTournament.new).toList();
  }

  Future<CafeTournament> details(String id) async => CafeTournament(
    jsonMap((await _net.noAuthQuiet().get(ApiEndpoints.eventById(id))).data),
  );

  Future<List<CupMatch>> matches(String id) async {
    final res = await _net.noAuthQuiet().get(ApiEndpoints.eventMatches(id));
    final data = res.data;
    return jsonList(
      data is Map && data['matches'] is List ? data['matches'] : data,
    ).map(CupMatch.new).toList();
  }

  Future<CupEntry?> entry(String id) async => CupEntry.parse(
    (await (await _net.auth()).get(ApiEndpoints.eventEntry(id))).data,
  );

  Future<CupEntry?> enter(
    String id, {
    required String teamName,
    required String phone,
    List<String> players = const [],
  }) => _post(ApiEndpoints.eventEntry(id), {
    'team_name': teamName,
    if (players.isNotEmpty) 'players': players,
    'contact_phone': phone,
  });

  Future<CupEntry?> join(String id, String teamId) =>
      _post('${ApiEndpoints.eventEntry(id)}/join', {'team_id': teamId});

  Future<CupEntry?> checkIn(String id) =>
      _post('${ApiEndpoints.eventEntry(id)}/check-in', const {});

  Future<void> leave(String id) async =>
      (await _net.auth()).delete(ApiEndpoints.eventEntry(id));

  Future<List<Map<String, dynamic>>> mine() async => jsonList(
    (await (await _net.auth()).get(ApiEndpoints.myCafeTournaments)).data,
  );

  Future<CupEntry?> _post(String url, Map<String, dynamic> body) async =>
      CupEntry.parse((await (await _net.auth()).post(url, data: body)).data);
}
