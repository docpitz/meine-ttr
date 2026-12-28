typedef Json = Map<String, dynamic>;

int? asInt(Object? v) => switch (v) {
  num n => n.round(),
  String s => num.tryParse(s.trim())?.round(),
  _ => null,
};

String? asText(Object? v) {
  final s = v?.toString().trim();
  return s == null || s.isEmpty ? null : s;
}

List<Json> asList(Object? v) => v is List
    ? [
        for (final e in v)
          if (e is Map) e.cast<String, dynamic>(),
      ]
    : [];

String _fullName(Json j) =>
    [asText(j['firstname']), asText(j['lastname'])].nonNulls.join(' ');

/// Der angemeldete Nutzer.
/// Punktzahl; 0 oder weniger heißt, es gibt keine.
int? asPoints(Object? v) => switch (asInt(v)) {
  final p? when p > 0 => p,
  _ => null,
};

class Profile {
  Profile(this.json);
  final Json json;

  String get name => _fullName(json);
  String? get playerId => asText(json['clicktt_id']);
  bool get isPremium =>
      const ['premium', 'premium_plus', 'admin'].contains(json['user_status']);

  /// Die tagesaktuelle TTR zeigt mytischtennis.de nur Premium-Mitgliedern.
  int? get ttr => isPremium ? asPoints(json['ttr']) : null;
  int? get qttr => asPoints(json['qttr']);

  Json? get _club => (json['club'] as Map?)?.cast<String, dynamic>();
  String? get clubName => asText(_club?['name']);
  String? get clubExternalId => asText(_club?['external_id']);
}

class Club {
  const Club({
    required this.number,
    required this.federation,
    required this.name,
    this.externalId,
  });

  Club.fromJson(Json j)
    : number = asText(j['clubnr']) ?? '',
      federation = asText(j['organization_short']) ?? '',
      name = asText(j['clubname']) ?? 'Unbekannter Verein',
      externalId = asText(j['external_id']);

  final String number;
  final String federation;
  final String name;
  final String? externalId;
}

class Player {
  const Player({required this.id, required this.name, this.club, this.points});

  /// Zeile der Rangliste; `fedRank` enthält dort die Punkte.
  Player.fromRanking(Json j)
    : id = asText(j['personId']) ?? '',
      name = _fullName(j),
      club = asText(j['clubName']),
      points = asInt(j['fedRank']);

  /// Treffer der Suche oder Eintrag einer Aufstellung (ohne Punkte).
  Player.fromSearch(Json j)
    : id = asText(j['internal_id']) ?? '',
      name = _fullName(j),
      club = asText(j['club_name']),
      points = null;

  final String id;
  final String name;
  final String? club;
  final int? points;

  /// IDs kommen mal mit, mal ohne „NU“ davor.
  String get key => playerKey(id);

  Player withPoints(int? value) =>
      Player(id: id, name: name, club: club, points: value ?? points);
}

/// Reine Nummer einer Spieler-ID. Die Webseite nutzt „NU123“, „123“ und eine
/// kodierte Form („P…“ mit Prüfsumme in den letzten beiden Stellen).
String playerKey(String id) {
  if (id.startsWith('P') && id.length > 3) {
    final v = int.tryParse(id.substring(1, id.length - 2), radix: 16);
    if (v != null) return '${v >> 3}';
  }
  return id.replaceFirst(RegExp('^NU'), '').replaceFirst(RegExp('^0+'), '');
}

/// Kodierte Form, wie sie in Adressen der Webseite steht.
String? encodedPlayerId(String id) {
  final n = int.tryParse(playerKey(id));
  if (n == null) return null;
  final sum = '$n'.split('').fold(0, (s, d) => s + int.parse(d)) % 256;
  String hex(int v) => v.toRadixString(16).toUpperCase();
  return 'P${hex(n << 3)}${hex(sum).padLeft(2, '0')}';
}

/// Personen, die anonym bleiben möchten: `[{clickTTId: …}]`.
Set<String> hiddenKeys(List<Object?> list) => {
  for (final e in list)
    if (asText(e is Map ? e['clickTTId'] : e) case final id?) playerKey(id),
};

