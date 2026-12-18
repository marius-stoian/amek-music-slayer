import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/models.dart';
import '../../services/library_service.dart';
import '../../services/lyrics_service.dart';
import '../../services/metadata_service.dart';
import '../../services/player_service.dart';
import '../skins/skin_widgets.dart';

String fmt(Duration d) {
  final h = d.inHours;
  final m = d.inMinutes.remainder(60);
  final s = d.inSeconds.remainder(60).toString().padLeft(2, '0');
  return h > 0 ? '$h:${m.toString().padLeft(2, '0')}:$s' : '$m:$s';
}

ImageProvider? artProvider(Track? t) {
  final a = t?.artPath;
  if (a == null) return null;
  if (a.startsWith('http')) return NetworkImage(a);
  final f = File(a);
  return f.existsSync() ? FileImage(f) : null;
}

class ArtThumb extends StatelessWidget {
  const ArtThumb({super.key, required this.track, this.size = 48, this.radius = 8});
  final Track? track;
  final double size;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    final img = artProvider(track);
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: SizedBox(
        width: size,
        height: size,
        child: img != null
            ? Image(image: img, fit: BoxFit.cover, gaplessPlayback: true, errorBuilder: (_, __, ___) => _ph(skin))
            : _ph(skin),
      ),
    );
  }

  Widget _ph(dynamic skin) => DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            colors: [skin.accent as Color, skin.accent2 as Color],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
        ),
        child: Icon(Icons.music_note_rounded, color: Colors.white70, size: size * 0.5),
      );
}

/// 10-star rating. [compact] shows "★ 7" and opens a picker, for tight rows.
class StarRating extends StatelessWidget {
  const StarRating({super.key, required this.rating, required this.onChanged, this.size = 20, this.compact = false});
  final int rating;
  final ValueChanged<int> onChanged;
  final double size;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    if (compact) {
      return InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () async {
          final v = await showDialog<int>(
            context: context,
            builder: (ctx) => SimpleDialog(
              title: const Text('Rate'),
              contentPadding: const EdgeInsets.all(16),
              children: [
                StarRating(rating: rating, size: 26, onChanged: (x) => Navigator.pop(ctx, x)),
                TextButton(onPressed: () => Navigator.pop(ctx, 0), child: const Text('Clear rating')),
              ],
            ),
          );
          if (v != null) onChanged(v);
        },
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(rating > 0 ? Icons.star_rounded : Icons.star_outline_rounded,
                size: size, color: rating > 0 ? skin.accent2 : skin.textDim.withValues(alpha: 0.6)),
            const SizedBox(width: 2),
            Text(rating > 0 ? '$rating' : '–',
                style: TextStyle(fontSize: size * 0.8, fontWeight: FontWeight.w800, color: skin.text)),
          ]),
        ),
      );
    }
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var i = 1; i <= 10; i++)
          MouseRegion(
            cursor: SystemMouseCursors.click,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              // Tapping the current top star clears it (steps down by one).
              onTap: () => onChanged(rating == i ? i - 1 : i),
              child: Padding(
                // a little gap after the 5th star makes 10 easier to read
                padding: EdgeInsets.only(right: i == 5 ? size * 0.3 : 0.5, left: 0.5),
                child: Icon(
                  i <= rating ? Icons.star_rounded : Icons.star_outline_rounded,
                  size: size,
                  color: i <= rating ? skin.accent2 : skin.textDim.withValues(alpha: 0.6),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

/// Genre · year · BPM · key chips.
class MetaChips extends StatelessWidget {
  const MetaChips({super.key, required this.track, this.dense = false});
  final Track track;
  final bool dense;

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    final meta = context.watch<MetadataService>();
    final items = <(IconData, String)>[
      if (track.genre != null) (Icons.local_offer_outlined, track.genre!),
      if (track.year != null) (Icons.event_outlined, '${track.year}'),
      if (track.bpm != null) (Icons.speed_rounded, '${track.bpm!.round()} BPM'),
      if (track.musicalKey != null)
        (Icons.piano_outlined, track.camelot != null ? '${track.musicalKey} · ${track.camelot}' : track.musicalKey!),
      if (track.timeSig != null) (Icons.straighten_rounded, '${track.timeSig}/4'),
      if (track.qualityLabel.isNotEmpty && !dense) (Icons.graphic_eq_rounded, track.qualityLabel),
    ];
    return Wrap(
      spacing: 6,
      runSpacing: 6,
      children: [
        for (final (icon, label) in items)
          Container(
            padding: EdgeInsets.symmetric(horizontal: dense ? 6 : 8, vertical: dense ? 2 : 4),
            decoration: BoxDecoration(
              color: skin.panel.withValues(alpha: 0.7),
              border: Border.all(color: skin.panelEdge.withValues(alpha: 0.5)),
              borderRadius: BorderRadius.circular(20),
            ),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Icon(icon, size: dense ? 12 : 14, color: skin.accent),
              const SizedBox(width: 4),
              Text(label, style: TextStyle(fontSize: dense ? 11 : 12, color: skin.text)),
            ]),
          ),
        if (meta.isBusy(track))
          SizedBox(
              width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2, color: skin.accent)),
      ],
    );
  }
}

