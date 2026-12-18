import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../services/settings_service.dart';
import 'skin.dart';

/// Lets a subtree render with a different skin (used by the skin gallery previews).
class SkinOverride extends InheritedWidget {
  const SkinOverride({super.key, required this.skin, required super.child});
  final Skin skin;
  @override
  bool updateShouldNotify(SkinOverride old) => old.skin != skin;
}

extension SkinContext on BuildContext {
  Skin get skin =>
      dependOnInheritedWidgetOfExactType<SkinOverride>()?.skin ?? watch<SettingsService>().skin;
  Skin get skinRead => read<SettingsService>().skin;
}

/// Outline for every panel shape. [seed] keeps blobs/sketches stable per widget.
Path shapePath(PanelShape shape, Size s, {int seed = 0}) {
  final w = s.width, h = s.height;
  switch (shape) {
    case PanelShape.rounded:
      return Path()..addRRect(RRect.fromRectAndRadius(Offset.zero & s, const Radius.circular(18)));
    case PanelShape.bevel:
      return Path()..addRRect(RRect.fromRectAndRadius(Offset.zero & s, const Radius.circular(4)));
    case PanelShape.pill:
      return Path()..addRRect(RRect.fromRectAndRadius(Offset.zero & s, Radius.circular(math.min(h, w) / 2)));
    case PanelShape.chamfer:
      final c = math.min(16.0, math.min(w, h) / 3);
      return Path()
        ..moveTo(c, 0)
        ..lineTo(w - c * 2, 0)
        ..lineTo(w, c * 2)
        ..lineTo(w, h - c)
        ..lineTo(w - c, h)
        ..lineTo(c * 2, h)
        ..lineTo(0, h - c * 2)
        ..lineTo(0, c)
        ..close();
    case PanelShape.ticket:
      final r = math.min(14.0, h / 4);
      final cr = math.min(10.0, h / 5);
      final p = Path()
        ..moveTo(cr, 0)
        ..lineTo(w - cr, 0)
        ..quadraticBezierTo(w, 0, w, cr)
        ..lineTo(w, h / 2 - r)
        ..arcToPoint(Offset(w, h / 2 + r), radius: Radius.circular(r), clockwise: false)
        ..lineTo(w, h - cr)
        ..quadraticBezierTo(w, h, w - cr, h)
        ..lineTo(cr, h)
        ..quadraticBezierTo(0, h, 0, h - cr)
        ..lineTo(0, h / 2 + r)
        ..arcToPoint(Offset(0, h / 2 - r), radius: Radius.circular(r), clockwise: false)
        ..lineTo(0, cr)
        ..quadraticBezierTo(0, 0, cr, 0)
        ..close();
      return p;
    case PanelShape.blob:
      return _blob(s, seed);
    case PanelShape.sketch:
      final rnd = math.Random(seed + 7);
      double j(double m) => (rnd.nextDouble() - 0.5) * m;
      final k = math.min(10.0, math.min(w, h) / 6);
      return Path()
        ..moveTo(j(k), j(k))
        ..lineTo(w + j(k), j(k))
        ..lineTo(w + j(k), h + j(k))
        ..lineTo(j(k), h + j(k))
        ..close();
  }
}

