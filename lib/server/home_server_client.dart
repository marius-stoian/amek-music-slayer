// Drop-in client for the Amek Music Slayer home server.
// Copy into the Flutter app (e.g. lib/server/home_server_client.dart).
// Only depends on package:http.
//
// Field names match lib/core/models.dart (Track / Playlist). For a remote
// track, use [HomeServerClient.streamUrl] as Track.path and
// [HomeServerClient.coverUrl] as artPath; media_kit plays them directly.

import 'dart:convert';

import 'package:http/http.dart' as http;

/// Parsed from the QR code: amekslayer://pair?url=...&alt=...&token=...
class ServerPairing {
  final List<String> urls; // first is preferred, others are fallbacks
  final String token;
  const ServerPairing(this.urls, this.token);

  static ServerPairing? parse(String link) {
    final u = Uri.tryParse(link.trim());
    if (u == null || u.scheme != 'amekslayer' || u.host != 'pair') return null;
    final url = u.queryParameters['url'];
    final token = u.queryParameters['token'];
    if (url == null || token == null || token.isEmpty) return null;
    final alt = (u.queryParameters['alt'] ?? '')
        .split(',')
        .where((s) => s.isNotEmpty);
    return ServerPairing([url, ...alt], token);
  }

  Map<String, dynamic> toJson() => {'urls': urls, 'token': token};
  factory ServerPairing.fromJson(Map<String, dynamic> j) =>
      ServerPairing(List<String>.from(j['urls'] as List), j['token'] as String);
}

class RemoteTrack {
  final String id, relPath, title, artist, album, format;
  final String? albumArtist, genre;
  final int durationMs, size, sampleRate, bitDepth, bitrate, channels;
  final int trackNo, discNo, year, addedAt;
  final bool hasCover, embeddedLyrics;
  // user stats (synced)
  final int rating, playCount, skipCount, lastPlayed, battles;
  final double elo;

  RemoteTrack.fromJson(Map<String, dynamic> j)
      : id = j['id'],
        relPath = j['relPath'] ?? '',
        title = j['title'] ?? '',
        artist = j['artist'] ?? '',
        album = j['album'] ?? '',
        albumArtist = j['albumArtist'],
        genre = j['genre'],
        format = j['format'] ?? '',
        durationMs = j['durationMs'] ?? 0,
        size = j['size'] ?? 0,
        sampleRate = j['sampleRate'] ?? 0,
        bitDepth = j['bitDepth'] ?? 0,
        bitrate = j['bitrate'] ?? 0,
        channels = j['channels'] ?? 0,
        trackNo = j['trackNo'] ?? 0,
        discNo = j['discNo'] ?? 0,
        year = j['year'] ?? 0,
        addedAt = j['addedAt'] ?? 0,
        hasCover = j['hasCover'] ?? false,
        embeddedLyrics = j['embeddedLyrics'] ?? false,
        rating = j['rating'] ?? 0,
        playCount = j['playCount'] ?? 0,
        skipCount = j['skipCount'] ?? 0,
        lastPlayed = j['lastPlayed'] ?? 0,
        battles = j['battles'] ?? 0,
        elo = (j['elo'] as num?)?.toDouble() ?? 1000;

  bool get isLossless =>
      const {'flac', 'alac', 'wav', 'aiff', 'aif', 'ape', 'wv', 'dsf', 'dff', 'tta'}
          .contains(format);
  bool get isHiRes => isLossless && (sampleRate > 48000 || bitDepth > 16);
}

class RemotePlaylist {
  final String id, name;
  final List<String> trackIds;
  final int createdAt, updatedAt, color;
  RemotePlaylist(this.id, this.name, this.trackIds, this.createdAt, this.color,
      [this.updatedAt = 0]);
  RemotePlaylist.fromJson(Map<String, dynamic> j)
      : id = j['id'],
        name = j['name'],
        trackIds = List<String>.from(j['trackIds'] ?? const []),
        createdAt = j['createdAt'] ?? 0,
        updatedAt = j['updatedAt'] ?? 0,
        color = j['color'] ?? 0;
  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'trackIds': trackIds,
        'createdAt': createdAt,
        'color': color,
      };
}

class LocalLyrics {
  final String text;
  final bool synced; // true = LRC with [mm:ss.xx] timestamps
  LocalLyrics(this.text, this.synced);
}

/// Streaming quality. original = untouched file (bit-perfect, seekable).
/// flac = lossless re-encode (for odd formats), the rest are lossy for cellular.
enum StreamQuality { original, flac, aac256, aac128, opus160, mp3_320 }

class HomeServerException implements Exception {
  final int status;
  final String message;
  HomeServerException(this.status, this.message);
  @override
  String toString() => 'HomeServerException($status): $message';
}

class HomeServerClient {
  String baseUrl;
  final String token;
  final http.Client _http;
  HomeServerClient(this.baseUrl, this.token, {http.Client? httpClient})
      : _http = httpClient ?? http.Client();

  /// Tries every address from the QR code and returns a client on the first
  /// one that answers (home Wi-Fi first, Tailscale next).
  static Future<HomeServerClient?> connect(ServerPairing p,
      {Duration timeout = const Duration(seconds: 3)}) async {
    for (final url in p.urls) {
      final c = HomeServerClient(url, p.token);
      try {
        await c.ping().timeout(timeout);
        return c;
      } catch (_) {}
    }
    return null;
  }

