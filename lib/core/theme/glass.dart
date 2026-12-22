import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';

import 'app_colors.dart';
import 'app_motion.dart';
import 'ice.dart';
import 'theme_shape.dart';
import '../../core/l10n/l10n.dart';

/// The Glass theme's building blocks, modelled on iOS's Liquid Glass. A
/// theme that sits on ice (Christmas 2026) is made of the same pieces on
/// [GlassBackdrop.ice]; what makes it ice rather than glass is in
/// `ice.dart`, and only drawn when [AppSurface.isIce].
///
/// Two materials, two layers — the same split Apple draws:
///  * **Content** ([GlassPane]): cards and grouped lists. A thin, mostly
///    clear pane that blurs whatever is behind it, with a light-catching rim.
///  * **Controls** ([LiquidGlass]): everything that floats above content —
///    the tab bar, top-bar buttons, the ➕, sheets. Near-clear glass with
///    real *lensing*: on Impeller a fragment shader bends the backdrop at the
///    rim (`shaders/liquid_glass.frag`); elsewhere it degrades to blur alone.
///
/// What sits behind it all is the user's [GlassBackdrop]; its [GlassTone]
/// decides whether the glass is light or dark.
class GlassStyle {
  const GlassStyle._();

  /// Content panes: enough blur to soften what's behind into colour.
  static const double contentBlur = 20;

  /// Controls: barely any — iOS's glass keeps what slides beneath it
  /// recognisable, and the lens needs that detail to bend.
  static const double controlBlur = 3.5;

  /// The tab bar: whole rows of coloured icons and amounts slide under it,
  /// and at [controlBlur] they read as smudges behind the tabs. Diffused
  /// enough to stay calm, still clear enough for the lens to bend — iOS 27's
  /// own fix for busy content under glass.
  static const double barBlur = 9;

  /// Blur behind an open dialog — the page frosts over.
  static const double barrierBlur = 12;
}

/// Every colour a glass surface takes, for one kind of background. Light
/// glass is a whisper of white over a bright backdrop; dark glass a whisper
/// of white over a dark one, with softer rims and deeper shadows.
@immutable
class GlassTone {
  const GlassTone({
    required this.brightness,
    required this.frostHigh,
    required this.frostLow,
    required this.controlFrost,
    required this.selected,
    required this.sheetFrost,
    required this.floating,
    required this.solidFrost,
    required this.fill,
    required this.separator,
    required this.rimStrength,
    required this.shadowOpacity,
    required this.barrier,
    required this.quiet,
    required this.grabber,
    required this.switchOff,
    required this.track,
    required this.thumb,
    required this.edge,
    required this.ambient,
    this.ambientBlur = 18,
    Color? barFrost,
  }) : _barFrost = barFrost;

  final Brightness brightness;

  /// Content pane frost, top-left to bottom-right.
  final Color frostHigh;
  final Color frostLow;

  /// Control frost — nearly clear.
  final Color controlFrost;

  /// The selected-tab droplet and similar "this one" lenses.
  final Color selected;

  /// Sheets and dialogs hold forms and lists, so they frost denser.
  final Color sheetFrost;
  final Color floating;

  /// Menus and pickers Material paints with no blur behind them.
  final Color solidFrost;

  /// Inputs, chips and secondary buttons.
  final Color fill;

  final Color separator;

  /// Multiplier on the white rim's brightness.
  final double rimStrength;
  final double shadowOpacity;
  final Color barrier;

  /// Disclosure chevrons and similar quiet glyphs.
  final Color quiet;
  final Color grabber;
  final Color switchOff;
  final Color track;

  /// Selected segment of a segmented control.
  final Color thumb;

  /// Hairline edge of inputs and outlined buttons.
  final Color edge;

  /// Opacity of the ambient glow around cards.
  final double ambient;

  /// How far that glow may spread (its largest blur sigma).
  final double ambientBlur;

  /// The tab bar's frost: whole lists slide under it, so where content is
  /// busy it smokes over what passes beneath instead of showing it as
  /// coloured blots. Defaults to [controlFrost].
  Color get barFrost => _barFrost ?? controlFrost;
  final Color? _barFrost;

  bool get isDark => brightness == Brightness.dark;

  /// Light glass over a colourful, bright backdrop.
  static const light = GlassTone(
    brightness: Brightness.light,
    frostHigh: Color(0x61FFFFFF),
    frostLow: Color(0x38FFFFFF),
    controlFrost: Color(0x1FFFFFFF),
    selected: Color(0x1F787880),
    sheetFrost: Color(0xB8F7F8FC),
    floating: Color(0xD9FFFFFF),
    solidFrost: Color(0xF5F8F9FC),
    fill: Color(0x80FFFFFF),
    separator: Color(0x243C3C43),
    rimStrength: 1,
    shadowOpacity: 0.10,
    barrier: Color(0x29000000),
    quiet: Color(0xFFB4B4BA),
    grabber: Color(0x4D3C3C43),
    switchOff: Color(0x29787880),
    track: Color(0x1F787880),
    thumb: Color(0xFFFFFFFF),
    ambient: 0.42,
    edge: Color(0xB3FFFFFF),
  );

  /// Light glass over a plain white page — cards need body to show at all.
  static const paper = GlassTone(
    brightness: Brightness.light,
    frostHigh: Color(0xF2FFFFFF),
    frostLow: Color(0xE0FFFFFF),
    controlFrost: Color(0x8CFFFFFF),
    selected: Color(0x1F787880),
    sheetFrost: Color(0xD9F7F8FC),
    floating: Color(0xEBFFFFFF),
    solidFrost: Color(0xF5F8F9FC),
    fill: Color(0xFFFFFFFF),
    separator: Color(0x243C3C43),
    rimStrength: 1,
    shadowOpacity: 0.08,
    barrier: Color(0x29000000),
    quiet: Color(0xFFB4B4BA),
    grabber: Color(0x4D3C3C43),
    switchOff: Color(0x29787880),
    track: Color(0x1F787880),
    thumb: Color(0xFFFFFFFF),
    ambient: 0.18,
    edge: Color(0x1F3C3C43),
  );

  /// Dark glass over a colourful, dark backdrop: smoky, the way iOS's dark
  /// glass reads over a vivid wallpaper — a white tint there would wash the
  /// content out against the colour behind it.
  static const dark = GlassTone(
    brightness: Brightness.dark,
    frostHigh: Color(0x660E1020),
    frostLow: Color(0x8C0E1020),
    controlFrost: Color(0x4D12141F),
    selected: Color(0x1FFFFFFF),
    sheetFrost: Color(0xBF1C1C1E),
    floating: Color(0xE62C2C2E),
    solidFrost: Color(0xF22C2C2E),
    fill: Color(0x29FFFFFF),
    separator: Color(0x33FFFFFF),
    rimStrength: 0.55,
    shadowOpacity: 0.35,
    barrier: Color(0x66000000),
    quiet: Color(0xFF5C5C61),
    grabber: Color(0x66EBEBF5),
    switchOff: Color(0x52787880),
    track: Color(0x3D787880),
    thumb: Color(0x4DFFFFFF),
    ambient: 0.5,
    edge: Color(0x33FFFFFF),
  );

  /// Dark glass over pure black — iOS's dark grouped look, in glass.
  static const ice = GlassTone(
    brightness: Brightness.dark,
    // Deep, not bright: green and red amounts have to read on it.
    frostHigh: Color(0xA80D3245),
    frostLow: Color(0xC2061B28),
    controlFrost: Color(0x5272B4D2),
    selected: Color(0x4DBDEBFF),
    sheetFrost: Color(0xDB0C2433),
    floating: Color(0xF2123245),
    solidFrost: Color(0xF50F2B3C),
    fill: Color(0x2EA6DFF7),
    separator: Color(0x3DBDEBFF),
    rimStrength: 0.95,
    shadowOpacity: 0.5,
    barrier: Color(0x99020C14),
    quiet: Color(0xFF6E93A6),
    grabber: Color(0x80BDEBFF),
    switchOff: Color(0x5278A0B4),
    track: Color(0x3D78A0B4),
    thumb: Color(0x59BDEBFF),
    ambient: 0.16,
    ambientBlur: 12,
    edge: Color(0x4DBDEBFF),
    // Thick ice: what slides beneath the tabs is only a cold shape.
    barFrost: Color(0xB3153A4F),
  );

