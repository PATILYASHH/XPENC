import 'package:flutter/material.dart';

import 'icon_pack.dart';

/// The logo packs installed on this phone (GitHub #244), read once at start
/// ([IconPackStore.loadAll]) and kept in memory: a logo is drawn in lists
/// of hundreds of rows, so finding one must be a map lookup.
///
/// Widgets that draw a logo listen to [changes], so adding or removing a
/// pack redraws them straight away.
abstract final class LogoLibrary {
  static final Map<String, IconPack> _packs = {};
  static final Map<String, PackLogo> _logos = {};

  /// Bumped on every install or removal.
  static final ValueNotifier<int> changes = ValueNotifier(0);

  /// Installed packs, worldwide last, else by name.
  static List<IconPack> get packs {
    final list = _packs.values.toList()
      ..sort((a, b) {
        if (a.countries.isEmpty != b.countries.isEmpty) {
          return a.countries.isEmpty ? 1 : -1;
        }
        return a.name.compareTo(b.name);
      });
    return list;
  }

  static bool get isEmpty => _packs.isEmpty;

  static IconPack? pack(String id) => _packs[id];

  static void add(IconPack pack) {
    _packs[pack.id] = pack;
    _reindex();
  }

  static void remove(String id) {
    if (_packs.remove(id) != null) _reindex();
  }

  @visibleForTesting
  static void clear() {
    _packs.clear();
    _reindex();
  }

  static void _reindex() {
    _logos
      ..clear()
      ..addEntries([
        for (final p in _packs.values)
          for (final l in p.logos) MapEntry(IconPack.keyFor(p.id, l.id), l),
      ]);
    changes.value++;
  }

  /// The logo [key] names, or null when its pack isn't installed (or the
  /// key isn't a logo at all).
  static PackLogo? lookup(String? key) => key == null ? null : _logos[key];

  /// Every installed logo's key, pack by pack.
  static List<String> get allKeys => _logos.keys.toList(growable: false);

  /// The installed pack recommended for [country] (an ISO code), if any.
  static IconPack? forCountry(String? country) {
    if (country == null) return null;
    for (final p in _packs.values) {
      if (p.countries.contains(country.toUpperCase())) return p;
    }
    return null;
  }

  /// A logo's name — or, when its pack is gone, its id made readable
  /// ("hdfc_bank" → "Hdfc bank") so search and labels still work.
  static String labelOf(String key) {
    final logo = _logos[key];
    if (logo != null) return logo.name;
    final id = IconPack.parseKey(key)?.$2 ?? key;
    final words = id.replaceAll('_', ' ');
    return words.isEmpty ? key : words[0].toUpperCase() + words.substring(1);
  }

  /// Whether [key]'s logo is found by search [query] (already lower case):
  /// its name, another name it goes by, or its pack's country.
  static bool matches(String key, String query) {
    final logo = _logos[key];
    if (logo == null) return false;
    if (logo.name.toLowerCase().contains(query)) return true;
    if (logo.aliases.any((a) => a.toLowerCase().contains(query))) return true;
    final pack = _packs[IconPack.parseKey(key)?.$1];
    return pack != null && pack.name.toLowerCase().contains(query);
  }

  /// A plain icon standing in for a logo where only an icon fits (an
  /// `IconData` slot): its group's.
  static IconData iconFor(String key) =>
      switch (_logos[key]?.group ?? LogoGroup.other) {
        LogoGroup.bank => Icons.account_balance_rounded,
        LogoGroup.pay => Icons.account_balance_wallet_rounded,
        LogoGroup.invest => Icons.trending_up_rounded,
        LogoGroup.shop => Icons.shopping_bag_rounded,
        LogoGroup.food => Icons.restaurant_rounded,
        LogoGroup.travel => Icons.directions_car_rounded,
        LogoGroup.bills => Icons.receipt_long_rounded,
        LogoGroup.fun => Icons.play_circle_rounded,
        LogoGroup.other => Icons.storefront_rounded,
      };
}
