import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:flutter/material.dart';

/// The hold-➕ ring opening as a skyshot, for a theme whose file asks for
/// `"ringOpen": { "style": "firework" }` (New Year 2027): a spark rises
/// from the thumb to the middle of the screen, cracks open in a flash and a
/// shockwave, throws its sparks out, and the ring's balls fly to their
/// places like its stars while the sparks droop, crackle and fade.
///
/// Everything here is a pure function of the open's progress `t`, 0–1 over
/// [duration], so a test can check any moment of it.
abstract final class FireworkOpen {
  static const duration = Duration(milliseconds: 1700);

  /// When the rising spark reaches the middle and bursts.
  static const crack = 0.24;

  /// How long each ball takes to fly out, of the whole.
  static const _flight = 0.3;

  /// The page dimming behind the ring, 0–1 of its usual darkness.
  static double dim(double t) => (t / crack).clamp(0.0, 1.0);

  /// How far ball [i] has flown from the burst to its slot: 0 before the
  /// crack, a little past 1 as it overshoots, then 1.
  static double ball(double t, int i) {
    final raw = ballRaw(t, i);
    return raw <= 0 ? 0 : const Cubic(0.18, 1.4, 0.4, 1).transform(raw);
  }

  /// Ball [i]'s flight, linear: each leaves a beat after the one before.
  static double ballRaw(double t, int i) =>
      ((t - crack - 0.018 * i) / _flight).clamp(0.0, 1.0);

  /// The ✕ in the middle popping in as the flash fades.
  static double cancel(double t) {
    final q = ((t - crack - 0.04) / 0.2).clamp(0.0, 1.0);
    return q == 0 ? 0 : Curves.easeOutBack.transform(q);
  }

  /// The name over the ring, once the balls have landed.
  static double label(double t) => ((t - 0.56) / 0.16).clamp(0.0, 1.0);
}

/// Paints the rise, the burst and each ball's trail; the balls themselves
/// are widgets on top, placed by [FireworkOpen.ball].
class FireworkOpenPainter extends CustomPainter {
  FireworkOpenPainter({
    required this.t,
    required this.launch,
    required this.center,
    required this.radius,
    required this.colors,
    required this.slots,
  });

  final double t;

  /// Where the thumb is on the ➕.
  final Offset launch;
  final Offset center;

  /// The ring's.
  final double radius;
  final List<Color> colors;

  /// Each filled ball's slot, by its index in the ring; null for an empty
  /// one, which leaves no trail.
  final List<Offset?> slots;

  @override
  void paint(Canvas canvas, Size size) {
    if (t < FireworkOpen.crack) {
      _rise(canvas, t / FireworkOpen.crack);
      return;
    }
    final p = (t - FireworkOpen.crack) / (1 - FireworkOpen.crack);
    // Two shells, as a big skyshot has: a wide one, and a tighter one
    // inside it in the next colours.
    _sparksOut(canvas, p, count: 56, reach: 1.7, spread: 0.8, seed: 0);
    _sparksOut(canvas, p, count: 28, reach: 0.85, spread: 0.4, seed: 500);
    _trails(canvas);
    _shockwave(canvas, p);
    _flash(canvas, p);
  }

  Color _color(int i) => colors[i % colors.length];

  /// 0–1, the same for the same [i] and [k] every frame.
  static double _rand(int i, int k) {
    final v = math.sin(i * 127.1 + k * 311.7) * 43758.5453;
    return v - v.floorToDouble();
  }

  /// The rocket on its way up at [p] of the climb: fast off the thumb,
  /// slowing as it nears the top, with a little wobble.
  Offset _rocketAt(double p) {
    final e = 1 - (1 - p) * (1 - p);
    final at = Offset.lerp(launch, center, e)!;
    return at + Offset(math.sin(p * math.pi * 3) * 5 * (1 - p), 0);
  }

