import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:media_kit/media_kit.dart' hide Track;

import '../core/models.dart';
import '../core/sound.dart';
import 'library_service.dart';

/// Playback engine on top of libmpv (media_kit). One engine on Windows and iOS,
/// FFmpeg decoders for every common format, and FFmpeg filters for the sound tools.
class PlayerService extends ChangeNotifier {
  PlayerService(this.library);

  final LibraryService library;
  final Player _player = Player(
    configuration: const PlayerConfiguration(
      title: 'Amek Music Slayer',
      pitch: true,
      bufferSize: 64 * 1024 * 1024,
    ),
  );
  final List<StreamSubscription> _subs = [];

  final position = ValueNotifier<Duration>(Duration.zero);
  final duration = ValueNotifier<Duration>(Duration.zero);

  List<Track> _original = [];
  List<Track> queue = [];
  int index = -1;
  bool playing = false;
  bool shuffle = false;
  RepeatKind repeat = RepeatKind.off;
  double volume = 85;
  double rate = 1.0;
  double semitones = 0;
  SoundSettings sound = SoundSettings();
  String? lastError;
  String outputInfo = '';

  // A-B loop
  Duration? loopA;
  Duration? loopB;

  // Sleep timer
  Timer? _sleepTimer;
  DateTime? sleepAt;
  bool sleepAtTrackEnd = false;

  // Play/skip accounting for rankings
  int _listenedMs = 0;
  Duration _lastPos = Duration.zero;
  bool _countedPlay = false;
  bool _advancing = false;

  List<AudioDevice> devices = [];
  AudioDevice? device;

  Track? get current => (index >= 0 && index < queue.length) ? queue[index] : null;

  NativePlayer? get _native => _player.platform is NativePlayer ? _player.platform as NativePlayer : null;

  Future<void> init(SoundSettings saved, {double? savedVolume}) async {
    sound = saved;
    if (savedVolume != null) volume = savedVolume;
    _subs.add(_player.stream.playing.listen((v) {
      playing = v;
      notifyListeners();
    }));
    _subs.add(_player.stream.position.listen(_onPosition));
    _subs.add(_player.stream.duration.listen((d) {
      duration.value = d;
      final t = current;
      if (t != null) library.updateDuration(t, d);
    }));
    _subs.add(_player.stream.completed.listen((done) {
      if (done) _onCompleted();
    }));
    _subs.add(_player.stream.error.listen((e) {
      lastError = e;
      notifyListeners();
    }));
    _subs.add(_player.stream.audioDevices.listen((d) {
      devices = d;
      notifyListeners();
    }));
    _subs.add(_player.stream.audioDevice.listen((d) {
      device = d;
      notifyListeners();
    }));
    _subs.add(_player.stream.audioParams.listen((a) {
      final parts = <String>[
        if (a.format != null) a.format!,
        if (a.sampleRate != null) '${(a.sampleRate! / 1000).toStringAsFixed(1)} kHz',
        if (a.channelCount != null) '${a.channelCount} ch',
      ];
      outputInfo = parts.join(' · ');
      notifyListeners();
    }));
    final n = _native;
    if (n != null) {
      // High-fidelity defaults: keep the source sample rate, decode to float,
      // never cover-art-as-video, generous cache.
      await n.setProperty('audio-display', 'no');
      await n.setProperty('audio-samplerate', '0');
      await n.setProperty('audio-normalize-downmix', 'yes');
      await n.setProperty('volume-max', '150');
      await n.setProperty('audio-pitch-correction', 'yes');
    }
    await _player.setVolume(volume);
    await applySound();
  }

  // ---------------- queue ----------------

  /// Plays [tracks] from [start]. Shuffle stays as the user left it unless
  /// [shuffled] says otherwise (e.g. "Shuffle all").
  Future<void> playList(List<Track> tracks, {int start = 0, bool? shuffled}) async {
    if (tracks.isEmpty) return;
    await _finishAccounting(skipped: true);
    _original = List.of(tracks);
    if (shuffled != null) shuffle = shuffled;
    if (shuffle) {
      final first = tracks[start];
      final rest = List.of(tracks)..removeAt(start);
      rest.shuffle();
      queue = [first, ...rest];
      index = 0;
    } else {
      queue = List.of(tracks);
      index = start;
    }
    await _openCurrent();
  }

