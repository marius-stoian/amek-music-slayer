import 'dart:async';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/lyrics.dart';
import '../../core/models.dart';
import '../../services/library_service.dart';
import '../../services/lyrics_service.dart';
import '../../services/player_service.dart';
import '../../services/settings_service.dart';
import '../skins/skin_widgets.dart';
import '../widgets/common.dart';
import '../widgets/transport.dart';

/// Now playing + lyrics. Every playback control stays on screen while you read.
class LyricsPage extends StatelessWidget {
  const LyricsPage({super.key});

  @override
  Widget build(BuildContext context) {
    final player = context.watch<PlayerService>();
    final settings = context.watch<SettingsService>();
    final lib = context.read<LibraryService>();
    final skin = context.skin;
    final t = player.current;
    final wide = MediaQuery.sizeOf(context).width > 980;
    final art = artProvider(t);

    final header = t == null
        ? Text('Nothing playing', style: TextStyle(fontSize: 22, color: skin.textDim))
        : Row(
            children: [
              ArtThumb(track: t, size: wide ? 72 : 56, radius: 10),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(t.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: wide ? 24 : 19, fontWeight: FontWeight.w900, color: skin.text)),
                    Text([t.artist, if (t.album.isNotEmpty) t.album].join(' · '),
                        maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: skin.textDim)),
                    const SizedBox(height: 4),
                    MetaChips(track: t, dense: true),
                  ],
                ),
              ),
              StarRating(rating: t.rating, size: wide ? 20 : 22, compact: !wide, onChanged: (v) => lib.rate(t, v)),
            ],
          );

    final controls = SkinPanel(
      seed: 5,
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const SeekBar(big: true),
          const SizedBox(height: 4),
          Wrap(
            alignment: WrapAlignment.center,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 14,
            runSpacing: 8,
            children: [
              TransportRow(size: wide ? 50 : 44),
              if (wide) const VolumeControl(width: 140),
            ],
          ),
          const SizedBox(height: 8),
          const ExtraControls(),
        ],
      ),
    );

    final lyricsPanel = Stack(
      children: [
        const Positioned.fill(child: LyricsView()),
        const Positioned(top: 0, right: 0, child: LyricsToolbar()),
      ],
    );

    Widget content;
    if (wide) {
      content = Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            width: 380,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 20, 8, 20),
              child: Column(
                children: [
                  Expanded(
                    child: Center(
                      child: Transform.rotate(
                        angle: -skin.tilt * 0.02,
                        child: Container(
                          decoration: BoxDecoration(
                            border: Border.all(color: skin.panelEdge, width: 3),
                            borderRadius: BorderRadius.circular(16),
                            boxShadow: [
                              BoxShadow(
                                  color: (skin.glow ? skin.accent : Colors.black).withValues(alpha: 0.5),
                                  blurRadius: 30)
                            ],
                          ),
                          child: ArtThumb(track: t, size: 300, radius: 13),
                        ),
                      ),
                    ),
                  ),
                  controls,
                ],
              ),
            ),
          ),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 16, 20, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [header, const SizedBox(height: 8), Expanded(child: lyricsPanel)],
              ),
            ),
          ),
        ],
      );
    } else {
      content = Padding(
        padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [header, const SizedBox(height: 6), Expanded(child: lyricsPanel), controls],
        ),
      );
    }

    return Stack(
      fit: StackFit.expand,
      children: [
        if (settings.artworkBackdrop && art != null)
          Positioned.fill(
            child: ImageFiltered(
              imageFilter: ui.ImageFilter.blur(sigmaX: 40, sigmaY: 40),
              child: Opacity(opacity: 0.45, child: Image(image: art, fit: BoxFit.cover)),
            ),
          ),
        if (settings.artworkBackdrop && art != null)
          Positioned.fill(child: ColoredBox(color: skin.bgBottom.withValues(alpha: 0.35))),
        content,
      ],
    );
  }
}

