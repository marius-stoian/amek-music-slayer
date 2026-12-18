import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/models.dart';
import '../../services/library_service.dart';
import '../../services/player_service.dart';
import '../skins/skin_widgets.dart';
import '../widgets/common.dart';

enum RankView { overall, stars, plays, artists, rankoff }

class RankingsPage extends StatefulWidget {
  const RankingsPage({super.key});

  @override
  State<RankingsPage> createState() => _RankingsPageState();
}

class _RankingsPageState extends State<RankingsPage> {
  RankView _view = RankView.overall;

  @override
  Widget build(BuildContext context) {
    final lib = context.watch<LibraryService>();
    final player = context.read<PlayerService>();
    final skin = context.skin;

    Widget body;
    switch (_view) {
      case RankView.overall:
        final list = lib.ranked();
        body = _list(list, player, (t) => Ranking.score(t).toStringAsFixed(0));
      case RankView.stars:
        final list = lib.sorted(SortBy.rating).where((t) => t.rating > 0).toList();
        body = _list(list, player, null);
      case RankView.plays:
        final list = lib.sorted(SortBy.plays).where((t) => t.playCount > 0).toList();
        body = _list(list, player, (t) => '${t.playCount} plays');
      case RankView.artists:
        body = _artists(lib, player);
      case RankView.rankoff:
        body = const _RankOff();
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PageHeader(
          title: 'Rankings',
          subtitle: 'Stars + real plays − skips + Rank-off wins',
          actions: [
            PopupMenuButton<String>(
              icon: const Icon(Icons.more_horiz_rounded),
              onSelected: (v) async {
                if (v == 'reset') {
                  final ok = await showDialog<bool>(
                    context: context,
                    builder: (ctx) => AlertDialog(
                      title: const Text('Reset play counts and Rank-off?'),
                      content: const Text('Star ratings are kept.'),
                      actions: [
                        TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
                        FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Reset')),
                      ],
                    ),
                  );
                  if (ok == true) lib.resetRankings();
                }
              },
              itemBuilder: (_) => const [PopupMenuItem(value: 'reset', child: Text('Reset plays & battles'))],
            ),
          ],
        ),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 14),
          child: Row(children: [
            for (final (v, icon, label) in [
              (RankView.overall, Icons.emoji_events_rounded, 'Overall'),
              (RankView.stars, Icons.star_rounded, 'Stars'),
              (RankView.plays, Icons.local_fire_department_rounded, 'Most played'),
              (RankView.artists, Icons.mic_external_on_rounded, 'Artists'),
              (RankView.rankoff, Icons.sports_mma_rounded, 'Rank-off'),
            ])
              Padding(
                padding: const EdgeInsets.only(right: 8, bottom: 6),
                child: SkinChipButton(
                    icon: icon, label: label, active: _view == v, onPressed: () => setState(() => _view = v)),
              ),
          ]),
        ),
        if (lib.count == 0)
          Expanded(child: Center(child: Text('Add music to start ranking.', style: TextStyle(color: skin.textDim))))
        else
          Expanded(child: body),
      ],
    );
  }

  Widget _list(List<Track> list, PlayerService player, String Function(Track)? extra) {
    final skin = context.skin;
    if (list.isEmpty) {
      return Center(child: Text('Nothing here yet. Rate or play some songs.', style: TextStyle(color: skin.textDim)));
    }
    return ListView.builder(
      padding: const EdgeInsets.only(bottom: 170),
      itemCount: list.length,
      itemBuilder: (_, i) => TrackTile(
        track: list[i],
        rank: i + 1,
        onPlay: () => player.playList(list, start: i),
        trailing: extra == null
            ? null
            : SizedBox(
                width: 72,
                child: Text(extra(list[i]),
                    textAlign: TextAlign.right,
                    style: TextStyle(color: skin.accent, fontWeight: FontWeight.w800, fontSize: 12)),
              ),
      ),
    );
  }

  Widget _artists(LibraryService lib, PlayerService player) {
    final skin = context.skin;
    final by = <String, List<Track>>{};
    for (final t in lib.tracks) {
      by.putIfAbsent(t.artist, () => []).add(t);
    }
    final rows = by.entries.map((e) {
      final scores = e.value.map(Ranking.score).toList()..sort((a, b) => b.compareTo(a));
      // Top-5 average, so one great song beats fifty unrated ones.
      final top = scores.take(5).toList();
      final s = top.isEmpty ? 0.0 : top.reduce((a, b) => a + b) / top.length;
      final plays = e.value.fold<int>(0, (a, t) => a + t.playCount);
      return (e.key, s, plays, e.value);
    }).toList()
      ..sort((a, b) => b.$2.compareTo(a.$2));
    return ListView.builder(
      padding: const EdgeInsets.only(bottom: 170),
      itemCount: rows.length,
      itemBuilder: (_, i) {
        final (name, score, plays, tracks) = rows[i];
        return ListTile(
          leading: RankBadge(rank: i + 1),
          title: Text(name, style: TextStyle(fontWeight: FontWeight.w700, color: skin.text)),
          subtitle: Text('${tracks.length} songs · $plays plays'),
          trailing: Row(mainAxisSize: MainAxisSize.min, children: [
            Text(score.toStringAsFixed(0),
                style: TextStyle(color: skin.accent, fontWeight: FontWeight.w900, fontSize: 16)),
            IconButton(
              tooltip: 'Play their best songs',
              icon: Icon(Icons.play_circle_fill_rounded, color: skin.accent, size: 30),
              onPressed: () => player
                  .playList(List<Track>.of(tracks)..sort((a, b) => Ranking.score(b).compareTo(Ranking.score(a)))),
            ),
          ]),
        );
      },
    );
  }
}

