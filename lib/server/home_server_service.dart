import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/models.dart';
import '../services/library_service.dart';
import 'home_server_client.dart';

/// "Home server" source: streams the PC's library to the phone and keeps
/// ratings, play counts, Rank-off results and playlists in sync.
class HomeServerService extends ChangeNotifier {
  HomeServerService(this.library);
  final LibraryService library;

  HomeServerClient? client;
  ServerPairing? pairing;
  StreamQuality quality = StreamQuality.original;
  final Set<String> remoteIds = {};
  String status = 'Not paired';
  bool syncing = false;
  String? serverVersion;
  int? lastSynced;

  /// Connects if needed, then syncs. Returns a short status for a toast.
  Future<String> refresh() async {
    if (pairing == null) return 'Not paired with a home server';
    if (client == null) {
      await reconnect(); // reconnect() syncs on success
    } else {
      await sync();
    }
    return status;
  }
  int _lastStatsSync = 0;

  bool get connected => client != null;

  /// Servers that predate 10-star ratings store 0..5; convert at the edge.
  int _serverScale = 5;
  int _fromServer(int r) => _serverScale >= 10 ? r : (r * 2).clamp(0, 10);
  int _toServer(int r) => _serverScale >= 10 ? r : (r / 2).round();

  Future<void> init() async {
    final p = await SharedPreferences.getInstance();
    final j = p.getString('homeServerPairing');
    quality = StreamQuality.values[p.getInt('homeServerQuality') ?? 0];
    _lastStatsSync = p.getInt('homeServerStatsSync') ?? 0;
    library.statsHook = _pushStats;
    if (j != null) {
      pairing = ServerPairing.fromJson(jsonDecode(j) as Map<String, dynamic>);
      // Connect in the background; the app works offline meanwhile.
      reconnect();
    }
  }

  Future<String?> pair(String link) async {
    final p = ServerPairing.parse(link);
    if (p == null) return 'That is not a pairing link (it starts with amekslayer://pair).';
    pairing = p;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('homeServerPairing', jsonEncode(p.toJson()));
    final ok = await reconnect();
    return ok ? null : 'Paired, but the server did not answer. Is the PC on and on the same network?';
  }

  Future<void> unpair() async {
    client?.close();
    client = null;
    pairing = null;
    status = 'Not paired';
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove('homeServerPairing');
    notifyListeners();
  }

  Future<void> setQuality(StreamQuality q) async {
    quality = q;
    (await SharedPreferences.getInstance()).setInt('homeServerQuality', q.index);
    final c = client;
    if (c != null) {
      for (final id in remoteIds) {
        final t = library.byId(id);
        if (t != null && t.path.startsWith('http')) t.path = c.streamUrl(id, quality: q);
      }
      library.touch();
    }
    notifyListeners();
  }

  Future<bool> reconnect() async {
    final p = pairing;
    if (p == null) return false;
    client?.close();
    client = null;
    status = 'Connecting…';
    notifyListeners();
    // The first try can fail while iOS shows its "find devices on your local
    // network" prompt, so try a few times before giving up.
    for (var attempt = 0; attempt < 3 && client == null; attempt++) {
      if (attempt > 0) await Future<void>.delayed(const Duration(seconds: 3));
      client = await HomeServerClient.connect(p);
    }
    if (client == null) {
      status = 'Offline: could not reach ${p.urls.join(' or ')}. Is the PC on, the server running, and the '
          'phone on the same Wi-Fi? On iPhone, also check Settings › Privacy & Security › Local Network.';
      notifyListeners();
      return false;
    }
    try {
      final ping = await client!.ping();
      _serverScale = (ping['ratingScale'] as num?)?.toInt() ?? 5;
      serverVersion = ping['version'] as String?;
    } catch (_) {}
    status = 'Connected to ${client!.baseUrl}${serverVersion == null ? '' : ' (server v$serverVersion)'}';
    notifyListeners();
    await sync();
    return true;
  }

