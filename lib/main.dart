import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:webview_flutter/webview_flutter.dart';

import 'src/app_state.dart';
import 'src/home.dart';
import 'src/mytt_api.dart';
import 'src/theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final api = WebViewMyttApi();
  final state = AppState(api, await SharedPreferences.getInstance());
  runApp(
    TtrApp(
      state: state,
      website: WebViewWidget(controller: api.controller),
      pageChanges: api.pageChanges,
      onWebsiteHome: api.openHome,
    ),
  );
}

class TtrApp extends StatelessWidget {
  const TtrApp({
    super.key,
    required this.state,
    required this.website,
    this.pageChanges = const Stream.empty(),
    this.onWebsiteHome,
  });

  final AppState state;
  final Widget website;
  final Stream<void> pageChanges;
  final Future<void> Function()? onWebsiteHome;

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'Meine TTR',
    debugShowCheckedModeBanner: false,
    locale: const Locale('de'),
    supportedLocales: const [Locale('de')],
    localizationsDelegates: GlobalMaterialLocalizations.delegates,
    theme: buildTheme(Brightness.light),
    darkTheme: buildTheme(Brightness.dark),
    home: Home(
      state: state,
      website: website,
      pageChanges: pageChanges,
      onWebsiteHome: onWebsiteHome,
    ),
  );
}
