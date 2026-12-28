/// Demo ohne Anmeldung mit erfundenen Daten: `flutter run -t lib/main_demo.dart`
library;

import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'main.dart';
import 'src/app_state.dart';
import 'src/demo_api.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // Eigener Schlüsselraum, damit echte Daten nicht überschrieben werden.
  SharedPreferences.setPrefix('demo.');
  runApp(
    TtrApp(
      state: AppState(DemoApi(), await SharedPreferences.getInstance()),
      website: const Center(child: Text('In der Demo ohne Webseite')),
    ),
  );
}
