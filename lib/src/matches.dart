import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import 'app_state.dart';
import 'models.dart';
import 'player_page.dart';
import 'theme.dart';
import 'widgets.dart';

final _day = DateFormat('dd.MM.yyyy');

String formatDay(DateTime? d) => d == null ? 'Ohne Datum' : _day.format(d);

/// Lädt Einzel je Begegnung und merkt sie sich, bis die App beendet
/// wird. Angefangene Abrufe laufen immer zu Ende.
class MatchStore extends ChangeNotifier {
  MatchStore(this.state, this.player, {required this.own});
  final AppState state;
  final Player player;
  final bool own;

  final _lists = <TtrEvent, List<SingleMatch>>{};
  final _errors = <TtrEvent, String>{};
  final _loading = <TtrEvent>{};

  /// Von Hand auf- oder zugeklappt; übersteht das Wegscrollen.
  final toggled = <TtrEvent, bool>{};

  List<SingleMatch>? operator [](TtrEvent e) => _lists[e];
  String? error(TtrEvent e) => _errors[e];
  bool loading(TtrEvent e) => _loading.contains(e);

  /// Übernimmt mitgelieferte Einzel, ganz ohne Abfrage.
  Future<void> prefill(List<TtrEvent> events) async {
    for (final e in events) {
      if (e.hasMatches && !_lists.containsKey(e)) {
        _lists[e] = await state.api.matches(e, player, own: own);
      }
    }
  }

  Future<void> load(TtrEvent e) async {
    if (_lists.containsKey(e) || !_loading.add(e)) return;
    _errors.remove(e);
    notifyListeners();
    try {
      _lists[e] = await state.api.matches(e, player, own: own);
    } catch (error, s) {
      _errors[e] = AppState.describe(error, s);
    }
    _loading.remove(e);
    notifyListeners();
  }
}

/// Die Einzel einer Begegnung samt Lade- und Fehlerzustand.
class MatchRows extends StatelessWidget {
  const MatchRows({
    super.key,
    required this.event,
    required this.store,
    required this.depth,
  });
  final TtrEvent event;
  final MatchStore store;
  final int depth;

  @override
  Widget build(BuildContext context) {
    final matches = store[event];
    final error = store.error(event);
    if (matches == null && error == null) {
      // So hoch wie das Ergebnis, damit beim Wischen nichts springt.
      return SizedBox(
        height: 57.0 * (event.won + event.lost).clamp(1, 8),
        // Der Kreis erscheint erst, wenn wirklich geladen wird.
        child: store.loading(event)
            ? const Center(
                child: SizedBox.square(
                  dimension: 24,
                  child: CircularProgressIndicator(strokeWidth: 2.5),
                ),
              )
            : null,
      );
    }
    if (error != null) return Hint(error, onAction: () => store.load(event));
    if (matches!.isEmpty) return const Hint('Keine Einzel vorhanden.');
    return Column(
      children: [
        for (final (i, m) in matches.indexed) ...[
          if (i > 0) const Divider(indent: 16),
          _MatchTile(match: m, state: store.state, depth: depth),
        ],
      ],
    );
  }
}

