import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:xpenc/data/tables.dart';
import 'package:xpenc/features/add_transaction/note_suggestions.dart';

NoteUse use(
  String text, {
  int day = 1,
  Map<TxType, int> types = const {TxType.expense: 1},
  Map<int, int> categories = const {},
}) => NoteUse(text, DateTime(2026, 11, day))
  ..byType.addAll(types)
  ..byCategory.addAll(categories);

void main() {
  group('suggestNotes', () {
    test('only notes used on that kind of entry', () {
      final history = [
        use('Lunch'),
        use('Salary', types: {TxType.income: 3}),
      ];
      expect(suggestNotes(history, type: TxType.expense), ['Lunch']);
      expect(suggestNotes(history, type: TxType.income), ['Salary']);
    });

    test('the category first, then most used, then latest', () {
      final history = [
        use('Old', day: 1),
        use('New', day: 9),
        use('Often', types: {TxType.expense: 5}),
        use('Here', categories: {7: 1}),
      ];
      expect(suggestNotes(history, type: TxType.expense, categoryId: 7), [
        'Here',
        'Often',
        'New',
        'Old',
      ]);
    });

    test('typing narrows it, prefix first, never the exact note', () {
      final history = [
        use('Tea with Raj', types: {TxType.expense: 4}),
        use('Morning tea'),
        use('tea'),
        use('Coffee'),
      ];
      expect(suggestNotes(history, type: TxType.expense, typed: ' TEA '), [
        'Tea with Raj',
        'Morning tea',
      ]);
    });

    test('at most limit notes', () {
      final history = [for (var i = 0; i < 20; i++) use('Note $i')];
      expect(suggestNotes(history, type: TxType.expense), hasLength(12));
    });
  });

  group('NoteSuggestionBar', () {
    Future<TextEditingController> pump(
      WidgetTester tester,
      List<NoteUse> history,
    ) async {
      final controller = TextEditingController();
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [noteHistoryProvider.overrideWithValue(history)],
          child: MaterialApp(
            home: Scaffold(
              body: Column(
                children: [
                  TextField(controller: controller),
                  NoteSuggestionBar(
                    controller: controller,
                    type: TxType.expense,
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      return controller;
    }

    testWidgets('a tap puts the note in the field', (tester) async {
      final controller = await pump(tester, [use('Lunch'), use('Taxi')]);

      expect(find.byKey(const Key('note-suggestions')), findsOneWidget);
      await tester.tap(find.text('Taxi'));
      await tester.pump();

      expect(controller.text, 'Taxi');
      expect(controller.selection.baseOffset, 4);
      // The note in full is no longer offered.
      expect(find.widgetWithText(ActionChip, 'Taxi'), findsNothing);
    });

    testWidgets('no past notes, no row', (tester) async {
      await pump(tester, const []);
      expect(find.byKey(const Key('note-suggestions')), findsNothing);
    });

    testWidgets('narrows as it is typed', (tester) async {
      await pump(tester, [use('Lunch'), use('Taxi')]);

      await tester.enterText(find.byType(TextField), 'lu');
      await tester.pump();

      expect(find.widgetWithText(ActionChip, 'Lunch'), findsOneWidget);
      expect(find.widgetWithText(ActionChip, 'Taxi'), findsNothing);
    });
  });
}
