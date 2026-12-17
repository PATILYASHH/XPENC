import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:xpenc/core/money.dart';
import 'package:xpenc/core/routing/app_router.dart';
import 'package:xpenc/core/theme/app_theme.dart';
import 'package:xpenc/core/theme/glass.dart';
import 'package:xpenc/core/theme/theme_preset.dart';
import 'package:xpenc/core/widgets/app_surfaces.dart';
import 'package:xpenc/core/widgets/nav_bar_inset.dart';
import 'package:xpenc/data/database.dart';
import 'package:xpenc/data/providers.dart';
import 'package:xpenc/data/tables.dart';

/// Ice's top bar: each action a ball of its own, no title, and tabs scroll
/// under it to the top of the screen while it stays as it is.
void main() {
  testWidgets('each button is its own ball, and scrolling changes nothing', (
    tester,
  ) async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    await tester.runAsync(() async {
      final cash = (await db.watchAccounts().first)
          .firstWhere((a) => a.type == AccountType.cash)
          .id;
      // As picking Glass does: the tab bar shows icons only.
      await db.setShowBottomNavLabels(false);
      final cat = (await db.watchCategories(CategoryKind.expense).first).first;
      for (var i = 0; i < 20; i++) {
        await db.addTransaction(
          type: TxType.expense,
          amount: Money.fromRupees(100 + i),
          accountId: cash,
          categoryId: cat.id,
          date: DateTime.now().subtract(Duration(hours: i)),
        );
      }
    });
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 3.0;
    tester.view.padding = const FakeViewPadding(top: 120);
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [dbProvider.overrideWithValue(db)],
        child: MaterialApp.router(
          theme: AppTheme.of(
            GlassBackdrop.black.palette,
            ThemeStyle.glass.shape,
            backdrop: GlassBackdrop.black,
          ),
          routerConfig: appRouter,
        ),
      ),
    );
    appRouter.go('/transactions');
    Future<void> settle() async {
      for (var i = 0; i < 6; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 60)),
        );
        await tester.pump(const Duration(milliseconds: 120));
      }
    }

    await settle();

    // No title; a screen reader still hears which tab it is.
    expect(find.text('Transactions'), findsNothing);
    expect(find.bySemanticsLabel('Transactions'), findsWidgets);
    Rect ball(String tooltip) => tester.getRect(
      find
          .descendant(
            of: find.byWidgetPredicate(
              (w) => w is GlassButton && w.tooltip == tooltip,
            ),
            matching: find.byType(LiquidGlass),
          )
          .first,
    );
    List<Rect> balls() => [
      for (final t in ['Filters', 'Search', 'Review Inbox']) ball(t),
    ];
    final rest = balls();
    for (final b in rest) {
      expect(b.width, b.height);
    }
    expect(rest[0].right, lessThan(rest[1].left));
    expect(rest[1].right, lessThan(rest[2].left));

    // The tab reaches the top of the screen under the bar.
    expect(find.byType(TopBarInsetSliver), findsOneWidget);
    expect(tester.getTopLeft(find.byType(CustomScrollView).first).dy, 0);

    await tester.drag(
      find.byType(CustomScrollView).first,
      const Offset(0, -400),
    );
    await settle();
    expect(balls(), rest);
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('the month button turns the tab bar into the month picker, '
      'and picking a month folds it back', (tester) async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    await tester.runAsync(() => db.setShowBottomNavLabels(false));
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 3.0;
    tester.view.padding = const FakeViewPadding(top: 120);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [dbProvider.overrideWithValue(db)],
        child: MaterialApp.router(
          theme: AppTheme.of(
            GlassBackdrop.black.palette,
            ThemeStyle.glass.shape,
            backdrop: GlassBackdrop.black,
          ),
          routerConfig: appRouter,
        ),
      ),
    );
    appRouter.go('/dashboard');
    Future<void> settle() async {
      for (var i = 0; i < 6; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 60)),
        );
        await tester.pump(const Duration(milliseconds: 120));
      }
    }

    await settle();
    final now = DateTime.now();
    await tester.tap(find.byTooltip('Change month'));
    await settle();
    // The tab bar is now the picker: the year, and the months.
    // …beside the one on the month button.
    expect(find.text('${now.year}'), findsNWidgets(2));
    expect(find.text('Jan'), findsOneWidget);

    final container = ProviderScope.containerOf(
      tester.element(find.text('Jan')),
    );
    final pick = DateTime(now.year, 1);
    await tester.tap(find.text('Jan'));
    await settle();
    // January may be after the budget cycle's current month only in a
    // pathological clock; otherwise it is selected and the bar folds back.
    if (!pick.isAfter(now)) {
      expect(container.read(selectedMonthProvider), pick);
    }
    // (The month button now reads Jan itself.)
    expect(find.text('Feb'), findsNothing);

    // Open again, then switch tab: the bar comes back without error.
    await tester.tap(find.byTooltip('Change month'));
    await settle();
    appRouter.go('/transactions');
    await settle();
    expect(find.text('Feb'), findsNothing);
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('Persons: the switch sits right under the bar, the pages '
      'scroll up under both, and New group sits above the tab bar', (
    tester,
  ) async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    late int cash;
    await tester.runAsync(() async {
      await db.setShowBottomNavLabels(false);
      cash = (await db.watchAccounts().first)
          .firstWhere((a) => a.type == AccountType.cash)
          .id;
      for (var i = 0; i < 10; i++) {
        final id = await db.addPerson('Person $i');
        await db.addPersonEntry(
          personId: id,
          accountId: cash,
          direction: i.isEven ? PersonDirection.theyOwe : PersonDirection.iOwe,
          amount: Money.fromRupees(300 + i * 275),
          date: DateTime.now().subtract(Duration(hours: i + 1)),
        );
      }
    });
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 3.0;
    tester.view.padding = const FakeViewPadding(top: 120, bottom: 60);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [dbProvider.overrideWithValue(db)],
        child: MaterialApp.router(
          theme: AppTheme.of(
            GlassBackdrop.black.palette,
            ThemeStyle.glass.shape,
            backdrop: GlassBackdrop.black,
          ),
          routerConfig: appRouter,
        ),
      ),
    );
    Future<void> settle() async {
      for (var i = 0; i < 6; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 60)),
        );
        await tester.pump(const Duration(milliseconds: 120));
      }
    }

    appRouter.go('/dashboard');
    await settle();
    appRouter.go('/persons');
    await settle();
    // Dashboard, kept built offstage, reflows as its data changes.
    final cat = await tester.runAsync(
      () async => (await db.watchCategories(CategoryKind.expense).first).first,
    );
    await tester.runAsync(
      () => db.addTransaction(
        type: TxType.expense,
        amount: Money.fromRupees(99),
        accountId: cash,
        categoryId: cat!.id,
        date: DateTime.now(),
      ),
    );
    await settle();

    final ball = tester.getRect(find.byTooltip('Settled'));
    final tabSwitch = tester.getRect(find.byType(GlassTabSwitch));
    expect(tabSwitch.top - ball.bottom, inInclusiveRange(0, 14));
    // The pages start at the top of the screen, under the bar and switch.
    expect(tester.getTopLeft(find.byType(TabBarView)).dy, 0);
    // Largest balance first.
    final firstCard = find.text('Person 9');
    expect(tester.getRect(firstCard).top, greaterThan(tabSwitch.bottom));
    await tester.drag(
      find.byType(CustomScrollView).first,
      const Offset(0, -300),
    );
    await settle();
    expect(tester.getRect(firstCard).top, lessThan(tabSwitch.bottom));

    await tester.tap(find.text('Group'));
    await settle();
    final add = find.byWidgetPredicate(
      (w) => w is GlassButton && w.semanticLabel == 'Add',
    );
    expect(
      tester.getRect(find.byTooltip('New group')).bottom,
      lessThan(tester.getRect(add).top),
    );
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 1));
  });
}
