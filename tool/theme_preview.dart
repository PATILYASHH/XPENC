// XPENC web wearing a theme that is being designed: follows every save of
// its file. Started by tool/themes/preview.sh. Opens with a demo ledger, so
// there is something to look at.
import 'dart:async';
import 'dart:js_interop';

import 'package:flutter/material.dart';
import 'package:xpenc/core/theme/theme_library.dart';
import 'package:xpenc/core/theme/theme_pack.dart';
import 'package:xpenc/core/theme/theme_preset.dart';
import 'package:xpenc/data/database.dart';
import 'package:xpenc/main.dart' as xpenc;

import 'demo_seed/demo_ledger.dart';

const _url = String.fromEnvironment('THEME_URL');

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  var last = await _fetch(_url);
  try {
    await _wear(ThemePack.decode(last));
  } catch (e) {
    // Still open the app: the next save may well be fine.
    debugPrint('Theme not loaded: $e');
  }

  await xpenc.main();

  Timer.periodic(const Duration(seconds: 1), (_) async {
    try {
      final text = await _fetch(_url);
      if (text == last) return;
      last = text;
      final pack = ThemePack.decode(text);
      ThemeLibrary.add(pack);
      debugPrint('Theme reloaded, ${pack.dropped} parts dropped');
    } catch (e) {
      debugPrint('Theme not loaded: $e');
    }
  });
}

Future<void> _wear(ThemePack pack) async {
  ThemeLibrary.add(pack);
  final db = AppDatabase();
  final settings = await db.getSettings();
  if (!settings.onboarded) {
    await seedDemoLedger(db, theme: 'pack.${pack.id}', now: DateTime.now());
  } else {
    // Keeps light or dark as it was picked.
    final now = ThemeChoice.parse(settings.themeName);
    await db.setThemeName(now.withPack(pack).storageName);
  }
  // Icons only on Ice's tab bar, as when it's picked in the app.
  if (ThemeChoice.ofPack(pack, ThemeMode.system).style == ThemeStyle.glass) {
    await db.setShowBottomNavLabels(false);
  }
  await db.close();
}

Future<String> _fetch(String url) async {
  final now = DateTime.now().millisecondsSinceEpoch;
  final response = await _jsFetch('$url?t=$now').toDart;
  return (await response.text().toDart).toDart;
}

@JS('fetch')
external JSPromise<_Response> _jsFetch(String url);

extension type _Response._(JSObject _) implements JSObject {
  external JSPromise<JSString> text();
}
