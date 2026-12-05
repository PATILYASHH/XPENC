import 'package:flutter/animation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:xpenc/core/theme/app_motion.dart';
import 'package:xpenc/core/theme/glass.dart';

void main() {
  group('GlassFeel storage', () {
    test('round-trips through its storage name', () {
      const feel = GlassFeel(GlassMaterial.glassmorphism, 0.7);
      expect(feel.storageName, 'glassmorphism:70');
      expect(GlassFeel.parse(feel.storageName), feel);
    });

    test('null, empty or unknown values fall back to the standard glass', () {
      expect(GlassFeel.parse(null), GlassFeel.standard);
      expect(GlassFeel.parse(''), GlassFeel.standard);
      expect(GlassFeel.parse('deep:40'), GlassFeel.standard);
      expect(GlassFeel.parse('liquid:abc'), GlassFeel.standard);
    });

    test('an out-of-range percentage is clamped', () {
      expect(GlassFeel.parse('liquid:250').intensity, 1);
      expect(GlassFeel.parse('liquid:-5').intensity, 0);
    });
  });

  group('GlassTone.tuned', () {
    const ink = GlassTone.ink;

    test('the standard feel is the tone itself — no change for anyone', () {
      expect(identical(ink.tuned(GlassFeel.standard), ink), isTrue);
    });

    test('clearer Liquid Glass thins the frost; frosted thickens it', () {
      final clear = ink.tuned(const GlassFeel(GlassMaterial.liquid, 0));
      final frosted = ink.tuned(const GlassFeel(GlassMaterial.liquid, 1));
      expect(clear.controlFrost.a, lessThan(ink.controlFrost.a));
      expect(frosted.controlFrost.a, greaterThan(ink.controlFrost.a));
      // The bar and sheets hold text: never fully clear.
      expect(clear.barFrost.a, greaterThan(0.3));
      expect(clear.sheetFrost.a, greaterThan(0.6));
    });

    test('glassmorphism is a white veil that thickens with glassiness', () {
      final lo = ink.tuned(const GlassFeel(GlassMaterial.glassmorphism, 0));
      final hi = ink.tuned(const GlassFeel(GlassMaterial.glassmorphism, 1));
      expect(hi.frostHigh.a, greaterThan(lo.frostHigh.a));
      expect(lo.frostHigh.r, 1);
    });
  });

  test('glassmorphism has no lens; Liquid Glass bends more as it clears', () {
    const morph = GlassFeel(GlassMaterial.glassmorphism, 0.5);
    expect(morph.refractionScale, 0);
    expect(morph.lightScale, 0);
    expect(
      const GlassFeel(GlassMaterial.liquid, 0).refractionScale,
      greaterThan(const GlassFeel(GlassMaterial.liquid, 1).refractionScale),
    );
    expect(GlassFeel.standard.blurScale, closeTo(1, 0.001));
  });

  test('AppSpring curves start at 0 and land exactly on 1', () {
    for (final s in [AppSpring.smooth, AppSpring.snappy, AppSpring.bouncy]) {
      expect(s.curve.transform(0), closeTo(0, 1e-6));
      expect(s.curve.transform(1), 1);
      expect(s.settleDuration, lessThan(const Duration(seconds: 1)));
    }
    // A bouncy spring runs past its target; a smooth one never does.
    final bouncy = AppSpring.bouncy.curve;
    final smooth = AppSpring.smooth.curve;
    double peak(Curve c) => [
      for (var i = 0; i <= 100; i++) c.transform(i / 100),
    ].reduce((a, b) => a > b ? a : b);
    expect(peak(bouncy), greaterThan(1.01));
    expect(peak(smooth), lessThanOrEqualTo(1.0005));
  });
}
