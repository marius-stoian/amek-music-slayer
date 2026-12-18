import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../server/home_server_service.dart';
import '../../services/library_service.dart';
import '../../services/metadata_service.dart';
import '../../services/player_service.dart';
import '../../services/settings_service.dart';
import '../skins/skin_widgets.dart';
import '../widgets/common.dart';

class LibraryPage extends StatefulWidget {
  const LibraryPage({super.key});

  @override
  State<LibraryPage> createState() => _LibraryPageState();
}

class _LibraryPageState extends State<LibraryPage> {
  String _query = '';
  SortBy _sort = SortBy.artist;

  Future<void> _addFiles() async {
    final lib = context.read<LibraryService>();
    final files = await FilePicker.pickFiles(
      dialogTitle: 'Add music',
      type: Platform.isIOS ? FileType.audio : FileType.custom,
      allowedExtensions: Platform.isIOS ? null : audioExtensions.toList(),
    );
    final paths = [for (final f in files) if (f.path != null) f.path!];
    if (paths.isEmpty) return;
    final n = await lib.importPaths(paths, copyIntoApp: Platform.isIOS);
    _toast('Added $n song${n == 1 ? '' : 's'}');
  }

  Future<void> _addFolder() async {
    final lib = context.read<LibraryService>();
    final dir = await FilePicker.getDirectoryPath(dialogTitle: 'Add a music folder');
    if (dir == null) return;
    final n = await lib.importPaths([dir]);
    _toast('Added $n song${n == 1 ? '' : 's'}');
  }

  void _toast(String m) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));
  }

  @override
  Widget build(BuildContext context) {
    final lib = context.watch<LibraryService>();
    final player = context.read<PlayerService>();
    final settings = context.watch<SettingsService>();
    final server = context.watch<HomeServerService>();
    final skin = context.skin;
    final list = lib.sorted(_sort, query: _query);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PageHeader(
          title: 'Library',
          subtitle: lib.importing
              ? lib.importStatus
              : server.pairing == null
                  ? '${lib.count} songs'
                  : '${lib.count} songs · Home server: ${server.syncing ? 'syncing…' : server.connected ? 'connected' : 'offline'}',
          actions: [
            SkinChipButton(icon: Icons.add_rounded, label: 'Add files', onPressed: _addFiles),
            if (!Platform.isIOS)
              SkinChipButton(icon: Icons.create_new_folder_outlined, label: 'Add folder', onPressed: _addFolder),
            if (!Platform.isIOS)
              SkinChipButton(icon: Icons.folder_open_rounded, label: 'Folders', onPressed: () => showFolders(context)),
            if (Platform.isIOS)
              SkinChipButton(
                icon: Icons.refresh_rounded,
                label: 'Rescan',
                onPressed: () async {
                  final server = context.read<HomeServerService>();
                  final n = await lib.rescanAppFolder();
                  if (server.pairing != null) {
                    _toast('Syncing with your home server…');
                    final s = await server.refresh();
                    _toast(s);
                  } else {
                    _toast('Found $n new song${n == 1 ? '' : 's'} on this phone. To get your PC\'s songs, scan the '
                        'QR code on the home server page with the Camera app, or paste its link in Settings › Home server.');
                  }
                },
              ),
            SkinChipButton(
              icon: Icons.shuffle_rounded,
              label: 'Shuffle all',
              onPressed: list.isEmpty ? null : () => player.playList(list, start: 0, shuffled: true),
            ),
            SkinChipButton(
              icon: Icons.travel_explore_rounded,
              label: 'Get song info',
              onPressed: list.isEmpty
                  ? null
                  : () {
                      _toast('Looking up genre, BPM and key in the background…');
                      context.read<MetadataService>().fetchMissing(list);
                    },
            ),
          ],
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
          child: Row(children: [
            Expanded(
              child: TextField(
                decoration: InputDecoration(
                  prefixIcon: const Icon(Icons.search_rounded),
                  hintText: 'Search title, artist, album, genre',
                  filled: true,
                  fillColor: skin.panel.withValues(alpha: 0.7),
                  isDense: true,
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(24), borderSide: BorderSide.none),
                ),
                onChanged: (v) => setState(() => _query = v),
              ),
            ),
            const SizedBox(width: 8),
            PopupMenuButton<SortBy>(
              tooltip: 'Sort',
              icon: const Icon(Icons.sort_rounded),
              initialValue: _sort,
              onSelected: (s) => setState(() => _sort = s),
              itemBuilder: (_) => const [
                PopupMenuItem(value: SortBy.artist, child: Text('Artist')),
                PopupMenuItem(value: SortBy.title, child: Text('Title')),
                PopupMenuItem(value: SortBy.album, child: Text('Album')),
                PopupMenuItem(value: SortBy.added, child: Text('Recently added')),
                PopupMenuItem(value: SortBy.rating, child: Text('Stars')),
                PopupMenuItem(value: SortBy.plays, child: Text('Most played')),
                PopupMenuItem(value: SortBy.score, child: Text('Rank score')),
                PopupMenuItem(value: SortBy.genre, child: Text('Genre')),
                PopupMenuItem(value: SortBy.bpm, child: Text('BPM')),
                PopupMenuItem(value: SortBy.key, child: Text('Key (Camelot)')),
              ],
            ),
          ]),
        ),
        if (lib.importing) LinearProgressIndicator(color: skin.accent),
        Expanded(
          child: list.isEmpty
              ? _Empty(onAdd: _addFiles, onFolder: Platform.isIOS ? null : _addFolder, searching: _query.isNotEmpty)
              : ListView.builder(
                  padding: const EdgeInsets.only(bottom: 160),
                  itemCount: list.length,
                  itemBuilder: (_, i) => TrackTile(
                    track: list[i],
                    dense: settings.compactLists,
                    onPlay: () => player.playList(list, start: i),
                  ),
                ),
        ),
      ],
    );
  }
}

