import 'dart:convert';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:xpenc/core/connector/ai/ai_requests.dart';
import 'package:xpenc/core/connector/ai/ai_snapshot.dart';
import 'package:xpenc/core/money.dart';
import 'package:xpenc/data/database.dart';
import 'package:xpenc/data/tables.dart';

/// "Share with AI through CONECTR": the snapshot XPENC hands Connector, and
/// applying the suggestions AI apps send back.
void main() {
  late AppDatabase db;
  late int bank;
  late int food;
  late int salary;

  setUp(() async {
    db = AppDatabase(NativeDatabase.memory());
    bank = await db.addAccount(
      name: 'HDFC',
      type: AccountType.bank,
      colorValue: 0xFF000000,
      iconKey: 'bank',
      openingBalance: const Money(1000000),
    );
    food = await db.addCategory(
      name: 'Food test',
      kind: CategoryKind.expense,
      colorValue: 0xFF000000,
      iconKey: 'food',
    );
    salary = await db.addCategory(
      name: 'Salary test',
      kind: CategoryKind.income,
      colorValue: 0xFF000000,
      iconKey: 'work',
    );
  });
  tearDown(() => db.close());

  Future<List<TransactionRow>> all() =>
      db.watchTransactionsBetween(DateTime(2000), DateTime(2100)).first;

  group('buildAiSnapshot', () {
    test(
      'has the format, open accounts and newest transactions first',
      () async {
        for (var d = 1; d <= 3; d++) {
          await db.addTransaction(
            type: TxType.expense,
            amount: Money(d * 100),
            accountId: bank,
            categoryId: food,
            date: DateTime(2026, 12, d),
          );
        }
        final now = DateTime(2026, 12, 23);
        final s = buildAiSnapshot(
          now: now,
          currency: 'INR',
          accounts: await db.watchAccounts().first,
          categories: await db.watchAllCategories().first,
          transactions: await all(),
        );
        expect(s['format'], 'xpenc-ai');
        expect(s['version'], 1);
        expect(s['updatedAt'], now.millisecondsSinceEpoch);
        final accounts = (s['accounts'] as List).cast<Map>();
        expect(accounts.map((a) => a['id']), contains(bank));
        final txs = (s['transactions'] as List).cast<Map>();
        expect(txs.map((t) => t['date']), [
          '2026-12-03',
          '2026-12-02',
          '2026-12-01',
        ]);
        expect(txs.first['amount'], 300);
      },
    );

    test('leaves the oldest out to stay under the size cap', () async {
      final note = 'x' * 250;
      for (var i = 0; i < 1600; i++) {
        await db.addTransaction(
          type: TxType.expense,
          amount: const Money(100),
          accountId: bank,
          categoryId: food,
          date: DateTime(2026, 12, 20).subtract(Duration(hours: i * 4)),
          note: note,
        );
      }
      final txs = await all();
      final s = buildAiSnapshot(
        now: DateTime(2026, 12, 23),
        currency: 'INR',
        accounts: await db.watchAccounts().first,
        categories: await db.watchAllCategories().first,
        transactions: txs,
      );
      expect(jsonEncode(s).length, lessThanOrEqualTo(aiSnapshotMaxChars));
      final kept = (s['transactions'] as List).cast<Map>();
      expect(kept.length, lessThan(txs.length));
      expect(kept.first['id'], txs.first.id);
    });

    test('drops transactions older than the window', () async {
      await db.addTransaction(
        type: TxType.expense,
        amount: const Money(100),
        accountId: bank,
        categoryId: food,
        date: DateTime(2024, 1, 1),
      );
      final s = buildAiSnapshot(
        now: DateTime(2026, 12, 23),
        currency: 'INR',
        accounts: await db.watchAccounts().first,
        categories: await db.watchAllCategories().first,
        transactions: await all(),
      );
      expect(s['transactions'], isEmpty);
    });
  });

  test('spentSince counts expenses in a category and its children', () async {
    final snacks = await db.addCategory(
      name: 'Snacks test',
      kind: CategoryKind.expense,
      colorValue: 0xFF000000,
      iconKey: 'food',
      parentId: food,
    );
    Future<void> spend(int amount, int category, DateTime date) =>
        db.addTransaction(
          type: TxType.expense,
          amount: Money(amount),
          accountId: bank,
          categoryId: category,
          date: date,
        );
    await spend(100, food, DateTime(2026, 12, 5));
    await spend(50, snacks, DateTime(2026, 12, 6));
    await spend(999, food, DateTime(2026, 11, 30));
    final spent = spentSince(
      food,
      budgetWindowStart(BudgetPeriod.monthly, DateTime(2026, 12, 23)),
      await all(),
      await db.watchAllCategories().first,
    );
    expect(spent, 150);
  });

  test('budgetWindowStart: weeks start on Monday', () {
    // 2026-12-23 is a Wednesday.
    expect(
      budgetWindowStart(BudgetPeriod.weekly, DateTime(2026, 12, 23, 18)),
      DateTime(2026, 12, 21),
    );
    expect(
      budgetWindowStart(BudgetPeriod.yearly, DateTime(2026, 12, 23)),
      DateTime(2026),
    );
  });

  group('parseSuggestions', () {
    test('reads Connector\'s requests.json', () {
      final list = parseSuggestions(
        jsonEncode({
          'version': 1,
          'signedIn': true,
          'requests': [
            {
              'id': 'a',
              'action': 'add_transaction',
              'payload': {'type': 'expense'},
              'summary': 'Add expense',
              'createdAt': '2026-12-23T10:00:00Z',
            },
            {'id': 'broken'},
            {
              'id': 'b',
              'action': 'delete_everything',
              'payload': <String, Object?>{},
              'summary': 'Something else',
            },
          ],
        }),
      );
      expect(list.map((s) => s.id), ['a', 'b']);
      expect(list.first.supported, isTrue);
      expect(list.last.supported, isFalse);
      expect(list.first.createdAt, DateTime.utc(2026, 12, 23, 10));
    });

    test('nothing when signed out, missing or unreadable', () {
      expect(parseSuggestions(null), isEmpty);
      expect(parseSuggestions('{'), isEmpty);
      expect(
        parseSuggestions(
          jsonEncode({
            'signedIn': false,
            'requests': [
              {'id': 'a', 'action': 'x', 'payload': {}, 'summary': 'y'},
            ],
          }),
        ),
        isEmpty,
      );
    });
  });

  group('applySuggestion', () {
    AiSuggestion s(String action, Map<String, dynamic> payload) =>
        AiSuggestion(id: 'x', action: action, payload: payload, summary: '');

    test('adds an expense', () async {
      final result = await applySuggestion(
        db,
        s('add_transaction', {
          'type': 'expense',
          'amount': 45000,
          'accountId': bank,
          'categoryId': food,
          'date': '2026-12-20',
          'payee': 'Zomato',
          'note': 'Dinner',
        }),
      );
      final t = (await all()).single;
      expect(result['transactionId'], t.id);
      expect(t.amount.paise, 45000);
      expect(t.type, TxType.expense);
      expect(t.date, DateTime(2026, 12, 20));
      expect(t.payee, 'Zomato');
      expect(t.categoryId, food);
    });

    test('refuses an unknown account', () async {
      await expectLater(
        applySuggestion(
          db,
          s('add_transaction', {
            'type': 'expense',
            'amount': 100,
            'accountId': 9999,
            'date': '2026-12-20',
          }),
        ),
        throwsA(isA<AiApplyException>()),
      );
      expect(await all(), isEmpty);
    });

    test('refuses a bad date or amount', () async {
      for (final p in [
        {'type': 'expense', 'amount': 100, 'accountId': bank, 'date': 'today'},
        {
          'type': 'expense',
          'amount': 0,
          'accountId': bank,
          'date': '2026-12-20',
        },
        {
          'type': 'gift',
          'amount': 100,
          'accountId': bank,
          'date': '2026-12-20',
        },
      ]) {
        await expectLater(
          applySuggestion(db, s('add_transaction', p)),
          throwsA(isA<AiApplyException>()),
        );
      }
    });

    test('refuses a category of the wrong kind', () async {
      // An income category on an expense.
      await expectLater(
        applySuggestion(
          db,
          s('add_transaction', {
            'type': 'expense',
            'amount': 100,
            'accountId': bank,
            'categoryId': salary,
            'date': '2026-12-20',
          }),
        ),
        throwsA(isA<AiApplyException>()),
      );
      expect(await all(), isEmpty);
    });

    test('adds a transfer between two accounts', () async {
      final cash = await db.addAccount(
        name: 'Wallet',
        type: AccountType.cash,
        colorValue: 0xFF000000,
        iconKey: 'cash',
        openingBalance: const Money(0),
      );
      await applySuggestion(
        db,
        s('add_transaction', {
          'type': 'transfer',
          'amount': 200000,
          'accountId': bank,
          'toAccountId': cash,
          'categoryId': food,
          'date': '2026-12-20',
        }),
      );
      final t = (await all()).single;
      expect(t.type, TxType.transfer);
      expect(t.toAccountId, cash);
      expect(t.categoryId, isNull);
      await expectLater(
        applySuggestion(
          db,
          s('add_transaction', {
            'type': 'transfer',
            'amount': 100,
            'accountId': bank,
            'toAccountId': bank,
            'date': '2026-12-20',
          }),
        ),
        throwsA(isA<AiApplyException>()),
      );
    });

    test('adds a reminder', () async {
      final result = await applySuggestion(
        db,
        s('add_reminder', {
          'title': 'Rent',
          'direction': 'pay',
          'dueDate': '2027-01-01',
          'amount': 2500000,
          'notifyDaysBefore': 2,
        }),
      );
      final r = (await db.watchReminders().first).single;
      expect(result['reminderId'], r.id);
      expect(r.title, 'Rent');
      expect(r.direction, ReminderDirection.pay);
      expect(r.amount?.paise, 2500000);
      expect(r.dueDate, DateTime(2027, 1, 1));
      expect(r.notifyDaysBefore, 2);
    });

    test('anything else is unsupported', () async {
      await expectLater(
        applySuggestion(db, s('delete_account', {'id': bank})),
        throwsA(isA<AiApplyException>()),
      );
    });
  });
}
