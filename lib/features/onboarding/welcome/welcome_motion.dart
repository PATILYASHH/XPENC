import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../core/branding/brand_mark.dart';
import '../../../core/theme/app_motion.dart';

/// The first-run flow's own motion. It ignores the theme's [AppMotion] on
/// purpose: Classic — what a new install starts on — keeps motion to a
/// minimum, and these pages are seen once. The system's "reduce motion"
/// still turns all of it off.
bool welcomeMotionOff(BuildContext context) =>
    MediaQuery.disableAnimationsOf(context);

/// The theme's own card tone: white on Classic's light grey page, a faint
/// pane under Glass.
Color welcomeCardColor(BuildContext context) {
  final theme = Theme.of(context);
  return theme.cardTheme.color ?? theme.colorScheme.surfaceContainerHigh;
}

/// A one-shot entrance: rises, grows and fades in on a spring, [index]
/// steps after its first sibling.
class Enter extends StatelessWidget {
  const Enter({
    required this.child,
    this.index = 0,
    this.from = const Offset(0, 36),
    this.scale = 0.92,
    super.key,
  });

  final Widget child;
  final int index;

  /// Where it starts, relative to where it lands.
  final Offset from;
  final double scale;

  static final _spring = const AppSpring(0.55, 0.72).curve;

  @override
  Widget build(BuildContext context) {
    if (welcomeMotionOff(context)) return child;
    final delay = 120 + 70 * index;
    final total = delay + 640;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: Duration(milliseconds: total),
      child: child,
      builder: (context, raw, child) {
        final t = ((raw * total - delay) / (total - delay)).clamp(0.0, 1.0);
        final m = t == 0 ? 0.0 : _spring.transform(t);
        // The same widgets at rest as in flight, so the child keeps its state.
        return Opacity(
          opacity: (t * 2.4).clamp(0.0, 1.0),
          child: Transform.translate(
            offset: from * (1 - m),
            child: Transform.scale(
              scale: scale + (1 - scale) * m,
              child: child,
            ),
          ),
        );
      },
    );
  }
}

/// Comes into place as it's scrolled into view, and goes back as it leaves.
class ScrollReveal extends StatefulWidget {
  const ScrollReveal({
    required this.controller,
    required this.child,
    this.fromLeft = true,
    super.key,
  });

  final ScrollController controller;
  final Widget child;
  final bool fromLeft;

  @override
  State<ScrollReveal> createState() => _ScrollRevealState();
}

class _ScrollRevealState extends State<ScrollReveal> {
  double _t = 0;

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_update);
    WidgetsBinding.instance.addPostFrameCallback((_) => _update());
  }

  @override
  void dispose() {
    widget.controller.removeListener(_update);
    super.dispose();
  }

  void _update() {
    if (!mounted) return;
    final box = context.findRenderObject();
    if (box is! RenderBox || !box.hasSize) return;
    final view = MediaQuery.sizeOf(context).height;
    final top = box.localToGlobal(Offset.zero).dy;
    final position = widget.controller.position;
    // At the very end everything is shown, however short the window is.
    final t = position.extentAfter < 8 && position.extentBefore > 0
        ? 1.0
        : ((view - top) / (view * 0.24)).clamp(0.0, 1.0);
    if (t != _t) setState(() => _t = t);
  }

  @override
  Widget build(BuildContext context) {
    if (welcomeMotionOff(context)) return widget.child;
    final m = Curves.easeOutCubic.transform(_t);
    // The transform sits inside the box [_update] measures, so moving the
    // child never feeds back into how far in it is.
    return Opacity(
      opacity: m,
      child: Transform(
        alignment: Alignment.center,
        transform: Matrix4.identity()
          ..setEntry(3, 2, 0.001)
          ..translateByDouble(
            (widget.fromLeft ? -44.0 : 44.0) * (1 - m),
            34 * (1 - m),
            0,
            1,
          )
          ..rotateY((widget.fromLeft ? 0.35 : -0.35) * (1 - m)),
        child: widget.child,
      ),
    );
  }
}

/// Moves one page of the flow, [delta] pages away from the one showing
/// (-1…1). Each boundary between two pages has a move of its own, so
/// [boundary] — the lower of the two page numbers — picks it.
class PageMotion extends StatelessWidget {
  const PageMotion({
    required this.delta,
    required this.boundary,
    required this.child,
    super.key,
  });

  final double delta;
  final int boundary;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final d = delta.clamp(-1.0, 1.0);
    final a = d.abs();
    return LayoutBuilder(
      builder: (context, box) {
        final w = box.maxWidth;
        final h = box.maxHeight;
        // PageView has already shifted the page by d·w. Undone first, so
        // each move below starts from a page sitting still.
        final m = Matrix4.identity()..setEntry(3, 2, 0.0011);
        final rtl = Directionality.of(context) == TextDirection.rtl ? -1 : 1;
        var x = -d * w * rtl;
        var y = 0.0;
        var opacity = (1 - a * 1.5).clamp(0.0, 1.0);
        void rotate(void Function() turn) => turn();

        switch (boundary % 6) {
          // Through: the page showing flies past, the next comes from afar.
          case 0:
            final s = d < 0 ? 1 + a * 0.7 : 1 - a * 0.35;
            m.translateByDouble(x, y, 0, 1);
            m.scaleByDouble(s, s, 1, 1);
          // A turning cube.
          case 1:
            x += d * w * 0.7 * rtl;
            m.translateByDouble(x, 0, 0, 1);
            rotate(() => m.rotateY(d * rtl * 1.0));
            opacity = (1 - a * 1.2).clamp(0.0, 1.0);
          // Up: the next page rises over the one sinking back.
          case 2:
            y = d > 0 ? d * h * 0.5 : d * h * 0.08;
            m.translateByDouble(x, y, 0, 1);
            final s = d < 0 ? 1 - a * 0.12 : 1.0;
            m.scaleByDouble(s, s, 1, 1);
          // Dealt: swept off the table like a card, the next dealt on.
          case 3:
            x += d * w * 0.95 * rtl;
            m.translateByDouble(x, a * h * 0.06, 0, 1);
            rotate(() => m.rotateZ(d * rtl * 0.22));
          // A flip on its horizontal edge.
          case 4:
            m.translateByDouble(x, d * h * 0.18, 0, 1);
            rotate(() => m.rotateX(-d * 1.0));
          // Out: everything bursts open into the last page.
          default:
            final s = d < 0 ? 1 - a * 0.3 : 1 + a * 0.5;
            m.translateByDouble(x, 0, 0, 1);
            rotate(() => m.rotateZ(d * -0.06));
            m.scaleByDouble(s, s, 1, 1);
        }
        return IgnorePointer(
          ignoring: a > 0.02,
          child: Opacity(
            opacity: opacity,
            child: Transform(
              alignment: Alignment.center,
              transform: m,
              child: child,
            ),
          ),
        );
      },
    );
  }
}

