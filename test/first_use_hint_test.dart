import 'dart:io';

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:xpenc/core/theme/app_theme.dart';
import 'package:xpenc/core/widgets/first_use_hint.dart';
import 'package:xpenc/data/database.dart';
import 'package:xpenc/data/providers.dart';

/// GitHub #257: a first-use hint shows once, × hides it for good, and
/// "Show hints again" brings it back.
void main() {
  late AppDatabase db;

  setUp(() async {
    db = AppDatabase(NativeDatabase.memory());
    await db.update(db.settings).write(
      const SettingsCompanion(onboarded: Value(true)),
    );
  });
  tearDown(() => db.close());

  Future<void> settle(WidgetTester tester) async {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 150)),
    );
    await tester.pump();
  }

  testWidgets('shows once, until dismissed, and again on request', (
    tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [dbProvider.overrideWithValue(db)],
        child: MaterialApp(
          theme: AppTheme.light,
          home: const Scaffold(
            body: FirstUseHint(
              id: 'demo',
              icon: Icons.lightbulb_outline,
              title: 'Hello',
              body: 'Try this.',
            ),
          ),
        ),
      ),
    );
    await settle(tester);
    expect(find.text('Hello'), findsOneWidget);

    await tester.tap(find.byKey(const Key('hint-demo-close')));
    await settle(tester);
    expect(find.text('Hello'), findsNothing);
    final stored = await tester.runAsync(db.getSettings);
    expect(stored!.seenHints, 'demo');

    await tester.runAsync(db.showHintsAgain);
    await settle(tester);
    expect(find.text('Hello'), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(Duration.zero);
  });

  testWidgets('no hints before the welcome flow is done', (tester) async {
    await tester.runAsync(
      () => db.update(db.settings).write(
        const SettingsCompanion(onboarded: Value(false)),
      ),
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [dbProvider.overrideWithValue(db)],
        child: MaterialApp(
          theme: AppTheme.light,
          home: const Scaffold(
            body: FirstUseHint(
              id: 'demo',
              icon: Icons.lightbulb_outline,
              title: 'Hello',
              body: 'Try this.',
            ),
          ),
        ),
      ),
    );
    await settle(tester);
    expect(find.text('Hello'), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(Duration.zero);
  });

  test('an install already in use starts with every hint seen', () async {
    final dir = Directory.systemTemp.createTempSync('xpenc_hints_');
    addTearDown(() => dir.deleteSync(recursive: true));
    final file = File('${dir.path}/db.sqlite');
    final before = AppDatabase(NativeDatabase(file));
    await before.customStatement("UPDATE settings SET seen_hints = ''");
    await before.customStatement('PRAGMA user_version = 115');
    await before.close();

    final after = AppDatabase(NativeDatabase(file));
    addTearDown(after.close);
    expect(
      (await after.getSettings()).seenHints,
      AppDatabase.firstUseHintIds.join(','),
    );
  });
}
