import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:xpenc/core/connector/ai/ai_requests.dart';
import 'package:xpenc/core/money.dart';
import 'package:xpenc/core/theme/app_theme.dart';
import 'package:xpenc/data/database.dart';
import 'package:xpenc/data/multi_budgets_db.dart';
import 'package:xpenc/data/providers.dart';
import 'package:xpenc/data/tables.dart';
import 'package:xpenc/features/connector/ai_suggestion_card.dart';

/// The accept screen says what accepting saves, also about a category the
/// budget has that's archived by now.
void main() {
  testWidgets('a budget with an archived subcategory that its main category '
      'takes in', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final db = AppDatabase(NativeDatabase.memory());
    late AiSuggestion change;
    await tester.runAsync(() async {
      Future<int> cat(String name, {int? parentId}) => db.addCategory(
        name: name,
        kind: CategoryKind.expense,
        colorValue: 0xFF000000,
        iconKey: 'food',
        parentId: parentId,
      );
      final food = await cat('Food test');
      final groceries = await cat('Groceries test', parentId: food);
      final id = await db.saveMultiBudget(
        name: 'Home',
        amount: null,
        categoryIds: {groceries},
        limits: {groceries: const Money(300000)},
        iconKey: 'other',
        colorValue: 0xFF000000,
      );
      await db.archiveCategory(groceries);
      change = AiSuggestion(
        id: 'x',
        action: 'update_budget',
        summary: 'Change the budget "Home"',
        payload: {
          'id': id,
          'categories': [
            {'categoryId': food, 'limit': 800000},
          ],
        },
      );
    });

    await tester.pumpWidget(
      ProviderScope(
        overrides: [dbProvider.overrideWithValue(db)],
        child: MaterialApp(
          theme: AppTheme.light,
          home: Scaffold(body: AiSuggestionCard(suggestion: change)),
        ),
      ),
    );
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 250)),
    );
    await tester.pump();

    expect(find.text('Counted in Food test'), findsOneWidget);
    expect(find.text('₹3,000.00 → ₹8,000.00'), findsOneWidget);

    // Off the screen first: its open queries would hold up the save.
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
    await tester.runAsync(() async {
      await applySuggestion(db, change);
      final saved = await db.select(db.multiBudgets).getSingle();
      expect(saved.amount.paise, 800000);
      await db.close();
    });
  });
}
