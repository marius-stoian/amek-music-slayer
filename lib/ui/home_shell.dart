import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../core/version.dart';
import '../services/lyrics_service.dart';
import '../services/player_service.dart';
import '../services/settings_service.dart';
import 'pages/library_page.dart';
import 'pages/lyrics_page.dart';
import 'pages/playlists_page.dart';
import 'pages/rankings_page.dart';
import 'pages/settings_page.dart';
import 'pages/skins_page.dart';
import 'pages/sound_page.dart';
import 'skins/skin_widgets.dart';
import 'widgets/transport.dart';

const _tabIcons = <IconData>[
  Icons.library_music_rounded,
  Icons.queue_music_rounded,
  Icons.emoji_events_rounded,
  Icons.lyrics_rounded,
  Icons.equalizer_rounded,
  Icons.palette_rounded,
  Icons.settings_rounded,
];
const lyricsTab = 3;

class HomeShell extends StatefulWidget {
  const HomeShell({super.key});

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  late int _tab = context.read<SettingsService>().startTab;
  final _focus = FocusNode();

  static const _pages = <Widget>[
    LibraryPage(),
    PlaylistsPage(),
    RankingsPage(),
    LyricsPage(),
    SoundPage(),
    SkinsPage(),
    SettingsPage(),
  ];

  void _go(int i) => setState(() => _tab = i);

  KeyEventResult _onKey(FocusNode node, KeyEvent e) {
    if (e is! KeyDownEvent && e is! KeyRepeatEvent) return KeyEventResult.ignored;
    // Don't steal keys while the user is typing.
    final focused = FocusManager.instance.primaryFocus?.context;
    if (focused != null && focused.findAncestorWidgetOfExactType<EditableText>() != null) {
      return KeyEventResult.ignored;
    }
    final p = context.read<PlayerService>();
    final ctrl = HardwareKeyboard.instance.isControlPressed || HardwareKeyboard.instance.isMetaPressed;
    final k = e.logicalKey;
    final t = p.current;
    if (k == LogicalKeyboardKey.space) {
      p.playPause();
    } else if (k == LogicalKeyboardKey.arrowRight) {
      ctrl ? p.next() : p.seekBy(const Duration(seconds: 5));
    } else if (k == LogicalKeyboardKey.arrowLeft) {
      ctrl ? p.previous() : p.seekBy(const Duration(seconds: -5));
    } else if (k == LogicalKeyboardKey.arrowUp) {
      p.setVolume(p.volume + 5);
    } else if (k == LogicalKeyboardKey.arrowDown) {
      p.setVolume(p.volume - 5);
    } else if (k == LogicalKeyboardKey.keyL) {
      _go(lyricsTab);
    } else if (k == LogicalKeyboardKey.keyS && !ctrl) {
      p.toggleShuffle();
    } else if (k == LogicalKeyboardKey.keyR && !ctrl) {
      p.cycleRepeat();
    } else if (k == LogicalKeyboardKey.keyB) {
      p.setLoopPoint();
    } else if (k == LogicalKeyboardKey.bracketLeft || k == LogicalKeyboardKey.bracketRight) {
      final ly = context.read<LyricsService>();
      final l = ly.current;
      if (t != null && l != null && l.synced) {
        ly.setOffset(t, l.offsetMs + (k == LogicalKeyboardKey.bracketLeft ? 250 : -250));
      }
    } else if (k == LogicalKeyboardKey.equal || k == LogicalKeyboardKey.numpadAdd) {
      context.read<SettingsService>().update((s) => s.lyricsFontSize = (s.lyricsFontSize + 2).clamp(14, 72));
    } else if (k == LogicalKeyboardKey.minus || k == LogicalKeyboardKey.numpadSubtract) {
      context.read<SettingsService>().update((s) => s.lyricsFontSize = (s.lyricsFontSize - 2).clamp(14, 72));
    } else {
      // 1-9 = that many stars, 0 = ten stars, Backspace = clear.
      if (k == LogicalKeyboardKey.backspace || k == LogicalKeyboardKey.delete) {
        if (t != null) p.library.rate(t, 0);
        return KeyEventResult.handled;
      }
      const digits = [
        LogicalKeyboardKey.digit0,
        LogicalKeyboardKey.digit1,
        LogicalKeyboardKey.digit2,
        LogicalKeyboardKey.digit3,
        LogicalKeyboardKey.digit4,
        LogicalKeyboardKey.digit5,
        LogicalKeyboardKey.digit6,
        LogicalKeyboardKey.digit7,
        LogicalKeyboardKey.digit8,
        LogicalKeyboardKey.digit9,
      ];
      final d = digits.indexOf(k);
      if (d >= 0 && t != null) {
        p.library.rate(t, d == 0 ? 10 : d);
      } else {
        return KeyEventResult.ignored;
      }
    }
    return KeyEventResult.handled;
  }

  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    final width = MediaQuery.sizeOf(context).width;
    final wide = width >= 900;
    final onLyrics = _tab == lyricsTab;

