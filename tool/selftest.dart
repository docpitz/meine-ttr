// Prüft auf dem Gerät mit der vorhandenen Anmeldung alle Abfragen:
//   flutter run -t tool/selftest.dart
// Protokolliert nur Feldnamen und Typen, keine Namen, IDs oder Werte.
// ignore_for_file: avoid_print
import 'package:material_ui/material_ui.dart';
import 'package:mytischtennis/src/models.dart';
import 'package:mytischtennis/src/mytt_api.dart';
import 'package:webview_flutter/webview_flutter.dart';

String shape(Object? v, [int depth = 0]) => switch (v) {
  null => 'null',
  _ when depth > 4 => '…',
  Map m =>
    '{${m.entries.map((e) => '${e.key}:${shape(e.value, depth + 1)}').join(', ')}}',
  List l => l.isEmpty ? '[]' : '[${l.length}x ${shape(l.first, depth + 1)}]',
  _ => '${v.runtimeType}',
};

void out(String s) {
  for (var i = 0; i < s.length; i += 700) {
    print(
      'SELFTEST ${s.substring(i, i + 700 > s.length ? s.length : i + 700)}',
    );
  }
}

Future<T?> step<T>(String name, Future<T> Function() run) async {
  try {
    final r = await run();
    out(
      'OK $name${r is List
          ? ' (${r.length})'
          : r == null
          ? ' = null'
          : ''}',
    );
    return r;
  } catch (e) {
    out('FEHLER $name: $e');
    return null;
  }
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final api = WebViewMyttApi();
  api.onResponse = (path, data) => out(
    '  ${path.split('?').first.split('/').take(4).join('/').replaceAll(RegExp('[0-9]+'), '9')} -> ${shape(data)}',
  );
  runApp(
    MaterialApp(
      home: Scaffold(
        body: SafeArea(child: WebViewWidget(controller: api.controller)),
      ),
    ),
  );
  // Fehlerseite unter der Adresse der Webseite, wie nach einem Start ohne Netz.
  await api.profile();
  for (final wait in [0, 3]) {
    await api.controller.loadRequest(
      Uri.parse('https://www.mytischtennis.de:9/'),
    );
    await Future<void>.delayed(Duration(seconds: wait));
    await step('Profil nach Fehlerseite (${wait}s)', api.profile);
  }
  final json = await step('Profil', api.profile);
  if (json == null) return out('ENDE nicht angemeldet');
  final profile = Profile(json);
  out('premium=${profile.isPremium} id=${profile.playerId != null}');
  final me = Player(id: profile.playerId ?? '', name: '');

  Future<Player?> check(String who, Player p, bool own) async {
    final h = await step('Verlauf $who', () => api.history(p, own: own));
    out('  Spiele: ${h?.events.length}');
    if (h == null || h.events.isEmpty) return null;
    final e = h.events.first;
    out(
      '  Datum lesbar: ${e.date != null}, Format: ${e.rawDate?.replaceAll(RegExp('[0-9]'), '9')}',
    );
    final m = await step('Einzel $who', () => api.matches(e, p, own: own));
    return m?.map((x) => x.opponent).nonNulls.firstOrNull;
  }

  final opponent = await check('eigener', me, true);
  if (opponent != null) {
    await step('Punkte Gegner', () => api.points(opponent));
    await check('Gegner', opponent, false);
  }
  await step(
    'Ranglistendaten',
    () => api.rankingInfo(me, current: profile.isPremium),
  );
  final teams = await step('Mannschaften', api.ownTeams);
  out('  Aufstellung: ${teams?.map((t) => t.players.length).toList()}');
  final members = teams?.expand((t) => t.players).toList() ?? [];
  final pts = await step('Punkte Mannschaft', () => api.pointsFor(members));
  out('  ${pts?.length} von ${members.length}');
  final clubs = await step(
    'Vereinssuche',
    () => api.searchClubs(profile.clubName ?? ''),
  );
  final club = clubs?.where((c) => c.name == profile.clubName).firstOrNull;
  out('  eigener Verein gefunden: ${club != null}');
  if (club != null) {
    await step('Vereinsliste', () => api.clubPlayers(club, current: true));
    await step(
      'Vereinsliste unter 21',
      () => api.clubPlayers(
        club,
        current: true,
        bornFrom: DateTime.now().year - 20,
      ),
    );
  }
  await step('Personensuche', () => api.searchPlayers('Müller'));
  out('ENDE');
}