  void _rise(Canvas canvas, double p) {
    final head = _rocketAt(p);
    final gold = _color(0);
    // Its trail, fading behind it.
    const steps = 16;
    for (var k = steps; k >= 1; k--) {
      final q = p - k * 0.022;
      if (q < 0) continue;
      final fade = 1 - k / steps;
      canvas.drawCircle(
        _rocketAt(q),
        0.7 + 2.0 * fade,
        Paint()..color = gold.withValues(alpha: 0.75 * fade),
      );
    }
    // Embers dropping off the trail.
    for (var k = 0; k < 8; k++) {
      final q0 = k / 8;
      if (p < q0) continue;
      final age = p - q0;
      if (age > 0.45) continue;
      final from = _rocketAt(q0);
      canvas.drawCircle(
        from + Offset((_rand(k, 1) - 0.5) * 26 * age, 60 * age * age + 8 * age),
        1.2,
        Paint()..color = _color(k).withValues(alpha: 0.8 * (1 - age / 0.45)),
      );
    }
    // The head: a glow and a white-hot core.
    canvas
      ..drawCircle(
        head,
        8,
        Paint()
          ..color = gold.withValues(alpha: 0.55)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 6),
      )
      ..drawCircle(head, 2.8, Paint()..color = Colors.white);
  }

  void _sparksOut(
    Canvas canvas,
    double p, {
    required int count,
    required double reach,
    required double spread,
    required int seed,
  }) {
    final out = 1 - math.pow(1 - p, 3).toDouble();
    final fade = math.pow(1 - p, 1.3).toDouble();
    if (fade <= 0.01) return;
    final crackling = p > 0.4;
    final flicker = (t * 46).floor();
    for (var n = 0; n < count; n++) {
      final i = seed + n;
      final a = 2 * math.pi * n / count + (_rand(i, 2) - 0.5) * 0.12;
      final dir = Offset(math.cos(a), math.sin(a));
      final r = radius * (reach + spread * _rand(i, 3)) * out;
      final droop = 84 * p * p * (0.6 + 0.4 * _rand(i, 4));
      final tip = center + dir * r + Offset(0, droop);
      // A long streak while it flies, shrinking to a point as it slows.
      final length = math.min(r, 10 + 72 * math.pow(1 - p, 1.5).toDouble());
      final tail = center + dir * (r - length) + Offset(0, droop * 0.82);
      final color = _color(n + seed ~/ 250);
      canvas.drawLine(
        tail,
        tip,
        Paint()
          ..shader = LinearGradient(
            colors: [
              color.withValues(alpha: 0),
              color.withValues(alpha: fade),
            ],
          ).createShader(Rect.fromPoints(tail, tip))
          ..strokeWidth = 3.2 - 1.6 * p
          ..strokeCap = StrokeCap.round,
      );
      canvas.drawCircle(
        tip,
        1.9,
        Paint()
          ..color = Color.lerp(
            color,
            Colors.white,
            0.6,
          )!.withValues(alpha: fade),
      );
      // The crackle: glitter popping on and off around each spark's end.
      if (crackling) {
        for (var k = 0; k < 2; k++) {
          if (_rand(i * 7 + k, flicker) < 0.62) continue;
          final jitter = Offset(
            (_rand(i, flicker + k * 13) - 0.5) * 22,
            (_rand(i + 50, flicker + k * 17) - 0.5) * 22,
          );
          canvas.drawCircle(
            tip + jitter,
            0.9 + 1.3 * _rand(i, k + 9),
            Paint()..color = Colors.white.withValues(alpha: 0.9 * fade),
          );
        }
      }
    }
  }

  /// Each ball leaves a short streak of sparks behind it as it flies out.
  void _trails(Canvas canvas) {
    for (var i = 0; i < slots.length; i++) {
      final slot = slots[i];
      if (slot == null) continue;
      final raw = FireworkOpen.ballRaw(t, i);
      if (raw <= 0 || raw >= 1) continue;
      final at = Offset.lerp(center, slot, FireworkOpen.ball(t, i))!;
      final away = at - center;
      if (away.distance < 1) continue;
      final dir = away / away.distance;
      final length = math.min(away.distance, 14 + 46 * (1 - raw));
      final color = _color(i * 3 + 1);
      for (var k = 0; k < 6; k++) {
        final along = length * k / 6;
        canvas.drawCircle(
          at -
              dir * along +
              Offset(
                (_rand(i, k) - 0.5) * 6 * (k / 6),
                (_rand(i + 9, k) - 0.5) * 6 * (k / 6),
              ),
          2.4 * (1 - k / 7),
          Paint()..color = color.withValues(alpha: (1 - raw) * (1 - k / 7)),
        );
      }
    }
  }

  void _shockwave(Canvas canvas, double p) {
    if (p >= 0.45) return;
    final q = p / 0.45;
    canvas.drawCircle(
      center,
      radius * 1.9 * Curves.easeOutCubic.transform(q),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 5 * (1 - q)
        ..color = _color(0).withValues(alpha: 0.7 * (1 - q)),
    );
  }

  void _flash(Canvas canvas, double p) {
    final f = p < 0.06 ? p / 0.06 : (1 - (p - 0.06) / 0.24).clamp(0.0, 1.0);
    if (f <= 0) return;
    final r = lerpDouble(56, 190, (p * 4).clamp(0.0, 1.0))!;
    canvas.drawCircle(
      center,
      r,
      Paint()
        ..shader = RadialGradient(
          colors: [
            Colors.white.withValues(alpha: 0.95 * f),
            _color(0).withValues(alpha: 0.55 * f),
            _color(0).withValues(alpha: 0),
          ],
          stops: const [0, 0.35, 1],
        ).createShader(Rect.fromCircle(center: center, radius: r)),
    );
  }

  @override
  bool shouldRepaint(FireworkOpenPainter old) => old.t != t;
}