    final page = IndexedStack(index: _tab, children: _pages);

    Widget layout;
    if (wide) {
      layout = Stack(
        clipBehavior: Clip.none,
        children: [
          Positioned.fill(
            left: 104,
            child: page,
          ),
          // A crooked "tape spine" nav that hangs off the left edge.
          Positioned(
            left: 10,
            top: 16,
            bottom: onLyrics ? 16 : 150,
            child: Transform.rotate(
              angle: skin.tilt * 0.6 * math.pi / 180,
              child: _NavSpine(tab: _tab, onTap: _go),
            ),
          ),
          if (!onLyrics)
            Positioned(
              left: 120,
              right: 22,
              bottom: 16,
              child: PlayerDeck(wide: true, onOpenLyrics: () => _go(lyricsTab)),
            ),
        ],
      );
    } else {
      layout = Column(
        children: [
          Expanded(
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                Positioned.fill(child: page),
                if (!onLyrics)
                  Positioned(
                    left: 8,
                    right: 8,
                    bottom: 6,
                    child: PlayerDeck(wide: false, onOpenLyrics: () => _go(lyricsTab)),
                  ),
              ],
            ),
          ),
          _BottomNav(tab: _tab, onTap: _go),
        ],
      );
    }

    return Focus(
      focusNode: _focus,
      autofocus: true,
      onKeyEvent: _onKey,
      child: Scaffold(
        backgroundColor: Colors.transparent,
        body: SkinBackground(child: SafeArea(bottom: false, child: layout)),
      ),
    );
  }
}

class _NavSpine extends StatelessWidget {
  const _NavSpine({required this.tab, required this.onTap});
  final int tab;
  final ValueChanged<int> onTap;

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    return SizedBox(
      width: 84,
      child: SkinPanel(
        seed: 7,
        padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 6),
        child: Column(
          children: [
            Text('AMEK',
                style: TextStyle(
                    fontWeight: FontWeight.w900,
                    color: skin.accent,
                    letterSpacing: 3,
                    shadows: skin.glow ? [Shadow(color: skin.accent, blurRadius: 10)] : null)),
            Text('SLAYER', style: TextStyle(fontSize: 10, color: skin.textDim, letterSpacing: 2)),
            Text('v$appVersionShort', style: TextStyle(fontSize: 9, color: skin.textDim)),
            const SizedBox(height: 10),
            Expanded(
              child: SingleChildScrollView(
                child: Column(children: [
                  for (var i = 0; i < _tabIcons.length; i++)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 5),
                      child: Column(children: [
                        SkinButton(
                          icon: _tabIcons[i],
                          size: 46,
                          active: tab == i,
                          primary: tab == i && i == lyricsTab,
                          tooltip: tabNames[i],
                          onPressed: () => onTap(i),
                        ),
                        const SizedBox(height: 2),
                        Text(tabNames[i],
                            style: TextStyle(
                                fontSize: 10,
                                color: tab == i ? skin.accent : skin.textDim,
                                fontWeight: FontWeight.w700)),
                      ]),
                    ),
                ]),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _BottomNav extends StatelessWidget {
  const _BottomNav({required this.tab, required this.onTap});
  final int tab;
  final ValueChanged<int> onTap;

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    return Container(
      decoration: BoxDecoration(
        color: skin.panel,
        border: Border(top: BorderSide(color: skin.panelEdge.withValues(alpha: 0.6), width: 1.5)),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceAround,
            children: [
              for (var i = 0; i < _tabIcons.length; i++)
                InkWell(
                  onTap: () => onTap(i),
                  borderRadius: BorderRadius.circular(12),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
                    child: Column(mainAxisSize: MainAxisSize.min, children: [
                      Icon(_tabIcons[i], color: tab == i ? skin.accent : skin.textDim, size: i == lyricsTab ? 30 : 24),
                      Text(tabNames[i],
                          style: TextStyle(fontSize: 9.5, color: tab == i ? skin.accent : skin.textDim)),
                    ]),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