Path _blob(Size s, int seed) {
  final rnd = math.Random(seed + 3);
  final cx = s.width / 2, cy = s.height / 2;
  const n = 64;
  final phase1 = rnd.nextDouble() * math.pi * 2, phase2 = rnd.nextDouble() * math.pi * 2;
  final amp = math.min(9.0, math.min(s.width, s.height) * 0.08);
  final pts = <Offset>[];
  for (var i = 0; i < n; i++) {
    final a = i / n * math.pi * 2;
    // superellipse so wide panels stay usable, then wobble the edge
    final ca = math.cos(a), sa = math.sin(a);
    final ex = (cx - amp) * ca.sign * math.pow(ca.abs(), 0.35);
    final ey = (cy - amp) * sa.sign * math.pow(sa.abs(), 0.35);
    final wob = amp * (0.6 * math.sin(a * 3 + phase1) + 0.4 * math.sin(a * 5 + phase2));
    pts.add(Offset(cx + ex + ca * wob, cy + ey + sa * wob));
  }
  final p = Path()..moveTo((pts[0].dx + pts[1].dx) / 2, (pts[0].dy + pts[1].dy) / 2);
  for (var i = 1; i <= n; i++) {
    final a = pts[i % n], b = pts[(i + 1) % n];
    p.quadraticBezierTo(a.dx, a.dy, (a.dx + b.dx) / 2, (a.dy + b.dy) / 2);
  }
  return p..close();
}

class _ShapeClipper extends CustomClipper<Path> {
  _ShapeClipper(this.shape, this.seed);
  final PanelShape shape;
  final int seed;
  @override
  Path getClip(Size size) => shapePath(shape, size, seed: seed);
  @override
  bool shouldReclip(_ShapeClipper old) => old.shape != shape || old.seed != seed;
}

class _PanelPainter extends CustomPainter {
  _PanelPainter(this.skin, this.shape, this.seed, this.fill, this.glow, this.pressed);
  final Skin skin;
  final PanelShape shape;
  final int seed;
  final Color fill;
  final bool glow;
  final bool pressed;

  @override
  void paint(Canvas canvas, Size size) {
    final path = shapePath(shape, size, seed: seed);
    if (glow) {
      canvas.drawPath(
          path,
          Paint()
            ..color = skin.panelEdge.withValues(alpha: 0.55)
            ..maskFilter = const MaskFilter.blur(BlurStyle.outer, 12));
    } else if (shape != PanelShape.sketch) {
      canvas.drawShadow(path, Colors.black.withValues(alpha: 0.6), 6, false);
    }
    final rect = Offset.zero & size;
    canvas.drawPath(
      path,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Color.lerp(fill, Colors.white, skin.dark ? 0.08 : 0.25)!,
            Color.lerp(fill, Colors.black, skin.dark ? 0.25 : 0.04)!,
          ],
        ).createShader(rect),
    );
    switch (shape) {
      case PanelShape.bevel:
        // Classic raised/sunken bevel.
        final hi = Paint()
          ..color = (pressed ? Colors.black : Colors.white).withValues(alpha: 0.45)
          ..strokeWidth = 2.5
          ..style = PaintingStyle.stroke;
        final lo = Paint()
          ..color = (pressed ? Colors.white : Colors.black).withValues(alpha: 0.55)
          ..strokeWidth = 2.5
          ..style = PaintingStyle.stroke;
        canvas.drawLine(const Offset(2, 2), Offset(size.width - 2, 2), hi);
        canvas.drawLine(const Offset(2, 2), Offset(2, size.height - 2), hi);
        canvas.drawLine(Offset(2, size.height - 2), Offset(size.width - 2, size.height - 2), lo);
        canvas.drawLine(Offset(size.width - 2, 2), Offset(size.width - 2, size.height - 2), lo);
        // screws
        final screw = Paint()..color = skin.panelEdge.withValues(alpha: 0.7);
        if (size.width > 80 && size.height > 40) {
          for (final o in [
            const Offset(7, 7),
            Offset(size.width - 7, 7),
            Offset(7, size.height - 7),
            Offset(size.width - 7, size.height - 7)
          ]) {
            canvas.drawCircle(o, 2.2, screw);
          }
        }
      case PanelShape.sketch:
        final pen = Paint()
          ..color = skin.panelEdge
          ..strokeWidth = 2
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round;
        canvas.drawPath(path, pen);
        canvas.drawPath(shapePath(shape, size, seed: seed + 11), pen..strokeWidth = 1.2);
      default:
        canvas.drawPath(
            path,
            Paint()
              ..color = skin.panelEdge.withValues(alpha: glow ? 0.95 : 0.6)
              ..strokeWidth = glow ? 1.6 : 1.2
              ..style = PaintingStyle.stroke);
    }
  }

  @override
  bool shouldRepaint(_PanelPainter o) =>
      o.skin != skin || o.shape != shape || o.fill != fill || o.pressed != pressed || o.glow != glow;
}