/// One stroke of the brand's X — a stadium, in fractions of the canvas.
@immutable
class _Bar {
  const _Bar(this.x, this.y, this.length, this.angle);

  final double x;
  final double y;
  final double length;

  /// Degrees.
  final double angle;

  static _Bar lerp(_Bar a, _Bar b, double t) => _Bar(
    a.x + (b.x - a.x) * t,
    a.y + (b.y - a.y) * t,
    a.length + (b.length - a.length) * t,
    a.angle + (b.angle - a.angle) * t,
  );
}

/// XPENC's X, its two strokes rearranged into a sign for each page: levels
/// for the modes, a slash for light and dark, a pin for the country, a plus
/// for adding an account, a chart for budgets, a tick at the end.
class MorphMark extends StatelessWidget {
  const MorphMark({
    required this.from,
    required this.to,
    required this.t,
    this.size = 40,
    this.ghost,
    super.key,
  });

  /// The two signs it's between, and how far along (0…1) — see [_signs].
  final int from;
  final int to;
  final double t;
  final double size;

  /// Draws only the strokes, in this colour — the big one behind the pages.
  final Color? ghost;

  static const _full = BrandGeometry.barLength;
  static const _signs = <(_Bar, _Bar)>[
    (_Bar(.5, .5, _full, 45), _Bar(.5, .5, _full, -45)), // X
    (_Bar(.5, .39, .30, 0), _Bar(.5, .61, _full, 0)), // levels
    (_Bar(.40, .5, .46, -60), _Bar(.60, .5, .46, -60)), // light / dark
    (_Bar(.39, .5, .48, 62), _Bar(.61, .5, .48, -62)), // pin
    (_Bar(.5, .5, _full, 90), _Bar(.5, .5, _full, 0)), // plus
    (_Bar(.38, .58, .32, 90), _Bar(.62, .5, .50, 90)), // chart
    (_Bar(.36, .59, .30, 45), _Bar(.585, .49, .52, -51)), // tick
  ];

  @override
  Widget build(BuildContext context) {
    final t = Curves.easeInOutCubic.transform(this.t.clamp(0.0, 1.0));
    final cs = Theme.of(context).colorScheme;
    final (a1, b1) = _signs[from];
    final (a2, b2) = _signs[to];
    final strokes = CustomPaint(
      size: Size.square(size),
      painter: _MorphPainter(
        _Bar.lerp(a1, a2, t),
        _Bar.lerp(b1, b2, t),
        ghost ??
            (cs.brightness == Brightness.dark ? Colors.black : Colors.white),
      ),
    );
    if (ghost != null) return strokes;
    return Stack(
      children: [
        // The brand's own tile, with its X hidden in the tile's colour.
        BrandMark(size: size, tile: cs.onSurface, ink: cs.onSurface),
        strokes,
      ],
    );
  }
}

class _MorphPainter extends CustomPainter {
  _MorphPainter(this.a, this.b, this.color);

  final _Bar a;
  final _Bar b;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = color;
    // One path, so a see-through ghost doesn't darken where they cross.
    canvas.drawPath(
      Path.combine(PathOperation.union, _path(a, size), _path(b, size)),
      paint,
    );
  }

  Path _path(_Bar bar, Size size) {
    final thick = size.width * BrandGeometry.thickness;
    final rect = Rect.fromCenter(
      center: Offset.zero,
      width: size.width * bar.length,
      height: thick,
    );
    final m = Matrix4.identity()
      ..translateByDouble(size.width * bar.x, size.height * bar.y, 0, 1)
      ..rotateZ(bar.angle * math.pi / 180);
    return (Path()
          ..addRRect(RRect.fromRectAndRadius(rect, Radius.circular(thick / 2))))
        .transform(m.storage);
  }

  @override
  bool shouldRepaint(_MorphPainter old) =>
      old.a != a || old.b != b || old.color != color;
}

/// The X drawing itself: each stroke swept in from its own corner.
class MarkIntro extends StatelessWidget {
  const MarkIntro({this.size = 76, super.key});

  final double size;

  @override
  Widget build(BuildContext context) {
    final mark = BrandMark(size: size);
    if (welcomeMotionOff(context)) return mark;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: const Duration(milliseconds: 1100),
      curve: const AppSpring(0.7, 0.62).curve,
      child: mark,
      builder: (context, t, child) => Transform.rotate(
        angle: (1 - t) * -math.pi * 0.75,
        child: Transform.scale(scale: t.clamp(0.0, 1.4), child: child),
      ),
    );
  }
}
