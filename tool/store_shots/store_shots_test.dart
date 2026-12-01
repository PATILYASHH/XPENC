// Renders the screens used for the Play Store / F-Droid screenshots, with the
// real fonts and the demo ledger, as plain phone-sized PNGs:
//
//   STORE_OUT=<dir> flutter test tool/store_shots/store_shots_test.dart --update-goldens
//   python tool/store_shots/compose.py <dir> fastlane/metadata/android/en-US/images/phoneScreenshots
//
// STORE_DEVICE=tablet, fold_square or fold_wide renders the same screens at
// a tablet's or an unfolded foldable's size instead (see [_devices]);
// compose.py's docstring says which render dir goes to which Play section.
// compose.py adds the headline and the device frame. Lives outside test/ so
// CI's `flutter test` never runs it.

import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' show Variable;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:xpenc/core/layout/desktop.dart';
import 'package:xpenc/core/routing/app_router.dart';
import 'package:xpenc/core/theme/app_theme.dart';
import 'package:xpenc/core/theme/theme_preset.dart';
import 'package:xpenc/data/database.dart';
import 'package:xpenc/data/providers.dart';

import '../demo_seed/demo_ledger.dart';

Future<void> _loadFonts() async {
  final manifest =
      jsonDecode(await rootBundle.loadString('FontManifest.json'))
          as List<dynamic>;
  for (final entry in manifest.cast<Map<String, dynamic>>()) {
    final loader = FontLoader(entry['family'] as String);
    for (final font in (entry['fonts'] as List).cast<Map<String, dynamic>>()) {
      loader.addFont(rootBundle.load(font['asset'] as String));
    }
    await loader.load();
  }
  // Classic uses the phone's own font, Roboto on most Android phones, which
  // flutter_test doesn't have: take it from the SDK's material_fonts
  // (flutter_tester sits in bin/cache/artifacts/engine/<platform>/).
  final fonts = Directory(
    '${File(Platform.resolvedExecutable).parent.parent.parent.path}'
    '/material_fonts',
  );
  final roboto = FontLoader('Roboto');
  for (final f in fonts.listSync().whereType<File>()) {
    final name = f.uri.pathSegments.last;
    if (name.startsWith('roboto-') && !name.contains('italic')) {
      roboto.addFont(Future.value(ByteData.sublistView(f.readAsBytesSync())));
    }
  }
  await roboto.load();
}

/// On a phone the system font fills in glyphs a bundled font lacks (Sora has
/// no ₹), and a style with no family (FilledButton's) is the system font;
/// flutter_test has no system fonts, so name Roboto for both. The SDK's
/// Roboto has no arrows (a transfer's "Bank → Cash"), so Inter backs it up.
const _fallback = ['Roboto', 'Inter'];

ThemeData _withFallback(ThemeData t) {
  final filled = t.filledButtonTheme.style;
  final label = filled?.textStyle?.resolve(const {});
  return t.copyWith(
    textTheme: t.textTheme.apply(fontFamilyFallback: _fallback),
    primaryTextTheme: t.primaryTextTheme.apply(fontFamilyFallback: _fallback),
    filledButtonTheme: FilledButtonThemeData(
      style: filled?.copyWith(
        textStyle: WidgetStatePropertyAll(
          (label ?? const TextStyle()).copyWith(
            fontFamily: label?.fontFamily ?? 'Roboto',
            fontFamilyFallback: _fallback,
          ),
        ),
      ),
    ),
  );
}

/// Real banks, shops and brands in the demo ledger, and what the store
/// screenshots say instead: a store listing mustn't look like it speaks for
/// a bank. Longest first, so "HDFC Salary" goes before "HDFC Bank".
const _brands = {
  'State Bank of India': 'Tara Bank',
  'ICICI Credit Card': 'Credit Card',
  'HP Petrol Pump': 'City Fuels',
  'HDFC Salary': 'Salary Account',
  'HDFC Debit': 'Debit Card',
  'SBI Savings': 'Savings Account',
  'Paytm Wallet': 'Wallet',
  'HDFC Bank': 'Neelam Bank',
  'ICICI Bank': 'Neelam Bank',
  'MacBook': 'laptop',
  'MSEDCL': 'Power Board',
};

