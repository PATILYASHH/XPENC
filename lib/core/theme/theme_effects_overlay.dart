import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import '../icon_packs/logo_glyph.dart';
import 'snow_motion.dart';
import 'theme_clock.dart';
import 'theme_effects.dart';

/// Tells [SnowMotion] how the pages in [child] are scrolled.
class ThemeMotionListener extends StatelessWidget {
  const ThemeMotionListener({required this.child, super.key});

  final Widget child;

  @override
  Widget build(BuildContext context) =>
      NotificationListener<ScrollUpdateNotification>(
        onNotification: (n) {
          final d = n.scrollDelta ?? 0;
          // What lies on the page lags behind it.
          SnowMotion.instance.scrolled(
            n.metrics.axis == Axis.vertical ? Offset(0, d) : Offset(d, 0),
          );
          return false;
        },
        child: child,
      );
}

/// Draws the active theme's [ThemeEffects] over the whole app — every page,
/// sheet and dialog, and the lock screen — without taking a touch. Nothing
/// at all under a theme that has none.
class ThemeEffectsOverlay extends StatefulWidget {
  const ThemeEffectsOverlay({super.key});

  @override
  State<ThemeEffectsOverlay> createState() => _ThemeEffectsOverlayState();
}

class _Burst {
  _Burst(this.at, this.start, this.seed);
  final Offset at;
  final double start;
  final int seed;
}

class _ThemeEffectsOverlayState extends State<ThemeEffectsOverlay> {
  final List<_Burst> _bursts = [];
  ValueListenable<double>? _clock;
  bool _canBurst = false;
  int _taps = 0;
  (int, Offset)? _down;

  @override
  void initState() {
    super.initState();
    // Listened to on the side, so the app underneath keeps every touch.
    GestureBinding.instance.pointerRouter.addGlobalRoute(_onPointer);
  }

  @override
  void dispose() {
    GestureBinding.instance.pointerRouter.removeGlobalRoute(_onPointer);
    _follow(null);
    super.dispose();
  }

  double _last = 0;

  void _follow(ValueListenable<double>? clock) {
    if (clock == _clock) return;
    _clock?.removeListener(_step);
    _clock = clock?..addListener(_step);
    _last = clock?.value ?? 0;
  }

  void _step() {
    final now = _clock!.value;
    SnowMotion.instance.step(now - _last);
    _last = now;
  }

  void _onPointer(PointerEvent e) {
    if (_clock == null) return;
    if (e is PointerHoverEvent) {
      SnowMotion.instance.push(e.delta * 0.12);
    } else if (e is PointerMoveEvent) {
      SnowMotion.instance.push(Offset(-e.delta.dx * 0.5, 0));
    }
    if (!_canBurst) return;
    if (e is PointerDownEvent) {
      _down = (e.pointer, e.position);
    } else if (e is PointerUpEvent) {
      final down = _down;
      // A tap, not the end of a scroll.
      if (down == null ||
          down.$1 != e.pointer ||
          (down.$2 - e.position).distance > kTouchSlop) {
        return;
      }
      final now = _clock!.value;
      _bursts
        ..removeWhere((b) => now - b.start > _burstSeconds)
        ..add(_Burst(e.position, now, _taps++));
      if (_bursts.length > 6) _bursts.removeAt(0);
    }
  }

  @override
  Widget build(BuildContext context) {
    final effects = ThemeEffects.of(context);
    final still = MediaQuery.disableAnimationsOf(context);
    _canBurst = effects?.tap != null && !still;
    if (effects == null || !effects.hasOverlay) {
      _follow(null);
      return const SizedBox.shrink();
    }
    final theme = Theme.of(context);
    return IgnorePointer(
      child: RepaintBoundary(
        child: ThemeClock(
          running: true,
          builder: (context, clock) {
            _follow(clock);
            return CustomPaint(
              size: Size.infinite,
              painter: _EffectsPainter(
                effects: effects,
                brightness: theme.brightness,
                wire: effects.wire ?? theme.colorScheme.onSurfaceVariant,
                top: MediaQuery.paddingOf(context).top,
                still: still,
                clock: clock,
                bursts: _bursts,
              ),
            );
          },
        ),
      ),
    );
  }
}

const _burstSeconds = 0.9;
const _flySeconds = 9.0;

/// A repeatable 0–1 for the [i]th thing's [n]th trait.
double _rand(int i, int n) {
  final v = math.sin(i * 127.1 + n * 311.7 + 17.3) * 43758.5453;
  return v - v.floorToDouble();
}

