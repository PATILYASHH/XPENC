import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:xpenc/core/money.dart';
import 'package:xpenc/data/database.dart';
import 'package:xpenc/data/tables.dart';

/// GitHub #257: a deleted transaction goes to Recently deleted for 30 days
/// and can be put back exactly as it was.
void main() {
  late AppDatabase db;
  late int cash;
  late int food;

  setUp(() async {
    db = AppDatabase(NativeDatabase.memory());
    cash = (await db.watchAccounts().first).single.id;
    food = (await db.watchCategories(CategoryKind.expense).first).first.id;
  });
  tearDown(() => db.close());

  Future<Money> balance(int id) async =>
      (await (db.select(db.accounts)..where((a) => a.id.equals(id)))
              .getSingle())
          .currentBalance;

  Future<int> spend(int rupees, {String? note}) => db.addTransaction(
    type: TxType.expense,
    amount: Money.fromRupees(rupees),
    accountId: cash,
    categoryId: food,
    date: DateTime(2026, 12, 20, 13, 5),
    note: note,
  );

  test('deleting keeps it in Recently deleted; restoring puts it all back',
      () async {
    final start = await balance(cash);
    final tx = await spend(250, note: 'Lunch');
    final tag = await db.addTag(name: 'Work', colorValue: 0);
    await db.setTransactionTags(tx, {tag});
    final before = await (db.select(db.transactions)
          ..where((t) => t.id.equals(tx)))
        .getSingle();

    final trashId = await db.deleteTransaction(tx);
    expect(trashId, isNotNull);
    expect(await balance(cash), start);
    final bin = await db.watchRecentlyDeleted().first;
    expect(bin.single.transactionId, tx);

    await db.restoreDeletedTransaction(trashId!);
    final after = await (db.select(db.transactions)
          ..where((t) => t.id.equals(tx)))
        .getSingle();
    expect(after, before, reason: 'same id, amount, date, note, everything');
    expect(await balance(cash), start - Money.fromRupees(250));
    expect(
      (await db.select(db.transactionTags).get()).map((t) => t.tagId),
      [tag],
    );
    expect(await db.watchRecentlyDeleted().first, isEmpty);
  });

  test('a split comes back with its lines', () async {
    final tx = await spend(300);
    await db.into(db.transactionSplits).insert(
      TransactionSplitsCompanion.insert(
        transactionId: tx,
        categoryId: food,
        amount: Money.fromRupees(300),
      ),
    );
    final trashId = await db.deleteTransaction(tx);
    expect(await db.select(db.transactionSplits).get(), isEmpty);
    await db.restoreDeletedTransaction(trashId!);
    expect((await db.select(db.transactionSplits).get()).single.transactionId,
        tx);
  });

  test('restoring twice is harmless', () async {
    final trashId = await db.deleteTransaction(await spend(10));
    await db.restoreDeletedTransaction(trashId!);
    await db.restoreDeletedTransaction(trashId);
    expect(await db.select(db.transactions).get(), hasLength(1));
  });

  test("an account deleted since: refused, and it stays in the bin",
      () async {
    final bank = await db.addAccount(
      name: 'Old bank',
      type: AccountType.bank,
      colorValue: 0,
      iconKey: 'bank',
      openingBalance: const Money.zero(),
    );
    final tx = await db.addTransaction(
      type: TxType.expense,
      amount: Money.fromRupees(5),
      accountId: bank,
      categoryId: food,
      date: DateTime(2026, 12, 1),
    );
    final trashId = await db.deleteTransaction(tx);
    await db.deleteAccount(bank);
    await expectLater(
      db.restoreDeletedTransaction(trashId!),
      throwsArgumentError,
    );
    expect(await db.watchRecentlyDeleted().first, hasLength(1));
  });

  test('deleting for good, emptying, and letting go after 30 days', () async {
    final a = await db.deleteTransaction(await spend(1));
    await db.deleteTransaction(await spend(2));
    await db.deleteForever([a!]);
    expect(await db.watchRecentlyDeleted().first, hasLength(1));

    expect(
      await db.purgeRecentlyDeleted(
        now: DateTime.now().add(const Duration(days: 29)),
      ),
      0,
    );
    expect(
      await db.purgeRecentlyDeleted(
        now: DateTime.now().add(const Duration(days: 31)),
      ),
      1,
    );
    await db.deleteTransaction(await spend(3));
    await db.emptyRecentlyDeleted();
    expect(await db.watchRecentlyDeleted().first, isEmpty);
  });

  test('a cascade delete (keep: false) skips the bin', () async {
    expect(await db.deleteTransaction(await spend(1), keep: false), isNull);
    expect(await db.watchRecentlyDeleted().first, isEmpty);
  });

  test('clearing all data empties the bin', () async {
    await db.deleteTransaction(await spend(1));
    await db.clearAllData();
    expect(await db.watchRecentlyDeleted().first, isEmpty);
  });
}
