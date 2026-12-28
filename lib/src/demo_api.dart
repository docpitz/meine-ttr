import 'dart:math';

import 'models.dart';
import 'mytt_api.dart';

/// Erfundene Daten für Demo und Tests.
class DemoApi implements MyttApi {
  DemoApi({
    this.premium = true,
    this.loggedIn = true,
    this.stress = false,
    this.pause = Duration.zero,
  });

  /// Abstand zum letzten Spiel.
  final Duration pause;

  /// Großer Verein und sehr lange Namen, um das Layout zu prüfen.
  final bool stress;
  final bool premium;
  bool loggedIn;
  bool offline = false;

  static const club = Club(
    number: '1',
    federation: 'DEMO',
    name: 'TTC Musterstadt',
    externalId: 'c1',
  );

  static const _names = [
    'Toni Test', 'Robin Probe', 'Alex Beispiel', 'Kim Muster', //
    'Sascha Vorlage', 'Luca Entwurf', 'Mika Skizze', 'Charlie Modell',
  ];

  static final players = [
    for (final (i, n) in _names.indexed)
      Player(id: 'NU${i + 1}', name: n, club: club.name, points: 1688 - i * 73),
  ];

  void _check() {
    if (offline) throw MyttException('Keine Verbindung zu mytischtennis.de.');
  }

  @override
  Future<Json?> profile() async {
    _check();
    return !loggedIn
        ? null
        : {
            'firstname': 'Alex', 'lastname': 'Beispiel', 'clicktt_id': 3, //
            'ttr': 1542, 'qttr': 1529,
            'user_status': premium ? 'premium' : 'basic',
            'club': {'name': club.name, 'external_id': club.externalId},
          };
  }

  @override
  Future<RankingInfo?> rankingInfo(
    Player player, {
    required bool current,
  }) async {
    _check();
    return (games: player.key == '4' ? 12 : 200, inactive: false, club: club);
  }

  /// Robin ist unter 21, Kim unter 16.
  static final _born = {
    '2': DateTime.now().year - 18,
    '4': DateTime.now().year - 13,
  };

  @override
  Future<List<Player>> clubPlayers(
    Club club, {
    required bool current,
    int? bornFrom,
  }) async {
    _check();
    if (bornFrom != null) {
      return [
        for (final p in players)
          if ((_born[p.key] ?? 1990) >= bornFrom) p,
      ];
    }
    return [
      if (stress)
        const Player(
          id: 'NU900',
          name: 'Maximiliane-Alexandra von Musterhausen-Beispiel',
          points: 1701,
        ),
      ...players,
      if (stress)
        for (var i = 0; i < 220; i++)
          Player(
            id: 'NU${1000 + i}',
            name: 'Mitglied ${i + 1}',
            points: 1170 - i,
          ),
    ];
  }

  @override
  Future<List<Team>> ownTeams() async => [
    Team(
      name: 'Erwachsene',
      league: 'Bezirksliga',
      players: [
        for (final p in players.take(5))
          Player(id: p.id, name: p.name), // wie im Original ohne Punkte
      ],
    ),
  ];

  @override
  Future<List<Club>> searchClubs(String query) async {
    _check();
    return const [club];
  }

  @override
  Future<List<Player>> searchPlayers(String query) async => [
    for (final p in players.take(3))
      Player(id: p.id, name: p.name, club: p.club),
  ];

  @override
  Future<Map<String, int>> pointsFor(List<Player> list) async => {
    for (final p in players) p.key: p.points!,
  };

  @override
  Future<Points> points(Player player) async {
    final p = players.firstWhere((e) => e.key == player.key).points!;
    return (ttr: premium ? p : null, qttr: p - 13, club: club.name);
  }

  @override
  Future<TtrHistory?> history(Player player, {required bool own}) async {
    _check();
    // Rückwärts vom aktuellen Wert, damit die Kurve dort endet.
    final rnd = Random(int.parse(player.key));
    var ttr = players.firstWhere((p) => p.key == player.key).points!;
    final events = <Json>[];
    var best = ttr;
    var day = DateTime.now().subtract(pause);
    for (var i = 0; i < 130; i++) {
      day = day.subtract(const Duration(days: 9));
      // Sommerpause.
      while (day.month >= 5 && day.month <= 8) {
        day = day.subtract(const Duration(days: 9));
      }
      final won = rnd.nextInt(3);
      final delta = won * 9 - 8 + rnd.nextInt(4);
      events.add({
        'event_id': '$i',
        'event_name': stress
            ? 'Offene Internationale Stadtmeisterschaften von Musterstadt 2026'
            : i % 7 == 3
            ? 'Offene Stadtmeisterschaften'
            : 'Bezirksliga | TTC Musterstadt : SV Vorlage III',
        'event_date_time': day.toIso8601String(),
        'matches_won': won,
        'matches_lost': 2 - won,
        'ttr_after': ttr,
        'ttr_delta': delta,
        if (own) 'match': _singles(player, won),
      });
      best = max(best, ttr);
      ttr -= delta;
    }
    return TtrHistory({'max_ttr': best, 'event': events});
  }

  @override
  Future<List<SingleMatch>> matches(
    TtrEvent event,
    Player player, {
    required bool own,
  }) async => [for (final m in _singles(player, event.won)) SingleMatch(m)];

  List<Json> _singles(Player player, int won) {
    final others = players.where((p) => p.key != player.key).take(2).toList();
    return [
      for (final (i, o) in others.indexed)
        {
          'other_person_id': o.id, 'other_person_name': o.name, //
          'other_ttr': o.points,
          // Bilanz und Einzel sollen zusammenpassen.
          ...(i < won
              ? {
                  'own_sets': 3, 'other_sets': 1, //
                  'own_set1': 11, 'other_set1': 7, 'own_set2': 9,
                  'other_set2': 11, 'own_set3': 11, 'other_set3': 5,
                  'own_set4': 12, 'other_set4': 10,
                }
              : {
                  'own_sets': 0, 'other_sets': 3, //
                  'own_set1': 8, 'other_set1': 11, 'own_set2': 6,
                  'other_set2': 11, 'own_set3': 9, 'other_set3': 11,
                }),
        },
    ];
  }

  @override
  Future<void> logout() async => loggedIn = false;
}
