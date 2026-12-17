import 'package:flutter/gestures.dart' show kTouchSlop;
import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';

import '../theme/app_motion.dart';

/// Shared motion. Every animation here is one-shot and cheap: no controllers to
/// leak, and each one respects the platform "reduce motion" setting.

/// A one-shot entrance — fade in while rising a few pixels.
///
/// `index` staggers siblings so a screen assembles top-down instead of popping
/// in all at once. The stagger is folded into a single tween via [Interval],
/// so there is no timer and no controller to dispose.
///
/// A brisk theme ([AppMotion]) skips the stagger: everything arrives at once,
/// in a short fade with a smaller rise.
class Reveal extends StatelessWidget {
  const Reveal({required this.child, this.index = 0, super.key});

  final Widget child;

  /// Position among siblings. Each step delays the entrance by [_stagger].
  final int index;

  static const _duration = Duration(milliseconds: 380);
  static const _stagger = Duration(milliseconds: 60);
  static const _rise = 18.0;

  static const _briskDuration = Duration(milliseconds: 160);
  static const _briskRise = 6.0;

  /// A fluid theme's entrance: rows float up on a soft spring that lands
  /// with the faintest settle, growing from just under full size, while
  /// the fade runs ahead so nothing is ever half-seen for long.
  static const _fluidDuration = Duration(milliseconds: 520);
  static final _fluidSpring = const AppSpring(0.46, 0.78).curve;

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.disableAnimationsOf(context)) return child;

    final style = AppMotion.of(context);
    final brisk = style == MotionStyle.brisk;
    final fluid = style == MotionStyle.fluid;
    final delay = brisk ? Duration.zero : _stagger * index;
    final run = brisk
        ? _briskDuration
        : fluid
        ? _fluidDuration
        : _duration;
    final total = run + delay;
    final start = delay.inMicroseconds / total.inMicroseconds;
    final rise = brisk ? _briskRise : _rise;

    if (fluid) {
      return TweenAnimationBuilder<double>(
        tween: Tween(begin: 0, end: 1),
        duration: total,
        child: child,
        builder: (context, raw, child) {
          final t = ((raw - start) / (1 - start)).clamp(0.0, 1.0);
          if (t >= 1) return child!;
          final m = _fluidSpring.transform(t);
          return Opacity(
            opacity: Curves.easeOut.transform((t * 1.8).clamp(0.0, 1.0)),
            child: Transform.translate(
              offset: Offset(0, (1 - m) * rise),
              child: Transform.scale(
                scale: 0.97 + 0.03 * m,
                alignment: Alignment.topCenter,
                child: child,
              ),
            ),
          );
        },
      );
    }

    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: total,
      curve: Interval(start, 1, curve: Curves.easeOutCubic),
      child: child,
      builder: (context, t, child) => Opacity(
        opacity: t,
        child: Transform.translate(
          offset: Offset(0, (1 - t) * rise),
          child: child,
        ),
      ),
    );
  }
}

/// Shrinks its child while a finger is down, giving a card the same physical
/// give a button has.
///
/// Uses [Listener] rather than [GestureDetector] on purpose: it observes raw
/// pointer events without entering the gesture arena, so an [InkWell] beneath
/// still gets its tap and its ripple.
class PressScale extends StatefulWidget {
  const PressScale({required this.child, this.scale = 0.97, super.key});

  final Widget child;
  final double scale;

  @override
  State<PressScale> createState() => _PressScaleState();
}

