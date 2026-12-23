import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:xpenc/core/money.dart';
import 'package:xpenc/data/database.dart';
import 'package:xpenc/data/tables.dart';
import 'package:xpenc/features/dashboard/safe_to_spend.dart';

/// GitHub #257: Safe to spend per day on the Dashboard — (money in − money
/// out − bills still due) ÷ the days left in the cycle.
void main() {
  late AppDatabase db;
  late int cash;
  late int salary;
  late int food;
  final today = DateTime(2026, 12, 21, 15);

  setUp(() async {
    db = AppDatabase(NativeDatabase.memory());
    cash = (await db.watchAccounts().first).single.id;
    salary = (await db.watchCategories(CategoryKind.income).first).first.id;
    food = (await db.watchCategories(CategoryKind.expense).first).first.id;
  });
  tearDown(() => db.close());

  Future<SafeToSpend> compute({int startDay = 1}) async => computeSafeToSpend(
    today: today,
    startDay: startDay,
    transactions: await db.select(db.transactions).get(),
    rules: await db.select(db.recurringRules).get(),
    reminders: await db.select(db.reminders).get(),
    accounts: {for (final a in await db.select(db.accounts).get()) a.id: a},
  );

  Future<void> add(TxType type, int rupees, DateTime date) =>
      db.addTransaction(
        type: type,
        amount: Money.fromRupees(rupees),
        accountId: cash,
        categoryId: type == TxType.income ? salary : food,
        date: date,
      );

  test('what came in, less what went out, over the days left', () async {
    await add(TxType.income, 50000, DateTime(2026, 12, 1));
    await add(TxType.expense, 10000, DateTime(2026, 12, 5));
    await add(TxType.expense, 300, DateTime(2026, 12, 21, 9));
    // Last month doesn't count.
    await add(TxType.expense, 9999, DateTime(2026, 11, 30));

    final s = await compute();
    expect(s.daysLeft, 11); // 21st to 31st, both counted
    expect(s.moneyIn, Money.fromRupees(50000));
    expect(s.spentEarlier, Money.fromRupees(10000));
    expect(s.spentToday, Money.fromRupees(300));
    // 40,000 over 11 days; today's 300 comes off today only.
    expect(s.perDay, Money.fromRupees(3636.36));
    expect(s.leftToday, Money.fromRupees(3336.36));
  });

  test('bills due before the cycle ends come off first', () async {
    await add(TxType.income, 30000, DateTime(2026, 12, 1));
    await db.addRecurringRule(
      name: 'Gym',
      kind: CategoryKind.expense,
      amount: Money.fromRupees(500),
      accountId: cash,
      categoryId: food,
      frequency: RecurringFrequency.weekly,
      startsOn: DateTime(2026, 12, 24),
    ); // 24th and 31st
    await db.addRecurringRule(
      name: 'Next month',
      kind: CategoryKind.expense,
      amount: Money.fromRupees(7000),
      accountId: cash,
      categoryId: food,
      frequency: RecurringFrequency.monthly,
      startsOn: DateTime(2027, 1, 5),
    );
    await db.addReminder(
      title: 'Electricity',
      amount: Money.fromRupees(1200),
      direction: ReminderDirection.pay,
      dueDate: DateTime(2026, 12, 28),
    );
    await db.addReminder(
      title: 'Ram pays back',
      amount: Money.fromRupees(800),
      direction: ReminderDirection.receive,
      dueDate: DateTime(2026, 12, 28),
    );

    final s = await compute();
    expect(s.billCount, 3);
    expect(s.billsDue, Money.fromRupees(2200));
    expect(s.left, Money.fromRupees(27800));
  });

  test('a payday cycle runs to the day before the next payday', () async {
    await add(TxType.income, 22000, DateTime(2026, 12, 15));
    final s = await compute(startDay: 15);
    expect(s.cycleStart, DateTime(2026, 12, 15));
    expect(s.cycleEnd, DateTime(2027, 1, 14));
    expect(s.daysLeft, 25);
    expect(s.perDay, Money.fromRupees(880));
  });

  test('spending past what came in shows as over', () async {
    await add(TxType.income, 1000, DateTime(2026, 12, 1));
    await add(TxType.expense, 1500, DateTime(2026, 12, 2));
    final s = await compute();
    expect(s.left, Money.fromRupees(-500));
    expect(s.perDay.isNegative, isTrue);
  });

  test('nothing in yet: nothing to divide', () async {
    expect((await compute()).noIncome, isTrue);
  });
}