  Map<String, String> get _headers => {'Authorization': 'Bearer $token'};
  Uri _u(String path, [Map<String, String>? q]) =>
      Uri.parse('$baseUrl$path').replace(queryParameters: q);

  Future<dynamic> _get(String path, [Map<String, String>? q]) async {
    final r = await _http.get(_u(path, q), headers: _headers);
    return _decode(r);
  }

  Future<dynamic> _send(String method, String path, [Object? body]) async {
    final req = http.Request(method, _u(path))
      ..headers.addAll(_headers)
      ..headers['Content-Type'] = 'application/json';
    if (body != null) req.body = jsonEncode(body);
    return _decode(await http.Response.fromStream(await _http.send(req)));
  }

  dynamic _decode(http.Response r) {
    if (r.statusCode >= 400) throw HomeServerException(r.statusCode, r.body);
    if (r.body.isEmpty) return null;
    return jsonDecode(utf8.decode(r.bodyBytes));
  }

  // ---- URLs for media_kit / Image.network (token in query) ----

  String streamUrl(String id, {StreamQuality quality = StreamQuality.original}) {
    final q = <String, String>{'t': token};
    switch (quality) {
      case StreamQuality.original:
        break;
      case StreamQuality.flac:
        q['format'] = 'flac';
      case StreamQuality.aac256:
        q.addAll({'format': 'aac', 'bitrate': '256'});
      case StreamQuality.aac128:
        q.addAll({'format': 'aac', 'bitrate': '128'});
      case StreamQuality.opus160:
        q.addAll({'format': 'opus', 'bitrate': '160'});
      case StreamQuality.mp3_320:
        q.addAll({'format': 'mp3', 'bitrate': '320'});
    }
    return _u('/api/tracks/$id/stream', q).toString();
  }

  /// Transcoded streams can't range-seek; to seek, reopen with startSeconds.
  String transcodedUrlAt(String id, StreamQuality quality, double startSeconds) =>
      '${streamUrl(id, quality: quality)}&start=${startSeconds.toStringAsFixed(3)}';

  String coverUrl(String id) =>
      _u('/api/tracks/$id/cover', {'t': token}).toString();

  // ---- API ----

  Future<Map<String, dynamic>> ping() async =>
      Map<String, dynamic>.from(await _get('/api/ping'));

  Future<List<RemoteTrack>> tracks() async {
    final j = await _get('/api/tracks');
    return (j['tracks'] as List).map((e) => RemoteTrack.fromJson(e)).toList();
  }

  Future<List<RemoteTrack>> search(String q, {int limit = 200}) async {
    final j = await _get('/api/search', {'q': q, 'limit': '$limit'});
    return (j['tracks'] as List).map((e) => RemoteTrack.fromJson(e)).toList();
  }

  /// by: 'elo' | 'rating' | 'plays'
  Future<List<RemoteTrack>> top({String by = 'elo', int limit = 100}) async {
    final j = await _get('/api/top', {'by': by, 'limit': '$limit'});
    return (j['tracks'] as List).map((e) => RemoteTrack.fromJson(e)).toList();
  }

  /// Sidecar .lrc or embedded lyrics from the PC; null when none
  /// (then fall back to LRCLIB / lyrics.ovh).
  Future<LocalLyrics?> lyrics(String id) async {
    final r = await _http.get(_u('/api/tracks/$id/lyrics'), headers: _headers);
    if (r.statusCode == 404) return null;
    if (r.statusCode >= 400) throw HomeServerException(r.statusCode, r.body);
    return LocalLyrics(
        utf8.decode(r.bodyBytes), r.headers['x-lyrics-synced'] == 'true');
  }

  Future<void> markPlayed(String id) => _send('POST', '/api/tracks/$id/played');
  Future<void> markSkipped(String id) => _send('POST', '/api/tracks/$id/skipped');

  /// Patch any of: rating, playCount, skipCount, lastPlayed, elo, battles.
  Future<void> updateStats(String id,
          {int? rating,
          int? playCount,
          int? skipCount,
          int? lastPlayed,
          double? elo,
          int? battles}) =>
      _send('PATCH', '/api/tracks/$id/stats', {
        if (rating != null) 'rating': rating,
        if (playCount != null) 'playCount': playCount,
        if (skipCount != null) 'skipCount': skipCount,
        if (lastPlayed != null) 'lastPlayed': lastPlayed,
        if (elo != null) 'elo': elo,
        if (battles != null) 'battles': battles,
      });

  /// Stats changed since [sinceMs]; returns (stats by track id, server now).
  Future<(Map<String, Map<String, dynamic>>, int)> statsSince(int sinceMs) async {
    final j = await _get('/api/stats', {'since': '$sinceMs'});
    return (
      Map<String, Map<String, dynamic>>.from((j['stats'] as Map)
          .map((k, v) => MapEntry(k as String, Map<String, dynamic>.from(v)))),
      j['now'] as int
    );
  }

  Future<List<RemotePlaylist>> playlists() async {
    final j = await _get('/api/playlists');
    return (j['playlists'] as List).map((e) => RemotePlaylist.fromJson(e)).toList();
  }

  /// Create or replace (keeps the app's own playlist id).
  Future<RemotePlaylist> savePlaylist(RemotePlaylist p) async =>
      RemotePlaylist.fromJson(await _send('PUT', '/api/playlists/${p.id}', p.toJson()));

  Future<void> deletePlaylist(String id) => _send('DELETE', '/api/playlists/$id');

  Future<void> rescan() => _send('POST', '/api/rescan');

  void close() => _http.close();
}
