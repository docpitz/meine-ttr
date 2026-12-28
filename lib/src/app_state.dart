import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'calculator.dart';
import 'matches.dart';
import 'models.dart';
import 'mytt_api.dart';

/// Holt Punkte einzeln nach. Die Rangliste, aus der ganze Listen kommen,
/// lässt viele Personen aus, etwa wenn sie länger nicht gespielt haben.
///
/// Die Webseite erlaubt nur 360 Abfragen in 30 Minuten. Deshalb fragen nur
/// sichtbare Zeilen an, und ein Teil bleibt für alles andere frei.
class PointsLoader extends ChangeNotifier {
  PointsLoader(this.api);
  final MyttApi api;

  static const _parallel = 3;
  static const _limit = 180;
  static const _window = Duration(minutes: 30);

  final _known = <String, Points>{};
  final _queue = <String, Player>{};
  final _running = <String>{};
  final _times = <DateTime>[];
  DateTime? _pausedUntil;
  int _session = 0;

  Points? operator [](Player p) => _known[p.key];

  void request(Player p) {
    if (_known.containsKey(p.key) || _running.contains(p.key)) return;
    _queue[p.key] = p;
    _next();
  }

  /// Die Zeile ist nicht mehr zu sehen.
  void cancel(Player p) => _queue.remove(p.key);

  void clear() {
    _session++;
    _known.clear();
    _queue.clear();
  }

  void _next() {
    final now = DateTime.now();
    _times.removeWhere((t) => now.difference(t) > _window);
    if (_pausedUntil?.isAfter(now) ?? false) return;
    while (_queue.isNotEmpty &&
        _running.length < _parallel &&
        _times.length < _limit) {
      final p = _queue.remove(_queue.keys.first)!;
      _times.add(now);
      _running.add(p.key);
      unawaited(_load(p, _session));
    }
  }

  Future<void> _load(Player p, int session) async {
    Points? points;
    try {
      points = await api.points(p);
    } on NoPointsException {
      points = (ttr: null, qttr: null, club: null);
    } catch (_) {
      // Keine Verbindung oder zu viele Abfragen: erst einmal Ruhe geben.
      _pausedUntil = DateTime.now().add(const Duration(minutes: 1));
      _queue.clear();
    }
    _running.remove(p.key);
    if (points != null && session == _session) {
      _known[p.key] = points;
      notifyListeners();
    }
    _next();
  }
}

class AppState extends ChangeNotifier {
  AppState(this.api, this._prefs) {
    _restore();
  }

  static const _cacheKey = 'profile_v1';

  final MyttApi api;
  final SharedPreferences _prefs;

  Profile? profile;
  List<Player>? clubPlayers;
  List<Team>? teams;
  bool loading = false;
  String? error;
  String? clubError;
  String? teamError;

  /// Zählt bei jeder Abmeldung hoch, damit laufende Abrufe verfallen.
  int _session = 0;

  bool get loggedIn => profile != null;
  bool get isPremium => profile?.isPremium ?? false;
  bool isMe(Player p) {
    final id = profile?.playerId;
    return id != null && playerKey(id) == p.key;
  }

  Player? get me {
    final p = profile;
    final id = p?.playerId;
    return p == null || id == null
        ? null
        : Player(id: id, name: p.name, club: p.clubName, points: p.ttr);
  }

  String get pointsLabel => isPremium ? 'TTR' : 'Q-TTR';

  /// Nur das eigene Profil wird gespeichert, keine Daten anderer Personen.
  void _restore() {
    final raw = _prefs.getString(_cacheKey);
    if (raw == null) return;
    try {
      profile = Profile(jsonDecode(raw) as Json);
    } catch (_) {
      unawaited(_prefs.remove(_cacheKey));
    }
  }

  static String describe(Object e, StackTrace s) {
    if (e is MyttException) return e.message;
    if (e is ParallelWaitError) {
      final (a, b) = e.errors as (AsyncError?, AsyncError?);
      final cause = a ?? b;
      if (cause != null) return describe(cause.error, cause.stackTrace);
    }
    debugPrint('Abruf fehlgeschlagen: $e\n$s');
    return 'Die Daten konnten nicht geladen werden.';
  }

  late final points = PointsLoader(api);
  late final calculator = Calculator(this, _prefs);

  final _cache = <String, Future<Object?>>{};
  final _matches = <String, MatchStore>{};

  /// Lädt jede Sache nur einmal, bis die App beendet wird oder sich jemand
  /// abmeldet. Der Abruf läuft auch weiter, wenn die Seite schon zu ist.
  /// Nach einem Fehler darf es der nächste Aufruf wieder versuchen.
  Future<T> _once<T>(String key, Future<T> Function() load) {
    final hit = _cache[key];
    if (hit != null) return hit as Future<T>;
    final future = _cache[key] = load();
    future.then(
      (_) {},
      onError: (Object _) {
        if (identical(_cache[key], future)) _cache.remove(key);
      },
    );
    return future;
  }

  Future<Points> pointsOf(Player p) {
    // Vielleicht schon für eine Liste geholt.
    final known = points[p];
    if (known != null && (known.ttr ?? known.qttr) != null) {
      return Future.value(known);
    }
    return _once('points/${p.key}', () => api.points(p));
  }