/// A shaped, skinned container. Content is clipped to the shape.
class SkinPanel extends StatelessWidget {
  const SkinPanel({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(12),
    this.shape,
    this.color,
    this.seed = 0,
    this.glow,
    this.pressed = false,
  });

  final Widget child;
  final EdgeInsets padding;
  final PanelShape? shape;
  final Color? color;
  final int seed;
  final bool? glow;
  final bool pressed;

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    final sh = shape ?? skin.shape;
    return CustomPaint(
      painter: _PanelPainter(skin, sh, seed, color ?? skin.panel, glow ?? skin.glow, pressed),
      child: ClipPath(
        clipper: _ShapeClipper(sh, seed),
        child: Padding(padding: padding, child: child),
      ),
    );
  }
}

/// Round-ish transport button that follows the skin's shape language.
class SkinButton extends StatefulWidget {
  const SkinButton({
    super.key,
    required this.icon,
    required this.onPressed,
    this.size = 44,
    this.primary = false,
    this.active = false,
    this.tooltip,
  });

  final IconData icon;
  final VoidCallback? onPressed;
  final double size;
  final bool primary;
  final bool active;
  final String? tooltip;

  @override
  State<SkinButton> createState() => _SkinButtonState();
}

class _SkinButtonState extends State<SkinButton> {
  bool _down = false;

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    final shape = switch (skin.shape) {
      PanelShape.rounded || PanelShape.pill || PanelShape.blob => PanelShape.pill,
      PanelShape.ticket => PanelShape.pill,
      final s => s,
    };
    final fill = widget.primary ? skin.accent : (widget.active ? Color.lerp(skin.panel, skin.accent, 0.35)! : skin.panel);
    final fg = widget.primary
        ? (ThemeData.estimateBrightnessForColor(skin.accent) == Brightness.dark ? Colors.white : Colors.black)
        : (widget.active ? skin.accent : skin.text);
    final btn = GestureDetector(
      onTapDown: (_) => setState(() => _down = true),
      onTapCancel: () => setState(() => _down = false),
      onTapUp: (_) => setState(() => _down = false),
      onTap: widget.onPressed,
      child: AnimatedScale(
        scale: _down ? 0.9 : 1,
        duration: const Duration(milliseconds: 80),
        child: SizedBox(
          width: widget.size,
          height: widget.size,
          child: SkinPanel(
            shape: shape,
            color: fill,
            seed: widget.icon.codePoint,
            pressed: _down,
            glow: skin.glow && (widget.primary || widget.active),
            padding: EdgeInsets.zero,
            child: Center(
              child: Icon(widget.icon,
                  size: widget.size * 0.5, color: widget.onPressed == null ? fg.withValues(alpha: 0.35) : fg),
            ),
          ),
        ),
      ),
    );
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: widget.tooltip == null ? btn : Tooltip(message: widget.tooltip!, child: btn),
    );
  }
}

/// Painted (and optionally animated) backdrop for the whole app.
class SkinBackground extends StatefulWidget {
  const SkinBackground({super.key, required this.child, this.imageOverlay});
  final Widget child;
  final Widget? imageOverlay;

  @override
  State<SkinBackground> createState() => _SkinBackgroundState();
}