  /// Dark glass over pure black. No longer worn; see [GlassBackdrop].
  static const ink = GlassTone(
    brightness: Brightness.dark,
    frostHigh: Color(0x29FFFFFF),
    frostLow: Color(0x1AFFFFFF),
    controlFrost: Color(0x29FFFFFF),
    selected: Color(0x38FFFFFF),
    sheetFrost: Color(0xD91C1C1E),
    floating: Color(0xF22C2C2E),
    solidFrost: Color(0xF22C2C2E),
    fill: Color(0x29FFFFFF),
    separator: Color(0x33FFFFFF),
    rimStrength: 0.5,
    shadowOpacity: 0.5,
    barrier: Color(0x80000000),
    quiet: Color(0xFF5C5C61),
    grabber: Color(0x66EBEBF5),
    switchOff: Color(0x52787880),
    track: Color(0x3D787880),
    thumb: Color(0x4DFFFFFF),
    // On black there's no wallpaper light to spill: any glow is a grey haze
    // that blurs every card's edge. Cards stand on their own top-lit rim.
    ambient: 0,
    ambientBlur: 7,
    edge: Color(0x33FFFFFF),
    // Smoked glass: icons and amounts scrolling under the bar fade to a
    // hint of their colour, and the tabs stay the brightest thing on it.
    barFrost: Color(0xA62C2C2E),
  );
}

/// The kind of glass the Glass theme is made of — Settings → Theme → Glass.
/// A theme on ice offers the same two, as ice ([iceLabel]).
///
/// The name is what gets stored, so **never rename a value**. Add new ones
/// (Deep Glass is planned) at the end.
enum GlassMaterial {
  /// iOS's Liquid Glass: near-clear, lensed at the rim, lit by what's
  /// beneath it. Presses make it swell and glow under the finger.
  liquid(
    label: 'Liquid Glass',
    description: 'Clear glass that bends and catches the light beneath it',
    icon: Icons.water_drop_rounded,
    iceLabel: 'Clear ice',
    iceDescription:
        'See-through ice that bends light and cracks where you press',
    iceIcon: Icons.diamond_outlined,
  ),

  /// Classic glassmorphism: soft, evenly frosted panes behind a crisp
  /// light edge, no lens. Presses dip and settle.
  glassmorphism(
    label: 'Glassmorphism',
    description: 'Soft frosted panes with a crisp, even edge',
    icon: Icons.blur_on_rounded,
    iceLabel: 'Frosted ice',
    iceDescription: 'Cloudy slabs, white with frost, with an even edge',
    iceIcon: Icons.ac_unit_rounded,
  );

  const GlassMaterial({
    required String label,
    required String description,
    required this.icon,
    required String iceLabel,
    required String iceDescription,
    required this.iceIcon,
  }) : _label = label,
       _description = description,
       _iceLabel = iceLabel,
       _iceDescription = iceDescription;

  final String _label;
  final String _description;
  final String _iceLabel;
  final String _iceDescription;
  String get label => tr(_label);
  String get description => tr(_description);
  final IconData icon;

  /// The same material, named as ice.
  String get iceLabel => tr(_iceLabel);
  String get iceDescription => tr(_iceDescription);
  final IconData iceIcon;

  static GlassMaterial? byName(String name) {
    for (final m in values) {
      if (m.name == name) return m;
    }
    return null;
  }
}

/// How the Glass theme's glass feels: its [material] and its [intensity] —
/// the "glassiness" slider, from Clear (0) to Frosted (1). At 0.5 Liquid
/// Glass looks exactly as it always has.
///
/// Stored in `Settings.glassStyle` as `material:percent` (`liquid:50`). An
/// unknown value parses to [standard] rather than failing.
@immutable
class GlassFeel {
  const GlassFeel(this.material, this.intensity);

  static const standard = GlassFeel(GlassMaterial.liquid, 0.5);

  final GlassMaterial material;

  /// 0 = clearest, 1 = most frosted.
  final double intensity;

  bool get isLiquid => material == GlassMaterial.liquid;

  double get _t => intensity.clamp(0.0, 1.0);

  /// Multiplier on every glass surface's backdrop blur. Clear Liquid Glass
  /// keeps what's beneath sharp; glassmorphism is built on a heavy frost.
  double get blurScale => isLiquid ? 0.45 + 1.1 * _t : 1.7 + 1.5 * _t;

  /// Multiplier on the lens: clearer glass bends what's beneath it more
  /// visibly, frosted glass hides it. Glassmorphism has no lens.
  double get refractionScale => isLiquid ? 1.35 - 0.7 * _t : 0;

  /// Multiplier on the shader's caught light (rim glow, sheen).
  double get lightScale => isLiquid ? 1.15 - 0.3 * _t : 0;

  GlassFeel withMaterial(GlassMaterial m) => GlassFeel(m, intensity);
  GlassFeel withIntensity(double v) => GlassFeel(material, v.clamp(0.0, 1.0));

  String get storageName => '${material.name}:${(_t * 100).round()}';

  static GlassFeel parse(String? raw) {
    if (raw == null || raw.isEmpty) return standard;
    final parts = raw.split(':');
    final material = GlassMaterial.byName(parts.first);
    if (material == null) return standard;
    final pct = parts.length > 1 ? int.tryParse(parts[1]) : null;
    return GlassFeel(material, ((pct ?? 50).clamp(0, 100)) / 100);
  }

  @override
  bool operator ==(Object other) =>
      other is GlassFeel &&
      other.material == material &&
      (other.intensity - intensity).abs() < 0.001;

  @override
  int get hashCode => Object.hash(material, (intensity * 1000).round());

  @override
  String toString() => 'GlassFeel($storageName)';
}

extension GlassToneTuning on GlassTone {
  static GlassTone? _memoBase;
  static GlassFeel? _memoFeel;
  static GlassTone? _memo;

  /// This tone, made of [feel]'s glass. [GlassFeel.standard] is the tone
  /// itself. Memoised: every glass widget asks on every build.
  GlassTone tuned(GlassFeel feel) {
    if (feel == GlassFeel.standard) return this;
    if (identical(_memoBase, this) && _memoFeel == feel) return _memo!;
    final t = feel._t;
    final result = feel.isLiquid ? _liquid(t) : _morphism(t);
    _memoBase = this;
    _memoFeel = feel;
    return _memo = result;
  }

  /// Below 0.5 an alpha thins toward [floor]× itself; above, it thickens
  /// toward [ceiling].
  static Color _alpha(
    Color c,
    double t, {
    double floor = 0.3,
    double? ceiling,
  }) {
    final a = c.a;
    final top = math.max(a, ceiling ?? math.min(1, a * 2.2));
    final next = t <= 0.5
        ? a * (floor + (1 - floor) * (t / 0.5))
        : a + (top - a) * ((t - 0.5) / 0.5);
    return c.withValues(alpha: next.clamp(0.0, 1.0));
  }

  GlassTone _liquid(double t) => GlassTone(
    brightness: brightness,
    frostHigh: _alpha(frostHigh, t, floor: 0.35),
    frostLow: _alpha(frostLow, t, floor: 0.35),
    controlFrost: _alpha(controlFrost, t, floor: 0.25, ceiling: 0.55),
    selected: _alpha(selected, t, floor: 0.6, ceiling: 0.5),
    // Sheets and the bar hold text: they never go fully clear.
    sheetFrost: _alpha(sheetFrost, t, floor: 0.8, ceiling: 0.97),
    floating: floating,
    solidFrost: solidFrost,
    fill: _alpha(fill, t, floor: 0.6, ceiling: 0.4),
    separator: separator,
    rimStrength: rimStrength * (1.25 - 0.4 * t),
    shadowOpacity: shadowOpacity,
    barrier: barrier,
    quiet: quiet,
    grabber: grabber,
    switchOff: switchOff,
    track: track,
    thumb: thumb,
    edge: edge,
    ambient: ambient,
    ambientBlur: ambientBlur,
    barFrost: _alpha(barFrost, t, floor: 0.6, ceiling: 0.92),
  );