class _EffectsPainter extends CustomPainter {
  _EffectsPainter({
    required this.effects,
    required this.brightness,
    required this.wire,
    required this.top,
    required this.still,
    required this.clock,
    required this.bursts,
  }) : super(repaint: clock);

  final ThemeEffects effects;
  final Brightness brightness;
  final Color wire;
  final double top;
  final bool still;
  final ValueListenable<double> clock;
  final List<_Burst> bursts;
  SnowMotion get motion => SnowMotion.instance;

  @override
  void paint(Canvas canvas, Size size) {
    final t = clock.value;
    if (!still) {
      for (final (k, fall) in effects.fall.indexed) {
        _paintFall(canvas, size, t, fall, k * 1000);
      }
    }
    final fly = effects.flyBy;
    if (fly != null && !still) _paintFlyBy(canvas, size, t, fly);
    if (effects.lights.isNotEmpty) _paintLights(canvas, size, t);
    if (!still) _paintClumps(canvas);
    final tap = effects.tap;
    if (tap != null && !still) {
      for (final b in bursts) {
        _paintBurst(canvas, t, b, tap);
      }
    }
  }

  void _shape(
    Canvas canvas,
    Path path,
    Paint paint,
    Offset at,
    double size,
    double turn,
  ) {
    canvas
      ..save()
      ..translate(at.dx, at.dy)
      ..rotate(turn)
      ..scale(size / 24)
      ..translate(-12, -12)
      ..drawPath(path, paint)
      ..restore();
  }

  void _paintFall(Canvas canvas, Size size, double t, ThemeFall f, int seed) {
    // As thick on a tablet or PC as on a phone, up to a point.
    final room = (size.width * size.height / (390 * 844)).clamp(0.5, 3.0);
    final path = LogoMark.pathOf(f.shape.path);
    final color = f.shape.on(brightness);
    final paint = Paint();
    for (var n = 0; n < (f.count * room).round(); n++) {
      final i = seed + n;
      final near = _rand(i, 0);
      final s = f.minSize + (f.maxSize - f.minSize) * near;
      final speed = f.speed * (0.45 + 0.55 * near);
      final span = size.height + 2 * s;
      // Nearer snow is carried further by the page going past.
      final y =
          (_rand(i, 1) * span + speed * t - motion.travel * 0.35 * near) %
              span -
          s;
      final x =
          (_rand(i, 2) * (size.width + 2 * s) + motion.gust * near) %
              (size.width + 2 * s) -
          s +
          f.sway *
              math.sin(
                t * (0.4 + 0.5 * _rand(i, 3)) + _rand(i, 4) * math.pi * 2,
              );
      var at = Offset(x, y);
      // Brushed aside by whatever is springing across the screen.
      for (final (centre, radius) in motion.strikers) {
        final out = at - centre, d = out.distance, room = radius * 1.9;
        if (d < room && d > 0.01) {
          at = centre + out / d * (radius + d / room * (room - radius));
        }
      }
      final spin = f.spin * (_rand(i, 5) * 2 - 1) * math.pi / 180;
      _shape(
        canvas,
        path,
        paint..color = color.withValues(alpha: f.opacity * (0.5 + 0.5 * near)),
        at,
        s,
        _rand(i, 6) * math.pi * 2 + spin * t,
      );
    }
  }

  /// Snow that something knocked off a card or the tab bar, on its way down.
  void _paintClumps(Canvas canvas) {
    final snow = effects.capOn(brightness);
    if (snow == null) return;
    final shade = Color.lerp(snow, const Color(0xFF6FB4D3), 0.5)!;
    final paint = Paint();
    for (final c in motion.clumps) {
      final left = ((SnowClump.life - c.age) / 0.6).clamp(0.0, 1.0);
      if (c.size > 2.4) {
        canvas.drawCircle(
          c.at.translate(0.4, 0.9),
          c.size,
          paint..color = shade.withValues(alpha: left),
        );
      }
      canvas.drawCircle(
        c.at,
        c.size * 0.92,
        paint..color = snow.withValues(alpha: left * (c.size > 2.4 ? 1 : 0.8)),
      );
    }
  }

