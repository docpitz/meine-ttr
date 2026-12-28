import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'app_state.dart';
import 'matches.dart';
import 'models.dart';
import 'theme.dart';
import 'ttr_chart.dart';
import 'widgets.dart';

/// Zeitraum der Statistik. Im Diagramm haben Begegnungen trotzdem gleichen
/// Abstand.
enum _Range {
  halfYear('6 Mon.', '6 Monate', 6),
  year('1 Jahr', '1 Jahr', 12),
  threeYears('3 Jahre', '3 Jahre', 36),
  all('Alles', 'Alles', null);

  const _Range(this.label, this.spoken, this.months);
  final String label;
  final String spoken;
  final int? months;

  /// [all] ist nach Datum sortiert, Älteste zuerst.
  List<TtrEvent> of(List<TtrEvent> all) {
    if (months == null) return all;
    final now = DateTime.now();
    final from = DateTime(now.year, now.month - months!, now.day);
    return [
      for (final e in all)
        if (e.date?.isAfter(from) ?? false) e,
    ];
  }
}

/// Punkte eines Spielers mit zwei Seiten: „Verlauf“ (Diagramm, darunter die
/// gewählte Begegnung) und „Begegnungen“ (alle, nach Saison). Gegner öffnen
/// wieder eine solche Seite.
class PlayerPage extends StatefulWidget {
  const PlayerPage({
    super.key,
    required this.state,
    required this.player,
    this.depth = 1,
  });
  final AppState state;
  final Player player;

  /// Wie viele Spielerseiten übereinander liegen.
  final int depth;

  static Future<void> open(
    BuildContext context,
    AppState state,
    Player player, {
    int depth = 1,
  }) => Navigator.push(
    context,
    MaterialPageRoute<void>(
      builder: (_) => PlayerPage(state: state, player: player, depth: depth),
    ),
  );

  @override
  State<PlayerPage> createState() => _PlayerPageState();
}

