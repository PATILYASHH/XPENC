import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import '../platform/platform_features.dart';
import 'theme_library.dart';
import 'theme_pack.dart';

/// Where imported themes live (GitHub #258): one `<id>.json` each in the
/// app's own support folder, next to the language and logo packs. Not in
/// backups: a backup carries a ledger, not a phone's look. Not on XPENC
/// web, which has no folder to keep them.
abstract final class ThemePackStore {
  static bool get supported => !PlatformFeatures.isWeb;

  @visibleForTesting
  static Directory? debugDirectory;

  static Future<Directory?> _dir() async {
    if (debugDirectory != null) return debugDirectory;
    if (!supported) return null;
    final base = await getApplicationSupportDirectory();
    return Directory('${base.path}${Platform.pathSeparator}themes');
  }

  static File _file(Directory dir, String id) =>
      File('${dir.path}${Platform.pathSeparator}$id.json');

  /// Reads every installed theme into [ThemeLibrary]. A damaged file is
  /// skipped, not fatal: the app then opens in Classic.
  static Future<void> loadAll() async {
    try {
      final dir = await _dir();
      if (dir == null || !await dir.exists()) return;
      await for (final entity in dir.list()) {
        if (entity is! File || !entity.path.endsWith('.json')) continue;
        try {
          ThemeLibrary.add(ThemePack.decode(await entity.readAsString()));
        } catch (e) {
          debugPrint('Theme ${entity.path} skipped: $e');
        }
      }
    } catch (e) {
      debugPrint('Themes not read: $e');
    }
  }

  /// Saves [pack] (replacing an older one with the same id) and makes it
  /// available at once.
  static Future<void> install(ThemePack pack) async {
    final dir = await _dir();
    if (dir == null) throw UnsupportedError('No themes here');
    await dir.create(recursive: true);
    await _file(dir, pack.id).writeAsString(pack.encode(), flush: true);
    ThemeLibrary.add(pack);
  }

  static Future<void> remove(String id) async {
    final dir = await _dir();
    if (dir != null) {
      final file = _file(dir, id);
      if (await file.exists()) await file.delete();
    }
    ThemeLibrary.remove(id);
  }
}
