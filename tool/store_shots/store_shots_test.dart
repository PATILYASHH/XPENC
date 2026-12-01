// Renders the screens used for the Play Store / F-Droid screenshots, with the
// real fonts and the demo ledger, as plain phone-sized PNGs:
//
//   STORE_OUT=<dir> flutter test tool/store_shots/store_shots_test.dart --update-goldens
//   python tool/store_shots/compose.py <dir> fastlane/metadata/android/en-US/images/phoneScreenshots
//
// compose.py adds the headline and the phone frame. Lives outside test/ so
// CI's `flutter test` never runs it.

import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' show Variable;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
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
/// flutter_test has no system fonts, so name Roboto for both.
ThemeData _withFallback(ThemeData t) {
  final filled = t.filledButtonTheme.style;
  final label = filled?.textStyle?.resolve(const {});
  return t.copyWith(
    textTheme: t.textTheme.apply(fontFamilyFallback: const ['Roboto']),
    primaryTextTheme: t.primaryTextTheme.apply(
      fontFamilyFallback: const ['Roboto'],
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: filled?.copyWith(
        textStyle: WidgetStatePropertyAll(
          (label ?? const TextStyle()).copyWith(
            fontFamily: label?.fontFamily ?? 'Roboto',
            fontFamilyFallback: const ['Roboto'],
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

/// A 1080 × 2400 phone (360 × 800 dp at 3x) with a status bar and a gesture
/// bar's worth of inset.
const _size = Size(360, 800);
const _dpr = 3.0;
const _top = 32.0;
const _bottom = 16.0;

void main() {
  final out = Platform.environment['STORE_OUT'];
  final only = Platform.environment['STORE_ONLY'];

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
      tester.view.physicalSize = _size * _dpr;
      tester.view.devicePixelRatio = _dpr;
      tester.view.padding = const FakeViewPadding(
        top: _top * _dpr,
        bottom: _bottom * _dpr,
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
