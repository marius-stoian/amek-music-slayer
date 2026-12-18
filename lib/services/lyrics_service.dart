import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;

import '../core/lyrics.dart';
import '../core/models.dart';
import 'web_lyrics.dart';

enum LyricsProvider {
  local('Local files', false),
  homeServer('Home server', true),
  lrclib('LRCLIB', true),
  genius('Genius', true),
  azlyrics('AZLyrics', true),
  lyricsCom('Lyrics.com', true),
  songLyrics('SongLyrics', true),
  lyricsOvh('lyrics.ovh', true);

  const LyricsProvider(this.label, this.online);
  final String label;
  final bool online;

  static LyricsProvider? byLabel(String source) {
    for (final p in values) {
      if (p.label == source) return p;
    }
    if (source.startsWith('Local') || source == 'Embedded') return LyricsProvider.local;
    return null;
  }

  String get description => switch (this) {
        LyricsProvider.local => '.lrc file next to the song, or lyrics inside its tags',
        LyricsProvider.homeServer => 'Lyrics files on your PC, via the home server',
        LyricsProvider.lrclib => 'Large free library of time-synced lyrics',
        LyricsProvider.genius => 'Huge catalogue, plain lyrics',
        LyricsProvider.azlyrics => 'Plain lyrics, needs artist and title',
        LyricsProvider.lyricsCom => 'Plain lyrics with search',
        LyricsProvider.songLyrics => 'Plain lyrics, needs artist and title',
        LyricsProvider.lyricsOvh => 'Plain lyrics, needs the artist name',
      };
}

class LyricsCandidate {
  LyricsCandidate({required this.title, required this.artist, required this.album, required this.duration, required this.lyrics});
  final String title;
  final String artist;
  final String album;
  final Duration duration;
  final Lyrics lyrics;
}

/// Finds lyrics for any track: sidecar .lrc → embedded tags → cache → LRCLIB (synced) → lyrics.ovh (plain).
class LyricsService extends ChangeNotifier {
  LyricsService(this.cacheDir);

  final Directory cacheDir;
  final _client = http.Client();
  late final _web = WebLyrics(_client);
  static const _ua = {'User-Agent': 'AmekMusicSlayer/1.0 (desktop/iOS music player)'};

  /// Lyrics from the home server (sidecar .lrc / embedded on the PC), if any.
  Future<(String, bool)?> Function(Track t)? remoteSource;

  String? loadingFor;
  String? currentId;
  Lyrics? current;
  String? error;

  /// Cache entries older than this (epoch ms) are ignored, which is how
  /// "Clear the lyrics cache" works without deleting any file.
  int cacheEpoch = 0;

  /// Everything every provider found for the current song, to switch between.
  Map<LyricsProvider, Lyrics> alternatives = {};

  File _cacheFile(String id) => File(p.join(cacheDir.path, '$id.json'));

  Future<void> loadFor(Track t, {bool force = false, bool online = true, LyricsProvider? only}) async {
    currentId = t.id;
    current = null;
    error = null;
    if (only == null) alternatives = {};
    loadingFor = t.id;
    notifyListeners();
    try {
      final l = await find(t, force: force, online: online, only: only);
      if (currentId != t.id) return;
      current = l;
      if (l == null) error = only == null ? 'No lyrics found' : 'No lyrics found on ${only.label}';
    } catch (e) {
      if (currentId == t.id) error = 'Lyrics lookup failed: $e';
    } finally {
      if (currentId == t.id) {
        loadingFor = null;
        notifyListeners();
      }
    }
  }

  /// Providers in the order they are tried. Toggle them in Settings.
  final Set<LyricsProvider> enabled = LyricsProvider.values.toSet();

