import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:xpenc/core/theme/app_theme.dart';
import 'package:xpenc/data/database.dart';
import 'package:xpenc/data/providers.dart';
import 'package:xpenc/data/tables.dart';
import 'package:xpenc/features/message_capture/parser/message_date.dart';
import 'package:xpenc/features/message_capture/review_inbox_screen.dart';
import 'package:xpenc/features/message_capture/share_intake.dart';

/// A note and a date while reviewing a shared bank SMS (GitHub #259).
void main() {
  test('reads the day a message gives', () {
    final at = DateTime(2026, 12, 18, 9);
    DateTime? read(String s) => dateInMessage(s, at);
    expect(read('debited on 12-12-26 at SHOP'), DateTime(2026, 12, 12));
    expect(read('on 05/12/2026.'), DateTime(2026, 12, 5));
    expect(read('on 12Dec26'), DateTime(2026, 12, 12));
    expect(read('on 3 December, 2026'), DateTime(2026, 12, 3));
    expect(read('2026-12-01 10:20'), DateTime(2026, 12));
    expect(read('A/c XX1234 debited Rs.320.00'), isNull);
    expect(read('due on 25-12-26'), isNull, reason: 'in the future');
    expect(read('on 31-02-26'), isNull);
    expect(read('Ref 12/12/202645'), isNull);
    expect(read('due 25-12-26, paid 10-12-26'), DateTime(2026, 12, 10));
  });

  testWidgets('the note and the day from the message are posted', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1080, 6000);
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.reset);
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final day = DateUtils.dateOnly(
      DateTime.now(),
    ).subtract(const Duration(days: 3));
    String two(int n) => '$n'.padLeft(2, '0');
    final (card, category) = (await tester.runAsync(() async {
      await ShareIntakeService(db: db).ingest(
        'Rs.320.00 debited from A/c XX1234 at SWIGGY on '
        '${two(day.day)}-${two(day.month)}-${two(day.year % 100)}',
      );
      final category = await db.addCategory(
        name: 'Takeaway',
        kind: CategoryKind.expense,
        colorValue: 0xFF000000,
        iconKey: 'other',
      );
      return ((await db.watchPendingCards().first).single, category);
    }))!;
    expect(category, greaterThan(0));

    Future<void> settle() async {
      for (var i = 0; i < 4; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 60)),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));
      }
    }

    await tester.pumpWidget(
      ProviderScope(
        overrides: [dbProvider.overrideWithValue(db)],
        child: MaterialApp(
          theme: AppTheme.light,
          home: Scaffold(body: PendingCard(pending: card)),
        ),
      ),
    );
    await settle();
    await tester.tap(find.text('Categorise'));
    await settle();
    await tester.enterText(
      find.byKey(const Key('reviewNote')),
      'Dinner with Asha',
    );
    await tester.tap(find.byKey(const Key('reviewMessageDay')));
    await tester.pump();
    expect(find.byKey(const Key('reviewMessageDay')), findsNothing);
    await tester.tap(find.text('Cash').first);
    await tester.tap(find.text('Takeaway'));
    await tester.pump();
    await tester.tap(find.text('Add transaction'));
    await settle();

    final tx = (await tester.runAsync(
      () => db.watchTransactions().first,
    ))!.single;
    expect(tx.note, 'Dinner with Asha');
    expect(DateUtils.dateOnly(tx.date), day);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 5));
  });
}