class _Empty extends StatelessWidget {
  const _Empty({required this.onAdd, this.onFolder, required this.searching});
  final VoidCallback onAdd;
  final VoidCallback? onFolder;
  final bool searching;

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    if (searching) return Center(child: Text('Nothing matches.', style: TextStyle(color: skin.textDim)));
    return Center(
      child: Transform.rotate(
        angle: -0.03,
        child: SkinPanel(
          padding: const EdgeInsets.all(28),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Icon(Icons.library_music_rounded, size: 64, color: skin.accent),
            const SizedBox(height: 12),
            Text('Feed the Slayer some music', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800, color: skin.text)),
            const SizedBox(height: 6),
            Text(
              Platform.isIOS
                  ? 'Add songs from Files, or stream your PC\'s library: scan the home server\'s QR code with the '
                      'Camera app, or paste its pairing link in Settings › Home server.'
                  : 'FLAC, ALAC, WAV, AIFF, MP3, AAC, OGG, Opus, WMA, APE, WavPack, DSD and more.',
              textAlign: TextAlign.center,
              style: TextStyle(color: skin.textDim),
            ),
            const SizedBox(height: 16),
            Wrap(spacing: 10, children: [
              SkinChipButton(icon: Icons.add_rounded, label: 'Add files', onPressed: onAdd, active: true),
              if (onFolder != null)
                SkinChipButton(icon: Icons.create_new_folder_outlined, label: 'Add folder', onPressed: onFolder),
            ]),
          ]),
        ),
      ),
    );
  }
}

/// Lists the library's folders with a remove button for each.
Future<void> showFolders(BuildContext context) async {
  final lib = context.read<LibraryService>();
  await showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (ctx) => AnimatedBuilder(
      animation: lib,
      builder: (ctx, _) {
        final folders = lib.folderSummary();
        final skin = ctx.skin;
        return SafeArea(
          child: ConstrainedBox(
            constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(ctx).height * 0.7),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 12, 8),
                child: Row(children: [
                  Expanded(
                    child: Text('Library folders',
                        style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: skin.text)),
                  ),
                  TextButton.icon(
                    icon: const Icon(Icons.refresh_rounded),
                    label: const Text('Rescan for new songs'),
                    onPressed: lib.importing ? null : () => lib.rescanFolders(),
                  ),
                  TextButton.icon(
                    icon: const Icon(Icons.delete_sweep_rounded),
                    label: const Text('Clear library'),
                    onPressed: lib.count == 0
                        ? null
                        : () async {
                            Navigator.pop(ctx);
                            await confirmClearLibrary(context);
                          },
                  ),
                ]),
              ),
              if (folders.isEmpty)
                const Padding(padding: EdgeInsets.all(24), child: Text('No folders yet.')),
              Flexible(
                child: ListView(
                  shrinkWrap: true,
                  children: [
                    for (final (path, n) in folders)
                      ListTile(
                        leading: Icon(Icons.folder_rounded, color: skin.accent),
                        title: Text(path, maxLines: 2, overflow: TextOverflow.ellipsis),
                        subtitle: Text('$n song${n == 1 ? '' : 's'}'),
                        trailing: IconButton(
                          tooltip: 'Remove this folder from the library',
                          icon: const Icon(Icons.delete_outline_rounded),
                          onPressed: () async {
                            final ok = await showDialog<bool>(
                              context: ctx,
                              builder: (d) => AlertDialog(
                                title: const Text('Remove folder?'),
                                content: Text('$n song${n == 1 ? '' : 's'} from\n$path\nwill leave the library. '
                                    'The files stay on your disk.'),
                                actions: [
                                  TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('Cancel')),
                                  FilledButton(onPressed: () => Navigator.pop(d, true), child: const Text('Remove')),
                                ],
                              ),
                            );
                            if (ok == true) lib.removeFolder(path);
                          },
                        ),
                      ),
                  ],
                ),
              ),
            ]),
          ),
        );
      },
    ),
  );
}

/// Asks, then empties the library (files on disk stay where they are).
Future<void> confirmClearLibrary(BuildContext context) async {
  final lib = context.read<LibraryService>();
  var keepStats = true;
  var keepPlaylists = false;
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setS) => AlertDialog(
        title: const Text('Clear the whole library?'),
        content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('All ${lib.count} songs and their folders leave the library. '
              'Your music files stay on disk.'),
          const SizedBox(height: 8),
          CheckboxListTile(
            contentPadding: EdgeInsets.zero,
            value: keepStats,
            onChanged: (v) => setS(() => keepStats = v ?? true),
            title: const Text('Remember ratings and play counts'),
            subtitle: const Text('They come back if you add the same songs again'),
          ),
          CheckboxListTile(
            contentPadding: EdgeInsets.zero,
            value: keepPlaylists,
            onChanged: (v) => setS(() => keepPlaylists = v ?? false),
            title: const Text('Keep my playlists'),
          ),
          if (Platform.isIOS)
            const Text('Songs copied into the app stay in its folder, and Rescan adds them back.',
                style: TextStyle(fontSize: 12)),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Colors.red.shade700),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Clear library'),
          ),
        ],
      ),
    ),
  );
  if (ok != true) return;
  await context.read<PlayerService>().stop();
  lib.clearAll(keepStats: keepStats, keepPlaylists: keepPlaylists);
  if (context.mounted) {
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Library cleared')));
  }
}
