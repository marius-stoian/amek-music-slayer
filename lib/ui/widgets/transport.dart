import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/models.dart';
import '../../services/library_service.dart';
import '../../services/player_service.dart';
import '../../services/settings_service.dart';
import '../skins/skin_widgets.dart';
import 'common.dart';

/// Seek bar with A-B loop markers and timestamps.
class SeekBar extends StatefulWidget {
  const SeekBar({super.key, this.big = false});
  final bool big;

  @override
  State<SeekBar> createState() => _SeekBarState();
}

class _SeekBarState extends State<SeekBar> {
  double? _drag;

  @override
  Widget build(BuildContext context) {
    final player = context.watch<PlayerService>();
    final skin = context.skin;
    return ValueListenableBuilder<Duration>(
      valueListenable: player.duration,
      builder: (context, dur, _) => ValueListenableBuilder<Duration>(
        valueListenable: player.position,
        builder: (context, pos, _) {
          final max = math.max(1, dur.inMilliseconds).toDouble();
          final v = (_drag ?? pos.inMilliseconds.toDouble()).clamp(0, max).toDouble();
          final timeStyle = TextStyle(
              color: skin.textDim, fontSize: widget.big ? 13 : 11, fontFeatures: const [FontFeature.tabularFigures()]);
          return Row(
            children: [
              SizedBox(
                  width: widget.big ? 52 : 40,
                  child: Text(fmt(Duration(milliseconds: v.round())), style: timeStyle, textAlign: TextAlign.right)),
              Expanded(
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    if (player.loopA != null)
                      LayoutBuilder(builder: (context, c) {
                        final a = player.loopA!.inMilliseconds / max;
                        final b = (player.loopB?.inMilliseconds ?? player.loopA!.inMilliseconds) / max;
                        const pad = 24.0;
                        final w = c.maxWidth - pad * 2;
                        return Positioned(
                          left: pad + w * a,
                          width: math.max(3, w * (b - a)),
                          height: widget.big ? 14 : 10,
                          child: Container(color: skin.accent2.withValues(alpha: 0.45)),
                        );
                      }),
                    SliderTheme(
                      data: SliderTheme.of(context).copyWith(
                        trackHeight: widget.big ? 6 : 3,
                        thumbShape: RoundSliderThumbShape(enabledThumbRadius: widget.big ? 9 : 6),
                        overlayShape: RoundSliderOverlayShape(overlayRadius: widget.big ? 18 : 12),
                      ),
                      child: Slider(
                        value: v,
                        max: max,
                        onChanged: (x) => setState(() => _drag = x),
                        onChangeEnd: (x) {
                          player.seek(Duration(milliseconds: x.round()));
                          setState(() => _drag = null);
                        },
                      ),
                    ),
                  ],
                ),
              ),
              SizedBox(
                  width: widget.big ? 52 : 40,
                  child: Text('-${fmt(Duration(milliseconds: (max - v).round()))}', style: timeStyle)),
            ],
          );
        },
      ),
    );
  }
}

class TransportRow extends StatelessWidget {
  const TransportRow({super.key, this.size = 44, this.showModes = true});
  final double size;
  final bool showModes;

  @override
  Widget build(BuildContext context) {
    final player = context.watch<PlayerService>();
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (showModes) ...[
          SkinButton(
            icon: Icons.shuffle_rounded,
            size: size * 0.78,
            active: player.shuffle,
            tooltip: 'Shuffle (S)',
            onPressed: player.toggleShuffle,
          ),
          SizedBox(width: size * 0.18),
        ],
        SkinButton(
            icon: Icons.skip_previous_rounded, size: size, tooltip: 'Previous (Ctrl+←)', onPressed: player.previous),
        SizedBox(width: size * 0.18),
        SkinButton(
          icon: player.playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
          size: size * 1.3,
          primary: true,
          tooltip: 'Play / pause (Space)',
          onPressed: player.playPause,
        ),
        SizedBox(width: size * 0.18),
        SkinButton(icon: Icons.skip_next_rounded, size: size, tooltip: 'Next (Ctrl+→)', onPressed: player.next),
        if (showModes) ...[
          SizedBox(width: size * 0.18),
          SkinButton(
            icon: player.repeat == RepeatKind.one ? Icons.repeat_one_rounded : Icons.repeat_rounded,
            size: size * 0.78,
            active: player.repeat != RepeatKind.off,
            tooltip: 'Repeat (R)',
            onPressed: player.cycleRepeat,
          ),
        ],
      ],
    );
  }
}

class VolumeControl extends StatelessWidget {
  const VolumeControl({super.key, this.width = 130});
  final double width;