/// Head-to-head battles: pick the better song, Elo does the rest.
class _RankOff extends StatefulWidget {
  const _RankOff();

  @override
  State<_RankOff> createState() => _RankOffState();
}

class _RankOffState extends State<_RankOff> {
  final _rnd = math.Random();
  Track? _a, _b;
  int _round = 0;

  void _pick() {
    final all = context.read<LibraryService>().tracks;
    if (all.length < 2) return;
    // Favour songs with fewer battles so everything gets a fair shot.
    all.sort((x, y) => x.battles.compareTo(y.battles));
    final pool = all.take(math.max(2, (all.length * 0.4).ceil())).toList();
    final a = pool[_rnd.nextInt(pool.length)];
    // Opponent with a similar Elo makes battles more informative.
    final others = all.where((t) => t.id != a.id).toList()
      ..sort((x, y) => (x.elo - a.elo).abs().compareTo((y.elo - a.elo).abs()));
    final b = others[_rnd.nextInt(math.min(6, others.length))];
    setState(() {
      _a = a;
      _b = b;
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_a == null) WidgetsBinding.instance.addPostFrameCallback((_) => _pick());
  }

  void _win(Track w, Track l) {
    context.read<LibraryService>().recordBattle(w, l);
    _round++;
    _pick();
  }

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    final lib = context.read<LibraryService>();
    if (lib.count < 2) return Center(child: Text('Need at least two songs.', style: TextStyle(color: skin.textDim)));
    if (_a == null || _b == null) return const Center(child: CircularProgressIndicator());
    final wide = MediaQuery.sizeOf(context).width > 700;
    final cards = [
      _Contender(track: _a!, tilt: -2.5, onPick: () => _win(_a!, _b!)),
      Padding(
        padding: const EdgeInsets.all(12),
        child: Text('VS',
            style: TextStyle(
                fontSize: 44,
                fontWeight: FontWeight.w900,
                color: skin.accent2,
                shadows: [Shadow(color: skin.accent2, blurRadius: 18)])),
      ),
      _Contender(track: _b!, tilt: 2.5, onPick: () => _win(_b!, _a!)),
    ];
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 180),
      child: Column(
        children: [
          Text('Which one slaps harder?  Round ${_round + 1}',
              style: TextStyle(color: skin.textDim, fontWeight: FontWeight.w700)),
          const SizedBox(height: 16),
          wide
              ? Row(mainAxisAlignment: MainAxisAlignment.center, children: cards)
              : Column(children: cards),
          const SizedBox(height: 16),
          TextButton.icon(onPressed: _pick, icon: const Icon(Icons.casino_rounded), label: const Text('Skip this pair')),
        ],
      ),
    );
  }
}

class _Contender extends StatelessWidget {
  const _Contender({required this.track, required this.tilt, required this.onPick});
  final Track track;
  final double tilt;
  final VoidCallback onPick;

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    final player = context.read<PlayerService>();
    return Transform.rotate(
      angle: tilt * math.pi / 180,
      child: SizedBox(
        width: 260,
        child: SkinPanel(
          seed: track.id.hashCode,
          padding: const EdgeInsets.all(16),
          child: Column(
            children: [
              ArtThumb(track: track, size: 180, radius: 12),
              const SizedBox(height: 10),
              Text(track.title,
                  maxLines: 2,
                  textAlign: TextAlign.center,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontWeight: FontWeight.w800, fontSize: 17, color: skin.text)),
              Text(track.artist, style: TextStyle(color: skin.textDim)),
              const SizedBox(height: 4),
              Text(track.battles == 0 ? 'Unranked' : '${track.elo.round()} Elo · ${track.battles} battles',
                  style: TextStyle(color: skin.textDim, fontSize: 12)),
              const SizedBox(height: 10),
              Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                SkinButton(
                  icon: Icons.headphones_rounded,
                  size: 40,
                  tooltip: 'Preview from the chorus-ish middle',
                  onPressed: () async {
                    await player.playTrack(track);
                    if (track.durationMs > 60000) {
                      await Future<void>.delayed(const Duration(milliseconds: 400));
                      await player.seek(Duration(milliseconds: (track.durationMs * 0.35).round()));
                    }
                  },
                ),
                const SizedBox(width: 12),
                FilledButton.icon(
                  onPressed: onPick,
                  icon: const Icon(Icons.emoji_events_rounded),
                  label: const Text('This one'),
                ),
              ]),
            ],
          ),
        ),
      ),
    );
  }
}