  GlassTone _morphism(double t) {
    double lerp(double a, double b) => a + (b - a) * t;
    // Glassmorphism is a white veil, whatever is behind it — thicker on a
    // light page, where a thin one wouldn't show.
    const white = Colors.white;
    Color veil(double lo, double hi) => white.withValues(
      alpha: isDark ? lerp(lo, hi) : lerp(lo * 3, hi * 3).clamp(0.0, 0.9),
    );
    return GlassTone(
      brightness: brightness,
      // Ice clouds over, but stays dark enough to read amounts on; glass is
      // the veil itself.
      frostHigh: identical(this, GlassTone.ice)
          ? Color.alphaBlend(veil(0.04, 0.09), frostHigh)
          : veil(0.1, 0.22),
      frostLow: identical(this, GlassTone.ice)
          ? Color.alphaBlend(veil(0.02, 0.06), frostLow)
          : veil(0.05, 0.14),
      controlFrost: veil(0.09, 0.2),
      selected: veil(0.14, 0.26),
      sheetFrost: _alpha(sheetFrost, t, floor: 0.8, ceiling: 0.95),
      floating: floating,
      solidFrost: solidFrost,
      fill: veil(0.1, 0.2),
      separator: separator,
      rimStrength: rimStrength,
      shadowOpacity: math.min(0.7, shadowOpacity * 1.4),
      barrier: barrier,
      quiet: quiet,
      grabber: grabber,
      switchOff: switchOff,
      track: track,
      thumb: thumb,
      edge: white.withValues(alpha: lerp(0.22, 0.34)),
      ambient: ambient,
      ambientBlur: ambientBlur,
      // The bar keeps a smoke under its veil: lists slide beneath it.
      barFrost: Color.alphaBlend(
        veil(0.08, 0.14),
        barFrost.withValues(alpha: barFrost.a * lerp(0.55, 0.85)),
      ),
    );
  }
}

// The five places light pools on a wallpaper, as (centre, radius as a
// fraction of the screen's longer side).
const _poolSpots = <(Alignment, double)>[
  (Alignment(-1.0, -0.95), 0.62),
  (Alignment(1.1, -0.45), 0.55),
  (Alignment(-0.9, 0.35), 0.50),
  (Alignment(1.0, 0.85), 0.58),
  (Alignment(-0.2, 1.15), 0.45),
];

/// What the Glass theme sits on — the user's pick under Theme →
/// Background. Plain pages (white, black) or soft pools of colour, the way
/// iOS wallpapers glow behind its glass.
///
/// The name is what gets stored, so **never rename a value**. Add new ones
/// at the end.
enum GlassBackdrop {
  aurora(
    label: 'Aurora',
    tone: GlassTone.light,
    base: Color(0xFFEFF2F8),
    pools: [
      Color(0xFFA9C4FF),
      Color(0xFFE6C8FF),
      Color(0xFFBDEBE0),
      Color(0xFFFFD6BF),
      Color(0xFFC9D6FF),
    ],
  ),
  white(label: 'White', tone: GlassTone.paper, base: Color(0xFFF2F2F7)),
  black(label: 'Black', tone: GlassTone.ink, base: Color(0xFF000000)),
  ocean(
    label: 'Ocean',
    tone: GlassTone.dark,
    base: Color(0xFF03101F),
    pools: [
      Color(0xFF0D5BA8),
      Color(0xFF0E8AA6),
      Color(0xFF2A3FB0),
      Color(0xFF0A7A72),
      Color(0xFF1B4C9E),
    ],
  ),
  sunset(
    label: 'Sunset',
    tone: GlassTone.light,
    base: Color(0xFFFFEDE3),
    pools: [
      Color(0xFFFFB08A),
      Color(0xFFFF8FBA),
      Color(0xFFC6A0FF),
      Color(0xFFFFD07A),
      Color(0xFFFF9E9E),
    ],
  ),
  nebula(
    label: 'Nebula',
    tone: GlassTone.dark,
    base: Color(0xFF07040F),
    pools: [
      Color(0xFF5B2BBF),
      Color(0xFFB0307E),
      Color(0xFF2A4FD6),
      Color(0xFF0F7F8A),
      Color(0xFF7A2BB0),
    ],
  ),

  /// The Ice theme's page: a frozen lake at night. The only one worn now —
  /// the others are kept so that what an older build stored still parses.
  ice(
    label: 'Ice',
    tone: GlassTone.ice,
    base: Color(0xFF03111B),
    pools: [
      Color(0xFF14587A),
      Color(0xFF0B3C5A),
      Color(0xFF0F4D66),
      Color(0xFF16647E),
      Color(0xFF093250),
    ],
  );

  const GlassBackdrop({
    required String label,
    required this.tone,
    required this.base,
    this.pools = const [],
  }) : _label = label;

  final String _label;
  String get label => tr(_label);
  final GlassTone tone;
  final Color base;

  /// Colours pooled at [_poolSpots]; empty for a plain page.
  final List<Color> pools;

  static const fallback = GlassBackdrop.aurora;

  bool get isDark => tone.isDark;

  /// The colours text and controls take on this background.
  Palette get palette => this == ice
      ? AppPalettes.ice
      : isDark
      ? AppPalettes.glassDark
      : AppPalettes.glass;

  static GlassBackdrop? byName(String name) {
    for (final b in values) {
      if (b.name == name) return b;
    }
    return null;
  }

  /// The wallpaper's colour of light around [point] (screen coordinates):
  /// its pools blended by nearness, pushed a little more saturated so a
  /// glow reads as coloured light. Plain pages give a soft cool white.
  Color ambientAt(Offset point, Size screen) {
    if (pools.isEmpty) {
      return isDark ? const Color(0xFFFFFFFF) : const Color(0xFF8FA8FF);
    }
    final rect = Offset.zero & screen;
    final side = screen.longestSide;
    var r = 0.0, g = 0.0, b = 0.0, w = 0.0;
    for (var i = 0; i < pools.length && i < _poolSpots.length; i++) {
      final (align, radius) = _poolSpots[i];
      final d = (point - align.withinRect(rect)).distance / (side * radius);
      var weight = (1 - d).clamp(0.0, 1.0);
      weight *= weight;
      final c = pools[i];
      r += c.r * weight;
      g += c.g * weight;
      b += c.b * weight;
      w += weight;
    }
    if (w < 0.0001) return pools.first;
    final hsl = HSLColor.fromColor(
      Color.from(alpha: 1, red: r / w, green: g / w, blue: b / w),
    );
    return hsl
        .withSaturation((hsl.saturation * 1.25).clamp(0.0, 1.0))
        .withLightness(
          isDark
              ? (hsl.lightness * 1.25).clamp(0.2, 0.65)
              : hsl.lightness.clamp(0.5, 0.78),
        )
        .toColor();
  }

  /// Paints this wallpaper for a screen of [screen] size into [canvas],
  /// whose origin is the screen's top-left.
  void paint(Canvas canvas, Size screen) {
    final rect = Offset.zero & screen;
    canvas.drawRect(rect, Paint()..color = base);
    final side = screen.longestSide;
    for (var i = 0; i < pools.length && i < _poolSpots.length; i++) {
      final (align, r) = _poolSpots[i];
      final color = pools[i];
      final centre = align.withinRect(rect);
      final radius = side * r;
      canvas.drawCircle(
        centre,
        radius,
        Paint()
          ..shader = ui.Gradient.radial(
            centre,
            radius,
            [color, color.withValues(alpha: 0.55), color.withValues(alpha: 0)],
            const [0, 0.5, 1],
          ),
      );
    }
    if (pools.isEmpty) return;
    if (this == GlassBackdrop.ice) paintFrozenLake(canvas, screen);
    // Dark wallpapers sit a step back, so text and amounts printed straight
    // on them (section headers, day totals) stay readable over the colour.
    if (isDark) canvas.drawRect(rect, Paint()..color = const Color(0x40000000));
    // A veil at the top keeps the status bar and large titles crisp.
    final veil = isDark ? const Color(0x59000000) : const Color(0x8CFFFFFF);
    canvas.drawRect(
      rect,
      Paint()
        ..shader = ui.Gradient.linear(rect.topCenter, rect.center, [
          veil,
          veil.withValues(alpha: 0),
        ]),
    );
  }
}

/// Surface facts a widget can't read off [ColorScheme]: whether cards are
/// glass, what the page behind them is, and which [GlassTone] to tint with.
@immutable
class AppSurface extends ThemeExtension<AppSurface> {
  const AppSurface({
    required this.style,
    this.backdrop,
    this.feel = GlassFeel.standard,
  });

  static const solid = AppSurface(style: SurfaceStyle.solid);

  final SurfaceStyle style;

  /// The Glass wallpaper, painted behind every page. `null` outside Glass,
  /// where the page is the plain `scaffoldBackgroundColor`.
  final GlassBackdrop? backdrop;

