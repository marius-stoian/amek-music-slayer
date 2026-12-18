import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../core/lyrics.dart';
import '../core/metadata.dart';
import '../core/models.dart';
import 'library_service.dart';

/// Fills in genre, year, BPM, musical key and time signature from the web.
///  * MusicBrainz: genre + year (free, no key, 1 request/second)
///  * Deezer: BPM (free, no key)
///  * GetSongBPM: key, BPM, time signature (free API key, attribution required)
class MetadataService extends ChangeNotifier {
  MetadataService(this.library);
  final LibraryService library;
  final _client = http.Client();
  static const _ua = {
    'User-Agent': 'AmekMusicSlayer/1.0 ( https://github.com/amek-music-slayer )',
    'Accept': 'application/json',
  };

  String getSongBpmKey = '';
  final Set<String> busy = {};
  DateTime _lastMb = DateTime.fromMillisecondsSinceEpoch(0);

  bool isBusy(Track t) => busy.contains(t.id);

  Future<void> fetch(Track t, {bool force = false}) async {
    if (busy.contains(t.id)) return;
    if (!force && t.metaFetchedAt != null) return;
    busy.add(t.id);
    notifyListeners();
    final sources = <String>{};
    final title = cleanTitle(t.title);
    final artist = cleanArtist(t.artist);
    try {
      await Future.wait([
        _musicBrainz(t, title, artist, sources, force),
        _deezer(t, title, artist, sources, force),
        if (getSongBpmKey.trim().isNotEmpty) _getSongBpm(t, title, artist, sources, force),
      ]);
      t.metaFetchedAt = DateTime.now().millisecondsSinceEpoch;
      if (sources.isNotEmpty) t.metaSources = sources.join(', ');
      library.touch();
    } finally {
      busy.remove(t.id);
      notifyListeners();
    }
  }

  Future<void> fetchMissing(List<Track> tracks) async {
    for (final t in tracks.where((t) => t.metaFetchedAt == null)) {
      await fetch(t);
    }
  }

  Future<Map<String, dynamic>?> _getJson(Uri uri) async {
    try {
      final r = await _client.get(uri, headers: _ua).timeout(const Duration(seconds: 12));
      if (r.statusCode != 200) return null;
      final body = jsonDecode(utf8.decode(r.bodyBytes));
      return body is Map<String, dynamic> ? body : null;
    } catch (e) {
      debugPrint('metadata $uri: $e');
      return null;
    }
  }

  Future<void> _musicBrainz(Track t, String title, String artist, Set<String> src, bool force) async {
    // Respect MusicBrainz's one-request-per-second rule.
    final wait = _lastMb.add(const Duration(milliseconds: 1100)).difference(DateTime.now());
    if (!wait.isNegative) await Future<void>.delayed(wait);
    _lastMb = DateTime.now();
    final q = 'recording:"${title.replaceAll('"', '')}"'
        '${artist.isNotEmpty && artist != 'Unknown artist' ? ' AND artist:"${artist.replaceAll('"', '')}"' : ''}';
    final j = await _getJson(Uri.https('musicbrainz.org', '/ws/2/recording', {'query': q, 'fmt': 'json', 'limit': '5'}));
    final recs = (j?['recordings'] as List?)?.cast<Map<String, dynamic>>() ?? [];
    if (recs.isEmpty) return;
    final best = recs.firstWhere((r) => ((r['score'] as num?) ?? 0) >= 80, orElse: () => recs.first);
    if (((best['score'] as num?) ?? 0) < 60) return;
    // Year
    final date = best['first-release-date'] as String?;
    if ((force || t.year == null) && date != null && date.length >= 4) {
      t.year = int.tryParse(date.substring(0, 4)) ?? t.year;
      src.add('MusicBrainz');
    }
    // Genre: look the recording up with genres + tags.
    final id = best['id'] as String?;
    if (id == null || (!force && t.genre != null)) return;
    final w2 = _lastMb.add(const Duration(milliseconds: 1100)).difference(DateTime.now());
    if (!w2.isNegative) await Future<void>.delayed(w2);
    _lastMb = DateTime.now();
    final d = await _getJson(Uri.https('musicbrainz.org', '/ws/2/recording/$id', {'inc': 'genres+tags+artist-credits', 'fmt': 'json'}));
    String? pick(List? xs) {
      final list = (xs ?? []).cast<Map<String, dynamic>>()
        ..sort((a, b) => ((b['count'] as num?) ?? 0).compareTo((a['count'] as num?) ?? 0));
      return list.isEmpty ? null : list.first['name'] as String?;
    }