class _SkinBackgroundState extends State<SkinBackground> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(seconds: 30));

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<SettingsService>();
    final skin = settings.skin;
    final animated = settings.animateBackground &&
        const {BgPattern.stars, BgPattern.waves, BgPattern.bubbles, BgPattern.grid}.contains(skin.pattern);
    if (animated && !_c.isAnimating) {
      _c.repeat();
    } else if (!animated && _c.isAnimating) {
      _c.stop();
    }
    return Stack(
      fit: StackFit.expand,
      children: [
        RepaintBoundary(
          child: AnimatedBuilder(
            animation: _c,
            builder: (_, __) => CustomPaint(painter: SkinBgPainter(skin, _c.value)),
          ),
        ),
        if (widget.imageOverlay != null) widget.imageOverlay!,
        widget.child,
      ],
    );
  }
}

class SkinBgPainter extends CustomPainter {
  SkinBgPainter(this.skin, this.t);
  final Skin skin;
  final double t;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    canvas.drawRect(
        rect,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [skin.bgTop, skin.bgBottom],
          ).createShader(rect));
    final ink = Paint()..color = skin.panelEdge.withValues(alpha: 0.10);
    switch (skin.pattern) {
      case BgPattern.none:
        break;
      case BgPattern.scanlines:
        final line = Paint()..color = Colors.black.withValues(alpha: 0.22);
        for (double y = 0; y < size.height; y += 3) {
          canvas.drawRect(Rect.fromLTWH(0, y, size.width, 1), line);
        }
        canvas.drawRect(
            rect,
            Paint()
              ..shader = RadialGradient(
                colors: [Colors.transparent, Colors.black.withValues(alpha: 0.55)],
                stops: const [0.6, 1],
              ).createShader(rect));
      case BgPattern.grid:
        // synthwave floor receding to a horizon
        final horizon = size.height * 0.45;
        final p = Paint()
          ..color = skin.accent.withValues(alpha: 0.25)
          ..strokeWidth = 1;
        canvas.drawCircle(Offset(size.width / 2, horizon), size.width * 0.16,
            Paint()..shader = LinearGradient(colors: [skin.accent2.withValues(alpha: 0.5), skin.accent.withValues(alpha: 0.1)], begin: Alignment.topCenter, end: Alignment.bottomCenter).createShader(Rect.fromCircle(center: Offset(size.width / 2, horizon), radius: size.width * 0.16)));
        canvas.drawRect(Rect.fromLTWH(0, horizon, size.width, size.height - horizon), Paint()..color = skin.bgBottom);
        for (var i = -20; i <= 20; i++) {
          canvas.drawLine(Offset(size.width / 2 + i * 8, horizon), Offset(size.width / 2 + i * size.width / 8, size.height), p);
        }
        for (var i = 0; i < 14; i++) {
          final f = ((i + t * 4) % 14) / 14;
          final y = horizon + (size.height - horizon) * f * f;
          canvas.drawLine(Offset(0, y), Offset(size.width, y), p);
        }
      case BgPattern.stars:
        final rnd = math.Random(42);
        for (var i = 0; i < 160; i++) {
          final x = rnd.nextDouble() * size.width;
          final y = rnd.nextDouble() * size.height;
          final tw = 0.5 + 0.5 * math.sin(t * math.pi * 2 * (1 + rnd.nextInt(4)) + i);
          canvas.drawCircle(Offset(x, y), 0.6 + rnd.nextDouble() * 1.4,
              Paint()..color = Colors.white.withValues(alpha: 0.25 + 0.6 * tw));
        }
      case BgPattern.checker:
        const s = 48.0;
        final p = Paint()..color = Colors.white.withValues(alpha: 0.07);
        for (double y = 0; y < size.height; y += s) {
          for (double x = 0; x < size.width; x += s) {
            if (((x / s).floor() + (y / s).floor()) % 2 == 0) canvas.drawRect(Rect.fromLTWH(x, y, s, s), p);
          }
        }
      case BgPattern.dots:
        // ruled notebook paper with a margin line
        final rule = Paint()..color = const Color(0xFF8FB3E8).withValues(alpha: 0.5);
        for (double y = 40; y < size.height; y += 28) {
          canvas.drawRect(Rect.fromLTWH(0, y, size.width, 1), rule);
        }
        canvas.drawRect(Rect.fromLTWH(64, 0, 1.5, size.height), Paint()..color = const Color(0xFFE63946).withValues(alpha: 0.5));
      case BgPattern.waves:
        for (var k = 0; k < 6; k++) {
          final path = Path()..moveTo(0, size.height);
          final base = size.height * (0.35 + k * 0.12);
          for (double x = 0; x <= size.width; x += 8) {
            path.lineTo(x, base + math.sin(x / (90 + k * 20) + t * math.pi * 2 + k) * (18 + k * 4));
          }
          path
            ..lineTo(size.width, size.height)
            ..close();
          canvas.drawPath(path, Paint()..color = Color.lerp(skin.accent, skin.accent2, k / 6)!.withValues(alpha: 0.12));
        }
      case BgPattern.bubbles:
        final rnd = math.Random(7);
        for (var i = 0; i < 26; i++) {
          final x = rnd.nextDouble() * size.width;
          final speed = 0.5 + rnd.nextDouble();
          final y = size.height - ((rnd.nextDouble() + t * speed) % 1.0) * (size.height + 120) + 60;
          final r = 10 + rnd.nextDouble() * 40;
          canvas.drawCircle(Offset(x, y), r, Paint()..color = (i.isEven ? skin.accent : skin.accent2).withValues(alpha: 0.13));
          canvas.drawCircle(Offset(x - r * 0.3, y - r * 0.3), r * 0.2, Paint()..color = Colors.white.withValues(alpha: 0.35));
        }
      case BgPattern.plaid:
        final a = Paint()..color = Colors.black.withValues(alpha: 0.28);
        final b = Paint()..color = skin.accent.withValues(alpha: 0.06);
        for (double x = 0; x < size.width; x += 90) {
          canvas.drawRect(Rect.fromLTWH(x, 0, 36, size.height), a);
          canvas.drawRect(Rect.fromLTWH(x + 50, 0, 4, size.height), b);
        }
        for (double y = 0; y < size.height; y += 90) {
          canvas.drawRect(Rect.fromLTWH(0, y, size.width, 36), a);
          canvas.drawRect(Rect.fromLTWH(0, y + 50, size.width, 4), b);
        }
    }
    if (skin.pattern != BgPattern.none && skin.pattern != BgPattern.dots) {
      // a little grain so flat gradients don't band
      final rnd = math.Random(1);
      for (var i = 0; i < 300; i++) {
        canvas.drawRect(Rect.fromLTWH(rnd.nextDouble() * size.width, rnd.nextDouble() * size.height, 1, 1), ink);
      }
    }
  }

  @override
  bool shouldRepaint(SkinBgPainter o) => o.skin != skin || o.t != t;
}

