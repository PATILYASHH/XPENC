import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:xpenc/core/currency.dart';
import 'package:xpenc/core/money.dart';
import 'package:xpenc/core/theme/app_theme.dart';
import 'package:xpenc/data/database.dart';
import 'package:xpenc/data/providers.dart';
import 'package:xpenc/data/tables.dart';
import 'package:xpenc/features/add_transaction/add_transaction_screen.dart';
import 'package:xpenc/features/calendar/calendar_screen.dart';
import 'package:xpenc/features/dashboard/dashboard_screen.dart';

/// GitHub #218, first batch: a dollar account on the Dashboard shows
/// dollars; Calendar days can show their figures; the category picker
/// leads with the subcategories used most.
void main() {
  late AppDatabase db;

  setUp(() => db = AppDatabase(NativeDatabase.memory()));
  tearDown(() async {
    MoneyFormat.configure(currency: kDefaultCurrency, showSymbol: true);
    await db.close();
  });

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 6; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 40)),
      );
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Future<void> pump(WidgetTester tester, Widget home) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [dbProvider.overrideWithValue(db)],
        child: MaterialApp(theme: AppTheme.light, home: home),
      ),
    );
    await settle(tester);
  }

  Future<void> unmount(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 1));
  }

  Future<int> cashId() async => (await db.watchAccounts().first)
      .firstWhere((a) => a.type == AccountType.cash)
      .id;

  group('Dashboard accounts (#218 item 6)', () {
    testWidgets("a dollar account shows dollars, not the main currency's €", (
      tester,
    ) async {
      await tester.runAsync(() async {
        await db.setCurrencyCode('EUR');
        await db.addAccount(
          name: 'US Bank',
          type: AccountType.bank,
          colorValue: 0xFF2563EB,
          iconKey: 'bank',
          openingBalance: Money.fromRupees(100),
          currencyCode: 'USD',
        );
        // $1 = €0.90.
        await db.addCurrencyRate(
          currencyCode: 'USD',
          rateToBaseMicros: 900000,
          effectiveAt: DateTime(2026, 1, 1),
        );
        await db.setDashboardAccountsStyle(DashboardAccountsStyle.oneCard);
      });
      MoneyFormat.configure(currency: currencyForCode('EUR'), showSymbol: true);
      await pump(tester, const DashboardScreen());

      // The account itself, in its own dollars — never "€100.00".
      expect(find.text(r'$100.00'), findsOneWidget);
      expect(find.text('€100.00'), findsNothing);
      expect(tester.takeException(), isNull);
      await unmount(tester);
    });
  });

  group('Calendar days (#218 item 1)', () {
    Future<void> spendToday() async => db.addTransaction(
      type: TxType.expense,
      amount: Money.fromRupees(1500),
      accountId: await cashId(),
      date: DateTime.now(),
    );

    test('dots by default; the choice is stored', () async {
      expect((await db.getSettings()).calendarShowsAmounts, isFalse);
      await db.setCalendarShowsAmounts(true);
      expect((await db.getSettings()).calendarShowsAmounts, isTrue);
    });

    testWidgets('Amounts puts the figure on the day', (tester) async {
      await tester.runAsync(() async {
        await spendToday();
        await db.setCalendarShowsAmounts(true);
      });
      await pump(tester, const CalendarScreen());
      expect(find.text('1.5K'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await unmount(tester);
    });

    testWidgets('hidden amounts keep the dots', (tester) async {
      await tester.runAsync(() async {
        await spendToday();
        await db.setCalendarShowsAmounts(true);
        await db.setHideAmounts(true);
      });
      await pump(tester, const CalendarScreen());
      expect(find.text('1.5K'), findsNothing);
      expect(tester.takeException(), isNull);
      await unmount(tester);
    });

    // 1.3×: the screen as a whole doesn't fit 1.6× in dots mode either.
    testWidgets('a large system font still fits the cells', (tester) async {
      await tester.runAsync(() async {
        await spendToday();
        await db.addTransaction(
          type: TxType.income,
          amount: Money.fromRupees(125000),
          accountId: await cashId(),
          date: DateTime.now(),
        );
        await db.setCalendarShowsAmounts(true);
      });
      tester.platformDispatcher.textScaleFactorTestValue = 1.3;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await pump(tester, const CalendarScreen());
      expect(tester.takeException(), isNull);
      await unmount(tester);
    });
  });

  group('Frequent subcategories (#218 item 9)', () {
    late int lunch, fuel, food;

    Future<void> seed() async {
      food = (await db.watchCategories(CategoryKind.expense).first)
          .firstWhere((c) => c.name == 'Food')
          .id;
      lunch = await db.addCategory(
        name: 'Lunch',
        kind: CategoryKind.expense,
        colorValue: 0xFFF97316,
        iconKey: 'food',
        parentId: food,
      );
      final transport = await db.addCategory(
        name: 'Transport',
        kind: CategoryKind.expense,
        colorValue: 0xFF2563EB,
        iconKey: 'car',
      );
      fuel = await db.addCategory(
        name: 'Fuel',
        kind: CategoryKind.expense,
        colorValue: 0xFF2563EB,
        iconKey: 'car',
        parentId: transport,
      );
      final cash = await cashId();
      Future<void> spend(int category, DateTime date) => db.addTransaction(
        type: TxType.expense,
        amount: Money.fromRupees(10),
        accountId: cash,
        categoryId: category,
        date: date,
      );
      final now = DateTime.now();
      await spend(lunch, now);
      await spend(lunch, now);
      await spend(fuel, now);
      // Long ago, and a top-level category: neither counts.
      await spend(fuel, now.subtract(const Duration(days: 200)));
      await spend(fuel, now.subtract(const Duration(days: 200)));
      await spend(food, now);
    }

    test('the last 90 days, subcategories only, most used first', () async {
      await seed();
      expect(await db.frequentSubcategoryIds(CategoryKind.expense), [
        lunch,
        fuel,
      ]);
      expect(await db.frequentSubcategoryIds(CategoryKind.income), isEmpty);
    });

    testWidgets('the picker leads with them, one tap to pick', (tester) async {
      await tester.runAsync(seed);
      await pump(
        tester,
        const AddTransactionScreen(initialType: TxType.expense),
      );
      // The amount keypad opens over the fields; close it to reach them.
      await tester.tap(find.text('Done'));
      await settle(tester);
      await tester.tap(find.text('Select category').first);
      await settle(tester);

      final row = find.byKey(const Key('category-picker-frequent'));
      expect(find.text('FREQUENT'), findsOneWidget);
      expect(
        find.descendant(of: row, matching: find.text('Lunch')),
        findsOneWidget,
      );
      await tester.tap(find.descendant(of: row, matching: find.text('Lunch')));
      await settle(tester);

      expect(find.text('FREQUENT'), findsNothing);
      // The sheet closed and the entry carries the subcategory.
      expect(find.text('Food › Lunch'), findsWidgets);
      expect(tester.takeException(), isNull);
      await unmount(tester);
    });
  });
}
