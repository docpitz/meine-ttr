import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'app_state.dart';
import 'calculator.dart';
import 'matches.dart';
import 'search_page.dart';
import 'theme.dart';
import 'widgets.dart';

/// Was bringt ein Spieltag? Eigene Punkte, Gegner, Sieg oder Niederlage.
class CalculatorPage extends StatelessWidget {
  const CalculatorPage({super.key, required this.state});
  final AppState state;

  @override
  Widget build(BuildContext context) {
    final calc = state.calculator;
    final inset = pageInset(context);
    return ListenableBuilder(
      listenable: calc,
      builder: (context, _) => ListView(
        padding: EdgeInsets.fromLTRB(inset, 4, inset, 24),
        children: [
          _Result(calc),
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: _PointsField(
                  key: const Key('own'),
                  label: [
                    if (calc.ownPlayer == null) 'Meine',
                    calc.ownQuarterly ? 'Q-TTR' : 'TTR',
                  ].join(' '),
                  value: calc.own,
                  onChanged: (v) => calc.own = v,
                  suffix: _ownAction(context, calc),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(child: _FactorButton(calc)),
            ],
          ),
          const SizedBox(height: 16),
          for (final d in calc.duels)
            Padding(
              key: ObjectKey(d),
              padding: const EdgeInsets.only(bottom: 8),
              child: _DuelCard(duel: d, calc: calc, premium: state.isPremium),
            ),
          if (calc.duels.isEmpty)
            const Hint('Füge deine Gegner hinzu und wähle Sieg oder Verloren.'),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              FilledButton.icon(
                style: FilledButton.styleFrom(minimumSize: const Size(64, 48)),
                onPressed: () => Navigator.push(
                  context,
                  MaterialPageRoute<void>(
                    builder: (_) => _PickPage(
                      title: 'Gegner wählen',
                      state: state,
                      pick: PlayerPick(
                        changes: calc,
                        contains: calc.contains,
                        onTap: (_, p) => calc.toggle(p),
                        enabled: (p) => !calc.isOwn(p),
                        multiple: true,
                      ),
                    ),
                  ),
                ),
                icon: const Icon(Icons.search),
                label: const Text('Gegner suchen'),
              ),
              OutlinedButton(
                onPressed: calc.addEmpty,
                child: const Text('Von Hand'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Lupe zum Suchen nach Namen; ist jemand gewählt, zurück zu mir.
extension on CalculatorPage {
  Widget _ownAction(BuildContext context, Calculator calc) {
    if (calc.ownLoading) {
      return const Padding(
        padding: EdgeInsets.all(14),
        child: SizedBox.square(
          dimension: 20,
          child: CircularProgressIndicator(strokeWidth: 2),
        ),
      );
    }
    if (calc.ownPlayer != null) {
      return IconButton(
        tooltip: 'Wieder meine Punkte',
        icon: const Icon(Icons.close),
        onPressed: () => calc.chooseOwn(null),
      );
    }
    return IconButton(
      tooltip: 'Nach Namen suchen',
      icon: const Icon(Icons.search),
      onPressed: () => Navigator.push(
        context,
        MaterialPageRoute<void>(
          builder: (_) => _PickPage(
            title: 'Punkte übernehmen',
            state: state,
            pick: PlayerPick(
              changes: calc,
              contains: calc.isOwn,
              onTap: (context, p) {
                calc.chooseOwn(p);
                Navigator.popUntil(context, (r) => r.isFirst);
              },
            ),
          ),
        ),
      ),
    );
  }
}

class _Result extends StatelessWidget {
  const _Result(this.calc);
  final Calculator calc;

  @override
  Widget build(BuildContext context) {
    final own = calc.own;
    final change = calc.change;
    return MediaQuery.withClampedTextScaling(
      maxScaleFactor: 1.3,
      child: TableSurface(
        child: SizedBox(
          width: double.infinity,
          child: Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.end,
            spacing: 16,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    ['Neue Punkte', ?calc.ownPlayer?.name].join('  ·  '),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 15),
                  ),
                  Text(
                    own == null || change == null ? '–' : '${own + change}',
                    key: const Key('result'),
                    style: const TextStyle(
                      fontSize: 52,
                      height: 1.1,
                      letterSpacing: -1,
                      fontWeight: FontWeight.w800,
                      fontFeatures: tabular,
                    ),
                  ),
                ],
              ),
              if (change != null)
                Text(
                  signed(change),
                  key: const Key('change'),
                  style: const TextStyle(
                    fontSize: 28,
                    fontWeight: FontWeight.w700,
                    fontFeatures: tabular,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _DuelCard extends StatelessWidget {
  const _DuelCard({
    required this.duel,
    required this.calc,
    required this.premium,
  });
  final Duel duel;
  final Calculator calc;
  final bool premium;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    final own = calc.own;
    final points = duel.points;
    final change = calc.changeOf(duel);
    final club = duel.player?.club;
    final field = duel.loading && points == null
        ? const SizedBox(
            height: 48,
            child: Center(
              child: SizedBox.square(
                dimension: 24,
                child: CircularProgressIndicator(strokeWidth: 2.5),
              ),
            ),
          )
        : _PointsField(
            label: premium && !duel.quarterly ? 'TTR' : 'Q-TTR',
            value: points,
            onChanged: (v) => calc.setPoints(duel, v),
          );
    final choice = Choice(
      options: [option(true, 'Sieg'), option(false, 'Verloren')],
      selected: duel.won,
      onChanged: (v) => calc.setWon(duel, v),
    );
    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 4, 4, 16),
        child: Column(
          children: [
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        duel.player?.name ?? 'Gegner',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: theme.bodyLarge,
                      ),
                      Text(
                        own != null && points != null
                            ? 'Siegchance '
                                  '${(winChance(own, points) * 100).round()} %'
                            : duel.loading
                            ? 'Punkte werden geladen'
                            : 'Punkte eintragen',
                        style: theme.bodyMedium,
                      ),
                      if (club != null)
                        Text(
                          club,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.bodyMedium,
                        ),
                    ],
                  ),
                ),
                if (change != null) DeltaText(change),
                IconButton(
                  tooltip: 'Entfernen',
                  icon: const Icon(Icons.close),
                  onPressed: () => calc.remove(duel),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Padding(
              padding: const EdgeInsets.only(right: 12),
              child: largeText(context)
                  ? Column(children: [field, const SizedBox(height: 8), choice])
                  : Row(
                      children: [
                        SizedBox(width: 88, child: field),
                        const SizedBox(width: 8),
                        Expanded(child: choice),
                      ],
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

class _PointsField extends StatefulWidget {
  const _PointsField({
    super.key,
    required this.label,
    required this.value,
    required this.onChanged,
    this.suffix,
  });
  final Widget? suffix;
  final String label;
  final int? value;
  final ValueChanged<int?> onChanged;

  @override
  State<_PointsField> createState() => _PointsFieldState();
}

class _PointsFieldState extends State<_PointsField> {
  late final _text = TextEditingController(text: '${widget.value ?? ''}');

  @override
  void didUpdateWidget(_PointsField old) {
    super.didUpdateWidget(old);
    // Nur Änderungen von außen übernehmen, nicht die eigene Eingabe.
    if (int.tryParse(_text.text) != widget.value) {
      _text.text = '${widget.value ?? ''}';
    }
  }

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => TextField(
    controller: _text,
    keyboardType: TextInputType.number,
    inputFormatters: [
      FilteringTextInputFormatter.digitsOnly,
      LengthLimitingTextInputFormatter(4),
    ],
    style: Theme.of(context).textTheme.titleMedium,
    decoration: InputDecoration(
      labelText: widget.label,
      suffixIcon: widget.suffix,
      isDense: true,
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
    ),
    onChanged: (v) => widget.onChanged(int.tryParse(v)),
    onTapOutside: (_) => FocusManager.instance.primaryFocus?.unfocus(),
  );
}

/// Sieht aus wie das Feld daneben, öffnet aber [_FactorPage].
class _FactorButton extends StatelessWidget {
  const _FactorButton(this.calc);
  final Calculator calc;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Semantics(
      button: true,
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: () {
          FocusManager.instance.primaryFocus?.unfocus();
          Navigator.push(
            context,
            MaterialPageRoute<void>(builder: (_) => _FactorPage(calc)),
          );
        },
        child: InputDecorator(
          decoration: const InputDecoration(
            labelText: 'Konstante',
            isDense: true,
            contentPadding: EdgeInsets.symmetric(horizontal: 12, vertical: 14),
          ),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  '${calc.factor}',
                  key: const Key('factor'),
                  style: theme.textTheme.titleMedium,
                ),
              ),
              if (calc.detecting)
                const SizedBox.square(
                  dimension: 20,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              else
                Icon(
                  Icons.chevron_right,
                  size: 20,
                  color: theme.colorScheme.onSurfaceVariant,
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Angaben, von denen abhängt, wie stark sich die Punkte ändern.
class _FactorPage extends StatelessWidget {
  const _FactorPage(this.calc);
  final Calculator calc;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    final inset = pageInset(context);
    return Scaffold(
      appBar: AppBar(title: const Text('Änderungskonstante')),
      body: SafeArea(
        bottom: false,
        child: ListenableBuilder(
          listenable: calc,
          builder: (context, _) => ListView(
            padding: EdgeInsets.fromLTRB(inset, 4, inset, 24),
            children: [
              Text(
                '${calc.factor}',
                key: const Key('factor'),
                style: theme.headlineMedium,
              ),
              Text(
                [
                  ?calc.ownPlayer?.name,
                  if (calc.detecting)
                    'Wird ermittelt …'
                  else if (calc.overridden)
                    'Von dir angepasst'
                  else if (calc.complete)
                    'Automatisch ermittelt'
                  else
                    'Nicht alles ließ sich ermitteln, bitte prüfen',
                ].join('  ·  '),
                style: theme.bodyMedium,
              ),
              if (calc.overridden)
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton(
                    style: TextButton.styleFrom(padding: EdgeInsets.zero),
                    onPressed: calc.useDetected,
                    child: const Text('Wieder automatisch'),
                  ),
                ),
              const SizedBox(height: 20),
              Text('Alter', style: theme.titleMedium),
              const SizedBox(height: 8),
              Choice(
                options: [for (final a in AgeGroup.values) option(a, a.label)],
                selected: calc.age,
                onChanged: (v) => calc.age = v,
              ),
              const SizedBox(height: 20),
              Card(
                child: Column(
                  children: [
                    SwitchListTile(
                      title: Text(
                        'Weniger als 30 gewertete Einzel',
                        style: theme.bodyLarge,
                      ),
                      value: calc.fewGames,
                      onChanged: (v) => calc.fewGames = v,
                    ),
                    const Divider(indent: 16),
                    SwitchListTile(
                      title: Text(
                        'Über ein Jahr nicht gespielt',
                        style: theme.bodyLarge,
                      ),
                      subtitle: Text(
                        'Gilt für die ersten 15 Einzel danach.',
                        style: theme.bodyMedium,
                      ),
                      value: calc.longBreak,
                      onChanged: (v) => calc.longBreak = v,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Die Suche, aber Antippen wählt Personen aus.
class _PickPage extends StatelessWidget {
  const _PickPage({
    required this.title,
    required this.state,
    required this.pick,
  });
  final String title;
  final PlayerPick pick;
  final AppState state;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(title),
      actions: [if (pick.multiple) const PickDone()],
    ),
    body: SafeArea(
      bottom: false,
      child: SearchPage(state: state, pick: pick),
    ),
  );
}