class _PlayerPageState extends State<PlayerPage>
    with SingleTickerProviderStateMixin {
  final _scroll = ScrollController();
  final _stripKey = GlobalKey();
  late final _tabs = TabController(length: 2, vsync: this)
    ..addListener(_tabChanged);
  late final _store = state.matchesOf(player);
  int _tab = 0;

  Points? _points;
  TtrHistory? _history;
  String? _pointsError;
  String? _historyError;
  bool _loadingHistory = true;

  /// Älteste zuerst, nur Begegnungen mit Punktestand.
  List<TtrEvent> _all = const [];
  List<TtrEvent> _shown = const [];

  _Range _range = _Range.year;
  int _selected = 0;
  Timer? _settle;

  /// Über den Knopf quer gestellt, nicht durch Drehen.
  bool _forced = false;

  final _resultKey = GlobalKey();

  /// Beim Wischen wird die Ergebniskarte nicht niedriger, sonst rutscht das
  /// Diagramm unter dem Finger weg.
  double _resultHeight = 0;
  final _openSeasons = <int?>{};

  AppState get state => widget.state;
  Player get player => widget.player;
  late final bool _own = state.isMe(player);

  /// Verläufe anderer zeigt auch die Webseite nur Premium-Mitgliedern.
  bool get _locked => !_own && !state.isPremium;

  @override
  void initState() {
    super.initState();
    if (_own) {
      final p = state.profile!;
      _points = (ttr: p.ttr, qttr: p.qttr, club: p.clubName);
    } else {
      _loadPoints();
    }
    if (!_locked) _loadHistory();
  }

  @override
  void dispose() {
    _settle?.cancel();
    if (_forced) SystemChrome.setPreferredOrientations([]);
    _tabs.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _tabChanged() {
    if (_tabs.index == _tab) return;
    setState(() => _tab = _tabs.index);
    // Die neue Seite beginnt oben, die Reiter bleiben dabei, wo sie sind.
    final strip = _stripKey.currentContext?.size?.height;
    if (_scroll.hasClients && strip != null && _scroll.offset > strip) {
      _scroll.jumpTo(strip);
    }
  }

  Future<void> _loadPoints() async {
    try {
      final p = await state.pointsOf(player);
      if (mounted) setState(() => _points = p);
    } catch (e, s) {
      if (mounted) setState(() => _pointsError = AppState.describe(e, s));
    }
  }

  Future<void> _loadHistory() async {
    TtrHistory? history;
    String? error;
    try {
      history = await state.historyOf(player);
      if (history != null) await _store.prefill(history.events);
    } catch (e, s) {
      error = AppState.describe(e, s);
    }
    if (!mounted) return;
    setState(() {
      _loadingHistory = false;
      _history = history;
      _historyError = error;
      _all = [
        for (final e in (history?.events ?? const <TtrEvent>[]).reversed)
          if (e.ttrAfter != null) e,
      ];
      // Ein Jahr; nach längerer Pause so viel, dass etwas zu sehen ist.
      _show(
        [
          _Range.year,
          _Range.threeYears,
        ].firstWhere((r) => r.of(_all).length > 1, orElse: () => _Range.all),
      );
      if (history != null && history.events.isNotEmpty) {
        _openSeasons.add(history.events.first.season);
      }
    });
  }

  void _show(_Range range) {
    final before = _shown.isEmpty ? null : _shown[_selected];
    _range = range;
    _shown = range.of(_all);
    // Ohne Diagramm gibt es kein Vollbild.
    if (_forced && _shown.length < 2) _force(false);
    final i = before == null ? -1 : _shown.indexOf(before);
    _selected = i < 0 ? _shown.length - 1 : i;
    _loadSelected();
  }

  void _force(bool on) {
    setState(() => _forced = on);
    SystemChrome.setPreferredOrientations(
      on
          ? [DeviceOrientation.landscapeLeft, DeviceOrientation.landscapeRight]
          : [],
    );
  }

  void _drag(bool active) => setState(
    () => _resultHeight = active
        ? _resultKey.currentContext?.size?.height ?? 0
        : 0,
  );

  void _select(int i) {
    setState(() => _selected = i);
    _loadSelected();
  }

  /// Fragt erst ab, wenn der Finger kurz ruht: Beim Wischen kämen sonst
  /// Hunderte Abfragen zusammen, und die Webseite begrenzt sie. Einmal
  /// begonnen, läuft der Abruf auch beim Weiterwischen zu Ende.
  void _loadSelected() {
    _settle?.cancel();
    if (_shown.isEmpty || !state.isPremium) return;
    final e = _shown[_selected];
    if (_store[e] != null) return;
    _settle = Timer(const Duration(milliseconds: 200), () => _store.load(e));
  }

  void _retryPoints() {
    setState(() => _pointsError = null);
    _loadPoints();
  }

  void _retryHistory() {
    setState(() {
      _loadingHistory = true;
      _historyError = null;
    });
    _loadHistory();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final inset = pageInset(context);
    final events = _history?.events ?? const <TtrEvent>[];
    // Ohne TTR-Werte gibt es kein Diagramm, also auch keine zwei Seiten.
    final tabs = state.isPremium && _all.isNotEmpty;
    final club = _points?.club ?? player.club;
    final size = MediaQuery.sizeOf(context);
    // Handy quer gehalten: nur noch das Diagramm.
    if (tabs &&
        _tab == 0 &&
        _shown.length > 1 &&
        size.width > size.height &&
        size.height < 500) {
      return _fullscreen(context);
    }
    Widget box(Widget child) => SliverPadding(
      padding: EdgeInsets.fromLTRB(inset, 12, inset, 0),
      sliver: SliverToBoxAdapter(child: child),
    );

    return Scaffold(
      appBar: AppBar(
        titleSpacing: 0,
        toolbarHeight: 60,
        title: MediaQuery.withClampedTextScaling(
          maxScaleFactor: 1.3,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                player.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.titleLarge,
              ),
              if (club != null)
                Text(
                  club,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodyMedium,
                ),
            ],
          ),
        ),
        actions: [
          ListenableBuilder(
            listenable: state.calculator,
            builder: (context, _) {
              if (state.calculator.isOwn(player)) return const SizedBox();
              final added = state.calculator.contains(player);
              return IconButton(
                tooltip: added ? 'Aus dem Rechner nehmen' : 'In den Rechner',
                isSelected: added,
                icon: const Icon(Icons.calculate_outlined),
                selectedIcon: const Icon(Icons.calculate),
                // Ohne Punkte: aus Begegnungen kommen die von damals mit.
                onPressed: () => state.calculator.toggle(
                  Player(
                    id: player.id,
                    name: player.name,
                    club: _points?.club ?? player.club,
                  ),
                ),
              );
            },
          ),
          if (widget.depth > 1)
            IconButton(
              tooltip: 'Zum Anfang',
              icon: const Icon(Icons.home_outlined),
              onPressed: () => Navigator.popUntil(context, (r) => r.isFirst),
            ),
        ],
      ),
      body: SafeArea(
        bottom: false,
        child: CustomScrollView(
          controller: _scroll,
          slivers: [
            SliverToBoxAdapter(
              child: Padding(
                key: _stripKey,
                padding: EdgeInsets.fromLTRB(inset, 4, inset, 4),
                child: PointsStrip(
                  ttr: state.isPremium ? _points?.ttr : null,
                  qttr: _points?.qttr,
                  best: state.isPremium ? _history?.maxTtr : null,
                  isMe: _own,
                  loading: _points == null && _pointsError == null,
                ),
              ),
            ),
            if (_pointsError != null)
              box(
                Notice(
                  title: 'Punkte nicht geladen',
                  text: _pointsError!,
                  onRetry: _retryPoints,
                ),
              ),
            if (_locked)
              box(
                const Notice(
                  title: 'Verlauf nur mit Premium',
                  text:
                      'mytischtennis.de zeigt den Verlauf anderer Spieler '
                      'nur Premium-Mitgliedern.',
                ),
              )
            else if (_loadingHistory)
              box(const SizedBox(height: 320, child: Hint(null, busy: true)))
            else if (_historyError != null)
              box(
                Notice(
                  title: 'Verlauf nicht geladen',
                  text: _historyError!,
                  onRetry: _retryHistory,
                ),
              )
            else if (events.isEmpty)
              box(
                const Notice(text: 'Für diese Person gibt es keinen Verlauf.'),
              )
            else ...[
              if (tabs)
                PinnedHeaderSliver(
                  child: ColoredBox(
                    color: theme.scaffoldBackgroundColor,
                    child: Padding(
                      padding: EdgeInsets.symmetric(horizontal: inset),
                      child: MediaQuery.withClampedTextScaling(
                        maxScaleFactor: 1.3,
                        child: TabBar(
                          controller: _tabs,
                          tabs: const [
                            Tab(text: 'Verlauf'),
                            Tab(text: 'Begegnungen'),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              if (!tabs)
                box(
                  Notice(
                    text: state.isPremium
                        ? 'Hier gibt es nur die Q-TTR. Für ein Diagramm '
                              'fehlen die TTR-Werte.'
                        : 'Das Diagramm braucht die tagesaktuelle TTR. Die '
                              'zeigt mytischtennis.de nur Premium-Mitgliedern.',
                  ),
                ),
              if (tabs && _tab == 0)
                box(_course(context))
              else
                ..._seasons(context, events),
            ],
            SliverPadding(
              padding: EdgeInsets.only(
                bottom: 24 + MediaQuery.paddingOf(context).bottom,
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ---- Verlauf ----

  Widget _course(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    final won = _shown.fold(0, (s, e) => s + e.won);
    final lost = _shown.fold(0, (s, e) => s + e.lost);
    final delta = _shown.fold(0, (s, e) => s + (e.delta ?? 0));
    final wide = MediaQuery.sizeOf(context).width >= 700;
    Widget figure(String value, String label, {Color? color, String? spoken}) =>
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                value,
                semanticsLabel: spoken,
                style: theme.titleLarge?.copyWith(
                  color: color,
                  fontFeatures: tabular,
                ),
              ),
              Text(label, style: theme.bodyMedium?.copyWith(fontSize: 13)),
            ],
          ),
        );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Choice(
          options: [
            for (final r in _Range.values) option(r, r.label, spoken: r.spoken),
          ],
          selected: _range,
          onChanged: (r) => setState(() => _show(r)),
        ),
        const SizedBox(height: 12),
        if (_shown.isEmpty)
          Card(
            child: Hint(
              'In diesem Zeitraum gab es keine Begegnungen. '
              'Die letzte war am ${formatDay(_all.last.date)}.',
              action: 'Alles anzeigen',
              onAction: () => setState(() => _show(_Range.all)),
            ),
          )
        else ...[
          Card(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 12, 12, 8),
              child: Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
                    child: Row(
                      children: [
                        figure(
                          signed(delta),
                          'TTR-Punkte',
                          color: resultColor(context, delta),
                        ),
                        figure(
                          '$won:$lost',
                          'Einzelbilanz',
                          spoken: '$won Siege, $lost Niederlagen',
                        ),
                        if (_shown.length > 1 &&
                            MediaQuery.sizeOf(context).shortestSide < 500)
                          IconButton(
                            tooltip: 'Diagramm im Vollbild',
                            icon: const Icon(Icons.fullscreen),
                            onPressed: () => _force(true),
                          ),
                      ],
                    ),
                  ),
                  if (_shown.length < 2)
                    Text(
                      'Ein Diagramm gibt es ab zwei Begegnungen.',
                      style: theme.bodyMedium,
                    )
                  else
                    SizedBox(height: wide ? 280 : 196, child: _chart()),
                ],
              ),
            ),
          ),
          const SizedBox(height: 8),
          ConstrainedBox(
            key: _resultKey,
            constraints: BoxConstraints(minHeight: _resultHeight),
            child: _result(context),
          ),
        ],
      ],
    );
  }

  Widget _step(int by) {
    final to = _selected + by;
    return IconButton(
      tooltip: by < 0 ? 'Vorherige Begegnung' : 'Nächste Begegnung',
      icon: Icon(by < 0 ? Icons.chevron_left : Icons.chevron_right),
      onPressed: to >= 0 && to < _shown.length ? () => _select(to) : null,
    );
  }

  Widget _chart() => TtrChart(
    events: _shown,
    selected: _selected,
    onSelect: _select,
    isMe: _own,
    onDrag: _drag,
  );

  /// Diagramm über den ganzen Bildschirm, die gewählte Begegnung bleibt dabei.
  Widget _fullscreen(BuildContext context) {
    final e = _shown[_selected];
    final theme = Theme.of(context).textTheme;
    final sub = [player.name, formatDay(e.date), ?e.league].join('  ·  ');
    return PopScope(
      canPop: !_forced,
      onPopInvokedWithResult: (popped, _) {
        if (!popped) _force(false);
      },
      child: Scaffold(
        body: SafeArea(
          // Seitlich Abstand zur Zurück-Geste.
          minimum: const EdgeInsets.symmetric(horizontal: 32, vertical: 4),
          child: MediaQuery.withClampedTextScaling(
            maxScaleFactor: 1.2,
            child: Column(
              children: [
                Row(
                  children: [
                    if (_forced)
                      IconButton(
                        tooltip: 'Vollbild schließen',
                        icon: const Icon(Icons.close),
                        onPressed: () => _force(false),
                      )
                    else
                      const BackButton(),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            e.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.bodyLarge,
                          ),
                          Text(
                            sub,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.bodyMedium?.copyWith(
                              fontFeatures: tabular,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 12),
                    Text(
                      'TTR ${e.ttrAfter}',
                      key: const Key('selected'),
                      style: theme.titleLarge?.copyWith(fontFeatures: tabular),
                    ),
                    const SizedBox(width: 10),
                    if (e.delta != null) DeltaText(e.delta!),
                    PopupMenuButton<_Range>(
                      tooltip: 'Zeitraum wählen',
                      initialValue: _range,
                      onSelected: (r) => setState(() => _show(r)),
                      itemBuilder: (_) => [
                        for (final r in _Range.values)
                          PopupMenuItem(value: r, child: Text(r.spoken)),
                      ],
                      child: SizedBox(
                        height: 48,
                        child: Row(
                          children: [
                            const SizedBox(width: 16),
                            Text(_range.label, style: theme.labelLarge),
                            const Icon(Icons.arrow_drop_down),
                          ],
                        ),
                      ),
                    ),
                    _step(-1),
                    _step(1),
                  ],
                ),
                Expanded(child: _chart()),
                const SizedBox(height: 4),
                SizedBox(
                  height: 48,
                  child: ListenableBuilder(
                    listenable: _store,
                    builder: (_, _) => MatchStripe(
                      event: e,
                      store: _store,
                      depth: widget.depth,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// Die im Diagramm gewählte Begegnung mit ihren Einzeln.
  Widget _result(BuildContext context) {
    final e = _shown[_selected];
    final theme = Theme.of(context).textTheme;
    return Card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 4, 4, 0),
            child: Row(
              children: [
                _step(-1),
                Expanded(
                  child: Wrap(
                    alignment: WrapAlignment.center,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: 10,
                    children: [
                      Text(
                        'TTR ${e.ttrAfter}',
                        key: const Key('selected'),
                        style: theme.titleMedium,
                      ),
                      if (e.delta != null) DeltaText(e.delta!),
                    ],
                  ),
                ),
                _step(1),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 10),
            child: EventText(e),
          ),
          const Divider(),
          ListenableBuilder(
            listenable: _store,
            builder: (_, _) =>
                MatchRows(event: e, store: _store, depth: widget.depth),
          ),
        ],
      ),
    );
  }

  // ---- Begegnungen ----

  List<Widget> _seasons(BuildContext context, List<TtrEvent> events) {
    final inset = pageInset(context);
    final groups = <int?, List<TtrEvent>>{};
    for (final e in events) {
      (groups[e.season] ??= []).add(e);
    }
    return [
      for (final MapEntry(key: season, value: list) in groups.entries)
        SliverMainAxisGroup(
          slivers: [
            PinnedHeaderSliver(
              child: _SeasonHeading(
                season,
                list,
                open: _openSeasons.contains(season),
                onTap: () => setState(() {
                  if (!_openSeasons.remove(season)) _openSeasons.add(season);
                }),
              ),
            ),
            if (_openSeasons.contains(season))
              SliverPadding(
                padding: EdgeInsets.symmetric(horizontal: inset),
                sliver: SliverList.builder(
                  itemCount: list.length,
                  itemBuilder: (_, i) => Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: ListenableBuilder(
                      listenable: _store,
                      builder: (_, _) => EventCard(
                        key: ObjectKey(list[i]),
                        event: list[i],
                        store: _store,
                        depth: widget.depth,
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
    ];
  }
}

class _SeasonHeading extends StatelessWidget {
  const _SeasonHeading(
    this.season,
    this.events, {
    required this.open,
    required this.onTap,
  });
  final bool open;
  final VoidCallback onTap;
  final int? season;
  final List<TtrEvent> events;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final inset = pageInset(context);
    final won = events.fold(0, (s, e) => s + e.won);
    final lost = events.fold(0, (s, e) => s + e.lost);
    final delta = events.fold(0, (s, e) => s + (e.delta ?? 0));
    final next = season == null ? '' : '${(season! + 1) % 100}'.padLeft(2, '0');
    return Material(
      color: theme.scaffoldBackgroundColor,
      child: Semantics(
        button: true,
        expanded: open,
        child: InkWell(
          onTap: onTap,
          child: Container(
            constraints: const BoxConstraints(minHeight: 48),
            padding: EdgeInsets.fromLTRB(inset, 8, inset + 12, 8),
            child: MediaQuery.withClampedTextScaling(
              maxScaleFactor: 1.3,
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      season == null ? 'Ohne Datum' : 'Saison $season/$next',
                      style: theme.textTheme.titleMedium,
                    ),
                  ),
                  Text(
                    '$won:$lost',
                    semanticsLabel: '$won Siege, $lost Niederlagen',
                    style: theme.textTheme.bodyMedium?.copyWith(
                      fontFeatures: tabular,
                    ),
                  ),
                  const SizedBox(width: 12),
                  if (events.any((e) => e.delta != null)) DeltaText(delta),
                  const SizedBox(width: 4),
                  AnimatedRotation(
                    turns: open ? .5 : 0,
                    duration: const Duration(milliseconds: 200),
                    child: Icon(
                      Icons.expand_more,
                      size: 20,
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
