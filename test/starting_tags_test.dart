import 'dart:io';

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:xpenc/core/money.dart';
import 'package:xpenc/core/smart_tags.dart';
import 'package:xpenc/core/theme/app_theme.dart';
import 'package:xpenc/data/database.dart';
import 'package:xpenc/data/modes_db.dart';
import 'package:xpenc/data/providers.dart';
import 'package:xpenc/data/tables.dart';
import 'package:xpenc/features/add_transaction/add_transaction_screen.dart';
import 'package:xpenc/features/categories/categories_screen.dart';

/// GitHub #217: a tag switched to "Add to new transactions" — a smart
/// "{month}" one most of all — comes pre-picked on every new transaction,
/// however it's made, and never on an edit, a copy or a template.
void main() {
  group('database', () {
    late AppDatabase db;

    setUp(() => db = AppDatabase(NativeDatabase.memory()));
    tearDown(() => db.close());

    Future<int> cashId() async => (await db.watchAccounts().first)
        .firstWhere((a) => a.type == AccountType.cash)
        .id;
    Future<int> spend(DateTime date, {int? modeId}) async => db.addTransaction(
      type: TxType.expense,
      amount: Money.fromRupees(40),
      accountId: await cashId(),
      date: date,
      modeId: modeId,
    );
    Future<List<String>> tagNames(int txId) async {
      final ids = await db.tagIdsForTransaction(txId);
      final all = await db.select(db.tags).get();
      return [
        for (final t in all)
          if (ids.contains(t.id)) t.name,
      ]..sort();
    }

    test('only everyday tags switched on start a transaction', () async {
      final month = await db.addTag(
        name: '{month}',
        colorValue: 0xFFA855F7,
        addToNew: true,
      );
      await db.addTag(name: 'Coffee', colorValue: 0xFF16A34A);
      final tripOnly = await db.addTag(
        name: 'Goa',
        colorValue: 0xFF0EA5E9,
        addToNew: true,
      );
      await (db.update(db.tags)..where((t) => t.id.equals(tripOnly))).write(
        TagsCompanion(modeId: Value(await _mode(db))),
      );

      expect(await db.startingTagIds(), {month});
    });

    test('editing a tag without saying keeps its switch', () async {
      final id = await db.addTag(
        name: '{year}',
        colorValue: 0xFFA855F7,
        addToNew: true,
      );
      await db.updateTag(id: id, name: '{year} spend', colorValue: 0xFF16A34A);
      expect(await db.startingTagIds(), {id});

      await db.updateTag(
        id: id,
        name: '{year} spend',
        colorValue: 0xFF16A34A,
        addToNew: false,
      );
      expect(await db.startingTagIds(), isEmpty);
    });

    test('Type it, quick add and bank messages get them, resolved to the '
        "transaction's date, beside what it had", () async {
      await db.addTag(
        name: '{mon} {year}',
        colorValue: 0xFFA855F7,
        addToNew: true,
      );
      final work = await db.addTag(name: 'Work', colorValue: 0xFF2563EB);
      final tx = await spend(DateTime(2026, 12, 3));
      await db.setTransactionTags(tx, {work});

      await db.applyStartingTags(tx, null);

      expect(await tagNames(tx), ['Dec 2026', 'Work']);
    });

    test("in a mode they join the mode's own auto-tags", () async {
      await db.addTag(name: '{quarter}', colorValue: 0, addToNew: true);
      final trip = await db.addTag(name: 'Trip', colorValue: 0);
      final modeId = await _mode(db, tagIds: {trip});
      final tx = await spend(DateTime(2026, 5, 1), modeId: modeId);

      await db.applyStartingTags(tx, modeId);

      expect(await tagNames(tx), ['Q2', 'Trip']);
    });

    test('nothing switched on and no mode changes nothing', () async {
      final work = await db.addTag(name: 'Work', colorValue: 0);
      final tx = await spend(DateTime(2026, 5, 1));
      await db.setTransactionTags(tx, {work});

      await db.applyStartingTags(tx, null);

      expect(await tagNames(tx), ['Work']);
    });
  });

  test('a database from before v102 gains the switch, off', () async {
    final dir = Directory.systemTemp.createTempSync('xpenc_217_');
    addTearDown(() => dir.deleteSync(recursive: true));
    final file = File('${dir.path}/v101.sqlite');
    var db = AppDatabase(NativeDatabase(file));
    await db.addTag(name: 'Work', colorValue: 0);
    await db.customStatement('ALTER TABLE tags DROP COLUMN add_to_new');
    await db.customStatement('PRAGMA user_version = 101');
    await db.close();

    db = AppDatabase(NativeDatabase(file));
    final tags = await db.select(db.tags).get();
    expect(tags.single.name, 'Work');
    expect(tags.single.addToNew, isFalse);
    await db.close();
  });

  group('screens', () {
    late AppDatabase db;

    setUp(() => db = AppDatabase(NativeDatabase.memory()));
    tearDown(() => db.close());

    Future<void> settle(WidgetTester tester) async {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 150)),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
    }

    Future<void> pump(WidgetTester tester, Widget home) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 3.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [dbProvider.overrideWithValue(db)],
          child: MaterialApp(theme: AppTheme.light, home: home),
        ),
      );
      await settle(tester);
    }

    Future<void> unmount(WidgetTester tester) async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(Duration.zero);
    }

    testWidgets('a new transaction opens with the tag already picked', (
      tester,
    ) async {
      await tester.runAsync(
        () => db.addTag(name: '{month}', colorValue: 0, addToNew: true),
      );
      await pump(
        tester,
        const AddTransactionScreen(initialType: TxType.expense),
      );

      final month = SmartTags.resolve('{month}', DateTime.now());
      expect(find.widgetWithText(Chip, month), findsOneWidget);
      expect(tester.takeException(), isNull);
      await unmount(tester);
    });

    testWidgets('a template brings only its own tags', (tester) async {
      final templateId = (await tester.runAsync(() async {
        final work = await db.addTag(name: 'Work', colorValue: 0);
        await db.addTag(name: '{month}', colorValue: 0, addToNew: true);
        final cash = (await db.watchAccounts().first).first.id;
        final tx = await db.addTransaction(
          type: TxType.expense,
          amount: Money.fromRupees(99),
          accountId: cash,
          date: DateTime.now(),
        );
        await db.setTransactionTags(tx, {work});
        return db.createTemplateFromTransaction(
          transactionId: tx,
          name: 'Lunch',
        );
      }))!;
      await pump(tester, AddTransactionScreen(templateId: templateId));

      final month = SmartTags.resolve('{month}', DateTime.now());
      expect(find.widgetWithText(Chip, 'Work'), findsOneWidget);
      expect(find.widgetWithText(Chip, month), findsNothing);
      expect(tester.takeException(), isNull);
      await unmount(tester);
    });

    testWidgets('the tag editor saves the switch and the list says so', (
      tester,
    ) async {
      await pump(
        tester,
        const CategoriesScreen(initialTab: CategoriesTab.tags),
      );
      await tester.tap(find.byTooltip('New tag'));
      await settle(tester);
      await tester.enterText(find.widgetWithText(TextField, 'Name'), 'Home');
      await tester.ensureVisible(find.byKey(const Key('tag-add-to-new')));
      await tester.tap(find.byKey(const Key('tag-add-to-new')));
      await tester.pump();
      // The colour row grew (GitHub #237): scroll the sheet past it.
      await tester.drag(
        find.byType(SingleChildScrollView).last,
        const Offset(0, -400),
      );
      await tester.pump();
      await tester.tap(find.widgetWithText(FilledButton, 'Save').last);
      await settle(tester);

      final tags = await tester.runAsync(() => db.select(db.tags).get());
      expect(tags!.single.addToNew, isTrue);
      expect(find.text('On new transactions'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await unmount(tester);
    });
  });
}

Future<int> _mode(AppDatabase db, {Set<int> tagIds = const {}}) => db.addMode(
  name: 'Goa',
  iconKey: 'beach',
  colorValue: 0xFF0EA5E9,
  tagIds: tagIds,
);
