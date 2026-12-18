/// Musical-key helpers shared by the metadata lookup and the UI.
const _majorCamelot = {
  'C': 8, 'G': 9, 'D': 10, 'A': 11, 'E': 12, 'B': 1, 'F#': 2, 'Gb': 2, 'Db': 3, 'C#': 3,
  'Ab': 4, 'G#': 4, 'Eb': 5, 'D#': 5, 'Bb': 6, 'A#': 6, 'F': 7, 'Cb': 1, 'E#': 7,
};
const _minorCamelot = {
  'A': 8, 'E': 9, 'B': 10, 'F#': 11, 'Gb': 11, 'C#': 12, 'Db': 12, 'G#': 1, 'Ab': 1,
  'D#': 2, 'Eb': 2, 'A#': 3, 'Bb': 3, 'F': 4, 'C': 5, 'G': 6, 'D': 7,
};

class MusicalKey {
  const MusicalKey(this.tonic, this.minor);
  final String tonic; // "F#"
  final bool minor;

  String get name => '$tonic ${minor ? 'minor' : 'major'}';
  String? get camelot {
    final n = (minor ? _minorCamelot : _majorCamelot)[tonic];
    return n == null ? null : '$n${minor ? 'A' : 'B'}';
  }
}

/// Parses "Am", "F♯m", "E♭", "C# minor", "Bb major", "Ebm" and friends.
MusicalKey? parseKey(String? raw) {
  if (raw == null) return null;
  var s = raw.trim().replaceAll('♯', '#').replaceAll('♭', 'b');
  if (s.isEmpty) return null;
  final m = RegExp(r'^([A-Ga-g])([#b]?)\s*(m|min|minor|maj|major|M)?$', caseSensitive: true)
      .firstMatch(s.replaceAll(RegExp(r'\s+'), ' ').replaceAll(' ', ''));
  if (m == null) return null;
  final tonic = m.group(1)!.toUpperCase() + (m.group(2) ?? '');
  final q = m.group(3);
  final minor = q != null && (q == 'm' || q.toLowerCase().startsWith('min'));
  return MusicalKey(tonic, minor);
}

/// Sorts keys around the Camelot wheel (1A, 1B, 2A, ...), unknown last.
int camelotSortKey(String? camelot) {
  if (camelot == null) return 999;
  final m = RegExp(r'^(\d{1,2})([AB])$').firstMatch(camelot);
  if (m == null) return 999;
  return int.parse(m.group(1)!) * 2 + (m.group(2) == 'B' ? 1 : 0);
}

/// Keys that mix harmonically with [camelot] (same, ±1, relative major/minor).
Set<String> compatibleKeys(String camelot) {
  final m = RegExp(r'^(\d{1,2})([AB])$').firstMatch(camelot);
  if (m == null) return {};
  final n = int.parse(m.group(1)!);
  final l = m.group(2)!;
  int wrap(int x) => ((x - 1) % 12 + 12) % 12 + 1;
  return {'$n$l', '${wrap(n + 1)}$l', '${wrap(n - 1)}$l', '$n${l == 'A' ? 'B' : 'A'}'};
}