/// The song highlighted by a single click (clicking selects, it doesn't play).
final selectedTrackId = ValueNotifier<String?>(null);

class TrackTile extends StatelessWidget {
  const TrackTile({
    super.key,
    required this.track,
    required this.onPlay,
    this.rank,
    this.trailing,
    this.dense = false,
  });

  final Track track;
  final VoidCallback onPlay;
  final int? rank;
  final Widget? trailing;
  final bool dense;

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    final player = context.watch<PlayerService>();
    final lib = context.read<LibraryService>();
    final isCurrent = player.current?.id == track.id;
    return ValueListenableBuilder<String?>(
      valueListenable: selectedTrackId,
      builder: (context, sel, _) {
        final selected = sel == track.id;
        return InkWell(
      onTap: () => selectedTrackId.value = track.id,
      onDoubleTap: onPlay,
      onLongPress: () => showTrackMenu(context, track),
      onSecondaryTap: () => showTrackMenu(context, track),
      child: Container(
        padding: EdgeInsets.symmetric(horizontal: 12, vertical: dense ? 4 : 7),
        decoration: BoxDecoration(
          color: isCurrent
              ? skin.accent.withValues(alpha: 0.14)
              : selected
                  ? skin.textDim.withValues(alpha: 0.14)
                  : null,
          border: Border(
              left: BorderSide(
                  color: isCurrent ? skin.accent : (selected ? skin.textDim : Colors.transparent), width: 3)),
        ),
        child: Row(
          children: [
            IconButton(
              tooltip: isCurrent && player.playing ? 'Pause' : 'Play',
              visualDensity: VisualDensity.compact,
              icon: Icon(
                isCurrent && player.playing ? Icons.pause_circle_filled_rounded : Icons.play_circle_fill_rounded,
                color: skin.accent,
                size: dense ? 26 : 30,
              ),
              onPressed: isCurrent ? player.playPause : onPlay,
            ),
            const SizedBox(width: 4),
            if (rank != null) RankBadge(rank: rank!),
            if (rank != null) const SizedBox(width: 10),
            ArtThumb(track: track, size: dense ? 36 : 46),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(track.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                          fontWeight: FontWeight.w600, color: isCurrent ? skin.accent : skin.text, fontSize: 15)),
                  Text(
                    [track.artist, if (track.album.isNotEmpty) track.album].join(' · '),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: skin.textDim, fontSize: 12.5),
                  ),
                ],
              ),
            ),
            if (!dense && MediaQuery.sizeOf(context).width > 700) ...[
              if (track.bpm != null)
                SizedBox(
                    width: 64,
                    child: Text('${track.bpm!.round()} bpm',
                        style: TextStyle(color: skin.textDim, fontSize: 12), textAlign: TextAlign.right)),
              if (track.camelot != null)
                SizedBox(
                    width: 40,
                    child: Text(track.camelot!,
                        style: TextStyle(color: skin.textDim, fontSize: 12), textAlign: TextAlign.right)),
              const SizedBox(width: 12),
            ],
            StarRating(
              rating: track.rating,
              size: 14,
              compact: MediaQuery.sizeOf(context).width < 1100,
              onChanged: (v) => lib.rate(track, v),
            ),
            const SizedBox(width: 8),
            SizedBox(
              width: 44,
              child: Text(fmt(track.duration),
                  textAlign: TextAlign.right, style: TextStyle(color: skin.textDim, fontSize: 12)),
            ),
            trailing ??
                IconButton(
                  icon: const Icon(Icons.more_vert_rounded, size: 20),
                  onPressed: () => showTrackMenu(context, track),
                ),
          ],
        ),
      ),
    );
      },
    );
  }
}

