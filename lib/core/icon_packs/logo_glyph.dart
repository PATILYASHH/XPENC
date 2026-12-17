import 'package:flutter/material.dart';
import 'package:path_parsing/path_parsing.dart';

import 'icon_pack.dart';
import 'logo_library.dart';

/// A pack logo ([IconPack.keyFor]) in the same [size] square an [Icon]
/// takes, so it stands in for one without shifting the row around it: the
/// brand's mark on a disc of its colour. Logos keep their own colours —
/// a tint meant for an icon doesn't apply.
///
/// When the logo's pack isn't installed (removed, or a backup restored on
/// another phone) it is a grey disc with the logo's first letter.
class LogoGlyph extends StatelessWidget {
  const LogoGlyph(this.logoKey, {required this.size, super.key});

  final String logoKey;
  final double size;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<int>(
    valueListenable: LogoLibrary.changes,
    builder: (context, _, _) {
      final logo = LogoLibrary.lookup(logoKey);
      final cs = Theme.of(context).colorScheme;
      final disc = logo == null
          ? cs.surfaceContainerHighest
          : Color(logo.color);
      // A near-black disc on a dark screen needs an edge to be seen.
      final dark = Theme.of(context).brightness == Brightness.dark;
      final edge = dark && disc.computeLuminance() < 0.03;
      return Semantics(
        label: LogoLibrary.labelOf(logoKey),
        child: SizedBox.square(
          dimension: size,
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: disc,
              shape: BoxShape.circle,
              border: edge
                  ? Border.all(color: cs.onSurface.withValues(alpha: 0.18))
                  : null,
            ),
            child: Center(
              child: logo == null
                  ? LogoMark.letter(
                      LogoLibrary.labelOf(logoKey),
                      size: size * 0.62,
                      color: cs.onSurfaceVariant,
                    )
                  : LogoMark(logo, size: size * 0.62, color: inkOn(disc)),
            ),
          ),
        ),
      );
    },
  );

  /// White, or black on a light brand colour (Wise's green, Shell's
  /// yellow) where white would wash out.
  static Color inkOn(Color disc) =>
      disc.computeLuminance() > 0.5 ? const Color(0xE6000000) : Colors.white;
}

/// Just the mark (or monogram) of [logo], in [color], filling [size] — for
/// a tile that already supplies the coloured background (Glass's icon
/// tiles).
class LogoMark extends StatelessWidget {
  const LogoMark(
    PackLogo this.logo, {
    required this.size,
    required this.color,
    super.key,
  }) : letter = null;

  /// The first letter of [label], for a logo whose pack is missing.
  LogoMark.letter(
    String label, {
    required this.size,
    required this.color,
    super.key,
  }) : logo = null,
       letter = label.isEmpty ? '?' : String.fromCharCode(label.runes.first);

  final PackLogo? logo;
  final String? letter;
  final double size;
  final Color color;

  /// Parsed once per mark: a list redraws the same few logos constantly.
  static final Map<String, Path> _paths = {};

  /// [data] — SVG path data on a 24×24 grid — as a path; empty if it won't
  /// parse.
  static Path pathOf(String data) => _paths.putIfAbsent(data, () {
    final proxy = _PathProxy();
    try {
      writeSvgPathDataToPath(data, proxy);
    } catch (_) {
      // A mark that won't parse draws nothing; the disc still shows.
    }
    return proxy.path;
  });

  @override
  Widget build(BuildContext context) {
    final path = logo?.path;
    if (path != null) {
      return SizedBox.square(
        dimension: size,
        child: CustomPaint(painter: _MarkPainter(pathOf(path), color)),
      );
    }
    final text = logo?.text ?? letter!;
    return SizedBox.square(
      dimension: size,
      child: Center(
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            text,
            maxLines: 1,
            textScaler: TextScaler.noScaling,
            style: TextStyle(
              color: color,
              fontWeight: FontWeight.w800,
              // Longer monograms ("IRCTC" is cut to 4) shrink to fit.
              fontSize: size * (text.runes.length <= 1 ? 0.9 : 0.62),
              height: 1,
              letterSpacing: -0.3,
            ),
          ),
        ),
      ),
    );
  }
}

class _MarkPainter extends CustomPainter {
  _MarkPainter(this.path, this.color);

  final Path path;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    // Marks are drawn on a 24×24 grid.
    final scale = size.shortestSide / 24;
    canvas
      ..save()
      ..scale(scale);
    canvas.drawPath(path, Paint()..color = color);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_MarkPainter old) =>
      old.path != path || old.color != color;
}

class _PathProxy extends PathProxy {
  final Path path = Path()..fillType = PathFillType.nonZero;

  @override
  void moveTo(double x, double y) => path.moveTo(x, y);

  @override
  void lineTo(double x, double y) => path.lineTo(x, y);

  @override
  void cubicTo(
    double x1,
    double y1,
    double x2,
    double y2,
    double x3,
    double y3,
  ) => path.cubicTo(x1, y1, x2, y2, x3, y3);

  @override
  void close() => path.close();
}
