import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'models.dart';
import 'mytt_api.dart';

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
    profile = null;
    clubPlayers = null;
    teams = null;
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
