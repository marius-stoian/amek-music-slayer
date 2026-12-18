// Quick live check of the lyrics websites: dart run tool/lyrics_probe.dart
import 'package:amek_music_slayer/services/web_lyrics.dart';
import 'package:http/http.dart' as http;

Future<void> main() async {
  final w = WebLyrics(http.Client());
  const songs = [('Bohemian Rhapsody', 'Queen'), ('Smells Like Teen Spirit', 'Nirvana')];
  for (final (title, artist) in songs) {
    final checks = {
      'Genius': () => w.genius(title, artist, null),
      'AZLyrics': () => w.azLyrics(title, artist, null, null),
      'Lyrics.com': () => w.lyricsCom(title, artist, null),
      'SongLyrics': () => w.songLyrics(title, artist, null, null),
    };
    for (final e in checks.entries) {
      final l = await e.value();
      final first = l?.lines.where((x) => x.text.isNotEmpty).take(2).map((x) => x.text).join(' / ');
      print('${e.key.padRight(11)} $artist - $title: ${l == null ? 'NOT FOUND' : '${l.lines.length} lines | $first'}');
    }
  }
}