  /// Asks every enabled provider at once. Synced lyrics win; otherwise the
  /// first provider in the list that found something. All results are kept
  /// so you can switch between them.
  Future<Lyrics?> find(Track t, {bool force = false, bool online = true, LyricsProvider? only}) async {
    final cache = _cacheFile(t.id);
    if (!force && only == null && await cache.exists() &&
        (await cache.lastModified()).millisecondsSinceEpoch >= cacheEpoch) {
      try {
        final j = jsonDecode(await cache.readAsString()) as Map<String, dynamic>;
        if (j.containsKey('chosen')) {
          final alts = <LyricsProvider, Lyrics>{};
          (j['alts'] as Map<String, dynamic>? ?? {}).forEach((k, v) {
            final prov = LyricsProvider.values.where((x) => x.name == k).firstOrNull;
            if (prov != null) alts[prov] = Lyrics.fromJson(v as Map<String, dynamic>);
          });
          if (currentId == t.id) alternatives = alts;
          return Lyrics.fromJson(j['chosen'] as Map<String, dynamic>);
        }
        return Lyrics.fromJson(j); // older cache format
      } catch (_) {}
    }
    final provs = [
      for (final prov in LyricsProvider.values)
        if ((only != null ? prov == only : enabled.contains(prov)) && (online || !prov.online)) prov
    ];
    final results = await Future.wait(provs.map((prov) async {
      try {
        final l = await _fetch(prov, t).timeout(const Duration(seconds: 25));
        return (prov, l);
      } catch (e) {
        debugPrint('lyrics ${prov.label}: $e');
        return (prov, null);
      }
    }));
    final found = <LyricsProvider, Lyrics>{
      for (final (prov, l) in results)
        if (l != null && !l.isEmpty) prov: l,
    };
    if (only != null) {
      // Keep what we already had from the other providers.
      found.addAll({...alternatives}..removeWhere((k, _) => found.containsKey(k)));
    }
    if (currentId == t.id) alternatives = found;
    if (found.isEmpty) return null;
    Lyrics? best;
    if (only != null && found[only] != null) {
      best = found[only];
    } else {
      for (final prov in LyricsProvider.values) {
        final l = found[prov];
        if (l != null && l.synced) {
          best = l;
          break;
        }
      }
      best ??= LyricsProvider.values.map((p) => found[p]).firstWhere((l) => l != null);
    }
    return _store(t, best!);
  }

  Future<Lyrics?> _fetch(LyricsProvider prov, Track t) async {
    final title = cleanTitle(t.title);
    final a = cleanArtist(t.artist);
    final artist = a.isEmpty || a == 'Unknown artist' ? null : a;
    final isFile = !t.path.startsWith('http');
    final fileName = isFile
        ? p.basenameWithoutExtension(t.path).replaceAll('_', ' ').replaceFirst(RegExp(r'^\s*\d{1,3}\s*[-.)]?\s*'), '').trim()
        : null;
    final (fArtist, fTitle) = isFile ? guessFromFileName(p.basename(t.path)) : (null, '');
    return switch (prov) {
      LyricsProvider.local => _local(t),
      LyricsProvider.homeServer => _homeServer(t),
      LyricsProvider.lrclib => _lrclib(t),
      LyricsProvider.genius => _web.genius(title, artist, fileName),
      LyricsProvider.azlyrics => _web.azLyrics(title, artist, fArtist, fArtist == null ? null : fTitle),
      LyricsProvider.lyricsCom => _web.lyricsCom(title, artist, fileName),
      LyricsProvider.songLyrics => _web.songLyrics(title, artist, fArtist, fArtist == null ? null : fTitle),
      LyricsProvider.lyricsOvh => _lyricsOvh(t),
    };
  }

  /// Show another provider's lyrics for the current song.
  Future<void> useAlternative(Track t, LyricsProvider prov) async {
    final l = alternatives[prov];
    if (l == null || currentId != t.id) return;
    current = l;
    error = null;
    notifyListeners();
    await _store(t, l);
  }