  /// The glass's material and glassiness (Settings → Theme → Glass).
  final GlassFeel feel;

  bool get isGlass => style == SurfaceStyle.glass;

  /// Ice rather than Glass: the frozen-lake page an imported theme can sit
  /// on (`"base": "ice"`, Christmas 2026). Glass is never ice.
  bool get isIce => backdrop == GlassBackdrop.ice;

  /// Glassmorphism rather than Liquid Glass: no lens, an even edge.
  bool get isMorphism => feel.material == GlassMaterial.glassmorphism;

  GlassTone get tone => (backdrop ?? GlassBackdrop.fallback).tone.tuned(feel);

  static AppSurface of(BuildContext context) =>
      Theme.of(context).extension<AppSurface>() ?? solid;

  @override
  AppSurface copyWith({
    SurfaceStyle? style,
    GlassBackdrop? backdrop,
    GlassFeel? feel,
  }) => AppSurface(
    style: style ?? this.style,
    backdrop: backdrop ?? this.backdrop,
    feel: feel ?? this.feel,
  );

  /// Glassiness glides between two values of the same material (the theme
  /// animates as the slider moves); anything else switches halfway.
  @override
  AppSurface lerp(AppSurface? other, double t) {
    if (other == null) return this;
    if (other.style == style &&
        other.backdrop == backdrop &&
        other.feel.material == feel.material &&
        other.feel != feel) {
      return copyWith(
        feel: GlassFeel(
          feel.material,
          ui.lerpDouble(feel.intensity, other.feel.intensity, t)!,
        ),
      );
    }
    return t < 0.5 ? this : other;
  }
}

/// Loads and holds the lens shader. [program] stays `null` where the
/// renderer can't run shader filters (Skia, tests), and every glass surface
/// then falls back to blur alone.
class LiquidGlassShader {
  const LiquidGlassShader._();

  static ui.FragmentProgram? _program;
  static ui.FragmentProgram? get program => _program;

  /// Call once before `runApp`. Never throws: a failure only costs the lens.
  static Future<void> load() async {
    if (_program != null || !ui.ImageFilter.isShaderFilterSupported) return;
    try {
      _program = await ui.FragmentProgram.fromAsset(
        'shaders/liquid_glass.frag',
      );
    } catch (e) {
      debugPrint('Liquid Glass lens unavailable: $e');
    }
  }

  @visibleForTesting
  static void debugReset() => _program = null;
}

/// Paints the Glass wallpaper behind [child], in *screen* coordinates — so a
/// page nested inside the shell (below its top bar) shows exactly the slice
/// of wallpaper the shell shows around it, with no seam where they meet.
class GlassWallpaper extends SingleChildRenderObjectWidget {
  const GlassWallpaper({required this.backdrop, super.child, super.key});

  final GlassBackdrop backdrop;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      RenderGlassWallpaper(MediaQuery.sizeOf(context), backdrop);

  @override
  void updateRenderObject(
    BuildContext context,
    RenderGlassWallpaper renderObject,
  ) {
    renderObject
      ..screen = MediaQuery.sizeOf(context)
      ..backdrop = backdrop;
  }
}

class RenderGlassWallpaper extends RenderProxyBox {
  RenderGlassWallpaper(this._screen, this._backdrop);

  Size _screen;
  set screen(Size value) {
    if (value == _screen) return;
    _screen = value;
    markNeedsPaint();
  }

  GlassBackdrop _backdrop;
  set backdrop(GlassBackdrop value) {
    if (value == _backdrop) return;
    _backdrop = value;
    markNeedsPaint();
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    final canvas = context.canvas;
    final origin = localToGlobal(Offset.zero);
    final rect = offset & size;
    if (_backdrop.pools.isEmpty) {
      // A plain page: one flat fill, nothing worth caching.
      canvas.drawRect(rect, Paint()..color = _backdrop.base);
    } else {
      final image = _WallpaperCache.imageFor(_backdrop, _screen);
      // The slice of the screen-sized wallpaper this box covers.
      final src = Rect.fromLTWH(
        origin.dx * image.width / _screen.width,
        origin.dy * image.height / _screen.height,
        size.width * image.width / _screen.width,
        size.height * image.height / _screen.height,
      );
      canvas.drawImageRect(
        image,
        src,
        rect,
        Paint()..filterQuality = FilterQuality.low,
      );
    }
    super.paint(context, offset);
  }
}

/// The wallpaper, rasterised once per background and screen size. Painting
/// its gradient pools live cost several full-screen fills on every frame —
/// twice over, since the shell and the page each paint their slice. Soft
/// gradients scale up invisibly, so the image is kept at logical (not
/// physical) resolution: a fraction of the memory, the same look.
class _WallpaperCache {
  static GlassBackdrop? _backdrop;
  static Size? _screen;
  static ui.Image? _image;

  static ui.Image imageFor(GlassBackdrop backdrop, Size screen) {
    final cached = _image;
    if (cached != null && _backdrop == backdrop && _screen == screen) {
      return cached;
    }
    final recorder = ui.PictureRecorder();
    backdrop.paint(Canvas(recorder), screen);
    final picture = recorder.endRecording();
    final image = picture.toImageSync(
      screen.width.ceil().clamp(1, 4096),
      screen.height.ceil().clamp(1, 4096),
    );
    picture.dispose();
    cached?.dispose();
    _backdrop = backdrop;
    _screen = screen;
    return _image = image;
  }
}

/// A content pane — a card. A thin, see-through frost over the wallpaper in
/// iOS's continuous-corner squircle, a light-catching rim, and *ambient
/// light*: a soft glow around it, tinted by the wallpaper colour where the
/// card sits, as if the backdrop's light spilled around the glass.
///
/// No backdrop blur: what's behind a card is only the wallpaper, already a
/// soft wash of colour, so a blur pass would cost a frame's GPU time for no
/// visible difference. The blur stays on what content slides beneath — the
/// tab bar, headers, sheets.
class GlassPane extends StatelessWidget {
  const GlassPane({
    required this.child,
    required this.borderRadius,
    this.tint,
    this.frost,
    this.shadow = true,
    super.key,
  });

  final Widget child;
  final BorderRadius borderRadius;

  /// A colour to wash the pane with (a card given an explicit `color`).
  final Color? tint;

  /// Overrides the default two-tone frost with one flat frost colour.
  final Color? frost;

  /// The ambient glow and contact shadow outside the pane.
  final bool shadow;

  @override
  Widget build(BuildContext context) {
    final surface = AppSurface.of(context);
    final tone = surface.tone;

    // Marks in the ice go over its colour and under what it holds.
    final held = surface.isIce
        ? IceSlab(frost: surface.feel.intensity, child: child)
        : child;
    Widget pane = DecoratedBox(
      decoration: BoxDecoration(
        color: frost,
        gradient: frost != null
            ? null
            : LinearGradient(
                // Lit from above, like the rim: the slab is brightest where
                // the light enters it.
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [tone.frostHigh, tone.frostLow],
              ),
      ),
      child: tint == null
          ? held
          : DecoratedBox(
              decoration: BoxDecoration(
                color: tint!.withValues(alpha: (tint!.a * 0.35).clamp(0, 0.3)),
              ),
              child: held,
            ),
    );
    pane = CustomPaint(
      foregroundPainter: GlassRimPainter(
        borderRadius,
        strength: 0.85 * tone.rimStrength,
        continuous: true,
        topLit: !surface.isMorphism,
        uniform: surface.isMorphism,
        ice: surface.isIce,
      ),
      child: pane,
    );
    pane = ClipRSuperellipse(borderRadius: borderRadius, child: pane);
    if (!shadow || tone.ambient <= 0) return pane;
    return _AmbientLight(
      backdrop: surface.backdrop ?? GlassBackdrop.fallback,
      radius: borderRadius,
      screen: MediaQuery.sizeOf(context),
      child: pane,
    );
  }
}

/// Paints a pane's ambient glow and contact shadow — outside it only, so
/// neither greys the see-through frost — with the glow's colour sampled
/// from the wallpaper at the pane's place on screen.
class _AmbientLight extends SingleChildRenderObjectWidget {
  const _AmbientLight({
    required this.backdrop,
    required this.radius,
    required this.screen,
    super.child,
  });

  final GlassBackdrop backdrop;
  final BorderRadius radius;
  final Size screen;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderAmbientLight(backdrop, radius, screen);