class RankBadge extends StatelessWidget {
  const RankBadge({super.key, required this.rank});
  final int rank;

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    final medal = switch (rank) {
      1 => const Color(0xFFFFD54F),
      2 => const Color(0xFFCFD8DC),
      3 => const Color(0xFFFFAB76),
      _ => null,
    };
    return SizedBox(
      width: 34,
      height: 34,
      child: medal != null
          ? DecoratedBox(
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: medal,
                boxShadow: [BoxShadow(color: medal.withValues(alpha: 0.6), blurRadius: 10)],
              ),
              child: Center(
                  child: Text('$rank', style: const TextStyle(fontWeight: FontWeight.w900, color: Colors.black87))),
            )
          : Center(
              child: Text('#$rank',
                  style: TextStyle(fontWeight: FontWeight.w800, color: skin.textDim, fontSize: 13))),
    );
  }
}

Future<void> showTrackMenu(BuildContext context, Track t) async {
  final lib = context.read<LibraryService>();
  final player = context.read<PlayerService>();
  await showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    builder: (ctx) => SafeArea(
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: ArtThumb(track: t, size: 44),
              title: Text(t.title, maxLines: 1, overflow: TextOverflow.ellipsis),
              subtitle: Text(t.artist),
              trailing: StatefulBuilder(
                builder: (c, setS) => StarRating(
                  rating: t.rating,
                  size: 16,
                  onChanged: (v) {
                    lib.rate(t, v);
                    setS(() {});
                  },
                ),
              ),
            ),
            const Divider(height: 1),
            ListTile(
              leading: const Icon(Icons.play_arrow_rounded),
              title: const Text('Play now'),
              onTap: () {
                Navigator.pop(ctx);
                player.playTrack(t);
              },
            ),
            ListTile(
              leading: const Icon(Icons.queue_play_next_rounded),
              title: const Text('Play next'),
              onTap: () {
                Navigator.pop(ctx);
                player.playNext(t);
              },
            ),
            ListTile(
              leading: const Icon(Icons.add_to_queue_rounded),
              title: const Text('Add to queue'),
              onTap: () {
                Navigator.pop(ctx);
                player.addToQueue(t);
              },
            ),
            ListTile(
              leading: const Icon(Icons.playlist_add_rounded),
              title: const Text('Add to playlist…'),
              onTap: () {
                Navigator.pop(ctx);
                showAddToPlaylist(context, [t]);
              },
            ),
            ListTile(
              leading: const Icon(Icons.info_outline_rounded),
              title: const Text('Song info (genre, BPM, key)'),
              onTap: () {
                Navigator.pop(ctx);
                showSongInfo(context, t);
              },
            ),
            ListTile(
              leading: const Icon(Icons.lyrics_outlined),
              title: const Text('Refresh lyrics from the web'),
              onTap: () {
                Navigator.pop(ctx);
                context.read<LyricsService>().loadFor(t, force: true);
              },
            ),
            ListTile(
              leading: const Icon(Icons.delete_outline_rounded),
              title: const Text('Remove from library'),
              subtitle: const Text('The file on disk is kept'),
              onTap: () {
                Navigator.pop(ctx);
                lib.remove(t);
              },
            ),
          ],
        ),
      ),
    ),
  );
}

Future<void> showAddToPlaylist(BuildContext context, List<Track> tracks) async {
  final lib = context.read<LibraryService>();
  await showDialog<void>(
    context: context,
    builder: (ctx) => SimpleDialog(
      title: const Text('Add to playlist'),
      children: [
        SimpleDialogOption(
          onPressed: () async {
            Navigator.pop(ctx);
            final name = await promptText(context, 'New playlist', 'Name');
            if (name != null) lib.createPlaylist(name, initial: tracks);
          },
          child: const Row(children: [Icon(Icons.add_rounded), SizedBox(width: 8), Text('New playlist…')]),
        ),
        for (final pl in lib.playlists)
          SimpleDialogOption(
            onPressed: () {
              lib.addToPlaylist(pl, tracks);
              Navigator.pop(ctx);
              ScaffoldMessenger.maybeOf(context)
                  ?.showSnackBar(SnackBar(content: Text('Added to ${pl.name}')));
            },
            child: Row(children: [
              Icon(Icons.queue_music_rounded, color: Color(pl.colorValue)),
              const SizedBox(width: 8),
              Expanded(child: Text(pl.name)),
              Text('${pl.trackIds.length}'),
            ]),
          ),
      ],
    ),
  );
}

