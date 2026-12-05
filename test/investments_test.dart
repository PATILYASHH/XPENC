import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:xpenc/core/money.dart';
import 'package:xpenc/core/theme/app_theme.dart';
import 'package:xpenc/data/database.dart';
import 'package:xpenc/data/investments_db.dart';
import 'package:xpenc/data/providers.dart';
import 'package:xpenc/features/investments/holding_detail_screen.dart';
import 'package:xpenc/features/investments/investments_math.dart';
import 'package:xpenc/features/investments/investments_screen.dart';

/// Investments: groups of holdings at prices the person enters.
void main() {
  late AppDatabase db;

  setUp(() => db = AppDatabase(NativeDatabase.memory()));
  tearDown(() => db.close());

  Future<int> stocks() =>
      db.addInvestmentGroup(name: 'Stocks', colorValue: 0xFF2563EB);

  Future<HoldingRow> holding(int id) async =>
      (await db.watchHoldings().first).singleWhere((h) => h.id == id);

  group('the money', () {
    test('value, invested and floating profit', () async {
      final g = await stocks();
      final id = await db.addHolding(
        groupId: g,
        name: 'Reliance',
        symbol: 'reliance',
        quantity: 10,
        buyPrice: 2400,
        currentPrice: 2650.5,
        boughtAt: DateTime(2026, 1, 10),
      );
      final h = await holding(id);
      expect(h.symbol, 'RELIANCE');
      expect(h.invested, Money.fromRupees(24000));
      expect(h.value, Money.fromRupees(26505));
      expect(h.floating, Money.fromRupees(2505));
      expect(h.floatingPct, closeTo(10.4375, 1e-9));
    });

    test('crypto: fractions of a coin, rounded to paise once', () async {
      final g = await db.addInvestmentGroup(name: 'Crypto', colorValue: 0);
      final id = await db.addHolding(
        groupId: g,
        name: 'Bitcoin',
        quantity: 0.0025,
        buyPrice: 5000000,
        currentPrice: 5432100.55,
        boughtAt: DateTime(2026, 1, 1),
      );
      final h = await holding(id);
      expect(h.invested, Money.fromRupees(12500));
      expect(h.value, const Money(1358025)); // 13,580.25
    });

    test('buying more averages the price', () async {
      final g = await stocks();
      final id = await db.addHolding(
        groupId: g,
        name: 'TCS',
        quantity: 10,
        buyPrice: 100,
        boughtAt: DateTime(2026, 1, 1),
      );
      await db.buyMore(id, quantity: 10, price: 200);
      final h = await holding(id);
      expect(h.quantity, 20);
      expect(h.buyPrice, 150);
      expect(h.currentPrice, 200);
      expect(h.invested, Money.fromRupees(3000));
    });

    test('selling books profit at the average and keeps it', () async {
      final g = await stocks();
      final id = await db.addHolding(
        groupId: g,
        name: 'Infosys',
        quantity: 10,
        buyPrice: 100,
        boughtAt: DateTime(2026, 1, 1),
      );
      final booked = await db.sellHolding(id, quantity: 4, price: 130);
      expect(booked, Money.fromRupees(120));
      var h = await holding(id);
      expect(h.quantity, 6);
      expect(h.buyPrice, 100);
      expect(h.isClosed, isFalse);

      expect(
        () => db.sellHolding(id, quantity: 7, price: 130),
        throwsArgumentError,
      );

      final loss = await db.sellHolding(id, quantity: 6, price: 90);
      expect(loss, Money.fromRupees(-60));
      h = await holding(id);
      expect(h.isClosed, isTrue);
      expect(h.quantity, 0);
      expect(h.realizedPnl, Money.fromRupees(60));

      final t = portfolioTotals([h]);
      expect(t.count, 0);
      expect(t.value, const Money.zero());
      expect(t.realized, Money.fromRupees(60));
    });

    test('a bad quantity or price is refused', () async {
      final g = await stocks();
      for (final (q, p) in [(0.0, 10.0), (-1.0, 10.0), (1.0, -5.0)]) {
        expect(
          () => db.addHolding(
            groupId: g,
            name: 'X',
            quantity: q,
            buyPrice: p,
            boughtAt: DateTime(2026),
          ),
          throwsArgumentError,
          reason: '$q @ $p',
        );
      }
    });

    test('the timeline replays buys, prices and sells', () async {
      final g = await stocks();
      final id = await db.addHolding(
        groupId: g,
        name: 'HDFC',
        quantity: 10,
        buyPrice: 100,
        boughtAt: DateTime(2026, 1, 1),
      );
      await db.updateHoldingPrice(id, 120, at: DateTime(2026, 2, 1));
      await db.buyMore(id, quantity: 10, price: 140, at: DateTime(2026, 3, 1));
      await db.sellHolding(id, quantity: 5, price: 150, at: DateTime(2026, 4, 1));

      final points = portfolioTimeline(
        await db.watchHoldings().first,
        await db.watchHoldingEvents().first,
        now: DateTime(2026, 5, 1),
      );
      expect([for (final p in points) p.value], [
        Money.fromRupees(1000), // 10 @ 100
        Money.fromRupees(1200), // 10 @ 120
        Money.fromRupees(2800), // 20 @ 140
        Money.fromRupees(2250), // 15 @ 150
        Money.fromRupees(2250), // today
      ]);
      expect(points[2].invested, Money.fromRupees(2400)); // 20 @ 120 avg
      expect(points[3].invested, Money.fromRupees(1800)); // 15 @ 120 avg
    });

    test('deleting a group takes its holdings and history', () async {
      final g = await stocks();
      await db.addHolding(
        groupId: g,
        name: 'A',
        quantity: 1,
        buyPrice: 1,
        boughtAt: DateTime(2026),
      );
      await db.deleteInvestmentGroup(g);
      expect(await db.watchHoldings().first, isEmpty);
      expect(await db.watchHoldingEvents().first, isEmpty);
      expect(await db.watchInvestmentGroups().first, isEmpty);
    });

    test('a backup carries them across', () async {
      final g = await stocks();
      final id = await db.addHolding(
        groupId: g,
        name: 'Wipro',
        quantity: 3,
        buyPrice: 400,
        boughtAt: DateTime(2026, 1, 1),
      );
      await db.updateHoldingPrice(id, 450);
      final dump = await db.exportAll();

      final other = AppDatabase(NativeDatabase.memory());
      addTearDown(other.close);
      await other.importAll(dump);
      final h = (await other.watchHoldings().first).single;
      expect(h.name, 'Wipro');
      expect(h.currentPrice, 450);
      expect((await other.watchHoldingEvents().first).length, 2);
      expect((await other.watchInvestmentGroups().first).single.name, 'Stocks');
    });
  });

  group('screens', () {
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
      for (var i = 0; i < 4; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 60)),
        );
        await tester.pump(const Duration(milliseconds: 100));
      }
    }

    Future<void> unmount(WidgetTester tester) async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(Duration.zero);
    }

    testWidgets('empty: a preset makes a group', (tester) async {
      await pump(tester, const InvestmentsScreen());
      expect(find.text('Track your investments'), findsOneWidget);
      await tester.tap(find.byKey(const Key('investment-preset-Crypto')));
      for (var i = 0; i < 3; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 60)),
        );
        await tester.pump(const Duration(milliseconds: 100));
      }
      late List<InvestmentGroupRow> groups;
      await tester.runAsync(() async {
        groups = await db.watchInvestmentGroups().first;
      });
      expect(groups.single.name, 'Crypto');
      await unmount(tester);
    });

    testWidgets('with holdings: summary, chart, allocation and groups', (
      tester,
    ) async {
      await tester.runAsync(() async {
        final g = await stocks();
        final c = await db.addInvestmentGroup(name: 'Crypto', colorValue: 0);
        final id = await db.addHolding(
          groupId: g,
          name: 'Reliance',
          quantity: 10,
          buyPrice: 2400,
          boughtAt: DateTime.now().subtract(const Duration(days: 40)),
        );
        await db.updateHoldingPrice(id, 2600);
        await db.addHolding(
          groupId: c,
          name: 'Bitcoin',
          quantity: 0.01,
          buyPrice: 5000000,
          currentPrice: 4500000,
          boughtAt: DateTime.now().subtract(const Duration(days: 10)),
        );
      });
      await pump(tester, const InvestmentsScreen());
      expect(tester.takeException(), isNull);
      expect(find.byKey(const Key('investments-summary')), findsOneWidget);
      expect(find.text('₹71,000.00'), findsOneWidget); // 26,000 + 45,000
      expect(find.byKey(const Key('investments-allocation')), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('Bitcoin'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Reliance'), findsOneWidget);

      await tester.ensureVisible(find.text('Profit / loss'));
      await tester.pump(const Duration(milliseconds: 100));
      await tester.tap(find.text('Profit / loss'));
      await tester.pump();
      expect(tester.takeException(), isNull);
      await unmount(tester);
    });

    testWidgets('a holding\'s page: sell some, history shows it', (
      tester,
    ) async {
      late int id;
      await tester.runAsync(() async {
        final g = await stocks();
        id = await db.addHolding(
          groupId: g,
          name: 'TCS',
          quantity: 10,
          buyPrice: 100,
          currentPrice: 120,
          boughtAt: DateTime.now().subtract(const Duration(days: 5)),
        );
      });
      await pump(tester, HoldingDetailScreen(holdingId: id));
      expect(tester.takeException(), isNull);
      expect(find.text('₹1,200.00'), findsWidgets);

      await tester.tap(find.byKey(const Key('holding-sell')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.enterText(find.byKey(const Key('trade-qty')), '4');
      await tester.pump();
      await tester.tap(find.byKey(const Key('trade-save')));
      for (var i = 0; i < 4; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 60)),
        );
        await tester.pump(const Duration(milliseconds: 100));
      }
      late HoldingRow h;
      await tester.runAsync(() async => h = await holding(id));
      expect(h.quantity, 6);
      expect(h.realizedPnl, Money.fromRupees(80));
      await tester.scrollUntilVisible(
        find.textContaining('Sold 4 at 120'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.textContaining('Sold 4 at 120'), findsOneWidget);
      await unmount(tester);
    });
  });
}