  Future<void> playTrack(Track t) => playList([t]);

  void playNext(Track t) {
    if (current == null) {
      playTrack(t);
      return;
    }
    queue.insert(index + 1, t);
    _original.add(t);
    notifyListeners();
  }

  void addToQueue(Track t) {
    if (current == null) {
      playTrack(t);
      return;
    }
    queue.add(t);
    _original.add(t);
    notifyListeners();
  }

  void removeFromQueue(int i) {
    if (i == index || i < 0 || i >= queue.length) return;
    final t = queue.removeAt(i);
    _original.remove(t);
    if (i < index) index--;
    notifyListeners();
  }

  void reorderQueue(int oldIndex, int newIndex) {
    if (newIndex > oldIndex) newIndex--;
    final cur = current;
    final t = queue.removeAt(oldIndex);
    queue.insert(newIndex, t);
    index = cur == null ? index : queue.indexOf(cur);
    notifyListeners();
  }

  Future<void> jumpTo(int i) async {
    if (i < 0 || i >= queue.length) return;
    await _finishAccounting(skipped: true);
    index = i;
    await _openCurrent();
  }

  Future<void> _openCurrent() async {
    final t = current;
    if (t == null) return;
    loopA = null;
    loopB = null;
    _listenedMs = 0;
    _lastPos = Duration.zero;
    _countedPlay = false;
    lastError = null;
    position.value = Duration.zero;
    duration.value = t.duration;
    notifyListeners();
    final uri = t.path.startsWith('http') ? t.path : Uri.file(t.path).toString();
    await _player.open(Media(uri), play: true);
  }

  // ---------------- transport ----------------

  Future<void> playPause() async {
    if (current == null) {
      final all = library.sorted(SortBy.artist);
      if (all.isNotEmpty) await playList(all);
      return;
    }
    await _player.playOrPause();
  }

  Future<void> next() async {
    if (queue.isEmpty) return;
    await _finishAccounting(skipped: true);
    if (index + 1 < queue.length) {
      index++;
    } else if (repeat == RepeatKind.all || repeat == RepeatKind.one) {
      index = 0;
    } else {
      return;
    }
    await _openCurrent();
  }

  Future<void> previous() async {
    if (queue.isEmpty) return;
    if (position.value > const Duration(seconds: 3) || index == 0) {
      await seek(Duration.zero);
      return;
    }
    await _finishAccounting(skipped: true);
    index--;
    await _openCurrent();
  }

  /// Stops playback and empties the queue.
  Future<void> stop() async {
    await _finishAccounting(skipped: true);
    await _player.stop();
    queue = [];
    _original = [];
    index = -1;
    position.value = Duration.zero;
    duration.value = Duration.zero;
    notifyListeners();
  }

  Future<void> seek(Duration d) async {
    final max = duration.value;
    var target = d < Duration.zero ? Duration.zero : d;
    if (max > Duration.zero && target > max) target = max - const Duration(milliseconds: 200);
    _lastPos = target;
    position.value = target;
    await _player.seek(target);
  }

  Future<void> seekBy(Duration delta) => seek(position.value + delta);

  Future<void> setVolume(double v) async {
    final maxV = sound.volumeBoost ? 150.0 : 100.0;
    volume = v.clamp(0, maxV).toDouble();
    if (sound.bitPerfect) volume = 100;
    await _player.setVolume(volume);
    notifyListeners();
  }

  Future<void> setRate(double r) async {
    rate = double.parse(r.clamp(0.25, 3.0).toStringAsFixed(2));
    await _player.setRate(rate);
    notifyListeners();
  }

  Future<void> setSemitones(double s) async {
    semitones = s.clamp(-12, 12).roundToDouble();
    await _player.setPitch(math.pow(2, semitones / 12).toDouble());
    notifyListeners();
  }

  void toggleShuffle() {
    shuffle = !shuffle;
    final cur = current;
    if (shuffle) {
      final rest = List.of(_original)..remove(cur);
      rest.shuffle();
      queue = [if (cur != null) cur, ...rest];
      index = cur == null ? -1 : 0;
    } else {
      queue = List.of(_original);
      index = cur == null ? -1 : queue.indexOf(cur);
    }
    notifyListeners();
  }

