import 'package:flutter_test/flutter_test.dart';
import 'package:xpenc/core/connector/dues/dues_feed.dart';
import 'package:xpenc/core/money.dart';
import 'package:xpenc/data/database.dart';
import 'package:xpenc/data/tables.dart';

/// The dues XPENC hands Connector for PLANR — see `dues_feed.dart` and
/// PLANR's `XpencDues.kt`, which reads exactly this shape.
void main() {
  final now = DateTime(2026, 11, 30, 18);
  String money(Money m) => '₹${m.paise ~/ 100}';

  ReminderRow reminder(
    int id,
    DateTime due, {
    ReminderStatus status = ReminderStatus.open,
  }) => ReminderRow(
    id: id,
    title: 'Rent',
    amount: const Money(1200000),
    direction: ReminderDirection.pay,
    dueDate: due,
    repeat: ReminderRepeat.none,
    notifyDaysBefore: 2,
    status: status,
    createdAt: now,
  );

  RecurringRuleRow rule(
    int id, {
    CategoryKind kind = CategoryKind.expense,
    bool active = true,
    Money? promo,
    bool card = false,
  }) => RecurringRuleRow(
    id: id,
    name: kind == CategoryKind.income ? 'Salary' : 'Netflix',
    kind: kind,
    amount: const Money(64900),
    accountId: 1,
    frequency: RecurringFrequency.monthly,
    nextDueDate: DateTime(2026, 12, 5),
    notifyDaysBefore: 3,
    isActive: active,
    isEstimate: false,
    payCardStatement: card,
    promoAmount: promo,
    createdAt: now,
  );

  Map<String, Object?> build({
    List<ReminderRow> reminders = const [],
    List<RecurringRuleRow> rules = const [],
    List<CardDue> cards = const [],
    List<PersonDue> people = const [],
  }) => buildDuesFeed(
    now: now,
    reminders: reminders,
    rules: rules,
    cards: cards,
    people: people,
    money: money,
  );

  List<Map<String, Object?>> dues(Map<String, Object?> feed) =>
      (feed['dues'] as List).cast<Map<String, Object?>>();

  test('carries the format PLANR checks', () {
    final feed = build();
    expect(feed['format'], 'xpenc-dues');
    expect(feed['version'], 1);
    expect(feed['dues'], isEmpty);
  });

  test('open and overdue reminders go out; done and far-off ones do not', () {
    final out = dues(
      build(
        reminders: [
          reminder(1, DateTime(2026, 11, 20)), // overdue
          reminder(2, DateTime(2026, 12, 10)),
          reminder(3, DateTime(2026, 12, 11), status: ReminderStatus.done),
          reminder(4, DateTime(2027, 6, 1)), // beyond the horizon
        ],
      ),
    );
    expect(out.map((d) => d['key']), ['reminder:1', 'reminder:2']);
    expect(out.first, {
      'key': 'reminder:1',
      'kind': 'reminder',
      'title': 'Rent',
      'amount': '₹12000',
      'direction': 'pay',
      'due': '2026-11-20',
      'notifyDaysBefore': 2,
    });
  });

  test(
    'rules: bills pay, income receives, promo price wins, card bills have no amount',
    () {
      final out = dues(
        build(
          rules: [
            rule(1, promo: const Money(24900)),
            rule(2, kind: CategoryKind.income),
            rule(3, card: true),
            rule(4, active: false),
          ],
        ),
      );
      expect(out.map((d) => d['key']), ['bill:1', 'bill:2', 'bill:3']);
      expect(out[0]['amount'], '₹249');
      expect(out[1]['kind'], 'income');
      expect(out[1]['direction'], 'receive');
      expect(out[2].containsKey('amount'), isFalse);
    },
  );

  test('people: lent collects, borrowed repays, the amount is the balance', () {
    final out = dues(
      build(
        people: [
          (
            personId: 7,
            name: 'Parth',
            balance: const Money(50000),
            due: DateTime(2026, 12, 2),
          ),
          (
            personId: 8,
            name: 'Riya',
            balance: const Money(-30000),
            due: DateTime(2026, 12, 3),
          ),
          (personId: 9, name: 'No date', balance: const Money(100), due: null),
        ],
      ),
    );
    expect(out.map((d) => d['key']), ['lent:7', 'borrowed:8']);
    expect(out[0]['direction'], 'receive');
    expect(out[1]['amount'], '₹300');
    expect(out[1]['direction'], 'pay');
  });

  test("a person's due date is the earliest on the side they're owed", () {
    PersonEntryRow entry(PersonDirection d, DateTime? due) => PersonEntryRow(
      id: 1,
      personId: 7,
      direction: d,
      amount: const Money(100),
      date: now,
      dueDate: due,
      createdAt: now,
    );
    final entries = [
      entry(PersonDirection.theyOwe, DateTime(2026, 12, 9)),
      entry(PersonDirection.theyOwe, DateTime(2026, 12, 4)),
      entry(PersonDirection.iOwe, DateTime(2026, 12, 1)),
      entry(PersonDirection.theyOwe, null),
    ];
    expect(personDueDate(const Money(500), entries), DateTime(2026, 12, 4));
    expect(personDueDate(const Money(-500), entries), DateTime(2026, 12, 1));
    expect(personDueDate(const Money(0), entries), isNull);
  });
}
