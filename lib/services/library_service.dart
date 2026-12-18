import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:audio_metadata_reader/audio_metadata_reader.dart';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../core/lyrics.dart';
import '../core/metadata.dart';
import '../core/models.dart';

/// Every container/codec libmpv + FFmpeg decodes that people keep music in.
const audioExtensions = <String>{
  'mp3', 'flac', 'wav', 'wave', 'aif', 'aiff', 'aifc', 'm4a', 'm4b', 'mp4', 'aac', 'alac',
  'ogg', 'oga', 'opus', 'wma', 'ape', 'wv', 'mpc', 'tta', 'dsf', 'dff', 'caf', 'mka',
  'ac3', 'eac3', 'dts', 'mp2', 'amr', '3gp', 'webm', 'au', 'snd', 'tak', 'shn', 'mid', 'midi', 'spx',
};

bool isAudioFile(String path) =>
    audioExtensions.contains(p.extension(path).replaceFirst('.', '').toLowerCase());

/// Ratings go from 0 to 10 stars.
const maxStars = 10;

enum SortBy { title, artist, album, added, rating, plays, score, bpm, key, genre }

class SmartList {
  const SmartList(this.id, this.name, this.icon);
  final String id;
  final String name;
  final int icon; // codepoint, resolved in UI
}

class LibraryService extends ChangeNotifier {
  final Map<String, Track> _tracks = {};
  final List<Playlist> playlists = [];
  /// Folders the user added. Songs added one by one show up under their own folder.
  final List<String> folders = [];
  late Directory dataDir;
  late Directory artDir;
  late Directory musicDir; // where iOS imports are copied
  Timer? _saveTimer;
  bool loaded = false;
  bool importing = false;
  String importStatus = '';

  /// Called after a rating/play/skip/battle so a home server can mirror it.
  void Function(Track t, String event)? statsHook;
  void Function(Playlist p)? playlistHook;

  List<Track> get tracks => _tracks.values.toList();

  void addRemote(Track t) {
    _restoreStats(t);
    _tracks[t.id] = t;
  }

  /// Ratings, play counts and Rank-off results kept after "Clear library",
  /// so they come back if the same songs are added again.
  final Map<String, Map<String, dynamic>> _savedStats = {};

  void _restoreStats(Track t) {
    final s = _savedStats.remove(t.id);
    if (s == null) return;
    t
      ..rating = (s['rating'] as num?)?.toInt() ?? t.rating
      ..playCount = (s['playCount'] as num?)?.toInt() ?? t.playCount
      ..skipCount = (s['skipCount'] as num?)?.toInt() ?? t.skipCount
      ..lastPlayed = (s['lastPlayed'] as num?)?.toInt() ?? t.lastPlayed
      ..elo = (s['elo'] as num?)?.toDouble() ?? t.elo
      ..battles = (s['battles'] as num?)?.toInt() ?? t.battles;
  }

  /// Empties the library list only. Never deletes any file (music, covers or anything else).
  void clearAll({bool keepStats = true, bool keepPlaylists = false}) {
    if (keepStats) {
      for (final t in _tracks.values) {
        if (t.rating > 0 || t.playCount > 0 || t.skipCount > 0 || t.battles > 0) {
          _savedStats[t.id] = {
            'rating': t.rating,
            'playCount': t.playCount,
            'skipCount': t.skipCount,
            'lastPlayed': t.lastPlayed,
            'elo': t.elo,
            'battles': t.battles,
          };
        }
      }
    } else {
      _savedStats.clear();
    }
    _tracks.clear();
    folders.clear();
    if (!keepPlaylists) playlists.clear();
    touch();
  }
  int get count => _tracks.length;
  Track? byId(String id) => _tracks[id];

