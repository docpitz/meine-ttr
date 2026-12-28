import 'dart:math';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'matches.dart';
import 'models.dart';
import 'theme.dart';
import 'widgets.dart';

/// TTR nach jeder Begegnung. Alle Begegnungen haben denselben Abstand, damit
/// Sommerpausen und längere Auszeiten keine Lücken reißen; die Achse zeigt
/// nur, wo eine Saison beginnt. Wischen oder Tippen wählt eine Begegnung.
class TtrChart extends StatelessWidget {
  const TtrChart({
    super.key,
    required this.events,
    required this.selected,
    required this.onSelect,
    required this.isMe,
    this.onDrag,
  });

  /// Älteste zuerst, alle mit [TtrEvent.ttrAfter].
  final List<TtrEvent> events;
  final int selected;
  final ValueChanged<int> onSelect;
  final bool isMe;

  /// Meldet Beginn und Ende des Wischens.
  final ValueChanged<bool>? onDrag;

  // Abstand zur Zurück-Geste von Android am Bildschirmrand.
  static const _right = 16.0;

  void _select(int i) {
    final next = i.clamp(0, events.length - 1);
    if (next == selected) return;
    // Bei dicht liegenden Punkten würde das Gerät nur noch brummen.
    if (events.length <= 50) HapticFeedback.selectionClick();
    onSelect(next);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final scaler = MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.3);
    final left = scaler.scale(40);
    String describe(int i) => [
      formatDay(events[i].date),
      'TTR ${events[i].ttrAfter}',
      if (events[i].delta != null) signed(events[i].delta!),
      events[i].title,
    ].join(', ');
    return Semantics(
      slider: true,
      label: 'TTR-Verlauf',
      value: describe(selected),
      increasedValue: selected < events.length - 1
          ? describe(selected + 1)
          : null,
      decreasedValue: selected > 0 ? describe(selected - 1) : null,
      onIncrease: selected < events.length - 1
          ? () => _select(selected + 1)
          : null,
      onDecrease: selected > 0 ? () => _select(selected - 1) : null,
      child: LayoutBuilder(
        builder: (context, box) {
          void pick(Offset p) => _select(
            ((p.dx - left) /
                    (box.maxWidth - left - _right) *
                    (events.length - 1))
                .round(),
          );
          return GestureDetector(
            behavior: HitTestBehavior.opaque,
            excludeFromSemantics: true,
            onTapUp: (d) => pick(d.localPosition),
            onHorizontalDragStart: (d) {
              onDrag?.call(true);
              pick(d.localPosition);
            },
            onHorizontalDragEnd: (_) => onDrag?.call(false),
            onHorizontalDragCancel: () => onDrag?.call(false),
            onHorizontalDragUpdate: (d) => pick(d.localPosition),
            child: CustomPaint(
              size: Size.infinite,
              painter: _ChartPainter(
                events: events,
                selected: selected,
                left: left,
                right: _right,
                scaler: scaler,
                label: theme.textTheme.bodySmall!.copyWith(
                  fontFeatures: tabular,
                ),
                line: colors.primary,
                grid: colors.outlineVariant,
                cursor: colors.onSurfaceVariant,
                ink: colors.onSurface,
                surface: colors.surfaceContainerLow,
                marker: isMe ? TT.ball : colors.primary,
              ),
            ),
          );
        },
      ),
    );
  }
}

class _ChartPainter extends CustomPainter {
  _ChartPainter({
    required this.events,
    required this.selected,
    required this.left,
    required this.right,
    required this.scaler,
    required this.label,
    required this.line,
    required this.grid,
    required this.cursor,
    required this.ink,
    required this.surface,
    required this.marker,
  });
  final List<TtrEvent> events;
  final int selected;
  final double left;
  final double right;
  final TextScaler scaler;
  final TextStyle label;
  final Color line, grid, cursor, ink, surface, marker;