class _PressScaleState extends State<PressScale>
    with SingleTickerProviderStateMixin {
  bool _down = false;
  Offset _origin = Offset.zero;

  /// On a spring, not a fixed tween: a quick tap that lifts before the dip
  /// finishes turns round with the speed it has, and a fluid theme lets go
  /// with a soft settle a hair past rest.
  late final _scale = AnimationController.unbounded(vsync: this, value: 1);

  void _set(bool down) {
    // The press can end after the card is gone — holding one can swap the
    // whole page out (the Dashboard's editor) before the finger lifts.
    if (!mounted) return;
    if (_down == down) return;
    _down = down;
    if (MediaQuery.disableAnimationsOf(context)) return;
    final style = AppMotion.of(context);
    if (style == MotionStyle.brisk) {
      _scale.animateTo(
        down ? widget.scale : 1,
        duration: Duration(milliseconds: down ? 90 : 140),
        curve: Curves.easeOut,
      );
      return;
    }
    final spring = down
        ? AppSpring.press
        : style == MotionStyle.fluid
        ? AppSpring.snappy
        : AppSpring.smooth;
    _scale.animateWith(
      spring.simulation(_scale.value, down ? widget.scale : 1, _scale.velocity),
    );
  }

  /// A scroll is not a press. Once the finger travels past the touch slop the
  /// gesture belongs to the scrollable, and no tap-cancel is coming — so let go
  /// of the card ourselves rather than holding it shrunk for the whole drag.
  void _onMove(PointerMoveEvent event) {
    if (_down && (event.position - _origin).distance > kTouchSlop) _set(false);
  }

  @override
  void dispose() {
    _scale.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Listener(
      onPointerDown: (event) {
        _origin = event.position;
        _set(true);
      },
      onPointerMove: _onMove,
      onPointerUp: (_) => _set(false),
      onPointerCancel: (_) => _set(false),
      child: ScaleTransition(scale: _scale, child: widget.child),
    );
  }
}

/// A spring under its child's scale — the bounce of the tab bar's icons and
/// the ➕. It dips while a finger is down and springs back a little past
/// rest when it lifts; each time [active] turns on (the tab just picked) it
/// gives a small pop, then settles at [activeScale].
///
/// The press comes from [pressed] when the caller tracks the finger over a
/// larger area (a whole tab); otherwise the child's own pointer events
/// drive it — through a [Listener], so an [InkWell] beneath still gets its
/// tap and ripple. Off entirely under the system's "reduce motion".
///
/// A brisk theme ([AppMotion]) keeps only a quick, shallow dip: a stiff,
/// critically damped return with no overshoot, and no pop when picked. A
/// smooth one keeps the pop, softly, and settles without a visible bounce.
class SpringBounce extends StatefulWidget {
  const SpringBounce({
    required this.child,
    this.active = false,
    this.activeScale = 1,
    this.pressedScale = 0.84,
    this.pressed,
    super.key,
  });

  final Widget child;
  final bool active;
  final double activeScale;
  final double pressedScale;
  final bool? pressed;

  @override
  State<SpringBounce> createState() => _SpringBounceState();
}

