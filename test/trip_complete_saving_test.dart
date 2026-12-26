import 'dart:convert';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:xpenc/core/money.dart';
import 'package:xpenc/core/theme/app_theme.dart';
import 'package:xpenc/data/database.dart';
import 'package:xpenc/data/mode_providers.dart';
import 'package:xpenc/data/modes_db.dart';
import 'package:xpenc/data/providers.dart';
import 'package:xpenc/data/tables.dart';
import 'package:xpenc/features/modes/mode_detail_screen.dart';
import 'package:xpenc/features/modes/modes_screen.dart';
import 'package:xpenc/features/share/share_models.dart';
import 'package:xpenc/features/share/share_pdfs.dart';

/// Trips & events: completing one, what it did to its accounts, and saving
/// up for one that's still ahead.
void main() {
  Money r(int rupees) => Money.fromRupees(rupees);
  late AppDatabase db;

  setUp(() => db = AppDatabase(NativeDatabase.memory()));
  tearDown(() => db.close());

  Future<int> cashId() async => (await db.watchAccounts().first)
      .firstWhere((a) => a.type == AccountType.cash)
      .id;
  Future<int> foodId() async =>
      (await db.watchCategories(CategoryKind.expense).first).first.id;
  Future<int> bank(int rupees) => db.addAccount(
    name: 'Bank',
    type: AccountType.bank,
    colorValue: 1,
    iconKey: 'bank',
    openingBalance: r(rupees),
  );
  Future<int> trip({DateTime? start, DateTime? end, Set<int>? accounts}) =>
      db.addMode(
        name: 'Goa',
        iconKey: 'luggage',
        colorValue: 0xFF0EA5E9,
        startDate: start,
        endDate: end,
        accountIds: accounts ?? const {},
      );
  Future<void> spend(int account, int rupees, DateTime on, {int? mode}) async =>
      db.addTransaction(
        type: TxType.expense,
        amount: r(rupees),
        accountId: account,
        categoryId: await foodId(),
        date: on,
        modeId: mode,
      );

  group('completing', () {
    test('closes it now, or on its planned end when that has passed', () async {
      final late = await trip(
        start: DateTime(2026, 12, 1),
        end: DateTime(2026, 12, 5),
      );
      await db.completeMode(late, now: DateTime(2026, 12, 20, 15));
      var m = (await db.modeById(late))!;
      expect(m.status, ModeStatus.ended);
      expect(m.endedAt, DateTime(2026, 12, 5));

      final early = await trip(end: DateTime(2026, 12, 25));
      await db.startMode(early);
      await db.completeMode(early, now: DateTime(2026, 12, 20, 15));
      m = (await db.modeById(early))!;
      expect(m.endedAt, DateTime(2026, 12, 20, 15));
      expect(await db.activeModeId(), isNull);

      await db.startMode(early);
      expect((await db.modeById(early))!.status, ModeStatus.active);
    });

    test('one dated ahead ran from its first entry', () async {
      final id = await trip(start: DateTime(2027, 12, 1));
      await spend(await cashId(), 500, DateTime(2026, 12, 10), mode: id);
      await db.completeMode(id, now: DateTime(2026, 12, 20));
      final m = (await db.modeById(id))!;
      expect(m.startedAt, DateTime(2026, 12, 10));
      expect(m.endedAt, DateTime(2026, 12, 20));
    });

    test('is offered once its time has come, never for one ahead', () async {
      final now = DateTime(2026, 12, 26);
      final ahead = await trip(start: DateTime(2027, 12, 1));
      final past = await trip(start: DateTime(2026, 12, 1));
      expect(canCompleteMode((await db.modeById(ahead))!, now), isFalse);
      expect(canCompleteMode((await db.modeById(past))!, now), isTrue);
      await db.completeMode(past, now: now);
      expect(canCompleteMode((await db.modeById(past))!, now), isFalse);
    });
  });

  test('before, after, the trip\'s part and the rest', () async {
    final b = await bank(50000);
    final cash = await cashId();
    final id = await trip(accounts: {b});
    await spend(b, 4000, DateTime(2026, 11, 1), mode: id); // the flight
    await spend(b, 1000, DateTime(2026, 11, 20)); // everyday, before
    await spend(b, 6000, DateTime(2026, 12, 2, 13), mode: id);
    await spend(b, 500, DateTime(2026, 12, 3)); // everyday, during
    await spend(b, 700, DateTime(2026, 12, 9)); // everyday, after
    await db.addTransaction(
      type: TxType.transfer,
      amount: r(2000),
      accountId: b,
      toAccountId: cash,
      date: DateTime(2026, 12, 2),
      modeId: id,
    );
    final txs = await db.select(db.transactions).get();
    final v = modeBalances(
      accounts: await db.select(db.accounts).get(),
      txs: txs,
      own: txs.where((t) => t.modeId == id).toList(),
      limitedTo: {b},
      start: DateTime(2026, 12, 1, 18),
      end: DateTime(2026, 12, 5),
    );
    final line = v.lines.firstWhere((l) => l.accountId == b);
    expect(line.before, r(45000));
    expect(line.after, r(36500));
    expect(line.trip, r(-8000));
    expect(line.other, r(-500));
    expect(v.outside, r(4000));
    final c = v.lines.firstWhere((l) => l.accountId == cash);
    expect(c.trip, r(2000));
    expect(c.after - c.before, r(2000));
  });

  group('the monthly amount', () {
    test('counts deposits before the day and rounds up', () {
      final first = DateTime(2027, 1, 1);
      final by = DateTime(2027, 12, 1);
      expect(tripDepositCount(first, by), 11);
      expect(tripMonthlySaving(r(60000), first, by), r(5455));
      expect(tripDepositCount(DateTime(2027, 1, 31), DateTime(2027, 4, 1)), 3);
    });
    test('nothing to say without a date, time or money left', () {
      final first = DateTime(2027, 1, 1);
      expect(tripMonthlySaving(r(100), first, null), isNull);
      expect(tripMonthlySaving(r(100), first, first), isNull);
      expect(
        tripMonthlySaving(const Money.zero(), first, DateTime(2027, 5)),
        isNull,
      );
    });
  });

  group('saving up', () {
    Future<({int mode, int goal, int bank})> plan({
      int target = 60000,
      int monthly = 5455,
    }) async {
      final b = await bank(500000);
      final id = await trip(start: DateTime(2027, 12, 1));
      final goal = await db.saveForMode(
        modeId: id,
        target: r(target),
        by: DateTime(2027, 12, 1),
        auto: true,
        fromAccountId: b,
        monthly: r(monthly),
        firstDeposit: DateTime(2027, 1, 1),
      );
      return (mode: id, goal: goal, bank: b);
    }

    Future<Money> saved(int goal) async => (await (db.select(
      db.accounts,
    )..where((a) => a.id.equals(goal))).getSingle()).currentBalance;
    Future<RecurringRuleRow> rule() => db.select(db.recurringRules).getSingle();

    test('fills the goal monthly and stops at the start date', () async {
      final p = await plan();
      await db.runDueRecurringRules(now: DateTime(2028, 3, 1));
      expect(await saved(p.goal), r(5455 * 11));
      expect((await rule()).isActive, isFalse);
    });

    test('stops when the goal is full', () async {
      final p = await plan(target: 10000, monthly: 5000);
      await db.runDueRecurringRules(now: DateTime(2027, 11, 1));
      expect(await saved(p.goal), r(10000));
      expect((await rule()).isActive, isFalse);
    });

    test('changing the plan keeps one goal and one rule', () async {
      final p = await plan();
      final again = await db.saveForMode(
        modeId: p.mode,
        target: r(80000),
        auto: true,
        fromAccountId: p.bank,
        monthly: r(9000),
        firstDeposit: DateTime(2027, 2, 1),
      );
      expect(again, p.goal);
      expect((await rule()).amount, r(9000));
      expect(
        (await db.select(db.goalDetails).getSingle()).targetAmount,
        r(80000),
      );
      await db.saveForMode(modeId: p.mode, target: r(80000));
      expect((await rule()).isActive, isFalse);
    });

    test('starting, completing or deleting the trip pauses it', () async {
      final p = await plan();
      await db.startMode(p.mode);
      expect((await rule()).isActive, isFalse);
      await db.setRecurringActive((await rule()).id, true);
      await db.completeMode(p.mode);
      expect((await rule()).isActive, isFalse);
      await db.setRecurringActive((await rule()).id, true);
      await db.deleteMode(p.mode);
      expect((await rule()).isActive, isFalse);
      expect(await db.select(db.goalDetails).get(), hasLength(1));
    });

    test('deleting the rule or the goal lets go of it', () async {
      final p = await plan();
      await db.deleteRecurringRule((await rule()).id);
      expect((await db.modeById(p.mode))!.savingRuleId, isNull);
      await db.deleteAccount(p.goal);
      expect((await db.modeById(p.mode))!.goalAccountId, isNull);
    });

    test('survives a backup, and clearing the ledger', () async {
      final p = await plan();
      final dump =
          jsonDecode(jsonEncode(await db.exportAll())) as Map<String, dynamic>;
      final other = AppDatabase(NativeDatabase.memory());
      addTearDown(other.close);
      await other.importAll(dump);
      final m = (await other.modeById(p.mode))!;
      expect(m.goalAccountId, p.goal);
      expect(m.savingRuleId, (await rule()).id);
      // Restoring over a ledger that has one works as well.
      await other.importAll(dump);
      await other.clearAllData();
      expect(await other.select(other.modes).get(), isEmpty);
    });

    test('refuses a plan with a piece missing', () async {
      final id = await trip();
      expect(
        () => db.saveForMode(modeId: id, target: const Money.zero()),
        throwsArgumentError,
      );
      await expectLater(
        db.saveForMode(modeId: id, target: r(10), auto: true, monthly: r(1)),
        throwsArgumentError,
      );
      expect(await db.select(db.goalDetails).get(), isEmpty);
    });
  });

  group('on screen', () {
    Future<void> settle(WidgetTester tester) async {
      for (var i = 0; i < 4; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 100)),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));
      }
    }

    Future<void> pump(WidgetTester tester, Widget screen) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 3.0;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [dbProvider.overrideWithValue(db)],
          child: MaterialApp(
            theme: AppTheme.light,
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(
                context,
              ).copyWith(textScaler: const TextScaler.linear(1.3)),
              child: child!,
            ),
            home: screen,
          ),
        ),
      );
      await settle(tester);
    }

    Future<void> unmount(WidgetTester tester) async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(Duration.zero);
    }

    testWidgets('a trip that is over offers Complete in every layout', (
      tester,
    ) async {
      // Never switched on, its dates behind it.
      await tester.runAsync(
        () => trip(start: DateTime(2026, 1, 5), end: DateTime(2026, 1, 9)),
      );
      for (final view in ModesViewMode.values) {
        await tester.runAsync(() => db.setModesViewMode(view));
        await pump(tester, const ModesScreen());
        final button = view == ModesViewMode.grid
            ? find.byTooltip('Complete')
            : find.text('Complete');
        expect(button, findsOneWidget, reason: view.name);
        await tester.tap(button);
        await settle(tester);
        expect(find.text('Complete Goa?'), findsOneWidget, reason: view.name);
        await tester.tap(find.text('Cancel'));
        await settle(tester);
        expect(tester.takeException(), isNull, reason: view.name);
        await unmount(tester);
      }
    });

    testWidgets('a completed trip sits under Completed', (tester) async {
      await tester.runAsync(() async {
        await db.completeMode(await trip());
        await db.addMode(name: 'Diwali', iconKey: 'gift', colorValue: 1);
      });
      for (final view in ModesViewMode.values) {
        await tester.runAsync(() => db.setModesViewMode(view));
        await pump(tester, const ModesScreen());
        expect(find.text('Diwali'), findsOneWidget);
        expect(find.text('Goa'), findsNothing);
        await tester.tap(find.text('Completed · 1'));
        await settle(tester);
        expect(find.text('Goa'), findsOneWidget);
        expect(tester.takeException(), isNull);
        await unmount(tester);
      }
    });

    testWidgets('its page: people, before and after, PDF, reopen', (
      tester,
    ) async {
      final id = (await tester.runAsync(() async {
        final b = await bank(50000);
        final asha = await db.addPerson('Asha');
        final id = await db.addMode(
          name: 'Goa',
          iconKey: 'luggage',
          colorValue: 0xFF0EA5E9,
          accountIds: {b},
          personIds: {asha},
        );
        await db.startMode(id);
        await spend(b, 6000, DateTime.now(), mode: id);
        await db.completeMode(id);
        return id;
      }))!;
      await pump(tester, ModeDetailScreen(modeId: id));
      expect(find.text('Share as PDF'), findsOneWidget);
      expect(find.text('Reopen'), findsOneWidget);
      expect(find.text('Complete'), findsNothing);
      for (final t in ['Before', 'After', 'On the trip', 'Asha']) {
        await tester.scrollUntilVisible(
          find.text(t),
          200,
          scrollable: find.byType(Scrollable).first,
        );
      }
      expect(tester.takeException(), isNull);
      await unmount(tester);
    });

    testWidgets('a trip ahead is set up to save in one sheet', (tester) async {
      final now = DateTime.now();
      final start = DateTime(now.year + 1, now.month);
      final id = (await tester.runAsync(() async {
        final b = await bank(500000);
        return db.addMode(
          name: 'Goa',
          iconKey: 'luggage',
          colorValue: 0xFF0EA5E9,
          startDate: start,
          budget: r(60000),
          accountIds: {b},
        );
      }))!;
      await pump(tester, ModeDetailScreen(modeId: id));
      expect(find.text('Complete'), findsNothing);
      await tester.scrollUntilVisible(
        find.text('Bank'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.scrollUntilVisible(
        find.text('Start saving'),
        -200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.text('Start saving'));
      await settle(tester);
      String text(String key) =>
          tester.widget<TextField>(find.byKey(Key(key))).controller!.text;
      expect(text('tripSavingTarget'), '60000');
      expect(text('tripSavingMonthly'), '5455');
      await tester.ensureVisible(find.byKey(const Key('tripSavingFrom')));
      await tester.tap(find.byKey(const Key('tripSavingFrom')));
      await settle(tester);
      await tester.tap(find.text('Bank').last);
      await settle(tester);
      await tester.ensureVisible(find.text('Save the plan'));
      await tester.tap(find.text('Save the plan'));
      await settle(tester);
      expect(find.text('Change the plan'), findsOneWidget);
      final rule = (await tester.runAsync(
        () => db.select(db.recurringRules).getSingle(),
      ))!;
      expect(rule.amount, r(5455));
      expect(tester.takeException(), isNull);
      await unmount(tester);
    });
  });

  test('the PDF builds with balances, foreign ones too', () async {
    final pdf = await buildModeSummaryPdf(
      ModeShare(
        name: 'Goa',
        colorValue: 1,
        dates: '1–5 Dec',
        spent: r(6000),
        budget: null,
        planned: const Money.zero(),
        days: 5,
        perDay: r(1200),
        count: 1,
        categories: const [],
        accounts: const [],
        people: const [],
        plannedCosts: const [],
        lines: const [],
        balances: [
          for (final code in [null, 'USD'])
            (
              name: 'Bank',
              currencyCode: code,
              before: r(50000),
              after: r(44000),
              trip: r(-6000),
            ),
        ],
      ),
    );
    expect(pdf.length, greaterThan(1000));
  });
}
