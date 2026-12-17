import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../icon_packs/icon_pack.dart';
import '../l10n/l10n.dart';
import 'app_colors.dart';
import 'theme_effects.dart';

/// How a [ThemeMotif] moves, named in the file as `"move": "swing"`.
/// `swing` hangs from its top, `rock` stands on its foot.
enum MotifMove { swing, twinkle, spin, float, rock }

/// A shape a [ThemePack] draws faintly behind the Dashboard's first card: a
/// sun, a snowflake, a diya. It travels in the theme's file, so a new
/// season's theme needs no app update.
@immutable
class ThemeMotif {
  const ThemeMotif({
    required this.path,
    required this.light,
    required this.dark,
    required this.x,
    required this.y,
    required this.size,
    required this.opacity,
    this.turn = 0,
    this.move,
  });

  /// SVG path data on a 24×24 grid.
  final String path;

  /// Its colour on the light palette, and on the dark one.
  final Color light;
  final Color dark;

  /// Where its centre sits on the card, 0–1 from the top left. A little
  /// outside is allowed, for a shape cut by the card's edge.
  final double x;
  final double y;

  /// Width and height, in logical pixels.
  final double size;

  final double opacity;

  /// Clockwise, in degrees.
  final double turn;

  /// Null stands still.
  final MotifMove? move;

  Color colorOn(Brightness b) => b == Brightness.dark ? dark : light;

  Map<String, Object?> toJson() => {
    'path': path,
    'color': themeHex(light),
    if (dark != light) 'darkColor': themeHex(dark),
    'x': x,
    'y': y,
    'size': size,
    'opacity': opacity,
    if (turn != 0) 'turn': turn,
    if (move != null) 'move': move!.name,
  };
}

/// A theme shared as a file (GitHub #258): a season's or festival's look,
/// downloaded from xpenc.in/themes and imported, kept as long as the person
/// likes it. Plain JSON, so anyone can make one in a text editor:
///
/// ```json
/// {
///   "format": "xpenc-theme", "version": 1,
///   "id": "summer27", "name": "Summer 2027",
///   "description": "Sand, sea and a low sun", "base": "classic",
///   "light": { "bg": "#FFF6E5", "surface": "#FFF6E5", … },
///   "dark":  { "bg": "#07161C", "surface": "#07161C", … },
///   "motifs": [
///     { "path": "M12 2…z", "color": "#FFB020", "x": 0.9, "y": 0.1,
///       "size": 120, "opacity": 0.2, "move": "swing" }
///   ],
///   "effects": { … }
/// }
/// ```
///
/// `effects` is snowfall and the like ([ThemeEffects]). To see a theme while
/// writing it: `bash tool/themes/preview.sh <id>`.
///
/// [base] is the built-in style (`classic`, `noir` or `ice`) whose corners,
/// type and motion it borrows. Over `ice` the page and cards stay ice, always
/// dark: only the text, accent and primary colours are the theme's.
/// Money colours can't be set at all — see [AppColors].
@immutable
class ThemePack {
  const ThemePack({
    required this.id,
    required this.name,
    required this.description,
    required this.base,
    required this.light,
    required this.dark,
    this.motifs = const [],
    this.effects,
    this.updated,
    this.dropped = 0,
  });

  static const format = 'xpenc-theme';
  static const formatVersion = 1;

  static const bases = {'classic', 'noir', 'ice'};
  static const maxMotifs = 24;

  /// Short enough that `pack.<id>:light` fits the 30 characters of
  /// `Settings.themeName`.
  static final _id = RegExp(r'^[a-z0-9_]{2,19}$');

  final String id;
  final String name;
  final String description;

  /// One of [bases].
  final String base;
  final Palette light;
  final Palette dark;
  final List<ThemeMotif> motifs;

  /// Snowfall, lights and the like, if it has any.
  final ThemeEffects? effects;

  /// `yyyy-mm-dd`, as the file says.
  final String? updated;

  /// Motifs [decode] left out because something in them was wrong.
  final int dropped;

  /// Whether [text] says it is a theme — so a broken one gets a theme's own
  /// error, not "that isn't a language pack".
  static bool looksLikeOne(String text) {
    final head = text.length > 400 ? text.substring(0, 400) : text;
    return head.contains('"$format"');
  }

  /// Reads a theme, or throws a [FormatException] whose message can be shown
  /// as is. A bad motif is dropped; a bad colour is fatal, since a theme
  /// missing one can't be painted.
  static ThemePack decode(String text) {
    final Object? json;
    try {
      json = jsonDecode(text);
    } on FormatException {
      throw FormatException(tr("That isn't an XPENC theme."));
    }
    if (json is! Map || json['format'] != format || json['version'] is! int) {
      throw FormatException(tr("That isn't an XPENC theme."));
    }
    if ((json['version'] as int) > formatVersion) {
      throw FormatException(
        tr('This theme needs a newer XPENC. Update the app, then try again.'),
      );
    }
    final id = json['id'];
    final name = json['name'];
    final description = json['description'] ?? '';
    final base = json['base'];
    final light = _palette(json['light'], Brightness.light);
    final dark = _palette(json['dark'], Brightness.dark);
    if (id is! String ||
        !_id.hasMatch(id) ||
        name is! String ||
        name.trim().isEmpty ||
        name.length > 40 ||
        description is! String ||
        description.length > 100 ||
        !bases.contains(base) ||
        light == null ||
        dark == null) {
      throw FormatException(tr('This theme is damaged.'));
    }
    if (problemWith(light) != null || problemWith(dark) != null) {
      throw FormatException(
        tr("This theme's colours are too hard to read, so it wasn't added."),
      );
    }

    final motifs = <ThemeMotif>[];
    var dropped = 0;
    final raw = json['motifs'];
    if (raw is List) {
      for (final m in raw) {
        final motif = motifs.length < maxMotifs ? _motif(m) : null;
        motif == null ? dropped++ : motifs.add(motif);
      }
    }
    final updated = json['updated'];
    return ThemePack(
      id: id,
      name: name.trim(),
      description: description.trim(),
      base: base as String,
      light: light,
      dark: dark,
      motifs: List.unmodifiable(motifs),
      effects: ThemeEffects.read(json['effects']),
      updated: updated is String && updated.length <= 20 ? updated : null,
      dropped: dropped,
    );
  }

