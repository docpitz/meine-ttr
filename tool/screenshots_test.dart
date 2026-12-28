// ignore_for_file: invalid_use_of_visible_for_testing_member
// Rendert alle Ansichten mit Demodaten nach build/screens/:
//   flutter test tool/screenshots_test.dart
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mytischtennis/main.dart';
import 'package:mytischtennis/src/app_state.dart';
import 'package:mytischtennis/src/demo_api.dart';
import 'package:mytischtennis/src/ttr_chart.dart';
import 'package:mytischtennis/src/widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<void> _fonts() async {
  final flutter = File(Platform.resolvedExecutable).path
      .split('/bin/cache')
      .first;
  final dir = '$flutter/bin/cache/artifacts/material_fonts';
  Future<void> load(String family, List<String> files) async {
    final loader = FontLoader(family);
    for (final f in files) {
      loader.addFont(File('$dir/$f').readAsBytes().then(ByteData.sublistView));
    }
    await loader.load();
  }

  final roboto = [
    for (final w in ['Regular', 'Medium', 'Bold', 'Black']) 'Roboto-$w.ttf',
  ];
  // iOS nutzt die Systemschrift, hier steht Roboto dafür ein.
  for (final f in [
    'Roboto',
    'CupertinoSystemText',
    'CupertinoSystemDisplay',
    '.SF UI Text',
    '.SF UI Display',
  ]) {
    await load(f, roboto);
  }
  await load('MaterialIcons', ['MaterialIcons-Regular.otf']);
}

void main() {
  setUpAll(_fonts);
  for (final brightness in Brightness.values) {
    testWidgets('Screenshots ${brightness.name}', (t) async {
      t.view.physicalSize = const Size(402 * 2, 874 * 2);
      t.view.devicePixelRatio = 2;
      t.view.padding = const FakeViewPadding(top: 118, bottom: 68);
      t.platformDispatcher.platformBrightnessTestValue = brightness;
      addTearDown(t.view.reset);
      addTearDown(t.platformDispatcher.clearPlatformBrightnessTestValue);
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final boundary = GlobalKey();

      Future<void> start(DemoApi api) async {
        await prefs.clear();
        await t.pumpWidget(
          RepaintBoundary(
            key: boundary,
            child: TtrApp(
              key: UniqueKey(),
              state: AppState(api, prefs),
              website: const SizedBox(),
            ),
          ),
        );
        await t.pumpAndSettle();
      }

      Future<void> shot(String name) async {
        final o =
            boundary.currentContext!.findRenderObject()!
                as RenderRepaintBoundary;
        await t.runAsync(() async {
          final image = await o.toImage(pixelRatio: 2);
          final png = await image.toByteData(format: ui.ImageByteFormat.png);
          File('build/screens/${brightness.name}_$name.png')
            ..createSync(recursive: true)
            ..writeAsBytesSync(png!.buffer.asUint8List());
        });
      }

      await start(DemoApi(loggedIn: false));
      await t.runAsync(
        () => precacheImage(Logo.image, t.element(find.byType(Logo))),
      );
      await t.pumpAndSettle();
      await shot('1_welcome');
      await start(DemoApi());
      await shot('2_team');
      await t.tap(find.text('Verein'));
      await t.pumpAndSettle();
      await shot('3_club');
      await t.tap(find.text('Suche'));
      await t.pumpAndSettle();
      await shot('4_search_empty');
      await t.enterText(find.byType(TextField), 'muster');
      await t.testTextInput.receiveAction(TextInputAction.search);
      await t.pumpAndSettle();
      await shot('5_search');
      await t.tap(find.text('Toni Test'));
      await t.pumpAndSettle();
      await t.pump(const Duration(milliseconds: 400));
      await t.pumpAndSettle();
      await shot('6_player');
      await t.tap(find.text('Begegnungen'));
      await t.pumpAndSettle();
      // Die erste ist vom Diagramm her schon offen.
      await t.tap(find.text('TTC Musterstadt : SV Vorlage III').at(1));
      await t.pumpAndSettle();
      await shot('7_player_matches');
      await start(DemoApi());
      await t.tap(find.text('Verlauf'));
      await t.pumpAndSettle();
      await shot('8a_me');
      final chart = t.getRect(find.byType(TtrChart));
      await t.tapAt(chart.center);
      await t.pumpAndSettle();
      await shot('8b_me_scrubbed');
      t.view.physicalSize = const Size(874 * 2, 402 * 2);
      t.view.padding = const FakeViewPadding(left: 118, right: 118, bottom: 42);
      await t.pumpAndSettle();
      await shot('L_landscape');
      t.view.physicalSize = const Size(402 * 2, 874 * 2);
      t.view.padding = const FakeViewPadding(top: 118, bottom: 68);
      await t.pumpAndSettle();
      await t.tap(find.text('Alles'));
      await t.pumpAndSettle();
      await shot('8c_me_all');
      await t.tap(find.text('Begegnungen'));
      await t.pumpAndSettle();
      await t.drag(find.byType(CustomScrollView).last, const Offset(0, -500));
      await t.pumpAndSettle();
      await shot('8d_me_matches');
      await start(DemoApi());
      await t.tap(find.text('Rechner'));
      await t.pumpAndSettle();
      await shot('A1_calculator_empty');
      await t.tap(find.text('Gegner suchen'));
      await t.pumpAndSettle();
      await t.enterText(find.byType(TextField), 'muster');
      await t.testTextInput.receiveAction(TextInputAction.search);
      await t.pumpAndSettle();
      await t.tap(find.text('Toni Test'));
      await t.tap(find.text('Robin Probe'));
      await t.pumpAndSettle();
      await shot('A2_calculator_pick');
      await t.tap(find.text('Fertig'));
      await t.pumpAndSettle();
      await t.tap(find.text('Sieg').first);
      await t.pumpAndSettle();
      await shot('A3_calculator');
      await t.tap(find.text('Konstante'));
      await t.pumpAndSettle();
      await shot('A4_calculator_factor');
      await start(DemoApi(premium: false));
      await t.tap(find.text('Toni Test'));
      await t.pumpAndSettle();
      await shot('9_no_premium');
    });
  }
}
