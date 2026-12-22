import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:xpenc/core/app_icons.dart';
import 'package:xpenc/core/group_split_math.dart';
import 'package:xpenc/core/money.dart';
import 'package:xpenc/core/theme/app_theme.dart';
import 'package:xpenc/data/database.dart';
import 'package:xpenc/data/mode_providers.dart';
import 'package:xpenc/data/modes_db.dart';
import 'package:xpenc/data/providers.dart';
import 'package:xpenc/data/tables.dart';
import 'package:xpenc/features/modes/mode_export.dart';
import 'package:xpenc/features/modes/mode_modules.dart';
import 'package:xpenc/features/modes/mode_people_screen.dart';
import 'package:xpenc/features/modes/mode_widgets.dart';
import 'package:xpenc/features/modes/modes_screen.dart';

/// GitHub #251 — Trips & events: who paid what, settling up inside a trip,
/// the CSV, the day-by-day bars, presets and the card layouts.
void main() {
  Money r(int rupees) => Money.fromRupees(rupees);

  group('computeTripMembers', () {
    test('paid and part per person, me always there', () {
      final m = computeTripMembers(
        expenses: [
          (payerId: null, amount: r(300)),
          (payerId: 7, amount: r(90)),
        ],
        shares: [
          (memberId: null, amount: r(100)),
          (memberId: 7, amount: r(100)),
          (memberId: 8, amount: r(100)),
          (memberId: null, amount: r(30)),
          (memberId: 7, amount: r(30)),
          (memberId: 8, amount: r(30)),
        ],
        mySolo: r(50),
      );
      expect(m[null], (paid: r(350), share: r(180)));
      expect(m[7], (paid: r(90), share: r(130)));
      expect(m[8], (paid: const Money.zero(), share: r(130)));
      // What everyone paid is what everyone's parts come to.
      final paid = m.values.fold(0, (a, s) => a + s.paid.paise);
      final share = m.values.fold(0, (a, s) => a + s.share.paise);
      expect(paid, share);
    });

    test('nothing split: just me and my own spends', () {
      final m = computeTripMembers(
        expenses: const [],
        shares: const [],
        mySolo: r(40),
      );
      expect(m.keys, [null]);
      expect(m[null], (paid: r(40), share: r(40)));
    });
  });

  group('ModeDailyBars.buckets', () {
    TransactionRow tx(DateTime d, int rupees, {TxType type = TxType.expense}) =>
        TransactionRow(
          id: d.day,
          type: type,
          amount: r(rupees),
          accountId: 1,
          date: d,
          createdAt: d,
          updatedAt: d,
          needsAmountReview: false,
          isNct: false,
        );

    test('one bar a day, gaps filled, only expenses', () {
      final b = ModeDailyBars.buckets([
        tx(DateTime(2026, 12, 1, 9), 100),
        tx(DateTime(2026, 12, 1, 20), 50),
        tx(DateTime(2026, 12, 3), 70),
        tx(DateTime(2026, 12, 2), 999, type: TxType.income),
      ]);
      expect(b.map((e) => e.$2.paise), [15000, 0, 7000]);
      expect(b.first.$1, DateTime(2026, 12, 1));
    });

    test('past five weeks, summed by week', () {
      final b = ModeDailyBars.buckets([
        tx(DateTime(2026, 1, 1), 10),
        tx(DateTime(2026, 1, 5), 10),
        tx(DateTime(2026, 3, 1), 10),
      ]);
      expect(b.length, (59 / 7).ceil());
      expect(b.first.$2, r(20));
    });
  });

  test('every preset starts with categories whose icons exist', () {
    expect(
      ModePreset.all.map((p) => p.key).toSet().length,
      ModePreset.all.length,
    );
    for (final p in ModePreset.all) {
      expect(AppIcons.isKnown(p.iconKey), isTrue, reason: p.iconKey);
      if (p.key != 'blank') expect(p.categories, isNotEmpty, reason: p.key);
      for (final (name, icon) in p.categories) {
        expect(AppIcons.isKnown(icon), isTrue, reason: '$name: $icon');
      }
    }
  });

  group('with a database', () {
    late AppDatabase db;
    setUp(() => db = AppDatabase(NativeDatabase.memory()));
    tearDown(() => db.close());

    Future<int> cashId() async => (await db.watchAccounts().first)
        .firstWhere((a) => a.type == AccountType.cash)
        .id;
    Future<int> foodId() async =>
        (await db.watchCategories(CategoryKind.expense).first).first.id;

    /// A trip with Asha and Ravi: I paid ₹300 split three ways, Asha paid
    /// ₹90 split three ways.
    Future<({int mode, int group, int asha, int ravi})> trip() async {
      final asha = await db.addPerson('Asha');
      final ravi = await db.addPerson('Ravi');
      final mode = await db.addMode(
        name: 'Goa trip',
        iconKey: 'luggage',
        colorValue: 0xFF0EA5E9,
        personIds: {asha, ravi},
      );
      await db.startMode(mode);
      final group = (await db.modeById(mode))!.groupId!;
      await db.addGroupExpense(
        groupId: group,
        amount: r(300),
        splitMethod: GroupSplitMethod.equal,
        date: DateTime.now(),
        note: 'Dinner',
        accountId: await cashId(),
        categoryId: await foodId(),
        participantIds: {null, asha, ravi},
      );
      await db.addGroupExpense(
        groupId: group,
        amount: r(90),
        splitMethod: GroupSplitMethod.equal,
        date: DateTime.now(),
        note: 'Taxi',
        payerId: asha,
        participantIds: {null, asha, ravi},
      );
      return (mode: mode, group: group, asha: asha, ravi: ravi);
    }

    test('a bill a friend paid joins the trip balance', () async {
      final t = await trip();
      final entries = await (db.select(
        db.personEntries,
      )..where((e) => e.personId.equals(t.asha))).get();
      // Asha owes me ₹100 for dinner, I owe her ₹30 for the taxi — both
      // in the trip.
      expect(entries, hasLength(2));
      expect(entries.every((e) => e.modeId == t.mode), isTrue);
    });

    test('providers: trip cost, members and settle-up plan', () async {
      final t = await trip();
      final c = ProviderContainer(
        overrides: [dbProvider.overrideWithValue(db)],
      );
      addTearDown(c.dispose);
      // Let the streams land.
      for (final p in [
        modesProvider,
        allTransactionsProvider,
        transactionGroupIdsProvider,
        groupExpensesProvider(t.group),
        groupExpenseSharesProvider(t.group),
        groupMembersProvider(t.group),
        allPersonEntriesProvider,
        personEntryGroupIdsProvider,
      ]) {
        c.listen(p, (_, _) {});
      }
      await Future<void>.delayed(const Duration(milliseconds: 200));

      final view = c.read(modeGroupViewProvider(t.mode));
      expect(view.total, r(390));
      expect(view.members[null], (paid: r(300), share: r(130)));
      expect(view.members[t.asha], (paid: r(90), share: r(130)));
      expect(view.members[t.ravi], (paid: const Money.zero(), share: r(130)));

      final settle = c.read(modeSettleProvider(t.mode));
      // I get back 170, Asha owes 40, Ravi owes 130.
      expect(settle.net[null], r(170));
      expect(settle.net[t.asha], -r(40));
      expect(settle.net[t.ravi], -r(130));
      expect(settle.plan, hasLength(2));
      expect(settle.plan.fold(0, (a, p) => a + p.amount.paise), r(170).paise);

      final csv = modeCsv(
        mode: c.read(modeMapProvider)[t.mode]!,
        transactions: await db.watchModeTransactions(t.mode).first,
        expenses: await db.watchGroupExpenses(t.group).first,
        shares: await db.watchGroupExpenseShares(t.group).first,
        members: view.members,
        balances: settle.net,
        accounts: const {},
        categories: const {},
        persons: {t.asha: 'Asha', t.ravi: 'Ravi'},
      );
      expect(csv, contains('Split bills'));
      expect(csv, contains('Date,Note,Paid by,Amount,You part,'));
      expect(csv, contains(',Taxi,Asha,90.00,30.00,30.00,30.00'));
      expect(csv, contains('Ravi,0.00,130.00,-130.00'));
    });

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
          () => Future<void>.delayed(const Duration(milliseconds: 120)),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));
      }
    }

    Future<void> unmount(WidgetTester tester) async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(Duration.zero);
    }

    testWidgets('People & settle up shows who paid what', (tester) async {
      final t = (await tester.runAsync(trip))!;
      await pump(tester, ModePeopleScreen(modeId: t.mode));
      expect(find.text('People & settle up'), findsOneWidget);
      expect(find.text('WHO PAID WHAT'), findsOneWidget);
      expect(find.text('Asha'), findsWidgets);
      expect(find.text('SETTLE UP'), findsOneWidget);
      expect(find.text('Split a bill'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await unmount(tester);
    });

    testWidgets('the list in cards, grid and list', (tester) async {
      (await tester.runAsync(trip))!;
      for (final v in ModesViewMode.values) {
        await tester.runAsync(() => db.setModesViewMode(v));
        await pump(tester, const ModesScreen());
        expect(find.text('Trips & events'), findsOneWidget);
        expect(find.text('Goa trip'), findsOneWidget, reason: v.name);
        expect(tester.takeException(), isNull, reason: v.name);
        await unmount(tester);
      }
    });
  });
}
