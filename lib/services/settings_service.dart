import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/sound.dart';
import '../ui/skins/skin.dart';

enum LyricsAlign { left, center }

/// Every user-tweakable knob, persisted with shared_preferences.
class SettingsService extends ChangeNotifier {
  late SharedPreferences _p;

  String skinId = 'neon_arcade';
  Skin? customSkin;
  bool animateBackground = true;
  bool showVisualizer = true;
  bool tiltedDeck = true;

  // Lyrics view
  double lyricsFontSize = 30;
  double lyricsSpacing = 1.0;
  LyricsAlign lyricsAlign = LyricsAlign.left;
  bool karaokeSweep = true;
  bool artworkBackdrop = true;
  bool autoFetchLyrics = true;
  bool dimInactiveLines = true;
  List<String> disabledLyricsProviders = [];
  int lyricsCacheEpoch = 0;

  // Metadata
  bool autoFetchMetadata = true;
  String getSongBpmKey = '';

  // Layout
  int startTab = 0;
  double uiScale = 1.0;
  bool compactLists = false;

  SoundSettings sound = SoundSettings();
  double volume = 85;

  Skin get skin {
    if (skinId == 'custom' && customSkin != null) return customSkin!;
    return builtInSkins.firstWhere((s) => s.id == skinId, orElse: () => builtInSkins.first);
  }

  Future<void> init() async {
    _p = await SharedPreferences.getInstance();
    skinId = _p.getString('skinId') ?? skinId;
    final cs = _p.getString('customSkin');
    if (cs != null) {
      try {
        customSkin = Skin.fromJson(jsonDecode(cs) as Map<String, dynamic>);
      } catch (_) {}
    }
    animateBackground = _p.getBool('animateBackground') ?? animateBackground;
    showVisualizer = _p.getBool('showVisualizer') ?? showVisualizer;
    tiltedDeck = _p.getBool('tiltedDeck') ?? tiltedDeck;
    lyricsFontSize = _p.getDouble('lyricsFontSize') ?? lyricsFontSize;
    lyricsSpacing = _p.getDouble('lyricsSpacing') ?? lyricsSpacing;
    lyricsAlign = LyricsAlign.values[_p.getInt('lyricsAlign') ?? lyricsAlign.index];
    karaokeSweep = _p.getBool('karaokeSweep') ?? karaokeSweep;
    artworkBackdrop = _p.getBool('artworkBackdrop') ?? artworkBackdrop;
    autoFetchLyrics = _p.getBool('autoFetchLyrics') ?? autoFetchLyrics;
    dimInactiveLines = _p.getBool('dimInactiveLines') ?? dimInactiveLines;
    disabledLyricsProviders = _p.getStringList('disabledLyricsProviders') ?? [];
    lyricsCacheEpoch = _p.getInt('lyricsCacheEpoch') ?? 0;
    autoFetchMetadata = _p.getBool('autoFetchMetadata') ?? autoFetchMetadata;
    getSongBpmKey = _p.getString('getSongBpmKey') ?? '';
    startTab = _p.getInt('startTab') ?? startTab;
    uiScale = _p.getDouble('uiScale') ?? uiScale;
    compactLists = _p.getBool('compactLists') ?? compactLists;
    volume = _p.getDouble('volume') ?? volume;
    final snd = _p.getString('sound');
    if (snd != null) {
      try {
        sound = SoundSettings.fromJson(jsonDecode(snd) as Map<String, dynamic>);
      } catch (_) {}
    }
  }

  void update(void Function(SettingsService s) change) {
    change(this);
    _persist();
    notifyListeners();
  }

  void saveSound() => _p.setString('sound', jsonEncode(sound.toJson()));
  void saveVolume(double v) {
    volume = v;
    _p.setDouble('volume', v);
  }

  void _persist() {
    _p
      ..setString('skinId', skinId)
      ..setBool('animateBackground', animateBackground)
      ..setBool('showVisualizer', showVisualizer)
      ..setBool('tiltedDeck', tiltedDeck)
      ..setDouble('lyricsFontSize', lyricsFontSize)
      ..setDouble('lyricsSpacing', lyricsSpacing)
      ..setInt('lyricsAlign', lyricsAlign.index)
      ..setBool('karaokeSweep', karaokeSweep)
      ..setBool('artworkBackdrop', artworkBackdrop)
      ..setBool('autoFetchLyrics', autoFetchLyrics)
      ..setBool('dimInactiveLines', dimInactiveLines)
      ..setStringList('disabledLyricsProviders', disabledLyricsProviders)
      ..setInt('lyricsCacheEpoch', lyricsCacheEpoch)
      ..setBool('autoFetchMetadata', autoFetchMetadata)
      ..setString('getSongBpmKey', getSongBpmKey)
      ..setInt('startTab', startTab)
      ..setDouble('uiScale', uiScale)
      ..setBool('compactLists', compactLists);
    if (customSkin != null) _p.setString('customSkin', jsonEncode(customSkin!.toJson()));
  }
}
