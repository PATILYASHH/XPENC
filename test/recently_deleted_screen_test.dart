import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:xpenc/core/money.dart';
import 'package:xpenc/core/theme/app_theme.dart';
import 'package:xpenc/data/database.dart';
import 'package:xpenc/data/providers.dart';
import 'package:xpenc/data/tables.dart';
import 'package:xpenc/features/transactions/recently_deleted_screen.dart';

/// GitHub #257: More → Recently deleted lists what was deleted, and Put
/// back returns it to the ledger.
void main() {
  late AppDatabase db;

  setUp(() => db = AppDatabase(NativeDatabase.memory()));
  tearDown(() => db.close());

  Future<void> settle(WidgetTester tester) async {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 200)),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
  }

  Future<void> pump(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [dbProvider.overrideWithValue(db)],
        child: MaterialApp(
          theme: AppTheme.light,
          home: const RecentlyDeletedScreen(),
        ),
      ),
    );
    await settle(tester);
  }

  Future<void> unmount(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(Duration.zero);
  }

  testWidgets('empty, it says what the page is for', (tester) async {
    await pump(tester);
    expect(find.textContaining('stays here for 30 days'), findsOneWidget);
    expect(find.byKey(const Key('emptyRecentlyDeleted')), findsNothing);
    await unmount(tester);
  });

  testWidgets('Put back returns a deleted transaction', (tester) async {
    late int trashId;
    await tester.runAsync(() async {
      final cash = (await db.watchAccounts().first).single.id;
      final food =
          (await db.watchCategories(CategoryKind.expense).first).first.id;
      final tx = await db.addTransaction(
        type: TxType.expense,
        amount: Money.fromRupees(180),
        accountId: cash,
        categoryId: food,
        date: DateTime(2026, 12, 20),
        note: 'Movie tickets',
      );
      trashId = (await db.deleteTransaction(tx))!;
    });
    await pump(tester);

    expect(find.text('Movie tickets'), findsOneWidget);
    expect(find.textContaining('Goes for good in 30 days'), findsOneWidget);

    await tester.tap(find.byKey(Key('restore-$trashId')));
    await settle(tester);

    expect(find.text('Movie tickets'), findsNothing);
    final back = await tester.runAsync(() => db.select(db.transactions).get());
    expect(back!.single.note, 'Movie tickets');
    await unmount(tester);
  });
}
