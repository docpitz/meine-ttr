import 'dart:async';
import 'dart:convert';

import 'package:webview_flutter/webview_flutter.dart';

import 'models.dart';

class MyttException implements Exception {
  MyttException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// Datenquelle der App. Austauschbar, z. B. für Tests oder eine offizielle API.
abstract class MyttApi {
  /// `null`, wenn niemand angemeldet ist.
  Future<Json?> profile();

  /// [current] liefert die tagesaktuelle TTR (Premium), sonst die Q-TTR.
  /// [bornFrom] nur Personen ab diesem Geburtsjahr.
  Future<List<Player>> clubPlayers(
    Club club, {
    required bool current,
    int? bornFrom,
  });

  /// `null`, wenn die Person nicht in der Rangliste steht.
  Future<RankingInfo?> rankingInfo(Player player, {required bool current});
  Future<List<Team>> ownTeams();
  Future<List<Club>> searchClubs(String query);
  Future<List<Player>> searchPlayers(String query);

  /// Punkte mehrerer Personen in einem Abruf (Premium), nach [Player.key].
  Future<Map<String, int>> pointsFor(List<Player> players);
  Future<Points> points(Player player);

  /// Verlauf eines Spielers, `null` ohne Daten. [own]: der angemeldete Nutzer.
  Future<TtrHistory?> history(Player player, {required bool own});
  Future<List<SingleMatch>> matches(
    TtrEvent event,
    Player player, {
    required bool own,
  });
  Future<void> logout();
}

/// Die Person ist bekannt, hat aber keine (sichtbaren) Punkte.
class NoPointsException extends MyttException {
  NoPointsException() : super('Keine Punkte gefunden.');
}

/// Führt Abfragen innerhalb der eingebetteten Webseite aus. Die Anmeldung
/// (inkl. Captcha) passiert auf der echten Seite, die App sieht weder Passwort
/// noch Sitzungscookies.
class WebViewMyttApi implements MyttApi {
  WebViewMyttApi() {
    unawaited(_init());
  }

  static final home = Uri.parse('https://www.mytischtennis.de/');
  static const _channel = 'TtrBridge';

  final controller = WebViewController();
  final _pageChanges = StreamController<void>.broadcast();
  final _pending = <String, Completer<Object?>>{};
  final _ready = Completer<void>();
  Completer<void>? _loading;
  int _counter = 0;

  /// Statt der Webseite steht eine Fehlerseite des Browsers da. Sie behält
  /// die Adresse der Webseite, an der URL ist das also nicht zu erkennen.
  bool _broken = false;

  /// Für den Selbsttest in tool/selftest.dart.
  void Function(String path, Object? data)? onResponse;

  /// Personen, die anonym bleiben möchten. Die Webseite liefert die Liste mit
  /// jeder Rangliste und blendet sie im Browser aus, das tun wir auch.
  Set<String> _hidden = {};

  /// Meldet Seitenwechsel, damit ein Login bemerkt werden kann.
  Stream<void> get pageChanges => _pageChanges.stream;

  Future<void> _init() async {
    try {
      await controller.setJavaScriptMode(JavaScriptMode.unrestricted);
      await controller.addJavaScriptChannel(
        _channel,
        onMessageReceived: (m) => _onMessage(m.message),
      );
      await controller.setNavigationDelegate(
        NavigationDelegate(
          onPageStarted: (_) => _broken = false,
          onPageFinished: (_) {
            final l = _loading;
            if (l != null && !l.isCompleted) l.complete();
            _pageChanges.add(null);
          },
          onUrlChange: (_) => _pageChanges.add(null),
          onWebResourceError: (e) {
            if (e.isForMainFrame ?? false) _broken = true;
            final l = _loading;
            if ((e.isForMainFrame ?? false) && l != null && !l.isCompleted) {
              l.completeError(
                MyttException('Keine Verbindung zu mytischtennis.de.'),
              );
            }
          },
        ),
      );
      _ready.complete();
    } catch (e, s) {
      _ready.completeError(e, s);
    }
  }

  Future<void> openHome() async {
    await _ready.future;
    final loading = _loading = Completer<void>();
    // Fehler kann eintreffen, bevor unten gewartet wird.
    loading.future.ignore();
    await controller.loadRequest(home);
    await loading.future.timeout(
      const Duration(seconds: 30),
      onTimeout: () => throw MyttException('mytischtennis.de antwortet nicht.'),
    );
  }

