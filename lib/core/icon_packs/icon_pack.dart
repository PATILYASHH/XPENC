import 'dart:convert';

import '../l10n/l10n.dart';

/// The groups a pack's logos are listed under, in the order the picker
/// shows them. A group this build doesn't know is listed last as "Other".
enum LogoGroup { bank, pay, invest, shop, food, travel, bills, fun, other }

LogoGroup _groupOf(Object? raw) => LogoGroup.values.firstWhere(
  (g) => g.name == raw && g != LogoGroup.other,
  orElse: () => LogoGroup.other,
);

/// One logo in an [IconPack]: a brand's mark (an SVG path on a 24×24 grid)
/// or, where there is no free mark, a monogram — up to 4 characters — on the
/// brand's colour. Either way it is drawn white (or black, on a light
/// colour) on a disc of [color].
class PackLogo {
  const PackLogo({
    required this.id,
    required this.name,
    required this.group,
    required this.color,
    this.path,
    this.text,
    this.aliases = const [],
  }) : assert((path == null) != (text == null));

  final String id;
  final String name;
  final LogoGroup group;

  /// ARGB, always opaque.
  final int color;

  /// SVG path data on a 24×24 grid.
  final String? path;

  /// A monogram, 1–4 characters.
  final String? text;

  /// Other names it is searched by ("GPay", "Amex").
  final List<String> aliases;

  Map<String, Object?> toJson() => {
    'id': id,
    'name': name,
    'group': group.name,
    'color':
        '#${(color & 0xFFFFFF).toRadixString(16).padLeft(6, '0').toUpperCase()}',
    'path': ?path,
    'text': ?text,
    if (aliases.isNotEmpty) 'aliases': aliases,
  };
}

/// A set of logos for one country or region, downloaded from xpenc.in/icons
/// (GitHub #244) and opened with XPENC. Banks, wallets and the apps people
/// pay — so an account or category can wear its real logo. Plain JSON,
/// written by `tool/icon_packs/build.py`:
///
/// ```json
/// {
///   "format": "xpenc-icon-pack", "version": 1,
///   "id": "in", "name": "India", "flag": "🇮🇳", "countries": ["IN"],
///   "logos": [
///     {"id": "hdfc_bank", "name": "HDFC Bank", "group": "bank",
///      "color": "#004B8D", "path": "M…"},
///     {"id": "sbi", "name": "State Bank of India", "group": "bank",
///      "color": "#22409A", "text": "SBI"}
///   ]
/// }
/// ```
///
/// A logo is saved on an account as `logo:<pack id>.<logo id>`
/// ([IconPack.keyFor]): ids never change once published, so a newer pack
/// keeps every account's logo.
class IconPack {
  const IconPack({
    required this.id,
    required this.name,
    required this.logos,
    this.nativeName,
    this.flag = '',
    this.countries = const [],
    this.updated,
    this.credits,
    this.dropped = 0,
  });

  static const format = 'xpenc-icon-pack';
  static const formatVersion = 1;

  /// Far above a real pack (India's has 65), low enough that a wrong file
  /// can't eat memory.
  static const maxLogos = 2000;

  /// The longest SVG path a logo may have. Simple Icons' largest marks are
  /// a few KB.
  static const maxPathLength = 20000;

  static const keyPrefix = 'logo:';

  /// The icon-key column holds 40 characters.
  static const _maxKeyLength = 40;

  static final _packId = RegExp(r'^[a-z]{2,8}$');
  static final _logoId = RegExp(r'^[a-z0-9_]{1,24}$');
  static final _hex = RegExp(r'^#[0-9A-Fa-f]{6}$');
  static final _country = RegExp(r'^[A-Z]{2}$');

  // Only path commands and numbers — nothing a parser could be tricked by.
  static final _pathChars = RegExp(r'^[MmLlHhVvCcSsQqTtAaZz0-9eE.,+\- \n]+$');

  /// Whether [path] is SVG path data safe to parse and draw.
  static bool isPath(String path) =>
      path.isNotEmpty &&
      path.length <= maxPathLength &&
      _pathChars.hasMatch(path);

  final String id;
  final String name;
  final String? nativeName;
  final String flag;

  /// The ISO codes of the countries this pack is for — the one matching
  /// the user's country is suggested first. Empty for the worldwide pack.
  final List<String> countries;

  /// `yyyy-mm-dd`, as the pack says.
  final String? updated;
  final String? credits;
  final List<PackLogo> logos;

  /// Logos [decode] left out because something in them was wrong.
  final int dropped;

