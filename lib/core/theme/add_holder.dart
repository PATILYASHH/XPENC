import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../icon_packs/logo_glyph.dart';
import 'snow_motion.dart';
import 'theme_effects.dart';

/// Someone holding the ➕ ([child]), under an imported theme that brings one
/// along: their body behind it, their head and hands in front. The head tilts
/// as things are moved ([SnowMotion]), and they blink now and then. Purely
/// to look at: the ➕ keeps every touch.
///
/// Just [child] under any other theme.
class AddHolder extends StatelessWidget {
  const AddHolder({required this.child, super.key});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final holder = ThemeEffects.of(context)?.holder;
    if (holder == null) return child;
    final brightness = Theme.of(context).brightness;
    Widget art({required bool front}) => Positioned.fill(
      child: IgnorePointer(
        child: RepaintBoundary(
          child: CustomPaint(
            painter: _HolderPainter(
              holder: holder,
              brightness: brightness,
              front: front,
            ),
          ),
        ),
      ),
    );
    return Stack(
      clipBehavior: Clip.none,
      fit: StackFit.passthrough,
      children: [art(front: false), child, art(front: true)],
    );
  }
}

class _HolderPainter extends CustomPainter {
  _HolderPainter({
    required this.holder,
    required this.brightness,
    required this.front,
    // Nothing behind the button moves.
  }) : super(repaint: front ? SnowMotion.instance : null);

  final ThemeHolder holder;
  final Brightness brightness;
  final bool front;

  @override
  void paint(Canvas canvas, Size size) {
    void draw(ThemeShapePaint part) => canvas.drawPath(
      LogoMark.pathOf(part.path),
      Paint()..color = part.on(brightness),
    );
    canvas
      ..save()
      ..translate(size.width / 2, size.height / 2)
      ..scale(holder.size / 24)
      ..translate(-12, -holder.y);
    if (!front) {
      holder.behind.forEach(draw);
      canvas.restore();
      return;
    }
    final motion = SnowMotion.instance, t = motion.time;
    // The head tilts about the neck, just over the button.
    final neck = holder.y - 4.5;
    canvas
      ..save()
      ..translate(12, neck + motion.y * 0.03)
      ..rotate(motion.x * 0.02 + 0.035 * math.sin(t * 1.3))
      ..translate(-12, -neck);
    holder.head.forEach(draw);
    if (holder.eyes case final eyes? when t % 4.3 > 0.14) draw(eyes);
    canvas.restore();
    holder.front.forEach(draw);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_HolderPainter old) =>
      old.holder != holder || old.brightness != brightness;
}
