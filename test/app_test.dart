import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mytischtennis/main.dart';
import 'package:mytischtennis/src/app_state.dart';
import 'package:mytischtennis/src/calculator.dart';
import 'package:mytischtennis/src/demo_api.dart';
import 'package:mytischtennis/src/models.dart';
import 'package:mytischtennis/src/mytt_api.dart';
import 'package:mytischtennis/src/ttr_chart.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _CountingApi extends DemoApi {
  int calls = 0;
  int histories = 0;

  /// Hält Antworten zurück, bis der Test sie freigibt.
  Completer<void>? gate;

  @override
  Future<TtrHistory?> history(Player player, {required bool own}) {
    histories++;
    return super.history(player, own: own);
  }

  @override
  Future<List<SingleMatch>> matches(
    TtrEvent event,
    Player player, {
    required bool own,
  }) async {
    if (!own) calls++;
    if (!own) await gate?.future;
    return super.matches(event, player, own: own);
  }
}

void phone(WidgetTester t, Size size) {
  t.view.physicalSize = size;
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
}

/// Premium-Konto, aber es gibt überall nur Q-TTR.
class _OnlyQttrApi extends DemoApi {
  @override
  Future<Json?> profile() async => {...?await super.profile(), 'ttr': null};

  @override
  Future<Points> points(Player player) async {
    final p = await super.points(player);
    return (ttr: null, qttr: p.qttr, club: p.club);
  }

  @override
  Future<TtrHistory?> history(Player player, {required bool own}) async {
    final h = await super.history(player, own: own);
    return TtrHistory({
      'event': [
        for (final e in h!.events)
          {...e.json, 'ttr_after': null, 'ttr_delta': null},
      ],
    });
  }
}

/// Die Rangliste kennt niemanden, nur die Einzelabfrage.
class _SparseApi extends DemoApi {
  int calls = 0;
  bool limited = false;

  @override
  Future<Map<String, int>> pointsFor(List<Player> players) async => {};

  @override
  Future<Points> points(Player player) async {
    calls++;
    if (limited) throw MyttException('Zu viele Abfragen.');
    return switch (player.key) {
      '1' => (ttr: 1688, qttr: 1675, club: null),
      '2' => (ttr: null, qttr: 1602, club: null),
      _ => throw NoPointsException(),
    };
  }
}

Future<AppState> pump(WidgetTester t, DemoApi api) async {
  if (t.view.physicalSize == const Size(2400, 1800)) {
    phone(t, const Size(420, 1000));
  }
  SharedPreferences.setMockInitialValues({});
  final state = AppState(api, await SharedPreferences.getInstance());
  await t.pumpWidget(TtrApp(state: state, website: const Text('WEB')));
  await t.pumpAndSettle();
  return state;
}

String myPoints(WidgetTester t) =>
    t.widget<Text>(find.byKey(const Key('points')).last).data!;