  @override
  Widget build(BuildContext context) {
    final player = context.watch<PlayerService>();
    final settings = context.read<SettingsService>();
    final maxV = player.sound.volumeBoost ? 150.0 : 100.0;
    return Row(mainAxisSize: MainAxisSize.min, children: [
      IconButton(
        tooltip: 'Mute',
        icon: Icon(player.volume == 0
            ? Icons.volume_off_rounded
            : player.volume < 50
                ? Icons.volume_down_rounded
                : Icons.volume_up_rounded),
        onPressed: () => player.setVolume(player.volume == 0 ? 70 : 0),
      ),
      SizedBox(
        width: width,
        child: Slider(
          value: player.volume.clamp(0, maxV),
          max: maxV,
          onChanged: player.sound.bitPerfect ? null : (v) => player.setVolume(v),
          onChangeEnd: (v) => settings.saveVolume(v),
        ),
      ),
    ]);
  }
}

/// Speed / pitch / A-B / sleep: the "extra" controls, as a compact row of chips.
class ExtraControls extends StatelessWidget {
  const ExtraControls({super.key});

  @override
  Widget build(BuildContext context) {
    final player = context.watch<PlayerService>();
    final skin = context.skin;
    String loopLabel() {
      if (player.loopA == null) return 'A-B';
      if (player.loopB == null) return 'A→?';
      return 'A-B ✓';
    }

    return Wrap(
      spacing: 6,
      runSpacing: 6,
      alignment: WrapAlignment.center,
      children: [
        _Mini(
          label: loopLabel(),
          icon: Icons.repeat_on_rounded,
          active: player.loopA != null,
          tooltip: 'A-B loop (B): tap to set A, again for B, again to clear',
          onTap: player.setLoopPoint,
        ),
        PopupMenuButton<double>(
          tooltip: 'Playback speed',
          onSelected: player.setRate,
          itemBuilder: (_) => [
            for (final r in [0.5, 0.75, 0.9, 1.0, 1.1, 1.25, 1.5, 2.0])
              PopupMenuItem(value: r, child: Text('${r}x${r == player.rate ? '  ✓' : ''}')),
          ],
          child: _Mini(label: '${player.rate}x', icon: Icons.speed_rounded, active: player.rate != 1),
        ),
        PopupMenuButton<double>(
          tooltip: 'Pitch (semitones)',
          onSelected: player.setSemitones,
          itemBuilder: (_) => [
            for (final s in [-5.0, -3.0, -2.0, -1.0, 0.0, 1.0, 2.0, 3.0, 5.0])
              PopupMenuItem(
                  value: s, child: Text('${s > 0 ? '+' : ''}${s.round()} st${s == player.semitones ? '  ✓' : ''}')),
          ],
          child: _Mini(
            label: player.semitones == 0 ? 'Pitch' : '${player.semitones > 0 ? '+' : ''}${player.semitones.round()} st',
            icon: Icons.tune_rounded,
            active: player.semitones != 0,
          ),
        ),
        PopupMenuButton<int>(
          tooltip: 'Sleep timer',
          onSelected: (m) {
            if (m == 0) {
              player.setSleepTimer(null);
            } else if (m == -1) {
              player.setSleepTimer(null, endOfTrack: true);
            } else {
              player.setSleepTimer(Duration(minutes: m));
            }
          },
          itemBuilder: (_) => [
            const PopupMenuItem(value: 0, child: Text('Off')),
            const PopupMenuItem(value: -1, child: Text('End of this song')),
            for (final m in [10, 15, 30, 45, 60, 90]) PopupMenuItem(value: m, child: Text('$m minutes')),
          ],
          child: _Mini(
            label: player.sleepAt != null
                ? '${player.sleepAt!.difference(DateTime.now()).inMinutes + 1}m'
                : player.sleepAtTrackEnd
                    ? 'End'
                    : 'Sleep',
            icon: Icons.bedtime_outlined,
            active: player.sleepAt != null || player.sleepAtTrackEnd,
          ),
        ),
        if (player.current != null)
          _Mini(
            label: 'Info',
            icon: Icons.info_outline_rounded,
            onTap: () => showSongInfo(context, player.current!),
          ),
        if (player.current != null)
          _Mini(
            label: 'Playlist',
            icon: Icons.playlist_add_rounded,
            onTap: () => showAddToPlaylist(context, [player.current!]),
          ),
        if (skin.glow) const SizedBox.shrink(),
      ],
    );
  }
}