  Future<TtrHistory?> historyOf(Player p) =>
      _once('history/${p.key}', () => api.history(p, own: isMe(p)));

  Future<List<Player>> playersOf(Club c) => _once(
    'club/${c.federation}/${c.number}/$isPremium',
    () => api.clubPlayers(c, current: isPremium),
  );

  /// Alter und Erfahrung, soweit sie sich herausfinden lassen.
  Future<Experience> experienceOf(Player p) =>
      _once('experience/${p.key}', () async {
        final info = await api.rankingInfo(p, current: isPremium);
        List<TtrEvent>? events;
        if (isMe(p) || isPremium) {
          try {
            events = (await historyOf(p))?.events;
          } on MyttException {
            // Dann nur mit der Rangliste.
          }
        }
        final club = info?.club;
        AgeGroup? age;
        if (club != null) {
          age = !await _bornSince(p, club, 21)
              ? AgeGroup.adult
              : await _bornSince(p, club, 16)
              ? AgeGroup.under16
              : AgeGroup.under21;
        }
        final games =
            info?.games ?? events?.fold<int>(0, (s, e) => s + e.won + e.lost);
        return (
          age: age,
          fewGames: games == null ? null : games < 30,
          longBreak:
              afterLongBreak(events ?? [], DateTime.now()) ?? info?.inactive,
        );
      });

  /// Das Geburtsjahr nennt die Webseite nicht, sie kann die Rangliste eines
  /// Vereins aber danach filtern.
  Future<bool> _bornSince(Player p, Club c, int age) async {
    final from = bornFrom(age, DateTime.now());
    final young = await _once(
      'young/${c.federation}/${c.number}/$from',
      () => api.clubPlayers(c, current: isPremium, bornFrom: from),
    );
    return young.any((e) => e.key == p.key);
  }

  MatchStore matchesOf(Player p) =>
      _matches[p.key] ??= MatchStore(this, p, own: isMe(p));

  Future<void> refresh() async {
    if (loading) return;
    final session = _session;
    loading = true;
    error = clubError = teamError = null;
    notifyListeners();
    try {
      final json = await api.profile();
      if (session != _session) return;
      if (json == null) {
        await _clear();
        return;
      }
      profile = Profile(json);
      await _prefs.setString(_cacheKey, jsonEncode(json));
      notifyListeners();
      await _loadClub(session);
      if (session != _session) return;
      notifyListeners();
      await _loadTeams(session);
    } catch (e, s) {
      if (session == _session) error = describe(e, s);
    } finally {
      loading = false;
      notifyListeners();
    }
  }

  Future<void> _loadClub(int session) async {
    try {
      final p = profile!;
      final name = p.clubName;
      if (name == null) {
        throw MyttException('In deinem Profil steht kein Verein.');
      }
      // Das Profil nennt den Verband nicht, die Vereinssuche schon.
      final hits = await api.searchClubs(name);
      final club =
          hits
              .where(
                (c) =>
                    p.clubExternalId != null &&
                    c.externalId == p.clubExternalId,
              )
              .firstOrNull ??
          hits.where((c) => c.name == name).firstOrNull;
      if (club == null) {
        throw MyttException('Dein Verein wurde nicht gefunden.');
      }
      final players = await api.clubPlayers(club, current: p.isPremium);
      if (session == _session) clubPlayers = players;
    } catch (e, s) {
      if (session == _session) clubError = describe(e, s);
    }
  }

  Future<void> _loadTeams(int session) async {
    try {
      final own = await api.ownTeams();
      if (session != _session) return;
      // Aufstellungen enthalten keine Punkte, die Vereinsliste schon.
      final points = {
        for (final p in clubPlayers ?? <Player>[]) p.key: p.points,
      };
      // Wer inzwischen woanders spielt, fehlt in der Vereinsliste.
      final missing = [
        for (final t in own)
          for (final p in t.players)
            if (points[p.key] == null) p,
      ];
      if (isPremium && missing.isNotEmpty) {
        try {
          points.addAll(await api.pointsFor(missing));
        } on MyttException {
          // Dann eben erst beim Antippen.
        }
        if (session != _session) return;
      }
      teams = [
        for (final t in own)
          Team(
            name: t.name,
            league: t.league,
            players: [for (final p in t.players) p.withPoints(points[p.key])],
          ),
      ];
    } catch (e, s) {
      if (session == _session) teamError = describe(e, s);
    }
  }

  /// Sucht Vereine und Personen zugleich.
  Future<SearchResult> search(String query) async {
    final (clubs, players) = await (
      api.searchClubs(query),
      api.searchPlayers(query),
    ).wait;
    var points = <String, int>{};
    if (isPremium) {
      try {
        points = await api.pointsFor(players);
      } on MyttException {
        // Dann eben erst beim Antippen.
      }
    }
    return (
      clubs: clubs,
      players: [for (final p in players) p.withPoints(points[p.key])],
    );
  }

  Future<void> _clear() async {
    points.clear();
    _cache.clear();
    _matches.clear();
    profile = null;
    clubPlayers = null;
    teams = null;
    await calculator.clear();
    await _prefs.remove(_cacheKey);
  }

  Future<void> logout() async {
    _session++;
    error = null;
    await _clear();
    notifyListeners();
    try {
      await api.logout();
    } catch (e, s) {
      error = describe(e, s);
      notifyListeners();
    }
  }
}
