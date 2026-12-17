import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import 'snow_motion.dart';
import 'theme_effects.dart';

/// A card left out in the snow, under an imported theme that has some: snow
/// heaps up on its top edge, leaning as the page is moved ([SnowMotion]).
/// Scroll fast and it all flies off, then slowly gathers again.
///
/// Just [child] under any other theme.
class SnowyCard extends StatefulWidget {
  const SnowyCard({
    required this.radius,
    required this.child,
    this.margin = EdgeInsets.zero,
    this.fixed = false,
    super.key,
  });

  /// Of the card's corners.
  final double radius;

  /// Space [child] leaves round the card itself, as a [Card] does.
  final EdgeInsetsGeometry margin;

  /// The tab bar and its ➕: they stay put while pages scroll, so only a knock
  /// takes their snow, and they hold some however small they are.
  final bool fixed;
  final Widget child;

  @override
  State<SnowyCard> createState() => _SnowyCardState();
}

class _SnowyCardState extends State<SnowyCard> {
  static int _next = 0;
  final _paint = GlobalKey();
  late final _bank = SnowBank(
    seed: _next++,
    // Not on a tab or page that's out of sight.
    box: () => mounted && _showing
        ? _paint.currentContext?.findRenderObject() as RenderBox?
        : null,
  );
  bool _showing = true;

