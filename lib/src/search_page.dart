import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'app_state.dart';
import 'calculator.dart';
import 'models.dart';
import 'theme.dart';
import 'widgets.dart';

/// Ein Suchfeld für Personen und Vereine.
class SearchPage extends StatefulWidget {
  const SearchPage({super.key, required this.state, this.pick});
  final AppState state;

  /// Siehe [PlayerTile.pick].
  final Calculator? pick;

  @override
  State<SearchPage> createState() => SearchPageState();
}

class SearchPageState extends State<SearchPage> {
  final _query = TextEditingController();
  final _focus = FocusNode();
  SearchResult? _result;
  String _searched = '';
  String? _message;
  bool _failed = false;
  bool _busy = false;
  bool _showClubs = false;

  @override
  void initState() {
    super.initState();
    if (widget.pick != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) onShown();
      });
    }
  }

  @override
  void dispose() {
    _query.dispose();
    _focus.dispose();
    super.dispose();
  }

  /// Beim Wechsel auf den Tab gleich lostippen können.
  void onShown() {
    if (_result == null) _focus.requestFocus();
  }

  void _clear() {
    setState(() {
      _query.clear();
      _searched = '';
      _result = null;
      _message = null;
    });
    _focus.requestFocus();
  }

  // Bewusst erst beim Absenden, nicht bei jedem Tastendruck.
  Future<void> _search() async {
    if (_busy) return;
    final q = _query.text.trim();
    if (q.length < 3) {
      setState(() {
        _result = null;
        _failed = false;
        _message = 'Mindestens 3 Zeichen eingeben.';
      });
      return;
    }
    _focus.unfocus();
    setState(() {
      _busy = true;
      _failed = false;
      _message = null;
    });
    SearchResult? result;
    String? message;
    var failed = false;
    try {
      result = await widget.state.search(q);
      if (result.clubs.isEmpty && result.players.isEmpty) {
        message = 'Nichts gefunden für „$q“. Prüfe die Schreibweise.';
        result = null;
      }
    } catch (e, s) {
      failed = true;
      message = AppState.describe(e, s);
    }
    if (!mounted) return;
    setState(() {
      _busy = false;
      _failed = failed;
      _searched = q;
      _result = result;
      _message = message;
      _showClubs = result != null && result.players.isEmpty;
    });
  }

  @override
  Widget build(BuildContext context) {
    final r = _result;
    final inset = pageInset(context);
    return Column(
      children: [
        Padding(
          padding: EdgeInsets.fromLTRB(inset, 4, inset, 8),
          child: ValueListenableBuilder(
            valueListenable: _query,
            builder: (context, value, _) {
              final done =
                  _searched.isNotEmpty && value.text.trim() == _searched;
              return TextField(
                controller: _query,
                focusNode: _focus,
                autocorrect: false,
                textInputAction: TextInputAction.search,
                onSubmitted: (_) => _search(),
                decoration: InputDecoration(
                  hintText: 'Name oder Verein',
                  suffixIcon: done
                      ? IconButton(
                          tooltip: 'Löschen',
                          onPressed: _clear,
                          icon: const Icon(Icons.close),
                        )
                      : IconButton(
                          tooltip: 'Suchen',
                          onPressed: _search,
                          icon: const Icon(Icons.search),
                        ),
                ),
              );
            },
          ),
        ),
        SizedBox(
          height: 2,
          child: _busy ? const LinearProgressIndicator(minHeight: 2) : null,
        ),
        if (r != null)
          Padding(
            padding: EdgeInsets.fromLTRB(inset, 6, inset, 8),
            child: Choice(
              options: [
                option(
                  false,
                  'Personen ${r.players.length}',
                  enabled: r.players.isNotEmpty,
                ),
                option(
                  true,
                  'Vereine ${r.clubs.length}',
                  enabled: r.clubs.isNotEmpty,
                ),
              ],
              selected: _showClubs,
              onChanged: (v) => setState(() => _showClubs = v),
            ),
          ),
        Expanded(
          child: r == null
              ? ListView(
                  children: [
                    if (_message != null)
                      Hint(_message, onAction: _failed ? _search : null),
                  ],
                )
              : AnimatedOpacity(
                  opacity: _busy ? .5 : 1,
                  duration: const Duration(milliseconds: 150),
                  child: ListView.builder(
                    key: ValueKey((_searched, _showClubs)),
                    padding: const EdgeInsets.only(bottom: 24),
                    itemCount: _showClubs ? r.clubs.length : r.players.length,
                    itemBuilder: (_, i) => _showClubs
                        ? _ClubTile(
                            club: r.clubs[i],
                            state: widget.state,
                            pick: widget.pick,
                          )
                        : PlayerTile(
                            player: r.players[i],
                            state: widget.state,
                            showClub: true,
                            pick: widget.pick,
                          ),
                  ),
                ),
        ),
      ],
    );
  }
}