/// Every text column of every table, with [_brands] swapped out.
Future<void> _scrubBrands(AppDatabase db) async {
  final tables = await db
      .customSelect(
        "SELECT name FROM sqlite_master WHERE type = 'table' "
        "AND name NOT LIKE 'sqlite_%'",
      )
      .get();
  for (final t in tables) {
    final table = t.read<String>('name');
    final columns = await db.customSelect('PRAGMA table_info("$table")').get();
    for (final c in columns) {
      if (c.read<String>('type').toUpperCase() != 'TEXT') continue;
      final column = c.read<String>('name');
      for (final e in _brands.entries) {
        await db.customUpdate(
          'UPDATE "$table" SET "$column" = REPLACE("$column", ?, ?) '
          'WHERE "$column" LIKE ?',
          variables: [
            Variable.withString(e.key),
            Variable.withString(e.value),
            Variable.withString('%${e.key}%'),
          ],
        );
      }
    }
  }
}

/// The screens STORE_DEVICE can render at: pixels, pixel ratio, and the
/// status bar and gesture bar insets in dp. Play's tablet and foldable
/// sections want these exact pixel sizes, so they're given in pixels.
const _devices = {
  // 360 × 800 dp, a common Android phone.
  'phone': (px: Size(1080, 2400), dpr: 3.0, top: 32.0, bottom: 16.0),
  // 800 × 1280 dp: a 10-inch tablet held upright. Play takes 1600 × 2560
  // for both its 7-inch and 10-inch sections. Upright, not on its side:
  // landscape puts the dashboard in columns, where the long accounts list
  // beside Total money leaves a hole under it.
  'tablet': (px: Size(1600, 2560), dpr: 2.0, top: 24.0, bottom: 16.0),
  // An unfolded foldable, upright (about 752 dp square) and on its side
  // (960 × 720 dp): Play's foldable 1:1 and 4:3 inner-screen shots.
  'fold_square': (px: Size(2106, 2106), dpr: 2.8, top: 28.0, bottom: 16.0),
  'fold_wide': (px: Size(2688, 2016), dpr: 2.8, top: 28.0, bottom: 16.0),
};

void main() {
  final out = Platform.environment['STORE_OUT'];
  final only = Platform.environment['STORE_ONLY'];
  final device = _devices[Platform.environment['STORE_DEVICE'] ?? 'phone']!;

  setUpAll(_loadFonts);

  Future<void> settle(WidgetTester tester, [int rounds = 10]) async {
    for (var i = 0; i < rounds; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 60)),
      );
      await tester.pump(const Duration(milliseconds: 120));
    }
  }

  /// [theme] is a stored theme name, as Settings → Appearance writes it.
  void shot(
    String name,
    String location, {
    String theme = 'classic:light',
    Future<void> Function(WidgetTester tester)? act,
  }) {
    testWidgets(name, (tester) async {
      if (out == null || (only != null && !name.contains(only))) {
        markTestSkipped('Set STORE_OUT to render.');
        return;
      }
      final db = AppDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      await tester.runAsync(() async {
        await seedDemoLedger(db, theme: theme, now: DateTime.now());
        await _scrubBrands(db);
        await db.setShowBottomNavLabels(true);
      });
      tester.view.physicalSize = device.px;
      tester.view.devicePixelRatio = device.dpr;
      tester.view.padding = FakeViewPadding(
        top: device.top * device.dpr,
        bottom: device.bottom * device.dpr,
      );
      addTearDown(tester.view.reset);

      final choice = ThemeChoice.parse(theme);
      final backdrop = choice.style.shape.isGlass
          ? ThemeChoice.glassBackdrop
          : null;
      ThemeData themeFor(Brightness b) => _withFallback(
        AppTheme.of(
          backdrop?.palette ??
              (b == Brightness.light
                  ? choice.style.lightPalette
                  : choice.style.darkPalette),
          choice.style.shape,
          backdrop: backdrop,
        ),
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [dbProvider.overrideWithValue(db)],
          child: MaterialApp.router(
            debugShowCheckedModeBanner: false,
            theme: themeFor(Brightness.light),
            darkTheme: themeFor(Brightness.dark),
            themeMode: choice.effectiveMode,
            routerConfig: appRouter,
            // As app.dart does: picks the phone, tablet or PC layout.
            builder: (context, child) => DesktopFrame(child: child!),
          ),
        ),
      );
      appRouter.go(location);
      await settle(tester);
      if (act != null) {
        await act(tester);
        await settle(tester);
      }
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile(Uri.file('$out/$name.png')),
      );
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(seconds: 1));
    });
  }

  shot('dashboard', '/dashboard');
  shot(
    'type_it',
    '/type',
    act: (tester) async {
      await tester.enterText(find.byType(TextField).first, '340 groceries');
    },
  );
  shot('transactions', '/transactions');
  shot('total_money', '/total-money');
  shot('persons', '/persons');
  shot('calendar', '/calendar');
  shot('stats', '/stats');
  shot('theme_noir', '/dashboard', theme: 'noir:light');
  shot('theme_glass', '/dashboard', theme: 'glass');
}
