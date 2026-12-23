import 'package:flutter_test/flutter_test.dart';
import 'package:xpenc/data/database.dart';
import 'package:xpenc/data/tables.dart';
import 'package:xpenc/features/add_transaction/note_suggestions.dart';

/// GitHub #257: what's typed in Note on Add picks the category — a keyword
/// set under Categories first, else the category that note went to before.
void main() {
  CategoryRow cat(
    int id,
    CategoryKind kind, {
    bool archived = false,
    int? modeId,
  }) => CategoryRow(
    id: id,
    name: 'c$id',
    kind: kind,
    colorValue: 0,
    iconKey: 'other',
    isArchived: archived,
    sortOrder: 0,
    modeId: modeId,
  );

  final categories = {
    1: cat(1, CategoryKind.expense), // Food
    2: cat(2, CategoryKind.expense), // Travel
    3: cat(3, CategoryKind.income), // Salary
    4: cat(4, CategoryKind.expense, archived: true),
    5: cat(5, CategoryKind.expense, modeId: 9), // a trip's own
  };

  NoteUse use(String text, Map<int, int> byCategory) {
    final u = NoteUse(text, DateTime(2026));
    u.byType[TxType.expense] = 1;
    u.byCategory.addAll(byCategory);
    return u;
  }

  int? pick(
    String note, {
    TxType type = TxType.expense,
    List<({String word, int categoryId})> keywords = const [],
    List<NoteUse> history = const [],
    int? modeId,
  }) => categoryForNote(
    note,
    type: type,
    keywords: keywords,
    history: history,
    categories: categories,
    modeId: modeId,
  );

  test('a keyword as a whole word picks its category', () {
    final kw = [(word: 'zomato', categoryId: 1)];
    expect(pick('Zomato dinner', keywords: kw), 1);
    expect(pick('dinner from zomato!', keywords: kw), 1);
    expect(pick('zomatoes', keywords: kw), isNull);
  });

  test('the longest keyword wins', () {
    final kw = [
      (word: 'uber', categoryId: 2),
      (word: 'uber eats', categoryId: 1),
    ];
    expect(pick('Uber Eats lunch', keywords: kw), 1);
    expect(pick('Uber to office', keywords: kw), 2);
  });

  test('a plural of a keyword counts', () {
    expect(pick('two tickets', keywords: [(word: 'ticket', categoryId: 2)]), 2);
  });

  test("a keyword for the other kind doesn't pick", () {
    final kw = [(word: 'salary', categoryId: 3)];
    expect(pick('salary', keywords: kw), isNull);
    expect(pick('salary', keywords: kw, type: TxType.income), 3);
  });

  test('without a keyword, the note picks where it went most before', () {
    final history = [use('Chai', {1: 5, 2: 1})];
    expect(pick('chai', history: history), 1);
    expect(pick('chai ', history: history), 1);
    expect(pick('chai biscuit', history: history), isNull);
  });

  test('a keyword beats the past', () {
    final history = [use('cab', {1: 3})];
    final kw = [(word: 'cab', categoryId: 2)];
    expect(pick('cab', keywords: kw, history: history), 2);
  });

  test('archived categories and another mode\'s are never picked', () {
    expect(pick('x', keywords: [(word: 'x', categoryId: 4)]), isNull);
    expect(pick('x', keywords: [(word: 'x', categoryId: 5)]), isNull);
    expect(pick('x', keywords: [(word: 'x', categoryId: 5)], modeId: 9), 5);
  });

  test('a transfer or an empty note picks nothing', () {
    final kw = [(word: 'zomato', categoryId: 1)];
    expect(pick('zomato', keywords: kw, type: TxType.transfer), isNull);
    expect(pick('  ', keywords: kw), isNull);
  });
}