class _ClubTile extends StatelessWidget {
  const _ClubTile({required this.club, required this.state, this.pick});
  final Calculator? pick;
  final Club club;
  final AppState state;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final inset = pageInset(context);
    return InkWell(
      onTap: () => Navigator.push(
        context,
        MaterialPageRoute<void>(
          builder: (_) => ClubPage(club: club, state: state, pick: pick),
        ),
      ),
      child: Container(
        margin: EdgeInsets.symmetric(horizontal: inset),
        constraints: const BoxConstraints(minHeight: 56),
        padding: const EdgeInsets.symmetric(vertical: 8),
        decoration: BoxDecoration(
          border: Border(
            bottom: BorderSide(color: theme.colorScheme.outlineVariant),
          ),
        ),
        child: Row(
          children: [
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(club.name, style: theme.textTheme.bodyLarge),
                  if (club.federation.isNotEmpty)
                    Text(club.federation, style: theme.textTheme.bodyMedium),
                ],
              ),
            ),
            Icon(
              Icons.chevron_right,
              size: 20,
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ],
        ),
      ),
    );
  }
}

class ClubPage extends StatefulWidget {
  const ClubPage({
    super.key,
    required this.club,
    required this.state,
    this.pick,
  });

  /// Siehe [PlayerTile.pick].
  final Calculator? pick;
  final Club club;
  final AppState state;

  @override
  State<ClubPage> createState() => _ClubPageState();
}

class _ClubPageState extends State<ClubPage> {
  late Future<List<Player>> _players = _load();

  Future<List<Player>> _load() => widget.state.playersOf(widget.club);

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Verein'),
      actions: [if (widget.pick != null) const PickDone()],
    ),
    body: SafeArea(
      bottom: false,
      child: FutureBuilder(
        future: _players,
        builder: (context, snap) {
          final done = snap.connectionState == ConnectionState.done;
          final players = done ? snap.data : null;
          return ListView.builder(
            padding: const EdgeInsets.only(bottom: 32),
            itemCount: players == null || players.isEmpty
                ? 2
                : players.length + 1,
            itemBuilder: (_, i) {
              if (i == 0) {
                return ListHeading(
                  widget.club.name,
                  subtitle: players == null
                      ? null
                      : '${players.length} Personen',
                  unit: widget.state.pointsLabel,
                );
              }
              if (!done) return const Hint(null, busy: true);
              if (snap.hasError) {
                return Hint(
                  AppState.describe(
                    snap.error!,
                    snap.stackTrace ?? StackTrace.empty,
                  ),
                  onAction: () => setState(() => _players = _load()),
                );
              }
              if (players!.isEmpty) {
                return const Hint('Keine Mitglieder gefunden.');
              }
              return PlayerTile(
                player: players[i - 1],
                state: widget.state,
                position: i,
                pick: widget.pick,
              );
            },
          );
        },
      ),
    ),
  );
}
