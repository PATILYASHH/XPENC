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
import 'package:xpenc/features/savings/goal_interest.dart';
import 'package:xpenc/features/savings/savings_goal_detail_screen.dart';

/// Goals with a rate: fixed deposits, recurring deposits, savings schemes.
void main() {
  final start = DateTime(2025, 1, 1);
  final oneYear = DateTime(2026, 1, 1); // 365 days on

  group('growth', () {
    test('a year at 7% quarterly is the bank figure', () {
      final v = goalValueAt(
        [(date: start, amount: Money.fromRupees(100000))],
        7,
        GoalCompounding.quarterly,
        oneYear,
      );
      expect(v, const Money(10718590)); // ₹1,07,185.90
    });

    test('simple interest does not compound', () {
      final v = goalValueAt(
        [(date: start, amount: Money.fromRupees(100000))],
        7,
        GoalCompounding.simple,
        oneYear,
      );
      expect(v, Money.fromRupees(107000));
    });

    test('a later deposit earns from its own date', () {
      final v = goalValueAt(
        [
          (date: start, amount: Money.fromRupees(1000)),
          (date: oneYear, amount: Money.fromRupees(1000)),
        ],
        10,
        GoalCompounding.yearly,
        oneYear,
      );
      expect(v, Money.fromRupees(2100));
    });
  });

  group('a goal in the database', () {
    late AppDatabase db;
    late int cash;

    setUp(() async {
      db = AppDatabase(NativeDatabase.memory());
      cash = (await db.watchAccounts().first)
          .firstWhere((a) => a.type == AccountType.cash)
          .id;
    });
    tearDown(() => db.close());

    Future<int> fd({double? penalty, DateTime? lockUntil}) => db.addGoal(
      name: 'Bank FD',
      targetAmount: Money.fromRupees(120000),
      colorValue: 0xFF000000,
      iconKey: 'savings',
      interestRatePct: 7,
      compounding: GoalCompounding.quarterly,
      lockUntil: lockUntil ?? DateTime(2027, 1, 1),
      earlyPenaltyPct: penalty,
    );

    Future<List<TransactionRow>> goalTxs(int goal) async =>
        (await db.select(db.transactions).get())
            .where((t) => t.accountId == goal || t.toAccountId == goal)
            .toList();

    test('saves and reads back the rate, lock and penalty', () async {
      final goal = await fd(penalty: 1);
      final d = (await db.watchGoalDetail(goal).first)!;
      expect(d.interestRatePct, 7);
      expect(d.compounding, GoalCompounding.quarterly);
      expect(d.lockUntil, DateTime(2027, 1, 1));
      expect(d.earlyPenaltyPct, 1);
    });

    test('a penalty above the rate is refused', () async {
      expect(() => fd(penalty: 8), throwsArgumentError);
    });

    test('earned, recorded and what is left to record', () async {
      final goal = await fd(penalty: 1);
      await db.addTransaction(
        type: TxType.transfer,
        amount: Money.fromRupees(100000),
        accountId: cash,
        toAccountId: goal,
        date: start,
      );
      // Interest recorded on a goal with "Show in Money in / out" off.
      await db.addGoalInterest(
        goalAccountId: goal,
        amount: Money.fromRupees(5000),
        date: DateTime(2025, 12, 31),
      );

      final d = (await db.watchGoalDetail(goal).first)!;
      final s = goalInterestSummary(d, await goalTxs(goal), now: oneYear)!;
      expect(s.principal, Money.fromRupees(100000));
      expect(s.earnedSoFar, const Money(718590));
      expect(s.recorded, Money.fromRupees(5000));
      expect(s.unrecorded, const Money(218590));
      expect(s.maturity, DateTime(2027, 1, 1));
      expect(s.maturityValue!.paise, greaterThan(11400000));
      // 6% instead of 7% for the year so far.
      expect(s.breakCost!.paise, closeTo(718590 - 613636, 2));

      // The recorded interest really is in the goal, as income.
      final goalRow = (await db.watchAccounts().first).firstWhere(
        (a) => a.id == goal,
      );
      expect(goalRow.currentBalance, Money.fromRupees(105000));
    });

    test('a past lock shows no maturity or break cost', () async {
      final goal = await fd(penalty: 1, lockUntil: DateTime(2025, 6, 1));
      final d = (await db.watchGoalDetail(goal).first)!;
      final s = goalInterestSummary(d, const [], now: oneYear)!;
      expect(s.maturity, isNull);
      expect(s.breakCost, isNull);
    });

    test('a goal without a rate has no summary', () async {
      final goal = await db.addGoal(
        name: 'Trip',
        targetAmount: Money.fromRupees(1000),
        colorValue: 0xFF000000,
        iconKey: 'savings',
      );
      final d = (await db.watchGoalDetail(goal).first)!;
      expect(goalInterestSummary(d, const []), isNull);
    });
  });

  group('the goal page', () {
    late AppDatabase db;
    late int goal;

    setUp(() async {
      db = AppDatabase(NativeDatabase.memory());
      final cash = (await db.watchAccounts().first)
          .firstWhere((a) => a.type == AccountType.cash)
          .id;
      final now = DateTime.now();
      goal = await db.addGoal(
        name: 'Bank FD',
        targetAmount: Money.fromRupees(120000),
        colorValue: 0xFF000000,
        iconKey: 'savings',
        interestRatePct: 7,
        compounding: GoalCompounding.quarterly,
        lockUntil: DateTime(now.year + 2, now.month, 1),
        earlyPenaltyPct: 1,
      );
      await db.addTransaction(
        type: TxType.transfer,
        amount: Money.fromRupees(100000),
        accountId: cash,
        toAccountId: goal,
        date: now.subtract(const Duration(days: 365)),
      );
    });
    tearDown(() => db.close());

    Future<void> pump(WidgetTester tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 3.0;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [dbProvider.overrideWithValue(db)],
          child: MaterialApp(
            theme: AppTheme.light,
            home: SavingsGoalDetailScreen(goalId: goal),
          ),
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

    testWidgets('shows the terms and the estimate', (tester) async {
      await pump(tester);
      expect(find.byKey(const Key('goal-terms-card')), findsOneWidget);
      expect(find.text('7% · quarterly'), findsOneWidget);
      expect(find.text('Locked until'), findsOneWidget);
      expect(find.text('Interest earned so far'), findsOneWidget);
      expect(find.text('At maturity'), findsOneWidget);
      expect(find.text('Breaking it today costs'), findsOneWidget);
      await unmount(tester);
    });

    testWidgets('withdrawing while locked asks first', (tester) async {
      await pump(tester);
      await tester.tap(find.text('Withdraw'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('Still locked'), findsOneWidget);
      await tester.tap(find.text('Keep it locked'));
      for (var i = 0; i < 4; i++) {
        await tester.pump(const Duration(milliseconds: 200));
      }
      expect(find.text('Still locked'), findsNothing);
      await unmount(tester);
    });

    testWidgets('a transfer out of it on Add warns about the lock', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 3.0;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [dbProvider.overrideWithValue(db)],
          child: MaterialApp(
            theme: AppTheme.light,
            home: AddTransactionScreen(
              initialType: TxType.transfer,
              initialAccountId: goal,
            ),
          ),
        ),
      );
      for (var i = 0; i < 4; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 60)),
        );
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(find.byKey(const Key('lockedGoalWarning')), findsOneWidget);
      await unmount(tester);
    });

    testWidgets('Record interest credits the estimate to the goal', (
      tester,
    ) async {
      await pump(tester);
      final button = find.byKey(const Key('goal-record-interest'));
      await tester.scrollUntilVisible(
        button,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pump(const Duration(milliseconds: 100));
      await tester.tap(button);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.tap(find.byKey(const Key('goal-interest-save')));
      for (var i = 0; i < 4; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 60)),
        );
        await tester.pump(const Duration(milliseconds: 100));
      }

      late List<TransactionRow> income;
      await tester.runAsync(() async {
        income = (await db.select(db.transactions).get())
            .where((t) => t.type == TxType.income && t.accountId == goal)
            .toList();
      });
      expect(income, hasLength(1));
      // ~7.19% on ₹1,00,000 for the year.
      expect(income.single.amount.paise, closeTo(718590, 100));
      await unmount(tester);
    });
  });
}
