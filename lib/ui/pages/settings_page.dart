import 'dart:io';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/version.dart';
import '../../server/home_server_client.dart';
import '../../server/home_server_service.dart';
import '../../services/library_service.dart';
import '../../services/lyrics_service.dart';
import '../../services/metadata_service.dart';
import '../../services/settings_service.dart';
import '../skins/skin_widgets.dart';
import '../widgets/common.dart';
import 'library_page.dart' show confirmClearLibrary;

const tabNames = ['Library', 'Playlists', 'Rankings', 'Lyrics', 'Sound', 'Skins', 'Settings'];

class SettingsPage extends StatelessWidget {
  const SettingsPage({super.key});

  @override
  Widget build(BuildContext context) {
    final s = context.watch<SettingsService>();
    final server = context.watch<HomeServerService>();
    final skin = context.skin;

    Widget section(String title, List<Widget> children, int seed) => Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
          child: SkinPanel(
            seed: seed,
            padding: const EdgeInsets.all(14),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(title.toUpperCase(),
                  style: TextStyle(letterSpacing: 2, fontWeight: FontWeight.w900, color: skin.accent, fontSize: 13)),
              ...children,
            ]),
          ),
        );

    SwitchListTile sw(String t, bool v, void Function(SettingsService, bool) set, {String? sub}) => SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(t),
          subtitle: sub == null ? null : Text(sub),
          value: v,
          onChanged: (x) => s.update((st) => set(st, x)),
        );

    return ListView(
      padding: const EdgeInsets.only(bottom: 180),
      children: [
        PageHeader(title: 'Settings', subtitle: 'Amek Music Slayer v$appVersion'),
        section('Lyrics', [
          Row(children: [
            const SizedBox(width: 130, child: Text('Text size')),
            Expanded(
              child: Slider(
                value: s.lyricsFontSize,
                min: 14,
                max: 72,
                onChanged: (v) => s.update((x) => x.lyricsFontSize = v),
              ),
            ),
            Text('${s.lyricsFontSize.round()}'),
          ]),
          Row(children: [
            const SizedBox(width: 130, child: Text('Line spacing')),
            Expanded(
              child: Slider(
                value: s.lyricsSpacing,
                min: 0.4,
                max: 2.5,
                onChanged: (v) => s.update((x) => x.lyricsSpacing = v),
              ),
            ),
          ]),
          Row(children: [
            const SizedBox(width: 130, child: Text('Alignment')),
            SegmentedButton<LyricsAlign>(
              segments: const [
                ButtonSegment(value: LyricsAlign.left, label: Text('Left')),
                ButtonSegment(value: LyricsAlign.center, label: Text('Center')),
              ],
              selected: {s.lyricsAlign},
              onSelectionChanged: (v) => s.update((x) => x.lyricsAlign = v.first),
            ),
          ]),
          sw('Karaoke colour sweep', s.karaokeSweep, (x, v) => x.karaokeSweep = v),
          sw('Fade lines that aren\'t being sung', s.dimInactiveLines, (x, v) => x.dimInactiveLines = v),
          sw('Blurred album art behind lyrics', s.artworkBackdrop, (x, v) => x.artworkBackdrop = v),
          sw('Find lyrics online automatically', s.autoFetchLyrics, (x, v) => x.autoFetchLyrics = v),
          const SizedBox(height: 6),
          Text('Lyrics providers, tried in this order:', style: TextStyle(color: skin.textDim)),
          for (final prov in LyricsProvider.values)
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              dense: true,
              title: Text(prov.label),
              subtitle: Text(prov.description),
              value: !s.disabledLyricsProviders.contains(prov.name),
              onChanged: (on) {
                final ly = context.read<LyricsService>();
                s.update((x) {
                  x.disabledLyricsProviders = [
                    ...x.disabledLyricsProviders.where((n) => n != prov.name),
                    if (!on) prov.name,
                  ];
                });
                on ? ly.enabled.add(prov) : ly.enabled.remove(prov);
              },
            ),
        ], 1),
        section('Song info', [
          sw('Look up genre, year and BPM automatically', s.autoFetchMetadata, (x, v) => x.autoFetchMetadata = v,
              sub: 'From MusicBrainz and Deezer when a song starts'),
          const SizedBox(height: 6),
          TextFormField(
            initialValue: s.getSongBpmKey,
            decoration: const InputDecoration(
              labelText: 'GetSongBPM API key (optional, for musical key)',
              helperText: 'Free at getsongbpm.com/api. Key and BPM data by GetSongBPM.com.',
            ),
            onChanged: (v) {
              s.update((x) => x.getSongBpmKey = v.trim());
              context.read<MetadataService>().getSongBpmKey = v.trim();
            },
          ),
        ], 2),
        section('Home server', [
          const SizedBox(height: 6),
          Text(server.pairing == null
              ? 'Stream your PC\'s music library to this device. On the PC, run the Amek server, then paste the pairing link it shows here (or scan its QR code with your camera and copy the link).'
              : server.status),
          const SizedBox(height: 8),
          Wrap(spacing: 8, runSpacing: 8, children: [
            SkinChipButton(
              icon: Icons.link_rounded,
              label: server.pairing == null ? 'Paste pairing link' : 'Re-pair',
              active: server.pairing == null,
              onPressed: () async {
                final clip = (await Clipboard.getData('text/plain'))?.text ?? '';
                if (!context.mounted) return;
                final link = await promptText(context, 'Pair with home server', 'amekslayer://pair?…',
                    initial: clip.startsWith('amekslayer://') ? clip : '');
                if (link == null) return;
                final err = await server.pair(link);
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(err ?? 'Paired!')));
                }
              },
            ),
            if (server.pairing != null) ...[
              SkinChipButton(
                  icon: Icons.sync_rounded,
                  label: server.syncing ? 'Syncing…' : 'Sync now',
                  onPressed: server.syncing ? null : () => server.connected ? server.sync() : server.reconnect()),
              SkinChipButton(icon: Icons.link_off_rounded, label: 'Unpair', onPressed: server.unpair),
            ],
          ]),
          if (server.pairing != null) ...[
            const SizedBox(height: 8),
            Row(children: [
              const SizedBox(width: 130, child: Text('Stream quality')),
              DropdownButton<StreamQuality>(
                value: server.quality,
                items: const [
                  DropdownMenuItem(value: StreamQuality.original, child: Text('Original (bit-perfect)')),
                  DropdownMenuItem(value: StreamQuality.flac, child: Text('FLAC (lossless)')),
                  DropdownMenuItem(value: StreamQuality.aac256, child: Text('AAC 256 (cellular)')),
                  DropdownMenuItem(value: StreamQuality.opus160, child: Text('Opus 160 (data saver)')),
                  DropdownMenuItem(value: StreamQuality.mp3_320, child: Text('MP3 320')),
                ],
                onChanged: (q) => q == null ? null : server.setQuality(q),
              ),
            ]),
          ],
        ], 3),
        section('Look & layout', [
          sw('Animated backgrounds', s.animateBackground, (x, v) => x.animateBackground = v),
          sw('Spectrum bars on the deck', s.showVisualizer, (x, v) => x.showVisualizer = v,
              sub: 'Decorative: they dance to the play state, not the audio'),
          sw('Crooked deck (follow the skin\'s tilt)', s.tiltedDeck, (x, v) => x.tiltedDeck = v),
          sw('Compact song lists', s.compactLists, (x, v) => x.compactLists = v),
          Row(children: [
            const SizedBox(width: 130, child: Text('Interface size')),
            Expanded(
              child: Slider(
                value: s.uiScale,
                min: 0.8,
                max: 1.5,
                divisions: 14,
                label: '${(s.uiScale * 100).round()}%',
                onChanged: (v) => s.update((x) => x.uiScale = v),
              ),
            ),
            Text('${(s.uiScale * 100).round()}%'),
          ]),
          Row(children: [
            const SizedBox(width: 130, child: Text('Open on')),
            DropdownButton<int>(
              value: s.startTab,
              items: [for (var i = 0; i < tabNames.length; i++) DropdownMenuItem(value: i, child: Text(tabNames[i]))],
              onChanged: (v) => s.update((x) => x.startTab = v ?? 0),
            ),
          ]),
        ], 4),
        if (!Platform.isIOS)
          section('Keyboard', [
            const SizedBox(height: 6),
            for (final (k, v) in const [
              ('Space', 'Play / pause'),
              ('← / →', 'Seek 5 seconds'),
              ('Ctrl + ← / →', 'Previous / next song'),
              ('↑ / ↓', 'Volume'),
              ('1 – 9, 0', 'Rate the playing song (0 = ten stars)'),
              ('Backspace', 'Clear the rating'),
              ('L', 'Open lyrics'),
              ('S / R', 'Shuffle / repeat'),
              ('B', 'Set A-B loop point'),
              ('[ / ]', 'Lyrics earlier / later'),
              ('+ / -', 'Lyrics text size'),
            ])
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 2),
                child: Row(children: [
                  SizedBox(width: 130, child: Text(k, style: TextStyle(fontWeight: FontWeight.w800, color: skin.accent))),
                  Text(v),
                ]),
              ),
          ], 5),
        section('Library', [
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.travel_explore_rounded),
            title: const Text('Look up song info for the whole library'),
            onTap: () => context.read<MetadataService>().fetchMissing(context.read<LibraryService>().tracks),
          ),
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.delete_sweep_rounded),
            title: const Text('Clear the whole library'),
            subtitle: const Text('Music files on disk are not deleted'),
            onTap: () => confirmClearLibrary(context),
          ),
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.cleaning_services_outlined),
            title: const Text('Clear the lyrics cache'),
            subtitle: const Text('Looks every song\'s lyrics up again (no files are deleted)'),
            onTap: () {
              final now = DateTime.now().millisecondsSinceEpoch;
              s.update((x) => x.lyricsCacheEpoch = now);
              context.read<LyricsService>().cacheEpoch = now;
              ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Lyrics cache cleared')));
            },
          ),
        ], 6),
        Padding(
          padding: const EdgeInsets.all(20),
          child: Text(
            'Amek Music Slayer v$appVersion · Lyrics from LRCLIB and lyrics.ovh · Song info from MusicBrainz, Deezer and GetSongBPM.com',
            textAlign: TextAlign.center,
            style: TextStyle(color: skin.textDim, fontSize: 12),
          ),
        ),
      ],
    );
  }
}
