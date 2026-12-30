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
import 'package:xpenc/data/investments_db.dart';
import 'package:xpenc/data/modes_db.dart';
import 'package:xpenc/data/multi_budgets_db.dart';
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

    /// [n] suggestions of ₹1 each, from an AI app unless [fromAi] says not.
    List<AiSuggestion> many(int n, {bool? fromAi = true}) => [
      for (var i = 0; i < n; i++)
        AiSuggestion(
          id: 'm$i',
          action: 'add_transaction',
          summary: 'Add $i',
          payload: {
            'type': 'expense',
            'amount': 100,
            'accountId': bank,
            'date': '2026-12-20',
          },
          fromAi: fromAi,
        ),
    ];

    test('from the start: what was there asks, the rest is off', () async {
      await AiMemory.setOn(true);
      final a = await AiMemory.access();
      for (final m in AiModule.values) {
        final before = {
          AiModule.transactions,
          AiModule.dues,
          AiModule.budgets,
        }.contains(m);
        expect(a.writeFor(m), before ? AiWrite.ask : AiWrite.off, reason: '$m');
        expect(a.modules.contains(m), !m.optIn, reason: '$m');
      }
      expect(a.taps, AiWrite.ask);
      await publishAiSnapshot(db);
      expect(lastCopy()['writes'], {
        'transactions': 'ask',
        'budgets': 'ask',
        'dues': 'ask',
      });
      expect(lastCopy()['without'], isEmpty);
      for (final key in ['trips', 'investments', 'payees', 'stats']) {
        expect(lastCopy().containsKey(key), isFalse, reason: key);
      }
    });

    test('trips, investments, payees and stats are in it once shared', () async {
      final now = DateTime.now();
      await db.addMode(name: 'Goa', iconKey: 'travel', colorValue: 1);
      final group = await db.addInvestmentGroup(
        name: 'Stocks',
        colorValue: 1,
        iconKey: 'stocks',
      );
      await db.addHolding(
        groupId: group,
        name: 'TCS',
        quantity: 2,
        buyPrice: 3000.5,
        boughtAt: now,
      );
      await db.addTransaction(
        type: TxType.expense,
        amount: const Money(700),
        accountId: bank,
        categoryId: food,
        date: now,
        payee: 'Zomato',
      );
      await AiMemory.setOn(true);
      for (final m in AiModule.values.where((m) => m.optIn)) {
        await AiMemory.setModule(m, true);
      }
      await publishAiSnapshot(db);
      final copy = lastCopy();
      expect((copy['trips']! as List).single['name'], 'Goa');
      final held = (copy['investments']! as List).single as Map;
      expect((held['group'], held['buyPrice']), ('Stocks', 3000.5));
      final payee = (copy['payees']! as List).single as Map;
      expect((payee['name'], payee['paid']), ('Zomato', 700));
      expect(
        (copy['stats']! as List).fold<int>(
          0,
          (sum, m) => sum + (m['expense'] as int),
        ),
        700,
      );
    });

    test('writing needs reading, but for entries and reminders', () async {
      await AiMemory.setOn(true);
      await AiMemory.setWrite(AiModule.values, AiWrite.auto);
      await AiMemory.setModule(AiModule.loans, false);
      await AiMemory.setModule(AiModule.transactions, false);
      final a = await AiMemory.access();
      expect(a.writeFor(AiModule.loans), AiWrite.off);
      expect(a.writeFor(AiModule.trips), AiWrite.off, reason: 'never shared');
      expect(a.writeFor(AiModule.transactions), AiWrite.auto);
      expect(a.writeFor(AiModule.stats), AiWrite.off);
      await AiMemory.setSuggest(false);
      final off = await AiMemory.access();
      expect(
        AiModule.values.map(off.writeFor),
        everyElement(AiWrite.off),
        reason: 'the main switch is off for all',
      );
    });

    test('Auto adds by itself, tells the AI app, and is in the log', () async {
      await AiMemory.setOn(true);
      expect((await autoAcceptSuggestions(db, many(1))).added, 0);
      expect(await all(), isEmpty);

      await setAiWrite(db, [AiModule.transactions], AiWrite.auto);
      expect(lastCopy()['without'], ['add_transaction']);
      expect((await autoAcceptSuggestions(db, many(1))).added, 1);
      expect((await autoAcceptSuggestions(db, many(1))).added, 0);
      expect(await all(), hasLength(1));
      expect((sent('aiAnswer').last! as Map)['status'], 'applied');
      AiMemory.debugForget();
      final log = (await AiMemory.autoLog()).single;
      expect((log.summary, log.status), ('Add 0', 'applied'));
    });

    test('Auto is only for what surely came from an AI app; tags have '
        'their own', () async {
      await AiMemory.setOn(true);
      await AiMemory.setWrite([AiModule.transactions], AiWrite.auto);
      await autoAcceptSuggestions(db, many(1, fromAi: null));
      await autoAcceptSuggestions(db, many(1, fromAi: false));
      expect(await all(), isEmpty);

      await AiMemory.setTaps(AiWrite.auto);
      await autoAcceptSuggestions(db, many(1, fromAi: null));
      expect(await all(), isEmpty);
      await autoAcceptSuggestions(db, many(1, fromAi: false));
      expect(await all(), hasLength(1));
    });

    test('past a day of 20, the rest wait to be asked about', () async {
      await AiMemory.setOn(true);
      await AiMemory.setWrite([AiModule.transactions], AiWrite.auto);
      final done = await autoAcceptSuggestions(db, many(aiAutoDailyLimit + 5));
      expect(done.added, aiAutoDailyLimit);
      expect(await all(), hasLength(aiAutoDailyLimit));
    });

    test('Auto stops when sharing does', () async {
      await AiMemory.setWrite([AiModule.transactions], AiWrite.auto);
      await autoAcceptSuggestions(db, many(1));
      expect(await all(), isEmpty);
    });

    test('one that XPENC refuses counts as failed, and is not tried again',
        () async {
      await AiMemory.setOn(true);
      await AiMemory.setWrite([AiModule.transactions], AiWrite.auto);
      await db.archiveAccount(bank);
      final done = await autoAcceptSuggestions(db, many(1));
      expect((done.added, done.failed), (0, 1));
      expect((await autoAcceptSuggestions(db, many(1))).failed, 0);
      expect((await AiMemory.autoLog()).single.status, 'failed');
    });

    test('tags keep what they had when AI writing is switched', () async {
      await AiMemory.setSuggest(false);
      expect((await AiMemory.access()).taps, AiWrite.ask);
      AiMemory.debugForget();
      // Off before tags had a choice of their own: they were off too.
      File(
        '${AiMemory.debugDir!.path}/ai_sharing.json',
      ).writeAsStringSync('{"suggest":false}');
      expect((await AiMemory.access()).taps, AiWrite.off);
      await AiMemory.setSuggest(true);
      expect((await AiMemory.access()).taps, AiWrite.off);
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

    test('makes a budget of its own, then changes only what is named', () async {
      final fuel = await db.addCategory(
        name: 'Fuel test',
        kind: CategoryKind.expense,
        colorValue: 0xFF000000,
        iconKey: 'other',
      );
      await db.upsertBudget(categoryId: food, amount: const Money(100));
      final made = await applySuggestion(
        db,
        s('add_budget', {
          'name': '2027',
          'categories': [
            {'categoryId': food, 'limit': 800000},
          ],
          'startDate': '2027-01-01',
          'endDate': '2027-12-31',
          'renewsMonthly': true,
        }),
      );
      final before = (await db.watchMultiBudgets().first).single;
      expect(made['budgetId'], before.budget.id);
      final change = s('update_budget', {
        'id': before.budget.id,
        'categories': [
          {'categoryId': food, 'limit': 900000},
          {'categoryId': fuel, 'limit': 100000},
        ],
      });
      final details = {
        for (final (l, v) in suggestionDetails(
          change,
          accounts: const {},
          categories: {
            for (final c in await db.watchAllCategories().first) c.id: c,
          },
          budgets: [before],
        ))
          l: v,
      };
      expect(details['Food test'], contains('→'));
      expect(details['Total limit'], contains('10,000'));
      await applySuggestion(db, change);
      final after = (await db.watchMultiBudgets().first).single;
      expect(after.budget.name, '2027');
      expect(after.budget.renewsMonthly, isTrue);
      expect(after.budget.startDate, DateTime(2027));
      expect(after.budget.amount.paise, 1000000);
      expect(after.limits[fuel]?.paise, 100000);
      // The category's own budget is another thing.
      expect((await db.watchBudgets().first).single.amount.paise, 100);

      final shared = await ownBudgetsWithSpend(db, DateTime(2026, 12, 30));
      final snapshot = buildAiSnapshot(
        now: DateTime(2026, 12, 30),
        currency: 'INR',
        accounts: const [],
        categories: const [],
        transactions: const [],
        ownBudgets: shared,
      );
      final own = (snapshot['ownBudgets'] as List).single as Map;
      expect(own['name'], '2027');
      expect(own['categories'], hasLength(2));
    });

    test('a subcategory beside its main category shows as what is saved', () async {
      final groceries = await db.addCategory(
        name: 'Groceries test',
        kind: CategoryKind.expense,
        colorValue: 0xFF000000,
        iconKey: 'other',
        parentId: food,
      );
      Future<Map<String, String>> shown(AiSuggestion x) async => {
        for (final (l, v) in suggestionDetails(
          x,
          accounts: const {},
          categories: {
            for (final c in await db.watchAllCategories().first) c.id: c,
          },
          budgets: await db.watchMultiBudgets().first,
        ))
          l: v,
      };
      Future<MultiBudget> saved(Object? id) async => (await db
              .watchMultiBudgets()
              .first)
          .singleWhere((b) => b.budget.id == id);
      Map<String, Object?> limit(int id, int amount) => {
        'categoryId': id,
        'limit': amount,
      };

      final both = s('add_budget', {
        'name': 'Both',
        'categories': [limit(food, 800000), limit(groceries, 300000)],
      });
      var details = await shown(both);
      expect(details['Groceries test'], 'Counted in Food test');
      expect(details['Total limit'], contains('8,000'));
      final id = (await applySuggestion(db, both))['budgetId'];
      expect((await saved(id)).budget.amount.paise, 800000);
      expect((await saved(id)).categoryIds, {food});

      // Added to a budget that has the main one: nothing changes.
      final add = s('update_budget', {
        'id': id,
        'categories': [limit(groceries, 150000)],
      });
      details = await shown(add);
      expect(details['Groceries test'], 'Counted in Food test');
      expect(details['Total limit'], isNot(contains('→')));
      await applySuggestion(db, add);
      expect((await saved(id)).budget.amount.paise, 800000);

      // The other way round, the main one takes its place.
      final sub = s('add_budget', {
        'name': 'Sub',
        'categories': [limit(groceries, 300000)],
      });
      final subId = (await applySuggestion(db, sub))['budgetId'];
      final main = s('update_budget', {
        'id': subId,
        'categories': [limit(food, 900000)],
      });
      details = await shown(main);
      expect(details['Groceries test'], 'Counted in Food test');
      expect(details['Total limit'], endsWith('9,000.00'));
      await applySuggestion(db, main);
      expect((await saved(subId)).budget.amount.paise, 900000);
      expect((await saved(subId)).categoryIds, {food});
    });

    test('a designed budget: categories, limits and a template', () async {
      Future<CategoryRow?> named(String n) async =>
          (await db.select(db.categories).get())
              .where((c) => c.name == n)
              .firstOrNull;
      final rent = (await named('Rent'))!;
      final gone = await db.addCategory(
        name: 'Old hobby',
        kind: CategoryKind.expense,
        colorValue: 0xFF000000,
        iconKey: 'other',
      );
      await db.archiveCategory(gone);
      final before = await db.watchAllCategories().first;
      final design = s('design_budget', {
        'name': '50/30/20',
        'categories': [
          {
            'name': 'Needs',
            'icon': 'emoji:🏠',
            'color': '#2563EB',
            'children': [
              {'name': 'rent', 'limit': 1500000},
              {'name': 'Medicine', 'limit': 200000},
            ],
          },
          {'name': 'Food test', 'limit': 800000},
          {'name': 'Old hobby', 'limit': 50000},
        ],
      });

      final shown = suggestionDetails(
        design,
        accounts: const {},
        categories: {
          for (final c in await db.select(db.categories).get()) c.id: c,
        },
      );
      String line(String label) => shown.firstWhere((d) => d.$1 == label).$2;
      expect(line('Needs'), 'New category');
      expect(line('› rent'), startsWith('Yours, moved here'));
      expect(line('› Medicine'), startsWith('New category'));
      expect(line('Food test'), startsWith('You have it'));
      expect(line('Old hobby'), startsWith('Yours, back'));
      expect(line('Total limit'), contains('25,500'));

      final made = await applySuggestion(db, design);
      expect(made['categoriesCreated'], 2);
      final needs = (await named('Needs'))!;
      final movedRent = (await named('Rent'))!;
      // The same category, so its history came along, under its own name.
      expect((movedRent.id, movedRent.parentId), (rent.id, needs.id));
      expect(movedRent.iconKey, rent.iconKey);
      // Nothing the user had is gone.
      final after = {
        for (final c in await db.watchAllCategories().first) c.id,
      };
      expect(after, containsAll([for (final c in before) c.id, gone]));

      final b = (await db.watchMultiBudgets().first).single;
      expect(b.budget.name, '50/30/20');
      expect(b.budget.amount, const Money(2550000));
      expect(b.limits, hasLength(4));
      expect(b.limits[rent.id], const Money(1500000));
      expect(b.categoryIds, isNot(contains(needs.id)));

      // Switching to the template keeps the money-in categories.
      final template = (await db.watchCategoryTemplates().first).single;
      expect(template.id, made['templateId']);
      await db.applyCategoryTemplate(template.id);
      final live = {
        for (final c in await db.watchAllCategories().first) c.name,
      };
      expect(live, {
        for (final c in before)
          if (c.kind == CategoryKind.income) c.name,
        'Needs',
        'Rent',
        'Medicine',
        'Food test',
        'Old hobby',
      });
    });

    test('a design that makes no sense changes nothing', () async {
      final before = await db.select(db.categories).get();
      final sub = await db.addCategory(
        name: 'Snacks',
        kind: CategoryKind.expense,
        colorValue: 0xFF000000,
        iconKey: 'other',
        parentId: food,
      );
      for (final categories in <Object?>[
        null,
        <Object?>[],
        [
          {'name': 'Needs'},
        ],
        [
          {'name': 'Needs', 'limit': 1},
          {'name': 'needs ', 'limit': 1},
        ],
        [
          {'name': 'Needs', 'limit': -5},
        ],
        [
          {
            'name': 'Needs',
            'limit': 5,
            'children': [
              {'name': 'A', 'limit': 5},
            ],
          },
        ],
        // Only some of its subcategories have one.
        [
          {
            'name': 'Needs',
            'children': [
              {'name': 'A', 'limit': 5},
              {'name': 'B'},
            ],
          },
        ],
        // It has a subcategory, so it can't become one.
        [
          {
            'name': 'Needs',
            'children': [
              {'name': 'Food test', 'limit': 5},
            ],
          },
        ],
      ]) {
        await expectLater(
          applySuggestion(
            db,
            s('design_budget', {'name': 'X', 'categories': categories}),
          ),
          throwsA(anyOf(isA<AiApplyException>(), isArgumentError)),
          reason: '$categories',
        );
      }
      expect(
        [for (final c in await db.select(db.categories).get()) c.id],
        [for (final c in before) c.id, sub],
      );
      expect(await db.watchMultiBudgets().first, isEmpty);
      expect(await db.watchCategoryTemplates().first, isEmpty);
    });

    test('a design is asked about even on Auto', () {
      const design = AiSuggestion(
        id: '1',
        action: 'design_budget',
        payload: {},
        summary: '',
        fromAi: true,
      );
      const auto = AiAccess(
        read: true,
        suggest: true,
        modules: {...AiModule.values},
        writes: {AiModule.budgets: AiWrite.auto},
      );
      expect(auto.writeFor(AiModule.budgets), AiWrite.auto);
      expect(design.permission(auto), AiWrite.ask);
      expect(aiPermissions(auto)['without'], [
        'set_category_budget',
        'add_budget',
        'update_budget',
        'add_categories',
      ]);
    });

    test('adds categories, with limits in Monthly or in a budget', () async {
      final sub = s('add_categories', {
        'categories': [
          {'name': 'Subscriptions', 'icon': 'emoji:📺', 'limit': 199900},
          {'name': 'Snacks', 'parentId': food},
          {'name': 'Bonus test', 'kind': 'income'},
        ],
      });
      Future<List<(String, String)>> details(AiSuggestion x) async =>
          suggestionDetails(
            x,
            accounts: const {},
            categories: {
              for (final c in await db.select(db.categories).get()) c.id: c,
            },
            budgets: await db.watchMultiBudgets().first,
          );
      final shown = await details(sub);
      expect(shown.first.$1, 'Subscriptions');
      expect(shown.first.$2, contains('1,999'));
      expect(shown[1].$1, 'Food test › Snacks');
      expect(shown.last, ('Budget', 'Monthly'));

      final ids =
          (await applySuggestion(db, sub))['categoryIds']! as List<int>;
      final all = {
        for (final c in await db.select(db.categories).get()) c.id: c,
      };
      expect(all[ids[0]]!.iconKey, 'emoji:📺');
      expect(all[ids[1]]!.parentId, food);
      expect(all[ids[2]]!.kind, CategoryKind.income);
      final monthly = (await db.watchBudgets().first).single;
      expect(
        (monthly.categoryId, monthly.amount),
        (ids[0], const Money(199900)),
      );
      // Again: they're there now.
      await expectLater(
        applySuggestion(db, sub),
        throwsA(isA<AiApplyException>()),
      );
      expect((await details(sub)).single.$2, contains('already'));

      final budgetId = await db.saveMultiBudget(
        name: '2027',
        amount: null,
        categoryIds: {food},
        limits: {food: const Money(100000)},
        iconKey: 'other',
        colorValue: 0xFF000000,
        alertLevels: const [70],
        note: 'keep',
      );
      final made = await applySuggestion(
        db,
        s('add_categories', {
          'budgetId': budgetId,
          'categories': [
            {'name': 'Maintenance', 'limit': 50000},
          ],
        }),
      );
      final b = (await db.watchMultiBudgets().first).single;
      expect(b.limits, {
        food: const Money(100000),
        (made['categoryIds']! as List<int>).single: const Money(50000),
      });
      expect(b.budget.amount, const Money(150000));
      expect((b.budget.alertLevels, b.budget.note), ('70', 'keep'));
      expect(await db.watchBudgets().first, hasLength(1));

      final count = all.length + 1;
      for (final (budget, c) in [
        (null, {'name': ''}),
        (null, {'name': 'X', 'parentId': ids[1]}),
        (null, {'name': 'X', 'parentId': salary}),
        (null, {'name': 'X', 'kind': 'income', 'limit': 5}),
        (99, {'name': 'X', 'limit': 5}),
        // Food is in that budget, so this would count twice.
        (budgetId, {'name': 'X', 'parentId': food, 'limit': 5}),
        // It has no total, so each category needs a limit.
        (budgetId, {'name': 'X'}),
      ]) {
        await expectLater(
          applySuggestion(
            db,
            s('add_categories', {
              'budgetId': ?budget,
              'categories': [c],
            }),
          ),
          throwsA(anyOf(isA<AiApplyException>(), isArgumentError)),
          reason: '$budget $c',
        );
      }
      expect(await db.select(db.categories).get(), hasLength(count));
    });

    test('a category budget keeps its note and alerts', () async {
      await db.upsertBudget(
        categoryId: food,
        amount: const Money(100),
        alertLevels: [50, 90],
        note: 'Keep',
      );
      await applySuggestion(
        db,
        s('set_category_budget', {'categoryId': food, 'amount': 700}),
      );
      final b = (await db.watchBudgets().first).single;
      expect(b.amount.paise, 700);
      expect(b.note, 'Keep');
      expect(b.alertLevels, '50,90');
      expect(b.alertThresholdPct, 50);
    });

    test('refuses a budget that makes no sense', () async {
      for (final bad in [
        s('set_category_budget', {'categoryId': salary, 'amount': 700}),
        s('set_category_budget', {'categoryId': food, 'amount': 0}),
        s('update_budget', {'id': 99, 'name': 'x'}),
        s('add_budget', {
          'name': 'x',
          'categories': [
            {'categoryId': 9999, 'limit': 1},
          ],
        }),
      ]) {
        await expectLater(
          applySuggestion(db, bad),
          throwsA(isA<AiApplyException>()),
        );
      }
      await expectLater(
        applySuggestion(db, s('add_budget', {'name': 'x'})),
        throwsArgumentError,
      );
      expect(await db.watchBudgets().first, isEmpty);
      expect(await db.watchMultiBudgets().first, isEmpty);
    });

    test('adds an account, a loan and a goal', () async {
      final cash = await applySuggestion(
        db,
        s('add_account', {'name': 'Wallet', 'type': 'cash', 'balance': 5000}),
      );
      final account = await db.watchAccount(cash['accountId']! as int).first;
      expect((account!.name, account.type), ('Wallet', AccountType.cash));
      expect(account.openingBalance.paise, 5000);

      await applySuggestion(
        db,
        s('add_loan', {
          'name': 'Car',
          'principal': 50000000,
          'emi': 1000000,
          'ratePct': 9.5,
          'tenureMonths': 60,
          'startDate': '2026-12-01',
        }),
      );
      await applySuggestion(
        db,
        s('add_goal', {
          'name': 'Bike',
          'target': 9000000,
          'targetDate': '2027-12-01',
        }),
      );
      final accounts = await db.select(db.accounts).get();
      expect(
        {for (final a in accounts) a.name: a.type},
        containsPair('Car', AccountType.loan),
      );
      expect(accounts.map((a) => a.name), contains('Bike'));
      await expectLater(
        applySuggestion(db, s('add_account', {'name': 'x', 'type': 'loan'})),
        throwsA(isA<AiApplyException>()),
      );
    });

    test('a person entry finds the person, or makes them', () async {
      Map<String, dynamic> lent(Map<String, dynamic> who) => {
        ...who,
        'direction': 'theyOwe',
        'amount': 50000,
        'date': '2026-12-20',
      };
      final first = await applySuggestion(
        db,
        s('add_person_entry', lent({'person': 'Parth'})),
      );
      final again = await applySuggestion(
        db,
        s('add_person_entry', lent({'person': ' parth '})),
      );
      expect(again['personId'], first['personId']);
      expect(await db.watchPersons().first, hasLength(1));
      await expectLater(
        applySuggestion(db, s('add_person_entry', lent({'personId': 99}))),
        throwsA(isA<AiApplyException>()),
      );
    });

    test('an Auto payment starts today or later, never earlier', () async {
      final now = DateTime.now();
      String iso(DateTime d) => d.toIso8601String().substring(0, 10);
      Map<String, dynamic> rent(DateTime from, [int? category]) => {
        'name': 'Rent',
        'kind': 'expense',
        'amount': 1500000,
        'accountId': bank,
        'categoryId': category ?? food,
        'frequency': 'monthly',
        'startsOn': iso(from),
      };
      await applySuggestion(
        db,
        s('add_auto_rule', rent(DateTime(now.year, now.month, now.day + 3))),
      );
      expect(await db.select(db.recurringRules).get(), hasLength(1));
      await expectLater(
        applySuggestion(
          db,
          s('add_auto_rule', rent(DateTime(now.year, now.month, now.day - 3))),
        ),
        throwsA(isA<AiApplyException>()),
      );
      await expectLater(
        applySuggestion(db, s('add_auto_rule', rent(now, salary))),
        throwsA(anything),
      );
      expect(await db.select(db.recurringRules).get(), hasLength(1));
    });

    test('adds a trip and a holding, and gives it a new price', () async {
      await applySuggestion(
        db,
        s('add_trip', {
          'name': 'Goa',
          'startDate': '2027-02-01',
          'endDate': '2027-02-05',
          'budget': 2000000,
        }),
      );
      expect((await db.watchModes().first).single.budget!.paise, 2000000);

      Map<String, dynamic> share(String group) => {
        'group': group,
        'name': 'TCS',
        'quantity': 2,
        'buyPrice': 3000.5,
        'boughtAt': '2026-12-01',
      };
      final made = await applySuggestion(db, s('add_holding', share('Shares')));
      await applySuggestion(db, s('add_holding', share('shares')));
      expect(
        (await db.watchInvestmentGroups().first).where(
          (g) => g.name.toLowerCase() == 'shares',
        ),
        hasLength(1),
      );
      final id = made['holdingId']! as int;
      final change = s('update_holding_price', {'id': id, 'price': 3100});
      final details = suggestionDetails(
        change,
        accounts: const {},
        categories: const {},
        holdings: await db.watchHoldings().first,
      );
      expect(details.map((d) => d.$2), contains(contains('3100.0')));
      await applySuggestion(db, change);
      final held = (await db.watchHoldings().first).where((h) => h.id == id);
      expect(held.single.currentPrice, 3100);
      await expectLater(
        applySuggestion(db, s('update_holding_price', {'id': 99, 'price': 1})),
        throwsA(isA<AiApplyException>()),
      );
    });

    test('renames a payee on every entry', () async {
      for (var i = 0; i < 2; i++) {
        await db.addTransaction(
          type: TxType.expense,
          amount: const Money(100),
          accountId: bank,
          categoryId: food,
          date: DateTime(2026, 12, 1 + i),
          payee: 'ZOMATO LTD',
        );
      }
      final rename = s('rename_payee', {'from': 'ZOMATO LTD', 'to': 'Zomato'});
      await applySuggestion(db, rename);
      expect((await all()).map((t) => t.payee), ['Zomato', 'Zomato']);
      await expectLater(
        applySuggestion(db, rename),
        throwsA(isA<AiApplyException>()),
      );
    });

    test('anything else is unsupported', () async {
      await expectLater(
        applySuggestion(db, s('delete_account', {'id': bank})),
        throwsA(isA<AiApplyException>()),
      );
    });
  });
}
