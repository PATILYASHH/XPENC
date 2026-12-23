import 'package:flutter/material.dart';

import '../icon_packs/icon_pack.dart';

/// `#RRGGBB` as an opaque colour, or null.
Color? themeColor(Object? raw) => raw is String && _hex.hasMatch(raw)
    ? Color(0xFF000000 | int.parse(raw.substring(1), radix: 16))
    : null;
final _hex = RegExp(r'^#[0-9A-Fa-f]{6}$');

String themeHex(Color c) =>
    '#${(c.toARGB32() & 0xFFFFFF).toRadixString(16).padLeft(6, '0').toUpperCase()}';

/// The number at [key] when it is within [min]–[max]; [or] when it is
/// missing; null when it is wrong.
double? themeNumber(Map raw, String key, double min, double max, [double? or]) {
  final v = raw[key];
  if (v == null) return or;
  return v is num && v >= min && v <= max ? v.toDouble() : null;
}

/// A shape with a colour for each palette — what every effect draws with.
@immutable
class ThemeShapePaint {
  const ThemeShapePaint(this.path, this.light, this.dark);

  /// SVG path data on a 24×24 grid.
  final String path;
  final Color light;
  final Color dark;

  Color on(Brightness b) => b == Brightness.dark ? dark : light;

  static ThemeShapePaint? read(Map raw) {
    final path = raw['path'];
    final light = themeColor(raw['color']);
    final dark = raw['darkColor'] == null
        ? light
        : themeColor(raw['darkColor']);
    if (path is! String ||
        !IconPack.isPath(path) ||
        light == null ||
        dark == null) {
      return null;
    }
    return ThemeShapePaint(path, light, dark);
  }

  Map<String, Object?> toJson() => {
    'path': path,
    'color': themeHex(light),
    if (dark != light) 'darkColor': themeHex(dark),
  };
}

/// One kind of shape falling over the whole app: snow, petals, leaves. A
/// negative [speed] rises instead (sparks, balloons).
@immutable
class ThemeFall {
  const ThemeFall({
    required this.shape,
    required this.count,
    required this.minSize,
    required this.maxSize,
    required this.speed,
    required this.sway,
    required this.spin,
    required this.opacity,
  });

  final ThemeShapePaint shape;

  /// How many on a phone's screen; a bigger one gets more.
  final int count;
  final double minSize;
  final double maxSize;

  /// Logical pixels a second, for the largest; smaller ones look further
  /// off and fall slower.
  final double speed;

  /// How far each drifts from side to side, in logical pixels.
  final double sway;

  /// Degrees a second, at most.
  final double spin;
  final double opacity;

  static ThemeFall? read(Object? raw) {
    if (raw is! Map) return null;
    final shape = ThemeShapePaint.read(raw);
    // Few, small and see-through enough that the page can still be read.
    final count = themeNumber(raw, 'count', 1, 80);
    final minSize = themeNumber(raw, 'minSize', 1, 40);
    final maxSize = themeNumber(raw, 'maxSize', 1, 40);
    final speed = themeNumber(raw, 'speed', -200, 200);
    final sway = themeNumber(raw, 'sway', 0, 80, 0);
    final spin = themeNumber(raw, 'spin', 0, 360, 0);
    final opacity = themeNumber(raw, 'opacity', 0.05, 0.9);
    if (shape == null ||
        count == null ||
        minSize == null ||
        maxSize == null ||
        maxSize < minSize ||
        speed == null ||
        sway == null ||
        spin == null ||
        opacity == null) {
      return null;
    }
    return ThemeFall(
      shape: shape,
      count: count.round(),
      minSize: minSize,
      maxSize: maxSize,
      speed: speed,
      sway: sway,
      spin: spin,
      opacity: opacity,
    );
  }

  Map<String, Object?> toJson() => {
    ...shape.toJson(),
    'count': count,
    'minSize': minSize,
    'maxSize': maxSize,
    'speed': speed,
    'sway': sway,
    'spin': spin,
    'opacity': opacity,
  };
}

/// Something that crosses the sky now and then, left to right: a sleigh, a
/// kite, a flock of birds.
@immutable
class ThemeFlyBy {
  const ThemeFlyBy({
    required this.parts,
    required this.size,
    required this.every,
    this.trail,
  });

  /// Drawn over one another on the same grid, so it can have colours: the
  /// file's own shape, or its `parts`.
  final List<ThemeShapePaint> parts;
  static const maxParts = 10;
  final double size;

  /// Seconds from one crossing to the next.
  final double every;

  /// Colour of the sparks it leaves behind; none when null.
  final Color? trail;

