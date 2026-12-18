import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/models.dart';
import '../../services/library_service.dart';
import '../../services/player_service.dart';
import '../skins/skin_widgets.dart';
import '../widgets/common.dart';

const _icons = <String, IconData>{
  'smart:top': Icons.emoji_events_rounded,
  'smart:5star': Icons.star_rounded,
  'smart:most': Icons.local_fire_department_rounded,
  'smart:recent': Icons.history_rounded,
  'smart:added': Icons.fiber_new_rounded,
  'smart:unplayed': Icons.explore_rounded,
};

const playlistColors = <int>[
  0xFFFF4FA3, 0xFF00E5FF, 0xFFFFD166, 0xFF39FF6A, 0xFFFF6A1A, 0xFF9B5DE5, 0xFFE63946, 0xFFDFFF00,
];

class PlaylistsPage extends StatefulWidget {
  const PlaylistsPage({super.key});

  @override
  State<PlaylistsPage> createState() => _PlaylistsPageState();
}

class _PlaylistsPageState extends State<PlaylistsPage> {
  Playlist? _open;
  String? _smart;

  Future<void> _create() async {
    final lib = context.read<LibraryService>();
    final name = await promptText(context, 'New playlist', 'Name');
    if (name == null) return;
    final pl = lib.createPlaylist(name, color: playlistColors[lib.playlists.length % playlistColors.length]);
    setState(() => _open = pl);
  }

