import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../services/settings_service.dart';
import '../skins/skin.dart';
import '../skins/skin_widgets.dart';
import '../widgets/common.dart';

class SkinsPage extends StatelessWidget {
  const SkinsPage({super.key});

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<SettingsService>();
    final skins = [...builtInSkins, if (settings.customSkin != null) settings.customSkin!];
    return ListView(
      padding: const EdgeInsets.only(bottom: 180),
      children: [
        PageHeader(
          title: 'Skins',
          subtitle: 'Pick a look, or build your own',
          actions: [
            SkinChipButton(
              icon: Icons.brush_rounded,
              label: 'Skin editor',
              active: true,
              onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const SkinEditor())),
            ),
          ],
        ),
        Padding(
          padding: const EdgeInsets.all(12),
          child: Wrap(
            spacing: 18,
            runSpacing: 22,
            children: [
              for (final (i, s) in skins.indexed)
                _SkinCard(
                  skin: s,
                  selected: settings.skin.id == s.id,
                  tilt: math.sin(i * 2.1) * 2.5,
                  onTap: () => settings.update((x) => x.skinId = s.id),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

class _SkinCard extends StatelessWidget {
  const _SkinCard({required this.skin, required this.selected, required this.onTap, this.tilt = 0});
  final Skin skin;
  final bool selected;
  final VoidCallback onTap;
  final double tilt;

  @override
  Widget build(BuildContext context) {
    return SkinOverride(
      skin: skin,
      child: Transform.rotate(
        angle: tilt * math.pi / 180,
        child: MouseRegion(
          cursor: SystemMouseCursors.click,
          child: GestureDetector(
            onTap: onTap,
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 200),
              width: 250,
              height: 190,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: selected ? skin.accent : Colors.transparent, width: 3),
                boxShadow: [
                  BoxShadow(
                      color: (selected ? skin.accent : Colors.black).withValues(alpha: 0.45),
                      blurRadius: selected ? 22 : 10)
                ],
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(11),
                child: Stack(children: [
                  Positioned.fill(child: CustomPaint(painter: SkinBgPainter(skin, 0.2))),
                  Positioned(
                    left: 12,
                    right: 12,
                    top: 12,
                    child: Text(skin.name,
                        style: TextStyle(
                          fontFamily: skin.fontFamily,
                          fontFamilyFallback: skin.fontFallback,
                          fontSize: 20,
                          fontWeight: FontWeight.w900,
                          color: skin.text,
                          shadows: skin.glow ? [Shadow(color: skin.accent, blurRadius: 12)] : null,
                        )),
                  ),
                  Positioned(
                    left: 12,
                    right: 12,
                    top: 40,
                    child: Text(skin.tagline,
                        maxLines: 2,
                        style: TextStyle(
                            fontFamily: skin.fontFamily,
                            fontFamilyFallback: skin.fontFallback,
                            fontSize: 11,
                            color: skin.textDim)),
                  ),
                  Positioned(
                    left: 14,
                    right: 14,
                    bottom: 14,
                    child: Transform.rotate(
                      angle: skin.tilt * math.pi / 180,
                      child: SkinPanel(
                        seed: 99,
                        padding: const EdgeInsets.all(8),
                        child: Column(mainAxisSize: MainAxisSize.min, children: [
                          const SkinLcd(text: 'NOW PLAYING  ·  SOMETHING LOUD', height: 22),
                          const SizedBox(height: 6),
                          Row(mainAxisAlignment: MainAxisAlignment.center, children: const [
                            SkinButton(icon: Icons.skip_previous_rounded, size: 26, onPressed: null),
                            SizedBox(width: 6),
                            SkinButton(icon: Icons.play_arrow_rounded, size: 32, primary: true, onPressed: _noop),
                            SizedBox(width: 6),
                            SkinButton(icon: Icons.skip_next_rounded, size: 26, onPressed: _noop),
                          ]),
                        ]),
                      ),
                    ),
                  ),
                  if (selected)
                    Positioned(
                      right: 8,
                      top: 8,
                      child: CircleAvatar(
                        radius: 12,
                        backgroundColor: skin.accent,
                        child: const Icon(Icons.check_rounded, size: 16, color: Colors.black),
                      ),
                    ),
                ]),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

void _noop() {}

const _swatches = <int>[
  0xFF000000, 0xFF111111, 0xFF1E2128, 0xFF2A0633, 0xFF0B1033, 0xFF041407, 0xFF5E0B0B, 0xFF3A3F47,
  0xFF555C66, 0xFFB8C0CC, 0xFFFFFFFF, 0xFFFBF8EF, 0xFFFFE4F2, 0xFFB8F2E6, 0xFFFFC6E5, 0xFFFFF59D,
  0xFFFF2BD6, 0xFFFF4FA3, 0xFFE63946, 0xFFFF4D2E, 0xFFFF6A1A, 0xFFFFB347, 0xFFFFD166, 0xFFDFFF00,
  0xFF39FF6A, 0xFF33FF66, 0xFF00B8A9, 0xFF00E5FF, 0xFF7DF9FF, 0xFF7C9CFF, 0xFF1F3A93, 0xFF9B5DE5,
];

/// Build-your-own skin. Every change previews live across the whole app.
class SkinEditor extends StatefulWidget {
  const SkinEditor({super.key});

  @override
  State<SkinEditor> createState() => _SkinEditorState();
}

class _SkinEditorState extends State<SkinEditor> {
  late Skin _s;

  @override
  void initState() {
    super.initState();
    final st = context.read<SettingsService>();
    _s = st.skin.copyWith(id: 'custom', name: st.skin.id == 'custom' ? st.skin.name : 'My ${st.skin.name}');
    WidgetsBinding.instance.addPostFrameCallback((_) => _apply());
  }

  void _apply() {
    context.read<SettingsService>().update((x) {
      x.customSkin = _s;
      x.skinId = 'custom';
    });
  }

  void _set(Skin s) {
    setState(() => _s = s);
    _apply();
  }

  Widget _colorRow(String label, Color c, Skin Function(Color) make) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(children: [
        SizedBox(width: 130, child: Text(label)),
        Expanded(
          child: Wrap(spacing: 4, runSpacing: 4, children: [
            for (final v in _swatches)
              GestureDetector(
                onTap: () => _set(make(Color(v))),
                child: Container(
                  width: 22,
                  height: 22,
                  decoration: BoxDecoration(
                    color: Color(v),
                    border: Border.all(
                        color: c.toARGB32() == v ? _s.accent2 : Colors.grey.withValues(alpha: 0.4),
                        width: c.toARGB32() == v ? 3 : 1),
                    borderRadius: BorderRadius.circular(4),
                  ),
                ),
              ),
          ]),
        ),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: SkinBackground(
        child: SafeArea(
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Row(children: [
                IconButton(onPressed: () => Navigator.pop(context), icon: const Icon(Icons.arrow_back_rounded)),
                const Expanded(child: PageHeader(title: 'Skin editor', subtitle: 'Changes apply live')),
              ]),
              SkinPanel(
                padding: const EdgeInsets.all(16),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  TextFormField(
                    initialValue: _s.name,
                    decoration: const InputDecoration(labelText: 'Skin name'),
                    onChanged: (v) => _set(_s.copyWith(name: v)),
                  ),
                  const SizedBox(height: 12),
                  Wrap(spacing: 16, runSpacing: 8, children: [
                    DropdownMenu<PanelShape>(
                      label: const Text('Panel shape'),
                      initialSelection: _s.shape,
                      onSelected: (v) => v == null ? null : _set(_s.copyWith(shape: v)),
                      dropdownMenuEntries: [
                        for (final v in PanelShape.values) DropdownMenuEntry(value: v, label: v.name),
                      ],
                    ),
                    DropdownMenu<BgPattern>(
                      label: const Text('Background'),
                      initialSelection: _s.pattern,
                      onSelected: (v) => v == null ? null : _set(_s.copyWith(pattern: v)),
                      dropdownMenuEntries: [
                        for (final v in BgPattern.values) DropdownMenuEntry(value: v, label: v.name),
                      ],
                    ),
                    DropdownMenu<String>(
                      label: const Text('Font'),
                      initialSelection: _s.font ?? 'system',
                      onSelected: (v) => v == null ? null : _set(_s.copyWith(font: v)),
                      dropdownMenuEntries: [
                        for (final k in skinFonts.keys) DropdownMenuEntry(value: k, label: k),
                      ],
                    ),
                  ]),
                  const SizedBox(height: 12),
                  Row(children: [
                    const SizedBox(width: 130, child: Text('Crookedness')),
                    Expanded(
                      child: Slider(
                        value: _s.tilt,
                        min: -4,
                        max: 4,
                        divisions: 32,
                        label: '${_s.tilt.toStringAsFixed(1)}°',
                        onChanged: (v) => _set(_s.copyWith(tilt: v)),
                      ),
                    ),
                    Text('${_s.tilt.toStringAsFixed(1)}°'),
                  ]),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Neon glow'),
                    value: _s.glow,
                    onChanged: (v) => _set(_s.copyWith(glow: v)),
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Dark skin'),
                    value: _s.dark,
                    onChanged: (v) => _set(_s.copyWith(dark: v)),
                  ),
                  const Divider(),
                  _colorRow('Background top', _s.bgTop, (c) => _s.copyWith(bgTop: c)),
                  _colorRow('Background bottom', _s.bgBottom, (c) => _s.copyWith(bgBottom: c)),
                  _colorRow('Panels', _s.panel, (c) => _s.copyWith(panel: c)),
                  _colorRow('Panel edges', _s.panelEdge, (c) => _s.copyWith(panelEdge: c)),
                  _colorRow('Accent', _s.accent, (c) => _s.copyWith(accent: c)),
                  _colorRow('Second accent', _s.accent2, (c) => _s.copyWith(accent2: c)),
                  _colorRow('Text', _s.text, (c) => _s.copyWith(text: c)),
                  _colorRow('Dim text', _s.textDim, (c) => _s.copyWith(textDim: c)),
                  _colorRow('LCD background', _s.lcdBg, (c) => _s.copyWith(lcdBg: c)),
                  _colorRow('LCD text', _s.lcdText, (c) => _s.copyWith(lcdText: c)),
                  const SizedBox(height: 12),
                  const SkinLcd(text: 'LIVE PREVIEW  ·  THIS IS YOUR SKIN'),
                ]),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
