import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import '../platform/platform_features.dart';
import 'icon_pack.dart';
import 'logo_library.dart';

/// Where imported logo packs live (GitHub #244): one `<id>.json` each in
/// the app's own support folder, next to the language packs. Not in
/// backups — a pack is how the phone draws things, not the person's money;
/// a restored account whose pack isn't here shows a letter badge until the
/// pack is added again. Not on XPENC web, which has no folder to keep them.
abstract final class IconPackStore {
  static bool get supported => !PlatformFeatures.isWeb;

  @visibleForTesting
  static Directory? debugDirectory;

  static Future<Directory?> _dir() async {
    if (debugDirectory != null) return debugDirectory;
    if (!supported) return null;
    final base = await getApplicationSupportDirectory();
    return Directory('${base.path}${Platform.pathSeparator}icon_packs');
  }

  static File _file(Directory dir, String id) =>
      File('${dir.path}${Platform.pathSeparator}$id.json');

  /// Reads every installed pack into [LogoLibrary]. A damaged file is
  /// skipped, not fatal.
  static Future<void> loadAll() async {
    try {
      final dir = await _dir();
      if (dir == null || !await dir.exists()) return;
      await for (final entity in dir.list()) {
        if (entity is! File || !entity.path.endsWith('.json')) continue;
        try {
          LogoLibrary.add(IconPack.decode(await entity.readAsString()));
        } catch (e) {
          debugPrint('Logo pack ${entity.path} skipped: $e');
        }
      }
    } catch (e) {
      debugPrint('Logo packs not read: $e');
    }
  }

  /// Saves [pack] (replacing an older one with the same id) and makes its
  /// logos available at once.
  static Future<void> install(IconPack pack) async {
    final dir = await _dir();
    if (dir == null) throw UnsupportedError('No logo packs here');
    await dir.create(recursive: true);
    await _file(dir, pack.id).writeAsString(pack.encode(), flush: true);
    LogoLibrary.add(pack);
  }

  static Future<void> remove(String id) async {
    final dir = await _dir();
    if (dir != null) {
      final file = _file(dir, id);
      if (await file.exists()) await file.delete();
    }
    LogoLibrary.remove(id);
  }
}
