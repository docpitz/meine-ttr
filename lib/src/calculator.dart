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
  Calculator(this._state, this._prefs)
    : _age =
          AgeGroup.values.asNameMap()[_prefs.getString(_ageKey)] ??
          AgeGroup.adult,
      _fewGames = _prefs.getBool(_fewKey) ?? false,
      _longBreak = _prefs.getBool(_breakKey) ?? false;

  static const _ageKey = 'calc_age';
  static const _fewKey = 'calc_few_games';
  static const _breakKey = 'calc_long_break';

  final AppState _state;
  final SharedPreferences _prefs;

  final duels = <Duel>[];
  AgeGroup _age;
  bool _fewGames;
  bool _longBreak;

  /// Von Hand geänderte eigene Punkte, auch leer.
  bool _ownEdited = false;
  int? _own;

  int? get own =>
      _ownEdited ? _own : _state.profile?.ttr ?? _state.profile?.qttr;
  set own(int? v) {
    _ownEdited = true;
    _own = v;
    notifyListeners();
  }

  AgeGroup get age => _age;
  set age(AgeGroup v) {
    _age = v;
    unawaited(_prefs.setString(_ageKey, v.name));
    notifyListeners();
  }

  bool get fewGames => _fewGames;
  set fewGames(bool v) {
    _fewGames = v;
    unawaited(_prefs.setBool(_fewKey, v));
    notifyListeners();
  }

  bool get longBreak => _longBreak;
  set longBreak(bool v) {
    _longBreak = v;
    unawaited(_prefs.setBool(_breakKey, v));
    notifyListeners();
  }

  int get factor =>
      16 + _age.bonus + (_fewGames ? 4 : 0) + (_longBreak ? 4 : 0);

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
    try {
      final r = await _state.pointsOf(p);
      final ttr = _state.isPremium ? r.ttr : null;
      // Inzwischen von Hand Eingetragenes geht vor.
      if (duel.points == null) {
        duel.points = ttr ?? r.qttr;
        duel.quarterly = ttr == null && r.qttr != null;
      }
    } catch (e, s) {
      // Das Feld bleibt leer und lässt sich von Hand ausfüllen.
      AppState.describe(e, s);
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

  /// Neue Veranstaltung; die Angaben zur Konstante bleiben.
  void reset() {
    duels.clear();
    _ownEdited = false;
    _own = null;
    notifyListeners();
  }

  /// Beim Abmelden.
  Future<void> clear() async {
    _age = AgeGroup.adult;
    _fewGames = _longBreak = false;
    reset();
    for (final k in [_ageKey, _fewKey, _breakKey]) {
      await _prefs.remove(k);
    }
  }
}