  static ThemeFlyBy? read(Object? raw) {
    if (raw is! Map) return null;
    final list = raw['parts'];
    final parts = [
      if (list is List)
        for (final p in list.take(maxParts))
          if (p is Map) ?ThemeShapePaint.read(p),
      if (list == null) ?ThemeShapePaint.read(raw),
    ];
    final size = themeNumber(raw, 'size', 24, 200);
    final every = themeNumber(raw, 'every', 15, 600);
    if (parts.isEmpty || size == null || every == null) return null;
    return ThemeFlyBy(
      parts: parts,
      size: size,
      every: every,
      trail: themeColor(raw['trail']),
    );
  }

  Map<String, Object?> toJson() => {
    'parts': [for (final p in parts) p.toJson()],
    'size': size,
    'every': every,
    if (trail != null) 'trail': themeHex(trail!),
  };
}

/// Someone who holds the ➕ in the corner: Santa, a snowman, a scarecrow. The
/// button itself never changes; they are drawn behind and in front of it.
@immutable
class ThemeHolder {
  const ThemeHolder({
    required this.size,
    required this.y,
    this.behind = const [],
    this.head = const [],
    this.front = const [],
    this.eyes,
  });

  /// Of the 24×24 grid the parts are drawn on, in logical pixels.
  final double size;

  /// Where on that grid the button's centre is, from the top; it is always
  /// 12 from the left.
  final double y;

  final List<ThemeShapePaint> behind;

  /// Over the button, tilting with movement.
  final List<ThemeShapePaint> head;

  /// Hands, over everything.
  final List<ThemeShapePaint> front;

  /// On the head; shut for a moment now and then.
  final ThemeShapePaint? eyes;

  static const maxParts = 12;

  /// How far it reaches above the button's centre.
  double get above => size * y / 24;

  static ThemeHolder? read(Object? raw) {
    if (raw is! Map) return null;
    List<ThemeShapePaint> parts(String key) => [
      if (raw[key] case final List list)
        for (final p in list.take(maxParts))
          if (p is Map) ?ThemeShapePaint.read(p),
    ];
    // Small enough to stay in its corner.
    final size = themeNumber(raw, 'size', 64, 150);
    final y = themeNumber(raw, 'y', 4, 20, 12);
    final eyes = raw['eyes'];
    if (size == null || y == null) return null;
    final holder = ThemeHolder(
      size: size,
      y: y,
      behind: parts('behind'),
      head: parts('head'),
      front: parts('front'),
      eyes: eyes is Map ? ThemeShapePaint.read(eyes) : null,
    );
    return holder.behind.isEmpty && holder.head.isEmpty && holder.front.isEmpty
        ? null
        : holder;
  }

  Map<String, Object?> toJson() => {
    'size': size,
    'y': y,
    for (final (key, parts) in [
      ('behind', behind),
      ('head', head),
      ('front', front),
    ])
      if (parts.isNotEmpty) key: [for (final p in parts) p.toJson()],
    if (eyes != null) 'eyes': eyes!.toJson(),
  };
}

/// How the hold-➕ ring opens under a theme, named in the file as
/// `"ringOpen": { "style": "firework" }`.
enum RingOpenStyle {
  /// A spark rises from the thumb, cracks open in the middle of the screen
  /// and throws the ring's balls out like the stars of a skyshot.
  firework,
}

/// The hold-➕ ring's opening under a theme: New Year 2027's skyshot.
@immutable
class ThemeRingOpen {
  const ThemeRingOpen({required this.style, required this.colors});

  final RingOpenStyle style;

  /// The sparks, in turn around the burst. Never empty.
  final List<Color> colors;

  static const maxColors = 8;

  static ThemeRingOpen? read(Object? raw) {
    if (raw is! Map) return null;
    // One this build doesn't know opens as the ring always has.
    final style = RingOpenStyle.values.asNameMap()[raw['style']];
    final colors = [
      if (raw['colors'] case final List list)
        for (final c in list.take(maxColors)) ?themeColor(c),
    ];
    if (style == null || colors.isEmpty) return null;
    return ThemeRingOpen(style: style, colors: List.unmodifiable(colors));
  }

  Map<String, Object?> toJson() => {
    'style': style.name,
    'colors': [for (final c in colors) themeHex(c)],
  };
}

/// What stands in for a hidden amount under a theme — New Year 2027's
/// firecrackers in place of `••••••`. Always [count] of them, never derived
/// from the figure, so the mask can't hint at its size.
@immutable
class ThemeMask {
  const ThemeMask({required this.parts, required this.count});

  /// Drawn over one another on the same 24×24 grid, as one glyph.
  final List<ThemeShapePaint> parts;
  static const maxParts = 8;

  final int count;

  static ThemeMask? read(Object? raw) {
    if (raw is! Map) return null;
    final parts = [
      if (raw['parts'] case final List list)
        for (final p in list.take(maxParts))
          if (p is Map) ?ThemeShapePaint.read(p),
    ];
    final count = themeNumber(raw, 'count', 1, 8, 4);
    if (parts.isEmpty || count == null) return null;
    return ThemeMask(parts: List.unmodifiable(parts), count: count.round());
  }

