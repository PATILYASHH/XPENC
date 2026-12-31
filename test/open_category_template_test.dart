import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:xpenc/core/routing/app_router.dart';
import 'package:xpenc/data/category_template_file.dart';
import 'package:xpenc/data/database.dart';
import 'package:xpenc/data/providers.dart';
import 'package:xpenc/data/tables.dart';
import 'package:xpenc/features/categories/open_category_template.dart';

/// Opening a category template with XPENC — Apply in ExoStore, or a file
/// tapped in a file manager — asks to switch to it there and then, and what
/// was there before is always a tap away.
void main() {
  late AppDatabase db;

  setUp(() => db = AppDatabase(NativeDatabase.memory()));
  tearDown(() => db.close());

  const student = CategoryTemplateFile(
    name: 'Student',
    description: 'Hostel, mess and the rest.',
    income: [
      TemplateCategory(
        name: 'Pocket money',
        colorValue: 0xFF16A34A,
        iconKey: 'salary',
      ),
    ],
    expense: [
      TemplateCategory(
        name: 'Hostel',
        colorValue: 0xFF2563EB,
        iconKey: 'house',
        children: [
          // One a new XPENC has too, at the top.
          TemplateCategory(
            name: 'Rent',
            colorValue: 0xFFDC2626,
            iconKey: 'rent',
          ),
        ],
      ),
    ],
  );

  /// Every active category as `kind|parent|name|colour|icon`.
  Future<Set<String>> shape() async {
    final all = await db.watchAllCategories().first;
    final names = {for (final c in all) c.id: c.name};
    return {
      for (final c in all)
        '${c.kind.name}|${names[c.parentId]}|${c.name}|${c.colorValue}'
            '|${c.iconKey}',
    };
  }

  Future<List<String>> templates() async => [
    for (final t in await db.watchCategoryTemplates().first) t.name,
  ];

  group('switchToTemplateFile', () {
    test('keeps what was there, and going back brings it all back', () async {
      final before = await shape();
      final rent = (await db.watchCategories(CategoryKind.expense).first)
          .firstWhere((c) => c.name == 'Rent');

      final back = await db.switchToTemplateFile(
        student,
        keepAs: 'Before Student',
      );

      expect(await templates(), unorderedEquals(['Student', 'Before Student']));
      final now = await db.watchAllCategories().first;
      expect([
        for (final c in now) c.name,
      ], unorderedEquals(['Pocket money', 'Hostel', 'Rent']));
      expect(
        now.firstWhere((c) => c.name == 'Rent').id,
        rent.id,
        reason: 'the Rent they had, with its history',
      );

      await db.applyCategoryTemplate(back!);
      expect(await shape(), before);
    });

    test('opening the same file again changes nothing', () async {
      await db.switchToTemplateFile(student, keepAs: 'Before Student');
      final now = await shape();

      final back = await db.switchToTemplateFile(
        student,
        keepAs: 'Before Student',
      );

      expect(back, isNull, reason: 'already on it: nowhere to go back to');
      expect(await shape(), now);
      expect(await templates(), hasLength(2));
    });

    test('a copy the user saved themselves is the one to go back to', () async {
      final mine = await db.saveCategoriesAsTemplate('Mine');
      final back = await db.switchToTemplateFile(
        student,
        keepAs: 'Before Student',
      );
      expect(back, mine);
      expect(await templates(), unorderedEquals(['Student', 'Mine']));
    });

    test('with no categories there is nothing to keep', () async {
      for (final c in await db.watchAllCategories().first) {
        await db.archiveCategory(c.id);
      }
      final back = await db.switchToTemplateFile(
        student,
        keepAs: 'Before Student',
      );
      expect(back, isNull);
      expect(await templates(), ['Student']);
      expect(await db.watchAllCategories().first, hasLength(3));
    });

    test('a switch that fails leaves nothing behind', () async {
      final before = await shape();
      const empty = CategoryTemplateFile(name: 'X', income: [], expense: []);
      await expectLater(
        db.switchToTemplateFile(empty, keepAs: 'Before X'),
        throwsArgumentError,
      );
      expect(await templates(), isEmpty);
      expect(await shape(), before);
    });
  });

  test('addTemplateFile keeps one of each', () async {
    final id = await db.addTemplateFile(student);
    expect(await db.addTemplateFile(student), id);
    // The same name with other categories is another template.
    final other = await db.addTemplateFile(
      CategoryTemplateFile(
        name: student.name,
        income: student.income,
        expense: const [],
      ),
    );
    expect(other, isNot(id));
    expect(await templates(), ['Student', 'Student']);
  });

  group('the question', () {
    Future<void> settle(WidgetTester tester) async {
      for (var i = 0; i < 6; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 40)),
        );
        await tester.pump(const Duration(milliseconds: 200));
      }
    }

    Future<void> open(
      WidgetTester tester, {
      CategoryTemplateFile file = student,
      bool onboarded = true,
      String at = '/dashboard',
      double textScale = 1,
    }) async {
      tester.view.physicalSize = const Size(1080, 2340);
      tester.view.devicePixelRatio = 3.0;
      addTearDown(tester.view.reset);
      if (onboarded) await tester.runAsync(() => db.markOnboarded());
      appRouter.go(at);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [dbProvider.overrideWithValue(db)],
          child: MaterialApp.router(
            routerConfig: appRouter,
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(
                context,
              ).copyWith(textScaler: TextScaler.linear(textScale)),
              child: child!,
            ),
          ),
        ),
      );
      await settle(tester);
      openCategoryTemplate(appRootContext!, file, db: () => db).ignore();
      await settle(tester);
    }

    Future<void> tap(WidgetTester tester, String label) async {
      await tester.tap(find.text(label));
      await settle(tester);
    }

    Future<void> unmount(WidgetTester tester) async {
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(seconds: 1));
    }

    String location() => appRouter.routerDelegate.currentConfiguration.uri.path;

    testWidgets('says what is in it, and nothing changes until a tap', (
      tester,
    ) async {
      final before = await tester.runAsync(shape);
      await open(tester);
      expect(find.text('Switch to "Student"?'), findsOneWidget);
      expect(find.textContaining('Hostel, mess and the rest.'), findsOneWidget);
      expect(find.textContaining('3 categories'), findsOneWidget);
      expect(find.textContaining('archived, not deleted'), findsOneWidget);

      await tap(tester, 'Cancel');
      expect(find.text('Switch to "Student"?'), findsNothing);
      expect(await tester.runAsync(shape), before);
      expect(await tester.runAsync(templates), isEmpty);
      expect(location(), '/dashboard');
      await unmount(tester);
    });

    testWidgets('Switch shows the new categories, Undo brings the old back', (
      tester,
    ) async {
      final before = await tester.runAsync(shape);
      await open(tester);
      await tap(tester, 'Switch');

      expect(location(), '/more/categories');
      expect(find.text('Hostel'), findsOneWidget);
      expect(find.text('Switched to "Student"'), findsOneWidget);
      expect(
        await tester.runAsync(templates),
        unorderedEquals(['Student', 'Before Student']),
      );

      await tap(tester, 'Undo');
      expect(await tester.runAsync(shape), before);
      await unmount(tester);
    });

    testWidgets('Just add it saves it and shows the templates', (tester) async {
      final before = await tester.runAsync(shape);
      await open(tester);
      await tap(tester, 'Just add it');
      expect(location(), '/more/categories/templates');
      expect(await tester.runAsync(templates), ['Student']);
      expect(await tester.runAsync(shape), before);
      expect(
        find.text('Added "Student" — tap it to switch to it'),
        findsOneWidget,
      );
      await unmount(tester);
    });

    testWidgets('a first-time user stays in the setup', (tester) async {
      await open(tester, onboarded: false, at: '/onboarding');
      await tap(tester, 'Switch');
      expect(location(), '/onboarding');
      expect(
        await tester.runAsync(templates),
        unorderedEquals(['Student', 'Before Student']),
      );
      await unmount(tester);
    });

    testWidgets('the longest name and large text still fit', (tester) async {
      final long = CategoryTemplateFile(
        name: 'Family household with parents and children 👨‍👩‍👧‍👦 '
            .padRight(60, 'x'),
        description: 'Every part of a shared home. ' * 13,
        income: student.income,
        expense: student.expense,
      );
      expect(long.name.length, 60);
      await open(tester, file: long, textScale: 1.6);
      await tap(tester, 'Switch');
      final saved = (await tester.runAsync(templates))!;
      expect(saved, contains(long.name));
      final kept = saved.singleWhere((n) => n != long.name);
      expect(kept, startsWith('Before Family household'));
      expect(kept.length, lessThanOrEqualTo(60));
      await unmount(tester);
    });
  });
}
