import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'app_state.dart';
import 'models.dart';
import 'player_page.dart';
import 'theme.dart';

String signed(int v) => v > 0
    ? '+$v'
    : v < 0
    ? '−${-v}'
    : '±0';

/// Tischblaue Fläche mit weißer Linie, wie eine Plattenhälfte.
class TableSurface extends StatelessWidget {
  const TableSurface({
    super.key,
    required this.child,
    this.onTap,
    this.padding = const EdgeInsets.all(20),
  });
  final EdgeInsets padding;
  final Widget child;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Material(
    color: Theme.of(context).brightness == Brightness.light
        ? TT.table
        : TT.tableDark,
    borderRadius: BorderRadius.circular(18),
    clipBehavior: Clip.antiAlias,
    child: InkWell(
      onTap: onTap,
      child: CustomPaint(
        painter: const _TableLine(),
        child: Padding(
          padding: padding,
          child: DefaultTextStyle.merge(
            style: const TextStyle(color: TT.line),
            child: child,
          ),
        ),
      ),
    ),
  );
}

class _TableLine extends CustomPainter {
  const _TableLine();

  @override
  void paint(Canvas canvas, Size size) => canvas.drawRRect(
    RRect.fromRectAndRadius(
      (Offset.zero & size).deflate(6),
      const Radius.circular(12),
    ),
    Paint()
      ..color = TT.line.withValues(alpha: .6)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5,
  );

  @override
  bool shouldRepaint(_TableLine old) => false;
}

/// Das App-Symbol, erzeugt von tool/logo.py.
class Logo extends StatelessWidget {
  const Logo({super.key});

  static const image = AssetImage('assets/logo.png');

  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(28),
    child: const Image(
      image: image,
      width: 120,
      height: 120,
      excludeFromSemantics: true,
    ),
  );
}

/// Der Ball: „das bist du“.
class Ball extends StatelessWidget {
  const Ball({super.key, this.size = 10});
  final double size;

  @override
  Widget build(BuildContext context) => Semantics(
    label: 'Du',
    child: Container(
      width: size,
      height: size,
      decoration: const BoxDecoration(color: TT.ball, shape: BoxShape.circle),
    ),
  );
}

/// Name, beim angemeldeten Nutzer fett und mit Ball.
class PlayerName extends StatelessWidget {
  const PlayerName(this.name, {super.key, required this.isMe, this.color});
  final String name;
  final bool isMe;
  final Color? color;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Flexible(
        child: Text(
          name,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: Theme.of(context).textTheme.bodyLarge?.copyWith(
            color: color,
            fontWeight: isMe ? FontWeight.w700 : null,
          ),
        ),
      ),
      if (isMe) const Padding(padding: EdgeInsets.only(left: 8), child: Ball()),
    ],
  );
}

/// Antippen wählt Personen aus, statt ihre Seite zu öffnen.
class PlayerPick {
  const PlayerPick({
    required this.changes,
    required this.contains,
    required this.onTap,
    this.enabled,
    this.multiple = false,
  });
  final Listenable changes;
  final bool Function(Player) contains;
  final void Function(BuildContext, Player) onTap;
  final bool Function(Player)? enabled;

  /// Mehrere wählbar, beendet wird mit [PickDone].
  final bool multiple;
}

/// Beendet die Auswahl von Gegnern, auch aus einem Verein heraus.
class PickDone extends StatelessWidget {
  const PickDone({super.key});

  @override
  Widget build(BuildContext context) => TextButton(
    onPressed: () => Navigator.popUntil(context, (r) => r.isFirst),
    child: const Text('Fertig'),
  );
}

/// Zeile einer Personenliste.
class PlayerTile extends StatelessWidget {
  const PlayerTile({
    super.key,
    required this.player,
    required this.state,
    this.position,
    this.showClub = false,
    this.pick,
  });

  final PlayerPick? pick;
  final Player player;
  final AppState state;
  final int? position;
  final bool showClub;

  @override
  Widget build(BuildContext context) => pick == null
      ? _row(context)
      : ListenableBuilder(
          listenable: pick!.changes,
          builder: (c, _) => _row(c),
        );