/// Die Einzel nebeneinander, für das Diagramm im Querformat.
class MatchStripe extends StatelessWidget {
  const MatchStripe({
    super.key,
    required this.event,
    required this.store,
    required this.depth,
  });
  final TtrEvent event;
  final MatchStore store;
  final int depth;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final matches = store[event];
    final error = store.error(event);
    if (error != null) {
      return Row(
        children: [
          Expanded(
            child: Text(
              error,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodyMedium,
            ),
          ),
          TextButton(
            onPressed: () => store.load(event),
            child: const Text('Erneut versuchen'),
          ),
        ],
      );
    }
    if (matches == null) {
      if (!store.loading(event)) return const SizedBox.shrink();
      return const Center(
        child: SizedBox.square(
          dimension: 20,
          child: CircularProgressIndicator(strokeWidth: 2.5),
        ),
      );
    }
    if (matches.isEmpty) {
      return Align(
        alignment: Alignment.centerLeft,
        child: Text(
          'Keine Einzel vorhanden.',
          style: theme.textTheme.bodyMedium,
        ),
      );
    }
    return ListView.separated(
      key: ObjectKey(event),
      scrollDirection: Axis.horizontal,
      itemCount: matches.length,
      separatorBuilder: (_, _) => const SizedBox(width: 8),
      itemBuilder: (context, i) {
        final m = matches[i];
        final opponent = m.opponent;
        final isMe = opponent != null && store.state.isMe(opponent);
        return Material(
          color: isMe ? meTint(context) : theme.colorScheme.surfaceContainerLow,
          borderRadius: BorderRadius.circular(12),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: opponent == null
                ? null
                : () => PlayerPage.open(
                    context,
                    store.state,
                    opponent,
                    depth: depth + 1,
                  ),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14),
              child: Row(
                children: [
                  Text(
                    m.opponentName,
                    style: theme.textTheme.bodyLarge?.copyWith(
                      color: opponent == null
                          ? theme.colorScheme.onSurfaceVariant
                          : theme.colorScheme.primary,
                    ),
                  ),
                  if (m.opponentTtr != null) ...[
                    const SizedBox(width: 8),
                    Text(
                      '${m.opponentTtr}',
                      style: theme.textTheme.bodyMedium?.copyWith(
                        fontFeatures: tabular,
                      ),
                    ),
                  ],
                  const SizedBox(width: 12),
                  Text(
                    '${m.ownSets}:${m.otherSets}',
                    style: theme.textTheme.titleMedium?.copyWith(
                      color: resultColor(context, m.ownSets - m.otherSets),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

/// Ein Einzel. Antippen öffnet die Seite des Gegners.
class _MatchTile extends StatelessWidget {
  const _MatchTile({
    required this.match,
    required this.state,
    required this.depth,
  });
  final SingleMatch match;
  final AppState state;
  final int depth;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final opponent = match.opponent;
    final isMe = opponent != null && state.isMe(opponent);
    return Material(
      color: isMe ? meTint(context) : Colors.transparent,
      child: InkWell(
        onTap: opponent == null
            ? null
            : () => PlayerPage.open(context, state, opponent, depth: depth + 1),
        child: Container(
          constraints: const BoxConstraints(minHeight: 56),
          padding: const EdgeInsets.fromLTRB(16, 8, 12, 8),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    PlayerName(
                      match.opponentName,
                      isMe: isMe,
                      color: opponent == null
                          ? colors.onSurfaceVariant
                          : colors.primary,
                    ),
                    Text(
                      [
                        if (match.opponentTtr != null)
                          'TTR ${match.opponentTtr}',
                        if (match.sets.isNotEmpty) match.sets.join('  '),
                      ].join('  ·  '),
                      style: theme.textTheme.bodyMedium?.copyWith(
                        fontFeatures: tabular,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              Text(
                '${match.ownSets}:${match.otherSets}',
                style: theme.textTheme.titleMedium?.copyWith(
                  color: resultColor(context, match.ownSets - match.otherSets),
                ),
              ),
              const SizedBox(width: 4),
              // Platz bleibt frei, damit die Ergebnisse untereinander stehen.
              SizedBox(
                width: 20,
                child: opponent == null
                    ? null
                    : Icon(
                        Icons.chevron_right,
                        size: 20,
                        color: colors.onSurfaceVariant,
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Eine Begegnung als Karte. Liegen die Einzel schon vor oder laden gerade,
/// auch vom Diagramm aus, ist sie offen; sonst werden sie erst beim
/// Aufklappen abgefragt.
class EventCard extends StatefulWidget {
  const EventCard({
    super.key,
    required this.event,
    required this.store,
    required this.depth,
  });
  final TtrEvent event;
  final MatchStore store;
  final int depth;

  @override
  State<EventCard> createState() => _EventCardState();
}

class _EventCardState extends State<EventCard> {
  bool get _open {
    final e = widget.event;
    final store = widget.store;
    return store.toggled[e] ??
        (e.hasMatches ||
            store[e] != null ||
            store.loading(e) ||
            store.error(e) != null);
  }

  void _toggle() {
    final open = !_open;
    setState(() => widget.store.toggled[widget.event] = open);
    if (open) widget.store.load(widget.event);
  }

  @override
  Widget build(BuildContext context) {
    final e = widget.event;
    final theme = Theme.of(context);
    return Card(
      child: Column(
        children: [
          Semantics(
            button: true,
            expanded: _open,
            child: InkWell(
              onTap: _toggle,
              child: Container(
                constraints: const BoxConstraints(minHeight: 60),
                padding: const EdgeInsets.fromLTRB(16, 10, 12, 10),
                child: Row(
                  children: [
                    Expanded(child: EventText(e)),
                    const SizedBox(width: 12),
                    if (e.delta != null) DeltaText(e.delta!),
                    const SizedBox(width: 4),
                    AnimatedRotation(
                      turns: _open ? .5 : 0,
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
          if (_open) ...[
            const Divider(),
            MatchRows(event: e, store: widget.store, depth: widget.depth),
          ],
        ],
      ),
    );
  }
}

class DeltaText extends StatelessWidget {
  const DeltaText(this.delta, {super.key});
  final int delta;

  @override
  Widget build(BuildContext context) => Text(
    signed(delta),
    style: Theme.of(context).textTheme.titleMedium
        ?.copyWith(color: resultColor(context, delta)),
  );
}

/// Wer gegen wen, darunter Datum und Liga.
class EventText extends StatelessWidget {
  const EventText(this.event, {super.key});
  final TtrEvent event;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    final sub = [formatDay(event.date), ?event.league].join('  ·  ');
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          event.title,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: theme.bodyLarge,
        ),
        Text(sub, style: theme.bodyMedium?.copyWith(fontFeatures: tabular)),
      ],
    );
  }
}
