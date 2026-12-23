import 'package:flutter/material.dart';

import '../icon_packs/logo_glyph.dart';
import 'theme_effects.dart';

/// A theme's [ThemeMask] in a row, where a hidden amount would be: drawn
/// shapes rather than emoji, so they look the same on every phone and on
/// the web, sharp at any size, in the theme's own colours.
class ThemeMaskGlyphs extends StatelessWidget {
  const ThemeMaskGlyphs({required this.mask, required this.size, super.key});

  final ThemeMask mask;

  /// Of each glyph; about the height of the figure it stands in for.
  final double size;

  @override
  Widget build(BuildContext context) {
    final brightness = Theme.of(context).brightness;
    final glyph = CustomPaint(
      size: Size.square(size),
      painter: _MaskPainter(mask, brightness),
    );
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var i = 0; i < mask.count; i++) ...[
          if (i > 0) SizedBox(width: size * 0.06),
          glyph,
        ],
      ],
    );
  }
}

class _MaskPainter extends CustomPainter {
  _MaskPainter(this.mask, this.brightness);

  final ThemeMask mask;
  final Brightness brightness;

  @override
  void paint(Canvas canvas, Size size) {
    canvas
      ..save()
      ..scale(size.width / 24, size.height / 24);
    for (final part in mask.parts) {
      canvas.drawPath(
        LogoMark.pathOf(part.path),
        Paint()
          ..color = part.on(brightness)
          ..isAntiAlias = true,
      );
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_MaskPainter old) =>
      old.mask != mask || old.brightness != brightness;
}