class _Mini extends StatelessWidget {
  const _Mini({required this.label, required this.icon, this.active = false, this.onTap, this.tooltip});
  final String label;
  final IconData icon;
  final bool active;
  final VoidCallback? onTap;
  final String? tooltip;

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    final w = Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: active ? skin.accent.withValues(alpha: 0.25) : skin.panel.withValues(alpha: 0.6),
        border: Border.all(color: active ? skin.accent : skin.panelEdge.withValues(alpha: 0.4)),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Icon(icon, size: 15, color: active ? skin.accent : skin.textDim),
        const SizedBox(width: 4),
        Text(label, style: TextStyle(fontSize: 12, color: skin.text, fontWeight: FontWeight.w600)),
      ]),
    );
    final tapped = onTap == null ? w : InkWell(onTap: onTap, borderRadius: BorderRadius.circular(16), child: w);
    return tooltip == null ? tapped : Tooltip(message: tooltip!, child: tapped);
  }
}

/// The floating, skinned, slightly crooked player deck.
class PlayerDeck extends StatelessWidget {
  const PlayerDeck({super.key, required this.onOpenLyrics, required this.wide});
  final VoidCallback onOpenLyrics;
  final bool wide;

  @override
  Widget build(BuildContext context) {
    final player = context.watch<PlayerService>();
    final settings = context.watch<SettingsService>();
    final lib = context.read<LibraryService>();
    final skin = context.skin;
    final t = player.current;
    final title = t == null ? 'AMEK MUSIC SLAYER  ·  press play' : '${t.artist}  —  ${t.title}';

    final art = GestureDetector(
      onTap: onOpenLyrics,
      child: Transform.rotate(
        angle: -skin.tilt * 2 * math.pi / 180,
        child: Container(
          decoration: BoxDecoration(
            boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.5), blurRadius: 14, offset: const Offset(0, 6))],
            border: Border.all(color: skin.panelEdge, width: 2),
            borderRadius: BorderRadius.circular(10),
          ),
          child: ArtThumb(track: t, size: wide ? 86 : 58, radius: 8),
        ),
      ),
    );

    final lcd = SkinLcd(
      text: title.toUpperCase(),
      height: wide ? 34 : 28,
      trailing: ValueListenableBuilder<Duration>(
        valueListenable: player.position,
        builder: (_, p, __) => Text(fmt(p)),
      ),
    );

    Widget body;
    if (wide) {
      body = Row(
        children: [
          const SizedBox(width: 96), // room for the art that hangs off the deck
          Expanded(
            flex: 5,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(children: [
                  Expanded(child: lcd),
                  if (settings.showVisualizer) ...[
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.all(3),
                      decoration: BoxDecoration(color: skin.lcdBg, borderRadius: BorderRadius.circular(6)),
                      child: SkinVisualizer(playing: player.playing, width: 90, height: 28),
                    ),
                  ],
                ]),
                const SeekBar(),
              ],
            ),
          ),
          const SizedBox(width: 12),
          const TransportRow(size: 42),
          const SizedBox(width: 12),
          Column(mainAxisSize: MainAxisSize.min, children: [
            if (t != null) StarRating(rating: t.rating, size: 15, onChanged: (v) => lib.rate(t, v)),
            const VolumeControl(width: 110),
          ]),
          const SizedBox(width: 4),
          SkinButton(icon: Icons.lyrics_rounded, size: 46, tooltip: 'Lyrics (L)', onPressed: onOpenLyrics, active: true),
        ],
      );
    } else {
      body = Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(children: [
            const SizedBox(width: 66),
            Expanded(child: lcd),
            const SizedBox(width: 6),
            SkinButton(icon: Icons.lyrics_rounded, size: 34, onPressed: onOpenLyrics, active: true),
          ]),
          const SeekBar(),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              if (t != null)
                StarRating(rating: t.rating, size: 20, compact: true, onChanged: (v) => lib.rate(t, v))
              else
                const SizedBox(width: 90),
              const TransportRow(size: 34, showModes: false),
              SkinButton(
                icon: player.shuffle ? Icons.shuffle_on_rounded : Icons.shuffle_rounded,
                size: 30,
                active: player.shuffle,
                onPressed: player.toggleShuffle,
              ),
            ],
          ),
        ],
      );
    }

    final tilt = settings.tiltedDeck ? skin.tilt * math.pi / 180 : 0.0;
    return Transform.rotate(
      angle: tilt,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          SkinPanel(
            seed: 99,
            padding: EdgeInsets.fromLTRB(14, wide ? 12 : 10, 14, wide ? 10 : 8),
            child: body,
          ),
          // The album art deliberately breaks out of the deck's outline.
          Positioned(left: wide ? 12 : 8, top: wide ? -30 : -20, child: art),
          if (player.lastError != null)
            Positioned(
              right: 20,
              top: -26,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(color: Colors.red.shade700, borderRadius: BorderRadius.circular(6)),
                child: Text(player.lastError!, style: const TextStyle(color: Colors.white, fontSize: 11)),
              ),
            ),
        ],
      ),
    );
  }
}