  @override
  Widget build(BuildContext context) {
    final lib = context.watch<LibraryService>();
    if (_open != null && lib.playlists.contains(_open)) {
      return _PlaylistDetail(playlist: _open!, onBack: () => setState(() => _open = null));
    }
    if (_smart != null) {
      return _SmartDetail(id: _smart!, onBack: () => setState(() => _smart = null));
    }
    final skin = context.skin;
    return ListView(
      padding: const EdgeInsets.only(bottom: 170),
      children: [
        PageHeader(
          title: 'Playlists',
          subtitle: '${lib.playlists.length} yours · ${LibraryService.smartLists.length} smart',
          actions: [SkinChipButton(icon: Icons.add_rounded, label: 'New playlist', onPressed: _create, active: true)],
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
          child: Text('SMART MIXES', style: TextStyle(color: skin.textDim, letterSpacing: 2, fontWeight: FontWeight.w800)),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Wrap(
            spacing: 14,
            runSpacing: 14,
            children: [
              for (final (i, s) in LibraryService.smartLists.indexed)
                _Card(
                  title: s.name,
                  subtitle: '${lib.smart(s.id).length} songs',
                  icon: _icons[s.id]!,
                  color: i.isEven ? skin.accent : skin.accent2,
                  tilt: (i.isEven ? -1 : 1) * 1.5,
                  onTap: () => setState(() => _smart = s.id),
                  onPlay: () => context.read<PlayerService>().playList(lib.smart(s.id)),
                ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 22, 16, 8),
          child: Text('YOUR PLAYLISTS', style: TextStyle(color: skin.textDim, letterSpacing: 2, fontWeight: FontWeight.w800)),
        ),
        if (lib.playlists.isEmpty)
          Padding(
            padding: const EdgeInsets.all(16),
            child: Text('No playlists yet. Make one, or long-press any song and pick "Add to playlist".',
                style: TextStyle(color: skin.textDim)),
          ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Wrap(
            spacing: 14,
            runSpacing: 14,
            children: [
              for (final (i, pl) in lib.playlists.indexed)
                _Card(
                  title: pl.name,
                  subtitle: '${pl.trackIds.length} songs',
                  icon: Icons.queue_music_rounded,
                  color: Color(pl.colorValue),
                  tilt: math.sin(i * 1.7) * 2,
                  onTap: () => setState(() => _open = pl),
                  onPlay: () => context.read<PlayerService>().playList(lib.tracksOf(pl)),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

class _Card extends StatelessWidget {
  const _Card({
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.color,
    required this.onTap,
    required this.onPlay,
    this.tilt = 0,
  });
  final String title, subtitle;
  final IconData icon;
  final Color color;
  final VoidCallback onTap, onPlay;
  final double tilt;

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    return Transform.rotate(
      angle: tilt * math.pi / 180,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        child: GestureDetector(
          onTap: onTap,
          child: SizedBox(
            width: 170,
            height: 150,
            child: SkinPanel(
              seed: title.hashCode,
              padding: const EdgeInsets.all(14),
              color: Color.lerp(skin.panel, color, 0.22),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(children: [
                    Icon(icon, color: color, size: 34),
                    const Spacer(),
                    IconButton.filled(
                      style: IconButton.styleFrom(backgroundColor: color),
                      icon: Icon(Icons.play_arrow_rounded,
                          color: ThemeData.estimateBrightnessForColor(color) == Brightness.dark
                              ? Colors.white
                              : Colors.black),
                      onPressed: onPlay,
                    ),
                  ]),
                  const Spacer(),
                  Text(title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16, color: skin.text)),
                  Text(subtitle, style: TextStyle(color: skin.textDim, fontSize: 12)),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _SmartDetail extends StatelessWidget {
  const _SmartDetail({required this.id, required this.onBack});
  final String id;
  final VoidCallback onBack;

  @override
  Widget build(BuildContext context) {
    final lib = context.watch<LibraryService>();
    final player = context.read<PlayerService>();
    final list = lib.smart(id);
    final name = LibraryService.smartLists.firstWhere((s) => s.id == id).name;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(children: [
          IconButton(onPressed: onBack, icon: const Icon(Icons.arrow_back_rounded)),
          Expanded(
            child: PageHeader(title: name, subtitle: '${list.length} songs · updates itself', actions: [
              SkinChipButton(icon: Icons.play_arrow_rounded, label: 'Play', onPressed: () => player.playList(list), active: true),
              SkinChipButton(
                  icon: Icons.shuffle_rounded, label: 'Shuffle', onPressed: () => player.playList(list, shuffled: true)),
              SkinChipButton(
                icon: Icons.save_alt_rounded,
                label: 'Save as playlist',
                onPressed: () => lib.createPlaylist('$name (snapshot)', initial: list),
              ),
            ]),
          ),
        ]),
        Expanded(
          child: ListView.builder(
            padding: const EdgeInsets.only(bottom: 170),
            itemCount: list.length,
            itemBuilder: (_, i) => TrackTile(
              track: list[i],
              rank: id == 'smart:top' || id == 'smart:most' ? i + 1 : null,
              onPlay: () => player.playList(list, start: i),
            ),
          ),
        ),
      ],
    );
  }
}

class _PlaylistDetail extends StatelessWidget {
  const _PlaylistDetail({required this.playlist, required this.onBack});
  final Playlist playlist;
  final VoidCallback onBack;

  @override
  Widget build(BuildContext context) {
    final lib = context.watch<LibraryService>();
    final player = context.read<PlayerService>();
    final list = lib.tracksOf(playlist);
    final total = list.fold<int>(0, (a, t) => a + t.durationMs);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(children: [
          IconButton(onPressed: onBack, icon: const Icon(Icons.arrow_back_rounded)),
          Expanded(
            child: PageHeader(
              title: playlist.name,
              subtitle: '${list.length} songs · ${fmt(Duration(milliseconds: total))}',
              actions: [
                SkinChipButton(
                    icon: Icons.play_arrow_rounded, label: 'Play', onPressed: () => player.playList(list), active: true),
                SkinChipButton(
                    icon: Icons.shuffle_rounded,
                    label: 'Shuffle',
                    onPressed: () => player.playList(list, shuffled: true)),
                PopupMenuButton<String>(
                  onSelected: (v) async {
                    switch (v) {
                      case 'rename':
                        final n = await promptText(context, 'Rename playlist', 'Name', initial: playlist.name);
                        if (n != null && n.trim().isNotEmpty) lib.renamePlaylist(playlist, n.trim());
                      case 'sort':
                        playlist.trackIds.sort((a, b) {
                          final ta = lib.byId(a), tb = lib.byId(b);
                          if (ta == null || tb == null) return 0;
                          return Ranking.score(tb).compareTo(Ranking.score(ta));
                        });
                        lib.touch();
                      case 'delete':
                        lib.deletePlaylist(playlist);
                        onBack();
                      default:
                        if (v.startsWith('color:')) {
                          playlist.colorValue = int.parse(v.substring(6));
                          lib.touch();
                        }
                    }
                  },
                  itemBuilder: (_) => [
                    const PopupMenuItem(value: 'rename', child: Text('Rename')),
                    const PopupMenuItem(value: 'sort', child: Text('Sort by rank')),
                    PopupMenuItem(
                      enabled: false,
                      child: Wrap(spacing: 6, children: [
                        for (final c in playlistColors)
                          GestureDetector(
                            onTap: () {
                              Navigator.pop(context, 'color:$c');
                            },
                            child: CircleAvatar(radius: 10, backgroundColor: Color(c)),
                          ),
                      ]),
                    ),
                    const PopupMenuItem(value: 'delete', child: Text('Delete playlist')),
                  ],
                ),
              ],
            ),
          ),
        ]),
        Expanded(
          child: list.isEmpty
              ? const Center(child: Text('Empty. Long-press songs in the Library to add them.'))
              : ReorderableListView.builder(
                  padding: const EdgeInsets.only(bottom: 170),
                  buildDefaultDragHandles: true,
                  itemCount: list.length,
                  onReorderItem: (a, b) => lib.reorderPlaylist(playlist, a, b),
                  itemBuilder: (_, i) => TrackTile(
                    key: ValueKey('${list[i].id}_$i'),
                    track: list[i],
                    onPlay: () => player.playList(list, start: i),
                    trailing: IconButton(
                      tooltip: 'Remove from playlist',
                      icon: const Icon(Icons.remove_circle_outline_rounded, size: 20),
                      onPressed: () => lib.removeFromPlaylist(playlist, i),
                    ),
                  ),
                ),
        ),
      ],
    );
  }
}
