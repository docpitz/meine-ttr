import 'package:material_ui/material_ui.dart';

import 'app_state.dart';
import 'player_page.dart';
import 'theme.dart';
import 'widgets.dart';

/// Eigene Punkte, darunter der Verein.
class MyPage extends StatelessWidget {
  const MyPage({super.key, required this.state});
  final AppState state;

  @override
  Widget build(BuildContext context) {
    final profile = state.profile!;
    final me = state.me;
    final inset = pageInset(context);
    return RefreshIndicator(
      onRefresh: state.refresh,
      child: CustomScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        slivers: [
          SliverToBoxAdapter(
            child: Padding(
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
          ..._club(state),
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