Future<String?> promptText(BuildContext context, String title, String label, {String initial = ''}) {
  final c = TextEditingController(text: initial);
  return showDialog<String>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(title),
      content: TextField(
        controller: c,
        autofocus: true,
        decoration: InputDecoration(labelText: label),
        onSubmitted: (v) => Navigator.pop(ctx, v),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
        FilledButton(onPressed: () => Navigator.pop(ctx, c.text), child: const Text('OK')),
      ],
    ),
  );
}

Future<void> showSongInfo(BuildContext context, Track t) async {
  final meta = context.read<MetadataService>();
  if (t.metaFetchedAt == null) meta.fetch(t);
  await showDialog<void>(
    context: context,
    builder: (ctx) => AnimatedBuilder(
      animation: meta,
      builder: (ctx, _) {
        final skin = ctx.skin;
        Widget row(String k, String? v) => Padding(
              padding: const EdgeInsets.symmetric(vertical: 3),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                SizedBox(width: 110, child: Text(k, style: TextStyle(color: skin.textDim))),
                Expanded(child: SelectableText(v ?? '—')),
              ]),
            );
        return AlertDialog(
          title: Text(t.title),
          content: SizedBox(
            width: 420,
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  row('Artist', t.artist),
                  row('Album', t.album.isEmpty ? null : t.album),
                  row('Genre', t.genre),
                  row('Year', t.year?.toString()),
                  row('BPM', t.bpm?.toStringAsFixed(t.bpm! % 1 == 0 ? 0 : 1)),
                  row('Key', t.musicalKey),
                  row('Camelot', t.camelot),
                  row('Time sig.', t.timeSig == null ? null : '${t.timeSig}/4'),
                  row('Quality', t.qualityLabel.isEmpty ? null : t.qualityLabel),
                  row('Plays / skips', '${t.playCount} / ${t.skipCount}'),
                  row('Rank-off', t.battles == 0 ? 'No battles yet' : '${t.elo.round()} Elo · ${t.battles} battles'),
                  row('File', t.path),
                  const SizedBox(height: 8),
                  if (meta.isBusy(t))
                    const LinearProgressIndicator()
                  else
                    Text(
                      t.metaSources == null
                          ? (t.metaFetchedAt == null ? 'Not looked up yet' : 'Nothing found online')
                          : 'Online data: ${t.metaSources}'
                              '${t.metaSources!.contains('GetSongBPM') ? ' (key and BPM data by GetSongBPM.com)' : ''}',
                      style: TextStyle(color: skin.textDim, fontSize: 12),
                    ),
                  if (meta.getSongBpmKey.isEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Text('Tip: add a free GetSongBPM API key in Settings to get the musical key.',
                          style: TextStyle(color: skin.textDim, fontSize: 12)),
                    ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(onPressed: () => meta.fetch(t, force: true), child: const Text('Look up again')),
            FilledButton(onPressed: () => Navigator.pop(ctx), child: const Text('Close')),
          ],
        );
      },
    ),
  );
}

/// Page header in the skin's display font.
class PageHeader extends StatelessWidget {
  const PageHeader({super.key, required this.title, this.subtitle, this.actions = const []});
  final String title;
  final String? subtitle;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 14, 12, 8),
      child: Wrap(
        crossAxisAlignment: WrapCrossAlignment.center,
        alignment: WrapAlignment.spaceBetween,
        runSpacing: 8,
        spacing: 12,
        children: [
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(title,
                  style: TextStyle(
                    fontSize: 30,
                    fontWeight: FontWeight.w900,
                    color: skin.text,
                    letterSpacing: -0.5,
                    shadows: skin.glow ? [Shadow(color: skin.accent, blurRadius: 14)] : null,
                  )),
              if (subtitle != null) Text(subtitle!, style: TextStyle(color: skin.textDim)),
            ],
          ),
          Wrap(spacing: 8, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: actions),
        ],
      ),
    );
  }
}

class SkinChipButton extends StatelessWidget {
  const SkinChipButton({super.key, required this.icon, required this.label, required this.onPressed, this.active = false});
  final IconData icon;
  final String label;
  final VoidCallback? onPressed;
  final bool active;

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        onTap: onPressed,
        child: SkinPanel(
          seed: label.hashCode,
          color: active ? Color.lerp(skin.panel, skin.accent, 0.4) : null,
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(icon, size: 18, color: active ? skin.text : skin.accent),
            const SizedBox(width: 6),
            Text(label, style: TextStyle(fontWeight: FontWeight.w700, color: skin.text)),
          ]),
        ),
      ),
    );
  }
}
