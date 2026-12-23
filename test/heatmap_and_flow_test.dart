import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:xpenc/core/money.dart';
import 'package:xpenc/core/theme/app_theme.dart';
import 'package:xpenc/data/database.dart';
import 'package:xpenc/data/providers.dart';
import 'package:xpenc/data/tables.dart';
import 'package:xpenc/features/calendar/calendar_screen.dart';
import 'package:xpenc/features/reports/money_flow_chart.dart';
import 'package:xpenc/features/reports/stats_modules.dart';

/// GitHub #257: the Calendar's spending heatmap, and the money flow in
/// Stats → Cash flow.
void main() {
  group('money flow', () {
    ({Money value, Color color}) n(int rupees) =>
        (value: Money.fromRupees(rupees), color: Colors.red);

    test('what was kept shows as Saved, so both sides match', () {
      final f = buildMoneyFlow(
        moneyIn: {'Salary': n(50000)},
        moneyOut: {'Rent': n(15000), 'Food': n(5000)},
      );
      expect(f.uses.last.label, 'Saved');
      expect(f.uses.last.value, Money.fromRupees(30000));
      expect(f.total, Money.fromRupees(50000));
    });

    test('spending past money in comes From savings', () {
      final f = buildMoneyFlow(
        moneyIn: {'Salary': n(1000)},
        moneyOut: {'Trip': n(4000)},
      );
      expect(f.sources.last.label, 'From savings');
      expect(f.sources.last.value, Money.fromRupees(3000));
    });

    test('a busy month keeps the biggest apart and joins the rest', () {
      final f = buildMoneyFlow(
        moneyIn: {'Salary': n(100)},
        moneyOut: {for (var i = 1; i <= 9; i++) 'c$i': n(i)},
        maxPerSide: 4,
      );
      expect(f.uses.map((u) => u.label).take(4), ['c9', 'c8', 'c7', 'Other']);
      expect(f.uses[3].value, Money.fromRupees(21)); // 6+5+4+3+2+1
    });

    test('nothing in or out: empty', () {
      expect(buildMoneyFlow(moneyIn: {}, moneyOut: {}).isEmpty, isTrue);
    });
  });

  test('heat levels: none, then 1 to 4 against the biggest day', () {
    const max = 10000;
    int level(int paise) =>
        CalendarScreenHeat.level(Money(paise), max);
    expect(CalendarScreenHeat.level(null, max), 0);
    expect(level(0), 0);
    expect(level(1), 1);
    expect(level(2500), 1);
    expect(level(2501), 2);
    expect(level(10000), 4);
  });

  group('screens', () {
    late AppDatabase db;
    setUp(() => db = AppDatabase(NativeDatabase.memory()));
    tearDown(() => db.close());

    Future<void> pump(WidgetTester tester, Widget screen) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 3.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [dbProvider.overrideWithValue(db)],
          child: MaterialApp(theme: AppTheme.light, home: screen),
        ),
      );
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 200)),
      );
      await tester.pump();
    }

    Future<void> unmount(WidgetTester tester) async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(Duration.zero);
    }

    Future<void> seed() async {
      final cash = (await db.watchAccounts().first).single.id;
      final food =
          (await db.watchCategories(CategoryKind.expense).first).first.id;
      final salary =
          (await db.watchCategories(CategoryKind.income).first).first.id;
      final now = DateTime.now();
      await db.addTransaction(
        type: TxType.income,
        amount: Money.fromRupees(9000),
        accountId: cash,
        categoryId: salary,
        date: DateTime(now.year, now.month, 1, 9),
      );
      await db.addTransaction(
        type: TxType.expense,
        amount: Money.fromRupees(400),
        accountId: cash,
        categoryId: food,
        date: DateTime(now.year, now.month, 1, 12),
      );
    }

    testWidgets('the Heatmap chip shades a day with spending', (tester) async {
      await tester.runAsync(seed);
      await pump(tester, const CalendarScreen());
      expect(find.byKey(const Key('heat-1-4')), findsNothing);

      await tester.tap(find.byKey(const Key('calendarHeatmap')));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 200)),
      );
      await tester.pump();
      expect(find.byKey(const Key('heat-1-4')), findsOneWidget);
      expect(find.byKey(const Key('heatLegend')), findsOneWidget);
      await unmount(tester);
    });

    testWidgets('Cash flow shows where the money went', (tester) async {
      await tester.runAsync(seed);
      await pump(
        tester,
        const StatsModuleScreen(module: StatsModule.cashFlow),
      );
      expect(find.byType(MoneyFlowChart), findsOneWidget);
      expect(tester.takeException(), isNull);
      await unmount(tester);
    });
  });
}