  Map<String, Object?> toJson() => {
    'parts': [for (final p in parts) p.toJson()],
    'count': count,
  };
}

/// What an imported theme does beyond its colours (GitHub #258): shapes
/// falling over every page, a string of lights along the top, snow lying on
/// the cards, something flying by, someone holding the ➕, and a burst where
/// the screen is tapped. Each is optional, and the file says what they look
/// like, so a new season needs no app update.
///
/// On `ThemeData` as an extension; [of] is null for the built-in themes.
/// With the system's "reduce motion" on, only what stands still is drawn.
@immutable
class ThemeEffects extends ThemeExtension<ThemeEffects> {
  const ThemeEffects({
    this.fall = const [],
    this.lights = const [],
    this.wire,
    this.bell,
    this.cap,
    this.capDark,
    this.tap,
    this.tapCount = 0,
    this.flyBy,
    this.holder,
    this.ringOpen,
    this.mask,
  });

  static const maxFalls = 4;

  final List<ThemeFall> fall;

  /// Bulb colours, in turn along the string; no lights when empty.
  final List<Color> lights;

  /// The string the bulbs hang on; a muted text colour when null.
  final Color? wire;

  /// Hangs where the string of lights is held up.
  final ThemeShapePaint? bell;

  /// What heaps up along the top of each card, on a light and a dark
  /// palette.

  final Color? cap;
  final Color? capDark;

  Color? capOn(Brightness b) => b == Brightness.dark ? capDark : cap;

  final ThemeShapePaint? tap;
  final int tapCount;
  final ThemeFlyBy? flyBy;
  final ThemeHolder? holder;

  /// How the hold-➕ ring opens; as it always has when null.
  final ThemeRingOpen? ringOpen;

  /// What a hidden amount shows; `••••••` when null.
  final ThemeMask? mask;

  /// Whether anything is drawn over the app, rather than on its cards.
  bool get hasOverlay =>
      fall.isNotEmpty ||
      lights.isNotEmpty ||
      tap != null ||
      flyBy != null ||
      holder != null ||
      cap != null;

  static ThemeEffects? of(BuildContext context) =>
      Theme.of(context).extension<ThemeEffects>();

  /// Reads a theme's `effects`. A part that is wrong is left out.
  static ThemeEffects? read(Object? raw) {
    if (raw is! Map) return null;
    final falls = raw['fall'];
    final lights = raw['lights'];
    final cap = raw['cap'];
    final tap = raw['tap'];
    final bell = lights is Map ? lights['bell'] : null;
    final capLight = cap is Map ? themeColor(cap['color']) : null;
    final tapShape = tap is Map ? ThemeShapePaint.read(tap) : null;
    final effects = ThemeEffects(
      fall: [
        if (falls is List)
          for (final f in falls.take(maxFalls)) ?ThemeFall.read(f),
      ],
      lights: [
        if (lights is Map)
          if (lights['colors'] case final List colors)
            for (final c in colors.take(12)) ?themeColor(c),
      ],
      bell: bell is Map ? ThemeShapePaint.read(bell) : null,
      wire: lights is Map ? themeColor(lights['wire']) : null,
      cap: capLight,
      capDark: cap is Map ? themeColor(cap['darkColor']) ?? capLight : null,
      tap: tapShape,
      tapCount: tapShape == null
          ? 0
          : (themeNumber(tap as Map, 'count', 1, 16, 8) ?? 8).round(),
      flyBy: ThemeFlyBy.read(raw['flyBy']),
      holder: ThemeHolder.read(raw['holder']),
      ringOpen: ThemeRingOpen.read(raw['ringOpen']),
      mask: ThemeMask.read(raw['mask']),
    );
    return effects.hasOverlay ||
            effects.ringOpen != null ||
            effects.mask != null
        ? effects
        : null;
  }

  Map<String, Object?> toJson() => {
    if (fall.isNotEmpty) 'fall': [for (final f in fall) f.toJson()],
    if (lights.isNotEmpty)
      'lights': {
        'colors': [for (final c in lights) themeHex(c)],
        if (wire != null) 'wire': themeHex(wire!),
        if (bell != null) 'bell': bell!.toJson(),
      },
    if (cap != null)
      'cap': {
        'color': themeHex(cap!),
        if (capDark != null && capDark != cap) 'darkColor': themeHex(capDark!),
      },
    if (tap != null) 'tap': {...tap!.toJson(), 'count': tapCount},
    if (flyBy != null) 'flyBy': flyBy!.toJson(),
    if (holder != null) 'holder': holder!.toJson(),
    if (ringOpen != null) 'ringOpen': ringOpen!.toJson(),
    if (mask != null) 'mask': mask!.toJson(),
  };

  @override
  ThemeEffects copyWith() => this;

  @override
  ThemeEffects lerp(ThemeEffects? other, double t) =>
      t < 0.5 ? this : (other ?? this);
}