class _SpringBounceState extends State<SpringBounce>
    with SingleTickerProviderStateMixin {
  // Underdamped: back from a press it runs ~4% past rest and settles within
  // half a second — a bounce you feel more than see.
  static final _spring = SpringDescription.withDampingRatio(
    mass: 1,
    stiffness: 420,
    ratio: 0.42,
  );

  // Brisk: home in about a tenth of a second, never past it.
  static final _briskSpring = SpringDescription.withDampingRatio(
    mass: 1,
    stiffness: 900,
    ratio: 1,
  );

  // Smooth: a soft landing — what overshoot is left is under half a percent.
  static final _smoothSpring = SpringDescription.withDampingRatio(
    mass: 1,
    stiffness: 380,
    ratio: 0.75,
  );

  late final _scale = AnimationController.unbounded(vsync: this, value: _rest);
  bool _down = false;
  MotionStyle _style = MotionStyle.fluid;
  Offset _origin = Offset.zero;

  double get _rest => widget.active ? widget.activeScale : 1;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _style = AppMotion.of(context);
  }

  void _springTo(double target, {double kick = 0}) {
    final (spring, kickScale) = switch (_style) {
      MotionStyle.brisk => (_briskSpring, 0.0),
      MotionStyle.smooth => (_smoothSpring, 0.4),
      MotionStyle.fluid => (_spring, 1.0),
    };
    _scale.animateWith(
      SpringSimulation(
        spring,
        _scale.value,
        target,
        _scale.velocity + kick * kickScale,
      ),
    );
  }

  void _setDown(bool down) {
    // A finger can outlast the button: let go after it has gone.
    if (!mounted || _down == down) return;
    _down = down;
    if (down) {
      // Half the dip under a brisk theme, three quarters under a smooth one.
      final depth = switch (_style) {
        MotionStyle.brisk => 0.5,
        MotionStyle.smooth => 0.75,
        MotionStyle.fluid => 1.0,
      };
      _scale.animateTo(
        1 - (1 - widget.pressedScale) * depth,
        duration: Duration(milliseconds: _style == MotionStyle.brisk ? 70 : 90),
        curve: Curves.easeOut,
      );
    } else {
      _springTo(_rest);
    }
  }

  @override
  void didUpdateWidget(SpringBounce old) {
    super.didUpdateWidget(old);
    if (widget.pressed != null && widget.pressed != old.pressed) {
      _setDown(widget.pressed!);
    }
    if (widget.active != old.active || widget.activeScale != old.activeScale) {
      // Picked: a pop up past rest (softer under a smooth theme, none under
      // a brisk one). Let go of: straight home.
      _springTo(_rest, kick: widget.active && !old.active ? 3.2 : 0);
    }
  }

  @override
  void dispose() {
    _scale.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.disableAnimationsOf(context)) {
      return Transform.scale(scale: _rest, child: widget.child);
    }
    final scaled = ScaleTransition(scale: _scale, child: widget.child);
    if (widget.pressed != null) return scaled;
    return Listener(
      onPointerDown: (event) {
        _origin = event.position;
        _setDown(true);
      },
      // A drag that leaves the touch slop belongs to whatever scrolls —
      // let go rather than holding the dip for the whole drag.
      onPointerMove: (event) {
        if (_down && (event.position - _origin).distance > kTouchSlop) {
          _setDown(false);
        }
      },
      onPointerUp: (_) => _setDown(false),
      onPointerCancel: (_) => _setDown(false),
      child: scaled,
    );
  }
}

/// A rounded progress bar whose fill grows into place.
///
/// Prefer this over [LinearProgressIndicator] for anything that shows a
/// *value* — its rounded fill sits in a visible groove and it animates whenever
/// the value changes, not just on first build.
class AnimatedBar extends StatelessWidget {
  const AnimatedBar({
    required this.fraction,
    required this.color,
    this.track,
    this.height = 8,
    this.duration = const Duration(milliseconds: 700),
    super.key,
  });

  /// Clamped to 0..1 — an overspent budget fills the bar, it does not overflow.
  final double fraction;
  final Color color;

  /// The unfilled remainder. Defaults to the theme's recessed groove; pass a
  /// colour when the remainder itself means something (income vs expense).
  final Color? track;
  final double height;
  final Duration duration;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final target = fraction.clamp(0.0, 1.0).toDouble();
    final animate = !MediaQuery.disableAnimationsOf(context);

    return ClipRRect(
      borderRadius: BorderRadius.circular(999),
      child: SizedBox(
        height: height,
        child: ColoredBox(
          color: track ?? theme.colorScheme.surfaceContainerHighest,
          child: TweenAnimationBuilder<double>(
            tween: Tween(begin: animate ? 0 : target, end: target),
            duration: animate
                ? AppMotion.capped(context, duration)
                : Duration.zero,
            curve: Curves.easeOutCubic,
            builder: (context, value, _) => FractionallySizedBox(
              alignment: Alignment.centerLeft,
              widthFactor: value,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: color,
                  borderRadius: BorderRadius.circular(999),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
