import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'app_state.dart';
import 'models.dart';

/// Wahrscheinlichkeit, gegen [other] zu gewinnen.
double winChance(int own, int other) => 1 / (1 + pow(10, (other - own) / 150));

/// Punkte, die eine Veranstaltung bringt. Gerundet wird erst die Summe.
///
/// Formel und Konstante: „Beschreibung der andro-Rangliste“ des DTTB,
/// Stand 14.08.2025.
int ttrChange(int own, int factor, Iterable<({int points, bool won})> duels) {
  final sum = duels.fold(
    0.0,
    (s, d) => s + (d.won ? 1 : 0) - winChance(own, d.points),
  );
  return (sum * factor).round();
}

enum AgeGroup {
  under16('Unter 16', 8),
  under21('Unter 21', 4),
  adult('Ab 21', 0);

  const AgeGroup(this.label, this.bonus);
  final String label;
  final int bonus;
}

/// `null`, wo nichts bekannt ist.
typedef Experience = ({AgeGroup? age, bool? fewGames, bool? longBreak});

/// Frühestes Geburtsjahr für „unter [age]“. Den Geburtstag kennt niemand;
/// im Grenzjahr zählt, was für die meisten stimmt.
int bornFrom(int age, DateTime now) => now.year - age + (now.month < 7 ? 0 : 1);

/// Ob nach einem Jahr ohne Spiel noch die ersten 15 Einzel laufen. [events]
/// neueste zuerst; `null`, wenn es keine gibt.
bool? afterLongBreak(List<TtrEvent> events, DateTime now) {
  final played = events.where((e) => e.date != null && e.won + e.lost > 0);
  if (played.isEmpty) return null;
  var next = now;
  var games = 0;
  for (final e in played) {
    if (next.difference(e.date!).inDays > 365) return true;
    games += e.won + e.lost;
    if (games >= 15) return false;
    next = e.date!;
  }
  return false;
}

/// Ein geplantes oder gespieltes Einzel.
class Duel {
  Duel([this.player]);
  final Player? player;
  int? points;
  bool won = false;
  bool loading = false;

  /// [points] ist die Q-TTR, weil es keine TTR gibt.
  bool quarterly = false;
}

/// Rechnet aus, wie sich die TTR durch eine Veranstaltung ändert. Gegner
/// bleiben nur im Speicher; gesichert werden allein die eigenen Angaben zur
/// Änderungskonstante.
class Calculator extends ChangeNotifier {
  Calculator(this._state, this._prefs) {
    _restore();
  }

  static const _ageKey = 'calc_age';
  static const _fewKey = 'calc_few_games';
  static const _breakKey = 'calc_long_break';

  final AppState _state;
  final SharedPreferences _prefs;

  final duels = <Duel>[];

  /// Von Hand eingestellt, geht vor [_found].
  AgeGroup? _age;
  bool? _fewGames;
  bool? _longBreak;

  /// Selbst herausgefunden.
  Experience? _found;
  bool detecting = false;
  int _run = 0;

  void _restore() {
    _age = AgeGroup.values.asNameMap()[_prefs.getString(_ageKey)];
    _fewGames = _prefs.getBool(_fewKey);
    _longBreak = _prefs.getBool(_breakKey);
  }

  bool get overridden =>
      _age != null || _fewGames != null || _longBreak != null;

  /// Ob alle Angaben ermittelt wurden.
  bool get complete =>
      _found?.age != null &&
      _found?.fewGames != null &&
      _found?.longBreak != null;

  /// Ermittelt die Konstante, falls das noch nicht geschehen ist.
  Future<void> detect() async {
    final who = _ownPlayer ?? _state.me;
    if (who == null || detecting || _found != null) return;
    final run = ++_run;
    detecting = true;
    notifyListeners();
    Experience? found;
    try {
      found = await _state.experienceOf(who);
    } catch (e, s) {
      AppState.describe(e, s);
    }
    // Inzwischen kann jemand anderes gewählt sein.
    if (run != _run) return;
    _found = found;
    detecting = false;
    notifyListeners();
  }

  /// Verwirft die Einstellungen von Hand.
  void useDetected() {
    _age = null;
    _fewGames = _longBreak = null;
    if (_ownPlayer == null) unawaited(_forget());
    notifyListeners();
    unawaited(detect());
  }

  Future<void> _forget() async {
    for (final k in [_ageKey, _fewKey, _breakKey]) {
      await _prefs.remove(k);
    }
  }

  /// Von Hand geänderte eigene Punkte, auch leer.
  bool _ownEdited = false;
  int? _own;

  /// Für wen gerechnet wird, `null` für den angemeldeten Nutzer.
  Player? get ownPlayer => _ownPlayer;
  Player? _ownPlayer;
  bool ownLoading = false;
  bool _ownQuarterly = false;
  bool get ownQuarterly => _ownPlayer == null
      ? _state.profile?.ttr == null
      : _ownQuarterly || !_state.isPremium;

