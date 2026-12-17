import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/material.dart';

import '../../core/theme/app_motion.dart';

/// A small, axis-less trend line with a gradient wash beneath it.
///
/// It answers one question — "which way is this going?" — so it carries no
/// labels, no grid and no scale. Read the number above it for the value.
class Sparkline extends StatelessWidget {
  const Sparkline({
    required this.values,
    required this.color,
    required this.background,
    this.height = 64,
    this.snow,
    super.key,
  });

  /// Oldest first. Fewer than two points draws nothing: a single point is not
  /// a trend.
  final List<double> values;
  final Color color;

  /// Painted behind the leading dot so the line never touches it.
  final Color background;
  final double height;

  /// Under an imported theme with snow, the line is a snowdrift of [SnowLine.white]
  /// instead, lit from its crest by the way it is going: one colour on every
  /// climb, the other on every fall.
  final SnowLine? snow;

  @override
  Widget build(BuildContext context) {
    if (values.length < 2) return SizedBox(height: height);

    if (MediaQuery.disableAnimationsOf(context)) {
      return SizedBox(height: height, child: _paint(1));
    }

    return SizedBox(
      height: height,
      child: TweenAnimationBuilder<double>(
        tween: Tween(begin: 0, end: 1),
        duration: AppMotion.capped(
          context,
          const Duration(milliseconds: 900),
        ),
        curve: Curves.easeOutCubic,
        builder: (context, t, _) => _paint(t),
      ),
    );
  }

  Widget _paint(double t) => CustomPaint(
        size: Size.infinite,
        painter: _SparklinePainter(
          values: values,
          color: color,
          background: background,
          progress: t,
          snow: snow,
        ),
      );
}

typedef SnowLine = ({Color white, Color rising, Color falling});

class _SparklinePainter extends CustomPainter {
  _SparklinePainter({
    required this.values,
    required this.color,
    required this.background,
    required this.progress,
    this.snow,
  });

  final List<double> values;
  final Color color;
  final Color background;

  /// 0 → nothing drawn, 1 → the whole line. Sweeps left to right.
  final double progress;
  final SnowLine? snow;

  static const _padX = 6.0;
  static const _padTop = 10.0;
  static const _padBottom = 8.0;

