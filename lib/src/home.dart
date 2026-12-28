import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'app_state.dart';
import 'calculator_page.dart';
import 'my_page.dart';
import 'mytt_api.dart';
import 'search_page.dart';
import 'theme.dart';
import 'widgets.dart';

class Home extends StatefulWidget {
  const Home({
    super.key,
    required this.state,
    required this.website,
    required this.pageChanges,
    this.onWebsiteHome,
  });

  final AppState state;
  final Widget website;
  final Stream<void> pageChanges;
  final Future<void> Function()? onWebsiteHome;

  @override
  State<Home> createState() => _HomeState();
}

class _HomeState extends State<Home> {
  int _tab = 0;
  bool _signingIn = false;
  final _searchKey = GlobalKey<SearchPageState>();
  Timer? _debounce;
  late final StreamSubscription<void> _pages;
  late final AppLifecycleListener _lifecycle;

  AppState get state => widget.state;

  @override
  void initState() {
    super.initState();
    _pages = widget.pageChanges.listen((_) => _onPageChange());
    WidgetsBinding.instance.addPostFrameCallback((_) => state.refresh());
    // Nach einem Verbindungsfehler beim Zurückkehren von selbst neu laden.
    _lifecycle = AppLifecycleListener(
      onResume: () {
        if (state.error != null && !_signingIn) state.refresh();
      },
    );
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _pages.cancel();
    _lifecycle.dispose();
    super.dispose();
  }

  /// Nach dem Login wechselt die Webseite die Adresse; nur dann nachsehen.
  void _onPageChange() {
    if (!_signingIn) return;
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 1500), _checkLogin);
  }

  Future<void> _checkLogin() async {
    if (!mounted || !_signingIn) return;
    await state.refresh();
    if (mounted && state.loggedIn) setState(() => _signingIn = false);
  }

  void _select(int tab) {
    setState(() => _tab = tab);
    if (tab == 2) unawaited(state.calculator.detect());
    if (tab == 1) {
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => _searchKey.currentState?.onShown(),
      );
    } else {
      FocusManager.instance.primaryFocus?.unfocus();
    }
  }

  Future<void> _startLogin() async {
    setState(() => _signingIn = true);
    try {
      await widget.onWebsiteHome?.call();
    } on MyttException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(e.message)));
      }
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: state,
    builder: (context, _) {
      final website = _signingIn && !state.loggedIn;
      return Scaffold(
        appBar: AppBar(
          leading: website
              ? IconButton(
                  tooltip: 'Schließen',
                  icon: const Icon(Icons.close),
                  onPressed: () => setState(() => _signingIn = false),
                )
              : null,
          titleSpacing: website ? null : pageInset(context),
          titleTextStyle: website
              ? null
              : Theme.of(context).textTheme.headlineMedium,
          title: Text(
            website
                ? 'Anmelden'
                : !state.loggedIn
                ? ''
                : _tab == 1
                ? 'Suche'
                : _tab == 2
                ? 'TTR-Rechner'
                : 'Meine Punkte',
          ),
          actions: [
            if (state.loading)
              const Padding(
                padding: EdgeInsets.all(14),
                child: SizedBox.square(
                  dimension: 20,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
              )
            else if (website)
              TextButton(onPressed: _checkLogin, child: const Text('Fertig')),
            if (state.loggedIn && _tab == 2)
              IconButton(
                tooltip: 'Zurücksetzen',
                icon: const Icon(Icons.restart_alt),
                onPressed: state.calculator.reset,
              ),
            if (state.loggedIn && _tab == 0)
              PopupMenuButton<void>(
                tooltip: 'Mehr',
                itemBuilder: (_) => [
                  PopupMenuItem(
                    onTap: state.refresh,
                    child: const Text('Aktualisieren'),
                  ),
                  PopupMenuItem(
                    onTap: state.logout,
                    child: const Text('Abmelden'),
                  ),
                ],
              ),
          ],
        ),
        // IndexedStack hält die Webseite und damit die Sitzung am Leben.
        body: SafeArea(
          bottom: false,
          child: IndexedStack(
            index: website
                ? 3
                : state.loggedIn
                ? _tab
                : 0,
            children: [
              state.loggedIn
                  ? MyPage(state: state)
                  : _Welcome(state: state, onLogin: _startLogin),
              state.loggedIn
                  ? SearchPage(key: _searchKey, state: state)
                  : const SizedBox(),
              state.loggedIn ? CalculatorPage(state: state) : const SizedBox(),
              widget.website,
            ],
          ),
        ),
        bottomNavigationBar: !state.loggedIn
            ? null
            : NavigationBar(
                selectedIndex: _tab,
                onDestinationSelected: _select,
                destinations: const [
                  NavigationDestination(
                    icon: Icon(Icons.person_outline),
                    selectedIcon: Icon(Icons.person),
                    label: 'Meine Punkte',
                  ),
                  NavigationDestination(
                    icon: Icon(Icons.search),
                    label: 'Suche',
                  ),
                  NavigationDestination(
                    icon: Icon(Icons.calculate_outlined),
                    selectedIcon: Icon(Icons.calculate),
                    label: 'Rechner',
                  ),
                ],
              ),
      );
    },
  );
}

class _Welcome extends StatelessWidget {
  const _Welcome({required this.state, required this.onLogin});
  final AppState state;
  final VoidCallback onLogin;

  @override
  Widget build(BuildContext context) => Center(
    child: SingleChildScrollView(
      padding: const EdgeInsets.all(32),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Logo(),
          const SizedBox(height: 20),
          Text('Meine TTR', style: Theme.of(context).textTheme.headlineMedium),
          const SizedBox(height: 12),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 320),
            child: Text(
              'Deine Punkte, deine Mannschaft, dein Verein. '
              'Dein Passwort gibst du nur auf der Webseite ein.',
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodyMedium
                  ?.copyWith(fontSize: 16),
            ),
          ),
          if (state.error != null) ...[
            const SizedBox(height: 12),
            Text(
              state.error!,
              textAlign: TextAlign.center,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ],
          const SizedBox(height: 24),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 320),
            child: FilledButton(
              style: FilledButton.styleFrom(
                minimumSize: const Size.fromHeight(52),
              ),
              onPressed: onLogin,
              child: const Text(
                'Bei mytischtennis.de anmelden',
                textAlign: TextAlign.center,
              ),
            ),
          ),
        ],
      ),
    ),
  );
}