  Future<void>? _opening;

  /// Direkt nach dem Start oder Aufwecken ist das Netz oft noch nicht frei.
  Future<void> _openWithRetry() async {
    try {
      await openHome();
    } on MyttException {
      await Future<void>.delayed(const Duration(milliseconds: 1500));
      await openHome();
    }
  }

  Future<void> _ensureOnSite() async {
    await _ready.future;
    final url = Uri.tryParse(await controller.currentUrl() ?? '');
    if (!_broken && url?.scheme == 'https' && url?.host == home.host) return;
    await (_opening ??= _openWithRetry().whenComplete(() => _opening = null));
  }

  void _onMessage(String raw) {
    try {
      final m = jsonDecode(raw) as Json;
      final c = _pending.remove(m['id']);
      if (c == null) return;
      if (m['ok'] != true && m['site'] == false) _broken = true;
      if (m['ok'] == true) {
        c.complete(m['data']);
      } else {
        c.completeError(
          MyttException(switch (m['status']) {
            429 => 'Zu viele Abfragen. Bitte warte einige Minuten.',
            401 || 403 => 'Keine Berechtigung. Bist du angemeldet?',
            0 => 'Keine Verbindung zu mytischtennis.de.',
            -1 => 'Unerwartete Antwort von mytischtennis.de.',
            final s => 'mytischtennis.de meldet einen Fehler ($s).',
          }),
        );
      }
    } on FormatException {
      // Nachricht stammt nicht von uns.
    } on TypeError {
      // dito
    }
  }

  /// [pick] ist ein JS-Ausdruck, der die Antwort `d` auf das Nötige reduziert.
  Future<Object?> _fetch(
    String path, {
    Map<String, String>? form,
    String pick = 'd',
  }) async {
    await _ensureOnSite();
    try {
      return await _fetchOnce(path, form, pick);
    } on MyttException {
      if (!_broken) rethrow;
      onResponse?.call('Fehlerseite erkannt, lade neu', null);
      await _ensureOnSite();
      return _fetchOnce(path, form, pick);
    }
  }

  Future<Object?> _fetchOnce(
    String path,
    Map<String, String>? form,
    String pick,
  ) async {
    final id = '${DateTime.now().microsecondsSinceEpoch}-${_counter++}';
    final completer = _pending[id] = Completer<Object?>();
    // Die Antwort kann eintreffen, bevor unten gewartet wird.
    completer.future.ignore();
    final body = form == null ? null : Uri(queryParameters: form).query;
    try {
      await controller.runJavaScript('''
(async () => {
  let out = {id: ${jsonEncode(id)}, ok: false, status: 0,
    site: location.hostname === ${jsonEncode(home.host)}};
  try {
    const body = ${jsonEncode(body)};
    const r = await fetch(${jsonEncode(path)}, body === null
      ? {credentials: 'same-origin'}
      : {method: 'POST', credentials: 'same-origin', body,
         headers: {'Content-Type': 'application/x-www-form-urlencoded'}});
    out.status = r.status;
    if (r.ok) {
      out.status = -1;
      const text = await r.text();
      let d;
      if ((r.headers.get('content-type') || '').includes('remix-deferred')) {
        // Erst die Seite, dann nachgereichte Teile als „data:{…}“.
        const parts = text.split('\\n').filter(l => l.trim());
        d = {page: JSON.parse(parts[0]), deferred: parts.slice(1)
          .filter(l => l.startsWith('data:')).map(l => JSON.parse(l.slice(5)))};
      } else {
        d = JSON.parse(text);
      }
      out.data = ($pick) ?? null;
      out.ok = true;
    }
  } catch (e) {}
  $_channel.postMessage(JSON.stringify(out));
})();''');
      final data = await completer.future.timeout(
        const Duration(seconds: 25),
        onTimeout: () =>
            throw MyttException('mytischtennis.de antwortet nicht.'),
      );
      onResponse?.call(path, data);
      return data;
    } finally {
      _pending.remove(id);
    }
  }