  static Palette? _palette(Object? raw, Brightness brightness) {
    if (raw is! Map) return null;
    final bg = themeColor(raw['bg']);
    final surface = themeColor(raw['surface']);
    final surfaceHigh = themeColor(raw['surfaceHigh']);
    final track = themeColor(raw['track']);
    final border = themeColor(raw['border']);
    final text = themeColor(raw['text']);
    final textMuted = themeColor(raw['textMuted']);
    final accent = themeColor(raw['accent']);
    final primary = themeColor(raw['primary']);
    final onPrimary = themeColor(raw['onPrimary']);
    if (bg == null ||
        surface == null ||
        surfaceHigh == null ||
        track == null ||
        border == null ||
        text == null ||
        textMuted == null ||
        accent == null ||
        primary == null ||
        onPrimary == null) {
      return null;
    }
    return Palette(
      brightness: brightness,
      bg: bg,
      surface: surface,
      surfaceHigh: surfaceHigh,
      track: track,
      border: border,
      text: text,
      textMuted: textMuted,
      accent: accent,
      primary: primary,
      onPrimary: onPrimary,
    );
  }

  static ThemeMotif? _motif(Object? raw) {
    if (raw is! Map) return null;
    final path = raw['path'];
    final light = themeColor(raw['color']);
    final dark = raw['darkColor'] == null
        ? light
        : themeColor(raw['darkColor']);
    double? number(String key, double min, double max) =>
        themeNumber(raw, key, min, max);

    final x = number('x', -0.2, 1.2);
    final y = number('y', -0.2, 1.2);
    final size = number('size', 8, 240);
    // Capped low: the balance is read over it.
    final opacity = number('opacity', 0.02, 0.9);
    final turn = raw['turn'] == null ? 0.0 : number('turn', -360, 360);
    if (path is! String ||
        !IconPack.isPath(path) ||
        light == null ||
        dark == null ||
        x == null ||
        y == null ||
        size == null ||
        opacity == null ||
        turn == null) {
      return null;
    }
    return ThemeMotif(
      path: path,
      light: light,
      dark: dark,
      x: x,
      y: y,
      size: size,
      opacity: opacity,
      turn: turn,
      // One this build doesn't know stands still.
      move: MotifMove.values.asNameMap()[raw['move']],
    );
  }

  /// WCAG contrast, 1–21.
  static double contrast(Color a, Color b) {
    final la = a.computeLuminance(), lb = b.computeLuminance();
    return (math.max(la, lb) + 0.05) / (math.min(la, lb) + 0.05);
  }

  /// Why [p] can't be used, in English for the theme's maker and the tests,
  /// or null when it is fine: everything readable, cards apart from the
  /// page (the rules on [Palette]), and the standard money colours visible.
  static String? problemWith(Palette p) {
    final isDark = p.bg.computeLuminance() < p.text.computeLuminance();
    if (isDark != (p.brightness == Brightness.dark)) {
      return 'light and dark are swapped';
    }
    for (final (name, back) in [
      ('bg', p.bg),
      ('surface', p.surface),
      ('surfaceHigh', p.surfaceHigh),
    ]) {
      if (contrast(p.text, back) < 4.5) return 'text on $name';
      if (contrast(p.textMuted, back) < 3) return 'textMuted on $name';
    }
    if (contrast(p.onPrimary, p.primary) < 4.5) return 'onPrimary on primary';
    if (contrast(p.accent, p.surfaceHigh) < 3) return 'accent on surfaceHigh';
    if (contrast(p.surfaceHigh, p.bg) < 1.05 &&
        contrast(p.border, p.bg) < 1.3) {
      return 'cards dissolve into bg';
    }
    if (contrast(p.track, p.surfaceHigh) < 1.05) return 'track on surfaceHigh';
    for (final c in const [
      AppColors.defaultIncome,
      AppColors.defaultExpense,
      AppColors.defaultTransfer,
      AppColors.defaultPerson,
    ]) {
      if (contrast(c, p.surfaceHigh) < 2.5) return 'money on surfaceHigh';
    }
    return null;
  }

  String encode() => jsonEncode({
    'format': format,
    'version': formatVersion,
    'id': id,
    'name': name,
    'description': description,
    'base': base,
    'updated': ?updated,
    'light': _paletteJson(light),
    'dark': _paletteJson(dark),
    if (motifs.isNotEmpty) 'motifs': [for (final m in motifs) m.toJson()],
    if (effects != null) 'effects': effects!.toJson(),
  });

  static Map<String, String> _paletteJson(Palette p) => {
    'bg': themeHex(p.bg),
    'surface': themeHex(p.surface),
    'surfaceHigh': themeHex(p.surfaceHigh),
    'track': themeHex(p.track),
    'border': themeHex(p.border),
    'text': themeHex(p.text),
    'textMuted': themeHex(p.textMuted),
    'accent': themeHex(p.accent),
    'primary': themeHex(p.primary),
    'onPrimary': themeHex(p.onPrimary),
  };
}