/// LCD strip with a scrolling marquee, in the skin's display colours.
class SkinLcd extends StatefulWidget {
  const SkinLcd({super.key, required this.text, this.trailing, this.height = 34});
  final String text;
  final Widget? trailing;
  final double height;

  @override
  State<SkinLcd> createState() => _SkinLcdState();
}

class _SkinLcdState extends State<SkinLcd> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(seconds: 14))..repeat();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    final style = TextStyle(
      fontFamily: skinFonts['mono']!.first,
      fontFamilyFallback: skinFonts['mono'],
      color: skin.lcdText,
      fontSize: widget.height * 0.42,
      letterSpacing: 1.5,
      shadows: skin.glow || skin.dark ? [Shadow(color: skin.lcdText.withValues(alpha: 0.8), blurRadius: 6)] : null,
    );
    return Container(
      height: widget.height,
      decoration: BoxDecoration(
        color: skin.lcdBg,
        borderRadius: BorderRadius.circular(skin.shape == PanelShape.bevel ? 2 : 8),
        border: Border.all(color: Colors.black.withValues(alpha: 0.5), width: 1.5),
        boxShadow: [BoxShadow(color: skin.lcdText.withValues(alpha: 0.08), blurRadius: 4, spreadRadius: -2)],
      ),
      padding: const EdgeInsets.symmetric(horizontal: 10),
      child: Row(
        children: [
          Expanded(
            child: LayoutBuilder(builder: (context, c) {
              final tp = TextPainter(text: TextSpan(text: widget.text, style: style), textDirection: TextDirection.ltr)
                ..layout();
              if (tp.width <= c.maxWidth) {
                return Align(alignment: Alignment.centerLeft, child: Text(widget.text, style: style, maxLines: 1));
              }
              final gap = 60.0;
              final total = tp.width + gap;
              return ClipRect(
                child: AnimatedBuilder(
                  animation: _c,
                  builder: (_, __) {
                    final dx = -(_c.value * total);
                    return OverflowBox(
                      alignment: Alignment.centerLeft,
                      maxWidth: double.infinity,
                      child: Transform.translate(
                        offset: Offset(dx, 0),
                        child: Row(mainAxisSize: MainAxisSize.min, children: [
                          Text(widget.text, style: style, maxLines: 1),
                          SizedBox(width: gap),
                          Text(widget.text, style: style, maxLines: 1),
                        ]),
                      ),
                    );
                  },
                ),
              );
            }),
          ),
          if (widget.trailing != null) ...[
            const SizedBox(width: 8),
            DefaultTextStyle(style: style, child: widget.trailing!),
          ],
        ],
      ),
    );
  }
}