  bool isOwn(Player p) =>
      _ownPlayer == null ? _state.isMe(p) : _ownPlayer!.key == p.key;

  /// Rechnet für [p], bei `null` wieder für den angemeldeten Nutzer.
  Future<void> chooseOwn(Player? p) async {
    final other = p == null || _state.isMe(p) ? null : p;
    if (_ownPlayer?.key != other?.key) {
      _run++;
      detecting = false;
      _found = null;
      _age = null;
      _fewGames = _longBreak = null;
      if (other == null) _restore();
    }
    _ownPlayer = other;
    _ownEdited = other != null;
    _own = other?.points;
    _ownQuarterly = false;
    // Niemand spielt gegen sich selbst.
    duels.removeWhere((d) => d.player != null && isOwn(d.player!));
    ownLoading = other != null && _own == null;
    notifyListeners();
    unawaited(detect());
    if (other == null || !ownLoading) return;
    final r = await _load(other);
    // Inzwischen kann jemand anderes gewählt sein.
    if (!identical(_ownPlayer, other)) return;
    if (_own == null && r != null) {
      _own = r.points;
      _ownQuarterly = r.quarterly;
    }
    ownLoading = false;
    notifyListeners();
  }

  /// `null`, wenn es keine Punkte gibt. Das Feld bleibt dann leer und lässt
  /// sich von Hand ausfüllen.
  Future<({int points, bool quarterly})?> _load(Player p) async {
    try {
      final r = await _state.pointsOf(p);
      final ttr = _state.isPremium ? r.ttr : null;
      final points = ttr ?? r.qttr;
      return points == null ? null : (points: points, quarterly: ttr == null);
    } catch (e, s) {
      AppState.describe(e, s);
      return null;
    }
  }

  int? get own =>
      _ownEdited ? _own : _state.profile?.ttr ?? _state.profile?.qttr;
  set own(int? v) {
    _ownEdited = true;
    _own = v;
    notifyListeners();
  }

  AgeGroup get age => _age ?? _found?.age ?? AgeGroup.adult;
  set age(AgeGroup v) {
    _age = v;
    if (_ownPlayer == null) unawaited(_prefs.setString(_ageKey, v.name));
    notifyListeners();
  }

  bool get fewGames => _fewGames ?? _found?.fewGames ?? false;
  set fewGames(bool v) {
    _fewGames = v;
    if (_ownPlayer == null) unawaited(_prefs.setBool(_fewKey, v));
    notifyListeners();
  }

  bool get longBreak => _longBreak ?? _found?.longBreak ?? false;
  set longBreak(bool v) {
    _longBreak = v;
    if (_ownPlayer == null) unawaited(_prefs.setBool(_breakKey, v));
    notifyListeners();
  }

  int get factor => 16 + age.bonus + (fewGames ? 4 : 0) + (longBreak ? 4 : 0);

  /// Änderung durch alle Einzel mit Punkten, `null` ohne eigene Punkte.
  int? get change => _change(duels);
  int? changeOf(Duel d) => d.points == null ? null : _change([d]);

  int? _change(List<Duel> list) {
    final own = this.own;
    if (own == null) return null;
    return ttrChange(own, factor, [
      for (final d in list)
        if (d.points case final p?) (points: p, won: d.won),
    ]);
  }

  bool contains(Player p) => duels.any((d) => d.player?.key == p.key);

  /// Nimmt eine Person auf oder wieder heraus.
  Future<void> toggle(Player p) async {
    if (contains(p)) {
      duels.removeWhere((d) => d.player?.key == p.key);
      notifyListeners();
      return;
    }
    final duel = Duel(p)..points = p.points;
    duels.add(duel);
    if (duel.points != null) {
      notifyListeners();
      return;
    }
    duel.loading = true;
    notifyListeners();
    final r = await _load(p);
    // Inzwischen von Hand Eingetragenes geht vor.
    if (duel.points == null && r != null) {
      duel.points = r.points;
      duel.quarterly = r.quarterly;
    }
    duel.loading = false;
    notifyListeners();
  }

  void addEmpty() {
    duels.add(Duel());
    notifyListeners();
  }

  void remove(Duel d) {
    duels.remove(d);
    notifyListeners();
  }

  void setPoints(Duel d, int? v) {
    d.points = v;
    d.quarterly = false;
    notifyListeners();
  }

  void setWon(Duel d, bool v) {
    d.won = v;
    notifyListeners();
  }

  /// Neue Veranstaltung; die eigenen Angaben zur Konstante bleiben.
  void reset() {
    duels.clear();
    unawaited(chooseOwn(null));
  }

  /// Beim Abmelden.
  Future<void> clear() async {
    await _forget();
    _run++;
    detecting = false;
    _found = null;
    _age = null;
    _fewGames = _longBreak = null;
    reset();
  }
}
