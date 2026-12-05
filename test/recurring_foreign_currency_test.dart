import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:xpenc/core/money.dart';
import 'package:xpenc/core/theme/app_theme.dart';
import 'package:xpenc/data/database.dart';
import 'package:xpenc/data/providers.dart';
import 'package:xpenc/data/tables.dart';
import 'package:xpenc/features/auto/recurring_rule_sheet.dart';

/// GitHub #218 (point 7): a recurring entry priced in another currency is
/// typed in that currency — the parent-currency amount fills in at the
/// saved rate — and a rule on a $ account is typed in $.
void main() {
  late AppDatabase db;

  setUp(() => db = AppDatabase(NativeDatabase.memory()));
  tearDown(() => db.close());

  Future<int> cashId() async => (await db.watchAccounts().first)
      .firstWhere((a) => a.type == AccountType.cash)
      .id;

  Future<int> category(String name) => db.addCategory(
    name: name,
    kind: CategoryKind.expense,
    colorValue: 0xFF000000,
    iconKey: 'category',
  );

  Future<void> pumpSheet(WidgetTester tester, Widget sheet) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [dbProvider.overrideWithValue(db)],
        child: MaterialApp(
          theme: AppTheme.light,
          home: Scaffold(body: sheet),
        ),
      ),
    );
    for (var i = 0; i < 5; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 40)),
      );
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Future<void> unmount(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 1));
  }

  Future<void> typeKeys(WidgetTester tester, List<String> keys) async {
    for (final k in keys) {
      await tester.tap(find.text(k).last);
      await tester.pump();
    }
  }

  testWidgets('typing the foreign amount fills the amount at the saved rate', (
    tester,
  ) async {
    late RecurringRuleRow rule;
    await tester.runAsync(() async {
      await db.addCurrencyRate(
        currencyCode: 'USD',
        rateToBaseMicros: 85000000, // 1 USD = 85 INR
        effectiveAt: DateTime(2026),
      );
      await db.addRecurringRule(
        name: 'Cloud storage',
        kind: CategoryKind.expense,
        amount: const Money(85000),
        accountId: await cashId(),
        categoryId: await category('Subscriptions'),
        frequency: RecurringFrequency.monthly,
        startsOn: DateTime(2026, 12, 20),
        foreignCurrencyCode: 'USD',
        foreignAmount: const Money(1000),
      );
      rule = (await db.watchRecurringRules().first).single;
    });
    await pumpSheet(tester, RecurringRuleSheet(existing: rule));

    expect(find.textContaining('1 USD = 85.0000 INR'), findsOneWidget);

    await tester.ensureVisible(find.text('10'));
    await tester.pump();
    await tester.tap(find.text('10'));
    await tester.pump();
    // 10 → 1 → empty → 20
    await tester.tap(find.byIcon(Icons.backspace_outlined).last);
    await tester.pump();
    await tester.tap(find.byIcon(Icons.backspace_outlined).last);
    await tester.pump();
    await typeKeys(tester, ['2', '0']);

    await tester.ensureVisible(find.text('Save changes'));
    await tester.tap(find.text('Save changes'));
    for (var i = 0; i < 5; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 40)),
      );
      await tester.pump(const Duration(milliseconds: 100));
    }

    late RecurringRuleRow saved;
    await tester.runAsync(() async {
      saved = (await db.watchRecurringRules().first).single;
    });
    expect(saved.foreignAmount, const Money(2000));
    expect(saved.amount, const Money(170000)); // $20 × 85
    await unmount(tester);
  });

  testWidgets('a rule on a dollar account is typed in dollars', (
    tester,
  ) async {
    late RecurringRuleRow rule;
    await tester.runAsync(() async {
      await db.addCurrencyRate(
        currencyCode: 'USD',
        rateToBaseMicros: 85000000,
        effectiveAt: DateTime(2026),
      );
      final usd = await db.addAccount(
        name: 'Dollar account',
        type: AccountType.bank,
        colorValue: 0xFF000000,
        iconKey: 'bank',
        openingBalance: const Money.zero(),
        currencyCode: 'USD',
      );
      await db.addRecurringRule(
        name: 'Hosting',
        kind: CategoryKind.expense,
        amount: const Money(500),
        accountId: usd,
        categoryId: await category('Hosting'),
        frequency: RecurringFrequency.monthly,
        startsOn: DateTime(2026, 12, 20),
      );
      rule = (await db.watchRecurringRules().first).single;
    });
    await pumpSheet(tester, RecurringRuleSheet(existing: rule));

    // The amount reads in $, and there's no second currency to annotate.
    expect(find.textContaining(r'$'), findsWidgets);
    expect(find.text('Foreign currency'), findsNothing);
    await unmount(tester);
  });
}
