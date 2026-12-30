import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:xpenc/core/money.dart';
import 'package:xpenc/core/theme/app_theme.dart';
import 'package:xpenc/data/database.dart';
import 'package:xpenc/data/multi_budgets_db.dart';
import 'package:xpenc/data/providers.dart';
import 'package:xpenc/data/tables.dart';
import 'package:xpenc/features/budgets/multi_budget_detail_screen.dart';
import 'package:xpenc/features/budgets/multi_budget_editor_screen.dart';
import 'package:xpenc/features/budgets/multi_budget_section.dart';

/// Budgets over several categories (GitHub #229).
void main() {
  late AppDatabase db;
  setUp(() => db = AppDatabase(NativeDatabase.memory()));
  tearDown(() => db.close());

  Future<int> cat(String name, {int? parentId}) => db.addCategory(
    name: name,
    kind: CategoryKind.expense,
    colorValue: 0xFF000000,
    iconKey: 'other',
    parentId: parentId,
  );
  Future<int> spend(int categoryId, int rupees, {DateTime? on}) async =>
      db.addTransaction(
        type: TxType.expense,
        amount: Money.fromRupees(rupees),
        accountId: (await db.watchAccounts().first).first.id,
        categoryId: categoryId,
        date: on ?? DateTime.now(),
      );
  Future<int> save(Set<int> ids, {int? id, DateTime? from, DateTime? to}) =>
      db.saveMultiBudget(
        id: id,
        name: 'Home',
        amount: Money.fromRupees(1000),
        categoryIds: ids,
        iconKey: 'other',
        colorValue: 0xFF000000,
        startDate: from,
        endDate: to,
      );
  Future<MultiBudget> only() async =>
      (await db.watchMultiBudgets().first).single;

  Future<MultiBudgetProgress> progress(
    ProviderContainer c,
    bool Function(MultiBudgetProgress) until,
  ) async {
    for (var i = 0; i < 100; i++) {
      final p = c.read(multiBudgetProgressProvider).firstOrNull;
      if (p != null && until(p)) return p;
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    fail('never settled: ${c.read(multiBudgetProgressProvider)}');
  }

  ProviderContainer container() {
    final c = ProviderContainer(
      overrides: [dbProvider.overrideWithValue(db)],
    );
    addTearDown(c.dispose);
    c.listen(multiBudgetProgressProvider, (_, _) {});
    return c;
  }

  test('adds main categories and their subcategories, each once', () async {
    final food = await cat('Meals');
    final lunch = await cat('Lunch', parentId: food);
    final bills = await cat('Utilities');
    final other = await cat('Elsewhere');
    await spend(food, 100);
    await spend(lunch, 50);
    await spend(bills, 200);
    await spend(other, 999);
    final id = await save({food, lunch, bills});
    expect((await only()).categoryIds, {food, bills});

    final c = container();
    c.listen(multiBudgetTransactionsProvider(id), (_, _) {});
    final p = await progress(c, (p) => p.spent.isPositive);
    expect(p.spent, Money.fromRupees(350));
    expect(p.fraction, 0.35);
    for (var i = 0; i < 50; i++) {
      if (c.read(multiBudgetTransactionsProvider(id)).length == 3) break;
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    final lines = c.read(multiBudgetTransactionsProvider(id));
    expect(
      lines.fold(const Money.zero(), (Money a, t) => a + t.amount),
      p.spent,
    );
  });

  test('with dates, counts the first and last day and nothing outside', () async {
    final food = await cat('Meals');
    await spend(food, 1, on: DateTime(2026, 3, 9, 23, 59));
    await spend(food, 10, on: DateTime(2026, 3, 10));
    await spend(food, 20, on: DateTime(2026, 3, 12, 23, 59));
    await spend(food, 2, on: DateTime(2026, 3, 13));
    await save({food}, from: DateTime(2026, 3, 10), to: DateTime(2026, 3, 12));
    final p = await progress(container(), (p) => p.spent.isPositive);
    expect(p.spent, Money.fromRupees(30));
  });

  test('refuses what makes no sense', () async {
    final food = await cat('Meals');
    final income = (await db.watchCategories(CategoryKind.income).first).first;
    await expectLater(save({}), throwsArgumentError);
    await expectLater(save({income.id}), throwsArgumentError);
    await expectLater(
      save({food}, from: DateTime(2026, 3, 2), to: DateTime(2026, 3)),
      throwsArgumentError,
    );
    await expectLater(save({food}, id: 99), throwsArgumentError);
    expect(await db.watchMultiBudgets().first, isEmpty);
  });

  test('merging or deleting a category keeps the budget', () async {
    final a = await cat('A'), b = await cat('B'), c = await cat('C');
    await save({a, b, c});
    await db.mergeCategory(fromId: a, intoId: b);
    expect((await only()).categoryIds, {b, c});
    await db.deleteCategory(c);
    expect((await only()).categoryIds, {b});
  });

  test('survives a backup and restore', () async {
    final food = await cat('Meals'), bills = await cat('Utilities');
    await save({food, bills});
    final backup = await db.exportAll();
    final other = AppDatabase(NativeDatabase.memory());
    addTearDown(other.close);
    await other.importAll(backup);
    final restored = (await other.watchMultiBudgets().first).single;
    expect(restored.budget.name, 'Home');
    expect(restored.categoryIds, {food, bills});
  });

  test('a ledger from before them upgrades, its budgets untouched', () async {
    final dir = Directory.systemTemp.createTempSync('xpenc_multi_');
    addTearDown(() => dir.deleteSync(recursive: true));
    final file = File('${dir.path}/v112.sqlite');
    final old = AppDatabase(NativeDatabase(file));
    final food = (await old.watchCategories(CategoryKind.expense).first).first;
    await old.upsertBudget(
      categoryId: food.id,
      amount: Money.fromRupees(500),
    );
    await old.customStatement('DROP TABLE multi_budget_categories');
    await old.customStatement('DROP TABLE multi_budgets');
    await old.customStatement('PRAGMA user_version = 112');
    await old.close();

    final upgraded = AppDatabase(NativeDatabase(file));
    addTearDown(upgraded.close);
    expect(
      (await upgraded.watchBudgets().first).single.amount,
      Money.fromRupees(500),
    );
    await upgraded.saveMultiBudget(
      name: 'Home',
      amount: Money.fromRupees(1),
      categoryIds: {food.id},
      iconKey: 'other',
      colorValue: 0xFF000000,
    );
    expect(await upgraded.watchMultiBudgets().first, hasLength(1));
  });

  test('a budget from 1.6.8 upgrades with its total and no limits', () async {
    final dir = Directory.systemTemp.createTempSync('xpenc_multi_');
    addTearDown(() => dir.deleteSync(recursive: true));
    final file = File('${dir.path}/v120.sqlite');
    final old = AppDatabase(NativeDatabase(file));
    final food = (await old.watchCategories(CategoryKind.expense).first).first;
    await old.saveMultiBudget(
      name: 'Home',
      amount: Money.fromRupees(900),
      categoryIds: {food.id},
      iconKey: 'other',
      colorValue: 0xFF000000,
    );
    await old.customStatement(
      'ALTER TABLE multi_budgets DROP COLUMN renews_monthly',
    );
    await old.customStatement(
      'ALTER TABLE multi_budget_categories DROP COLUMN amount',
    );
    await old.customStatement('PRAGMA user_version = 120');
    await old.close();

    final upgraded = AppDatabase(NativeDatabase(file));
    addTearDown(upgraded.close);
    final b = (await upgraded.watchMultiBudgets().first).single;
    expect(b.budget.amount, Money.fromRupees(900));
    expect(b.budget.renewsMonthly, isFalse);
    expect(b.categoryIds, {food.id});
    expect(b.limits, isEmpty);
    expect(b.totalIsSum, isFalse);
  });

  Future<int> plan(Map<int, int> rupees, {Money? total, int year = 2027}) =>
      db.saveMultiBudget(
        name: '$year',
        amount: total,
        categoryIds: {...rupees.keys},
        limits: {
          for (final e in rupees.entries) e.key: Money.fromRupees(e.value),
        },
        iconKey: 'other',
        colorValue: 0xFF000000,
        startDate: DateTime(year),
        endDate: DateTime(year, 12, 31),
        renewsMonthly: true,
      );

  test('limits of its own: the total is their sum, and the category budgets '
      'stay as they are', () async {
    final food = await cat('Meals'), bills = await cat('Utilities');
    await db.upsertBudget(categoryId: food, amount: Money.fromRupees(500));
    await plan({food: 800, bills: 200});
    final b = await only();
    expect(b.budget.amount, Money.fromRupees(1000));
    expect(b.totalIsSum, isTrue);
    expect(b.limits[food], Money.fromRupees(800));
    final category = (await db.watchBudgets().first).single;
    expect(category.categoryId, food);
    expect(category.amount, Money.fromRupees(500));

    await expectLater(
      plan({food: 800}, total: Money.fromRupees(700)),
      throwsArgumentError,
    );
    await expectLater(
      db.saveMultiBudget(
        name: 'Half',
        amount: null,
        categoryIds: {food, bills},
        limits: {food: Money.fromRupees(1)},
        iconKey: 'other',
        colorValue: 0,
      ),
      throwsArgumentError,
    );
  });

  test('a year counts one month at a time, and stays inside its dates', () async {
    await plan({await cat('Meals'): 100});
    final b = (await only()).budget;
    ({DateTime start, DateTime end}) at(int y, int m, [int startDay = 1]) =>
        b.windowFor(DateTime(y, m), startDay);
    expect(at(2027, 3).start, DateTime(2027, 3));
    expect(at(2027, 3).end.day, 31);
    // Looked at the month before: its first month, not spending from now.
    expect(at(2026, 12).start, DateTime(2027));
    expect(at(2028, 5).start, DateTime(2027, 12));
    // Payday to payday, cut off at the first and last day.
    expect(at(2026, 12, 15).start, DateTime(2027));
    expect(at(2026, 12, 15).end.day, 14);
    expect(at(2027, 12, 15).end.day, 31);
  });

  test('each category shows its own spend', () async {
    final food = await cat('Meals'), bills = await cat('Utilities');
    final lunch = await cat('Lunch', parentId: food);
    final year = DateTime.now().year;
    await plan({food: 100, bills: 200}, year: year);
    await spend(food, 10);
    await spend(lunch, 5);
    await spend(bills, 7);
    final p = await progress(
      container(),
      (p) => p.spent == Money.fromRupees(22),
    );
    expect({for (final l in p.lines) l.category.id: l.spent}, {
      food: Money.fromRupees(15),
      bills: Money.fromRupees(7),
    });
  });

  test('merging two categories adds their limits', () async {
    final a = await cat('A'), b = await cat('B');
    await plan({a: 100, b: 200});
    await db.mergeCategory(fromId: a, intoId: b);
    final left = await only();
    expect(left.limits, {b: Money.fromRupees(300)});
    expect(left.totalIsSum, isTrue);
  });

  test('limits survive a backup and restore', () async {
    final food = await cat('Meals');
    await plan({food: 800});
    final other = AppDatabase(NativeDatabase.memory());
    addTearDown(other.close);
    await other.importAll(await db.exportAll());
    final restored = (await other.watchMultiBudgets().first).single;
    expect(restored.budget.renewsMonthly, isTrue);
    expect(restored.limits, {food: Money.fromRupees(800)});
  });

  test('an alert is claimed once a period', () async {
    final id = await save({await cat('Meals')});
    expect(await db.claimMultiBudgetAlerts(id, '2026-12', {'80'}), isTrue);
    expect(await db.claimMultiBudgetAlerts(id, '2026-12', {'80'}), isFalse);
    await db.releaseMultiBudgetAlerts(id, '2026-12', {'80'});
    expect(await db.claimMultiBudgetAlerts(id, '2026-12', {'80'}), isTrue);
    expect(await db.claimMultiBudgetAlerts(id, '2027-01', {'80'}), isTrue);
  });

  testWidgets('make one, see it, then remove it', (tester) async {
    tester.view.physicalSize = const Size(1080, 4200);
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.reset);
    final ids = await tester.runAsync(
      () async => [await cat('Meals'), await cat('Utilities')],
    );
    final router = GoRouter(
      initialLocation: '/list',
      routes: [
        GoRoute(
          path: '/list',
          builder: (_, _) => const Scaffold(body: MultiBudgetSection()),
        ),
        GoRoute(
          path: '/new',
          builder: (_, _) => const MultiBudgetEditorScreen(),
        ),
        GoRoute(
          path: '/detail',
          builder: (_, _) => const MultiBudgetDetailScreen(budgetId: 1),
        ),
        GoRoute(
          path: '/more/budgets/multi/1/edit',
          builder: (_, _) => const MultiBudgetEditorScreen(budgetId: 1),
        ),
      ],
    );
    Future<void> settle() async {
      for (var i = 0; i < 4; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 60)),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));
      }
    }

    await tester.pumpWidget(
      ProviderScope(
        overrides: [dbProvider.overrideWithValue(db)],
        child: MaterialApp.router(
          theme: AppTheme.light,
          routerConfig: router,
        ),
      ),
    );
    router.push('/new');
    await settle();
    await tester.enterText(find.byKey(const Key('multiBudgetName')), 'Home');
    // Empty: no category in it, and the extras only offered.
    expect(find.text('Limit'), findsNothing);
    expect(find.text('80%'), findsNothing);
    expect(find.byKey(const ValueKey('budgetExtra-alerts')), findsOneWidget);
    await tester.tap(find.byKey(const Key('budgetYear')));
    await tester.pump();
    await tester.ensureVisible(find.byKey(const Key('addBudgetCategories')));
    await tester.tap(find.byKey(const Key('addBudgetCategories')));
    await settle();
    for (final id in ids!) {
      final tile = find.byKey(ValueKey('budgetCategory-$id'));
      await tester.scrollUntilVisible(
        tile,
        200,
        scrollable: find
            .descendant(
              of: find.byType(ListView),
              matching: find.byType(Scrollable),
            )
            .last,
      );
      await tester.tap(tile);
      await tester.pump();
    }
    await tester.tap(find.byKey(const Key('budgetCategoriesDone')));
    await settle();
    for (final id in ids) {
      final limit = find.byKey(ValueKey('budgetLimit-$id'));
      await tester.ensureVisible(limit);
      await tester.tap(limit);
      await tester.pump();
      await tester.tap(find.text('5').last);
      await tester.pump();
    }
    await tester.tap(find.byKey(const Key('saveMultiBudget')));
    await settle();
    expect(find.text('Home'), findsOneWidget);
    expect(find.text('Meals, Utilities'), findsOneWidget);
    final saved = (await tester.runAsync(only))!;
    expect(saved.budget.amount, Money.fromRupees(10));
    expect(saved.limits, {for (final id in ids) id: Money.fromRupees(5)});
    expect(saved.budget.renewsMonthly, isTrue);

    router.push('/detail');
    await settle();
    await tester.tap(find.byTooltip('Edit budget'));
    await settle();
    await tester.ensureVisible(find.text('Remove budget'));
    await tester.tap(find.text('Remove budget'));
    await settle();
    await tester.tap(find.text('Remove'));
    await settle();
    expect(find.text('New budget'), findsOneWidget);
    expect(find.text('Home'), findsNothing);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(Duration.zero);
  });
}