  /// The string hangs in even swags along the top, a bulb every so often,
  /// each brightening and dimming in its own time.
  void _paintLights(Canvas canvas, Size size, double t) {
    final swags = math.max(2, (size.width / 130).round());
    final w = size.width / swags;
    const sag = 13.0, bulbsPerSwag = 5;
    final y0 = top + 1;
    // Slack in the string, taken up and let go as the page moves.
    final dip = 2 * sag + motion.y * 1.1, sway = motion.x * 0.5;
    final string = Path()..moveTo(0, y0);
    for (var i = 0; i < swags; i++) {
      string.quadraticBezierTo((i + 0.5) * w + sway, y0 + dip, (i + 1) * w, y0);
    }
    canvas.drawPath(
      string,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2
        ..color = wire.withValues(alpha: 0.7),
    );
    for (var i = 0; i < swags * bulbsPerSwag; i++) {
      final u = (i % bulbsPerSwag + 0.5) / bulbsPerSwag;
      final at = Offset(
        (i ~/ bulbsPerSwag + u) * w + sway * 2 * u * (1 - u),
        y0 + dip * 2 * u * (1 - u) + 4,
      );
      final lit = still
          ? 0.8
          : 0.5 + 0.5 * math.sin(t * (1.6 + _rand(i, 7)) + _rand(i, 8) * 6.28);
      final color = effects.lights[i % effects.lights.length];
      canvas
        ..drawCircle(
          at,
          9,
          Paint()..color = color.withValues(alpha: 0.10 + 0.20 * lit),
        )
        ..drawOval(
          Rect.fromCenter(center: at, width: 5.5, height: 8),
          Paint()..color = color.withValues(alpha: 0.55 + 0.45 * lit),
        )
        ..drawCircle(
          at.translate(-0.9, -1.4),
          0.9,
          Paint()..color = Colors.white.withValues(alpha: 0.8 * lit),
        );
    }
    final bell = effects.bell;
    if (bell == null) return;
    final path = LogoMark.pathOf(bell.path);
    for (var i = 1; i < swags; i++) {
      canvas
        ..save()
        ..translate(i * w, y0)
        ..rotate(
          motion.x * 0.05 + (still ? 0 : 0.09 * math.sin(t * 2.1 + i * 1.7)),
        )
        ..translate(-10, -1)
        ..scale(20 / 24)
        ..drawPath(path, Paint()..color = bell.on(brightness))
        ..restore();
    }
  }

  /// Crosses near the top on a shallow arc, first a few seconds in.
  void _paintFlyBy(Canvas canvas, Size size, double t, ThemeFlyBy f) {
    final since = (t - 4) % f.every;
    if (t < 4 || since > _flySeconds + 2) return;
    Offset at(double s) {
      final u = s / _flySeconds;
      return Offset(
        -f.size + (size.width + 2 * f.size) * u,
        top + 96 - 46 * math.sin(u * math.pi) + 4 * math.sin(s * 3),
      );
    }

    if (f.trail case final trail?) {
      for (var n = (since * 14).floor(); n >= 0; n--) {
        final born = n / 14, age = since - born;
        if (age > 1.8) break;
        if (born > _flySeconds) continue;
        final from = at(born).translate(-f.size * 0.45, f.size * 0.1);
        canvas.drawCircle(
          from.translate((_rand(n, 12) - 0.5) * 10, age * 16 * _rand(n, 13)),
          0.8 + 1.4 * _rand(n, 14),
          Paint()..color = trail.withValues(alpha: 0.9 * (1 - age / 1.8)),
        );
      }
    }
    if (since > _flySeconds) return;
    final tilt = at(since + 0.05) - at(since - 0.05);
    for (final part in f.parts) {
      _shape(
        canvas,
        LogoMark.pathOf(part.path),
        Paint()..color = part.on(brightness),
        at(since),
        f.size,
        math.atan2(tilt.dy, tilt.dx),
      );
    }
  }

  void _paintBurst(Canvas canvas, double t, _Burst b, ThemeShapePaint tap) {
    final u = (t - b.start) / _burstSeconds;
    if (u < 0 || u >= 1) return;
    final path = LogoMark.pathOf(tap.path);
    final paint = Paint()
      ..color = tap.on(brightness).withValues(alpha: 0.9 * (1 - u));
    final out = 1 - math.pow(1 - u, 3).toDouble();
    for (var n = 0; n < effects.tapCount; n++) {
      final i = b.seed * 31 + n;
      final angle = (n + _rand(i, 9) * 0.7) / effects.tapCount * math.pi * 2;
      final reach = (26 + 26 * _rand(i, 10)) * out;
      _shape(
        canvas,
        path,
        paint,
        b.at +
            Offset(
              math.cos(angle) * reach,
              math.sin(angle) * reach + 22 * u * u,
            ),
        7 + 7 * _rand(i, 11),
        angle + u * 2,
      );
    }
  }

  @override
  bool shouldRepaint(_EffectsPainter old) =>
      old.effects != effects ||
      old.brightness != brightness ||
      old.wire != wire ||
      old.top != top ||
      old.still != still ||
      old.clock != clock;
}