    var genre = pick(d?['genres'] as List?) ?? pick(d?['tags'] as List?);
    if (genre == null) {
      // fall back to the artist's genres
      final credits = (d?['artist-credit'] as List?)?.cast<Map<String, dynamic>>();
      final String? artistId =
          (credits != null && credits.isNotEmpty) ? ((credits.first['artist'] as Map?)?['id'] as String?) : null;
      if (artistId != null) {
        final w3 = _lastMb.add(const Duration(milliseconds: 1100)).difference(DateTime.now());
        if (!w3.isNegative) await Future<void>.delayed(w3);
        _lastMb = DateTime.now();
        final a = await _getJson(Uri.https('musicbrainz.org', '/ws/2/artist/$artistId', {'inc': 'genres', 'fmt': 'json'}));
        genre = pick(a?['genres'] as List?);
      }
    }
    if (genre != null) {
      t.genre = _titleCase(genre);
      src.add('MusicBrainz');
    }
  }

  Future<void> _deezer(Track t, String title, String artist, Set<String> src, bool force) async {
    final q = artist.isNotEmpty && artist != 'Unknown artist' ? 'artist:"$artist" track:"$title"' : title;
    final s = await _getJson(Uri.https('api.deezer.com', '/search', {'q': q, 'limit': '5'}));
    final hits = (s?['data'] as List?)?.cast<Map<String, dynamic>>() ?? [];
    if (hits.isEmpty) return;
    final secs = t.durationMs ~/ 1000;
    hits.sort((a, b) => (((a['duration'] as num?) ?? 0) - secs).abs().compareTo((((b['duration'] as num?) ?? 0) - secs).abs()));
    final hit = hits.first;
    if (secs > 0 && (((hit['duration'] as num?) ?? 0) - secs).abs() > 15) return;
    final d = await _getJson(Uri.https('api.deezer.com', '/track/${hit['id']}'));
    final bpm = (d?['bpm'] as num?)?.toDouble() ?? 0;
    if (bpm > 0 && (force || t.bpm == null)) {
      t.bpm = double.parse(bpm.toStringAsFixed(1));
      src.add('Deezer');
    }
    if (t.genre == null) {
      final albumId = (d?['album'] as Map?)?['id'];
      if (albumId != null) {
        final a = await _getJson(Uri.https('api.deezer.com', '/album/$albumId'));
        final g = ((a?['genres'] as Map?)?['data'] as List?)?.cast<Map<String, dynamic>>();
        if (g != null && g.isNotEmpty && t.genre == null) {
          t.genre = g.first['name'] as String?;
          src.add('Deezer');
        }
      }
    }
  }

  Future<void> _getSongBpm(Track t, String title, String artist, Set<String> src, bool force) async {
    final lookup = artist.isNotEmpty && artist != 'Unknown artist' ? 'song:$title artist:$artist' : title;
    final j = await _getJson(Uri.https('api.getsong.co', '/search/', {
      'api_key': getSongBpmKey.trim(),
      'type': artist.isNotEmpty && artist != 'Unknown artist' ? 'both' : 'song',
      'lookup': lookup,
      'limit': '5',
    }));
    final list = (j?['search'] is List) ? (j!['search'] as List).cast<Map<String, dynamic>>() : <Map<String, dynamic>>[];
    if (list.isEmpty) return;
    final hit = list.first;
    final tempo = double.tryParse('${hit['tempo'] ?? ''}');
    if (tempo != null && tempo > 0 && (force || t.bpm == null)) t.bpm = tempo;
    final key = parseKey(hit['key_of'] as String?);
    if (key != null) {
      t.musicalKey = key.name;
      t.camelot = (hit['camelot'] as String?)?.isNotEmpty == true ? hit['camelot'] as String : key.camelot;
    }
    final ts = int.tryParse('${hit['time_sig'] ?? ''}');
    if (ts != null && ts > 0) t.timeSig = ts;
    src.add('GetSongBPM');
  }

  String _titleCase(String s) =>
      s.split(' ').map((w) => w.isEmpty ? w : w[0].toUpperCase() + w.substring(1)).join(' ');
}