  Future<void> init() async {
    dataDir = Directory(p.join((await getApplicationSupportDirectory()).path, 'slayer'));
    artDir = Directory(p.join(dataDir.path, 'art'));
    await artDir.create(recursive: true);
    musicDir = Directory(p.join((await getApplicationDocumentsDirectory()).path,
        Platform.isIOS ? 'Music' : 'AmekMusicSlayer'));
    if (Platform.isIOS) await musicDir.create(recursive: true);
    final f = File(p.join(dataDir.path, 'library.json'));
    if (await f.exists()) {
      try {
        final j = jsonDecode(await f.readAsString()) as Map<String, dynamic>;
        for (final t in (j['tracks'] as List)) {
          final tr = Track.fromJson(t as Map<String, dynamic>);
          _tracks[tr.id] = tr;
        }
        folders.addAll(((j['folders'] as List?) ?? []).cast<String>());
        (j['savedStats'] as Map<String, dynamic>? ?? {})
            .forEach((k, v) => _savedStats[k] = Map<String, dynamic>.from(v as Map));
        if ((j['ratingScale'] as num?) != maxStars) {
          // Upgrade from the old 5-star scale.
          for (final t in _tracks.values) {
            t.rating = (t.rating * 2).clamp(0, maxStars);
          }
          save();
        }
        for (final pl in (j['playlists'] as List? ?? [])) {
          playlists.add(Playlist.fromJson(pl as Map<String, dynamic>));
        }
      } catch (e) {
        debugPrint('library load failed: $e');
      }
    }
    loaded = true;
    notifyListeners();
    if (Platform.isIOS) unawaited(rescanAppFolder());
  }

  void save() {
    _saveTimer?.cancel();
    _saveTimer = Timer(const Duration(milliseconds: 600), () async {
      final f = File(p.join(dataDir.path, 'library.json'));
      final data = jsonEncode({
        'tracks': [for (final t in _tracks.values) t.toJson()],
        'playlists': [for (final pl in playlists) pl.toJson()],
        'folders': folders,
        'ratingScale': maxStars,
        'savedStats': _savedStats,
      });
      await f.writeAsString(data, flush: true);
    });
  }

  void touch() {
    notifyListeners();
    save();
  }

  // ---------- importing ----------

  Future<int> importPaths(List<String> paths, {bool copyIntoApp = false}) async {
    final files = <String>[];
    for (final path in paths) {
      if (await FileSystemEntity.isDirectory(path)) {
        if (!folders.any((f) => p.equals(f, path) || p.isWithin(f, path)) && !p.equals(path, musicDir.path)) {
          folders.removeWhere((f) => p.isWithin(path, f));
          folders.add(path);
        }
        await for (final e in Directory(path).list(recursive: true, followLinks: false)) {
          if (e is File && isAudioFile(e.path)) files.add(e.path);
        }
      } else if (isAudioFile(path)) {
        files.add(path);
      }
    }
    if (files.isEmpty) return 0;
    importing = true;
    var added = 0;
    for (var i = 0; i < files.length; i++) {
      importStatus = 'Reading ${i + 1} of ${files.length}';
      if (i % 5 == 0) notifyListeners();
      var path = files[i];
      if (copyIntoApp && !p.isWithin(musicDir.path, path)) {
        final dest = p.join(musicDir.path, p.basename(path));
        if (!await File(dest).exists()) await File(path).copy(dest);
        path = dest;
      }
      final id = idForPath(path);
      if (_tracks.containsKey(id)) continue;
      final t = await _readTrack(path, id, artDir.path);
      _restoreStats(t);
      _tracks[id] = t;
      added++;
    }
    importing = false;
    importStatus = '';
    touch();
    return added;
  }

  Future<int> rescanAppFolder() => importPaths([musicDir.path]);

  static Future<Track> _readTrack(String path, String id, String artDir) async {
    try {
      return await Isolate.run(() => _readTrackSync(path, id, artDir));
    } catch (_) {
      return _fallbackTrack(path, id);
    }
  }

  static Track _fallbackTrack(String path, String id) {
    final (artist, title) = guessFromFileName(p.basename(path));
    return Track(
      id: id,
      path: path,
      title: title,
      artist: artist ?? 'Unknown artist',
      format: p.extension(path).replaceFirst('.', ''),
    );
  }

