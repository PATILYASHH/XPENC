import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:xpenc/core/money.dart';
import 'package:xpenc/core/theme/app_theme.dart';
import 'package:xpenc/data/database.dart';
import 'package:xpenc/data/providers.dart';
import 'package:xpenc/data/tables.dart';
import 'package:xpenc/features/transactions/transaction_detail_screen.dart';

/// GitHub #224 — a refund's payee was saved (income takes a payee since #62)
/// but the transaction page only showed the Payee row for money out.
void main() {
  late AppDatabase db;

  setUp(() => db = AppDatabase(NativeDatabase.memory()));
  tearDown(() => db.close());

  Future<void> pump(WidgetTester tester, int txId) async {
    tester.view.physicalSize = const Size(1080, 2400); // 360 x 800 dp
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [dbProvider.overrideWithValue(db)],
        child: MaterialApp(
          theme: AppTheme.light,
          home: TransactionDetailScreen(transactionId: txId),
        ),
      ),
    );
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 200)),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
  }

  Future<int> add(WidgetTester tester, TxType type, CategoryKind kind) async {
    late int id;
    await tester.runAsync(() async {
      final cashId = (await db.watchAccounts().first)
          .firstWhere((a) => a.type == AccountType.cash)
          .id;
      final categoryId = (await db.watchCategories(kind).first).first.id;
      id = await db.addTransaction(
        type: type,
        amount: Money.fromRupees(1839),
        accountId: cashId,
        categoryId: categoryId,
        date: DateTime.now(),
        payee: 'Decathlon',
      );
    });
    return id;
  }

  testWidgets('money in shows its payee', (tester) async {
    final id = await add(tester, TxType.income, CategoryKind.income);
    await pump(tester, id);
    expect(tester.takeException(), isNull);
    expect(find.text('Payee'), findsOneWidget);
    expect(find.text('Decathlon'), findsOneWidget);

    // Unmount so drift's stream timers don't outlive the test.
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(Duration.zero);
  });

  testWidgets('money out still shows its payee', (tester) async {
    final id = await add(tester, TxType.expense, CategoryKind.expense);
    await pump(tester, id);
    expect(tester.takeException(), isNull);
    expect(find.text('Payee'), findsOneWidget);
    expect(find.text('Decathlon'), findsOneWidget);

    // Unmount so drift's stream timers don't outlive the test.
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(Duration.zero);
  });
}
