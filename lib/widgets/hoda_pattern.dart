import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../theme/hoda_theme.dart';

/// Alternating eight-point stars and cross-shaped tiles, drawn as one lattice.
class HodaPatternPainter extends CustomPainter {
  const HodaPatternPainter({
    required this.color,
    this.tile = 78,
    this.strokeWidth = 1,
    this.drawStars = true,
    this.drawGrid = true,
  });

  final Color color;
  final double tile;
  final double strokeWidth;
  final bool drawStars;
  final bool drawGrid;

  // One immutable path per configuration, shared by all card sizes and themes.
  static final _motifs = <(bool, bool), Path>{};
  Path get _motif => _motifs.putIfAbsent((drawStars, drawGrid), () {
        final path = Path();
        if (drawStars) {
          for (var i = 0; i < 16; i++) {
            final r =
                i.isEven ? 42.0 : 42.0 / math.sqrt2 / math.cos(math.pi / 8);
            final x = math.cos(i * math.pi / 8) * r;
            final y = math.sin(i * math.pi / 8) * r;
            if (i == 0) {
              path.moveTo(x, y);
            } else {
              path.lineTo(x, y);
            }
          }
          path.close();
        }
        if (drawGrid) {
          // A cross lies halfway to the next star. Its four tips meet the
          // surrounding frames. Each diagonal bridge belongs to its upper star.
          for (var i = 0; i < 4; i++) {
            final q = Path()
              ..moveTo(64, 0)
              ..lineTo(48, 16)
              ..lineTo(48, 48)
              ..lineTo(16, 48)
              ..lineTo(0, 64);
            final arm = Path()
              ..moveTo(48, 0)
              ..lineTo(32, 16)
              ..lineTo(16, 16)
              ..lineTo(16, 32)
              ..lineTo(0, 48);
            final rotation = Matrix4.rotationZ(i * math.pi / 2).storage;
            path.addPath(q.transform(rotation), Offset.zero);
            path.addPath(arm.transform(rotation), const Offset(112, 0));
          }
          path
            ..moveTo(48, 48)
            ..lineTo(64, 64)
            ..moveTo(-48, 48)
            ..lineTo(-64, 64);
        }
        return path;
      });

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty || tile <= 0) return;
    final step = tile * 0.92;
    final scale = step / 112;
    final stroke = Paint()
      ..style = PaintingStyle.stroke
      ..color = color
      ..strokeWidth = strokeWidth / scale
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final motif = _motif;
    canvas.save();
    canvas.clipRect(Offset.zero & size);
    canvas.scale(scale);
    for (var row = -1; row <= (size.height / step).ceil(); row++) {
      canvas.save();
      canvas.translate(row.isEven ? -168 : -56, row * 112 + 56);
      for (var x = -1; x <= (size.width / (2 * step)).ceil(); x++) {
        canvas.drawPath(motif, stroke);
        canvas.translate(224, 0);
      }
      canvas.restore();
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(HodaPatternPainter oldDelegate) =>
      oldDelegate.color != color ||
      oldDelegate.tile != tile ||
      oldDelegate.strokeWidth != strokeWidth ||
      oldDelegate.drawStars != drawStars ||
      oldDelegate.drawGrid != drawGrid;
}

/// A non-interactive ornament layer, meant to be dropped into a [Stack].
class PatternLayer extends StatelessWidget {
  const PatternLayer({
    super.key,
    this.color,
    this.tile = 78,
    this.opacity = 1,
    this.drawGrid = true,
  });

  final Color? color;
  final double tile;
  final double opacity;
  final bool drawGrid;

  @override
  Widget build(BuildContext context) {
    final HodaPalette palette = HodaPalette.of(context);
    return IgnorePointer(
      child: RepaintBoundary(
        child: CustomPaint(
          size: Size.infinite,
          painter: HodaPatternPainter(
            color: (color ?? palette.pattern).withOpacity(
              ((color ?? palette.pattern).opacity * opacity).clamp(0.0, 1.0),
            ),
            tile: tile,
            drawGrid: true,
            strokeWidth: drawGrid ? 1.05 : 0.8,
          ),
        ),
      ),
    );
  }
}

/// The ambient app background: vertical paper/night gradient, two soft glow
/// blobs and the star lattice. Every screen wraps its body in this so the whole
/// app shares one atmosphere.
class HodaBackground extends StatelessWidget {
  const HodaBackground({
    super.key,
    required this.child,
    this.showPattern = true,
    this.showGlow = true,
  });

  final Widget child;
  final bool showPattern;
  final bool showGlow;

  @override
  Widget build(BuildContext context) {
    final HodaPalette palette = HodaPalette.of(context);
    return DecoratedBox(
      decoration: BoxDecoration(gradient: palette.pageGradient),
      child: Stack(
        children: <Widget>[
          if (showGlow) ...<Widget>[
            Positioned(
              top: -140,
              right: -110,
              child: _Glow(color: palette.glowA, size: 340),
            ),
            Positioned(
              bottom: -170,
              left: -130,
              child: _Glow(color: palette.glowB, size: 380),
            ),
          ],
          if (showPattern) const Positioned.fill(child: PatternLayer()),
          Positioned.fill(child: child),
        ],
      ),
    );
  }
}

class _Glow extends StatelessWidget {
  const _Glow({required this.color, required this.size});

  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          gradient: RadialGradient(
            colors: <Color>[color, color.withOpacity(0)],
          ),
        ),
      ),
    );
  }
}

/// A gold hairline with a small rosette in the middle — used to close sections
/// the way a manuscript page would.
class OrnamentDivider extends StatelessWidget {
  const OrnamentDivider({super.key, this.color, this.width = 180});

  final Color? color;
  final double width;

  @override
  Widget build(BuildContext context) {
    final HodaPalette palette = HodaPalette.of(context);
    final Color c = color ?? palette.accent;
    Widget line(bool toCenter) => Expanded(
          child: Container(
            height: 1,
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: <Color>[
                  toCenter ? c.withOpacity(0) : c.withOpacity(0.6),
                  toCenter ? c.withOpacity(0.6) : c.withOpacity(0),
                ],
              ),
            ),
          ),
        );

    return SizedBox(
      width: width,
      child: Row(
        children: <Widget>[
          line(true),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: Transform.rotate(
              angle: math.pi / 4,
              child: Container(
                width: 7,
                height: 7,
                decoration: BoxDecoration(
                  color: c.withOpacity(0.75),
                  borderRadius: BorderRadius.circular(1.5),
                ),
              ),
            ),
          ),
          line(false),
        ],
      ),
    );
  }
}