  static Track _readTrackSync(String path, String id, String artDir) {
    final m = readMetadata(File(path), getImage: true);
    final (gArtist, gTitle) = guessFromFileName(p.basename(path));
    String? art;
    if (m.pictures.isNotEmpty) {
      final pic = m.pictures.firstWhere((x) => x.pictureType == PictureType.coverFront,
          orElse: () => m.pictures.first);
      final ext = pic.mimetype.contains('png') ? 'png' : 'jpg';
      art = p.join(artDir, '$id.$ext');
      File(art).writeAsBytesSync(pic.bytes);
    } else {
      // folder.jpg / cover.jpg next to the file
      for (final name in ['cover.jpg', 'folder.jpg', 'cover.png', 'front.jpg', 'Folder.jpg', 'Cover.jpg']) {
        final c = File(p.join(p.dirname(path), name));
        if (c.existsSync()) {
          art = c.path;
          break;
        }
      }
    }
    final title = (m.title?.trim().isNotEmpty ?? false) ? m.title!.trim() : gTitle;
    final artist = (m.artist?.trim().isNotEmpty ?? false)
        ? m.artist!.trim()
        : (m.albumArtist?.trim().isNotEmpty ?? false)
            ? m.albumArtist!.trim()
            : (gArtist ?? 'Unknown artist');
    return Track(
      id: id,
      path: path,
      title: title,
      artist: artist,
      album: m.album?.trim() ?? '',
      durationMs: m.duration?.inMilliseconds ?? 0,
      artPath: art,
      embeddedLyrics: (m.lyrics?.trim().isEmpty ?? true) ? null : m.lyrics,
      format: p.extension(path).replaceFirst('.', '').toLowerCase(),
      sampleRate: m.sampleRate,
      bitrate: m.bitrate,
      genre: m.genres.isNotEmpty ? m.genres.first : null,
      year: m.year?.year,
    );
  }

  bool _isLocal(Track t) => !t.path.startsWith('http');

  /// Every folder that holds songs: the ones you added, plus the folders of
  /// songs you added one at a time.
  List<(String, int)> folderSummary() {
    final counts = <String, int>{};
    for (final t in _tracks.values.where(_isLocal)) {
      final root = folders.firstWhere((f) => p.isWithin(f, t.path), orElse: () => p.dirname(t.path));
      counts[root] = (counts[root] ?? 0) + 1;
    }
    for (final f in folders) {
      counts.putIfAbsent(f, () => 0);
    }
    final list = counts.entries.map((e) => (e.key, e.value)).toList()
      ..sort((a, b) => a.$1.toLowerCase().compareTo(b.$1.toLowerCase()));
    return list;
  }

  /// Removes every song inside [folder] from the library (files stay on disk).
  int removeFolder(String folder) {
    final gone = _tracks.values.where((t) => _isLocal(t) && p.isWithin(folder, t.path)).map((t) => t.id).toList();
    for (final id in gone) {
      _tracks.remove(id);
    }
    for (final pl in playlists) {
      pl.trackIds.removeWhere(gone.contains);
    }
    folders.removeWhere((f) => p.equals(f, folder) || p.isWithin(folder, f));
    touch();
    return gone.length;
  }

  /// Picks up new files in the folders you added.
  Future<int> rescanFolders() => importPaths(List.of(folders));

  void remove(Track t) {
    _tracks.remove(t.id);
    for (final pl in playlists) {
      pl.trackIds.remove(t.id);
    }
    touch();
  }

  void updateDuration(Track t, Duration d) {
    if (d.inMilliseconds > 0 && (t.durationMs - d.inMilliseconds).abs() > 1500) {
      t.durationMs = d.inMilliseconds;
      save();
    }
  }

  // ---------- ranking ----------

  void rate(Track t, int stars) {
    t.rating = stars.clamp(0, maxStars);
    touch();
    statsHook?.call(t, 'rating');
  }

  void recordPlay(Track t) {
    t.playCount++;
    t.lastPlayed = DateTime.now().millisecondsSinceEpoch;
    touch();
    statsHook?.call(t, 'play');
  }

  void recordSkip(Track t) {
    t.skipCount++;
    touch();
    statsHook?.call(t, 'skip');
  }

  void recordBattle(Track winner, Track loser) {
    final (w, l) = Ranking.elo(winner.elo, loser.elo);
    winner.elo = w;
    loser.elo = l;
    winner.battles++;
    loser.battles++;
    touch();
    statsHook?.call(winner, 'battle');
    statsHook?.call(loser, 'battle');
  }

  void resetRankings() {
    for (final t in _tracks.values) {
      t
        ..playCount = 0
        ..skipCount = 0
        ..elo = 1000
        ..battles = 0;
    }
    touch();
  }

