import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/sound.dart';
import '../../services/player_service.dart';
import '../../services/settings_service.dart';
import '../skins/skin_widgets.dart';
import '../widgets/common.dart';

class SoundPage extends StatelessWidget {
  const SoundPage({super.key});

  @override
  Widget build(BuildContext context) {
    final player = context.watch<PlayerService>();
    final settings = context.read<SettingsService>();
    final skin = context.skin;
    final s = player.sound;

    void apply() {
      player.applySound();
      settings.sound = s;
      settings.saveSound();
    }

    Widget section(String title, List<Widget> children, {int seed = 0}) => Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
          child: SkinPanel(
            seed: seed,
            padding: const EdgeInsets.all(14),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(title.toUpperCase(),
                  style: TextStyle(letterSpacing: 2, fontWeight: FontWeight.w900, color: skin.accent, fontSize: 13)),
              const SizedBox(height: 8),
              ...children,
            ]),
          ),
        );

    Widget slider(String label, double v, double min, double max, String Function(double) show, ValueChanged<double> on,
            {bool enabled = true}) =>
        Row(children: [
          SizedBox(width: 120, child: Text(label)),
          Expanded(child: Slider(value: v.clamp(min, max), min: min, max: max, onChanged: enabled ? on : null)),
          SizedBox(width: 64, child: Text(show(v), textAlign: TextAlign.right, style: TextStyle(color: skin.textDim))),
        ]);

    final dsp = !s.bitPerfect;
    final t = player.current;

    return ListView(
      padding: const EdgeInsets.only(bottom: 180),
      children: [
        const PageHeader(title: 'Sound', subtitle: 'EQ, effects and hi-fi output'),
        section('High fidelity', [
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Bit-perfect mode'),
            subtitle: const Text('Bypass EQ, effects, volume, speed and ReplayGain. The file reaches the output untouched.'),
            value: s.bitPerfect,
            onChanged: (v) {
              s.bitPerfect = v;
              apply();
            },
          ),
          if (Platform.isWindows || Platform.isMacOS || Platform.isIOS)
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(Platform.isWindows ? 'Exclusive mode (WASAPI)' : 'Exclusive output'),
              subtitle: const Text(
                  'Takes over the audio device so Windows does not resample or mix. Other apps go silent while it plays.'),
              value: s.exclusive,
              onChanged: (v) {
                s.exclusive = v;
                apply();
              },
            ),
          Row(children: [
            const SizedBox(width: 120, child: Text('ReplayGain')),
            SegmentedButton<String>(
              segments: const [
                ButtonSegment(value: 'off', label: Text('Off')),
                ButtonSegment(value: 'track', label: Text('Track')),
                ButtonSegment(value: 'album', label: Text('Album')),
              ],
              selected: {s.replayGain},
              onSelectionChanged: dsp
                  ? (v) {
                      s.replayGain = v.first;
                      apply();
                    }
                  : null,
            ),
          ]),
          const SizedBox(height: 8),
          if (player.devices.isNotEmpty)
            Row(children: [
              const SizedBox(width: 120, child: Text('Output device')),
              Expanded(
                child: DropdownButton<String>(
                  isExpanded: true,
                  value: player.devices.any((d) => d.name == player.device?.name) ? player.device?.name : null,
                  items: [
                    for (final d in player.devices)
                      DropdownMenuItem(
                          value: d.name,
                          child: Text(d.description.isEmpty ? d.name : d.description, overflow: TextOverflow.ellipsis)),
                  ],
                  onChanged: (n) => player.setDevice(player.devices.firstWhere((d) => d.name == n)),
                ),
              ),
            ]),
          const SizedBox(height: 6),
          Text(
            [
              if (t != null && t.qualityLabel.isNotEmpty) 'Source: ${t.qualityLabel}',
              if (player.outputInfo.isNotEmpty) 'Output: ${player.outputInfo}',
            ].join('    '),
            style: TextStyle(color: skin.textDim, fontSize: 12),
          ),
        ], seed: 1),
        section('Equalizer', [
          Row(children: [
            Switch(
              value: s.eqEnabled,
              onChanged: dsp
                  ? (v) {
                      s.eqEnabled = v;
                      apply();
                    }
                  : null,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(children: [
                  for (final p in eqPresets)
                    Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: ChoiceChip(
                        label: Text(p.name),
                        selected: s.presetName == p.name,
                        onSelected: dsp
                            ? (_) {
                                s.gains = List.of(p.gains);
                                s.preamp = p.preamp;
                                s.presetName = p.name;
                                s.eqEnabled = true;
                                apply();
                              }
                            : null,
                      ),
                    ),
                ]),
              ),
            ),
          ]),
          const SizedBox(height: 8),
          SizedBox(
            height: 230,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _Band(
                  label: 'Pre',
                  value: s.preamp,
                  enabled: dsp && s.eqEnabled,
                  onChanged: (v) {
                    s.preamp = v;
                    s.presetName = 'Custom';
                    apply();
                  },
                ),
                const VerticalDivider(),
                for (var i = 0; i < eqBands.length; i++)
                  _Band(
                    label: eqBands[i] >= 1000 ? '${eqBands[i] ~/ 1000}k' : '${eqBands[i]}',
                    value: s.gains[i],
                    enabled: dsp && s.eqEnabled,
                    onChanged: (v) {
                      s.gains[i] = v;
                      s.presetName = 'Custom';
                      apply();
                    },
                  ),
              ],
            ),
          ),
        ], seed: 2),
        section('Effects', [
          slider('Bass boost', s.bassBoost, 0, 12, (v) => '+${v.toStringAsFixed(1)} dB', (v) {
            s.bassBoost = v;
            apply();
          }, enabled: dsp),
          slider('Balance', s.balance, -1, 1, (v) => v == 0 ? 'C' : (v < 0 ? 'L ${(-v * 100).round()}' : 'R ${(v * 100).round()}'),
              (v) {
            s.balance = (v.abs() < 0.04) ? 0 : v;
            apply();
          }, enabled: dsp),
          slider('Stereo width', s.stereoWidth, 0, 2.5, (v) => '${(v * 100).round()}%', (v) {
            s.stereoWidth = (v - 1).abs() < 0.04 ? 1 : v;
            apply();
          }, enabled: dsp && !s.mono),
          slider('Room', s.room, 0, 1, (v) => v == 0 ? 'Off' : '${(v * 100).round()}%', (v) {
            s.room = v < 0.02 ? 0 : v;
            apply();
          }, enabled: dsp),
          Wrap(spacing: 8, runSpacing: 4, children: [
            FilterChip(
              label: const Text('Mono'),
              selected: s.mono,
              onSelected: dsp
                  ? (v) {
                      s.mono = v;
                      apply();
                    }
                  : null,
            ),
            FilterChip(
              label: const Text('Loudness leveller'),
              tooltip: 'Evens out quiet and loud songs on the fly',
              selected: s.normalize,
              onSelected: dsp
                  ? (v) {
                      s.normalize = v;
                      apply();
                    }
                  : null,
            ),
            FilterChip(
              label: const Text('Night mode (compressor)'),
              selected: s.compressor,
              onSelected: dsp
                  ? (v) {
                      s.compressor = v;
                      apply();
                    }
                  : null,
            ),
            FilterChip(
              label: const Text('Clip guard (limiter)'),
              selected: s.limiter,
              onSelected: dsp
                  ? (v) {
                      s.limiter = v;
                      apply();
                    }
                  : null,
            ),
            FilterChip(
              label: const Text('Volume boost to 150%'),
              selected: s.volumeBoost,
              onSelected: dsp
                  ? (v) {
                      s.volumeBoost = v;
                      apply();
                    }
                  : null,
            ),
          ]),
        ], seed: 3),
        section('Speed & pitch', [
          slider('Speed', player.rate, 0.5, 2.0, (v) => '${v.toStringAsFixed(2)}x', (v) => player.setRate(v), enabled: dsp),
          slider('Pitch', player.semitones, -12, 12, (v) => '${v > 0 ? '+' : ''}${v.round()} st',
              (v) => player.setSemitones(v), enabled: dsp),
          Text('Speed keeps the original pitch. Pitch shifts without changing speed.',
              style: TextStyle(color: skin.textDim, fontSize: 12)),
        ], seed: 4),
      ],
    );
  }
}

class _Band extends StatelessWidget {
  const _Band({required this.label, required this.value, required this.onChanged, required this.enabled});
  final String label;
  final double value;
  final ValueChanged<double> onChanged;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    return Expanded(
      child: Column(children: [
        Text('${value > 0 ? '+' : ''}${value.toStringAsFixed(0)}', style: TextStyle(fontSize: 11, color: skin.textDim)),
        Expanded(
          child: RotatedBox(
            quarterTurns: 3,
            child: Slider(
              value: value.clamp(-12, 12),
              min: -12,
              max: 12,
              divisions: 48,
              onChanged: enabled ? onChanged : null,
            ),
          ),
        ),
        Text(label, style: const TextStyle(fontSize: 11)),
      ]),
    );
  }
}