/// Decorative spectrum-style bars. They dance while music plays and settle when paused.
class SkinVisualizer extends StatefulWidget {
  const SkinVisualizer({super.key, required this.playing, this.bars = 16, this.height = 28, this.width = 80});
  final bool playing;
  final int bars;
  final double height;
  final double width;

  @override
  State<SkinVisualizer> createState() => _SkinVisualizerState();
}

class _SkinVisualizerState extends State<SkinVisualizer> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(seconds: 4));

  @override
  void didUpdateWidget(covariant SkinVisualizer old) {
    super.didUpdateWidget(old);
    _sync();
  }

  @override
  void initState() {
    super.initState();
    _sync();
  }

  void _sync() {
    if (widget.playing && !_c.isAnimating) {
      _c.repeat();
    } else if (!widget.playing && _c.isAnimating) {
      _c.stop();
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    return SizedBox(
      width: widget.width,
      height: widget.height,
      child: AnimatedBuilder(
        animation: _c,
        builder: (_, __) => CustomPaint(
          painter: _VizPainter(skin, _c.value, widget.bars, widget.playing),
        ),
      ),
    );
  }
}

class _VizPainter extends CustomPainter {
  _VizPainter(this.skin, this.t, this.bars, this.playing);
  final Skin skin;
  final double t;
  final int bars;
  final bool playing;

  @override
  void paint(Canvas canvas, Size size) {
    final bw = size.width / bars;
    for (var i = 0; i < bars; i++) {
      final ph = t * math.pi * 2;
      final v = playing
          ? (0.25 +
                  0.35 * (0.5 + 0.5 * math.sin(ph * 3 + i * 0.9)) +
                  0.4 * (0.5 + 0.5 * math.sin(ph * 7 + i * 2.3 + math.cos(ph * 2))) * (1 - i / bars * 0.6))
              .clamp(0.05, 1.0)
          : 0.06;
      final h = size.height * v;
      final segs = (h / 3).floor();
      for (var s = 0; s < segs; s++) {
        final y = size.height - (s + 1) * 3;
        final c = Color.lerp(skin.lcdText, skin.accent2, s / (size.height / 3))!;
        canvas.drawRect(Rect.fromLTWH(i * bw + 1, y, bw - 2, 2), Paint()..color = c);
      }
    }
  }

  @override
  bool shouldRepaint(_VizPainter o) => true;
}
