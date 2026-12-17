import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

/// What makes the Ice theme ice rather than glass: the fractures that run
/// through a slab, and the frost that grows in from its corners. Everything
/// is drawn from a seed, so a piece of ice keeps its own marks for as long as
/// it is on screen, and no two look the same.

/// The colour light takes inside ice.
const iceLight = Color(0xFFD6F4FF);
const iceDeep = Color(0xFF01080E);

/// A fracture from [from] to [to]: a jagged line that splits once or twice
/// on its way, each branch dying out.
Path iceFracture(math.Random rnd, Offset from, Offset to, {int forks = 2}) {
  final path = Path()..moveTo(from.dx, from.dy);
  final along = to - from;
  final length = along.distance;
  if (length < 1) return path;
  final across = Offset(-along.dy, along.dx) / length;
  const steps = 7;
  final points = [from];
  for (var i = 1; i <= steps; i++) {
    final off = i == steps ? 0.0 : (rnd.nextDouble() - 0.5) * length * 0.09;
    final p = from + along * (i / steps) + across * off;
    path.lineTo(p.dx, p.dy);
    points.add(p);
  }
  for (var f = 0; f < forks; f++) {
    final start = points[1 + rnd.nextInt(steps - 2)];
    final side = rnd.nextBool() ? 1 : -1;
    final angle = along.direction + side * (0.45 + rnd.nextDouble() * 0.5);
    final reach = length * (0.12 + rnd.nextDouble() * 0.2);
    final mid = start + Offset.fromDirection(angle, reach * 0.5);
    final end = mid + Offset.fromDirection(angle + side * 0.25, reach * 0.5);
    path
      ..moveTo(start.dx, start.dy)
      ..lineTo(mid.dx, mid.dy)
      ..lineTo(end.dx, end.dy);
  }
  return path;
}

/// Frost growing out of the top-left corner at the origin: ice crystals
/// branch at 60°, so every needle throws off smaller ones at that angle.
Path iceFrost(math.Random rnd, double reach) {
  final path = Path();
  void needle(Offset from, double angle, double length, int depth) {
    final end = from + Offset.fromDirection(angle, length);
    path
      ..moveTo(from.dx, from.dy)
      ..lineTo(end.dx, end.dy);
    if (depth == 0 || length < 4) return;
    final buds = depth == 2 ? 5 : 2;
    for (var i = 1; i <= buds; i++) {
      final t = i / (buds + 1);
      final at = Offset.lerp(from, end, t)!;
      final size = length * (0.42 - 0.28 * t) * (0.7 + 0.6 * rnd.nextDouble());
      needle(at, angle + math.pi / 3, size, depth - 1);
      needle(at, angle - math.pi / 3, size, depth - 1);
    }
  }

  // From along both edges, longest at the corner itself.
  for (var i = 0; i < 3; i++) {
    final t = (i + 0.5) / 3;
    needle(
      Offset.zero,
      math.pi / 2 * t + (rnd.nextDouble() - 0.5) * 0.2,
      reach * (0.75 + 0.35 * rnd.nextDouble()),
      2,
    );
    final d = reach * (0.5 + 0.55 * i);
    final size = reach * (0.5 - 0.13 * i);
    needle(Offset(d, 0), math.pi / 2 - 0.35 * rnd.nextDouble(), size, 1);
    needle(Offset(0, d), 0.35 * rnd.nextDouble(), size, 1);
  }
  return path;
}

/// A slab of ice behind [child]: fractures right through it and frost in
/// two opposite corners. Keeps its own marks while it is mounted, however it
/// is resized.
class IceSlab extends StatefulWidget {
  const IceSlab({required this.frost, required this.child, super.key});

  /// How much frost has grown, 0–1 — the Frost slider.
  final double frost;
  final Widget child;

  @override
  State<IceSlab> createState() => _IceSlabState();
}

class _IceSlabState extends State<IceSlab> {
  static int _next = 0;
  late final _marks = _IceMarks(_next++);

  @override
  Widget build(BuildContext context) => CustomPaint(
    painter: _IceSlabPainter(_marks, widget.frost),
    child: widget.child,
  );
}

class _IceMarks {
  _IceMarks(this.seed);

  final int seed;
  late final _rnd = math.Random(seed * 7919 + 11);

  /// In a unit square, stretched over the slab.
  late final fracture = iceFracture(
    _rnd,
    Offset(0.52 + 0.3 * _rnd.nextDouble(), 0),
    Offset(1, 0.45 + 0.5 * _rnd.nextDouble()),
  );
  late final second = iceFracture(
    _rnd,
    Offset(0, 0.6 + 0.3 * _rnd.nextDouble()),
    Offset(0.2 + 0.3 * _rnd.nextDouble(), 1),
    forks: 1,
  );

  static const reach = 46.0;
  late final frostA = iceFrost(_rnd, reach);
  late final frostB = iceFrost(_rnd, reach);
}

class _IceSlabPainter extends CustomPainter {
  _IceSlabPainter(this.marks, this.frost);

  final _IceMarks marks;
  final double frost;

