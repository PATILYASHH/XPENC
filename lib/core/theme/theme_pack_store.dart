import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import '../platform/browser_files.dart';
import '../platform/platform_features.dart';
import 'theme_library.dart';
import 'theme_pack.dart';

/// Where imported themes live (GitHub #258): one `<id>.json` each in the
/// app's own support folder, next to the language and logo packs. Not in
/// backups: a backup carries a ledger, not a phone's look. XPENC web has no
/// folder, so there they are in the browser's localStorage.
abstract final class ThemePackStore {
  static bool get _web => PlatformFeatures.isWeb && debugDirectory == null;
  static const _webPrefix = 'xpenc.theme.';

  @visibleForTesting
  static Directory? debugDirectory;

  static Future<Directory> _dir() async {
    if (debugDirectory case final dir?) return dir;
    final base = await getApplicationSupportDirectory();
    return Directory('${base.path}${Platform.pathSeparator}themes');
  }

  static File _file(Directory dir, String id) =>
      File('${dir.path}${Platform.pathSeparator}$id.json');

  /// Reads every installed theme into [ThemeLibrary]. A damaged file is
  /// skipped, not fatal: the app then opens in Classic.
  static Future<void> loadAll() async {
    try {
      if (_web) {
        for (final name in browserFileNames(_webPrefix)) {
          _load(name, readBrowserFile(name) ?? '');
        }
        return;
      }
      final dir = await _dir();
      if (!await dir.exists()) return;
      await for (final entity in dir.list()) {
        if (entity is! File || !entity.path.endsWith('.json')) continue;
        String text;
        try {
          text = await entity.readAsString();
        } catch (_) {
          text = '';
        }
        _load(entity.path, text);
      }
    } catch (e) {
      debugPrint('Themes not read: $e');
    }
  }

  static void _load(String name, String text) {
    try {
      ThemeLibrary.add(ThemePack.decode(text));
    } catch (e) {
      debugPrint('Theme $name skipped: $e');
    }
  }

  /// Saves [pack] (replacing an older one with the same id) and makes it
  /// available at once.
  static Future<void> install(ThemePack pack) async {
    if (_web) {
      writeBrowserFile('$_webPrefix${pack.id}', pack.encode());
    } else {
      final dir = await _dir();
      await dir.create(recursive: true);
      await _file(dir, pack.id).writeAsString(pack.encode(), flush: true);
    }
    ThemeLibrary.add(pack);
  }

  static Future<void> remove(String id) async {
    if (_web) {
      deleteBrowserFile('$_webPrefix$id');
    } else {
      final file = _file(await _dir(), id);
      if (await file.exists()) await file.delete();
    }
    ThemeLibrary.remove(id);
  }
}