  Future<Lyrics?> _local(Track t) async {
    if (!t.path.startsWith('http')) {
      final base = p.withoutExtension(t.path);
      for (final ext in ['.lrc', '.LRC', '.txt']) {
        final f = File('$base$ext');
        if (await f.exists()) {
          final text = await f.readAsString();
          final l = looksLikeLrc(text) ? parseLrc(text, source: 'Local .lrc') : Lyrics.plain(text, 'Local file');
          if (!l.isEmpty) return l;
        }
      }
    }
    final emb = t.embeddedLyrics;
    if (emb != null && emb.trim().isNotEmpty) {
      return looksLikeLrc(emb) ? parseLrc(emb, source: 'Embedded') : Lyrics.plain(emb, 'Embedded');
    }
    return null;
  }

  Future<Lyrics?> _homeServer(Track t) async {
    final rs = await remoteSource?.call(t);
    if (rs == null || rs.$1.trim().isEmpty) return null;
    final (text, synced) = rs;
    return synced || looksLikeLrc(text) ? parseLrc(text, source: 'Home server') : Lyrics.plain(text, 'Home server');
  }

  Future<Lyrics> _store(Track t, Lyrics l) async {
    await cacheDir.create(recursive: true);
    final alts = currentId == t.id ? alternatives : <LyricsProvider, Lyrics>{};
    await _cacheFile(t.id).writeAsString(jsonEncode({
      'chosen': l.toJson(),
      'alts': {for (final e in alts.entries) e.key.name: e.value.toJson()},
    }));
    return l;
  }

  Future<void> saveChoice(Track t, Lyrics l) async {
    await _store(t, l);
    if (currentId == t.id) {
      current = l;
      error = null;
      notifyListeners();
    }
  }

  Future<void> setOffset(Track t, int ms) async {
    final l = current;
    if (l == null || currentId != t.id) return;
    current = l.withOffset(ms);
    notifyListeners();
    await _store(t, current!);
  }

  Lyrics? _fromLrclibJson(Map<String, dynamic> j) {
    final synced = j['syncedLyrics'] as String?;
    if (synced != null && synced.trim().isNotEmpty) return parseLrc(synced, source: 'LRCLIB');
    final plain = j['plainLyrics'] as String?;
    if (plain != null && plain.trim().isNotEmpty) return Lyrics.plain(plain, 'LRCLIB');
    if (j['instrumental'] == true) return Lyrics.plain('♪ Instrumental ♪', 'LRCLIB');
    return null;
  }

  static String _norm(String s) => s.toLowerCase().replaceAll(RegExp(r'[^a-z0-9\u00c0-\u024f]+'), '');

  bool _artistMatches(String wanted, String got) {
    final a = _norm(wanted), b = _norm(got);
    return a.isNotEmpty && b.isNotEmpty && (a.contains(b) || b.contains(a));
  }

  /// Best candidate: right artist (when known), closest duration, synced first.
  LyricsCandidate? _pick(List<LyricsCandidate> cs, {String? artist, required int secs, int maxDiff = 20}) {
    var list = cs.where((c) => secs == 0 || c.duration.inSeconds == 0 || (c.duration.inSeconds - secs).abs() <= maxDiff);
    if (artist != null) list = list.where((c) => _artistMatches(artist, c.artist));
    final sorted = list.toList()
      ..sort((a, b) {
        final s = (b.lyrics.synced ? 1 : 0) - (a.lyrics.synced ? 1 : 0);
        if (s != 0) return s;
        return (a.duration.inSeconds - secs).abs().compareTo((b.duration.inSeconds - secs).abs());
      });
    return sorted.isEmpty ? null : sorted.first;
  }

