import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../icon_packs/logo_glyph.dart';
import 'snow_motion.dart';
import 'theme_clock.dart';
import 'theme_pack.dart';

/// Draws an imported theme's [ThemeMotif]s behind [child], clipped to it,
/// moving the ones that move. With none, it is just [child].
class ThemeMotifs extends StatelessWidget {
  const ThemeMotifs({
    required this.motifs,
    required this.child,
    this.scale = 1,
    this.brightness,
    this.animate = true,
    super.key,
  });

  final List<ThemeMotif> motifs;
  final Widget child;

  /// Shrinks the shapes for a small preview of the card.
  final double scale;

  /// The palette being previewed; the active theme's when null.
  final Brightness? brightness;

  /// False for a preview, which stands still.
  final bool animate;

  @override
  Widget build(BuildContext context) {
    if (motifs.isEmpty) return child;
    final b = brightness ?? Theme.of(context).brightness;
    final moves = animate && motifs.any((m) => m.move != null);
    return ClipRect(
      child: Stack(
        children: [
          // Its own layer, so moving it never redraws the card's content.
          Positioned.fill(
            child: RepaintBoundary(
              child: ThemeClock(
                running: moves,
                builder: (_, clock) => CustomPaint(
                  painter: _MotifPainter(motifs, b, scale, clock),
                ),
              ),
            ),
          ),
          child,
        ],
      ),
    );
  }
}

class _MotifPainter extends CustomPainter {
  _MotifPainter(this.motifs, this.brightness, this.scale, this.clock)
    : super(repaint: clock);

  final List<ThemeMotif> motifs;
  final Brightness brightness;
  final double scale;
  final ValueListenable<double> clock;

  @override
  void paint(Canvas canvas, Size size) {
    final t = clock.value;
    for (final m in motifs) {
      // Shapes sharing a place move as one: a bauble with its thread.
      final phase = m.x * 9;
      final side = m.size * scale;
      var turn = m.turn * math.pi / 180;
      var alpha = m.opacity;
      var dy = 0.0;
      canvas
        ..save()
        ..translate(size.width * m.x, size.height * m.y);
      switch (m.move) {
        case MotifMove.swing:
          // Hung by its top edge.
          canvas
            ..translate(0, -side / 2)
            ..rotate(
              math.sin(t * 1.3 + phase) * 0.12 + SnowMotion.instance.x * 0.03,
            )
            ..translate(0, side / 2);
        case MotifMove.rock:
          canvas
            ..translate(0, side / 2)
            ..rotate(
              math.sin(t * 1.1 + phase) * 0.03 + SnowMotion.instance.x * 0.012,
            )
            ..translate(0, -side / 2);
        case MotifMove.twinkle:
          alpha *= 0.65 + 0.35 * math.sin(t * 2.2 + phase);
        case MotifMove.spin:
          turn += t * 0.35;
        case MotifMove.float:
          dy = math.sin(t * 1.1 + phase) * side * 0.05;
        case null:
          break;
      }
      canvas
        ..translate(0, dy)
        ..rotate(turn)
        // Shapes are drawn on a 24×24 grid, centred on (x, y).
        ..scale(side / 24)
        ..translate(-12, -12)
        ..drawPath(
          LogoMark.pathOf(m.path),
          Paint()..color = m.colorOn(brightness).withValues(alpha: alpha),
        )
        ..restore();
    }
  }

  @override
  bool shouldRepaint(_MotifPainter old) =>
      old.motifs != motifs ||
      old.brightness != brightness ||
      old.scale != scale ||
      old.clock != clock;
}
