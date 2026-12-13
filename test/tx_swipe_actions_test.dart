import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:xpenc/core/money.dart';
import 'package:xpenc/core/theme/app_theme.dart';
import 'package:xpenc/data/database.dart';
import 'package:xpenc/data/providers.dart';
import 'package:xpenc/data/tables.dart';
import 'package:xpenc/features/transactions/swipe_actions_screen.dart';
import 'package:xpenc/features/transactions/transactions_screen.dart';
import 'package:xpenc/features/transactions/tx_swipe_action.dart';

/// GitHub #243: swiping a transaction does what was picked for that side.
void main() {
  group('parseTxSwipeActions', () {
    test('null is Delete on the left, nothing on the right', () {
      expect(parseTxSwipeActions(null), defaultTxSwipeActions);
    });

    test('reads both sides, unknown ones falling back', () {
      expect(parseTxSwipeActions('edit,duplicate'), (
        left: TxSwipeAction.edit,
        right: TxSwipeAction.duplicate,
      ));
      expect(parseTxSwipeActions('warp,share'), (
        left: TxSwipeAction.delete,
        right: TxSwipeAction.share,
      ));
      expect(
        storeTxSwipeActions((
          left: TxSwipeAction.none,
          right: TxSwipeAction.edit,
        )),
        'none,edit',
      );
    });
  });

  late AppDatabase db;
  setUp(() => db = AppDatabase(NativeDatabase.memory()));
  tearDown(() => db.close());

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 4; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pump(const Duration(milliseconds: 200));
    }
  }

  Future<void> unmount(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(Duration.zero);
  }

  Future<void> pumpList(WidgetTester tester, {TxSwipeActions? swipe}) async {
    await tester.runAsync(() async {
      if (swipe != null) await db.setTxSwipeActions(swipe);
      final cash = (await db.watchAccounts().first)
          .firstWhere((a) => a.type == AccountType.cash)
          .id;
      await db.addTransaction(
        type: TxType.expense,
        amount: Money.fromRupees(100),
        accountId: cash,
        date: DateTime.now(),
        note: 'Coffee',
      );
    });
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [dbProvider.overrideWithValue(db)],
        child: MaterialApp(
          theme: AppTheme.light,
          home: const TransactionsScreen(),
        ),
      ),
    );
    await settle(tester);
  }

  Future<void> swipe(WidgetTester tester, double dx) async {
    await tester.drag(find.text('Coffee'), Offset(dx, 0));
    await settle(tester);
  }

  testWidgets('untouched: a left swipe shows Delete', (tester) async {
    await pumpList(tester);
    await swipe(tester, -300);
    expect(find.byKey(const ValueKey('swipe-action-delete')), findsOneWidget);
    await unmount(tester);
  });

  testWidgets('untouched: a right swipe shows nothing', (tester) async {
    await pumpList(tester);
    await swipe(tester, 300);
    expect(find.byKey(const ValueKey('swipe-action-delete')), findsNothing);
    expect(find.byKey(const ValueKey('swipe-action-edit')), findsNothing);
    await unmount(tester);
  });

  const picked = (left: TxSwipeAction.duplicate, right: TxSwipeAction.edit);

  testWidgets('picked: a right swipe shows its action', (tester) async {
    await pumpList(tester, swipe: picked);
    await swipe(tester, 300);
    expect(find.byKey(const ValueKey('swipe-action-edit')), findsOneWidget);
    expect(find.byKey(const ValueKey('swipe-action-delete')), findsNothing);
    await unmount(tester);
  });

  testWidgets('picked: a left swipe shows its action', (tester) async {
    await pumpList(tester, swipe: picked);
    await swipe(tester, -300);
    expect(
      find.byKey(const ValueKey('swipe-action-duplicate')),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey('swipe-action-delete')), findsNothing);
    await unmount(tester);
  });

  testWidgets('the settings page saves each side, and resets', (
    tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [dbProvider.overrideWithValue(db)],
        child: MaterialApp(
          theme: AppTheme.light,
          home: const SwipeActionsScreen(),
        ),
      ),
    );
    await settle(tester);
    Future<String?> stored() async =>
        (await tester.runAsync(() => db.getSettings()))!.txSwipeActions;

    await tester.ensureVisible(find.byKey(const ValueKey('swipe-right-edit')));
    await settle(tester);
    await tester.tap(find.byKey(const ValueKey('swipe-right-edit')));
    await settle(tester);
    expect(await stored(), 'delete,edit');

    await tester.ensureVisible(find.byKey(const ValueKey('swipe-left-none')));
    await settle(tester);
    await tester.tap(find.byKey(const ValueKey('swipe-left-none')));
    await settle(tester);
    expect(await stored(), 'none,edit');

    await tester.tap(find.byKey(const ValueKey('swipe-reset')));
    await settle(tester);
    expect(await stored(), isNull);
    await unmount(tester);
  });
}
