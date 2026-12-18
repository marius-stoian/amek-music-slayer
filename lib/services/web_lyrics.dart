import 'dart:convert';

import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' as html;
import 'package:http/http.dart' as http;

import '../core/lyrics.dart';

/// Best-effort readers for lyrics websites (plain, unsynced lyrics).
/// Each tries: song title, then title + artist, then the file name, and only
/// accepts a page whose artist matches when the artist is known.
class WebLyrics {
  WebLyrics(this._client);
  final http.Client _client;

  // Lyrics sites block unknown clients, so present as a normal browser.
  static const _headers = {
    'User-Agent':
        'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0 Safari/537.36',
    'Accept': 'text/html,application/xhtml+xml,application/json;q=0.9,*/*;q=0.8',
    'Accept-Language': 'en-US,en;q=0.9',
  };

  Future<String?> _get(Uri uri) async {
    try {
      final r = await _client.get(uri, headers: _headers).timeout(const Duration(seconds: 12));
      if (r.statusCode != 200) return null;
      return utf8.decode(r.bodyBytes, allowMalformed: true);
    } catch (_) {
      return null;
    }
  }

  static String norm(String s) => s.toLowerCase().replaceAll(RegExp(r'[^a-z0-9\u00c0-\u024f]+'), '');

  static bool artistOk(String? wanted, String got) {
    if (wanted == null) return true;
    final a = norm(wanted), b = norm(got);
    return a.isNotEmpty && b.isNotEmpty && (a.contains(b) || b.contains(a));
  }

  static bool titleOk(String wanted, String got) {
    final a = norm(cleanTitle(wanted)), b = norm(cleanTitle(got));
    return a.isNotEmpty && b.isNotEmpty && (a.contains(b) || b.contains(a));
  }

  /// Text of an element with <br> turned into new lines.
  static String textOf(dom.Element e) {
    final buf = StringBuffer();
    void walk(dom.Node n) {
      if (n is dom.Text) {
        buf.write(n.text);
      } else if (n is dom.Element) {
        final tag = n.localName;
        if (tag == 'br') {
          buf.write('\n');
          return;
        }
        if (tag == 'script' || tag == 'style' || n.attributes['data-exclude-from-selection'] == 'true') return;
        for (final c in n.nodes) {
          walk(c);
        }
        if (tag == 'p' || tag == 'div') buf.write('\n');
      }
    }

    walk(e);
    return buf
        .toString()
        .replaceAll('\r', '')
        .split('\n')
        .map((l) => l.trim())
        .join('\n')
        .replaceAll(RegExp(r'\n{3,}'), '\n\n')
        .trim();
  }

  static Lyrics? _plain(String? text, String source) {
    if (text == null) return null;
    final t = text.trim();
    if (t.length < 20) return null;
    return Lyrics.plain(t, source);
  }

  /// The three queries the user wants, in order.
  static List<String> queries(String title, String? artist, String? fileName) => [
        if (title.isNotEmpty) title,
        if (title.isNotEmpty && artist != null) '$title $artist',
        if (fileName != null && fileName.isNotEmpty) fileName,
      ];

  // ---------------- Genius ----------------

  Future<Lyrics?> genius(String title, String? artist, String? fileName) async {
    for (final q in queries(title, artist, fileName)) {
      final body = await _get(Uri.https('genius.com', '/api/search/song', {'q': q, 'per_page': '10'}));
      if (body == null) continue;
      List hits;
      try {
        final j = jsonDecode(body) as Map<String, dynamic>;
        final sections = (j['response']?['sections'] as List?) ?? [];
        hits = sections.isEmpty ? [] : ((sections.first as Map)['hits'] as List? ?? []);
      } catch (_) {
        continue;
      }
      for (final h in hits) {
        final r = (h as Map)['result'] as Map?;
        if (r == null) continue;
        final rArtist = (r['primary_artist'] as Map?)?['name'] as String? ?? r['artist_names'] as String? ?? '';
        final rTitle = r['title'] as String? ?? '';
        final isFile = q == fileName;
        if (!artistOk(artist, rArtist) || (!isFile && !titleOk(title, rTitle))) continue;
        final url = r['url'] as String?;
        if (url == null) continue;
        final page = await _get(Uri.parse(url));
        if (page == null) continue;
        final doc = html.parse(page);
        final parts = doc.querySelectorAll('[data-lyrics-container="true"]').map(textOf).toList();
        // Drop the "Contributors / Translations" header Genius puts in the first block.
        final text = parts.join('\n').replaceFirst(RegExp(r'^[\s\S]*?Lyrics\n(?=\[|\S)'), '');
        final l = _plain(text, 'Genius');
        if (l != null) return l;
      }
    }
    return null;
  }

