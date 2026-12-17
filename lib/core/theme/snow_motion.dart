import 'dart:math' as math;

import 'package:flutter/widgets.dart';

/// The snow lying along the top of one card, bar or button. Anything solid
/// that goes through it ([SnowMotion.strike]) knocks off just the stretch it
/// hits, which then slowly gathers again.
class SnowBank {
  SnowBank({required this.seed, required this.box});

  final int seed;

  /// What it lies on, while that is showing.
  final RenderBox? Function() box;

  double radius = 0;

  /// On a part of the app that stays put while pages scroll: a fast scroll
  /// leaves its snow alone.
  bool fixed = false;

  static const _columns = 40;

  /// When each stretch was last knocked off.
  final _struck = List<double>.filled(_columns, double.negativeInfinity);

  /// How far below the top the surface's own edge is at [x], round its corner.
  static double edge(double x, double w, double r) {
    final d = x < r
        ? r - x
        : x > w - r
        ? x - (w - r)
        : 0.0;
    return d <= 0 ? 0 : r - math.sqrt(math.max(0, r * r - d * d));
  }

  /// How much snow lies [u] of the way along (0–1), of what would.
  double at(double u, double now) {
    final c = u * _columns - 0.5, i = c.floor();
    double column(int i) {
      final since = now - _struck[i.clamp(0, _columns - 1)];
      return Curves.easeInOut.transform(((since - 2) / 9).clamp(0.0, 1.0));
    }

    final a = column(i);
    return a + (column(i + 1) - a) * (c - i);
  }
}

/// A lump of snow in the air.
class SnowClump {
  SnowClump(this.at, this.velocity, this.size);

  Offset at, velocity;
  final double size;
  double age = 0;

  static const life = 2.2;
}

/// How an imported theme's loose things — snow on the cards, icicles, bells,
/// the string of lights — are being moved about. Scrolling, dragging and the
/// mouse push them; a spring brings them back, a little past rest each time.
/// One for the whole app, so everything leans the same way at once.
///
/// Stepped by `ThemeEffectsOverlay`. Nothing moves without it, nor with the
/// system's reduced motion on.
class SnowMotion extends ChangeNotifier {
  SnowMotion._();
  static final instance = SnowMotion._();

  /// Seconds it has been running.
  double time = 0;

  /// How far things lean, in logical pixels: to the right, and down.
  double x = 0, y = 0;
  double _vx = 0, _vy = 0;

  /// When the page last went by so fast that the snow came off, and how the
  /// snow lay until then: the time it had come off before that.
  double? _off, _offBefore;

  /// How fast, and which way, the page was going when it came off.
  double shedPush = 0;

  /// Seconds for what comes off to be gone.
  static const shedSeconds = 1.1;

  /// Seconds since the snow came off; null when it hasn't lately.
  double? get sinceShed {
    final off = _off;
    if (off == null || time - off > shedSeconds) return null;
    return time - off;
  }

  /// How much snow lies on the card numbered [seed], 0–1. After it has come
  /// off, a card stays bare for a moment and then gathers it again, each in
  /// its own time.
  double depthOf(int seed) {
    final off = _off;
    if (off == null) return 1;
    final since = time - off;
    if (since < 0.22) {
      return _gathered(seed, off, _offBefore) * (1 - since / 0.22);
    }
    return _gathered(seed, time, off);
  }

  static double _gathered(int seed, double now, double? off) {
    if (off == null) return 1;
    final wait = 1.4 + 0.5 * (seed % 4), takes = 8.0 + 1.5 * (seed % 5);
    return Curves.easeInOut.transform(
      ((now - off - wait) / takes).clamp(0.0, 1.0),
    );
  }

  /// How far the page has been scrolled and the air pushed, for snow in the
  /// air to be carried along by.
  double travel = 0, gust = 0;

  /// How fast the page is going: decays to nothing in a moment at rest.
  double _energy = 0;

  final Set<SnowBank> _banks = {};
  void addBank(SnowBank bank) => _banks.add(bank);
  void removeBank(SnowBank bank) => _banks.remove(bank);

  /// Snow knocked into the air, in screen coordinates.
  final List<SnowClump> clumps = [];
  static const _maxClumps = 220;

  /// Solid round things moving over the screen — the quick actions springing
  /// out of the ➕ — as (centre, radius). Set every frame they move, emptied
  /// when they've gone.
  List<(Offset, double)> strikers = const [];
  List<(Offset, double)> _struckFrom = const [];

  final _random = math.Random(7);