  List<Track> sorted(SortBy by, {String query = '', bool descending = false}) {
    final q = query.trim().toLowerCase();
    var list = _tracks.values.where((t) {
      if (q.isEmpty) return true;
      return t.title.toLowerCase().contains(q) ||
          t.artist.toLowerCase().contains(q) ||
          t.album.toLowerCase().contains(q) ||
          (t.genre?.toLowerCase().contains(q) ?? false);
    }).toList();
    int cmp(Track a, Track b) {
      switch (by) {
        case SortBy.title:
          return a.title.toLowerCase().compareTo(b.title.toLowerCase());
        case SortBy.artist:
          final c = a.artist.toLowerCase().compareTo(b.artist.toLowerCase());
          return c != 0 ? c : a.album.compareTo(b.album);
        case SortBy.album:
          return a.album.toLowerCase().compareTo(b.album.toLowerCase());
        case SortBy.added:
          return b.addedAt.compareTo(a.addedAt);
        case SortBy.rating:
          return b.rating.compareTo(a.rating);
        case SortBy.plays:
          return b.playCount.compareTo(a.playCount);
        case SortBy.score:
          return Ranking.score(b).compareTo(Ranking.score(a));
        case SortBy.bpm:
          return (a.bpm ?? 9999).compareTo(b.bpm ?? 9999);
        case SortBy.key:
          return camelotSortKey(a.camelot).compareTo(camelotSortKey(b.camelot));
        case SortBy.genre:
          return (a.genre ?? '~').toLowerCase().compareTo((b.genre ?? '~').toLowerCase());
      }
    }

    list.sort(cmp);
    if (descending) list = list.reversed.toList();
    return list;
  }

  List<Track> ranked() => sorted(SortBy.score);

  // ---------- playlists ----------

  static const smartLists = <SmartList>[
    SmartList('smart:top', 'Top Ranked', 0xe838),
    SmartList('smart:5star', 'Top Rated (9-10★)', 0xe8d0),
    SmartList('smart:most', 'Most Played', 0xe03d),
    SmartList('smart:recent', 'Recently Played', 0xe889),
    SmartList('smart:added', 'Recently Added', 0xe03b),
    SmartList('smart:unplayed', 'Never Played', 0xe8f4),
  ];

  List<Track> smart(String id) {
    final all = _tracks.values.toList();
    switch (id) {
      case 'smart:top':
        return ranked().take(50).toList();
      case 'smart:5star':
        return all.where((t) => t.rating >= 9).toList()..sort((a, b) => b.rating.compareTo(a.rating));
      case 'smart:most':
        return (all.where((t) => t.playCount > 0).toList()
              ..sort((a, b) => b.playCount.compareTo(a.playCount)))
            .take(50)
            .toList();
      case 'smart:recent':
        return (all.where((t) => t.lastPlayed != null).toList()
              ..sort((a, b) => b.lastPlayed!.compareTo(a.lastPlayed!)))
            .take(50)
            .toList();
      case 'smart:added':
        return (all..sort((a, b) => b.addedAt.compareTo(a.addedAt))).take(50).toList();
      case 'smart:unplayed':
        return all.where((t) => t.playCount == 0).toList();
    }
    return [];
  }

  List<Track> tracksOf(Playlist pl) =>
      [for (final id in pl.trackIds) if (_tracks[id] != null) _tracks[id]!];

  Playlist createPlaylist(String name, {List<Track> initial = const [], int? color}) {
    final pl = Playlist(
      id: 'pl_${DateTime.now().microsecondsSinceEpoch}',
      name: name.trim().isEmpty ? 'New playlist' : name.trim(),
      trackIds: [for (final t in initial) t.id],
      colorValue: color ?? 0xFFFF4FA3,
    );
    playlists.add(pl);
    touch();
    playlistHook?.call(pl);
    return pl;
  }

  void addToPlaylist(Playlist pl, List<Track> ts) {
    for (final t in ts) {
      if (!pl.trackIds.contains(t.id)) pl.trackIds.add(t.id);
    }
    touch();
    playlistHook?.call(pl);
  }

  void removeFromPlaylist(Playlist pl, int index) {
    pl.trackIds.removeAt(index);
    touch();
    playlistHook?.call(pl);
  }

  /// [newIndex] is the final position (already adjusted for the removed item).
  void reorderPlaylist(Playlist pl, int oldIndex, int newIndex) {
    final id = pl.trackIds.removeAt(oldIndex);
    pl.trackIds.insert(newIndex, id);
    touch();
    playlistHook?.call(pl);
  }

  void renamePlaylist(Playlist pl, String name) {
    pl.name = name;
    touch();
    playlistHook?.call(pl);
  }

  void deletePlaylist(Playlist pl) {
    playlists.remove(pl);
    touch();
  }
}
