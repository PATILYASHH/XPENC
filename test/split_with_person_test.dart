import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:xpenc/core/money.dart';
import 'package:xpenc/core/theme/app_theme.dart';
import 'package:xpenc/data/database.dart';
import 'package:xpenc/data/providers.dart';
import 'package:xpenc/data/tables.dart';
import 'package:xpenc/features/add_transaction/add_transaction_screen.dart';

/// GitHub #218 (point 4): ₹2,000 paid, ₹1,200 mine, ₹800 theirs — my part
/// is spending, theirs is lent to them.
void main() {
  late AppDatabase db;
  late int cash;
  late int food;
  late int ravi;

  setUp(() async {
    db = AppDatabase(NativeDatabase.memory());
    cash = (await db.watchAccounts().first)
        .firstWhere((a) => a.type == AccountType.cash)
        .id;
    food = await db.addCategory(
      name: 'Dinner out',
      kind: CategoryKind.expense,
      colorValue: 0xFF000000,
      iconKey: 'category',
    );
    ravi = await db.addPerson('Ravi');
  });
  tearDown(() => db.close());

  Future<Money> cashBalance() async => (await db.watchAccounts().first)
      .firstWhere((a) => a.id == cash)
      .currentBalance;

  test('my part is an expense, theirs is lent to them', () async {
    final before = await cashBalance();
    final ids = await db.addExpenseSplitWithPerson(
      total: Money.fromRupees(2000),
      theirShare: Money.fromRupees(800),
      personId: ravi,
      accountId: cash,
      categoryId: food,
      date: DateTime(2026, 12, 5),
      note: 'Dinner',
    );

    final txs = await db.select(db.transactions).get();
    final expense = txs.singleWhere((t) => t.id == ids.expenseId);
    expect(expense.type, TxType.expense);
    expect(expense.amount, Money.fromRupees(1200));
    expect(expense.categoryId, food);

    final lent = txs.singleWhere((t) => t.type == TxType.personOut);
    expect(lent.amount, Money.fromRupees(800));
    expect(lent.personId, ravi);

    expect(await db.watchPersonBalance(ravi).first, Money.fromRupees(800));
    expect(before - await cashBalance(), Money.fromRupees(2000));

    final entry = (await db.select(db.personEntries).get()).single;
    expect(entry.id, ids.personEntryId);
    expect(entry.note, 'Their share of Dinner');
  });

  test('their share must leave a part of my own', () async {
    for (final share in [
      const Money.zero(),
      Money.fromRupees(2000),
      Money.fromRupees(2500),
    ]) {
      expect(
        () => db.addExpenseSplitWithPerson(
          total: Money.fromRupees(2000),
          theirShare: share,
          personId: ravi,
          accountId: cash,
          categoryId: food,
          date: DateTime(2026, 12, 5),
        ),
        throwsArgumentError,
        reason: '$share',
      );
    }
    expect(await db.select(db.transactions).get(), isEmpty);
    expect(await db.select(db.personEntries).get(), isEmpty);
  });

  testWidgets('Add offers "Split with someone" on a new expense only', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.reset);

    Future<void> pumpAdd(TxType type) async {
      await tester.pumpWidget(
        ProviderScope(
          key: UniqueKey(),
          overrides: [dbProvider.overrideWithValue(db)],
          child: MaterialApp(
            theme: AppTheme.light,
            home: AddTransactionScreen(initialType: type),
          ),
        ),
      );
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 150)),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
    }

    await pumpAdd(TxType.expense);
    final card = find.byKey(const Key('splitWithPersonCard'));
    // It waits under "More options" on the short form.
    expect(card, findsNothing);
    await tester.tap(find.byKey(const Key('keypadDone')));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const Key('moreOptionsToggle')));
    await tester.tap(find.byKey(const Key('moreOptionsToggle')));
    await tester.pump();
    // …and Add remembers it was left open.
    await tester.runAsync(() async {
      expect((await db.getSettings()).addShowsAllFields, isTrue);
    });
    await tester.scrollUntilVisible(
      card,
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(card, findsOneWidget);
    expect(find.byKey(const Key('theirShareBox')), findsNothing);

    await tester.tap(find.text('Split with someone'));
    await tester.pump();
    expect(find.byKey(const Key('theirShareBox')), findsOneWidget);
    expect(find.text('Choose a person'), findsOneWidget);

    await pumpAdd(TxType.income);
    expect(find.byKey(const Key('splitWithPersonCard')), findsNothing);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(Duration.zero);
  });
}