  Widget _row(BuildContext context) {
    final picked = pick?.contains(player) ?? false;
    final enabled = pick?.enabled?.call(player) ?? true;
    final theme = Theme.of(context).textTheme;
    final isMe = state.isMe(player);
    final inset = pageInset(context);
    final large = largeText(context);
    final points = player.points == null
        ? _LazyPoints(key: ValueKey(player.key), player: player, state: state)
        : Text('${player.points}', style: theme.titleMedium);
    final numberWidth = MediaQuery.textScalerOf(context).scale(28);
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: inset - 16),
      child: Material(
        color: isMe ? meTint(context) : Colors.transparent,
        child: InkWell(
          onTap: pick == null
              ? () => PlayerPage.open(context, state, player)
              : enabled
              ? () => pick!.onTap(context, player)
              : null,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(
              children: [
                if (pick != null) ...[
                  Icon(
                    picked ? Icons.check_circle : Icons.circle_outlined,
                    semanticLabel: picked ? 'Ausgewählt' : 'Nicht ausgewählt',
                    color: enabled
                        ? Theme.of(context).colorScheme.primary
                        : Colors.transparent,
                  ),
                  const SizedBox(width: 12),
                ],
                if (position != null) ...[
                  SizedBox(
                    width: numberWidth,
                    child: Text(
                      '$position',
                      textAlign: TextAlign.end,
                      style: theme.bodyMedium?.copyWith(fontFeatures: tabular),
                    ),
                  ),
                  const SizedBox(width: 12),
                ],
                Expanded(
                  child: Container(
                    constraints: const BoxConstraints(minHeight: 52),
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    decoration: BoxDecoration(
                      border: Border(
                        bottom: BorderSide(
                          color: Theme.of(context).colorScheme.outlineVariant,
                        ),
                      ),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              PlayerName(player.name, isMe: isMe),
                              if (showClub && player.club != null)
                                Text(player.club!, style: theme.bodyMedium),
                              if (large && player.points != null) points,
                            ],
                          ),
                        ),
                        if (!large || player.points == null) ...[
                          const SizedBox(width: 12),
                          points,
                        ],
                      ],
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
}

/// Punkte, die in der Liste fehlten und einzeln nachgeladen werden, sobald
/// die Zeile kurz zu sehen ist.
class _LazyPoints extends StatefulWidget {
  const _LazyPoints({super.key, required this.player, required this.state});
  final Player player;
  final AppState state;

  @override
  State<_LazyPoints> createState() => _LazyPointsState();
}

class _LazyPointsState extends State<_LazyPoints> {
  Timer? _wait;

  PointsLoader get _loader => widget.state.points;

  @override
  void initState() {
    super.initState();
    if (_loader[widget.player] == null) {
      _wait = Timer(
        const Duration(milliseconds: 300),
        () => _loader.request(widget.player),
      );
    }
  }

  @override
  void dispose() {
    _wait?.cancel();
    _loader.cancel(widget.player);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _loader,
    builder: (context, _) {
      final theme = Theme.of(context);
      final p = _loader[widget.player];
      if (p == null) {
        return Icon(
          Icons.chevron_right,
          size: 20,
          color: theme.colorScheme.onSurfaceVariant,
        );
      }
      final ttr = widget.state.isPremium ? p.ttr : null;
      final value = ttr ?? p.qttr;
      if (value == null) {
        return Text(
          '–',
          semanticsLabel: 'Keine Punkte',
          style: theme.textTheme.bodyMedium,
        );
      }
      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Text('$value', style: theme.textTheme.titleMedium),
          // Zwischen lauter TTR-Werten muss das dabeistehen.
          if (ttr == null && widget.state.isPremium)
            Text('Q-TTR', style: theme.textTheme.bodySmall),
        ],
      );
    },
  );
}

/// Überschrift einer Liste, rechts optional die Einheit der Zahlen.
class ListHeading extends StatelessWidget {
  const ListHeading(this.title, {super.key, this.subtitle, this.unit});
  final String title;
  final String? subtitle;
  final String? unit;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    final inset = pageInset(context);
    return Padding(
      padding: EdgeInsets.fromLTRB(inset, 12, inset, 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: theme.titleLarge),
                if (subtitle != null) Text(subtitle!, style: theme.bodyMedium),
              ],
            ),
          ),
          if (unit != null)
            Text(
              unit!,
              style: theme.bodyMedium?.copyWith(
                fontSize: 13,
                fontWeight: FontWeight.w600,
              ),
            ),
        ],
      ),
    );
  }
}

/// Auswahl in voller Breite, deren Beschriftung auch groß noch hineinpasst.
class Choice<T extends Object> extends StatelessWidget {
  const Choice({
    super.key,
    required this.options,
    required this.selected,
    required this.onChanged,
  });

  /// Siehe [option].
  final List<({T value, String label, String? spoken, bool enabled})> options;
  final T selected;
  final ValueChanged<T> onChanged;

  @override
  Widget build(BuildContext context) => MediaQuery.withClampedTextScaling(
    maxScaleFactor: 1.3,
    child: SizedBox(
      width: double.infinity,
      child: SegmentedButton<T>(
        showSelectedIcon: false,
        segments: [
          for (final o in options)
            ButtonSegment(
              value: o.value,
              enabled: o.enabled,
              label: Text(o.label, maxLines: 1, semanticsLabel: o.spoken),
            ),
        ],
        selected: {selected},
        onSelectionChanged: (s) => onChanged(s.first),
      ),
    ),
  );
}

({T value, String label, String? spoken, bool enabled}) option<T>(
  T value,
  String label, {
  String? spoken,
  bool enabled = true,
}) => (value: value, label: label, spoken: spoken, enabled: enabled);

/// Einheitlicher Platzhalter für „lädt“, „leer“ und „Fehler“.
class Hint extends StatelessWidget {
  const Hint(
    this.text, {
    super.key,
    this.busy = false,
    this.action,
    this.onAction,
  });
  final String? text;
  final bool busy;
  final String? action;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.all(32),
    child: Center(
      child: busy
          ? const CircularProgressIndicator()
          : ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 320),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    text ?? '',
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.bodyMedium
                        ?.copyWith(fontSize: 15),
                  ),
                  if (onAction != null) ...[
                    const SizedBox(height: 12),
                    OutlinedButton(
                      onPressed: onAction,
                      child: Text(action ?? 'Erneut versuchen'),
                    ),
                  ],
                ],
              ),
            ),
    ),
  );
}