  // ---------------- Lyrics.com ----------------

  Future<Lyrics?> lyricsCom(String title, String? artist, String? fileName) async {
    for (final q in queries(title, artist, fileName)) {
      final page = await _get(Uri.https('www.lyrics.com', '/serp.php', {'st': q, 'qtype': '1'}));
      if (page == null) continue;
      final doc = html.parse(page);
      for (final row in doc.querySelectorAll('.sec-lyric, .best-matches .bm-case')) {
        final link = row.querySelector('a[href^="/lyric/"], a[href*="/lyric/"]');
        if (link == null) continue;
        final rTitle = link.text.trim();
        final rArtist = row.querySelector('.lyric-meta-album-artist a, .lyric-meta-artists a, .bm-label a')?.text.trim() ?? '';
        final isFile = q == fileName;
        if ((!isFile && !titleOk(title, rTitle)) || (rArtist.isNotEmpty && !artistOk(artist, rArtist))) continue;
        final href = link.attributes['href']!;
        final song = await _get(Uri.parse(href.startsWith('http') ? href : 'https://www.lyrics.com$href'));
        if (song == null) continue;
        final body = html.parse(song).querySelector('#lyric-body-text');
        final l = body == null ? null : _plain(textOf(body), 'Lyrics.com');
        if (l != null) return l;
      }
    }
    return null;
  }

  // ---------------- SongLyrics.com ----------------

  static String _slug(String s) =>
      s.toLowerCase().replaceAll('&', 'and').replaceAll(RegExp(r"['’]"), '').replaceAll(RegExp(r'[^a-z0-9]+'), '-').replaceAll(RegExp(r'^-+|-+$'), '');

  Future<Lyrics?> songLyrics(String title, String? artist, String? fileArtist, String? fileTitle) async {
    final pairs = <(String, String)>[
      if (artist != null && title.isNotEmpty) (artist, title),
      if (fileArtist != null && fileTitle != null) (fileArtist, fileTitle),
    ];
    for (final (a, ti) in pairs) {
      final page = await _get(Uri.parse('https://www.songlyrics.com/${_slug(a)}/${_slug(cleanTitle(ti))}-lyrics/'));
      if (page == null) continue;
      final div = html.parse(page).querySelector('#songLyricsDiv');
      if (div == null) continue;
      final text = textOf(div);
      if (text.toLowerCase().contains('we do not have the lyrics')) continue;
      final l = _plain(text, 'SongLyrics');
      if (l != null) return l;
    }
    return null;
  }

  // ---------------- AZLyrics ----------------

  static String _az(String s) => s.toLowerCase().replaceFirst(RegExp(r'^the\s+'), '').replaceAll(RegExp(r'[^a-z0-9]'), '');

  Future<Lyrics?> azLyrics(String title, String? artist, String? fileArtist, String? fileTitle) async {
    final pairs = <(String, String)>[
      if (artist != null && title.isNotEmpty) (artist, title),
      if (fileArtist != null && fileTitle != null) (fileArtist, fileTitle),
    ];
    for (final (a, ti) in pairs) {
      final page = await _get(Uri.parse('https://www.azlyrics.com/lyrics/${_az(a)}/${_az(cleanTitle(ti))}.html'));
      if (page == null) continue;
      final doc = html.parse(page);
      // The lyrics sit in the first <div> without any attributes in the main column.
      final col = doc.querySelector('.col-xs-12.col-lg-8.text-center') ?? doc.body;
      final div = col?.querySelectorAll('div').firstWhere((d) => d.attributes.isEmpty, orElse: () => dom.Element.tag('x'));
      if (div == null || div.localName == 'x') continue;
      final l = _plain(textOf(div), 'AZLyrics');
      if (l != null) return l;
    }
    return null;
  }
}