  @override
  void dispose() {
    SnowMotion.instance.removeBank(_bank);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final effects = ThemeEffects.of(context);
    final b = Theme.of(context).brightness;
    final snow = effects?.capOn(b);
    if (snow == null) {
      SnowMotion.instance.removeBank(_bank);
      return widget.child;
    }
    _showing = TickerMode.of(context);
    _bank
      ..radius = widget.radius
      ..fixed = widget.fixed;
    SnowMotion.instance.addBank(_bank);
    return Stack(
      clipBehavior: Clip.none,
      fit: StackFit.passthrough,
      children: [
        widget.child,
        Positioned.fill(
          child: Padding(
            padding: widget.margin,
            child: IgnorePointer(
              child: RepaintBoundary(
                child: CustomPaint(
                  key: _paint,
                  painter: SnowPainter(
                    snow: snow,
                    radius: widget.radius,
                    bank: _bank,
                    motion: SnowMotion.instance,
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// A repeatable 0–1 for the [i]th thing's [n]th trait.
double _rand(int i, int n) {
  final v = math.sin(i * 127.1 + n * 311.7 + 17.3) * 43758.5453;
  return v - v.floorToDouble();
}

class SnowPainter extends CustomPainter {
  SnowPainter({
    required this.snow,
    required this.radius,
    required this.bank,
    required this.motion,
  }) : super(repaint: motion);

  final Color snow;

  final double radius;
  final SnowBank bank;
  final SnowMotion motion;
  int get seed => bank.seed;

  @override
  void paint(Canvas canvas, Size size) {
    // A chip-sized card would be all snow.
    if (!bank.fixed && (size.width < 110 || size.height < 56)) return;
    final r = math.min(radius, size.height / 2);
    final depth = bank.fixed ? 1.0 : motion.depthOf(seed);
    if (depth > 0.02) _paintSnow(canvas, size, r, depth);
    if (!bank.fixed) _paintShed(canvas, size);
  }

  void _paintSnow(Canvas canvas, Size size, double r, double depth) {
    final w = size.width;
    final from = r * 0.3, to = w - r * 0.3;
    final n = math.max(10, ((to - from) / 8).round());
    // A thin row holds less, so its title stays clear.
    final room = (size.height / 110).clamp(0.55, 1.0);
    final p1 = _rand(seed, 1) * 6.28, p2 = _rand(seed, 2) * 6.28;
    final top = <Offset>[], foot = <Offset>[];
    for (var i = 0; i <= n; i++) {
      final u = i / n, x = from + (to - from) * u;
      final edge = SnowBank.edge(x, w, r);
      // Gathers in patches that grow into one another.
      final patch = 0.5 + 0.5 * math.sin(u * 9 + p1 + 2 * math.sin(u * 4 + p2));
      final here =
          (depth * 1.7 - 0.7 * patch).clamp(0.0, 1.0) *
          bank.at(x / w, motion.time);
      // Thins to nothing at both ends.
      final taper = math.pow(math.sin(u * math.pi), 0.45).toDouble();
      // The heap slides along the edge and piles up on the side it leans to.
      final slid = x - motion.x * 3;
      final heap =
          5.5 +
          2.6 * math.sin(slid * 0.045 + p1) +
          1.5 * math.sin(slid * 0.11 + p2);
      final lean = 1 + (u - 0.5) * motion.x * 0.15;
      final h = math.max(0.8, heap * lean - motion.y * 0.5) * here;
      top.add(Offset(x + motion.x * 0.25 * taper, edge - h * taper));
      // Lumps hang over the edge, stretched when the card jerks up.
      final lump = math.pow(math.sin(slid * 0.062 + p2).abs(), 1.6).toDouble();
      final hang = 1.5 + (5.5 + motion.y) * lump * room;
      foot.add(
        Offset(
          x + motion.x * 0.45 * lump,
          edge + math.max(1, hang) * taper * here,
        ),
      );
    }
    final heap = Path()..moveTo(top.first.dx, top.first.dy);
    void through(List<Offset> points) {
      for (var i = 1; i < points.length; i++) {
        final a = points[i - 1], b = points[i];
        heap.quadraticBezierTo(
          a.dx,
          a.dy,
          (a.dx + b.dx) / 2,
          (a.dy + b.dy) / 2,
        );
      }
      heap.lineTo(points.last.dx, points.last.dy);
    }

    through(top);
    heap.lineTo(foot.last.dx, foot.last.dy);
    through(foot.reversed.toList());
    heap.close();
    canvas
      ..drawPath(
        heap.shift(const Offset(0, 1.6)),
        Paint()..color = const Color(0x40103A52),
      )
      ..drawPath(
        heap,
        Paint()
          ..shader = ui.Gradient.linear(
            const Offset(0, -8),
            const Offset(0, 9),
            [snow, Color.lerp(snow, const Color(0xFF6FB4D3), 0.42)!],
          ),
      );
    // Crystals that catch the light in turn.
    for (var i = 0; i < n ~/ 3; i++) {
      final k = (_rand(seed + i, 5) * n).floor(), at = top[k];
      // Only where there's snow to catch it.
      if (foot[k].dy - at.dy < 4) continue;
      final lit = math.sin(motion.time * 2.4 + i * 2.1);
      if (lit < 0.55) continue;
      canvas.drawCircle(
        at.translate(0, 2.5),
        1.1 * lit,
        Paint()..color = Colors.white,
      );
    }
  }

  /// The heap breaking up into clumps and powder, left behind by a card that
  /// shot out from under it.
  void _paintShed(Canvas canvas, Size size) {
    final t = motion.sinceShed;
    if (t == null) return;
    final fade = 1 - t / SnowMotion.shedSeconds;
    final clump = Paint()..color = snow.withValues(alpha: fade);
    final powder = Paint()..color = snow.withValues(alpha: 0.5 * fade);
    for (var i = 0; i < size.width ~/ 7; i++) {
      final k = seed * 97 + i;
      final at = Offset(
        _rand(k, 2) * size.width + (_rand(k, 3) - 0.5) * 110 * t,
        // Thrown the way it was left behind, then down.
        -3 +
            motion.shedPush * (30 + 90 * _rand(k, 4)) * t -
            46 * _rand(k, 6) * t +
            190 * t * t,
      );
      final big = i % 3 == 0;
      canvas.drawCircle(
        at,
        (big ? 2.4 + 2.6 * _rand(k, 5) : 0.8 + 1.2 * _rand(k, 5)) *
            (0.5 + 0.5 * fade),
        big ? clump : powder,
      );
    }
  }

  @override
  bool shouldRepaint(SnowPainter old) =>
      old.snow != snow || old.radius != radius;
}