  @override
  void updateRenderObject(BuildContext context, _RenderAmbientLight r) => r
    ..backdrop = backdrop
    ..radius = radius
    ..screen = screen;
}

class _RenderAmbientLight extends RenderProxyBox {
  _RenderAmbientLight(this._backdrop, this._radius, this._screen);

  GlassBackdrop _backdrop;
  set backdrop(GlassBackdrop v) {
    if (v == _backdrop) return;
    _backdrop = v;
    markNeedsPaint();
  }

  BorderRadius _radius;
  set radius(BorderRadius v) {
    if (v == _radius) return;
    _radius = v;
    markNeedsPaint();
  }

  Size _screen;
  set screen(Size v) {
    if (v == _screen) return;
    _screen = v;
    markNeedsPaint();
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    final rect = offset & size;
    if (!rect.isEmpty) {
      // Plain rounded rects, not the pane's squircle, and no clip: a blurred
      // rrect is drawn analytically (nearly free) where a blurred squircle
      // or a clip path costs a full blur or stencil pass per card per frame
      // — and inside a soft glow the two shapes look the same. A *normal*
      // blur, not an outer-only one: outer renders wrongly on Skia (a hard
      // block in the middle), and seen through the frost a normal glow just
      // reads as the pane lit by its surroundings. No dark contact shadow:
      // under see-through glass it would grey the pane.
      final shape = _radius.toRRect(rect);
      final tone = _backdrop.tone;
      final glow = _backdrop.ambientAt(
        localToGlobal(size.center(Offset.zero)),
        _screen,
      );
      final side = size.shortestSide;
      final spread = tone.ambientBlur;
      context.canvas.drawRRect(
        shape.inflate((side * 0.03).clamp(1.0, spread / 4.5)),
        Paint()
          ..color = glow.withValues(alpha: tone.ambient * 0.7)
          ..maskFilter = MaskFilter.blur(
            BlurStyle.normal,
            (side * 0.14).clamp(math.min(7.0, spread), spread),
          ),
      );
    }
    super.paint(context, offset);
  }
}

/// An icon on a glossy tile — iOS Settings' coloured squircle with a white
/// glyph, given a light-catching top and a soft glow of its own colour.
/// Glass's "premium" icon treatment for list rows and transaction rows.
class GlassIconTile extends StatelessWidget {
  const GlassIconTile({
    required this.color,
    required this.child,
    this.extent = 30,
    super.key,
  });

  final Color color;
  final Widget child;
  final double extent;

  /// The colours tiles cycle through when a row gives no colour of its own —
  /// iOS's system palette, minus yellow (white on yellow can't be read).
  static const palette = [
    Color(0xFF0A84FF),
    Color(0xFF30B0C7),
    Color(0xFF34C759),
    Color(0xFFFF9500),
    Color(0xFFFF3B30),
    Color(0xFFAF52DE),
    Color(0xFF5856D6),
    Color(0xFFFF2D55),
    Color(0xFF8E8E93),
  ];