  Future<void> sync() async {
    final c = client;
    if (c == null || syncing) return;
    syncing = true;
    status = 'Syncing…';
    notifyListeners();
    try {
      final remote = await c.tracks();
      var added = 0;
      for (final r in remote) {
        remoteIds.add(r.id);
        final existing = library.byId(r.id);
        if (existing != null) {
          _mergeStats(existing, r);
          if (existing.path.startsWith('http')) existing.path = c.streamUrl(r.id, quality: quality);
          continue;
        }
        library.addRemote(Track(
          id: r.id,
          path: c.streamUrl(r.id, quality: quality),
          title: r.title.isEmpty ? r.relPath : r.title,
          artist: r.artist.isEmpty ? 'Unknown artist' : r.artist,
          album: r.album,
          durationMs: r.durationMs,
          artPath: r.hasCover ? c.coverUrl(r.id) : null,
          format: r.format,
          sampleRate: r.sampleRate == 0 ? null : r.sampleRate,
          bitrate: r.bitrate == 0 ? null : r.bitrate * 1000, // server sends kbps
          rating: _fromServer(r.rating),
          playCount: r.playCount,
          skipCount: r.skipCount,
          lastPlayed: r.lastPlayed == 0 ? null : r.lastPlayed,
          elo: r.elo,
          battles: r.battles,
          genre: r.genre,
          year: r.year == 0 ? null : r.year,
          addedAt: r.addedAt == 0 ? null : r.addedAt,
        ));
        added++;
      }
      // Stats changed elsewhere since last time.
      final (stats, now) = await c.statsSince(_lastStatsSync);
      stats.forEach((id, s) {
        final t = library.byId(id);
        if (t == null) return;
        final sr = (s['rating'] as num?)?.toInt();
        // An old 5-star server can't hold odd ratings; don't let it round ours away.
        if (sr != null && _toServer(t.rating) != sr) t.rating = _fromServer(sr);
        t.playCount = (s['playCount'] as num?)?.toInt() ?? t.playCount;
        t.skipCount = (s['skipCount'] as num?)?.toInt() ?? t.skipCount;
        t.elo = (s['elo'] as num?)?.toDouble() ?? t.elo;
        t.battles = (s['battles'] as num?)?.toInt() ?? t.battles;
      });
      _lastStatsSync = now;
      (await SharedPreferences.getInstance()).setInt('homeServerStatsSync', now);
      // Playlists: pull ones we don't have, push ours.
      final rp = await c.playlists();
      for (final p in rp) {
        if (!library.playlists.any((x) => x.id == p.id)) {
          library.playlists.add(Playlist(
              id: p.id, name: p.name, trackIds: List.of(p.trackIds), createdAt: p.createdAt, colorValue: p.color == 0 ? 0xFFFF4FA3 : p.color));
        }
      }
      for (final p in library.playlists) {
        await c.savePlaylist(RemotePlaylist(p.id, p.name, p.trackIds, p.createdAt, p.colorValue));
      }
      status = 'Synced ${remote.length} songs${added > 0 ? ' ($added new)' : ''}';
      lastSynced = remote.length;
    } catch (e) {
      status = 'Sync failed: $e';
    } finally {
      // Always show (and save) whatever songs arrived, even if a later step failed.
      library.touch();
      syncing = false;
      notifyListeners();
    }
  }

  void _mergeStats(Track t, RemoteTrack r) {
    if (r.playCount > t.playCount) t.playCount = r.playCount;
    if (r.skipCount > t.skipCount) t.skipCount = r.skipCount;
    if (t.rating == 0 && r.rating > 0) t.rating = _fromServer(r.rating);
    if (r.battles > t.battles) {
      t.battles = r.battles;
      t.elo = r.elo;
    }
  }

  Future<void> _pushStats(Track t, String event) async {
    final c = client;
    if (c == null || !remoteIds.contains(t.id)) return;
    try {
      switch (event) {
        case 'play':
          await c.markPlayed(t.id);
        case 'skip':
          await c.markSkipped(t.id);
        default:
          await c.updateStats(t.id, rating: _toServer(t.rating), elo: t.elo, battles: t.battles);
      }
    } catch (e) {
      debugPrint('home server stats push failed: $e');
    }
  }

  Future<(String, bool)?> lyricsFor(Track t) async {
    final c = client;
    if (c == null || !remoteIds.contains(t.id)) return null;
    try {
      final l = await c.lyrics(t.id);
      return l == null ? null : (l.text, l.synced);
    } catch (_) {
      return null;
    }
  }

  /// Saving a playlist locally also saves it on the server.
  Future<void> pushPlaylist(Playlist p) async {
    final c = client;
    if (c == null) return;
    try {
      await c.savePlaylist(RemotePlaylist(p.id, p.name, p.trackIds, p.createdAt, p.colorValue));
    } catch (_) {}
  }
}