/// Ruhige Mitteilung in einer Karte.
class Notice extends StatelessWidget {
  const Notice({super.key, this.title, required this.text, this.onRetry});
  final String? title;
  final String text;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (title != null) ...[
              Text(
                title!,
                style: theme.bodyLarge?.copyWith(fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 4),
            ],
            Text(text, style: theme.bodyMedium),
            if (onRetry != null) ...[
              const SizedBox(height: 12),
              OutlinedButton(
                onPressed: onRetry,
                child: const Text('Erneut versuchen'),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Die große Punktzahl auf der Platte.
class Score extends StatelessWidget {
  const Score({
    super.key,
    required this.name,
    required this.ttr,
    required this.qttr,
    required this.isMe,
    this.onHistory,
  });
  final String name;
  final int? ttr;
  final int? qttr;
  final bool isMe;
  final VoidCallback? onHistory;

  @override
  Widget build(BuildContext context) {
    final soft = TextStyle(
      color: TT.line.withValues(alpha: .85),
      fontFeatures: tabular,
    );
    final caption = ttr == null
        ? 'Q-TTR'
        : ['TTR', if (qttr != null) 'Q-TTR $qttr'].join('  ·  ');
    const number = TextStyle(
      color: TT.line,
      fontSize: 64,
      height: 1.05,
      letterSpacing: -2,
      fontFeatures: tabular,
      fontWeight: FontWeight.w800,
    );
    return TableSurface(
      onTap: onHistory,
      child: SizedBox(
        width: double.infinity,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              name,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 4),
            SizedBox(
              width: double.infinity,
              child: Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.end,
                runSpacing: 8,
                children: [
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Text(
                          '${ttr ?? qttr ?? '–'}',
                          key: const Key('points'),
                          style: number,
                        ),
                        if (isMe)
                          const Padding(
                            padding: EdgeInsets.only(left: 6, bottom: 14),
                            child: Ball(size: 12),
                          ),
                      ],
                    ),
                  ),
                  if (onHistory != null)
                    FilledButton.icon(
                      style: FilledButton.styleFrom(
                        minimumSize: const Size(64, 48),
                        backgroundColor: TT.line,
                        foregroundColor: TT.table,
                      ),
                      onPressed: onHistory,
                      icon: const Icon(Icons.show_chart),
                      label: const Text('Verlauf'),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 4),
            Text(
              caption,
              style: soft.copyWith(fontSize: 15, fontWeight: FontWeight.w500),
            ),
          ],
        ),
      ),
    );
  }
}

/// Punkte in einer flachen Zeile, damit darunter Platz fürs Diagramm bleibt.
class PointsStrip extends StatelessWidget {
  const PointsStrip({
    super.key,
    required this.ttr,
    required this.qttr,
    required this.best,
    required this.isMe,
    required this.loading,
  });
  final int? ttr;
  final int? qttr;
  final int? best;
  final bool isMe;
  final bool loading;

  @override
  Widget build(BuildContext context) {
    final soft = TextStyle(
      color: TT.line.withValues(alpha: .85),
      fontSize: 14,
      fontFeatures: tabular,
    );
    Widget figure(String label, int value) => Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Text(
          '$value',
          style: const TextStyle(
            fontSize: 17,
            fontWeight: FontWeight.w700,
            fontFeatures: tabular,
          ),
        ),
        Text(label, style: soft.copyWith(fontSize: 13)),
      ],
    );
    return MediaQuery.withClampedTextScaling(
      maxScaleFactor: 1.3,
      child: TableSurface(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
        child: SizedBox(
          width: double.infinity,
          child: Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 16,
            runSpacing: 4,
            children: [
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(
                      loading ? '…' : '${ttr ?? qttr ?? '–'}',
                      key: const Key('points'),
                      semanticsLabel: loading ? 'Punkte werden geladen' : null,
                      style: const TextStyle(
                        fontSize: 44,
                        height: 1.1,
                        letterSpacing: -1,
                        fontWeight: FontWeight.w800,
                        fontFeatures: tabular,
                      ),
                    ),
                    if (isMe)
                      // Liegt wie ein Punkt neben der Zahl.
                      const Padding(
                        padding: EdgeInsets.only(left: 4, bottom: 11),
                        child: Ball(),
                      ),
                    const SizedBox(width: 8),
                    Padding(
                      padding: const EdgeInsets.only(bottom: 7),
                      child: Text(
                        ttr == null && !loading ? 'Q-TTR' : 'TTR',
                        style: soft,
                      ),
                    ),
                  ],
                ),
              ),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (ttr != null && qttr != null) figure('Q-TTR', qttr!),
                  if (best != null) ...[
                    const SizedBox(width: 20),
                    figure('Bestwert', best!),
                  ],
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
