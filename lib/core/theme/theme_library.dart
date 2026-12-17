import 'package:flutter/foundation.dart';

import 'theme_pack.dart';

/// The imported themes on this device (GitHub #258), read once at start
/// (`ThemePackStore.loadAll`) so the app can open already wearing one.
abstract final class ThemeLibrary {
  static final Map<String, ThemePack> _packs = {};

  /// Bumped on every install or removal. `themeChoiceProvider` follows it,
  /// so updating the theme in use repaints the app.
  static final ValueNotifier<int> changes = ValueNotifier(0);

  static List<ThemePack> get packs =>
      _packs.values.toList()..sort((a, b) => a.name.compareTo(b.name));

  static ThemePack? pack(String id) => _packs[id];

  static void add(ThemePack pack) {
    _packs[pack.id] = pack;
    changes.value++;
  }

  static void remove(String id) {
    if (_packs.remove(id) != null) changes.value++;
  }

  @visibleForTesting
  static void clear() {
    _packs.clear();
    changes.value++;
  }
}