  @override
  void paint(Canvas canvas, Size size) {
    final points = _points(size);
    if (points.length < 2) return;

    final line = Path()..moveTo(points.first.dx, points.first.dy);
    for (var i = 1; i < points.length; i++) {
      final prev = points[i - 1];
      final p = points[i];
      // Control points share the midpoint's x, which flattens the tangent at
      // every sample — the curve eases between values without overshooting them.
      final midX = (prev.dx + p.dx) / 2;
      line.cubicTo(midX, prev.dy, midX, p.dy, p.dx, p.dy);
    }

    final fill = Path.from(line)
      ..lineTo(points.last.dx, size.height)
      ..lineTo(points.first.dx, size.height)
      ..close();

    canvas.save();
    canvas.clipRect(Rect.fromLTWH(0, 0, size.width * progress, size.height));

    if (snow case final snow?) {
      canvas.restore();
      _paintSnow(canvas, size, points, line, snow);
      return;
    }

    canvas.drawPath(
      fill,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            color.withValues(alpha: 0.26),
            color.withValues(alpha: 0.0),
          ],
        ).createShader(Offset.zero & size),
    );

    canvas.drawPath(
      line,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.4
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..color = color,
    );

    canvas.restore();

    // The head of the line, faded in only once the sweep has nearly reached it.
    final dot = ((progress - 0.8) / 0.2).clamp(0.0, 1.0);
    if (dot > 0) {
      final head = points.last;
      canvas.drawCircle(
          head, 5.5 * dot, Paint()..color = background.withValues(alpha: dot));
      canvas.drawCircle(
          head, 3.5 * dot, Paint()..color = color.withValues(alpha: dot));
    }
  }

  void _paintSnow(
    Canvas canvas,
    Size size,
    List<Offset> points,
    Path curve,
    SnowLine snow,
  ) {
    // Lies the whole width of the card, and its light reaches over the top.
    final line = Path()
      ..moveTo(0, points.first.dy)
      ..lineTo(points.first.dx, points.first.dy)
      ..extendWithPath(curve, Offset.zero)
      ..lineTo(size.width, points.last.dy);
    final fill = Path.from(line)
      ..lineTo(size.width, size.height)
      ..lineTo(0, size.height)
      ..close();
    canvas
      ..save()
      ..clipRect(Rect.fromLTRB(0, -16, size.width * progress, size.height));
    const ice = Color(0xFF8CCBE4);
    // Each stretch takes the colour of its own direction, the more the
    // steeper it is, running into the next; a level one stays white.
    final tall = size.height - _padTop - _padBottom;
    final glow = <Color>[], stops = <double>[];
    for (var i = 1; i < points.length; i++) {
      final a = points[i - 1], b = points[i], climb = a.dy - b.dy;
      final much = climb.abs() < 0.5
          ? 0.0
          : 0.45 + 0.55 * math.min(1, climb.abs() / (tall * 0.5));
      glow.add(
        (climb > 0 ? snow.rising : snow.falling).withValues(alpha: much),
      );
      stops.add((a.dx + b.dx) / 2 / size.width);
    }
    if (glow.length == 1) {
      glow.add(glow.first);
      stops.add(1);
    }
    Paint lit(double alpha, double width, double blur) => Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = width
      ..strokeCap = StrokeCap.round
      ..shader = ui.Gradient.linear(Offset.zero, Offset(size.width, 0), [
        for (final c in glow) c.withValues(alpha: c.a * alpha),
      ], stops)
      ..maskFilter = blur == 0 ? null : MaskFilter.blur(BlurStyle.normal, blur);

    canvas
      // Light thrown into the air off the crest.
      ..drawPath(line, lit(0.36, 10, 6))
      ..drawPath(
        fill,
        Paint()
          ..shader = ui.Gradient.linear(
            Offset(0, _padTop),
            Offset(0, size.height),
            [
              snow.white.withValues(alpha: 0.96),
              Color.lerp(snow.white, ice, 0.3)!.withValues(alpha: 0.78),
              ice.withValues(alpha: 0.1),
            ],
            const [0, 0.55, 1],
          ),
      )
      ..save()
      ..clipPath(fill)
      // The same light soaking into the snow just under it.
      ..drawPath(line.shift(const Offset(0, 5)), lit(0.46, 9, 4))
      ..restore()
      ..drawPath(
        line,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 4
          ..strokeCap = StrokeCap.round
          ..color = snow.white,
      )
      // And a thin sheen along the very top.
      ..drawPath(line.shift(const Offset(0, -1.4)), lit(0.6, 1.3, 0));
    // A few crystals in it.
    final metrics = line.computeMetrics().first;
    for (var i = 0; i < 14; i++) {
      final u = (i + 0.5) / 14;
      final at = metrics.getTangentForOffset(metrics.length * u)!.position;
      canvas.drawCircle(
        at.translate(0, 5 + 9 * ((i * 0.618) % 1)),
        0.8,
        Paint()..color = Colors.white.withValues(alpha: 0.85),
      );
    }
    canvas.restore();

    // A snowball at the head of it, in the colour it last went.
    final ball = ((progress - 0.8) / 0.2).clamp(0.0, 1.0);
    if (ball > 0) {
      final head = points.last;
      canvas
        ..drawCircle(
          head,
          8 * ball,
          Paint()
            ..color = glow.last.withValues(alpha: glow.last.a * 0.8 * ball)
            ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 3),
        )
        ..drawCircle(head, 4.6 * ball, Paint()..color = snow.white);
    }
  }

  List<Offset> _points(Size size) {
    var min = values.first;
    var max = values.first;
    for (final v in values) {
      if (v < min) min = v;
      if (v > max) max = v;
    }

    final usableW = size.width - _padX * 2;
    final usableH = size.height - _padTop - _padBottom;
    final span = max - min;
    final stepX = usableW / (values.length - 1);

    return [
      for (var i = 0; i < values.length; i++)
        Offset(
          _padX + stepX * i,
          // A flat series has no shape to show, so it rides the middle.
          span == 0
              ? _padTop + usableH / 2
              : _padTop + usableH * (1 - (values[i] - min) / span),
        ),
    ];
  }

  @override
  bool shouldRepaint(_SparklinePainter old) =>
      old.progress != progress ||
      old.color != color ||
      old.snow != snow ||
      old.background != background ||
      !listEquals(old.values, values);
}
