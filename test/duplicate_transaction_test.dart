import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:xpenc/core/money.dart';
import 'package:xpenc/data/database.dart';
import 'package:xpenc/data/tables.dart';
import 'package:xpenc/features/transactions/duplicate_transaction.dart';

/// Duplicate (GitHub #92) makes a copy dated today; one from another day can
/// keep that day instead (GitHub #230) — two items, no dialog (GitHub #241).
void main() {
  late AppDatabase db;
  setUp(() => db = AppDatabase(NativeDatabase.memory()));
  tearDown(() => db.close());

  Future<TransactionRow> tx(DateTime date) async {
    final cash = (await db.watchAccounts().first)
        .firstWhere((a) => a.type == AccountType.cash)
        .id;
    final id = await db.addTransaction(
      type: TxType.expense,
      amount: Money.fromRupees(40),
      accountId: cash,
      date: date,
    );
    return (await db.transactionById(id))!;
  }

  test('the route asks to keep the date only when told to', () {
    expect(duplicateRoute(7), '/add?duplicate=7');
    expect(duplicateRoute(7, keepDate: true), '/add?duplicate=7&keepDate=1');
  });

  test(
    "only another day's transaction has a date of its own to keep",
    () async {
      expect(offersKeepDate(await tx(DateTime.now())), isFalse);
      expect(offersKeepDate(await tx(DateTime(2020, 7, 8))), isTrue);
    },
  );

  Future<List<bool>> pumpTiles(WidgetTester tester, TransactionRow row) async {
    final picked = <bool>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ListView(children: duplicateTiles(row, onPick: picked.add)),
        ),
      ),
    );
    return picked;
  }

  testWidgets("another day's transaction: today's copy, or on 8 Jul 2020", (
    tester,
  ) async {
    final row = (await tester.runAsync(() => tx(DateTime(2020, 7, 8))))!;
    final picked = await pumpTiles(tester, row);
    expect(find.text('Duplicate on original date'), findsOneWidget);
    expect(find.text('8 Jul 2020 · same details'), findsOneWidget);
    await tester.tap(find.byKey(const Key('duplicate-today')));
    await tester.tap(find.byKey(const Key('duplicate-keep-date')));
    expect(picked, [false, true]);
  });

  testWidgets("today's transaction: just the one Duplicate", (tester) async {
    final row = (await tester.runAsync(() => tx(DateTime.now())))!;
    await pumpTiles(tester, row);
    expect(find.byKey(const Key('duplicate-today')), findsOneWidget);
    expect(find.byKey(const Key('duplicate-keep-date')), findsNothing);
  });

  Future<List<String>> pumpButton(WidgetTester tester, TransactionRow row) async {
    final opened = <String>[];
    final router = GoRouter(
      routes: [
        GoRoute(
          path: '/',
          builder: (_, _) => Scaffold(
            appBar: AppBar(
              actions: [DuplicateButton(transactionId: row.id, tx: row)],
            ),
          ),
        ),
        GoRoute(
          path: '/add',
          builder: (_, state) {
            opened.add(state.uri.toString());
            return const Scaffold(body: Text('add'));
          },
        ),
      ],
    );
    await tester.pumpWidget(MaterialApp.router(routerConfig: router));
    return opened;
  }

  testWidgets("the page's Duplicate: another day's offers both, one tap each",
      (tester) async {
    final row = (await tester.runAsync(() => tx(DateTime(2020, 7, 8))))!;
    final opened = await pumpButton(tester, row);
    await tester.tap(find.byKey(const Key('duplicate-button')));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
    await tester.tap(find.byKey(const Key('duplicate-keep-date')));
    await tester.pumpAndSettle();
    expect(opened.single, '/add?duplicate=${row.id}&keepDate=1');
  });

  testWidgets("the page's Duplicate: today's copies straight away", (
    tester,
  ) async {
    final row = (await tester.runAsync(() => tx(DateTime.now())))!;
    final opened = await pumpButton(tester, row);
    await tester.tap(find.byKey(const Key('duplicate-button')));
    await tester.pumpAndSettle();
    expect(opened.single, '/add?duplicate=${row.id}');
  });
}
