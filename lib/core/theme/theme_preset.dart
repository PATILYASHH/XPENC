import 'package:flutter/material.dart';

import 'app_colors.dart';
import 'glass.dart';
import 'theme_library.dart';
import 'theme_pack.dart';
import 'theme_shape.dart';
import '../../core/l10n/l10n.dart';

/// The looks a user can pick — "Classic, Noir, Glass" is what a person expects
/// to see. Brightness is a separate, smaller choice ([ThemeChoice.mode]) that
/// every style except Glass offers.
///
/// The name is what gets written to the database, so **never rename a value**.
/// Add new ones at the end.
enum ThemeStyle {
  classic(
    label: 'Classic',
    description: 'Clean and monochrome',
    icon: Icons.contrast_rounded,
    lightPalette: AppPalettes.monoLight,
    darkPalette: AppPalettes.monoDark,
    shape: ThemeShape.classic,
  ),
  noir(
    label: 'Noir',
    description: 'Heavy type, ink outlines, coral & gold',
    icon: Icons.bolt_rounded,
    lightPalette: AppPalettes.noirLight,
    darkPalette: AppPalettes.noirDark,
    shape: ThemeShape.noir,
  ),
  glass(
    label: 'Glass',
    description: 'Liquid Glass Theme',
    icon: Icons.blur_on_rounded,
    lightPalette: AppPalettes.glass,
    darkPalette: AppPalettes.glassDark,
    shape: ThemeShape.glass,
  );

  const ThemeStyle({
    required String label,
    required String description,
    required this.icon,
    required this.lightPalette,
    required this.darkPalette,
    required this.shape,
  }) : _label = label,
       _description = description;

  final String _label;
  String get label => tr(_label);
  final String _description;
  String get description => tr(_description);
  final IconData icon;
  final Palette lightPalette;
  final Palette darkPalette;

  /// Card/control radius, weights and surface treatment — see [ThemeShape].
  final ThemeShape shape;

  /// Glass takes its brightness from its background instead of a mode.
  bool get supportsModes => this != ThemeStyle.glass;

  static ThemeStyle? _byName(String name) {
    for (final style in values) {
      if (style.name == name) return style;
    }
    return null;
  }
}

/// What the user picked: a [style], or an imported [pack] wearing its own
/// colours over one; for styles that offer it, a [mode]; and Glass's
/// [backdrop].
///
/// Stored in `Settings.themeName` as `style[:mode][/backdrop]` — `classic`,
/// `noir:dark`, `glass/ocean` — or `pack.<id>[:mode]` for an imported theme
/// (GitHub #258), so none of it needs a new column, and an older build
/// reading a newer value degrades to its own default rather than failing.
@immutable
class ThemeChoice {
  const ThemeChoice(
    this.style, [
    this.mode = ThemeMode.system,
    this.backdrop = GlassBackdrop.fallback,
  ]) : pack = null;

  const ThemeChoice._pack(
    ThemePack this.pack,
    this.style, [
    this.mode = ThemeMode.system,
  ]) : backdrop = GlassBackdrop.fallback;

  /// An imported theme, over the built-in style it is based on. A theme on
  /// `ice` (Christmas 2026) is made of Glass's pieces on the ice page: Ice
  /// is not a style of its own to pick.
  factory ThemeChoice.ofPack(
    ThemePack pack, [
    ThemeMode mode = ThemeMode.system,
  ]) => ThemeChoice._pack(
    pack,
    pack.base == 'ice'
        ? ThemeStyle.glass
        : ThemeStyle._byName(pack.base) ?? ThemeStyle.classic,
    mode,
  );

  /// The built-in look — for an imported theme, the one it borrows its
  /// corners, type and motion from.
  final ThemeStyle style;

  /// The imported theme in use, if it is one.
  final ThemePack? pack;

  /// Imported themes show the name their maker gave them.
  String get label => pack?.name ?? style.label;
  String get description => pack?.description ?? style.description;

  /// Glass's palette comes from its background, in both slots.
  Palette get lightPalette => _ice
      ? _icePalette
      : _glass
      ? glassBackdrop.palette
      : pack?.light ?? style.lightPalette;
  Palette get darkPalette => _ice
      ? _icePalette
      : _glass
      ? glassBackdrop.palette
      : pack?.dark ?? style.darkPalette;

  /// Ice looks one way only: always dark. An imported theme brings its
  /// own ink; the surfaces stay the ice's: see-through, which
  /// a file can't say.
  Palette get _icePalette {
    const ice = AppPalettes.ice;
    final own = pack?.dark;
    if (own == null) return ice;
    return Palette(
      brightness: ice.brightness,
      bg: ice.bg,
      surface: ice.surface,
      surfaceHigh: ice.surfaceHigh,
      track: ice.track,
      border: ice.border,
      text: own.text,
      textMuted: own.textMuted,
      accent: own.accent,
      primary: own.primary,
      onPrimary: own.onPrimary,
    );
  }

  /// The user's own preference, kept even while Glass (which ignores it) is
  /// active, so switching back to Classic restores it.
  final ThemeMode mode;

