import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:xpenc/core/money.dart';
import 'package:xpenc/core/smart_tags.dart';
import 'package:xpenc/core/theme/app_theme.dart';
import 'package:xpenc/data/database.dart';
import 'package:xpenc/data/providers.dart';
import 'package:xpenc/data/tables.dart';
import 'package:xpenc/features/quick_entry/entry_memory.dart';
import 'package:xpenc/features/quick_entry/type_it_screen.dart';

/// "Type it" picks the bank from a slider of cards, splits one payment over
/// several accounts (GitHub #238), and fills in an entry from the last one
/// it names.
void main() {
  TransactionRow tx(
    int id,
    String? note, {
    String? payee,
    int account = 1,
    int? category,
    int rupees = 100,
    TxType type = TxType.expense,
    DateTime? date,
  }) => TransactionRow(
    id: id,
    type: type,
    amount: Money.fromRupees(rupees),
    accountId: account,
    categoryId: category,
    date: date ?? DateTime(2026, 12, id),
    note: note,
    payee: payee,
    isNct: false,
    needsAmountReview: false,
    createdAt: DateTime(2026, 12, id),
    updatedAt: DateTime(2026, 12, id),
  );

  group('past entries', () {
    test('group by name, newest figures, most used first', () {
      final memory = pastEntries([
        tx(1, 'Netflix', rupees: 499, category: 7),
        tx(3, 'netflix ', rupees: 649, category: 7, account: 2),
        tx(2, 'Milk', rupees: 30),
        tx(4, null, payee: 'Ramesh', rupees: 500),
        tx(5, null),
      ]);
      expect(memory.map((e) => e.key), ['netflix', 'ramesh', 'milk']);
      final netflix = memory.first;
      expect(netflix.uses, 2);
      expect(netflix.amount, Money.fromRupees(649));
      expect(netflix.accountId, 2);
      expect(netflix.categoryId, 7);
    });

    test('an exact name is a match; a start or a part is a suggestion', () {
      final memory = pastEntries([
        tx(1, 'Netflix'),
        tx(2, 'Netflix family'),
        tx(3, 'Petrol'),
      ]);
      final exact = matchPastEntries('NETFLIX', memory);
      expect(exact.exact?.label, 'Netflix');
      expect(exact.suggestions.map((e) => e.label), ['Netflix family']);

      final partial = matchPastEntries('net', memory);
      expect(partial.exact, isNull);
      expect(partial.suggestions, hasLength(2));

      expect(matchPastEntries('trol', memory).suggestions.single.label,
          'Petrol');
      expect(matchPastEntries('', memory).suggestions, isEmpty);
    });

    test('shareOut: typed legs keep theirs, the last takes the rest', () {
      final total = Money.fromRupees(100);
      expect(shareOut(total, [Money.fromRupees(60), null]), [
        Money.fromRupees(60),
        Money.fromRupees(40),
      ]);
      expect(shareOut(total, [Money.fromRupees(100), null]), isNull);
      expect(shareOut(total, [null, null]), isNull);
      expect(shareOut(total, [Money.fromRupees(100)]), isNull);
    });
  });

  group('word hints (GitHub #246)', () {
    const categories = [
      (id: 1, name: 'Food', income: false),
      (id: 2, name: 'Groceries', income: false),
      (id: 3, name: 'Salary', income: true),
    ];
    const keywords = [
      (word: 'supermarket', categoryId: 1),
      (word: 'swiggy', categoryId: 1),
      (word: 'market', categoryId: 2),
    ];
    List<String> hints(String? p) => [
      for (final h in wordHints(p, categories: categories, keywords: keywords))
        h.word,
    ];

    test('the word at the end, until a space or a figure ends it', () {
      expect(wordBeingTyped('34 superm'), 'superm');
      expect(wordBeingTyped('34 supermarket '), isNull);
      expect(wordBeingTyped('34'), isNull);
    });

    test('keywords and names that start with it, then ones holding it', () {
      expect(hints('su'), ['supermarket']);
      expect(hints('s'), isEmpty);
      expect(hints('sw'), ['swiggy']);
      expect(hints('gro'), ['Groceries']);
      expect(hints('mark'), ['market', 'supermarket']);
      // A whole word is already matched: nothing to finish.
      expect(hints('swiggy'), isEmpty);
    });
  });

  group('Type it screen', () {
    late AppDatabase db;
    setUp(() => db = AppDatabase(NativeDatabase.memory()));
    tearDown(() => db.close());

    Future<void> settle(WidgetTester tester) async {
      for (var i = 0; i < 4; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 60)),
        );
        await tester.pump(const Duration(milliseconds: 120));
      }
    }

    Future<void> open(WidgetTester tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 3.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final router = GoRouter(
        routes: [
          GoRoute(
            path: '/',
            builder: (_, _) => const Scaffold(body: Text('home')),
          ),
          GoRoute(path: '/type', builder: (_, _) => const TypeItScreen()),
        ],
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [dbProvider.overrideWithValue(db)],
          child: MaterialApp.router(
            theme: AppTheme.light,
            routerConfig: router,
          ),
        ),
      );
      await settle(tester);
      router.push('/type');
      await settle(tester);
    }

    Future<void> unmount(WidgetTester tester) async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(seconds: 1));
    }

    Future<void> type(WidgetTester tester, String text) async {
      await tester.enterText(find.byKey(const Key('type-it-field')), text);
      await settle(tester);
    }

    Future<List<TransactionRow>> saved(WidgetTester tester) async =>
        (await tester.runAsync(() => db.select(db.transactions).get()))!;

    Future<(int, int)> twoAccounts(WidgetTester tester) async =>
        (await tester.runAsync(() async {
          final cash = (await db.select(db.accounts).get()).single.id;
          final bank = await db.addAccount(
            name: 'HDFC',
            type: AccountType.bank,
            colorValue: 0xFF2563EB,
            iconKey: 'bank',
            openingBalance: Money.fromRupees(1000),
          );
          return (cash, bank);
        }))!;

    testWidgets('a card in the slider picks the bank', (tester) async {
      final (_, bank) = await twoAccounts(tester);
      await open(tester);
      await type(tester, '40 tea');
      expect(find.byKey(const Key('type-it-accounts')), findsOneWidget);

      await tester.tap(find.byKey(Key('type-it-account-$bank')));
      await settle(tester);
      await tester.tap(find.byKey(const Key('type-it-save')));
      await settle(tester);

      expect((await saved(tester)).single.accountId, bank);
      await unmount(tester);
    });

    testWidgets('Split pays one expense from two accounts', (tester) async {
      final (cash, bank) = await twoAccounts(tester);
      await open(tester);
      await type(tester, '100 dinner');
      await tester.tap(find.byKey(Key('type-it-account-$cash')));
      await settle(tester);

      await tester.tap(find.byKey(const Key('type-it-split')));
      await settle(tester);
      await tester.tap(find.byKey(Key('type-it-account-$bank')));
      await settle(tester);
      // Until cash says how much it pays, nothing to save.
      expect(
        tester
            .widget<FilledButton>(find.byKey(const Key('type-it-save')))
            .onPressed,
        isNull,
      );

      await tester.enterText(find.byKey(Key('type-it-split-$cash')), '30');
      await settle(tester);
      await tester.tap(find.byKey(const Key('type-it-save')));
      await settle(tester);

      final txs = await saved(tester);
      expect(txs, hasLength(2));
      final byAccount = {for (final t in txs) t.accountId: t};
      expect(byAccount[cash]!.amount, Money.fromRupees(30));
      expect(byAccount[bank]!.amount, Money.fromRupees(70));
      expect(txs.map((t) => t.paymentGroupId).toSet(), hasLength(1));
      await unmount(tester);
    });

    testWidgets('the words of a past entry fill in the rest', (tester) async {
      final (_, bank) = await twoAccounts(tester);
      final ent = (await tester.runAsync(
        () async => (await db.select(db.categories).get())
            .firstWhere((c) => c.kind == CategoryKind.expense),
      ))!;
      await tester.runAsync(
        () => db.addTransaction(
          type: TxType.expense,
          amount: Money.fromRupees(649),
          accountId: bank,
          categoryId: ent.id,
          date: DateTime.now().subtract(const Duration(days: 30)),
          note: 'Zumba class',
        ),
      );
      await open(tester);

      // Part of the name: a suggestion to tap.
      await type(tester, 'zum');
      await tester.tap(find.widgetWithText(ActionChip, 'Zumba class'));
      await settle(tester);
      expect(find.byKey(const Key('type-it-filled-from')), findsOneWidget);

      await tester.tap(find.byKey(const Key('type-it-save')));
      await settle(tester);
      final latest = (await saved(tester)).last;
      expect(latest.amount, Money.fromRupees(649));
      expect(latest.accountId, bank);
      expect(latest.categoryId, ent.id);
      await unmount(tester);
    });

    testWidgets('a typed amount wins, and Undo drops the rest', (
      tester,
    ) async {
      final (cash, bank) = await twoAccounts(tester);
      await tester.runAsync(
        () => db.addTransaction(
          type: TxType.expense,
          amount: Money.fromRupees(649),
          accountId: bank,
          date: DateTime.now().subtract(const Duration(days: 30)),
          note: 'Netflix',
        ),
      );
      await open(tester);
      await type(tester, '199 netflix');
      await tester.tap(find.byKey(const Key('type-it-filled-undo')));
      await settle(tester);
      expect(find.byKey(const Key('type-it-filled-from')), findsNothing);

      await tester.tap(find.byKey(Key('type-it-account-$cash')));
      await settle(tester);
      await tester.tap(find.byKey(const Key('type-it-save')));
      await settle(tester);
      final latest = (await saved(tester)).last;
      expect(latest.amount, Money.fromRupees(199));
      expect(latest.accountId, cash);
      await unmount(tester);
    });

    testWidgets('a "{month}" tag switched on shows in the preview and lands '
        '(GitHub #247)', (tester) async {
      await tester.runAsync(
        () => db.addTag(name: '{month}', colorValue: 0xFF2563EB, addToNew: true),
      );
      await open(tester);
      await type(tester, '40 tea');
      final month = SmartTags.resolve('{month}', DateTime.now());
      expect(find.byKey(const Key('type-it-tags')), findsOneWidget);
      expect(find.text(month), findsOneWidget);
      expect(find.byKey(const Key('type-it-smart-tag-hint')), findsNothing);

      await tester.tap(find.byKey(const Key('type-it-save')));
      await settle(tester);
      final tx = (await saved(tester)).single;
      final names = (await tester.runAsync(() async {
        final ids = await db.tagIdsForTransaction(tx.id);
        return [
          for (final t in await db.select(db.tags).get())
            if (ids.contains(t.id)) t.name,
        ];
      }))!;
      expect(names, contains(month));
      await unmount(tester);
    });

    testWidgets('a smart tag left off says how to switch it on', (
      tester,
    ) async {
      await tester.runAsync(
        () => db.addTag(name: '{year}', colorValue: 0xFF2563EB),
      );
      await open(tester);
      await type(tester, '40 tea');
      expect(find.byKey(const Key('type-it-tags')), findsNothing);
      expect(find.byKey(const Key('type-it-smart-tag-hint')), findsOneWidget);
      await unmount(tester);
    });

    testWidgets('a half-typed keyword offers itself; a tap finishes it', (
      tester,
    ) async {
      final food = (await tester.runAsync(
        () async => (await db.select(db.categories).get())
            .firstWhere((c) => c.name == 'Food'),
      ))!;
      await tester.runAsync(
        () => db.setCategoryKeywords(food.id, ['supermarket']),
      );
      await open(tester);
      await type(tester, '34 superm');
      final hint = find.byKey(const Key('type-it-hint-supermarket'));
      expect(hint, findsOneWidget);

      await tester.tap(hint);
      await settle(tester);
      expect(
        tester.widget<TextField>(find.byKey(const Key('type-it-field')))
            .controller!
            .text,
        '34 supermarket ',
      );
      await tester.tap(find.byKey(const Key('type-it-save')));
      await settle(tester);
      expect((await saved(tester)).single.categoryId, food.id);
      await unmount(tester);
    });
  });
}
