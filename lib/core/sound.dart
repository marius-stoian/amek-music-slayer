/// Sound settings and the mpv/FFmpeg filter chain they turn into.
class EqPreset {
  const EqPreset(this.name, this.gains, {this.preamp = 0});
  final String name;
  final List<double> gains;
  final double preamp;
}

const eqBands = <int>[31, 62, 125, 250, 500, 1000, 2000, 4000, 8000, 16000];

const eqPresets = <EqPreset>[
  EqPreset('Flat', [0, 0, 0, 0, 0, 0, 0, 0, 0, 0]),
  EqPreset('Bass Slayer', [7, 6, 5, 2, 0, -1, -1, 0, 1, 2], preamp: -5),
  EqPreset('Treble Sparkle', [-1, -1, 0, 0, 0, 1, 3, 5, 6, 6], preamp: -4),
  EqPreset('Vocal Forward', [-3, -2, -1, 1, 3, 4, 4, 2, 0, -1], preamp: -3),
  EqPreset('V-Shape', [5, 4, 2, 0, -2, -2, 0, 2, 4, 5], preamp: -4),
  EqPreset('Rock', [4, 3, 2, 0, -1, -1, 1, 3, 4, 4], preamp: -3),
  EqPreset('Electronic', [5, 4, 1, 0, -2, 1, 0, 2, 4, 5], preamp: -4),
  EqPreset('Hip-Hop', [6, 5, 2, 3, -1, -1, 1, 0, 2, 3], preamp: -4),
  EqPreset('Classical', [3, 2, 1, 0, 0, 0, -1, -1, 1, 3], preamp: -2),
  EqPreset('Jazz', [3, 2, 1, 2, -1, -1, 0, 1, 2, 3], preamp: -2),
  EqPreset('Acoustic', [3, 3, 2, 1, 1, 1, 2, 2, 2, 1], preamp: -3),
  EqPreset('Late Night', [2, 2, 1, 0, 0, 0, -1, -2, -3, -4]),
  EqPreset('Tin Can Radio', [-12, -12, -8, -2, 4, 6, 4, -6, -12, -12]),
];

class SoundSettings {
  SoundSettings({
    this.eqEnabled = true,
    List<double>? gains,
    this.preamp = 0,
    this.presetName = 'Flat',
    this.bassBoost = 0,
    this.balance = 0,
    this.stereoWidth = 1,
    this.mono = false,
    this.normalize = false,
    this.compressor = false,
    this.room = 0,
    this.limiter = true,
    this.replayGain = 'off',
    this.bitPerfect = false,
    this.exclusive = false,
    this.volumeBoost = false,
  }) : gains = gains ?? List<double>.filled(eqBands.length, 0);

  bool eqEnabled;
  List<double> gains;
  double preamp; // dB
  String presetName;
  double bassBoost; // dB, low shelf
  double balance; // -1 left .. 1 right
  double stereoWidth; // 0 mono .. 2.5 extra wide
  bool mono;
  bool normalize; // dynamic loudness normaliser
  bool compressor; // "night mode"
  double room; // 0..1 small-room echo
  bool limiter; // safety limiter after boosts
  String replayGain; // off | track | album
  bool bitPerfect; // bypass every DSP stage
  bool exclusive; // WASAPI/CoreAudio exclusive output
  bool volumeBoost; // allow volume up to 150%

  bool get hasBoost =>
      (eqEnabled && (gains.any((g) => g > 0) || preamp > 0)) || bassBoost > 0;

  Map<String, dynamic> toJson() => {
        'eqEnabled': eqEnabled,
        'gains': gains,
        'preamp': preamp,
        'presetName': presetName,
        'bassBoost': bassBoost,
        'balance': balance,
        'stereoWidth': stereoWidth,
        'mono': mono,
        'normalize': normalize,
        'compressor': compressor,
        'room': room,
        'limiter': limiter,
        'replayGain': replayGain,
        'bitPerfect': bitPerfect,
        'exclusive': exclusive,
        'volumeBoost': volumeBoost,
      };

  factory SoundSettings.fromJson(Map<String, dynamic> j) => SoundSettings(
        eqEnabled: j['eqEnabled'] as bool? ?? true,
        gains: (j['gains'] as List?)?.map((e) => (e as num).toDouble()).toList(),
        preamp: (j['preamp'] as num?)?.toDouble() ?? 0,
        presetName: j['presetName'] as String? ?? 'Custom',
        bassBoost: (j['bassBoost'] as num?)?.toDouble() ?? 0,
        balance: (j['balance'] as num?)?.toDouble() ?? 0,
        stereoWidth: (j['stereoWidth'] as num?)?.toDouble() ?? 1,
        mono: j['mono'] as bool? ?? false,
        normalize: j['normalize'] as bool? ?? false,
        compressor: j['compressor'] as bool? ?? false,
        room: (j['room'] as num?)?.toDouble() ?? 0,
        limiter: j['limiter'] as bool? ?? true,
        replayGain: j['replayGain'] as String? ?? 'off',
        bitPerfect: j['bitPerfect'] as bool? ?? false,
        exclusive: j['exclusive'] as bool? ?? false,
        volumeBoost: j['volumeBoost'] as bool? ?? false,
      );
}

String _n(double v) => v.toStringAsFixed(2);

/// Builds the libavfilter graph handed to mpv's `af` property.
/// Returns an empty string when nothing should touch the signal.
String buildFilterGraph(SoundSettings s) {
  if (s.bitPerfect) return '';
  final f = <String>[];
  if (s.eqEnabled) {
    if (s.preamp.abs() > 0.05) f.add('volume=${_n(s.preamp)}dB');
    for (var i = 0; i < eqBands.length && i < s.gains.length; i++) {
      final g = s.gains[i];
      if (g.abs() > 0.05) f.add('equalizer=f=${eqBands[i]}:t=o:w=1:g=${_n(g)}');
    }
  }
  if (s.bassBoost > 0.05) f.add('bass=g=${_n(s.bassBoost)}:f=110:w=0.6');
  if (s.mono) {
    f.add('pan=stereo|c0=0.5*c0+0.5*c1|c1=0.5*c0+0.5*c1');
  } else if ((s.stereoWidth - 1).abs() > 0.02) {
    f.add('extrastereo=m=${_n(s.stereoWidth)}');
  }
  if (s.balance.abs() > 0.01) {
    final l = s.balance > 0 ? 1 - s.balance : 1.0;
    final r = s.balance < 0 ? 1 + s.balance : 1.0;
    f.add('pan=stereo|c0=${_n(l)}*c0|c1=${_n(r)}*c1');
  }
  if (s.room > 0.01) {
    final d = _n(0.15 + 0.35 * s.room);
    f.add('aecho=0.9:0.8:35|70:$d|${_n(0.6 * (0.15 + 0.35 * s.room))}');
  }
  if (s.compressor) f.add('acompressor=threshold=0.1:ratio=4:attack=15:release=200:makeup=2.5');
  if (s.normalize) f.add('dynaudnorm=f=300:g=15:p=0.9');
  if (s.limiter && (s.hasBoost || s.compressor || s.normalize || s.room > 0.01)) {
    f.add('alimiter=limit=0.97:level=disabled');
  }
  if (f.isEmpty) return '';
  return 'lavfi=[${f.join(',')}]';
}
