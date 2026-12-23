import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:xpenc/core/budget_cycle.dart';
import 'package:xpenc/core/money.dart';
import 'package:xpenc/data/database.dart';
import 'package:xpenc/data/providers.dart';
import 'package:xpenc/data/tables.dart';

/// GitHub #260: "All time" on the Dashboard's month button, and on
/// statement PDFs.
void main() {
  late AppDatabase db;
  late int cash;
  late int food;
  late int salary;

  setUp(() async {
    db = AppDatabase(NativeDatabase.memory());
    cash = (await db.watchAccounts().first).first.id;
    food = (await db.watchCategories(CategoryKind.expense).first).first.id;
    salary = (await db.watchCategories(CategoryKind.income).first).first.id;
    Future<void> add(TxType type, int cat, num amount, DateTime date) =>
        db.addTransaction(
          type: type,
          amount: Money.fromRupees(amount),
          accountId: cash,
          categoryId: cat,
          date: date,
        );
    await add(TxType.income, salary, 5000, DateTime(2024, 3, 1));
    await add(TxType.expense, food, 300, DateTime(2024, 3, 9));
    await add(TxType.expense, food, 200, DateTime(2025, 7, 2));
    await add(TxType.expense, food, 100, DateTime.now());
  });
  tearDown(() => db.close());

  ProviderContainer container() {
    final c = ProviderContainer(overrides: [dbProvider.overrideWithValue(db)]);
    addTearDown(c.dispose);
    return c;
  }

  test('all time adds up every month; this month only its own', () async {
    final c = container();
    final all = await c.read(allTimeTotalsProvider.future);
    expect(all.income, Money.fromRupees(5000));
    expect(all.expense, Money.fromRupees(600));

    final month = await c.read(monthTotalsProvider.future);
    expect(month.expense, Money.fromRupees(100));

    final spend = await c.read(allTimeSpendByCategoryProvider.future);
    expect(spend[food], Money.fromRupees(600));
  });

  test('picking a month turns "All time" off', () async {
    final c = container();
    final keep = c.listen(dashboardAllTimeProvider, (_, _) {});
    addTearDown(keep.close);
    c.read(dashboardAllTimeProvider.notifier).state = true;
    expect(c.read(dashboardAllTimeProvider), isTrue);
    c.read(selectedMonthProvider.notifier).state = DateTime(2025, 7);
    expect(c.read(dashboardAllTimeProvider), isFalse);
  });

  testWidgets('All time keeps the current period for budgets', (tester) async {
    late WidgetRef widgetRef;
    final c = container();
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: c,
        child: Consumer(
          builder: (context, ref, _) {
            widgetRef = ref;
            ref.watch(dashboardAllTimeProvider);
            return const SizedBox();
          },
        ),
      ),
    );
    showDashboardMonth(widgetRef, DateTime(2024, 3));
    showDashboardAllTime(widgetRef);
    await tester.pump();
    expect(c.read(dashboardAllTimeProvider), isTrue);
    expect(
      c.read(selectedMonthProvider),
      budgetPeriodAnchorFor(DateTime.now(), c.read(budgetStartDayProvider)),
    );
    // Picking the very month already shown still leaves All time.
    showDashboardMonth(widgetRef, c.read(selectedMonthProvider));
    await tester.pump();
    expect(c.read(dashboardAllTimeProvider), isFalse);
  });

  test('a statement\'s All time starts at the first entry', () async {
    expect(await db.firstTransactionDate(), DateTime(2024, 3, 1));
    final bank = await db.addAccount(
      name: 'Bank',
      type: AccountType.bank,
      colorValue: 0,
      iconKey: 'bank',
      openingBalance: const Money.zero(),
    );
    expect(await db.firstTransactionDate(accountId: bank), isNull);
    await db.addTransaction(
      type: TxType.transfer,
      amount: Money.fromRupees(50),
      accountId: cash,
      toAccountId: bank,
      date: DateTime(2025, 1, 5),
    );
    expect(await db.firstTransactionDate(accountId: bank), DateTime(2025, 1, 5));
  });
}
