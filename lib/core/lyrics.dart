class LyricLine {
  const LyricLine(this.time, this.text);
  final Duration time;
  final String text;
}

class Lyrics {
  const Lyrics({required this.lines, required this.synced, required this.source, this.offsetMs = 0});

  final List<LyricLine> lines;
  final bool synced;
  final String source;
  final int offsetMs;

  bool get isEmpty => lines.isEmpty;

  Lyrics withOffset(int ms) => Lyrics(lines: lines, synced: synced, source: source, offsetMs: ms);

  /// Index of the line being sung at [position], or -1 before the first line.
  int indexAt(Duration position) {
    if (!synced || lines.isEmpty) return -1;
    final t = position.inMilliseconds + offsetMs;
    var lo = 0, hi = lines.length - 1, ans = -1;
    while (lo <= hi) {
      final mid = (lo + hi) >> 1;
      if (lines[mid].time.inMilliseconds <= t) {
        ans = mid;
        lo = mid + 1;
      } else {
        hi = mid - 1;
      }
    }
    return ans;
  }

  /// 0..1 progress through the current line, for the karaoke sweep.
  double lineProgress(Duration position, int index) {
    if (index < 0 || index >= lines.length) return 0;
    final start = lines[index].time.inMilliseconds;
    final end = index + 1 < lines.length ? lines[index + 1].time.inMilliseconds : start + 4000;
    final t = position.inMilliseconds + offsetMs;
    if (end <= start) return 1;
    return ((t - start) / (end - start)).clamp(0.0, 1.0);
  }

  Map<String, dynamic> toJson() => {
        'synced': synced,
        'source': source,
        'offsetMs': offsetMs,
        'lines': [for (final l in lines) [l.time.inMilliseconds, l.text]],
      };

  factory Lyrics.fromJson(Map<String, dynamic> j) => Lyrics(
        synced: j['synced'] as bool,
        source: j['source'] as String,
        offsetMs: (j['offsetMs'] as num?)?.toInt() ?? 0,
        lines: [
          for (final l in (j['lines'] as List))
            LyricLine(Duration(milliseconds: (l[0] as num).toInt()), l[1] as String)
        ],
      );

  static Lyrics plain(String text, String source) => Lyrics(
        synced: false,
        source: source,
        lines: [for (final l in text.replaceAll('\r', '').split('\n')) LyricLine(Duration.zero, l.trim())],
      );
}

final _timeTag = RegExp(r'\[(\d{1,3}):(\d{1,2})(?:[.:](\d{1,3}))?\]');
final _offsetTag = RegExp(r'^\[offset:\s*([+-]?\d+)\s*\]', caseSensitive: false);

bool looksLikeLrc(String text) => _timeTag.hasMatch(text);

/// Parses LRC text (supports multiple stamps per line, mm:ss.xx / mm:ss:xx and [offset:]).
Lyrics parseLrc(String text, {String source = 'LRC'}) {
  var offset = 0;
  final out = <LyricLine>[];
  for (final raw in text.replaceAll('\r', '').split('\n')) {
    final line = raw.trim();
    final off = _offsetTag.firstMatch(line);
    if (off != null) {
      // LRC offset: positive means lyrics show earlier.
      offset = int.parse(off.group(1)!);
      continue;
    }
    final stamps = _timeTag.allMatches(line).toList();
    if (stamps.isEmpty) continue;
    final body = line.substring(stamps.last.end).trim();
    for (final m in stamps) {
      final min = int.parse(m.group(1)!);
      final sec = int.parse(m.group(2)!);
      final fracStr = m.group(3);
      var ms = 0;
      if (fracStr != null) {
        ms = fracStr.length == 1
            ? int.parse(fracStr) * 100
            : fracStr.length == 2
                ? int.parse(fracStr) * 10
                : int.parse(fracStr);
      }
      out.add(LyricLine(Duration(minutes: min, seconds: sec, milliseconds: ms), body));
    }
  }
  out.sort((a, b) => a.time.compareTo(b.time));
  return Lyrics(lines: out, synced: true, source: source, offsetMs: offset);
}

/// Strips the noise that stops lyric sites from matching a title.
String cleanTitle(String title) {
  var t = title;
  t = t.replaceAll(RegExp(r'\s*[\(\[][^\)\]]*(feat\.?|ft\.?|featuring|remaster|remastered|live|explicit|clean|version|edit|mono|stereo|official|audio|video|lyrics?|hq|hd)[^\)\]]*[\)\]]', caseSensitive: false), '');
  t = t.replaceAll(RegExp(r'\s+-\s+(\d{4}\s+)?remaster(ed)?.*$', caseSensitive: false), '');
  t = t.replaceAll(RegExp(r'\s+(feat\.?|ft\.?)\s+.*$', caseSensitive: false), '');
  return t.replaceAll(RegExp(r'\s+'), ' ').trim();
}

String cleanArtist(String artist) {
  return artist
      .split(RegExp(r'\s*(;|/|,|&| feat\.? | ft\.? | x )\s*', caseSensitive: false))
      .first
      .trim();
}

/// Turns "03 - Artist - Title.flac" into (artist, title).
(String?, String) guessFromFileName(String fileName) {
  var base = fileName.replaceAll(RegExp(r'\.[A-Za-z0-9]{2,5}$'), '');
  base = base.replaceAll('_', ' ');
  base = base.replaceFirst(RegExp(r'^\s*\d{1,3}\s*[-.)]\s*'), '');
  final parts = base.split(RegExp(r'\s+-\s+'));
  if (parts.length >= 2) return (parts.first.trim(), parts.sublist(1).join(' - ').trim());
  return (null, base.trim());
}