  /// A stable colour for an icon that came without one. The code point is
  /// scrambled first: neighbouring glyphs in a font sit at neighbouring code
  /// points, and a bare modulo gave whole lists the same colour.
  static Color forIcon(IconData? icon) {
    var h = (icon?.codePoint ?? 0) * 0x9E3779B1;
    h ^= h >> 15;
    return palette[(h & 0x7FFFFFFF) % palette.length];
  }

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(extent * 0.28);
    final hsl = HSLColor.fromColor(color);
    // Today's iOS tile: a flat colour with the faintest fall of light — no
    // gloss sheen, no coloured glow under it (both read as a decade old).
    final top = hsl
        .withLightness((hsl.lightness + 0.06).clamp(0.0, 0.9))
        .toColor();
    final bottom = hsl
        .withLightness((hsl.lightness - 0.05).clamp(0.05, 1.0))
        .toColor();
    return SizedBox.square(
      dimension: extent,
      child: ClipRSuperellipse(
        borderRadius: radius,
        child: CustomPaint(
          foregroundPainter: GlassRimPainter(
            radius,
            strength: 0.22,
            continuous: true,
            topLit: true,
            ice: AppSurface.of(context).isIce,
          ),
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [top, bottom],
              ),
            ),
            child: Center(
              child: IconTheme.merge(
                data: IconThemeData(color: Colors.white, size: extent * 0.56),
                child: DefaultTextStyle.merge(
                  style: TextStyle(fontSize: extent * 0.52),
                  child: child,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Liquid Glass — the control material. Clear, lensed glass for anything
/// that floats above content.
///
/// [borderRadius] defaults to a capsule (half the shorter side, resolved
/// from the laid-out size). [tint] colours the glass the way iOS tints a
/// prominent button; [pressed] lifts the highlight while a finger is down
/// (see [GlassButton]).
class LiquidGlass extends StatelessWidget {
  const LiquidGlass({
    required this.child,
    this.borderRadius,
    this.tint,
    this.frost,
    this.blur = GlassStyle.controlBlur,
    this.refraction = 18,
    this.band = 22,
    this.light = 1,
    this.shadow = true,
    this.pressed = false,
    this.backdrop = true,
    this.grouped = false,
    super.key,
  });

  final Widget child;
  final BorderRadius? borderRadius;
  final Color? tint;

  /// How strongly the glass takes the light of what's behind it — the rim
  /// glowing with the colour of the content passing under it, a faint wash
  /// of what's beneath, a specular sheen (see `shaders/liquid_glass.frag`).
  /// Needs the lens shader; 0 turns it off.
  final double light;

  /// Shares one backdrop read with the other grouped panes under the same
  /// [BackdropGroup] — a row of glass chips blurring the same list pays for
  /// one read, not one each.
  final bool grouped;

  /// Whether to read (blur, bend) what's behind. Off for glass that only
  /// ever sits on the still wallpaper — top-bar buttons, the tinted ➕, the
  /// tab droplet — where a backdrop pass shows nothing new but costs GPU
  /// time on every frame.
  final bool backdrop;

  /// Defaults to the [GlassTone]'s near-clear control frost.
  final Color? frost;
  final double blur;

  /// Lens strength (logical pixels the rim pulls the backdrop inward) and
  /// the width of the curved rim band.
  final double refraction;
  final double band;

  final bool shadow;
  final bool pressed;

  @override
  Widget build(BuildContext context) {
    final surface = AppSurface.of(context);
    final tone = surface.tone;
    final feel = surface.feel;
    final morphism = surface.isMorphism;
    final base = frost ?? tone.controlFrost;
    final fill = tint == null
        ? base
        : Color.alphaBlend(tint!.withValues(alpha: 0.82), base);
    Widget body = AnimatedContainer(
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOutCubic,
      decoration: BoxDecoration(
        gradient: morphism
            // Glassmorphism: one soft diagonal sheen across the frost.
            ? LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  Colors.white.withValues(alpha: pressed ? 0.26 : 0.14),
                  Colors.white.withValues(alpha: 0.02),
                ],
              )
            : LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                // Thickness: light pools at the top of the slab, a shade at
                // its foot. Brighter while pressed — the glass "lights up"
                // under touch.
                colors: [
                  Colors.white.withValues(
                    alpha: (pressed ? 0.42 : 0.2) * tone.rimStrength,
                  ),
                  Colors.white.withValues(alpha: 0),
                  Colors.black.withValues(alpha: tint == null ? 0.03 : 0.07),
                ],
                stops: const [0, 0.45, 1],
              ),
      ),
      child: child,
    );
    body = DecoratedBox(
      decoration: BoxDecoration(color: fill),
      child: body,
    );
    final continuous = borderRadius != null;
    Widget glass = CustomPaint(
      foregroundPainter: GlassRimPainter(
        borderRadius,
        strength: (tint == null ? 1 : 0.7) * tone.rimStrength,
        continuous: continuous,
        uniform: morphism,
        ice: surface.isIce,
      ),
      child: body,
    );
    final blur = this.blur * feel.blurScale;
    final refraction = this.refraction * feel.refractionScale;
    final light = this.light * feel.lightScale;
    final lens = !backdrop || (blur <= 0 && refraction <= 0 && light <= 0)
        ? glass
        : _LensFilter(
            radius: borderRadius?.topLeft.x,
            blur: blur,
            refraction: refraction,
            band: band,
            light: light,
            dark: tone.isDark,
            dpr: MediaQuery.devicePixelRatioOf(context),
            screen: MediaQuery.sizeOf(context),
            backdropKey: grouped
                ? BackdropGroup.of(context)?.backdropKey
                : null,
            child: glass,
          );
    glass = continuous
        ? ClipRSuperellipse(borderRadius: borderRadius!, child: lens)
        : ClipRRect(clipper: _GlassClipper(borderRadius), child: lens);
    if (!shadow) return glass;
    return CustomPaint(
      painter: GlassShadowPainter(borderRadius, opacity: tone.shadowOpacity),
      child: glass,
    );
  }
}

/// [radius], or a capsule of whatever size the pane turned out to be.
BorderRadius _resolve(BorderRadius? radius, Size size) =>
    radius ?? BorderRadius.circular(size.shortestSide / 2);

class _GlassClipper extends CustomClipper<RRect> {
  _GlassClipper(this.radius);

  final BorderRadius? radius;

  @override
  RRect getClip(Size size) =>
      _resolve(radius, size).toRRect(Offset.zero & size);

  @override
  bool shouldReclip(_GlassClipper old) => old.radius != radius;
}

/// The backdrop filter behind a [LiquidGlass]: on Impeller the lens shader
/// (then a light blur), otherwise blur alone.
class _LensFilter extends SingleChildRenderObjectWidget {
  const _LensFilter({
    required this.radius,
    required this.blur,
    required this.refraction,
    required this.band,
    required this.light,
    required this.dark,
    required this.dpr,
    required this.screen,
    this.backdropKey,
    super.child,
  });

  final BackdropKey? backdropKey;
  final double light;
  final bool dark;

  /// `null` = a capsule, resolved from the laid-out size.
  final double? radius;
  final double blur;
  final double refraction;
  final double band;
  final double dpr;
  final Size screen;

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderLensFilter()
    ..radius = radius
    ..blur = blur
    ..refraction = refraction
    ..band = band
    ..light = light
    ..dark = dark
    ..dpr = dpr
    ..screen = screen
    ..backdropKey = backdropKey;

  @override
  void updateRenderObject(BuildContext context, _RenderLensFilter r) => r
    ..radius = radius
    ..blur = blur
    ..refraction = refraction
    ..band = band
    ..light = light
    ..dark = dark
    ..dpr = dpr
    ..screen = screen
    ..backdropKey = backdropKey;
}

class _RenderLensFilter extends RenderProxyBox {
  double? _radius;
  double _blur = 0, _refraction = 0, _band = 0, _dpr = 1;

  set radius(double? v) {
    if (_radius == v) return;
    _radius = v;
    markNeedsPaint();
  }

  set blur(double v) => _set(_blur, v, (x) => _blur = x);
  set refraction(double v) => _set(_refraction, v, (x) => _refraction = x);
  set band(double v) => _set(_band, v, (x) => _band = x);
  set dpr(double v) => _set(_dpr, v, (x) => _dpr = x);

  double _light = 0;
  set light(double v) => _set(_light, v, (x) => _light = x);

  bool _dark = true;
  set dark(bool v) {
    if (_dark == v) return;
    _dark = v;
    markNeedsPaint();
  }

  Size _screen = Size.zero;
  set screen(Size v) {
    if (_screen == v) return;
    _screen = v;
    markNeedsPaint();
  }

  BackdropKey? _backdropKey;
  set backdropKey(BackdropKey? v) {
    if (_backdropKey == v) return;
    _backdropKey = v;
    markNeedsPaint();
  }

  void _set(double old, double v, void Function(double) write) {
    if (old == v) return;
    write(v);
    markNeedsPaint();
  }

  @override
  bool get alwaysNeedsCompositing => child != null;

  final _blurLayer = LayerHandle<BackdropFilterLayer>();
  final _lensLayer = LayerHandle<BackdropFilterLayer>();

  @override
  void dispose() {
    _blurLayer.layer = null;
    _lensLayer.layer = null;
    super.dispose();
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    if (child == null) return;
    // Two passes, not one composed filter: composing lets the engine pad
    // the shader's input by the blur radius, and the lens then can't tell
    // where the pane sits in it. Blur first, then the lens bends the
    // blurred backdrop.
    final program = LiquidGlassShader.program;
    final lens = program != null && (_refraction > 0 || _light > 0);
    if (_blur > 0) {
      _blurLayer.layer ??= BackdropFilterLayer();
      _blurLayer.layer!
        ..filter = ui.ImageFilter.blur(
          sigmaX: _blur,
          sigmaY: _blur,
          tileMode: TileMode.mirror,
        )
        ..backdropKey = _backdropKey;
    } else {
      _blurLayer.layer = null;
    }
    if (!lens) {
      _lensLayer.layer = null;
      if (_blurLayer.layer == null) {
        super.paint(context, offset);
      } else {
        context.pushLayer(_blurLayer.layer!, super.paint, offset);
      }
      return;
    }
    final origin = localToGlobal(Offset.zero) * _dpr;
    final screen = _screen;
    final shader = program.fragmentShader()
      // 0–1: uSize, written by the engine.
      ..setFloat(2, origin.dx)
      ..setFloat(3, origin.dy)
      ..setFloat(4, size.width * _dpr)
      ..setFloat(5, size.height * _dpr)
      ..setFloat(6, (_radius ?? size.shortestSide / 2) * _dpr)
      ..setFloat(7, _refraction * _dpr)
      ..setFloat(8, _band * _dpr)
      ..setFloat(9, 0.18)
      ..setFloat(10, 1.04)
      ..setFloat(11, screen.width * _dpr)
      ..setFloat(12, screen.height * _dpr)
      ..setFloat(13, _light)
      ..setFloat(14, _dark ? 1 : 0);
    _lensLayer.layer ??= BackdropFilterLayer();
    _lensLayer.layer!.filter = ui.ImageFilter.shader(shader);
    void lensPass(PaintingContext context, Offset offset) =>
        context.pushLayer(_lensLayer.layer!, super.paint, offset);
    if (_blurLayer.layer == null) {
      lensPass(context, offset);
    } else {
      context.pushLayer(_blurLayer.layer!, lensPass, offset);
    }
  }
}

/// A glass control you press: the pane dips and springs back, and its
/// highlight brightens under the finger — Liquid Glass's tactile response.
class GlassButton extends StatefulWidget {
  const GlassButton({
    required this.child,
    this.onPressed,
    this.onLongPress,
    this.tint,
    this.size,
    this.borderRadius,
    this.tooltip,
    this.semanticLabel,
    this.backdrop = true,
    super.key,
  });

  /// Read by screen readers; defaults to [tooltip].
  final String? semanticLabel;

  /// See [LiquidGlass.backdrop].
  final bool backdrop;

  final Widget child;
  final VoidCallback? onPressed;
  final VoidCallback? onLongPress;
  final Color? tint;

  /// Fixed square size (a circle). Leave null to size to [child].
  final double? size;
  final BorderRadius? borderRadius;
  final String? tooltip;

  @override
  State<GlassButton> createState() => _GlassButtonState();
}

class _GlassButtonState extends State<GlassButton>
    with TickerProviderStateMixin {
  bool _down = false;

  /// Scale, on a spring: unbounded, since a release runs a little past rest.
  late final _scale = AnimationController.unbounded(vsync: this, value: 1);

  /// How lit the glass is under the finger (Liquid Glass only).
  late final _glow = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 140),
    reverseDuration: const Duration(milliseconds: 420),
  );

  /// Where the finger is, in the button's own coordinates.
  final _touch = ValueNotifier<Offset?>(null);

  bool get _liquid => !AppSurface.of(context).isMorphism;

  void _springTo(double target, AppSpring spring) {
    if (!mounted) return;
    _scale.animateWith(
      spring.simulation(_scale.value, target, _scale.velocity),
    );
  }

  void _setDown(bool v, [Offset? local]) {
    if (local != null) _touch.value = local;
    if (_down == v) return;
    setState(() => _down = v);
    if (MediaQuery.disableAnimationsOf(context)) return;
    if (v) {
      // Liquid Glass swells under the finger, as if the touch pushed light
      // into it; glassmorphism dips like a pane pressed into the page.
      _springTo(_liquid ? 1.07 : 0.95, AppSpring.press);
      _glow.forward();
    } else {
      _springTo(1, _liquid ? AppSpring.bouncy : AppSpring.snappy);
      _glow.reverse();
    }
  }

