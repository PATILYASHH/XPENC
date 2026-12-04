import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:xpenc/core/money.dart';
import 'package:xpenc/core/theme/app_theme.dart';
import 'package:xpenc/data/database.dart';
import 'package:xpenc/data/providers.dart';
import 'package:xpenc/data/tables.dart';
import 'package:xpenc/features/auto/recurring_rule_sheet.dart';
import 'package:xpenc/features/auto/repeat_every.dart';
import 'package:xpenc/features/reports/stats_modules.dart';

void main() {
  late AppDatabase db;

  setUp(() => db = AppDatabase(NativeDatabase.memory()));
  tearDown(() => db.close());

  Future<int> cashId() async => (await db.watchAccounts().first)
      .firstWhere((a) => a.type == AccountType.cash)
      .id;

  Future<int> category(
    String name, {
    CategoryKind kind = CategoryKind.expense,
    int? parentId,
  }) => db.addCategory(
    name: name,
    kind: kind,
    colorValue: 0xFF000000,
    iconKey: 'category',
    parentId: parentId,
  );

  group('merge categories (GitHub #227)', () {
    test('moves transactions, rules and keywords, then deletes it', () async {
      final cash = await cashId();
      final from = await category('Groceries');
      final into = await category('Food shop');
      for (var i = 0; i < 3; i++) {
        await db.addTransaction(
          type: TxType.expense,
          amount: const Money(100),
          accountId: cash,
          categoryId: from,
          date: DateTime(2026, 11, i + 1),
        );
      }
      await db.addRecurringRule(
        name: 'Milk',
        kind: CategoryKind.expense,
        amount: const Money(100),
        accountId: cash,
        categoryId: from,
        frequency: RecurringFrequency.daily,
        startsOn: DateTime(2027, 1, 1),
      );
      await db.upsertMerchantRule(pattern: 'dmart', categoryId: from);

      final moved = await db.mergeCategory(fromId: from, intoId: into);

      expect(moved, 3);
      expect(await db.categoryById(from), isNull);
      expect(await db.countTransactionsForCategory(into), 3);
      final rule = (await db.watchRecurringRules().first).single;
      expect(rule.categoryId, into);
      final keyword = (await db.watchMerchantRules().first).firstWhere(
        (r) => r.matchPattern == 'dmart',
      );
      expect(keyword.categoryId, into);
    });

    test('keeps the target budget when both have one', () async {
      final from = await category('Groceries');
      final into = await category('Food shop');
      await db.upsertBudget(categoryId: from, amount: const Money(500));
      await db.upsertBudget(categoryId: into, amount: const Money(900));

      await db.mergeCategory(fromId: from, intoId: into);

      final budgets = await db.watchBudgets().first;
      expect(budgets.where((b) => b.categoryId == from), isEmpty);
      expect(
        budgets.singleWhere((b) => b.categoryId == into).amount,
        const Money(900),
      );
    });

    test('moves the only budget across', () async {
      final from = await category('Groceries');
      final into = await category('Food shop');
      await db.upsertBudget(categoryId: from, amount: const Money(500));

      await db.mergeCategory(fromId: from, intoId: into);

      final budgets = await db.watchBudgets().first;
      expect(
        budgets.singleWhere((b) => b.categoryId == into).amount,
        const Money(500),
      );
    });

    test('its subcategories move under the target', () async {
      final from = await category('Home');
      final child = await category('Rent', parentId: from);
      final into = await category('Housing');

      await db.mergeCategory(fromId: from, intoId: into);

      expect((await db.categoryById(child))?.parentId, into);
    });

    test('refuses itself, another kind and its own subcategory', () async {
      final from = await category('Home');
      final child = await category('Rent', parentId: from);
      final income = await category('Salary', kind: CategoryKind.income);

      expect(
        () => db.mergeCategory(fromId: from, intoId: from),
        throwsArgumentError,
      );
      expect(
        () => db.mergeCategory(fromId: from, intoId: income),
        throwsArgumentError,
      );
      expect(
        () => db.mergeCategory(fromId: from, intoId: child),
        throwsArgumentError,
      );
      expect(await db.categoryById(from), isNotNull);
    });
  });

  group('repeat every N (GitHub #228)', () {
    test('every 3 months keeps the day and snaps at month end', () {
      expect(
        AppDatabase.nextOccurrence(
          RecurringFrequency.monthly,
          DateTime(2026, 1, 15),
          dayOfMonth: 15,
          every: 3,
        ),
        DateTime(2026, 4, 15),
      );
      expect(
        AppDatabase.nextOccurrence(
          RecurringFrequency.monthly,
          DateTime(2026, 11, 30),
          dayOfMonth: 31,
          every: 3,
        ),
        DateTime(2027, 2, 28),
      );
    });

    test('every 28 days, every 2 weeks and every 2 years', () {
      expect(
        AppDatabase.nextOccurrence(
          RecurringFrequency.daily,
          DateTime(2026, 12, 1),
          every: 28,
        ),
        DateTime(2026, 12, 29),
      );
      expect(
        AppDatabase.nextOccurrence(
          RecurringFrequency.weekly,
          DateTime(2026, 12, 1),
          every: 2,
        ),
        DateTime(2026, 12, 15),
      );
      expect(
        AppDatabase.nextOccurrence(
          RecurringFrequency.yearly,
          DateTime(2026, 3, 5),
          dayOfMonth: 5,
          monthOfYear: 3,
          every: 2,
        ),
        DateTime(2028, 3, 5),
      );
    });

    test('a 28-day rule posts every 28 days', () async {
      final cash = await cashId();
      final phone = await category('Phone');
      final id = await db.addRecurringRule(
        name: 'Recharge',
        kind: CategoryKind.expense,
        amount: const Money(29900),
        accountId: cash,
        categoryId: phone,
        frequency: RecurringFrequency.daily,
        repeatEvery: 28,
        startsOn: DateTime(2026, 11, 1),
      );

      final posted = await db.runDueRecurringRules(now: DateTime(2026, 12, 4));

      // 1 Nov and 29 Nov — not every day in between.
      expect(posted, 2);
      final rule = (await db.watchRecurringRules().first).singleWhere(
        (r) => r.id == id,
      );
      expect(rule.repeatEvery, 28);
      expect(rule.nextDueDate, DateTime(2026, 12, 27));
    });

    test('refuses 0 and over 99', () async {
      final cash = await cashId();
      final phone = await category('Phone');
      for (final every in [0, 100]) {
        expect(
          () => db.addRecurringRule(
            name: 'Recharge',
            kind: CategoryKind.expense,
            amount: const Money(100),
            accountId: cash,
            categoryId: phone,
            frequency: RecurringFrequency.daily,
            repeatEvery: every,
            startsOn: DateTime(2026, 11, 1),
          ),
          throwsArgumentError,
        );
      }
    });

    Future<void> pumpSheet(WidgetTester tester, Widget sheet) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 3.0;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [dbProvider.overrideWithValue(db)],
          child: MaterialApp(
            theme: AppTheme.light,
            home: Scaffold(body: sheet),
          ),
        ),
      );
      for (var i = 0; i < 5; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 40)),
        );
        await tester.pump(const Duration(milliseconds: 100));
      }
    }

    Future<void> unmount(WidgetTester tester) async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(seconds: 1));
    }

    testWidgets('the sheet asks every how many, but not for 2 weeks', (
      tester,
    ) async {
      await pumpSheet(tester, const RecurringRuleSheet());
      final field = find.byKey(const Key('repeat-every'));
      expect(field, findsOneWidget);
      expect(find.text('month'), findsOneWidget);
      expect(find.textContaining('and so on'), findsNothing);

      await tester.enterText(field, '3');
      await tester.pump();
      expect(find.text('months'), findsOneWidget);
      expect(find.textContaining('and so on'), findsOneWidget);

      await tester.ensureVisible(find.text('2 weeks'));
      await tester.tap(find.text('2 weeks'));
      await tester.pump();
      expect(field, findsNothing);
      expect(tester.takeException(), isNull);
      await unmount(tester);
    });

    testWidgets('editing a rule shows its count', (tester) async {
      late RecurringRuleRow rule;
      await tester.runAsync(() async {
        final cash = await cashId();
        final phone = await category('Phone');
        await db.addRecurringRule(
          name: 'Recharge',
          kind: CategoryKind.expense,
          amount: const Money(29900),
          accountId: cash,
          categoryId: phone,
          frequency: RecurringFrequency.daily,
          repeatEvery: 28,
          startsOn: DateTime(2026, 11, 1),
        );
        rule = (await db.watchRecurringRules().first).single;
      });
      await pumpSheet(tester, RecurringRuleSheet(existing: rule));

      final field = tester.widget<TextField>(
        find.byKey(const Key('repeat-every')),
      );
      expect(field.controller!.text, '28');
      expect(find.text('days'), findsOneWidget);
      await unmount(tester);
    });

    test('labels and the monthly figure count the steps', () {
      expect(repeatLabel(RecurringFrequency.monthly, 1), 'Monthly');
      expect(repeatLabel(RecurringFrequency.monthly, 3), 'Every 3 months');
      expect(repeatLabel(RecurringFrequency.daily, 28), 'Every 28 days');
      expect(
        monthlyEquivalent(const Money(30000), RecurringFrequency.monthly, 3),
        const Money(10000),
      );
      expect(
        monthlyEquivalent(const Money(1200), RecurringFrequency.yearly, 2),
        const Money(50),
      );
    });
  });
}
