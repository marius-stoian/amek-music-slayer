import 'package:amek_music_slayer/core/lyrics.dart';
import 'package:amek_music_slayer/core/metadata.dart';
import 'package:amek_music_slayer/core/models.dart';
import 'package:amek_music_slayer/core/sound.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('LRC parsing: multi-stamps, fractions, offset, active line', () {
    final l = parseLrc('[ar:Someone]\n[offset:+500]\n[00:01.5]One\n[00:10.20][00:30.200]Chorus\n[00:20:05]Two');
    expect(l.synced, isTrue);
    expect(l.offsetMs, 500);
    expect(l.lines.map((e) => e.text), ['One', 'Chorus', 'Two', 'Chorus']);
    expect(l.lines.first.time, const Duration(milliseconds: 1500));
    expect(l.lines[2].time, const Duration(seconds: 20, milliseconds: 50));
    // offset +500 means lyrics run 0.5s earlier
    expect(l.indexAt(const Duration(milliseconds: 600)), -1);
    expect(l.indexAt(const Duration(milliseconds: 1000)), 0);
    expect(l.indexAt(const Duration(seconds: 25)), 2);
  });

  test('title cleanup and filename guessing', () {
    expect(cleanTitle('Song Name (feat. X) [Remastered 2011]'), 'Song Name');
    expect(cleanTitle('Song - 2011 Remaster'), 'Song');
    expect(cleanArtist('A & B feat. C'), 'A');
    expect(guessFromFileName('03 - The Band - Great Song.flac'), ('The Band', 'Great Song'));
  });

  test('filter graph: flat is untouched, bit-perfect bypasses everything', () {
    expect(buildFilterGraph(SoundSettings()), '');
    final s = SoundSettings(gains: [6, 0, 0, 0, 0, 0, 0, 0, 0, -3], preamp: -4, mono: true);
    final g = buildFilterGraph(s);
    expect(g, startsWith('lavfi=['));
    expect(g, contains('equalizer=f=31:t=o:w=1:g=6.00'));
    expect(g, contains('equalizer=f=16000:t=o:w=1:g=-3.00'));
    expect(g, contains('volume=-4.00dB'));
    expect(g, contains('alimiter'));
    s.bitPerfect = true;
    expect(buildFilterGraph(s), '');
  });

  test('ranking: stars dominate, Elo is zero-sum', () {
    final loved = Track(id: 'a', path: 'a', title: 'a', rating: 10);
    final played = Track(id: 'b', path: 'b', title: 'b', playCount: 40);
    expect(Ranking.score(loved), greaterThan(Ranking.score(played)));
    final (w, l) = Ranking.elo(1000, 1000);
    expect(w, closeTo(1016, 0.01));
    expect(w + l, closeTo(2000, 0.001));
  });

  test('musical keys and Camelot', () {
    expect(parseKey('Am')!.camelot, '8A');
    expect(parseKey('F♯m')!.name, 'F# minor');
    expect(parseKey('E♭')!.camelot, '5B');
    expect(compatibleKeys('12A'), {'12A', '1A', '11A', '12B'});
  });
}
