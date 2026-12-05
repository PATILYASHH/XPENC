import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:xpenc/core/money.dart';
import 'package:xpenc/core/routing/app_router.dart';
import 'package:xpenc/core/theme/app_theme.dart';
import 'package:xpenc/core/theme/glass.dart';
import 'package:xpenc/core/theme/theme_preset.dart';
import 'package:xpenc/data/database.dart';
import 'package:xpenc/data/providers.dart';
import 'package:xpenc/data/tables.dart';
import 'package:xpenc/features/add_transaction/add_transaction_screen.dart';
import 'package:xpenc/features/quick_entry/type_it_screen.dart';

/// The ➕ in the real shell (GitHub #219): a tap opens Add, blank — or the
/// template sheet, for someone with templates; a double-tap opens Type it,
/// where the saved templates are too. (The mic on
/// it is voice_add_test.dart's; here the country is one voice add doesn't
/// cover, so there's no mic.)
void main() {
  Future<AppDatabase> seed({required bool withTemplate}) async {
    final db = AppDatabase(NativeDatabase.memory());
    await db.setShowBottomNavLabels(false);
    await db.setCountry('US');
    if (withTemplate) {
      final cash = (await db.watchAccounts().first)
          .firstWhere((a) => a.type == AccountType.cash)
          .id;
      final txId = await db.addTransaction(
        type: TxType.expense,
        amount: Money.fromRupees(99),
        accountId: cash,
        date: DateTime.now(),
      );
      await db.createTemplateFromTransaction(
        transactionId: txId,
        name: 'Snacks',
      );
    }
    return db;
  }

  for (final glass in [true, false]) {
    final style = glass ? 'Glass' : 'Classic';

    Future<void> pumpShell(WidgetTester tester, AppDatabase db) async {
      tester.view.physicalSize = const Size(1080, 2340);
      tester.view.devicePixelRatio = 3.0;
      tester.view.padding = const FakeViewPadding(top: 120);
      addTearDown(tester.view.reset);
      // The router outlives a test: start each one off the last one's page.
      appRouter.go('/dashboard');
      await tester.pumpWidget(
        ProviderScope(
          overrides: [dbProvider.overrideWithValue(db)],
          child: MaterialApp.router(
            theme: glass
                ? AppTheme.of(
                    GlassBackdrop.black.palette,
                    ThemeStyle.glass.shape,
                    backdrop: GlassBackdrop.black,
                  )
                : AppTheme.light,
            routerConfig: appRouter,
          ),
        ),
      );
      appRouter.go('/dashboard');
      await settle(tester);
    }

    Finder addButton() => glass
        ? find.byWidgetPredicate(
            (w) => w is GlassButton && w.semanticLabel == 'Add',
          )
        : find.byIcon(Icons.add_rounded);

    Future<void> doubleTap(WidgetTester tester) async {
      await tester.tap(addButton());
      await tester.pump(const Duration(milliseconds: 80));
      await tester.tap(addButton());
      await settle(tester);
    }

    testWidgets('$style: with no templates, one tap on ➕ opens Add', (
      tester,
    ) async {
      final db = (await tester.runAsync(() => seed(withTemplate: false)))!;
      addTearDown(db.close);
      await pumpShell(tester, db);

      await tester.tap(addButton());
      await settle(tester);
      final screen = tester.widget<AddTransactionScreen>(
        find.byType(AddTransactionScreen),
      );
      expect(screen.templateId, isNull);
      expect(find.byKey(const Key('add-choice-type-it')), findsNothing);
      expect(find.byType(TypeItScreen), findsNothing);
      expect(tester.takeException(), isNull);
      await unmount(tester);
    });

    testWidgets('$style: with templates, one tap on ➕ offers them first', (
      tester,
    ) async {
      final db = (await tester.runAsync(() => seed(withTemplate: true)))!;
      addTearDown(db.close);
      await pumpShell(tester, db);

      await tester.tap(addButton());
      await settle(tester);
      expect(find.byKey(const Key('add-choice-type-it')), findsOneWidget);
      expect(find.text('Start from scratch'), findsOneWidget);
      expect(find.byType(AddTransactionScreen), findsNothing);

      await tester.tap(find.textContaining('Snacks'));
      await settle(tester);
      final screen = tester.widget<AddTransactionScreen>(
        find.byType(AddTransactionScreen),
      );
      expect(screen.templateId, isNotNull);
      expect(tester.takeException(), isNull);
      await unmount(tester);
    });

    testWidgets('$style: a double-tap opens Type it, keyboard first', (
      tester,
    ) async {
      final db = (await tester.runAsync(() => seed(withTemplate: false)))!;
      addTearDown(db.close);
      await pumpShell(tester, db);

      await doubleTap(tester);
      expect(find.byType(TypeItScreen), findsOneWidget);
      expect(find.byType(AddTransactionScreen), findsNothing);
      // Outside voice add's countries: a keyboard, no mic.
      expect(find.byKey(const Key('type-it-mic')), findsNothing);
      expect(find.text('TEMPLATES'), findsNothing);
      expect(tester.takeException(), isNull);
      await unmount(tester);
    });

    testWidgets('$style: a template on Type it opens Add filled in from it', (
      tester,
    ) async {
      final db = (await tester.runAsync(() => seed(withTemplate: true)))!;
      addTearDown(db.close);
      await pumpShell(tester, db);

      await doubleTap(tester);
      expect(find.text('TEMPLATES'), findsOneWidget);
      await tester.tap(find.textContaining('Snacks'));
      await settle(tester);
      final screen = tester.widget<AddTransactionScreen>(
        find.byType(AddTransactionScreen),
      );
      expect(screen.templateId, isNotNull);
      // In Type it's place: Back goes to where the ➕ was.
      expect(find.byType(TypeItScreen), findsNothing);
      expect(tester.takeException(), isNull);
      await unmount(tester);
    });

    testWidgets('$style: typing hides the templates, the preview takes over', (
      tester,
    ) async {
      final db = (await tester.runAsync(() => seed(withTemplate: true)))!;
      addTearDown(db.close);
      await pumpShell(tester, db);

      await doubleTap(tester);
      await tester.enterText(find.byKey(const Key('type-it-field')), '34 tea');
      await settle(tester);
      expect(find.text('TEMPLATES'), findsNothing);
      expect(find.byKey(const Key('type-it-preview')), findsOneWidget);
      await unmount(tester);
    });

    testWidgets('$style: holding a template offers to edit it', (tester) async {
      final db = (await tester.runAsync(() => seed(withTemplate: true)))!;
      addTearDown(db.close);
      await pumpShell(tester, db);

      await doubleTap(tester);
      await tester.longPress(find.textContaining('Snacks'));
      await settle(tester);
      await tester.tap(find.text('Edit template'));
      await settle(tester);
      final screen = tester.widget<AddTransactionScreen>(
        find.byType(AddTransactionScreen),
      );
      expect(screen.editTemplateId, isNotNull);
      expect(tester.takeException(), isNull);
      await unmount(tester);
    });
  }
}

Future<void> settle(WidgetTester tester) async {
  for (var i = 0; i < 8; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 60)),
    );
    await tester.pump(const Duration(milliseconds: 120));
  }
}

Future<void> unmount(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pump(const Duration(seconds: 1));
}