void main() {
  test('Spieler-IDs werden unabhängig vom Präfix verglichen', () {
    expect(playerKey('NU123'), playerKey('123'));
    expect(playerKey('NU00123'), '123');
    // 1234567 << 3 = 0x96B438, Quersumme 28 = 0x1C
    expect(encodedPlayerId('NU1234567'), 'P96B4381C');
    expect(playerKey('P96B4381C'), '1234567');
  });

  test('Ranglistenzeile: fedRank sind die Punkte', () {
    final p = Player.fromRanking({
      'personId': 'NU7', 'firstname': 'A', 'lastname': 'B', //
      'clubName': 'C', 'fedRank': 1500, 'rank': 3,
    });
    expect((p.name, p.club, p.points), ('A B', 'C', 1500));
  });

  test('Doppelt genannte Personen erscheinen einmal', () {
    final list = distinctPlayers([
      Player(id: 'NU1', name: 'A'),
      Player(id: 'NU2', name: 'B'),
      Player(id: 'NU01', name: 'A'),
    ]);
    expect(list.map((p) => p.name), ['A', 'B']);
  });

  test('Anonyme Personen werden erkannt', () {
    final keys = hiddenKeys([
      {'clickTTId': 'NU12'},
      {'clickTTId': 'P96B4381C'},
      '34',
      null,
    ]);
    expect(keys, {'12', '1234567', '34'});
  });

  test('Einzel werden in jeder Verschachtelung gefunden', () {
    final list = [
      {'own_sets': 3},
    ];
    expect(asMatchList({'event_id': 1, 'match': list}), hasLength(1));
    expect(asMatchList(list), hasLength(1));
    expect(asMatchList({'error': 'x'}), isEmpty);
    expect(asMatchList(null), isEmpty);
  });

  testWidgets('eigene Punkte, Mannschaft mit Punkten, Verein', (t) async {
    await pump(t, DemoApi());
    expect(myPoints(t), '1542');
    expect(find.text('Erwachsene'), findsOneWidget);
    expect(find.text('1688'), findsOneWidget); // aus der Vereinsliste ergänzt
    await t.tap(find.text('Verein'));
    await t.pumpAndSettle();
    expect(find.text('8 Personen'), findsOneWidget);
  });

  testWidgets('nach langer Pause sind trotzdem Spiele zu sehen', (t) async {
    await pump(t, DemoApi(pause: const Duration(days: 600)));
    await t.tap(find.text('Verlauf'));
    await t.pumpAndSettle();
    // Leere Zeiträume bleiben wählbar und erklären sich.
    int shown() => t.widget<TtrChart>(find.byType(TtrChart)).events.length;
    final threeYears = shown();
    for (final r in ['6 Mon.', '1 Jahr']) {
      await t.tap(find.text(r));
      await t.pumpAndSettle();
      expect(find.byType(TtrChart), findsNothing);
      expect(find.textContaining('keine Begegnungen'), findsOneWidget);
    }
    await t.tap(find.text('3 Jahre'));
    await t.pumpAndSettle();
    expect(shown(), threeYears);
    await t.tap(find.text('1 Jahr'));
    await t.pumpAndSettle();
    await t.tap(find.text('Alles anzeigen'));
    await t.pumpAndSettle();
    expect(shown(), 130);
    await t.tap(find.text('Alles'));
    await t.pumpAndSettle();
    expect(shown(), 130);
    expect(threeYears, lessThan(130));
    expect(find.byType(TtrChart), findsOneWidget);
    expect(find.text('Toni Test'), findsWidgets);
  });

  testWidgets('Basis-Mitglieder sehen die Q-TTR', (t) async {
    await pump(t, DemoApi(premium: false));
    expect(myPoints(t), '1529');
  });

  testWidgets('nur Q-TTR: eigene Seite und Gegner bleiben benutzbar', (
    t,
  ) async {
    await pump(t, _OnlyQttrApi());
    expect(myPoints(t), '1529');
    await t.tap(find.widgetWithText(FilledButton, 'Verlauf'));
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);
    expect(myPoints(t), '1529');
    // Kein leeres Diagramm und keine erfundene Bilanz von ±0.
    expect(find.byType(TtrChart), findsNothing);
    expect(find.byType(TabBar), findsNothing);
    expect(find.text('±0'), findsNothing);
    expect(find.textContaining('Saison 20'), findsWidgets);
    await t.tap(find.text('Toni Test').first);
    await t.pumpAndSettle();
    expect(myPoints(t), '1675');
    expect(find.textContaining('Saison 20'), findsWidgets);
    expect(t.takeException(), isNull);
  });

  testWidgets('Basis-Konto: eigene Begegnungen ohne Diagramm', (t) async {
    await pump(t, DemoApi(premium: false));
    await t.tap(find.widgetWithText(FilledButton, 'Verlauf'));
    await t.pumpAndSettle();
    expect(myPoints(t), '1529');
    expect(find.byType(TtrChart), findsNothing);
    expect(find.textContaining('Saison 20'), findsWidgets);
    expect(find.text('Toni Test'), findsWidgets);
    expect(t.takeException(), isNull);
  });

  testWidgets('Suche findet Personen und Vereine', (t) async {
    await pump(t, DemoApi());
    await t.tap(find.text('Suche'));
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextField), 'ab');
    await t.tap(find.byTooltip('Suchen'));
    await t.pumpAndSettle();
    expect(find.textContaining('Mindestens 3'), findsOneWidget);

    await t.enterText(find.byType(TextField), 'muster');
    await t.tap(find.byTooltip('Suchen'));
    await t.pumpAndSettle();
    expect(find.text('Personen 3'), findsOneWidget);
    await t.tap(find.text('Toni Test'));
    await t.pumpAndSettle();
    expect(find.text('1675'), findsOneWidget);
    await t.tap(find.byTooltip('Zurück'));
    await t.pumpAndSettle();

    await t.tap(find.text('Vereine 1'));
    await t.pumpAndSettle();
    await t.tap(find.text('DEMO'));
    await t.pumpAndSettle();
    expect(find.text('Charlie Modell'), findsOneWidget);
  });

  testWidgets('Verlauf: vom eigenen über Gegner zu Gegner', (t) async {
    t.view.physicalSize = const Size(420, 1600);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await pump(t, DemoApi());
    await t.tap(find.widgetWithText(FilledButton, 'Verlauf'));
    await t.pumpAndSettle();
    expect(find.byType(TtrChart), findsOneWidget);
    await t.tap(find.text('Toni Test'));
    await t.pumpAndSettle();
    expect(find.byType(TtrChart), findsOneWidget);
    expect(myPoints(t), '1688');
    await t.pump(const Duration(milliseconds: 400));
    await t.pumpAndSettle();
    await t.tap(find.text('Robin Probe'));
    await t.pumpAndSettle();
    expect(myPoints(t), '1615');
    expect(find.byType(TtrChart), findsOneWidget);
    // Zurück an den Anfang, aus jeder Tiefe.
    expect(find.byTooltip('Zum Anfang'), findsOneWidget);
    for (final r in ['6 Mon.', '3 Jahre', 'Alles']) {
      await t.tap(find.text(r));
      await t.pumpAndSettle();
    }
    expect(t.takeException(), isNull);
    await t.tap(find.byTooltip('Zum Anfang'));
    await t.pumpAndSettle();
    expect(myPoints(t), '1542');
    expect(find.text('Erwachsene'), findsOneWidget);
  });

  testWidgets('Wischen im Diagramm zeigt die Begegnung darunter', (t) async {
    await pump(t, DemoApi());
    await t.tap(find.widgetWithText(FilledButton, 'Verlauf'));
    await t.pumpAndSettle();
    String selected() =>
        t.widget<Text>(find.byKey(const Key('selected'))).data!;
    expect(selected(), 'TTR 1542');
    final chart = t.getRect(find.byType(TtrChart));
    final g = await t.startGesture(chart.centerRight - const Offset(12, 0));
    final seen = <String>{};
    for (var i = 0; i < 25; i++) {
      await g.moveBy(const Offset(-10, 0));
      await t.pump();
      seen.add(selected());
    }
    expect(seen.length, greaterThan(8));
    await g.up();
    await t.pumpAndSettle();
    // Die Auswahl bleibt stehen und lässt sich genau nachstellen.
    final before = selected();
    expect(before, isNot('TTR 1542'));
    TtrChart c() => t.widget(find.byType(TtrChart));
    final i = c().selected;
    await t.ensureVisible(find.byTooltip('Nächste Begegnung'));
    await t.tap(find.byTooltip('Nächste Begegnung'));
    await t.pumpAndSettle();
    expect(c().selected, i + 1);
  });

  testWidgets('Quer füllt das Diagramm den Bildschirm, Auswahl bleibt', (
    t,
  ) async {
    await pump(t, DemoApi());
    await t.tap(find.widgetWithText(FilledButton, 'Verlauf'));
    await t.pumpAndSettle();
    await t.tapAt(t.getCenter(find.byType(TtrChart)));
    await t.pumpAndSettle();
    String selected() =>
        t.widget<Text>(find.byKey(const Key('selected'))).data!;
    final before = selected();
    phone(t, const Size(915, 412));
    await t.pumpAndSettle();
    expect(find.byType(TabBar), findsNothing);
    expect(selected(), before);
    await t.tapAt(t.getCenter(find.byType(TtrChart)) + const Offset(150, 0));
    await t.pumpAndSettle();
    expect(selected(), isNot(before));
    await t.tap(find.text('Toni Test'));
    await t.pumpAndSettle();
    expect(find.byType(TtrChart), findsOneWidget);
    phone(t, const Size(412, 915));
    await t.pumpAndSettle();
    expect(find.byType(TabBar), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  testWidgets('Wischen fragt fremde Einzel erst nach kurzer Ruhe ab', (
    t,
  ) async {
    final api = _CountingApi();
    await pump(t, api);
    await t.tap(find.text('Toni Test'));
    await t.pump();
    await t.pumpAndSettle();
    await t.pump(const Duration(milliseconds: 400));
    await t.pumpAndSettle();
    final start = api.calls;
    final chart = t.getRect(find.byType(TtrChart));
    final g = await t.startGesture(chart.centerRight - const Offset(12, 0));
    for (var i = 0; i < 25; i++) {
      await g.moveBy(const Offset(-10, 0));
      await t.pump(const Duration(milliseconds: 16));
    }
    expect(api.calls, start);
    await t.pump(const Duration(milliseconds: 400));
    expect(api.calls, start + 1);
    await g.up();
    await t.pumpAndSettle();
  });

  testWidgets('Begonnene Abrufe laufen zu Ende und bleiben gemerkt', (t) async {
    final api = _CountingApi();
    await pump(t, api);
    Future<void> open() async {
      await t.tap(find.text('Toni Test'));
      await t.pumpAndSettle();
      await t.pump(const Duration(milliseconds: 400));
      await t.pump();
    }

    await open();
    final start = api.calls;
    final gate = api.gate = Completer<void>();
    // Laden beginnt, dann weiter zur nächsten, dann Seite zu.
    for (var i = 0; i < 2; i++) {
      await t.tap(find.byTooltip('Vorherige Begegnung'));
      await t.pump();
      expect(find.byType(CircularProgressIndicator), findsNothing);
      await t.pump(const Duration(milliseconds: 250));
      await t.pump();
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
    }
    expect(api.calls, start + 2);
    await t.tap(find.byType(BackButton));
    await t.pump();
    await t.pump(const Duration(seconds: 1));
    gate.complete();
    await t.pumpAndSettle();

    await open();
    for (var i = 0; i < 2; i++) {
      await t.tap(find.byTooltip('Vorherige Begegnung'));
      await t.pump();
      expect(find.text('Robin Probe'), findsOneWidget);
      await t.pump(const Duration(milliseconds: 400));
    }
    expect(api.calls, start + 2);
    expect(api.histories, 1);
  });

  testWidgets('Begegnungen zeigen Laden und Geladenes aus dem Diagramm', (
    t,
  ) async {
    final api = _CountingApi();
    await pump(t, api);
    final gate = api.gate = Completer<void>();
    await t.tap(find.text('Toni Test'));
    // Der Kreis dreht sich, bis der Test die Antwort freigibt.
    for (var i = 0; i < 10; i++) {
      await t.pump(const Duration(milliseconds: 100));
    }
    expect(api.calls, 1);
    await t.tap(find.text('Begegnungen'));
    for (var i = 0; i < 5; i++) {
      await t.pump(const Duration(milliseconds: 100));
    }
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    gate.complete();
    await t.pumpAndSettle();
    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(find.text('Robin Probe'), findsOneWidget);
    expect(api.calls, 1);

    // Von Hand geöffnet: auch hier der Kreis, danach kein neuer Abruf.
    final second = api.gate = Completer<void>();
    final card = find.text('Offene Stadtmeisterschaften').first;
    await t.ensureVisible(card);
    await t.tap(card);
    await t.pump();
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    second.complete();
    await t.pumpAndSettle();
    expect(api.calls, 2);
    await t.tap(card);
    await t.pumpAndSettle();
    await t.tap(card);
    await t.pumpAndSettle();
    expect(api.calls, 2);
  });

  testWidgets('Begegnungen: nach Saison, fremde zum Aufklappen', (t) async {
    await pump(t, DemoApi());
    await t.tap(find.text('Toni Test'));
    await t.pumpAndSettle();
    await t.tap(find.text('Begegnungen'));
    await t.pumpAndSettle();
    expect(find.textContaining('Saison 20'), findsWidgets);
    // Die neueste ist vom Diagramm her schon geladen, die übrigen sind zu.
    expect(find.text('Robin Probe'), findsOneWidget);
    await t.tap(find.text('TTC Musterstadt : SV Vorlage III').at(1));
    await t.pumpAndSettle();
    expect(find.text('Robin Probe'), findsNWidgets(2));
  });

  testWidgets('Ältere Saisons sind zu und klappen auf', (t) async {
    await pump(t, DemoApi());
    await t.tap(find.widgetWithText(FilledButton, 'Verlauf'));
    await t.pumpAndSettle();
    await t.tap(find.text('Begegnungen'));
    await t.pumpAndSettle();
    expect(find.text('Toni Test'), findsWidgets);
    await t.tap(find.textContaining('Saison 20').first);
    await t.pumpAndSettle();
    expect(find.text('Toni Test'), findsNothing);
    expect(find.textContaining('Saison 20').evaluate().length, greaterThan(3));
    await t.tap(find.textContaining('Saison 20').at(1));
    await t.pumpAndSettle();
    expect(find.text('Toni Test'), findsWidgets);
  });

  testWidgets('Vollbild per Knopf, Zurück schließt nur das Vollbild', (
    t,
  ) async {
    final calls = <Object?>[];
    t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (c) async {
        if (c.method == 'SystemChrome.setPreferredOrientations') {
          calls.add(c.arguments);
        }
        return null;
      },
    );
    await pump(t, DemoApi());
    await t.tap(find.widgetWithText(FilledButton, 'Verlauf'));
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('Diagramm im Vollbild'));
    expect(calls.last, hasLength(2));
    phone(t, const Size(915, 412));
    await t.pumpAndSettle();
    await t.tap(find.text('1 Jahr'));
    await t.pumpAndSettle();
    await t.tap(find.text('Alles').last);
    await t.pumpAndSettle();
    expect(t.widget<TtrChart>(find.byType(TtrChart)).events, hasLength(130));
    await t.binding.handlePopRoute();
    expect(calls.last, isEmpty);
    phone(t, const Size(412, 915));
    await t.pumpAndSettle();
    expect(find.byType(TtrChart), findsOneWidget);
    expect(find.byType(TabBar), findsOneWidget);
  });

  testWidgets('Leerer Zeitraum im Vollbild beendet das Vollbild', (t) async {
    await pump(t, DemoApi(pause: const Duration(days: 600)));
    await t.tap(find.text('Verlauf'));
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('Diagramm im Vollbild'));
    phone(t, const Size(915, 412));
    await t.pumpAndSettle();
    await t.tap(find.text('3 Jahre'));
    await t.pumpAndSettle();
    await t.tap(find.text('1 Jahr'));
    await t.pumpAndSettle();
    phone(t, const Size(412, 915));
    await t.pumpAndSettle();
    expect(find.textContaining('keine Begegnungen'), findsOneWidget);
    expect(find.byType(TabBar), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  test('Begegnung: Liga, Paarung und Saison', () {
    final e = TtrEvent({
      'event_name': 'BKA | SV A II  : TSV B',
      'event_date_time': '2025-04-11 20:00:00',
    });
    expect((e.league, e.title, e.season), ('BKA', 'SV A II : TSV B', 2024));
    expect(TtrEvent({'event_name': 'Turnier'}).league, isNull);
  });

  testWidgets('ohne Premium kein fremder Verlauf', (t) async {
    await pump(t, DemoApi(premium: false));
    await t.tap(find.text('Toni Test'));
    await t.pumpAndSettle();
    expect(find.textContaining('nur Premium'), findsOneWidget);
    expect(find.byType(TtrChart), findsNothing);
  });

  Future<void> searchMuster(WidgetTester t) async {
    await t.tap(find.text('Suche'));
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextField), 'muster');
    await t.tap(find.byTooltip('Suchen'));
    await t.pumpAndSettle();
  }

  testWidgets('Suche lädt fehlende Punkte einzeln nach', (t) async {
    final api = _SparseApi();
    await pump(t, api);
    await searchMuster(t);
    await t.pump(const Duration(milliseconds: 400));
    await t.pumpAndSettle();
    expect(find.text('1688'), findsOneWidget);
    expect(find.text('1602'), findsOneWidget);
    expect(find.text('Q-TTR'), findsOneWidget);
    expect(find.text('–'), findsOneWidget);
    expect(api.calls, 3);
  });

  test('Nachladen hält sich an die Grenze und pausiert bei Fehlern', () async {
    final api = _SparseApi();
    final loader = PointsLoader(api);
    for (var i = 1; i <= 400; i++) {
      loader.request(Player(id: 'NU$i', name: '$i'));
    }
    await pumpEventQueue(times: 2000);
    expect(api.calls, 180);

    final other = _SparseApi()..limited = true;
    final paused = PointsLoader(other);
    for (var i = 1; i <= 50; i++) {
      paused.request(Player(id: 'NU$i', name: '$i'));
    }
    await pumpEventQueue(times: 500);
    expect(other.calls, 3);
  });

  test('TTR-Rechner: Beispiele aus der alten App', () {
    List<({int points, bool won})> list(List<int> won, List<int> lost) => [
      for (final p in won) (points: p, won: true),
      for (final p in lost) (points: p, won: false),
    ];
    // Tabelle des DTTB.
    expect(winChance(1650, 1500), closeTo(.9091, .0001));
    expect(winChance(1650, 1750), closeTo(.1773, .0001));
    expect(ttrChange(1615, 16, list([1593], [])), 7);
    expect(
      ttrChange(
        1576,
        16,
        list([1625, 1581, 1562, 1635, 1594, 1651, 1688], [1645]),
      ),
      68,
    );
    expect(ttrChange(1662, 16, list([1512], [1630, 1512])), -23);
    expect(ttrChange(1170, 24, list([921, 837, 789, 1121, 857, 926], [])), 9);
  });

  String textOf(WidgetTester t, String key) =>
      t.widget<Text>(find.byKey(Key(key))).data!;

  testWidgets('Rechner: von Hand, Konstante bleibt, Zurücksetzen', (t) async {
    final s = await pump(t, DemoApi());
    await t.tap(find.text('Rechner'));
    await t.pumpAndSettle();
    expect(textOf(t, 'result'), '1542');
    await t.tap(find.text('Von Hand'));
    await t.pumpAndSettle();
    expect(find.text('Punkte eintragen'), findsOneWidget);
    await t.enterText(find.byType(TextField).last, '1542');
    await t.pumpAndSettle();
    expect(find.text('Siegchance 50 %'), findsOneWidget);
    expect(textOf(t, 'change'), '−8');
    await t.tap(find.text('Sieg'));
    await t.pumpAndSettle();
    expect(textOf(t, 'result'), '1550');

    expect(textOf(t, 'factor'), '16');
    await t.tap(find.text('Konstante'));
    await t.pumpAndSettle();
    await t.tap(find.text('Unter 16'));
    await t.tap(find.text('Weniger als 30 gewertete Einzel'));
    await t.pumpAndSettle();
    expect(textOf(t, 'factor'), '28');
    await t.tap(find.byType(BackButton));
    await t.pumpAndSettle();
    expect(textOf(t, 'factor'), '28');
    expect(textOf(t, 'change'), '+14');

    await t.enterText(find.byType(TextField).first, '');
    await t.pumpAndSettle();
    expect(textOf(t, 'result'), '–');
    await t.tap(find.byTooltip('Zurücksetzen'));
    await t.pumpAndSettle();
    expect(textOf(t, 'result'), '1542');
    expect(s.calculator.duels, isEmpty);
    final prefs = await SharedPreferences.getInstance();
    expect(AppState(s.api, prefs).calculator.factor, 28);
    await s.logout();
    expect(AppState(s.api, prefs).calculator.factor, 16);
  });

  testWidgets('Rechner: Gegner aus der Suche, Punkte werden nachgeladen', (
    t,
  ) async {
    final s = await pump(t, _SparseApi());
    await t.tap(find.text('Rechner'));
    await t.pumpAndSettle();
    await t.tap(find.text('Gegner suchen'));
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextField), 'muster');
    await t.tap(find.byTooltip('Suchen'));
    await t.pumpAndSettle();
    final toni = s.calculator;
    await t.tap(find.text('Toni Test'));
    await t.tap(find.text('Robin Probe'));
    await t.pumpAndSettle();
    expect(toni.duels.map((d) => (d.points, d.quarterly)), [
      (1688, false),
      (1602, true),
    ]);
    await t.tap(find.text('Robin Probe'));
    await t.pumpAndSettle();
    await t.tap(find.text('Fertig'));
    await t.pumpAndSettle();
    expect(find.text('Toni Test'), findsOneWidget);
    expect(find.text('Robin Probe'), findsNothing);
    expect(textOf(t, 'change'), '−2');
  });

  test('Lange Pause und Grenzjahrgang', () {
    final now = DateTime(2026, 12, 28);
    TtrEvent event(int daysAgo, int games) => TtrEvent({
      'event_date_time': now.subtract(Duration(days: daysAgo)).toString(),
      'matches_won': games,
      'matches_lost': 0,
    });
    expect(afterLongBreak([], now), isNull);
    expect(afterLongBreak([event(400, 3)], now), isTrue);
    expect(afterLongBreak([event(10, 3), event(20, 3)], now), isFalse);
    expect(afterLongBreak([event(10, 3), event(500, 3)], now), isTrue);
    expect(
      afterLongBreak([event(10, 8), event(20, 8), event(500, 3)], now),
      isFalse,
    );
    expect(bornFrom(16, now), 2011);
    expect(bornFrom(16, DateTime(2026, 3)), 2010);
  });

  testWidgets('Rechner: Konstante der gesuchten Person, überschreibbar', (
    t,
  ) async {
    final s = await pump(t, DemoApi());
    final calc = s.calculator;
    await t.tap(find.text('Rechner'));
    await t.pumpAndSettle();
    expect((calc.factor, calc.complete), (16, true));

    // Robin ist unter 21, Kim unter 16 und hat erst 12 Einzel.
    await calc.chooseOwn(DemoApi.players[1]);
    await t.pumpAndSettle();
    expect((calc.age, calc.factor), (AgeGroup.under21, 20));
    await calc.chooseOwn(DemoApi.players[3]);
    await t.pumpAndSettle();
    expect((calc.age, calc.fewGames), (AgeGroup.under16, true));
    expect(textOf(t, 'factor'), '28');

    await t.tap(find.text('Konstante'));
    await t.pumpAndSettle();
    expect(find.textContaining('Automatisch ermittelt'), findsOneWidget);
    await t.tap(find.text('Ab 21'));
    await t.pumpAndSettle();
    expect(calc.factor, 20);
    expect(find.textContaining('Von dir angepasst'), findsOneWidget);
    await t.tap(find.text('Wieder automatisch'));
    await t.pumpAndSettle();
    expect(calc.factor, 28);

    // Angaben für andere landen nicht bei mir.
    calc.longBreak = true;
    await calc.chooseOwn(null);
    await t.pumpAndSettle();
    expect((calc.factor, calc.overridden), (16, false));
  });

  testWidgets('Rechner: eigene Punkte nach Namen suchen', (t) async {
    final s = await pump(t, _SparseApi());
    final calc = s.calculator;
    await calc.toggle(DemoApi.players[0]);
    await t.tap(find.text('Rechner'));
    await t.pumpAndSettle();
    Future<void> choose(String name) async {
      await t.tap(find.byTooltip('Nach Namen suchen'));
      await t.pumpAndSettle();
      await t.enterText(find.byType(TextField), 'muster');
      await t.tap(find.byTooltip('Suchen'));
      await t.pumpAndSettle();
      expect(find.text('Fertig'), findsNothing);
      await t.tap(find.text(name));
      await t.pumpAndSettle();
    }

    // Punkte fehlen in der Liste und werden nachgeladen; nur Q-TTR.
    await choose('Robin Probe');
    expect(textOf(t, 'result'), '${1602 + calc.change!}');
    expect(find.text('Neue Punkte  ·  Robin Probe'), findsOneWidget);
    expect(calc.ownQuarterly, isTrue);
    expect(calc.duels, hasLength(1));
    await t.tap(find.byTooltip('Wieder meine Punkte'));
    await t.pumpAndSettle();
    expect(calc.own, 1542);

    // Wer selbst rechnet, ist kein Gegner mehr.
    await choose('Toni Test');
    expect(calc.own, 1688);
    expect(calc.duels, isEmpty);
    await t.tap(find.byTooltip('Zurücksetzen'));
    await t.pumpAndSettle();
    expect(textOf(t, 'result'), '1542');
  });

  testWidgets('Spielerseite: in den Rechner und wieder heraus', (t) async {
    final s = await pump(t, DemoApi());
    await t.tap(find.text('Toni Test'));
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('In den Rechner'));
    await t.pumpAndSettle();
    expect(s.calculator.duels.single.points, 1688);
    await t.tap(find.byTooltip('Aus dem Rechner nehmen'));
    await t.pumpAndSettle();
    expect(s.calculator.duels, isEmpty);
  });

  testWidgets('Suche meldet Verbindungsfehler', (t) async {
    final api = DemoApi();
    await pump(t, api);
    api.offline = true;
    await t.tap(find.text('Suche'));
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextField), 'muster');
    await t.tap(find.byTooltip('Suchen'));
    await t.pumpAndSettle();
    expect(find.textContaining('Keine Verbindung'), findsOneWidget);
  });

  testWidgets('Anmeldung führt zur Webseite und zurück', (t) async {
    final api = DemoApi(loggedIn: false);
    await pump(t, api);
    await t.tap(find.textContaining('mytischtennis.de anmelden'));
    await t.pumpAndSettle();
    expect(find.text('WEB'), findsOneWidget);
    api.loggedIn = true;
    await t.tap(find.text('Fertig'));
    await t.pumpAndSettle();
    expect(find.text('WEB'), findsNothing);
    expect(myPoints(t), '1542');
  });

  testWidgets('offline bleiben Punkte sichtbar, Abmelden löscht sie', (
    t,
  ) async {
    final api = DemoApi();
    final s = await pump(t, api);
    api.offline = true;
    await s.refresh();
    expect(s.error, contains('Keine Verbindung'));
    final prefs = await SharedPreferences.getInstance();
    expect(AppState(api, prefs).profile?.ttr, 1542);
    await s.logout();
    expect(AppState(api, prefs).loggedIn, isFalse);
    await t.pumpAndSettle();
    expect(find.textContaining('mytischtennis.de anmelden'), findsOneWidget);
  });

  for (final (size, scale) in const [
    (Size(320, 640), 1.0),
    (Size(320, 640), 2.0),
    (Size(1024, 1366), 1.0),
    (Size(844, 390), 1.3),
  ]) {
    testWidgets('Layout hält bei $size mit Schrift x$scale', (t) async {
      t.view.physicalSize = size;
      t.view.devicePixelRatio = 1;
      t.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(t.view.reset);
      addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
      final s = await pump(t, DemoApi(stress: true));
      await t.tap(find.text('Rechner'));
      await s.calculator.toggle(DemoApi.players.first);
      s.calculator.addEmpty();
      await t.pumpAndSettle();
      final page = find.byType(ListView).last;
      await t.drag(page, const Offset(0, -2000));
      await t.pumpAndSettle();
      await t.drag(page, const Offset(0, 4000));
      await t.pumpAndSettle();
      await t.ensureVisible(find.byKey(const Key('factor')));
      await t.tap(find.byKey(const Key('factor')));
      await t.pumpAndSettle();
      expect(find.text('Änderungskonstante'), findsOneWidget);
      await t.drag(find.byType(ListView).last, const Offset(0, -2000));
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
      await t.tap(find.byType(BackButton));
      await t.pumpAndSettle();
      await t.tap(find.text('Meine Punkte').last);
      await t.pumpAndSettle();
      await t.tap(find.text('Verein'));
      await t.pumpAndSettle();
      await t.tap(find.widgetWithText(FilledButton, 'Verlauf'));
      await t.pumpAndSettle();
      if (size.height < 500) {
        // Quer: Diagramm im Vollbild, danach hochkant weiter.
        expect(find.byType(TabBar), findsNothing);
        expect(
          t.getSize(find.byType(TtrChart)).width,
          greaterThanOrEqualTo(780),
        );
        expect(t.takeException(), isNull);
        t.view.physicalSize = Size(size.height, size.width);
        await t.pumpAndSettle();
      }
      // Alle Zustände beider Seiten einmal zeichnen.
      final list = find.byType(CustomScrollView).last;
      for (var i = 0; i < 6; i++) {
        await t.drag(list, const Offset(0, -150));
        await t.pumpAndSettle();
      }
      expect(find.text('Toni Test', skipOffstage: false), findsWidgets);
      await t.drag(list, const Offset(0, 2000));
      await t.pumpAndSettle();
      await t.ensureVisible(find.text('Begegnungen'));
      await t.tap(find.text('Begegnungen'));
      await t.pumpAndSettle();
      for (var i = 0; i < 6; i++) {
        await t.drag(list, const Offset(0, -150));
        await t.pumpAndSettle();
      }
      expect(find.textContaining('Saison', skipOffstage: false), findsWidgets);
      expect(t.takeException(), isNull);
    });
  }
}