  void cycleRepeat() {
    repeat = RepeatKind.values[(repeat.index + 1) % RepeatKind.values.length];
    notifyListeners();
  }

  void setLoopPoint() {
    if (loopA == null) {
      loopA = position.value;
    } else if (loopB == null) {
      final p = position.value;
      if (p > loopA!) {
        loopB = p;
      } else {
        loopA = p;
      }
    } else {
      loopA = null;
      loopB = null;
    }
    notifyListeners();
  }

  void clearLoop() {
    loopA = null;
    loopB = null;
    notifyListeners();
  }

  // ---------------- sleep timer ----------------

  void setSleepTimer(Duration? d, {bool endOfTrack = false}) {
    _sleepTimer?.cancel();
    sleepAt = null;
    sleepAtTrackEnd = endOfTrack;
    if (d != null) {
      sleepAt = DateTime.now().add(d);
      _sleepTimer = Timer(d, () async {
        await _player.pause();
        sleepAt = null;
        notifyListeners();
      });
    }
    notifyListeners();
  }

  // ---------------- sound ----------------

  Future<void> applySound() async {
    final n = _native;
    if (n == null) return;
    final graph = buildFilterGraph(sound);
    try {
      await n.setProperty('af', graph);
    } catch (e) {
      lastError = 'Sound filter error: $e';
    }
    await n.setProperty('replaygain', sound.bitPerfect ? 'no' : sound.replayGain == 'off' ? 'no' : sound.replayGain);
    if (Platform.isWindows || Platform.isMacOS || Platform.isIOS) {
      await n.setProperty('audio-exclusive', sound.exclusive ? 'yes' : 'no');
    }
    if (sound.bitPerfect) {
      await _player.setVolume(100);
      volume = 100;
      if (rate != 1) await setRate(1);
      if (semitones != 0) await setSemitones(0);
    } else if (!sound.volumeBoost && volume > 100) {
      await setVolume(100);
    }
    notifyListeners();
  }

  Future<void> setDevice(AudioDevice d) async {
    await _player.setAudioDevice(d);
  }

  // ---------------- internals ----------------

  void _onPosition(Duration p) {
    final delta = p - _lastPos;
    if (delta > Duration.zero && delta < const Duration(milliseconds: 1500)) {
      _listenedMs += delta.inMilliseconds;
    }
    _lastPos = p;
    position.value = p;
    final t = current;
    if (t != null && !_countedPlay) {
      final d = duration.value.inMilliseconds;
      if ((d > 0 && _listenedMs > d * 0.5) || _listenedMs > 240000) {
        _countedPlay = true;
        library.recordPlay(t);
      }
    }
    final a = loopA, b = loopB;
    if (a != null && b != null && p >= b) {
      seek(a);
    }
  }

  Future<void> _finishAccounting({required bool skipped}) async {
    final t = current;
    if (t == null || _countedPlay) return;
    final d = duration.value.inMilliseconds;
    if (skipped && d > 0 && _listenedMs > 1500 && _listenedMs < d * 0.3) {
      library.recordSkip(t);
    }
  }

  Future<void> _onCompleted() async {
    if (_advancing) return;
    _advancing = true;
    try {
      final t = current;
      if (t != null && !_countedPlay) {
        _countedPlay = true;
        library.recordPlay(t);
      }
      if (sleepAtTrackEnd) {
        sleepAtTrackEnd = false;
        notifyListeners();
        return;
      }
      if (repeat == RepeatKind.one) {
        await _openCurrent();
      } else if (index + 1 < queue.length) {
        index++;
        await _openCurrent();
      } else if (repeat == RepeatKind.all && queue.isNotEmpty) {
        index = 0;
        await _openCurrent();
      } else {
        notifyListeners();
      }
    } finally {
      _advancing = false;
    }
  }

  @override
  void dispose() {
    for (final s in _subs) {
      s.cancel();
    }
    _sleepTimer?.cancel();
    _player.dispose();
    super.dispose();
  }
}