  /// LRCLIB, searched by: song title, then title + artist, then the file name.
  Future<Lyrics?> _lrclib(Track t) async {
    final title = cleanTitle(t.title);
    final rawArtist = cleanArtist(t.artist);
    final artist = rawArtist.isEmpty || rawArtist == 'Unknown artist' ? null : rawArtist;
    final secs = t.durationMs ~/ 1000;
    Lyrics? plain;

    // 1. Song title.
    if (title.isNotEmpty) {
      final c = _pick(await _search({'track_name': title}), artist: artist, secs: secs, maxDiff: artist == null ? 3 : 20);
      if (c != null) {
        if (c.lyrics.synced) return c.lyrics;
        plain ??= c.lyrics;
      }
    }
    // 2. Title + artist.
    if (artist != null && title.isNotEmpty) {
      final r = await _client
          .get(
              Uri.https('lrclib.net', '/api/get', {
                'track_name': title,
                'artist_name': artist,
                if (t.album.isNotEmpty) 'album_name': t.album,
                if (secs > 0) 'duration': '$secs',
              }),
              headers: _ua)
          .timeout(const Duration(seconds: 10));
      if (r.statusCode == 200) {
        final l = _fromLrclibJson(jsonDecode(utf8.decode(r.bodyBytes)) as Map<String, dynamic>);
        if (l != null && l.synced) return l;
        plain ??= l;
      }
      final c = _pick(await _search({'track_name': title, 'artist_name': artist}), secs: secs) ??
          _pick(await _search({'q': '$artist $title'}), artist: artist, secs: secs);
      if (c != null) {
        if (c.lyrics.synced) return c.lyrics;
        plain ??= c.lyrics;
      }
    }
    // 3. File name.
    if (!t.path.startsWith('http')) {
      final file = p
          .basenameWithoutExtension(t.path)
          .replaceAll('_', ' ')
          .replaceFirst(RegExp(r'^\s*\d{1,3}\s*[-.)]?\s*'), '')
          .trim();
      if (file.isNotEmpty && file.toLowerCase() != '$artist $title'.toLowerCase()) {
        final c = _pick(await _search({'q': cleanTitle(file.replaceAll(RegExp(r'\s+-\s+'), ' '))}), secs: secs);
        if (c != null) {
          if (c.lyrics.synced) return c.lyrics;
          plain ??= c.lyrics;
        }
      }
    }
    return plain;
  }

  Future<List<LyricsCandidate>> _search(Map<String, String> q) async {
    try {
      return await _searchQuery(q);
    } catch (e) {
      debugPrint('lrclib search $q: $e');
      return [];
    }
  }

  /// Free-text search, used by the "Fix lyrics" picker too.
  Future<List<LyricsCandidate>> searchLrclib(String query) => _searchQuery({'q': query});

  Future<List<LyricsCandidate>> _searchQuery(Map<String, String> q) async {
    final r = await _client
        .get(Uri.https('lrclib.net', '/api/search', q), headers: _ua)
        .timeout(const Duration(seconds: 12));
    if (r.statusCode != 200) return [];
    final list = jsonDecode(utf8.decode(r.bodyBytes)) as List;
    final out = <LyricsCandidate>[];
    for (final item in list) {
      final j = item as Map<String, dynamic>;
      final l = _fromLrclibJson(j);
      if (l == null) continue;
      out.add(LyricsCandidate(
        title: j['trackName'] as String? ?? '',
        artist: j['artistName'] as String? ?? '',
        album: j['albumName'] as String? ?? '',
        duration: Duration(milliseconds: (((j['duration'] as num?) ?? 0) * 1000).round()),
        lyrics: l,
      ));
    }
    return out;
  }

  Future<Lyrics?> _lyricsOvh(Track t) async {
    var artist = cleanArtist(t.artist);
    var title = cleanTitle(t.title);
    if (artist.isEmpty || artist == 'Unknown artist') {
      // lyrics.ovh needs an artist: try "Artist - Title" from the file name.
      final (a, ti) = guessFromFileName(p.basename(t.path));
      if (a == null) return null;
      artist = cleanArtist(a);
      title = cleanTitle(ti);
    }
    try {
      final uri = Uri.parse(
          'https://api.lyrics.ovh/v1/${Uri.encodeComponent(artist)}/${Uri.encodeComponent(title)}');
      final r = await _client.get(uri, headers: _ua).timeout(const Duration(seconds: 10));
      if (r.statusCode != 200) return null;
      final text = (jsonDecode(utf8.decode(r.bodyBytes)) as Map<String, dynamic>)['lyrics'] as String?;
      if (text == null || text.trim().isEmpty) return null;
      return Lyrics.plain(text, 'lyrics.ovh');
    } catch (_) {
      return null;
    }
  }
}
