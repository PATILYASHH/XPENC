import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';

/// One budget on a ring widget: its colour and icon, and how much of it is
/// spent (1.0 = all of it; more = over).
typedef RingSlice = ({Color color, IconData icon, double fraction});

/// Draws the charts of the ring widgets as pictures, since a home-screen
/// widget (RemoteViews) can't draw an arc. Only the ring itself is drawn:
/// every figure and name is real text in the widget's layout, so it stays
/// sharp at any widget size and follows the phone's light/dark theme. The
/// ring works on either — category colours on a see-through background.
abstract final class WidgetCharts {
  /// Square, in pixels. A picture travels to the launcher whole, and a
  /// widget update over ~1 MB is dropped: 384² × 4 bytes stays well under.
  static const size = 384.0;

  /// The percent labels' font; null is the platform's own. Set only by
  /// `tool/widget_previews/`, where there is no platform font.
  static String? fontFamily;

  /// The Budget ring (GitHub #256, the sketch in the thread): one arc per
  /// budget, each filled as far as that budget is spent, with its icon on
  /// it and its percent beside it. Over budget, the arc fills and the
  /// percent turns red.
  static void paintBudgetRing(Canvas canvas, Size box, List<RingSlice> slices) {
    final center = box.center(Offset.zero);
    final scale = box.shortestSide / size;
    final band = 30 * scale;
    // Room outside the ring for a "100%" beside it, left and right.
    final radius = box.shortestSide / 2 - 76 * scale;
    final rect = Rect.fromCircle(center: center, radius: radius);

    if (slices.isEmpty) {
      canvas.drawCircle(
        center,
        radius,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = band
          ..color = const Color(0x339CA3AF),
      );
      return;
    }

    final gap = slices.length == 1 ? 0.0 : 0.07;
    final each = 2 * math.pi / slices.length;
    for (var i = 0; i < slices.length; i++) {
      final s = slices[i];
      final start = -math.pi / 2 + i * each + gap / 2;
      final sweep = each - gap;
      final stroke = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = band
        ..strokeCap = StrokeCap.butt;
      canvas.drawArc(
        rect,
        start,
        sweep,
        false,
        stroke..color = s.color.withValues(alpha: 0.22),
      );
      final filled = sweep * s.fraction.clamp(0.0, 1.0);
      if (filled > 0) {
        canvas.drawArc(rect, start, filled, false, stroke..color = s.color);
      }

      final mid = start + sweep / 2;
      Offset at(double r) =>
          center + Offset(math.cos(mid) * r, math.sin(mid) * r);

      // The icon, in a badge on the arc.
      final badge = at(radius);
      canvas.drawCircle(badge, 19 * scale, Paint()..color = Colors.white);
      canvas.drawCircle(badge, 16 * scale, Paint()..color = s.color);
      _icon(canvas, s.icon, badge, 18 * scale, Colors.white);

      // The percent, just outside the ring.
      final over = s.fraction > 1.0;
      _text(
        canvas,
        '${(s.fraction * 100).round()}%',
        at(radius + band / 2 + 30 * scale),
        26 * scale,
        over ? const Color(0xFFDC2626) : s.color,
      );
    }
  }

  /// The Budget rings (GitHub #256): up to three budgets as rings inside
  /// one another, each closing as its budget is spent. Past 100% the ring
  /// laps itself, a darker stroke showing how far over.
  static void paintRings(Canvas canvas, Size box, List<RingSlice> slices) {
    final center = box.center(Offset.zero);
    final scale = box.shortestSide / size;
    final band = 42 * scale;
    final step = band + 8 * scale;
    var radius = box.shortestSide / 2 - band / 2 - 4 * scale;

    for (final s in slices.take(3)) {
      final rect = Rect.fromCircle(center: center, radius: radius);
      final stroke = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = band
        ..strokeCap = StrokeCap.round;
      canvas.drawCircle(
        center,
        radius,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = band
          ..color = s.color.withValues(alpha: 0.22),
      );
      final first = s.fraction.clamp(0.0, 1.0);
      if (first > 0) {
        canvas.drawArc(
          rect,
          -math.pi / 2,
          2 * math.pi * first,
          false,
          stroke..color = s.color,
        );
      }
      if (s.fraction > 1.0) {
        final lap = (s.fraction - 1.0).clamp(0.0, 1.0);
        canvas.drawArc(
          rect,
          -math.pi / 2,
          2 * math.pi * lap,
          false,
          stroke..color = Color.lerp(s.color, Colors.black, 0.35)!,
        );
      }
      _icon(
        canvas,
        s.icon,
        center + Offset(0, -radius),
        band * 0.55,
        Colors.white,
      );
      radius -= step;
    }
  }

  static void _icon(
    Canvas canvas,
    IconData icon,
    Offset center,
    double size,
    Color color,
  ) {
    final painter = TextPainter(
      textDirection: TextDirection.ltr,
      text: TextSpan(
        text: String.fromCharCode(icon.codePoint),
        style: TextStyle(
          fontFamily: icon.fontFamily,
          package: icon.fontPackage,
          fontSize: size,
          color: color,
          height: 1,
        ),
      ),
    )..layout();
    painter.paint(
      canvas,
      center - Offset(painter.width / 2, painter.height / 2),
    );
  }

  static void _text(
    Canvas canvas,
    String text,
    Offset center,
    double size,
    Color color,
  ) {
    final painter = TextPainter(
      textDirection: TextDirection.ltr,
      text: TextSpan(
        text: text,
        style: TextStyle(
          fontFamily: fontFamily,
          fontSize: size,
          fontWeight: FontWeight.w800,
          color: color,
          height: 1,
        ),
      ),
    )..layout();
    painter.paint(
      canvas,
      center - Offset(painter.width / 2, painter.height / 2),
    );
  }

  /// [paint] at [size]², as PNG bytes.
  static Future<List<int>> png(
    void Function(Canvas canvas, Size box) paint,
  ) async {
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    paint(canvas, const Size(size, size));
    final picture = recorder.endRecording();
    final image = await picture.toImage(size.toInt(), size.toInt());
    try {
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      return bytes!.buffer.asUint8List();
    } finally {
      image.dispose();
      picture.dispose();
    }
  }

  /// Writes [bytes] as [name] in the app's own files, where the widget
  /// reads it from, and returns the path.
  static Future<String> save(String name, List<int> bytes) async {
    final dir = Directory(
      '${(await getApplicationSupportDirectory()).path}/widgets',
    );
    await dir.create(recursive: true);
    final file = File('${dir.path}/$name');
    await file.writeAsBytes(bytes, flush: true);
    return file.path;
  }
}