  String get title =>
      nativeName == null || nativeName == name ? name : '$name · $nativeName';

  /// The key an account or category stores for [logoId] in pack [packId].
  static String keyFor(String packId, String logoId) =>
      '$keyPrefix$packId.$logoId';

  /// `(pack id, logo id)` for a `logo:` key, else null.
  static (String, String)? parseKey(String? key) {
    if (key == null || !key.startsWith(keyPrefix)) return null;
    final rest = key.substring(keyPrefix.length);
    final dot = rest.indexOf('.');
    if (dot <= 0 || dot == rest.length - 1) return null;
    return (rest.substring(0, dot), rest.substring(dot + 1));
  }

  /// Whether [text] says it is an icon pack — so a broken one gets the
  /// pack's own error, not "that isn't a language pack".
  static bool looksLikeOne(String text) {
    final head = text.length > 400 ? text.substring(0, 400) : text;
    return head.contains('"$format"');
  }

  /// Reads a pack, or throws a [FormatException] whose message can be shown
  /// as is. A single bad logo is dropped (counted in [dropped]), not fatal.
  static IconPack decode(String text) {
    final Object? json;
    try {
      json = jsonDecode(text);
    } on FormatException {
      throw FormatException(tr("That isn't an XPENC logo pack."));
    }
    if (json is! Map || json['format'] != format || json['version'] is! int) {
      throw FormatException(tr("That isn't an XPENC logo pack."));
    }
    if ((json['version'] as int) > formatVersion) {
      throw FormatException(
        tr('This pack needs a newer XPENC. Update the app, then try again.'),
      );
    }
    final id = json['id'];
    final name = json['name'];
    final rawLogos = json['logos'];
    if (id is! String ||
        !_packId.hasMatch(id) ||
        name is! String ||
        name.trim().isEmpty ||
        name.length > 60 ||
        rawLogos is! List ||
        rawLogos.length > maxLogos) {
      throw FormatException(tr('This logo pack is damaged.'));
    }

    final logos = <PackLogo>[];
    final seen = <String>{};
    var dropped = 0;
    for (final raw in rawLogos) {
      final logo = _logo(id, raw);
      if (logo == null || !seen.add(logo.id)) {
        dropped++;
        continue;
      }
      logos.add(logo);
    }
    if (logos.isEmpty) {
      throw FormatException(tr('This logo pack has no logos.'));
    }

    String? optional(Object? v, int max) =>
        v is String && v.trim().isNotEmpty && v.length <= max ? v : null;
    final countries = json['countries'];
    return IconPack(
      id: id,
      name: name.trim(),
      nativeName: optional(json['nativeName'], 60),
      flag: optional(json['flag'], 16) ?? '',
      countries: countries is List
          ? [
              for (final c in countries)
                if (c is String && _country.hasMatch(c)) c,
            ]
          : const [],
      updated: optional(json['updated'], 20),
      credits: optional(json['credits'], 600),
      logos: logos,
      dropped: dropped,
    );
  }

  static PackLogo? _logo(String packId, Object? raw) {
    if (raw is! Map) return null;
    final id = raw['id'];
    final name = raw['name'];
    final color = raw['color'];
    final path = raw['path'];
    final text = raw['text'];
    if (id is! String ||
        !_logoId.hasMatch(id) ||
        keyFor(packId, id).length > _maxKeyLength ||
        name is! String ||
        name.trim().isEmpty ||
        name.length > 60 ||
        color is! String ||
        !_hex.hasMatch(color)) {
      return null;
    }
    final hasPath = path is String && isPath(path);
    final hasText =
        text is String && text.trim().isNotEmpty && text.runes.length <= 4;
    if (hasPath == hasText) return null; // one or the other
    final aliases = raw['aliases'];
    return PackLogo(
      id: id,
      name: name.trim(),
      group: _groupOf(raw['group']),
      color: 0xFF000000 | int.parse(color.substring(1), radix: 16),
      path: hasPath ? path : null,
      text: hasText ? text.trim() : null,
      aliases: aliases is List
          ? [
              for (final a in aliases.take(12))
                if (a is String && a.isNotEmpty && a.length <= 40) a,
            ]
          : const [],
    );
  }

  String encode() => jsonEncode({
    'format': format,
    'version': formatVersion,
    'id': id,
    'name': name,
    'nativeName': ?nativeName,
    if (flag.isNotEmpty) 'flag': flag,
    'countries': countries,
    'updated': ?updated,
    'credits': ?credits,
    'logos': [for (final l in logos) l.toJson()],
  });
}