  @override
  void dispose() {
    _scale.dispose();
    _glow.dispose();
    _touch.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final liquid = _liquid;
    Widget content = widget.size == null
        ? widget.child
        : SizedBox.square(
            dimension: widget.size,
            child: Center(child: widget.child),
          );
    if (liquid) {
      content = Stack(
        alignment: Alignment.center,
        children: [
          content,
          Positioned.fill(
            child: IgnorePointer(
              child: RepaintBoundary(
                child: CustomPaint(
                  painter: AppSurface.of(context).isIce
                      ? IceTouchPainter(_glow, _touch)
                      : _TouchLightPainter(_glow, _touch),
                ),
              ),
            ),
          ),
        ],
      );
    }
    Widget glass = LiquidGlass(
      tint: widget.tint,
      borderRadius: widget.borderRadius,
      pressed: _down,
      backdrop: widget.backdrop,
      child: content,
    );
    glass = ScaleTransition(scale: _scale, child: glass);
    final enabled = widget.onPressed != null || widget.onLongPress != null;
    // The glass answers the finger the instant it lands, not once the tap
    // has won its gesture arena (a press timeout later). Inside a scrolling
    // row it waits for that, as iOS delays touches in a scroll view, so a
    // swipe across the row doesn't flash every button it starts on.
    final instant = enabled && Scrollable.maybeOf(context) == null;
    Widget result = Semantics(
      button: true,
      enabled: enabled,
      label: widget.semanticLabel ?? widget.tooltip,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: enabled && !instant
            ? (d) => _setDown(true, d.localPosition)
            : null,
        onTapUp: enabled ? (_) => _setDown(false) : null,
        onTapCancel: () => _setDown(false),
        onTap: widget.onPressed,
        onLongPress: widget.onLongPress,
        child: glass,
      ),
    );
    if (instant) {
      result = Listener(
        onPointerDown: (e) => _setDown(true, e.localPosition),
        // The light follows the finger across the glass.
        onPointerMove: (e) {
          if (_down) _touch.value = e.localPosition;
        },
        onPointerUp: (_) => _setDown(false),
        onPointerCancel: (_) => _setDown(false),
        child: result,
      );
    }
    if (widget.tooltip != null) {
      result = Tooltip(message: widget.tooltip!, child: result);
    }
    return result;
  }
}

/// The light a finger leaves in Liquid Glass: a soft white bloom centred on
/// the touch, fading in fast and out slowly after the finger lifts.
class _TouchLightPainter extends CustomPainter {
  _TouchLightPainter(this.glow, this.touch)
    : super(repaint: Listenable.merge([glow, touch]));

  final Animation<double> glow;
  final ValueListenable<Offset?> touch;

  @override
  void paint(Canvas canvas, Size size) {
    final g = Curves.easeOut.transform(glow.value);
    if (g <= 0.001 || size.isEmpty) return;
    final rect = Offset.zero & size;
    final centre = touch.value ?? rect.center;
    final radius = size.longestSide * 0.9;
    canvas.drawRect(
      rect,
      Paint()
        ..shader = ui.Gradient.radial(
          centre,
          radius,
          [
            Colors.white.withValues(alpha: 0.32 * g),
            Colors.white.withValues(alpha: 0.08 * g),
            Colors.white.withValues(alpha: 0),
          ],
          const [0, 0.45, 1],
        ),
    );
  }

  @override
  bool shouldRepaint(_TouchLightPainter old) =>
      old.glow != glow || old.touch != touch;
}

/// The glyph inside a Glass back/close button: a small glass disc. Used by
/// the Glass theme's `actionIconTheme`, so every AppBar's automatic
/// back button wears it with no per-screen change.
class GlassNavGlyph extends StatelessWidget {
  const GlassNavGlyph(this.icon, {super.key});

  final IconData icon;

  @override
  Widget build(BuildContext context) {
    return SizedBox.square(
      dimension: 40,
      child: LiquidGlass(
        backdrop: false,
        child: Center(
          child: Icon(
            icon,
            size: 20,
            color: Theme.of(context).colorScheme.onSurface,
          ),
        ),
      ),
    );
  }
}

/// The rim of a glass pane: bright where light would catch it (top-left),
/// all but gone along the sides, catching again at the bottom-right — light
/// on two corners, not an outline drawn all the way round.
///
/// [topLit] is the content-pane rim: light enters along the top edge and
/// fades within the first few points, with only a faint hairline below — a
/// lit slab rather than a framed box.
class GlassRimPainter extends CustomPainter {
  GlassRimPainter(
    this.radius, {
    this.strength = 1,
    this.continuous = false,
    this.topLit = false,
    this.uniform = false,
    this.ice = false,
  });

  /// `null` = a capsule.
  final BorderRadius? radius;
  final double strength;

  /// iOS continuous (squircle) corners rather than circular ones.
  final bool continuous;
  final bool topLit;

  /// Glassmorphism's edge: a crisp line all the way round, a little
  /// brighter top-left — rather than light caught on two corners.
  final bool uniform;

  /// Ice's rim: cold light, and a second line inside a tall slab for how
  /// thick it is. Glass catches plain white.
  final bool ice;

  @override
  void paint(Canvas canvas, Size size) {
    final light = ice ? iceLight : Colors.white;
    final rect = Offset.zero & size;
    final inner = rect.deflate(0.5);
    final Shader shader;
    if (uniform) {
      shader = ui.Gradient.linear(
        rect.topLeft,
        rect.bottomRight,
        [
          light.withValues(alpha: 0.55 * strength),
          light.withValues(alpha: 0.16 * strength),
          light.withValues(alpha: 0.3 * strength),
        ],
        const [0, 0.55, 1],
      );
    } else if (topLit) {
      // The light band is a fixed depth, not a fraction of the pane, so a
      // tall card and a short row catch the same sliver of light.
      final lit = (28 / math.max(size.height, 1)).clamp(0.0, 0.5);
      shader = ui.Gradient.linear(
        rect.topCenter,
        rect.bottomCenter,
        [
          light.withValues(alpha: 0.85 * strength),
          light.withValues(alpha: 0.16 * strength),
          light.withValues(alpha: 0.08 * strength),
          light.withValues(alpha: 0.14 * strength),
        ],
        [0, lit, 1 - lit * 0.5, 1],
      );
    } else {
      // Swept round the centre, so the light sits on the *corners* whatever
      // the shape: a capsule's rounded ends catch it, its long sides barely
      // do. A straight corner-to-corner gradient lit half of every wide pill
      // and read as an outline. Angles run clockwise from 3 o'clock.
      shader = ui.Gradient.sweep(
        rect.center,
        [
          for (final a in const [
            0.22, // right
            0.6, // bottom-right
            0.05, // bottom
            0.05, // bottom-left
            0.3, // left
            0.95, // top-left — where the light comes from
            0.28, // top
            0.08, // top-right
            0.22, // right again
          ])
            light.withValues(alpha: a * strength),
        ],
        const [0, 0.125, 0.25, 0.375, 0.5, 0.625, 0.75, 0.875, 1],
      );
    }
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1
      ..shader = shader;
    final r = _resolve(radius, size);
    if (ice && topLit && size.height >= 40) {
      // The cut edge of the slab: a second, fainter line just inside shows
      // how thick the ice is.
      canvas.drawRSuperellipse(
        (r - BorderRadius.circular(3)).toRSuperellipse(rect.deflate(3.5)),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 0.8
          ..shader = ui.Gradient.linear(
            rect.topLeft,
            rect.bottomRight,
            [
              light.withValues(alpha: 0.34 * strength),
              light.withValues(alpha: 0.03 * strength),
              light.withValues(alpha: 0.16 * strength),
            ],
            const [0, 0.5, 1],
          ),
      );
    }
    if (continuous) {
      canvas.drawRSuperellipse(r.toRSuperellipse(inner), paint);
    } else {
      canvas.drawRRect(r.toRRect(inner), paint);
    }
  }

  @override
  bool shouldRepaint(GlassRimPainter old) =>
      old.radius != radius ||
      old.strength != strength ||
      old.continuous != continuous ||
      old.topLit != topLit ||
      old.uniform != uniform ||
      old.ice != ice;
}

/// A soft drop shadow drawn only *outside* the pane — under translucent
/// glass a shadow would otherwise show through and grey the frost.
class GlassShadowPainter extends CustomPainter {
  GlassShadowPainter(this.radius, {this.opacity = 0.1});

  /// `null` = a capsule.
  final BorderRadius? radius;
  final double opacity;

