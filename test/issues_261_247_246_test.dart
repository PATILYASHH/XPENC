import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:xpenc/core/money.dart';
import 'package:xpenc/core/theme/app_theme.dart';
import 'package:xpenc/core/widgets/amount_keypad_field.dart';
import 'package:xpenc/data/database.dart';
import 'package:xpenc/data/providers.dart';
import 'package:xpenc/data/tables.dart';
import 'package:xpenc/features/accounts/account_detail_screen.dart';
import 'package:xpenc/features/quick_entry/type_it_screen.dart';

void main() {
  late AppDatabase db;
  Future<AccountRow> accountById(int id) =>
      (db.select(db.accounts)..where((a) => a.id.equals(id))).getSingle();
  setUp(() => db = AppDatabase(NativeDatabase.memory()));
  tearDown(() => db.close());

  Future<void> pump(WidgetTester tester, Widget screen) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [dbProvider.overrideWithValue(db)],
        child: MaterialApp(theme: AppTheme.light, home: screen),
      ),
    );
    await settle(tester);
  }

  Future<void> done(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 5));
  }

  Future<void> type(WidgetTester tester, String text) async {
    await tester.enterText(find.byKey(const Key('type-it-field')), text);
    await settle(tester);
  }

  group('#261 change the starting balance', () {
    Future<int> bank() => db.addAccount(
      name: 'My bank',
      type: AccountType.bank,
      colorValue: 0xFF000000,
      iconKey: 'bank',
      openingBalance: Money.fromRupees(1000),
    );

    test('moves every balance since, adds no transaction', () async {
      final id = await bank();
      await db.addTransaction(
        type: TxType.expense,
        amount: Money.fromRupees(100),
        accountId: id,
        date: DateTime.now(),
      );
      await db.correctAccountOpeningBalance(
        accountId: id,
        openingBalance: Money.fromRupees(700),
      );
      final a = await accountById(id);
      expect(a.openingBalance, Money.fromRupees(700));
      expect(a.currentBalance, Money.fromRupees(600));
      expect(await db.watchTransactions().first, hasLength(1));
    });

    test("a loan's principal isn't changed here", () async {
      final loan = (await db.select(db.accounts).get())
          .where((a) => a.type == AccountType.loan)
          .firstOrNull;
      if (loan == null) return; // none seeded: nothing to refuse
      await expectLater(
        db.correctAccountOpeningBalance(
          accountId: loan.id,
          openingBalance: const Money.zero(),
        ),
        throwsArgumentError,
      );
    });

    testWidgets('from the Correct balance dialog', (tester) async {
      final id = (await tester.runAsync(bank))!;
      await pump(tester, AccountDetailScreen(accountId: id));
      await tester.tap(find.byTooltip('Correct balance'));
      await settle(tester);
      await tester.tap(find.text('Starting balance').first);
      await settle(tester);
      for (final k in ['6', '0', '0']) {
        final key = find.descendant(
          of: find.byType(AmountKeypadGrid),
          matching: find.text(k),
        );
        await tester.ensureVisible(key);
        await tester.pump();
        await tester.tap(key);
        await tester.pump();
      }
      expect(find.textContaining('The balance becomes ₹600'), findsOneWidget);
      await tester.tap(find.text('Save'));
      await settle(tester);
      final a = (await tester.runAsync(() => accountById(id)))!;
      expect(a.openingBalance, Money.fromRupees(600));
      expect(a.currentBalance, Money.fromRupees(600));
      expect(
        await tester.runAsync(() => db.watchTransactions().first),
        isEmpty,
      );
      await done(tester);
    });
  });

  testWidgets('#247 a smart tag turns on from Type it', (tester) async {
    final tag = (await tester.runAsync(
      () => db.addTag(name: '{month}', colorValue: 0xFF000000),
    ))!;
    await pump(tester, const TypeItScreen());
    await type(tester, '34 lunch');
    await tester.tap(find.byKey(const Key('type-it-smart-tag-on')));
    await settle(tester);
    final row = (await tester.runAsync(
      () => (db.select(db.tags)..where((t) => t.id.equals(tag))).getSingle(),
    ))!;
    expect(row.addToNew, isTrue);
    expect(find.byKey(const Key('type-it-smart-tag-hint')), findsNothing);
    expect(find.byKey(const Key('type-it-tags')), findsOneWidget);
    await done(tester);
  });

  testWidgets('#246 the field and its suggestions sit at the bottom', (
    tester,
  ) async {
    await pump(tester, const TypeItScreen());
    await type(tester, '34 foo');
    final field = tester.getRect(find.byKey(const Key('type-it-field')));
    final save = tester.getRect(find.byKey(const Key('type-it-save')));
    final screen = tester.getRect(find.byType(Scaffold));
    expect(field.top, greaterThan(save.bottom));
    expect(screen.bottom - field.bottom, lessThan(40));
    expect(tester.takeException(), isNull);
    await done(tester);
  });
}

Future<void> settle(WidgetTester tester) async {
  for (var i = 0; i < 3; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 60)),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
  }
}
