import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:xpenc/core/money.dart';
import 'package:xpenc/data/database.dart';
import 'package:xpenc/data/providers.dart';
import 'package:xpenc/data/tables.dart';

/// GitHub #257: Stats narrowed to some accounts or tags. Unfiltered, every
/// figure is the everyday one; filtered, only matching entries count.
void main() {
  late AppDatabase db;
  late ProviderContainer container;
  late int cash;
  late int bank;
  late int debitCard;
  late int food;
  late int salary;
  late int work;

  setUp(() async {
    db = AppDatabase(NativeDatabase.memory());
    container = ProviderContainer(overrides: [dbProvider.overrideWithValue(db)]);
    cash = (await db.watchAccounts().first).single.id;
    bank = await db.addAccount(
      name: 'Bank',
      type: AccountType.bank,
      colorValue: 0,
      iconKey: 'bank',
      openingBalance: Money.fromRupees(10000),
    );
    debitCard = await db.addAccount(
      name: 'Debit card',
      type: AccountType.card,
      cardKind: CardKind.debit,
      linkedAccountId: bank,
      colorValue: 0,
      iconKey: 'card',
      openingBalance: const Money.zero(),
    );
    food = (await db.watchCategories(CategoryKind.expense).first).first.id;
    salary = (await db.watchCategories(CategoryKind.income).first).first.id;
    work = await db.addTag(name: 'Work', colorValue: 0);

    final now = DateTime.now();
    Future<int> add(TxType type, int rupees, int account) => db.addTransaction(
      type: type,
      amount: Money.fromRupees(rupees),
      accountId: account,
      categoryId: type == TxType.income ? salary : food,
      date: DateTime(now.year, now.month, 1, 12),
    );
    await add(TxType.income, 5000, bank);
    await add(TxType.expense, 100, cash);
    final lunch = await add(TxType.expense, 250, debitCard);
    await db.setTransactionTags(lunch, {work});
  });

  tearDown(() {
    container.dispose();
    return db.close();
  });

  Future<void> settle() async {
    container.listen(statsMonthTotalsProvider, (_, _) {});
    container.listen(statsSpendByCategoryProvider, (_, _) {});
    container.listen(transactionTagsByTxProvider, (_, _) {});
    container.listen(allAccountMapProvider, (_, _) {});
    container.listen(categoryMapProvider, (_, _) {});
    container.listen(monthTotalsProvider, (_, _) {});
    await Future<void>.delayed(const Duration(milliseconds: 200));
  }

  void filter(StatsFilter f) =>
      container.read(statsFilterProvider.notifier).state = f;

  test('unfiltered, the figures are the everyday ones', () async {
    await settle();
    final totals = container.read(statsMonthTotalsProvider).value!;
    expect(totals, container.read(monthTotalsProvider).value);
    expect(totals.expense, Money.fromRupees(350));
  });

  test('a bank takes in its debit card', () async {
    filter(StatsFilter(accountIds: {bank}));
    await settle();
    final totals = container.read(statsMonthTotalsProvider).value!;
    expect(totals.income, Money.fromRupees(5000));
    expect(totals.expense, Money.fromRupees(250));
    expect(
      container.read(statsSpendByCategoryProvider).value![food],
      Money.fromRupees(250),
    );
  });

  test('a tag counts only what carries it', () async {
    filter(StatsFilter(tagIds: {work}));
    await settle();
    final totals = container.read(statsMonthTotalsProvider).value!;
    expect(totals.income, const Money.zero());
    expect(totals.expense, Money.fromRupees(250));
  });

  test('account and tag together: both must hold', () async {
    filter(StatsFilter(accountIds: {cash}, tagIds: {work}));
    await settle();
    expect(
      container.read(statsMonthTotalsProvider).value!.expense,
      const Money.zero(),
    );
  });
}