class LyricsToolbar extends StatelessWidget {
  const LyricsToolbar({super.key});

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<SettingsService>();
    final lyrics = context.watch<LyricsService>();
    final player = context.read<PlayerService>();
    final skin = context.skin;
    final t = player.current;
    final l = lyrics.current;
    return Container(
      decoration: BoxDecoration(
        color: skin.panel.withValues(alpha: 0.75),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: skin.panelEdge.withValues(alpha: 0.4)),
      ),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        IconButton(
          tooltip: 'Smaller text (-)',
          icon: const Icon(Icons.text_decrease_rounded, size: 18),
          onPressed: () => settings.update((s) => s.lyricsFontSize = (s.lyricsFontSize - 2).clamp(14, 72)),
        ),
        IconButton(
          tooltip: 'Bigger text (+)',
          icon: const Icon(Icons.text_increase_rounded, size: 18),
          onPressed: () => settings.update((s) => s.lyricsFontSize = (s.lyricsFontSize + 2).clamp(14, 72)),
        ),
        IconButton(
          tooltip: 'Alignment',
          icon: Icon(
              settings.lyricsAlign == LyricsAlign.left ? Icons.format_align_left_rounded : Icons.format_align_center_rounded,
              size: 18),
          onPressed: () => settings.update((s) =>
              s.lyricsAlign = s.lyricsAlign == LyricsAlign.left ? LyricsAlign.center : LyricsAlign.left),
        ),
        if (l != null && l.synced && t != null) ...[
          IconButton(
            tooltip: 'Lyrics earlier ([)',
            icon: const Icon(Icons.fast_rewind_rounded, size: 18),
            onPressed: () => lyrics.setOffset(t, l.offsetMs + 250),
          ),
          Text('${l.offsetMs >= 0 ? '+' : ''}${(l.offsetMs / 1000).toStringAsFixed(2)}s',
              style: TextStyle(fontSize: 11, color: skin.textDim)),
          IconButton(
            tooltip: 'Lyrics later (])',
            icon: const Icon(Icons.fast_forward_rounded, size: 18),
            onPressed: () => lyrics.setOffset(t, l.offsetMs - 250),
          ),
        ],
        if (t != null)
          PopupMenuButton<String>(
            tooltip: 'Switch lyrics source',
            icon: Badge(
              isLabelVisible: lyrics.alternatives.length > 1,
              label: Text('${lyrics.alternatives.length}'),
              child: const Icon(Icons.swap_horiz_rounded, size: 20),
            ),
            onSelected: (v) {
              if (v == 'auto') {
                lyrics.loadFor(t, force: true);
              } else if (v.startsWith('use:')) {
                lyrics.useAlternative(t, LyricsProvider.values.byName(v.substring(4)));
              } else {
                lyrics.loadFor(t, force: true, only: LyricsProvider.values.byName(v));
              }
            },
            itemBuilder: (_) {
              final cur = l == null ? null : LyricsProvider.byLabel(l.source);
              return [
                if (lyrics.alternatives.isNotEmpty) const PopupMenuItem(enabled: false, child: Text('FOUND FOR THIS SONG')),
                for (final e in lyrics.alternatives.entries)
                  PopupMenuItem(
                    value: 'use:${e.key.name}',
                    child: Text('${e.key.label}${e.value.synced ? ' · synced' : ''}${cur == e.key ? '  ✓' : ''}'),
                  ),
                const PopupMenuDivider(),
                const PopupMenuItem(value: 'auto', child: Text('Search all providers again')),
                for (final prov in LyricsProvider.values)
                  if (!lyrics.alternatives.containsKey(prov))
                    PopupMenuItem(value: prov.name, child: Text('Try ${prov.label} only')),
              ];
            },
          ),
        if (t != null)
          IconButton(
            tooltip: 'Wrong lyrics? Search',
            icon: const Icon(Icons.manage_search_rounded, size: 20),
            onPressed: () => showLyricsSearch(context, t),
          ),
        if (l != null)
          Padding(
            padding: const EdgeInsets.only(right: 10),
            child: Text('${l.source}${l.synced ? ' · synced' : ''}', style: TextStyle(fontSize: 11, color: skin.textDim)),
          ),
      ]),
    );
  }
}

class LyricsView extends StatefulWidget {
  const LyricsView({super.key});

  @override
  State<LyricsView> createState() => _LyricsViewState();
}