/// Jede Person nur einmal, die erste Nennung zählt.
List<Player> distinctPlayers(List<Player> list) {
  final seen = <String>{};
  return [
    for (final p in list)
      if (seen.add(p.key)) p,
  ];
}

class Team {
  const Team({required this.name, required this.players, this.league});
  final String name;
  final String? league;

  /// In Aufstellungsreihenfolge.
  final List<Player> players;
}

typedef Points = ({int? ttr, int? qttr, String? club});

/// Was die Rangliste sonst noch über eine Person weiß. [inactive]: seit
/// einem Jahr ohne gewertetes Spiel.
typedef RankingInfo = ({int? games, bool? inactive, Club? club});
typedef SearchResult = ({List<Club> clubs, List<Player> players});

/// Eine gewertete Veranstaltung (Mannschaftsspiel oder Turnier).
class TtrEvent {
  TtrEvent(this.json);
  final Json json;

  String? get id => asText(json['event_id']);
  String? get rawDate => asText(json['event_date_time']);
  late final DateTime? date = DateTime.tryParse(rawDate ?? '')?.toLocal();
  String get name => asText(json['event_name']) ?? 'Unbekannte Veranstaltung';

  /// Punktspiele heißen „Liga | Heim : Gast“.
  late final List<String> _parts = [
    for (final p in name.split('|')) p.trim().replaceAll(RegExp(r'\s+'), ' '),
  ];
  String get title => _parts.last;
  String? get league =>
      _parts.length < 2 ? null : _parts.take(_parts.length - 1).join(' · ');

  /// Startjahr der Saison, sie beginnt im Juli.
  late final int? season = switch (date) {
    null => null,
    final d => d.month >= 7 ? d.year : d.year - 1,
  };

  /// Den eigenen Verlauf liefert die Webseite samt Einzeln.
  bool get hasMatches => asMatchList(json['match']).isNotEmpty;
  int get won => asInt(json['matches_won']) ?? 0;
  int get lost => asInt(json['matches_lost']) ?? 0;
  int? get delta => asInt(json['ttr_delta']);
  int? get ttrAfter => asPoints(json['ttr_after']);
}

class TtrHistory {
  TtrHistory(Json json)
    : maxTtr = asPoints(json['max_ttr']),
      events = [for (final e in asList(json['event'])) TtrEvent(e)]
        ..sort(
          (a, b) =>
              (b.date ?? DateTime(1900)).compareTo(a.date ?? DateTime(1900)),
        );

  final int? maxTtr;

  /// Neueste zuerst.
  final List<TtrEvent> events;
}

/// Einzel einer Veranstaltung: die Liste selbst oder ein Objekt, in dem sie
/// unter `match` steht.
List<Json> asMatchList(Object? v) =>
    v is Map ? asMatchList(v['match']) : asList(v);

/// Ein Einzel innerhalb einer Veranstaltung.
class SingleMatch {
  SingleMatch(this.json, {this.hidden = false});
  final Json json;

  /// Gegner möchte anonym bleiben.
  final bool hidden;

  /// `null`, wenn der Gegner nicht verlinkt werden kann.
  Player? get opponent {
    final id = asText(json['other_person_id']);
    if (hidden || id == null) return null;
    return Player(id: id, name: opponentName, points: asInt(json['other_ttr']));
  }

  String get opponentName =>
      hidden ? 'Anonym' : asText(json['other_person_name']) ?? 'Unbekannt';
  int? get opponentTtr => asInt(json['other_ttr']);
  int get ownSets => asInt(json['own_sets']) ?? 0;
  int get otherSets => asInt(json['other_sets']) ?? 0;

  List<String> get sets => [
    for (var i = 1; i <= 7; i++)
      if ((asInt(json['own_set$i']) ?? 0) + (asInt(json['other_set$i']) ?? 0) >
          0)
        '${asInt(json['own_set$i']) ?? 0}:${asInt(json['other_set$i']) ?? 0}',
  ];
}