  @override
  void paint(Canvas canvas, Size size) {
    final rrect = _resolve(radius, size).toRRect(Offset.zero & size);
    // Scaled to the pane: a 40-pt button casts a tight shadow that stays
    // inside a toolbar's clip; a sheet or card casts a broad, soft one.
    final side = size.shortestSide;
    final spread = (side * 0.1).clamp(3.0, 14.0);
    final lift = (side * 0.06).clamp(1.5, 6.0);
    final outside = Path.combine(
      PathOperation.difference,
      Path()..addRect((Offset.zero & size).inflate(48)),
      Path()..addRRect(rrect),
    );
    canvas
      ..save()
      ..clipPath(outside)
      ..drawRRect(
        rrect.shift(Offset(0, lift)),
        Paint()
          ..color = Color.fromRGBO(30, 34, 60, opacity)
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, spread),
      )
      ..restore();
  }

  @override
  bool shouldRepaint(GlassShadowPainter old) =>
      old.radius != radius || old.opacity != opacity;
}

/// Where a revealed page grows from, and what it starts as: a disc of
/// [color] with [icon] on it — the ➕ the user held, about to become the
/// page they picked.
@immutable
class GlassRevealSpec {
  const GlassRevealSpec(this.centre, {this.radius = 28, this.color, this.icon});

  /// Global centre of the disc.
  final Offset centre;
  final double radius;

  /// The disc's colour; the page shows through it as it grows. `null` = a
  /// plain circular reveal.
  final Color? color;
  final IconData? icon;
}

/// Opens the next pushed page as a circle growing out of a disc on screen —
/// the ➕ the quick action was picked from — instead of the usual slide; the
/// page shrinks back into that disc when popped. Set it with [from] just
/// before the push; Glass's page transitions pick it up.
class GlassReveal {
  const GlassReveal._();

  static GlassRevealSpec? _pending;
  static final _specs = Expando<GlassRevealSpec>('GlassReveal');

  /// [GlassRevealSpring]'s time to rest; the fold back into the ➕ is a
  /// touch quicker.
  static const duration = Duration(milliseconds: 520);
  static const reverseDuration = Duration(milliseconds: 360);

  /// Whether the next pushed page will grow out of a disc.
  static bool get pending => _pending != null;
  static final _animations = Expando<bool>('GlassRevealAnimation');

  static void from(
    Offset globalCentre, {
    double radius = 28,
    Color? color,
    IconData? icon,
  }) {
    final spec = _pending = GlassRevealSpec(
      globalCentre,
      radius: radius,
      color: color,
      icon: icon,
    );
    // Unclaimed for a few frames — the push it was meant for never built a
    // route — it's dropped, so it can't hijack some later push. Counted in
    // frames rather than wall time, which a slow first build can outrun.
    var frames = 0;
    void expire(Duration _) {
      if (!identical(_pending, spec)) return;
      if (++frames >= 6) {
        _pending = null;
        return;
      }
      SchedulerBinding.instance
        ..addPostFrameCallback(expire)
        ..scheduleFrame();
    }

    SchedulerBinding.instance
      ..addPostFrameCallback(expire)
      ..scheduleFrame();
  }

  /// The reveal for [route], claiming the pending one for the route now
  /// being pushed (the one whose animation hasn't completed yet).
  static GlassRevealSpec? specFor(
    Route<dynamic> route,
    Animation<double> animation,
  ) {
    final known = _specs[route];
    if (known != null) return known;
    final pending = _pending;
    if (pending == null || animation.value >= 1) return null;
    _pending = null;
    _specs[route] = pending;
    _animations[_innermost(animation)] = true;
    return pending;
  }

  /// Whether [secondaryAnimation] — what a page receives while another
  /// opens over it — belongs to a revealed page. That page grows over this
  /// one in place, so this one shouldn't slide aside as it would for a push.
  ///
  /// A reveal still pending counts too: the page underneath can rebuild in
  /// the same frame as, but before, the revealed page claims its spec.
  static bool isRevealing(Animation<double> secondaryAnimation) =>
      (_animations[_innermost(secondaryAnimation)] ?? false) ||
      _pending != null;

  static Animation<double> _innermost(Animation<double> a) {
    var current = a;
    for (var i = 0; i < 8 && current is ProxyAnimation; i++) {
      final parent = current.parent;
      if (parent == null) break;
      current = parent;
    }
    return current;
  }
}

/// The reveal itself: [child] clipped to a circle around the spec's centre
/// that grows from the disc's size to cover the screen, with a slight settle
/// in scale. While it's small it *is* the disc — its colour and glyph over
/// the page, clearing as it grows — so the ➕ looks to swell into the page,
/// and to shrink back into a ➕ as the page closes. The clip switches off
/// once the page is fully open, so a settled page costs nothing extra.
class GlassRevealTransition extends AnimatedWidget {
  const GlassRevealTransition({
    required Animation<double> animation,
    required this.spec,
    required this.child,
    super.key,
  }) : super(listenable: animation);

  final GlassRevealSpec spec;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final animation = listenable as Animation<double>;
    final value = animation.value;
    final forward = animation.status != AnimationStatus.reverse;
    // Opening swells out of the disc on a soft spring — the page runs a
    // hair past full size and settles; closing draws in evenly and lands
    // softly on the ➕.
    final v = value.clamp(0.0, 1.0);
    final springT = const GlassRevealSpring().transform(v);
    final t = forward
        ? springT.clamp(0.0, 1.0)
        : Curves.easeInOutCubic.transform(v);
    final settle = forward ? springT : t;
    final size = MediaQuery.sizeOf(context);
    final origin = spec.centre;
    final farthest = [
      Offset.zero,
      Offset(size.width, 0),
      Offset(0, size.height),
      Offset(size.width, size.height),
    ].map((c) => (c - origin).distance).reduce(math.max);
    final radius = spec.radius + (farthest - spec.radius) * t;
    // By size, not time: the disc's colour holds while the circle is still
    // about ➕-sized and clears as it grows past that — early on the way
    // out, only at the very end on the way back.
    final grown = (radius - spec.radius) / (spec.radius * 5);
    final cover = spec.color == null
        ? 0.0
        : 1 - Curves.easeOut.transform(grown.clamp(0.0, 1.0));
    final glyph = 1 - Curves.easeOut.transform((grown * 2.2).clamp(0.0, 1.0));
    final page = Transform.scale(
      scale: 0.9 + 0.1 * settle,
      origin: origin - size.center(Offset.zero),
      child: child,
    );
    // One shape for every frame — the page first in the same Stack — so the
    // page isn't rebuilt from scratch when the disc's colour clears.
    return ClipPath(
      clipper: _CircleClipper(origin, radius),
      clipBehavior: value >= 1 ? Clip.none : Clip.antiAlias,
      child: Stack(
        fit: StackFit.passthrough,
        children: [
          page,
          if (cover > 0)
            Positioned.fill(
              child: IgnorePointer(
                child: ColoredBox(color: spec.color!.withValues(alpha: cover)),
              ),
            ),
          if (spec.icon != null && glyph > 0 && cover > 0)
            Positioned(
              left: origin.dx - 40,
              top: origin.dy - 40,
              width: 80,
              height: 80,
              child: IgnorePointer(
                child: Opacity(
                  opacity: glyph,
                  child: Transform.scale(
                    scale: 1 + 0.8 * (1 - glyph),
                    child: Icon(spec.icon, color: Colors.white, size: 28),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// The spring a page grows out of the ➕ on: it starts at once (a little
/// push, like the tap's), runs about 2% past and is at rest by 0.5 s.
class GlassRevealSpring extends Curve {
  const GlassRevealSpring();

  static final _spring = SpringSimulation(
    SpringDescription.withDampingRatio(mass: 1, stiffness: 240, ratio: 0.7),
    0,
    1,
    2.4,
  );

  static const double seconds = 0.52;

  @override
  double transformInternal(double t) => _spring.x(t * seconds);

  // Exactly 1 at the end, whatever the spring's tail.
  @override
  double transform(double t) => t >= 1 ? 1 : transformInternal(t);
}

class _CircleClipper extends CustomClipper<Path> {
  _CircleClipper(this.centre, this.radius);

  final Offset centre;
  final double radius;

  @override
  Path getClip(Size size) =>
      Path()..addOval(Rect.fromCircle(center: centre, radius: radius));

  @override
  bool shouldReclip(_CircleClipper old) =>
      old.centre != centre || old.radius != radius;
}
