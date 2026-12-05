import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';

import 'theme_shape.dart';

export 'theme_shape.dart' show MotionStyle;

/// How much the active theme moves — its [ThemeShape.motion].
///
/// Classic is [MotionStyle.brisk]: a working look, where motion only
/// confirms what happened and never makes you wait. Pages open with the
/// platform's own push, cut to about half its length; nothing springs past
/// where it lands, nothing staggers in, and numbers and bars arrive quickly.
/// Noir is [MotionStyle.smooth] and Glass [MotionStyle.fluid]: both keep the
/// full motion, Noir settling without a bounce.
abstract final class AppMotion {
  /// A brisk theme's page push, and its quicker way back.
  static const pushDuration = Duration(milliseconds: 240);
  static const popDuration = Duration(milliseconds: 200);

  static MotionStyle of(BuildContext context) => ThemeShape.of(context).motion;

  static bool isBrisk(BuildContext context) => of(context) == MotionStyle.brisk;

  static bool isSmooth(BuildContext context) =>
      of(context) == MotionStyle.smooth;

  /// [fluid] as it is, or no longer than [cap] under a brisk theme.
  static Duration capped(
    BuildContext context,
    Duration fluid, {
    Duration cap = const Duration(milliseconds: 300),
  }) => isBrisk(context) && fluid > cap ? cap : fluid;

  /// [curve], or a plain ease-out in place of an overshooting one under a
  /// theme that settles without a bounce (brisk or smooth).
  static Curve settle(BuildContext context, Curve curve) =>
      of(context) == MotionStyle.fluid ? curve : Curves.easeOutCubic;
}

/// A spring described the way SwiftUI describes one: how long it takes to
/// respond ([response], seconds — the period of the undamped spring) and
/// how much of its bounce is damped away ([damping]: 1 = no overshoot,
/// lower = more bounce). Easier to reason about than stiffness and damping
/// coefficients, and every spring in the app can share one vocabulary.
///
/// Drive an unbounded [AnimationController] with [simulation] so a
/// retarget mid-flight keeps the motion's velocity — interruptible, the way
/// Liquid Glass moves — or use [curve] where a fixed-length curve is needed.
@immutable
class AppSpring {
  const AppSpring(this.response, this.damping);

  final double response;
  final double damping;

  /// Settles without overshoot — page-scale and layout motion.
  static const smooth = AppSpring(0.5, 1);

  /// Quick, with the faintest overshoot — selection, toggles, releases of a
  /// pressed pane.
  static const snappy = AppSpring(0.34, 0.86);

  /// A visible, friendly bounce — Liquid Glass letting go of a finger, the
  /// tab droplet landing.
  static const bouncy = AppSpring(0.42, 0.62);

  /// The instant a finger lands: fast and nearly critical.
  static const press = AppSpring(0.18, 0.95);

  /// Something being dragged follows the finger on this — tight, so it
  /// never feels laggy, soft enough to read as liquid.
  static const interactive = AppSpring(0.15, 0.86);

  SpringDescription get description {
    final stiffness = math.pow(2 * math.pi / response, 2).toDouble();
    final c = 4 * math.pi * damping / response;
    return SpringDescription(mass: 1, stiffness: stiffness, damping: c);
  }

  SpringSimulation simulation(double from, double to, [double velocity = 0]) =>
      SpringSimulation(
        description,
        from,
        to,
        velocity,
        tolerance: const Tolerance(distance: 0.0005, velocity: 0.005),
      );

  /// About how long the spring takes to come to rest from 0 to 1.
  Duration get settleDuration {
    final sim = simulation(0, 1);
    var t = 0.0;
    while (t < 3 && !sim.isDone(t)) {
      t += 1 / 120;
    }
    return Duration(microseconds: (t * 1e6).round());
  }

  /// This spring as a fixed-length [Curve] over [settleDuration].
  Curve get curve => _SpringCurve(this);
}

class _SpringCurve extends Curve {
  _SpringCurve(AppSpring spring)
    : _sim = spring.simulation(0, 1),
      _seconds = spring.settleDuration.inMicroseconds / 1e6;

  final SpringSimulation _sim;
  final double _seconds;

  @override
  double transformInternal(double t) => _sim.x(t * _seconds);

  // Exactly 1 at the end, whatever the spring's tail.
  @override
  double transform(double t) => t >= 1 ? 1 : transformInternal(t);
}