  /// Glass's background — kept across style switches the same way.
  final GlassBackdrop backdrop;

  /// What Glass actually sits on. Glass is black-only now: [backdrop] is
  /// still read and written (an older build's `glass/ocean` keeps parsing)
  /// but no longer chosen.
  static const glassBackdrop = GlassBackdrop.black;

  /// The page under this choice: black for Glass, the frozen lake for a
  /// theme on ice, none for the rest.
  GlassBackdrop? get glassPage => _ice
      ? GlassBackdrop.ice
      : _glass
      ? glassBackdrop
      : null;

  static const fallback = ThemeChoice(ThemeStyle.classic);

  bool get _glass => style == ThemeStyle.glass;

  /// An imported theme on ice.
  bool get _ice => _glass && pack?.base == 'ice';

  /// Whether this is a theme on ice rather than Glass.
  bool get isIce => _ice;

  /// The mode actually applied: Glass is as light or dark as its background.
  ThemeMode get effectiveMode => _glass ? ThemeMode.dark : mode;

  /// The palette actually shown, for previews and swatches.
  Palette resolve(Brightness platformBrightness) {
    if (_ice) return _icePalette;
    if (_glass) return glassBackdrop.palette;
    final dark = switch (effectiveMode) {
      ThemeMode.light => false,
      ThemeMode.dark => true,
      ThemeMode.system => platformBrightness == Brightness.dark,
    };
    return dark ? darkPalette : lightPalette;
  }

  ThemeChoice withStyle(ThemeStyle s) => ThemeChoice(s, mode, backdrop);
  ThemeChoice withPack(ThemePack p) => ThemeChoice.ofPack(p, mode);
  ThemeChoice withMode(ThemeMode m) => pack == null
      ? ThemeChoice(style, m, backdrop)
      : ThemeChoice._pack(pack!, style, m);
  ThemeChoice withBackdrop(GlassBackdrop b) => ThemeChoice(style, mode, b);

  String get storageName {
    final name = pack == null ? style.name : '$_packPrefix${pack!.id}';
    final base = switch (mode) {
      ThemeMode.system => name,
      ThemeMode.light => '$name:light',
      ThemeMode.dark => '$name:dark',
    };
    return backdrop == GlassBackdrop.fallback ? base : '$base/${backdrop.name}';
  }

  static const _packPrefix = 'pack.';

  /// Parse a value previously written by [storageName] — or by an older
  /// build, whose flat presets map onto the nearest style here. An unknown
  /// string (a downgrade, a hand-edited row) falls back rather than crashing
  /// the whole app; so does an imported theme whose file is gone, keeping
  /// its light/dark choice.
  static ThemeChoice parse(String? raw) {
    if (raw == null || raw.isEmpty) return fallback;
    final legacy = _legacy[raw];
    if (legacy != null) return legacy;

    final slash = raw.split('/');
    if (slash.length > 2) return fallback;
    final backdrop = slash.length == 2
        ? GlassBackdrop.byName(slash[1]) ?? GlassBackdrop.fallback
        : GlassBackdrop.fallback;

    final parts = slash.first.split(':');
    if (parts.length > 2) return fallback;
    final mode = parts.length == 1
        ? ThemeMode.system
        : switch (parts[1]) {
            'light' => ThemeMode.light,
            'dark' => ThemeMode.dark,
            _ => ThemeMode.system,
          };
    if (parts.first.startsWith(_packPrefix)) {
      final pack = ThemeLibrary.pack(parts.first.substring(_packPrefix.length));
      return pack == null
          ? ThemeChoice(ThemeStyle.classic, mode)
          : ThemeChoice.ofPack(pack, mode);
    }
    final style = ThemeStyle._byName(parts.first);
    if (style == null) return fallback;
    return ThemeChoice(style, mode, backdrop);
  }

  /// The presets before styles existed (≤ 1.6.x). Colourful, Midnight and
  /// Cove were retired into Classic; a forced brightness is carried over so
  /// nobody's dark mode disappears. Bold was renamed Noir and was dark-only.
  /// `classic` itself is absent: it parses as a style.
  static const _legacy = <String, ThemeChoice>{
    'system': ThemeChoice(ThemeStyle.classic),
    'mono': ThemeChoice(ThemeStyle.classic),
    'light': ThemeChoice(ThemeStyle.classic, ThemeMode.light),
    'dark': ThemeChoice(ThemeStyle.classic, ThemeMode.dark),
    'colourful': ThemeChoice(ThemeStyle.classic),
    'cove': ThemeChoice(ThemeStyle.classic),
    'midnight': ThemeChoice(ThemeStyle.classic, ThemeMode.dark),
    'bold': ThemeChoice(ThemeStyle.noir, ThemeMode.dark),
  };

  @override
  bool operator ==(Object other) =>
      other is ThemeChoice &&
      other.style == style &&
      identical(other.pack, pack) &&
      other.mode == mode &&
      other.backdrop == backdrop;

  @override
  int get hashCode => Object.hash(style, pack, mode, backdrop);

  @override
  String toString() => 'ThemeChoice($storageName)';
}