  @override
  Future<Json?> profile() async {
    final d = await _fetch(
      '/?_data=root',
      pick:
          '(p => p && {firstname: p.firstname, lastname: p.lastname, '
          'ttr: p.ttr, qttr: p.qttr, clicktt_id: p.clicktt_id, '
          'user_status: p.user_status, club: p.club && '
          '{name: p.club.name, external_id: p.club.external_id}})'
          '(d.userProfile)',
    );
    return (d as Map?)?.cast<String, dynamic>();
  }

  /// Sucht das erste Objekt, für das [test] zutrifft. Die Block-IDs in den
  /// Antworten vergibt das CMS, auf feste Pfade ist deshalb kein Verlass.
  static String _find(String test, String result) =>
      '''
(function find(o, depth) {
  if (!o || typeof o !== 'object' || depth > 8) return null;
  if ($test) return $result;
  for (const v of Object.values(o)) { const r = find(v, depth + 1); if (r) return r; }
  return null;
})(d, 0)''';

  Future<({List<Player> players, int pages, List<Json> rows})> _ranking(
    Map<String, String> filter,
  ) async {
    final q = Uri(
      queryParameters: {
        'all-players': 'on',
        'country': 'Deutschland',
        'results-per-page': '100',
        ...filter,
        '_data': r'routes/$',
      },
    ).query;
    final d = await _fetch(
      '/rankings/andro-rangliste?$q',
      pick: _find('Array.isArray(o.entries)', '''{
  pages: o.numberOfPages,
  hidden: o.anonymizedClickTTIds,
  entries: o.entries.map(e => ({personId: e.personId, firstname: e.firstname,
    lastname: e.lastname, clubName: e.clubName, fedRank: e.fedRank,
    clubNr: e.clubNr, fedNickname: e.fedNickname, matchCount: e.matchCount,
    lastYearNoGames: e.lastYearNoGames}))}'''),
    );
    if (d is! Map) {
      throw MyttException('Die Rangliste konnte nicht gelesen werden.');
    }
    final hidden = d['hidden'];
    if (hidden is List) _hidden = hiddenKeys(hidden);
    return (
      players: asList(d['entries'])
          .map(Player.fromRanking)
          .where((p) => !_hidden.contains(p.key))
          .toList(),
      pages: asInt(d['pages']) ?? 1,
      rows: asList(d['entries']),
    );
  }

  @override
  Future<RankingInfo?> rankingInfo(
    Player player, {
    required bool current,
  }) async {
    final r = await _ranking({
      'nu-person-id-list': player.key,
      'current-ranking': current ? 'yes' : 'no',
    });
    for (final e in r.rows) {
      if (Player.fromRanking(e).key != player.key) continue;
      final number = asText(e['clubNr']), federation = asText(e['fedNickname']);
      return (
        games: asInt(e['matchCount']),
        inactive: switch (e['lastYearNoGames']) {
          'yes' => true,
          'no' => false,
          _ => null,
        },
        club: number == null || federation == null
            ? null
            : Club(
                number: number,
                federation: federation,
                name: asText(e['clubName']) ?? '',
              ),
      );
    }
    return null;
  }

  @override
  Future<List<Player>> clubPlayers(
    Club club, {
    required bool current,
    int? bornFrom,
  }) async {
    final all = <String, Player>{};
    var pages = 1;
    for (var page = 1; page <= pages && page <= 6; page++) {
      final r = await _ranking({
        'clubnr': club.number,
        'fednickname': club.federation,
        'current-ranking': current ? 'yes' : 'no',
        if (bornFrom != null) 'birth-range': '$bornFrom;${DateTime.now().year}',
        'page': '$page',
      });
      pages = r.pages;
      for (final p in r.players) {
        all[p.key] = p;
      }
    }
    return all.values.toList()
      ..sort((a, b) => (b.points ?? 0).compareTo(a.points ?? 0));
  }