  TextPainter _text(String s, [TextStyle? style]) => TextPainter(
    text: TextSpan(text: s, style: style ?? label),
    textDirection: TextDirection.ltr,
    textScaler: scaler,
  )..layout();

  @override
  void paint(Canvas canvas, Size size) {
    final values = [for (final e in events) e.ttrAfter!];
    final low = values.reduce(min), high = values.reduce(max);
    final step = switch (high - low) {
      <= 40 => 10,
      <= 80 => 20,
      <= 200 => 50,
      <= 400 => 100,
      _ => 200,
    };
    final minY = (low / step).floor() * step;
    final maxY = max(minY + step, (high / step).ceil() * step);

    final plot = Rect.fromLTRB(
      left,
      scaler.scale(24),
      size.width - right,
      size.height - scaler.scale(22),
    );
    final gap = plot.width / max(1, events.length - 1);
    double x(num i) => plot.left + i * gap;
    double y(num v) => plot.bottom - (v - minY) / (maxY - minY) * plot.height;
    final thin = Paint()
      ..color = grid
      ..strokeWidth = 1;

    for (var v = minY; v <= maxY; v += step) {
      canvas.drawLine(Offset(plot.left, y(v)), Offset(plot.right, y(v)), thin);
      final t = _text('$v');
      t.paint(canvas, Offset(plot.left - 8 - t.width, y(v) - t.height / 2));
    }

    // Saisonwechsel, beschriftet soweit der Platz reicht.
    final starts = [
      for (var i = 0; i < events.length; i++)
        if (events[i].season != null &&
            (i == 0 || events[i].season != events[i - 1].season))
          i,
    ];
    final labels = [for (final i in starts) _text(_short(events[i].season!))];
    var free = double.negativeInfinity;
    for (final (n, i) in starts.indexed) {
      final at = i == 0 ? plot.left : x(i - .5);
      final t = labels[n];
      // Eine angeschnittene erste Saison weicht der ersten ganzen.
      final cut =
          i == 0 && starts.length > 1 && x(starts[1] - .5) < at + t.width + 8;
      if (cut || at < free || at + t.width > size.width) continue;
      if (i > 0) {
        canvas.drawLine(Offset(at, plot.top), Offset(at, plot.bottom), thin);
      }
      t.paint(canvas, Offset(at, plot.bottom + 6));
      free = at + t.width + 12;
    }

    final path = Path();
    for (final (i, v) in values.indexed) {
      i == 0 ? path.moveTo(x(i), y(v)) : path.lineTo(x(i), y(v));
    }
    canvas.drawPath(
      path,
      Paint()
        ..color = line
        ..style = PaintingStyle.stroke
        ..strokeWidth = events.length > 150 ? 1.5 : 2
        ..strokeJoin = StrokeJoin.round
        ..strokeCap = StrokeCap.round,
    );

    final at = Offset(x(selected), y(values[selected]));
    canvas.drawLine(
      Offset(at.dx, plot.top),
      Offset(at.dx, plot.bottom),
      Paint()
        ..color = cursor
        ..strokeWidth = 1,
    );
    // Der Wert steht oben, wo ihn die Hand nicht verdeckt.
    final value = _text(
      '${values[selected]}',
      label.copyWith(fontSize: 14, fontWeight: FontWeight.w700, color: ink),
    );
    value.paint(
      canvas,
      Offset(
        (at.dx - value.width / 2).clamp(plot.left, size.width - value.width),
        plot.top - value.height - 3,
      ),
    );
    canvas.drawCircle(at, 9, Paint()..color = surface);
    canvas.drawCircle(at, 7, Paint()..color = marker);
  }

  static String _short(int season) =>
      '${'${season % 100}'.padLeft(2, '0')}/'
      '${'${(season + 1) % 100}'.padLeft(2, '0')}';

  @override
  bool shouldRepaint(_ChartPainter old) =>
      old.selected != selected ||
      !identical(old.events, events) ||
      old.left != left ||
      old.line != line ||
      old.surface != surface;
}
