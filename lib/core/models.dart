import 'dart:convert';
import 'dart:math' as math;

import 'package:crypto/crypto.dart';

String idForPath(String path) =>
    sha1.convert(utf8.encode(path.toLowerCase())).toString().substring(0, 16);

class Track {
  Track({
    required this.id,
    required this.path,
    required this.title,
    this.artist = 'Unknown artist',
    this.album = '',
    this.durationMs = 0,
    this.artPath,
    this.embeddedLyrics,
    this.format = '',
    this.sampleRate,
    this.bitrate,
    this.rating = 0,
    this.playCount = 0,
    this.skipCount = 0,
    this.lastPlayed,
    this.elo = 1000,
    this.battles = 0,
    this.genre,
    this.year,
    this.bpm,
    this.musicalKey,
    this.camelot,
    this.timeSig,
    this.metaSources,
    this.metaFetchedAt,
    int? addedAt,
  }) : addedAt = addedAt ?? DateTime.now().millisecondsSinceEpoch;

  final String id;
  String path;
  String title;
  String artist;
  String album;
  int durationMs;
  String? artPath;
  String? embeddedLyrics;
  String format;
  int? sampleRate;
  int? bitrate;

  // Ranking data
  int rating; // 0..10 stars
  int playCount;
  int skipCount;
  int? lastPlayed;
  double elo; // head-to-head "Rank-off" score
  int battles;
  final int addedAt;

  // Musical metadata (tags first, then the web)
  String? genre;
  int? year;
  double? bpm;
  String? musicalKey; // e.g. "A minor"
  String? camelot; // e.g. "8A"
  int? timeSig;
  String? metaSources;
  int? metaFetchedAt;

  Duration get duration => Duration(milliseconds: durationMs);

  String get qualityLabel {
    final parts = <String>[];
    if (format.isNotEmpty) parts.add(format.toUpperCase());
    if (sampleRate != null && sampleRate! > 0) {
      parts.add('${(sampleRate! / 1000).toStringAsFixed(sampleRate! % 1000 == 0 ? 0 : 1)} kHz');
    }
    if (bitrate != null && bitrate! > 0) parts.add('${(bitrate! / 1000).round()} kbps');
    return parts.join(' · ');
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'path': path,
        'title': title,
        'artist': artist,
        'album': album,
        'durationMs': durationMs,
        'artPath': artPath,
        'embeddedLyrics': embeddedLyrics,
        'format': format,
        'sampleRate': sampleRate,
        'bitrate': bitrate,
        'rating': rating,
        'playCount': playCount,
        'skipCount': skipCount,
        'lastPlayed': lastPlayed,
        'elo': elo,
        'battles': battles,
        'addedAt': addedAt,
        'genre': genre,
        'year': year,
        'bpm': bpm,
        'musicalKey': musicalKey,
        'camelot': camelot,
        'timeSig': timeSig,
        'metaSources': metaSources,
        'metaFetchedAt': metaFetchedAt,
      };

  factory Track.fromJson(Map<String, dynamic> j) => Track(
        id: j['id'] as String,
        path: j['path'] as String,
        title: j['title'] as String? ?? '',
        artist: j['artist'] as String? ?? 'Unknown artist',
        album: j['album'] as String? ?? '',
        durationMs: (j['durationMs'] as num?)?.toInt() ?? 0,
        artPath: j['artPath'] as String?,
        embeddedLyrics: j['embeddedLyrics'] as String?,
        format: j['format'] as String? ?? '',
        sampleRate: (j['sampleRate'] as num?)?.toInt(),
        bitrate: (j['bitrate'] as num?)?.toInt(),
        rating: (j['rating'] as num?)?.toInt() ?? 0,
        playCount: (j['playCount'] as num?)?.toInt() ?? 0,
        skipCount: (j['skipCount'] as num?)?.toInt() ?? 0,
        lastPlayed: (j['lastPlayed'] as num?)?.toInt(),
        elo: (j['elo'] as num?)?.toDouble() ?? 1000,
        battles: (j['battles'] as num?)?.toInt() ?? 0,
        addedAt: (j['addedAt'] as num?)?.toInt(),
        genre: j['genre'] as String?,
        year: (j['year'] as num?)?.toInt(),
        bpm: (j['bpm'] as num?)?.toDouble(),
        musicalKey: j['musicalKey'] as String?,
        camelot: j['camelot'] as String?,
        timeSig: (j['timeSig'] as num?)?.toInt(),
        metaSources: j['metaSources'] as String?,
        metaFetchedAt: (j['metaFetchedAt'] as num?)?.toInt(),
      );
}

class Playlist {
  Playlist({required this.id, required this.name, List<String>? trackIds, int? createdAt, this.colorValue = 0xFFFF4FA3})
      : trackIds = trackIds ?? [],
        createdAt = createdAt ?? DateTime.now().millisecondsSinceEpoch;

  final String id;
  String name;
  final List<String> trackIds;
  final int createdAt;
  int colorValue;

  Map<String, dynamic> toJson() =>
      {'id': id, 'name': name, 'trackIds': trackIds, 'createdAt': createdAt, 'color': colorValue};

  factory Playlist.fromJson(Map<String, dynamic> j) => Playlist(
        id: j['id'] as String,
        name: j['name'] as String,
        trackIds: (j['trackIds'] as List).cast<String>().toList(),
        createdAt: (j['createdAt'] as num?)?.toInt(),
        colorValue: (j['color'] as num?)?.toInt() ?? 0xFFFF4FA3,
      );
}

/// Ranking math, kept pure so it is easy to test.
class Ranking {
  /// Composite score: stars matter most, then how much you actually play it,
  /// then its head-to-head Rank-off result. Skips pull it down.
  static double score(Track t) {
    final stars = t.rating * 10.0; // 0..100
    final plays = math.log(1 + t.playCount) / math.ln2 * 8; // diminishing returns
    final battle = t.battles == 0 ? 0.0 : (t.elo - 1000) / 10;
    final skips = math.min(30.0, t.skipCount * 2.5);
    return stars + plays + battle - skips;
  }

  /// Elo update for a Rank-off battle. Returns (newWinner, newLoser).
  static (double, double) elo(double winner, double loser, {double k = 32}) {
    final expectedW = 1 / (1 + math.pow(10, (loser - winner) / 400));
    final expectedL = 1 - expectedW;
    return (winner + k * (1 - expectedW), loser + k * (0 - expectedL));
  }
}

enum RepeatKind { off, all, one }
