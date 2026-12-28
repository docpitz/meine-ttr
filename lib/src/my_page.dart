import 'package:material_ui/material_ui.dart';

import 'app_state.dart';
import 'player_page.dart';
import 'theme.dart';
import 'widgets.dart';

/// Eigene Punkte, darunter Mannschaft und Verein.
class MyPage extends StatefulWidget {
  const MyPage({super.key, required this.state});
  final AppState state;

  @override
  State<MyPage> createState() => _MyPageState();
}

class _MyPageState extends State<MyPage> {
  final _scroll = ScrollController();
  final _top = GlobalKey();
  bool _showClub = false;

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _switch(bool club) {
    setState(() => _showClub = club);
    // Neue Liste von vorn zeigen, die Punktekarte aber nicht wieder aufrollen.
    final card = (_top.currentContext?.findRenderObject() as RenderBox?)?.size;
    if (card != null && _scroll.offset > card.height) {
      _scroll.jumpTo(card.height);
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = widget.state;
    final profile = state.profile!;
    final me = state.me;
    final inset = pageInset(context);
    return RefreshIndicator(
      onRefresh: state.refresh,
      child: CustomScrollView(
        controller: _scroll,
        physics: const AlwaysScrollableScrollPhysics(),
        slivers: [
          SliverToBoxAdapter(
            child: Padding(
              key: _top,
              padding: EdgeInsets.fromLTRB(inset, 4, inset, 8),
              child: Column(
                children: [
                  Score(
                    name: profile.name,
                    ttr: profile.ttr,
                    qttr: profile.qttr,
                    isMe: true,
                    onHistory: me == null
                        ? null
                        : () => PlayerPage.open(context, state, me),
                  ),
                  if (state.error != null) ...[
                    const SizedBox(height: 12),
                    SizedBox(
                      width: double.infinity,
                      child: Notice(
                        title: 'Nicht aktualisiert',
                        text: state.error!,
                        onRetry: state.refresh,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
          PinnedHeaderSliver(
            child: ColoredBox(
              color: Theme.of(context).colorScheme.surface,
              child: Padding(
                padding: EdgeInsets.fromLTRB(inset, 8, inset, 8),
                child: Choice(
                  options: [
                    option(false, 'Mannschaft'),
                    option(true, 'Verein'),
                  ],
                  selected: _showClub,
                  onChanged: _switch,
                ),
              ),
            ),
          ),
          ...(_showClub ? _club(state) : _teams(state)),
          const SliverPadding(padding: EdgeInsets.only(bottom: 24)),
        ],
      ),
    );
  }

  Widget _hint(AppState state, String? error, String empty) =>
      SliverToBoxAdapter(
        child: Hint(
          error ?? empty,
          busy: state.loading && error == null,
          onAction: error == null ? null : state.refresh,
        ),
      );

  List<Widget> _teams(AppState state) {
    final teams = state.teams;
    if (teams == null || teams.isEmpty) {
      return [
        _hint(
          state,
          state.teamError,
          'Für dich ist keine Mannschaft hinterlegt.',
        ),
      ];
    }
    return [
      for (final t in teams) ...[
        SliverToBoxAdapter(
          child: ListHeading(
            t.name,
            subtitle: t.league,
            unit: state.pointsLabel,
          ),
        ),
        SliverList.builder(
          itemCount: t.players.length,
          itemBuilder: (_, i) =>
              PlayerTile(player: t.players[i], state: state, position: i + 1),
        ),
      ],
    ];
  }

  List<Widget> _club(AppState state) {
    final players = state.clubPlayers;
    if (players == null || players.isEmpty) {
      return [_hint(state, state.clubError, 'Keine Mitglieder gefunden.')];
    }
    return [
      SliverToBoxAdapter(
        child: ListHeading(
          state.profile?.clubName ?? 'Verein',
          subtitle: '${players.length} Personen',
          unit: state.pointsLabel,
        ),
      ),
      SliverList.builder(
        itemCount: players.length,
        itemBuilder: (_, i) =>
            PlayerTile(player: players[i], state: state, position: i + 1),
      ),
    ];
  }
}