  @override
  Future<List<Team>> ownTeams() async {
    final own = await _fetch(
      r'/rankings/ttr-rechner?_data=routes%2F%24',
      pick: _find(
        'o.clubNumber && o.organization',
        '{club: o.clubNumber, org: o.organization, teams: o.teamIds}',
      ),
    );
    if (own is! Map || own['teams'] is! List) return [];
    final ids = {for (final id in own['teams'] as List) '$id'};
    if (ids.isEmpty) return [];
    final q = Uri(
      queryParameters: {
        'clubNumber': '${own['club']}',
        'organization': '${own['org']}',
      },
    ).query;
    // Die Liste kennt nur die laufende Saison. Wer pausiert, ist noch der
    // letzten Mannschaft zugeordnet; deren Aufstellung gibt es trotzdem.
    final current = {
      for (final t in asList(await _fetch('/api/ttr/teams?$q', pick: 'd.data')))
        '${t['team_id']}': t,
    };
    final teams = <Team>[];
    for (final id in ids) {
      final t = current[id];
      final players = await _fetch(
        '/api/ttr/team/players?teamId=${Uri.encodeQueryComponent(id)}',
        pick: 'd.data',
      );
      // Die Webseite nennt manche Personen mehrfach.
      final lineup = distinctPlayers(_searchPlayers(players));
      if (lineup.isEmpty) continue;
      teams.add(
        Team(
          name: asText(t?['team_name']) ?? 'Meine Mannschaft',
          league: t == null
              ? 'Letzte gemeldete Aufstellung'
              : asText(t['league_name']),
          players: lineup,
        ),
      );
    }
    return teams;
  }

  List<Player> _searchPlayers(Object? list) => asList(list)
      .map(Player.fromSearch)
      .where(
        (p) => p.id.isNotEmpty && p.name.isNotEmpty && !_hidden.contains(p.key),
      )
      .toList();

  Future<Object?> _search(String type, String query) => _fetch(
    '/api/search/$type',
    form: {'query': query, 'page': '1', 'pagesize': '20'},
    pick: 'd.results',
  );

  @override
  Future<List<Club>> searchClubs(String query) async =>
      asList(await _search('clubs', query))
          .map(Club.fromJson)
          .where((c) => c.number.isNotEmpty)
          .toList();

  @override
  Future<List<Player>> searchPlayers(String query) async =>
      _searchPlayers(await _search('players', query));

  @override
  Future<Map<String, int>> pointsFor(List<Player> players) async {
    if (players.isEmpty) return {};
    final r = await _ranking({
      'nu-person-id-list': players.map((p) => p.key).join(','),
      'current-ranking': 'yes',
    });
    return {for (final p in r.players) p.key: ?p.points};
  }

  @override
  Future<Points> points(Player player) async {
    final d = await _fetch(
      '/api/player-popup/${Uri.encodeComponent(player.id)}',
    );
    final p = d is Map && d['ok'] == true ? d['player'] : null;
    if (p is! Map) throw NoPointsException();
    return (
      ttr: p['ttrLocked'] == true ? null : asPoints(p['ttr']),
      qttr: asPoints(p['qttr']),
      club: asText(p['clubName']),
    );
  }

  @override
  Future<TtrHistory?> history(Player player, {required bool own}) async {
    final d = own
        ? await _fetch(
            r'/rankings/ttr-historie?show=everything&_data=routes%2F%24',
            pick: _find("Array.isArray(o.event) && 'person_id' in o", 'o'),
          )
        : await _fetch(
            '/api/ttr/history/NU${player.key}',
            pick: 'd.data ? d.data : d',
          );
    if (d is! Map || d['event'] is! List) return null;
    return TtrHistory(d.cast<String, dynamic>());
  }

  @override
  Future<List<SingleMatch>> matches(
    TtrEvent event,
    Player player, {
    required bool own,
  }) async {
    var list = asMatchList(event.json['match']);
    final id = event.id, date = event.rawDate;
    if (list.isEmpty && id != null && date != null) {
      final suffix = own ? '' : '/${encodedPlayerId(player.id) ?? player.id}';
      list = asMatchList(
        await _fetch(
          '/api/ttr/history-event-details/${Uri.encodeComponent(id)}/'
          '${Uri.encodeComponent(date)}$suffix',
        ),
      );
    }
    return [
      for (final m in list)
        SingleMatch(
          m,
          hidden: _hidden.contains(playerKey('${m['other_person_id']}')),
        ),
    ];
  }

  @override
  Future<void> logout() async {
    await _ready.future;
    await WebViewCookieManager().clearCookies();
    await controller.clearLocalStorage();
    await openHome();
  }
}