  /// Knocks snow off every bank that a disc going [from]–[to] passes through,
  /// and throws it the way the disc was going.
  void strike(Offset from, Offset to, double radius, double dt) {
    var v = (to - from) / dt;
    if (v.distance < 30) return;
    if (v.distance > 1100) v *= 1100 / v.distance;
    for (final bank in _banks) {
      final box = bank.box();
      if (box == null || !box.attached || !box.hasSize) continue;
      final a = box.globalToLocal(from), b = box.globalToLocal(to);
      final size = box.size, reach = radius + 5;
      if (math.max(a.dx, b.dx) < -reach ||
          math.min(a.dx, b.dx) > size.width + reach ||
          math.max(a.dy, b.dy) < -reach - 8 ||
          math.min(a.dy, b.dy) > size.height + reach) {
        continue;
      }
      final r = math.min(bank.radius, size.height / 2);
      final whole = bank.fixed ? 1.0 : depthOf(bank.seed);
      const n = SnowBank._columns;
      for (var i = 0; i < n; i++) {
        final u = (i + 0.5) / n, x = u * size.width;
        final at = Offset(x, SnowBank.edge(x, size.width, r) - 2);
        final near = _nearest(a, b, at);
        if ((at - near).distance > reach) continue;
        final lay = whole * bank.at(u, time);
        // Whatever had just begun to gather stays off too.
        bank._struck[i] = time;
        if (lay < 0.12) continue;
        // Lumps for as much as lay there: wider stretches throw more.
        var away = at - near;
        away = away.distance < 1 ? const Offset(0, -1) : away / away.distance;
        final lumps = (size.width / n * lay / 2.6).ceil().clamp(1, 4);
        for (var k = 0; k < lumps; k++) {
          if (clumps.length >= _maxClumps) clumps.removeAt(0);
          final p = _random.nextDouble(), q = _random.nextDouble();
          clumps.add(
            SnowClump(
              box.localToGlobal(
                at + Offset((p - 0.5) * size.width / n, -6 * q),
              ),
              v * (0.35 + 0.5 * q) +
                  away * v.distance * (0.15 + 0.25 * p) +
                  Offset((p - 0.5) * 150, -60 - 130 * q),
              1.2 + 3.6 * p * p * p + 0.8 * q,
            ),
          );
        }
      }
    }
  }

  static Offset _nearest(Offset a, Offset b, Offset p) {
    final ab = b - a, l = ab.distanceSquared;
    if (l == 0) return a;
    final t = ((p - a).dx * ab.dx + (p - a).dy * ab.dy) / l;
    return a + ab * t.clamp(0.0, 1.0);
  }

  void _stepClumps(double dt) {
    final before = _struckFrom, now = strikers;
    _struckFrom = now;
    final moved = before.length == now.length;
    if (moved) {
      for (var i = 0; i < now.length; i++) {
        strike(before[i].$1, now[i].$1, now[i].$2, dt);
      }
    }
    for (final c in clumps) {
      c.age += dt;
      // Powder is slowed by the air far more than a lump is.
      c.velocity =
          c.velocity * math.exp(-dt * 3.4 / c.size) + Offset(0, 900 * dt);
      c.at += c.velocity * dt;
      // Bounces off whatever is still in its way, keeping little of it.
      for (var i = 0; i < now.length; i++) {
        final (centre, radius) = now[i];
        final out = c.at - centre, d = out.distance;
        if (d >= radius || d < 0.01) continue;
        final normal = out / d;
        final carried = moved ? (centre - before[i].$1) / dt : Offset.zero;
        final hit = c.velocity - carried;
        final into = hit.dx * normal.dx + hit.dy * normal.dy;
        c.at = centre + normal * radius;
        if (into < 0) c.velocity -= normal * (into * 1.35);
      }
    }
    clumps.removeWhere((c) => c.age > SnowClump.life);
  }

  /// The page or a finger moved by [delta].
  void push(Offset delta) {
    if (!hasListeners) return;
    _vx = (_vx + delta.dx * 3).clamp(-190.0, 190.0);
    _vy = (_vy + delta.dy * 3).clamp(-190.0, 190.0);
  }

  void scrolled(Offset delta) {
    travel += delta.dy;
    _energy += delta.distance;
    if (delta.dy != 0) shedPush = delta.dy.sign;
    push(delta);
  }

  void step(double dt) {
    if (dt <= 0) return;
    // A dropped frame must not throw the spring.
    dt = math.min(dt, 0.04);
    time += dt;
    const stiffness = 70.0, damping = 4.6;
    _vx += (-stiffness * x - damping * _vx) * dt;
    _vy += (-stiffness * y - damping * _vy) * dt;
    x = (x + _vx * dt).clamp(-14.0, 14.0);
    y = (y + _vy * dt).clamp(-9.0, 9.0);
    gust += x * dt * 7;
    _energy *= math.exp(-3.5 * dt);
    if (_energy > 300) {
      final off = _off;
      // Still at it: what little has gathered goes too.
      if (off == null || time - off > shedSeconds) {
        _offBefore = off;
        _off = time;
      }
    }
    _stepClumps(dt);
    notifyListeners();
  }

  @visibleForTesting
  void reset() {
    time = x = y = _vx = _vy = travel = gust = _energy = shedPush = 0;
    _off = _offBefore = null;
    clumps.clear();
    strikers = _struckFrom = const [];
  }
}
