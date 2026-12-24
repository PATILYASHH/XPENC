import 'dart:convert';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:xpenc/core/connector/ai/ai_memory.dart';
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
        expect(s['canSuggest'], isTrue);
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

  group('budgets', () {
    Future<int> spend(int amount, int category, DateTime date) =>
        db.addTransaction(
          type: TxType.expense,
          amount: Money(amount),
          accountId: bank,
          categoryId: category,
          date: date,
        );

    test('count a category and its children, over the budget month', () async {
      final snacks = await db.addCategory(
        name: 'Snacks test',
        kind: CategoryKind.expense,
        colorValue: 0xFF000000,
        iconKey: 'food',
        parentId: food,
      );
      await db.upsertBudget(categoryId: food, amount: const Money(100000));
      await spend(100, food, DateTime(2026, 12, 16));
      await spend(50, snacks, DateTime(2026, 12, 20));
      await spend(999, food, DateTime(2026, 12, 5));
      final now = DateTime(2026, 12, 23);

      expect((await budgetsWithSpend(db, now)).single.spent, 1149);
      await db.setBudgetStartDay(15);
      expect((await budgetsWithSpend(db, now)).single.spent, 150);
    });

    test('windows: Monday weeks, payday months, calendar years', () {
      // 2026-12-23 is a Wednesday.
      final now = DateTime(2026, 12, 23, 18);
      expect(
        budgetWindow(BudgetPeriod.weekly, now, 1).start,
        DateTime(2026, 12, 21),
      );
      expect(
        budgetWindow(BudgetPeriod.monthly, now, 25).start,
        DateTime(2026, 11, 25),
      );
      expect(budgetWindow(BudgetPeriod.yearly, now, 25).start, DateTime(2026));
    });
  });

  group('with Connector', () {
    const channel = MethodChannel('xpenc/connector');
    final calls = <MethodCall>[];
    var takes = true;

    setUp(() {
      TestWidgetsFlutterBinding.ensureInitialized();
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      AiMemory.debugDir = Directory.systemTemp.createTempSync('xpenc_ai_');
      AiMemory.debugForget();
      calls.clear();
      takes = true;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (c) async {
            calls.add(c);
            return takes;
          });
    });
    tearDown(() {
      debugDefaultTargetPlatformOverride = null;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null);
      AiMemory.debugDir!.deleteSync(recursive: true);
      AiMemory.debugDir = null;
      AiMemory.debugForget();
    });

    String requests() => jsonEncode({
      'signedIn': true,
      'requests': [
        {
          'id': 'one',
          'action': 'add_transaction',
          'summary': 'Add expense',
          'payload': {
            'type': 'expense',
            'amount': 45000,
            'accountId': bank,
            'date': '2026-12-20',
          },
        },
      ],
    });
    List<Object?> sent(String method) => [
      for (final c in calls)
        if (c.method == method) c.arguments,
    ];

    test('a suggestion goes in once, even if Connector misses the answer '
        'and XPENC restarts', () async {
      takes = false;
      final s = parseSuggestions(requests()).single;
      expect(await acceptSuggestion(db, s), isNull);
      AiMemory.debugForget();

      expect(await waitingSuggestions(requests()), isEmpty);
      expect(await acceptSuggestion(db, s), isNotNull);
      expect(await all(), hasLength(1));

      // The answer goes out once Connector is back, and only once.
      takes = true;
      calls.clear();
      await deliverAnswers();
      await deliverAnswers();
      final answer = sent('aiAnswer').single! as Map;
      expect(answer['id'], 'one');
      expect(answer['status'], 'applied');
    });

    test('a double tap adds one', () async {
      final s = parseSuggestions(requests()).single;
      await Future.wait([acceptSuggestion(db, s), acceptSuggestion(db, s)]);
      expect(await all(), hasLength(1));
      expect((sent('aiAnswer').single! as Map)['status'], 'applied');
    });

    test('an error nobody expected is reported, not thrown', () async {
      final s = parseSuggestions(requests()).single;
      await db.customStatement('DROP TABLE transactions');
      expect(await acceptSuggestion(db, s), isNotNull);
      expect((sent('aiAnswer').single! as Map)['status'], 'failed');
    });

    test('a rejection sticks', () async {
      takes = false;
      expect(
        await rejectSuggestion(parseSuggestions(requests()).single),
        isTrue,
      );
      expect(await waitingSuggestions(requests()), isEmpty);
    });

    test('turning it off is asked again until Connector takes it', () async {
      await AiMemory.setOn(true);
      expect(await syncAiSharing(db), isTrue);
      expect(sent('publishAiSnapshot').single, isNotNull);

      calls.clear();
      takes = false;
      await AiMemory.setOn(false);
      expect(await stopSharingWithAi(), isFalse);
      AiMemory.debugForget();
      expect(await AiMemory.mayBeShared(), isTrue);

      takes = true;
      await syncAiSharing(db);
      expect(await AiMemory.mayBeShared(), isFalse);
      await syncAiSharing(db);
      expect(sent('publishAiSnapshot'), [null, null]);
    });

    Map<String, Object?> lastCopy() =>
        jsonDecode(sent('publishAiSnapshot').last! as String)
            as Map<String, Object?>;

    test('a module turned off is not in the copy, and stays off', () async {
      await db.addTransaction(
        type: TxType.expense,
        amount: const Money(100),
        accountId: bank,
        categoryId: food,
        date: DateTime.now(),
      );
      await AiMemory.setOn(true);
      await publishAiSnapshot(db);
      expect(lastCopy()['transactions'], isNotEmpty);
      expect(lastCopy()['accounts'], isNotEmpty);

      await AiMemory.setModule(AiModule.transactions, false);
      await AiMemory.setModule(AiModule.accounts, false);
      AiMemory.debugForget();
      await publishAiSnapshot(db);
      expect(lastCopy()['transactions'], isEmpty);
      expect(lastCopy()['accounts'], isEmpty);
      expect(lastCopy()['categories'], isNotEmpty);

      await AiMemory.setModule(AiModule.accounts, true);
      await publishAiSnapshot(db);
      expect(lastCopy()['accounts'], isNotEmpty);
      expect(lastCopy()['transactions'], isEmpty);
    });

    test('a module turned off while the copy is being made is left out '
        'of it', () async {
      await AiMemory.setOn(true);
      final publishing = publishAiSnapshot(db);
      await AiMemory.setModule(AiModule.accounts, false);
      await publishing;
      expect(lastCopy()['accounts'], isEmpty);
    });

    test('without loans, a loan is not among the accounts either', () async {
      final loan = await db.addAccount(
        name: 'Car loan',
        type: AccountType.loan,
        colorValue: 0xFF000000,
        iconKey: 'bank',
        openingBalance: const Money(-500000),
      );
      await AiMemory.setOn(true);
      await AiMemory.setModule(AiModule.loans, false);
      await publishAiSnapshot(db);
      expect(lastCopy()['loans'], isEmpty);
      final ids = [for (final a in lastCopy()['accounts']! as List) a['id']];
      expect(ids, contains(bank));
      expect(ids, isNot(contains(loan)));
    });

    test('the copy tells CONECTR whether AI apps may suggest', () async {
      await AiMemory.setOn(true);
      await publishAiSnapshot(db);
      expect(lastCopy()['canSuggest'], isTrue);

      calls.clear();
      expect(await setAiSuggest(db, false), isTrue);
      expect(lastCopy()['canSuggest'], isFalse);
      expect(sent('aiSync'), hasLength(1));

      expect(await setAiSuggest(db, true), isTrue);
      expect(lastCopy()['canSuggest'], isTrue);
    });

    test('suggest turned off while the copy is being made is in it', () async {
      await AiMemory.setOn(true);
      final publishing = publishAiSnapshot(db);
      await AiMemory.setSuggest(false);
      await publishing;
      expect(lastCopy()['canSuggest'], isFalse);
    });

    test('suggest switched while nothing is shared: Connector hears nothing',
        () async {
      expect(await setAiSuggest(db, false), isTrue);
      expect(calls, isEmpty);
    });

    test('suggestions hide while they are off, and come back', () async {
      await AiMemory.setSuggest(false);
      expect(await waitingSuggestions(requests()), isEmpty);
      await AiMemory.setSuggest(true);
      expect(await waitingSuggestions(requests()), hasLength(1));
    });

    test('never turned on: Connector hears nothing', () async {
      await syncAiSharing(db);
      expect(calls, isEmpty);
    });
  });

  test('the details are what would be saved', () async {
    final details = suggestionDetails(
      AiSuggestion(
        id: 'x',
        action: 'add_transaction',
        summary: 'Add expense ₹1',
        payload: {
          'type': 'expense',
          'amount': 45000,
          'accountId': bank,
          'categoryId': 9999,
          'date': '2026-12-20',
        },
      ),
      accounts: {for (final a in await db.watchAccounts().first) a.id: a},
      categories: const {},
    );
    final map = {for (final (l, v) in details) l: v};
    expect(map['Amount'], contains('450'));
    expect(map['Account'], 'HDFC');
    expect(map['Category'], 'Not in XPENC');
    expect(map['Date'], '20 Dec 2026');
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