  @override
  void paint(Canvas canvas, Size size) {
    // A chip or a thin row is a sliver of ice: no room for marks in it.
    if (size.width < 96 || size.height < 52) return;
    final rect = Offset.zero & size;

    // A fracture is a thin plane of air: light on one side, dark on the
    // other.
    final stretch = Matrix4.diagonal3Values(size.width, size.height, 1);
    for (final (path, a) in [(marks.fracture, 1.0), (marks.second, 0.7)]) {
      final line = path.transform(stretch.storage);
      canvas
        ..drawPath(
          line.shift(const Offset(0.8, 1)),
          _stroke(iceDeep.withValues(alpha: 0.34 * a), 1.1),
        )
        ..drawPath(line, _stroke(iceLight.withValues(alpha: 0.17 * a), 0.8));
    }

    if (frost <= 0.01) return;
    // A small slab grows less of it.
    final scale =
        (size.shortestSide / 130).clamp(0.5, 1.15) * (0.55 + 0.75 * frost);
    final alpha = 0.12 + 0.3 * frost;
    for (final (path, corner, flip) in [
      (marks.frostA, rect.topLeft, 1.0),
      (marks.frostB, rect.bottomRight, -1.0),
    ]) {
      final reach = _IceMarks.reach * scale * 1.5;
      canvas
        ..save()
        ..translate(corner.dx, corner.dy)
        ..scale(scale * flip)
        ..drawPath(
          path,
          _stroke(Colors.white, 0.8 / scale)
            ..shader = ui.Gradient.radial(Offset.zero, reach / scale, [
              iceLight.withValues(alpha: alpha),
              iceLight.withValues(alpha: 0),
            ]),
        )
        ..restore();
    }
  }

  @override
  bool shouldRepaint(_IceSlabPainter old) =>
      old.marks != marks || old.frost != frost;
}

Paint _stroke(Color color, double width) => Paint()
  ..style = PaintingStyle.stroke
  ..strokeWidth = width
  ..strokeCap = StrokeCap.round
  ..strokeJoin = StrokeJoin.round
  ..color = color;

/// A frozen lake for the page, [screen] sized: deep fractures, and air caught
/// on its way up.
void paintFrozenLake(Canvas canvas, Size screen) {
  final rnd = math.Random(26);
  final w = screen.width, h = screen.height;
  for (final (from, to, forks) in [
    (Offset(-0.05 * w, 0.2 * h), Offset(1.05 * w, 0.34 * h), 4),
    (Offset(0.3 * w, 0.25 * h), Offset(0.1 * w, 1.05 * h), 4),
    (Offset(0.72 * w, 0.3 * h), Offset(1.05 * w, 0.82 * h), 3),
    (Offset(0.2 * w, 0.62 * h), Offset(0.85 * w, 0.56 * h), 2),
  ]) {
    final crack = iceFracture(rnd, from, to, forks: forks);
    canvas
      // The plane of the crack, slanting away under the surface.
      ..drawPath(
        crack,
        _stroke(iceLight.withValues(alpha: 0.05), 9)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 5),
      )
      ..drawPath(crack, _stroke(iceLight.withValues(alpha: 0.2), 1));
  }
  for (var i = 0; i < 46; i++) {
    // In loose columns, as bubbles freeze one above another.
    final column = (rnd.nextInt(7) + 0.5) / 7;
    final at = Offset(
      (column + (rnd.nextDouble() - 0.5) * 0.08) * w,
      rnd.nextDouble() * h,
    );
    final r = 0.8 + 2.6 * rnd.nextDouble();
    canvas
      ..drawCircle(at, r, Paint()..color = iceLight.withValues(alpha: 0.06))
      ..drawCircle(at, r, _stroke(iceLight.withValues(alpha: 0.16), 0.7));
  }
}

/// What a finger does to an ice button: light blooms under it and the ice
/// cracks outward from the touch, then heals as the finger lifts.
class IceTouchPainter extends CustomPainter {
  IceTouchPainter(this.glow, this.touch)
    : super(repaint: Listenable.merge([glow, touch]));

  final Animation<double> glow;
  final ValueListenable<Offset?> touch;

  /// Seven fractures from the origin, one unit long.
  static final Path _star = () {
    final rnd = math.Random(5);
    final path = Path();
    for (var i = 0; i < 7; i++) {
      final angle = (i + rnd.nextDouble() * 0.6) / 7 * math.pi * 2;
      path.addPath(
        iceFracture(
          rnd,
          Offset.zero,
          Offset.fromDirection(angle, 0.6 + 0.4 * rnd.nextDouble()),
          forks: 1,
        ),
        Offset.zero,
      );
    }
    return path;
  }();

  @override
  void paint(Canvas canvas, Size size) {
    final g = Curves.easeOut.transform(glow.value);
    if (g <= 0.001 || size.isEmpty) return;
    final rect = Offset.zero & size;
    final centre = touch.value ?? rect.center;
    final radius = size.longestSide * 0.9;
    final scale = math.min(radius, 64.0) * (0.35 + 0.65 * g);
    canvas
      ..drawRect(
        rect,
        Paint()
          ..shader = ui.Gradient.radial(
            centre,
            radius,
            [
              iceLight.withValues(alpha: 0.3 * g),
              iceLight.withValues(alpha: 0.08 * g),
              iceLight.withValues(alpha: 0),
            ],
            const [0, 0.45, 1],
          ),
      )
      ..save()
      ..clipRect(rect)
      ..translate(centre.dx, centre.dy)
      ..scale(scale)
      ..drawPath(
        _star,
        _stroke(Colors.white.withValues(alpha: 0.75 * g), 1 / scale),
      )
      ..restore();
  }

  @override
  bool shouldRepaint(IceTouchPainter old) =>
      old.glow != glow || old.touch != touch;
}