class _LyricsViewState extends State<LyricsView> {
  final _scroll = ScrollController();
  List<GlobalKey> _keys = [];
  Lyrics? _for;
  int _active = -1;
  bool _userScrolling = false;
  Timer? _resume;
  PlayerService? _player;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final p = context.read<PlayerService>();
    if (_player != p) {
      _player?.position.removeListener(_tick);
      _player = p..position.addListener(_tick);
    }
  }

  @override
  void dispose() {
    _player?.position.removeListener(_tick);
    _resume?.cancel();
    _scroll.dispose();
    super.dispose();
  }

  void _tick() {
    final l = _for;
    if (l == null || !mounted) return;
    final pos = _player!.position.value;
    if (l.synced) {
      final i = l.indexAt(pos);
      if (i != _active) {
        setState(() => _active = i);
        _follow();
      }
    } else if (!_userScrolling && _scroll.hasClients) {
      // Plain lyrics: drift through the text in step with the song.
      final d = _player!.duration.value.inMilliseconds;
      if (d > 0) {
        final frac = (pos.inMilliseconds / d).clamp(0.0, 1.0);
        final target = _scroll.position.maxScrollExtent * frac;
        if ((target - _scroll.offset).abs() > 2) _scroll.jumpTo(target);
      }
    }
  }

  void _follow({bool force = false}) {
    if ((_userScrolling && !force) || _active < 0 || _active >= _keys.length) return;
    final ctx = _keys[_active].currentContext;
    if (ctx == null) return;
    Scrollable.ensureVisible(ctx,
        alignment: 0.38, duration: const Duration(milliseconds: 420), curve: Curves.easeOutCubic);
  }

  void _onUserScroll() {
    setState(() => _userScrolling = true);
    _resume?.cancel();
    _resume = Timer(const Duration(seconds: 5), () {
      if (!mounted) return;
      setState(() => _userScrolling = false);
      _follow(force: true);
    });
  }

  @override
  Widget build(BuildContext context) {
    final lyrics = context.watch<LyricsService>();
    final settings = context.watch<SettingsService>();
    final player = context.read<PlayerService>();
    final skin = context.skin;
    final t = player.current;
    final l = lyrics.current;

    if (!identical(l, _for)) {
      _for = l;
      _keys = List.generate(l?.lines.length ?? 0, (_) => GlobalKey());
      _active = l?.indexAt(player.position.value) ?? -1;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_scroll.hasClients && _active < 0) _scroll.jumpTo(0);
        _follow(force: true);
      });
    }

    if (t == null) {
      return Center(
          child: Text('Play something and the lyrics show up here.', style: TextStyle(color: skin.textDim, fontSize: 18)));
    }
    if (lyrics.loadingFor == t.id) {
      return Center(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          CircularProgressIndicator(color: skin.accent),
          const SizedBox(height: 12),
          Text('Hunting lyrics across the web…', style: TextStyle(color: skin.textDim)),
        ]),
      );
    }
    if (l == null || l.isEmpty) {
      return Center(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Icon(Icons.lyrics_outlined, size: 56, color: skin.textDim),
          const SizedBox(height: 8),
          Text(lyrics.error ?? 'No lyrics yet', style: TextStyle(color: skin.textDim, fontSize: 16)),
          const SizedBox(height: 12),
          Wrap(spacing: 8, children: [
            SkinChipButton(
                icon: Icons.refresh_rounded,
                label: 'Try again',
                onPressed: () => context.read<LyricsService>().loadFor(t, force: true)),
            SkinChipButton(icon: Icons.manage_search_rounded, label: 'Search', onPressed: () => showLyricsSearch(context, t)),
          ]),
        ]),
      );
    }

    final align = settings.lyricsAlign == LyricsAlign.center ? TextAlign.center : TextAlign.left;
    final cross = settings.lyricsAlign == LyricsAlign.center ? CrossAxisAlignment.center : CrossAxisAlignment.start;
    final fs = settings.lyricsFontSize;

    return GestureDetector(
      // Gestures right on the lyrics: double-tap = play/pause, swipe = skip.
      onDoubleTap: player.playPause,
      onHorizontalDragEnd: (d) {
        final v = d.primaryVelocity ?? 0;
        if (v < -500) player.next();
        if (v > 500) player.previous();
      },
      child: Stack(
        children: [
          NotificationListener<UserScrollNotification>(
            onNotification: (n) {
              _onUserScroll();
              return false;
            },
            child: ShaderMask(
              shaderCallback: (r) => const LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [Colors.transparent, Colors.black, Colors.black, Colors.transparent],
                stops: [0, 0.08, 0.86, 1],
              ).createShader(r),
              blendMode: BlendMode.dstIn,
              child: SingleChildScrollView(
                controller: _scroll,
                padding: EdgeInsets.symmetric(vertical: MediaQuery.sizeOf(context).height * 0.18, horizontal: 8),
                child: Column(
                  crossAxisAlignment: cross,
                  children: [
                    for (var i = 0; i < l.lines.length; i++)
                      _Line(
                        key: _keys[i],
                        line: l.lines[i],
                        index: i,
                        active: l.synced && i == _active,
                        distance: l.synced && _active >= 0 ? (i - _active).abs() : 0,
                        synced: l.synced,
                        lyrics: l,
                        align: align,
                        fontSize: fs,
                        spacing: settings.lyricsSpacing,
                        karaoke: settings.karaokeSweep,
                        dim: settings.dimInactiveLines,
                        onTap: l.synced
                            ? () {
                                player.seek(l.lines[i].time - Duration(milliseconds: l.offsetMs));
                                if (!player.playing) player.playPause();
                                setState(() => _userScrolling = false);
                              }
                            : null,
                      ),
                  ],
                ),
              ),
            ),
          ),
          if (_userScrolling && l.synced)
            Positioned(
              bottom: 8,
              left: 0,
              right: 0,
              child: Center(
                child: SkinChipButton(
                  icon: Icons.my_location_rounded,
                  label: 'Back to now',
                  active: true,
                  onPressed: () {
                    setState(() => _userScrolling = false);
                    _follow(force: true);
                  },
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _Line extends StatelessWidget {
  const _Line({
    super.key,
    required this.line,
    required this.index,
    required this.active,
    required this.distance,
    required this.synced,
    required this.lyrics,
    required this.align,
    required this.fontSize,
    required this.spacing,
    required this.karaoke,
    required this.dim,
    this.onTap,
  });

  final LyricLine line;
  final int index;
  final bool active;
  final int distance;
  final bool synced;
  final Lyrics lyrics;
  final TextAlign align;
  final double fontSize;
  final double spacing;
  final bool karaoke;
  final bool dim;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    final text = line.text.isEmpty ? '♪' : line.text;
    final opacity = !synced || !dim ? 0.9 : (active ? 1.0 : (0.55 - distance * 0.06).clamp(0.22, 0.55));
    final style = TextStyle(
      fontSize: synced && active ? fontSize * 1.08 : fontSize,
      height: 1.25,
      fontWeight: FontWeight.w800,
      color: skin.text.withValues(alpha: opacity),
      shadows: active && skin.glow ? [Shadow(color: skin.accent, blurRadius: 16)] : null,
    );
    Widget w = AnimatedDefaultTextStyle(
      duration: const Duration(milliseconds: 250),
      style: style,
      child: Text(text, textAlign: align),
    );
    if (active && karaoke) {
      final player = context.read<PlayerService>();
      w = ValueListenableBuilder<Duration>(
        valueListenable: player.position,
        builder: (_, pos, child) {
          final p = lyrics.lineProgress(pos, index);
          return ShaderMask(
            blendMode: BlendMode.srcIn,
            shaderCallback: (r) => LinearGradient(
              colors: [skin.accent, skin.accent2, skin.text.withValues(alpha: 0.75)],
              stops: [0, p, (p + 0.02).clamp(0.0, 1.0)],
            ).createShader(r),
            child: child,
          );
        },
        child: Text(text, textAlign: align, style: style.copyWith(color: Colors.white)),
      );
    }
    return MouseRegion(
      cursor: onTap != null ? SystemMouseCursors.click : MouseCursor.defer,
      child: GestureDetector(
        onTap: onTap,
        behavior: HitTestBehavior.opaque,
        child: Padding(padding: EdgeInsets.symmetric(vertical: 6 * spacing, horizontal: 4), child: w),
      ),
    );
  }
}

Future<void> showLyricsSearch(BuildContext context, Track t) async {
  final svc = context.read<LyricsService>();
  final c = TextEditingController(text: '${cleanArtist(t.artist)} ${cleanTitle(t.title)}'.trim());
  List<LyricsCandidate>? results;
  var loading = false;
  String? err;
  await showDialog<void>(
    context: context,
    builder: (ctx) => StatefulBuilder(builder: (ctx, setS) {
      Future<void> run() async {
        setS(() {
          loading = true;
          err = null;
        });
        try {
          results = await svc.searchLrclib(c.text);
        } catch (e) {
          err = '$e';
        }
        setS(() => loading = false);
      }

      if (results == null && !loading && err == null) Future.microtask(run);
      return AlertDialog(
        title: const Text('Find lyrics'),
        content: SizedBox(
          width: 520,
          height: 420,
          child: Column(children: [
            TextField(
              controller: c,
              decoration: InputDecoration(
                hintText: 'Artist and title',
                suffixIcon: IconButton(icon: const Icon(Icons.search_rounded), onPressed: run),
              ),
              onSubmitted: (_) => run(),
            ),
            const SizedBox(height: 8),
            if (loading) const LinearProgressIndicator(),
            if (err != null) Text(err!),
            Expanded(
              child: ListView(
                children: [
                  for (final r in results ?? <LyricsCandidate>[])
                    ListTile(
                      title: Text('${r.artist} — ${r.title}'),
                      subtitle: Text(
                          '${r.album.isEmpty ? '' : '${r.album} · '}${fmt(r.duration)} · ${r.lyrics.synced ? 'synced' : 'plain'}'),
                      trailing: Icon(r.lyrics.synced ? Icons.timer_outlined : Icons.notes_rounded),
                      onTap: () {
                        svc.saveChoice(t, r.lyrics);
                        Navigator.pop(ctx);
                      },
                    ),
                  if (results != null && results!.isEmpty && !loading)
                    const Padding(padding: EdgeInsets.all(16), child: Text('No matches. Try fewer words.')),
                ],
              ),
            ),
          ]),
        ),
        actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Close'))],
      );
    }),
  );
}
