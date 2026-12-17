import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../icon_packs/logo_glyph.dart';
import 'theme_pack.dart';

/// Draws an imported theme's [ThemeMotif]s behind [child], clipped to it.
/// With none, it is just [child].
class ThemeMotifs extends StatelessWidget {
  const ThemeMotifs({
    required this.motifs,
    required this.child,
    this.scale = 1,
    this.brightness,
    super.key,
  });

  final List<ThemeMotif> motifs;
  final Widget child;

  /// Shrinks the shapes for a small preview of the card.
  final double scale;

  /// The palette being previewed; the active theme's when null.
  final Brightness? brightness;

  @override
  Widget build(BuildContext context) {
    if (motifs.isEmpty) return child;
    return ClipRect(
      child: CustomPaint(
        painter: _MotifPainter(
          motifs,
          brightness ?? Theme.of(context).brightness,
          scale,
        ),
        child: child,
      ),
    );
  }
}

class _MotifPainter extends CustomPainter {
  _MotifPainter(this.motifs, this.brightness, this.scale);

  final List<ThemeMotif> motifs;
  final Brightness brightness;
  final double scale;

  @override
  void paint(Canvas canvas, Size size) {
    for (final m in motifs) {
      canvas
        ..save()
        ..translate(size.width * m.x, size.height * m.y)
        ..rotate(m.turn * math.pi / 180)
        // Shapes are drawn on a 24×24 grid, centred on (x, y).
        ..scale(m.size * scale / 24)
        ..translate(-12, -12)
        ..drawPath(
          LogoMark.pathOf(m.path),
          Paint()..color = m.colorOn(brightness).withValues(alpha: m.opacity),
        )
        ..restore();
    }
  }

  @override
  bool shouldRepaint(_MotifPainter old) =>
      old.motifs != motifs ||
      old.brightness != brightness ||
      old.scale != scale;
}
