import 'dart:convert';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:xpenc/core/l10n/l10n.dart';
import 'package:xpenc/core/money.dart';
import 'package:xpenc/core/platform/platform_features.dart';
import 'package:xpenc/core/theme/app_theme.dart';
import 'package:xpenc/data/database.dart';
import 'package:xpenc/data/providers.dart';
import 'package:xpenc/data/tables.dart';
import 'package:xpenc/features/data_export/backup_screen.dart';
import 'package:xpenc/features/onboarding/welcome/welcome_flow.dart';

/// The redesigned first run, walked page by page at a small phone's size:
/// nothing overflows, and what was picked is what's saved.
void main() {
  late AppDatabase db;

  setUp(() {
    db = AppDatabase(NativeDatabase.memory());
  });
  tearDown(() {
    PlatformFeatures.debugIsWeb = null;
    PlatformFeatures.debugIsIOS = null;
    return db.close();
  });

  Future<void> settle(WidgetTester tester, [int ms = 1600]) async {
    // Never pumpAndSettle: the scroll hint on page 1 doesn't stop.
    for (var i = 0; i < ms ~/ 50; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(tester.takeException(), isNull);
  }

  Future<void> real(WidgetTester tester) async {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 200)),
    );
    await settle(tester);
  }

  Future<void> open(
    WidgetTester tester, {
    Size size = const Size(360, 800),
  }) async {
    tester.platformDispatcher.localesTestValue = const [Locale('en', 'IN')];
    addTearDown(tester.platformDispatcher.clearLocalesTestValue);
    tester.view.physicalSize = size * 3;
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [dbProvider.overrideWithValue(db)],
        child: MaterialApp.router(
          theme: AppTheme.light,
          routerConfig: GoRouter(
            routes: [
              GoRoute(path: '/', builder: (_, _) => const WelcomeFlow()),
              GoRoute(
                path: '/dashboard',
                builder: (_, _) => const Scaffold(body: Text('dashboard')),
              ),
            ],
          ),
        ),
      ),
    );
    await real(tester);
  }

  Future<void> close(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(Duration.zero);
  }

  Future<void> tapOn(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder);
    await settle(tester, 200);
    await tester.tap(finder);
    await settle(tester);
  }

  final next = find.byKey(const Key('welcome-next'));
  final newHere = find.byKey(const Key('welcome-new'));

  Future<SettingRow> settings(WidgetTester tester) async =>
      (await tester.runAsync(() => db.getSettings()))!;

  testWidgets('Basic skips accounts and budgets', (tester) async {
    await open(tester);
    await tapOn(tester, newHere);
    await tapOn(tester, find.text('Basic'));
    await tapOn(tester, next); // theme
    expect(find.text('Pick your look'), findsOneWidget);
    await tapOn(tester, next); // region
    expect(find.text('India'), findsOneWidget);
    await tapOn(tester, next);
    expect(find.text("You're all set"), findsOneWidget);
    expect((await settings(tester)).onboarded, isFalse);

    await tapOn(tester, next);
    await real(tester);
    expect(find.text('dashboard'), findsOneWidget);
    final saved = await settings(tester);
    expect(saved.onboarded, isTrue);
    expect(saved.appMode, AppMode.basic);
    expect(saved.currencyCode, 'INR');
    expect(saved.countryCode, 'IN');
    expect(saved.rtaEnabled, isFalse);
    await close(tester);
  });

  testWidgets('Expert saves the accounts and budgets, envelopes on', (
    tester,
  ) async {
    await open(tester);
    await tapOn(tester, newHere);
    await tapOn(tester, find.text('Expert'));
    await tapOn(tester, next);
    await tapOn(tester, next);
    await tapOn(tester, next); // accounts

    final name = find.byKey(const Key('welcome-account-name'));
    final amount = find.byKey(const Key('welcome-account-amount'));
    await tester.enterText(name, 'Salary account');
    await tester.enterText(amount, '45,200.50');
    await tapOn(tester, find.byKey(const Key('welcome-account-add')));

    await tapOn(tester, find.text('Cash').first);
    await tester.enterText(amount, '300');
    await tapOn(tester, find.byKey(const Key('welcome-account-add')));

    await tapOn(tester, find.text('Credit card').first);
    await tester.enterText(name, 'Travel card');
    await tester.enterText(amount, '1000');
    // Not added by hand: Next keeps it.
    await tapOn(tester, next);

    expect(find.text('Set a monthly budget'), findsOneWidget);
    await real(tester);
    final food = find.byKey(const Key('welcome-budget-Food'));
    await tester.ensureVisible(food);
    await tester.enterText(food, '6000');
    await settle(tester);
    await tapOn(tester, next);
    await tapOn(tester, next);
    await real(tester);
    expect(find.text('dashboard'), findsOneWidget);

    final accounts = (await tester.runAsync(
      () => db.select(db.accounts).get(),
    ))!;
    expect(
      {for (final a in accounts) a.name: a.currentBalance},
      {
        // The Cash every ledger starts with, filled in rather than doubled.
        'Cash': const Money(30000),
        'Salary account': const Money(4520050),
        'Travel card': const Money(-100000),
      },
    );
    expect(accounts.every((a) => a.envelopeMode), isTrue);
    final budgets = (await tester.runAsync(() => db.watchBudgets().first))!;
    expect(budgets.single.amount, const Money(600000));
    final saved = await settings(tester);
    expect(saved.appMode, AppMode.pro);
    expect(saved.rtaEnabled, isTrue);
    await close(tester);
  });

  testWidgets('an account without a name holds Next; Skip leaves it out', (
    tester,
  ) async {
    await open(tester);
    await tapOn(tester, newHere);
    await tapOn(tester, next);
    await tapOn(tester, next);
    await tapOn(tester, next);
    await tester.enterText(
      find.byKey(const Key('welcome-account-amount')),
      '50',
    );
    await tapOn(tester, next);
    expect(find.text('Give the account a name.'), findsOneWidget);
    await tapOn(tester, find.text('Skip'));
    expect(find.text('Set a monthly budget'), findsOneWidget);
    await tapOn(tester, find.text('Skip'));
    await tapOn(tester, next);
    await real(tester);
    final accounts = (await tester.runAsync(
      () => db.select(db.accounts).get(),
    ))!;
    expect(accounts.single.name, 'Cash');
    expect((await settings(tester)).appMode, AppMode.medium);
    await close(tester);
  });

  testWidgets('an existing user lands on Backup & Restore, with a way back', (
    tester,
  ) async {
    await open(tester);
    await tapOn(tester, find.byKey(const Key('welcome-existing')));
    expect(find.byType(BackupScreen), findsOneWidget);

    await tester.pageBack();
    await settle(tester);
    expect(newHere, findsOneWidget);

    // What restoring a backup does: its settings are already set up.
    await tapOn(tester, find.byKey(const Key('welcome-existing')));
    await tester.runAsync(() => db.markOnboarded());
    await real(tester);
    expect(find.text('dashboard'), findsOneWidget);
    await close(tester);
  });

  for (final (name, web, ios) in [
    ('Android', false, false),
    ('iPhone', false, true),
    ('web', true, false),
  ]) {
    testWidgets('$name: every page opens, and Back walks them back', (
      tester,
    ) async {
      PlatformFeatures.debugIsWeb = web;
      PlatformFeatures.debugIsIOS = ios;
      await open(tester, size: const Size(320, 568));
      await tapOn(tester, newHere);
      for (var i = 0; i < 5; i++) {
        await tapOn(tester, next);
      }
      expect(find.text("You're all set"), findsOneWidget);
      // The system's own Back, not the arrow.
      for (var i = 0; i < 6; i++) {
        await tester.binding.handlePopRoute();
        await settle(tester);
      }
      expect(newHere, findsOneWidget);
      await close(tester);
    });
  }

  for (final code in ['hi', 'de', 'ja', 'ru']) {
    testWidgets('$code: every page is translated and fits a small phone', (
      tester,
    ) async {
      final table =
          (jsonDecode(File('assets/l10n/$code.json').readAsStringSync())
                  as Map<String, dynamic>)
              .cast<String, String>();
      L10n.debugUse(code, table);
      addTearDown(() => L10n.debugUse('en', const {}));
      await open(tester, size: const Size(320, 640));
      expect(find.text(table["I already use XPENC"]!), findsOneWidget);
      await tapOn(tester, newHere);
      for (final title in [
        'How do you want to track money?',
        'Pick your look',
        'Make it feel like home',
        'Where is your money?',
        'Set a monthly budget',
      ]) {
        expect(find.text(table[title]!), findsOneWidget);
        await tapOn(tester, next);
      }
      expect(find.text(table["You're all set"]!), findsOneWidget);
      await close(tester);
    });
  }

  testWidgets('the keyboard leaves the account form usable', (tester) async {
    await open(tester, size: const Size(360, 640));
    await tapOn(tester, newHere);
    for (var i = 0; i < 3; i++) {
      await tapOn(tester, next);
    }
    tester.view.viewInsets = const FakeViewPadding(bottom: 300 * 3);
    await settle(tester);
    final amount = find.byKey(const Key('welcome-account-amount'));
    await tester.ensureVisible(amount);
    await tester.enterText(amount, '20');
    await settle(tester);
    await close(tester);
  });

  testWidgets('the pages fit a desktop window', (tester) async {
    await open(tester, size: const Size(1280, 720));
    await tapOn(tester, newHere);
    for (var i = 0; i < 5; i++) {
      await tapOn(tester, next);
    }
    expect(find.text("You're all set"), findsOneWidget);
    await close(tester);
  });
}
