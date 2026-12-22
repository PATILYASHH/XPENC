import 'package:flutter_test/flutter_test.dart';
import 'package:xpenc/core/money.dart';
import 'package:xpenc/core/notifications/quick_add_summary.dart';

/// The quick-add notification's spending summary (GitHub #256).
void main() {
  final now = DateTime(2026, 12, 22, 18);
  final periodEnd = DateTime(2026, 12, 31, 23, 59, 59);

  SummaryBudgetLine line(int id, num spent, num limit, {int? parent}) => (
    parentId: parent,
    categoryId: id,
    spent: Money.fromRupees(spent),
    limit: Money.fromRupees(limit),
  );

  QuickAddSummary build({
    List<SummaryBudgetLine> budgets = const [],
    num spent = 0,
    num income = 0,
    List<(String, Money)> top = const [],
    bool hideAmounts = false,
    DateTime? end,
  }) => buildQuickAddSummary(
    budgets: budgets,
    periodSpent: Money.fromRupees(spent),
    periodIncome: Money.fromRupees(income),
    topCategories: top,
    periodEnd: end ?? periodEnd,
    now: now,
    hideAmounts: hideAmounts,
  );

  test('with budgets: spent of the total, a bar, and what is left', () {
    final s = build(
      budgets: [line(1, 3000, 5000), line(2, 1000, 5000)],
      top: [
        ('Food', Money.fromRupees(3000)),
        ('Travel', Money.fromRupees(1000)),
      ],
    );
    expect(
      s.title,
      '${MoneyFormat.symbol(Money.fromRupees(4000))} of '
      '${MoneyFormat.symbol(Money.fromRupees(10000))} spent',
    );
    expect(s.percent, 40);
    expect(
      s.body,
      startsWith('${MoneyFormat.symbol(Money.fromRupees(6000))} left · '),
    );
    expect(s.body, endsWith('10 days to go'));
    expect(s.detail, contains('Food'));
    expect(s.expanded, '${s.body}\n${s.detail}');
  });

  test('a child budget under a budgeted parent is not counted twice', () {
    final s = build(
      budgets: [line(1, 2000, 2000), line(2, 1000, 1000, parent: 1)],
    );
    expect(s.percent, 100);
    expect(s.title, contains(MoneyFormat.symbol(Money.fromRupees(2000))));
  });

  test('over budget says how much over, and the bar can pass 100', () {
    final s = build(budgets: [line(1, 6000, 5000)]);
    expect(s.percent, 120);
    expect(
      s.body,
      startsWith('${MoneyFormat.symbol(Money.fromRupees(1000))} over'),
    );
  });

  test('no budgets: spent and money in, no bar', () {
    final s = build(spent: 1200, income: 30000);
    expect(s.percent, isNull);
    expect(s.title, '${MoneyFormat.symbol(Money.fromRupees(1200))} spent');
    expect(
      s.body,
      startsWith('${MoneyFormat.symbol(Money.fromRupees(30000))} in'),
    );
  });

  test('hidden amounts show no figure at all', () {
    final s = build(
      budgets: [line(1, 3000, 5000)],
      top: [('Food', Money.fromRupees(3000))],
      hideAmounts: true,
    );
    expect(s.title, '60% of your budget spent');
    expect(s.detail, isNull);
    expect(s.body, isNot(contains(MoneyFormat.symbol(Money.fromRupees(3000)))));
  });

  test('the last day of the period says so', () {
    final s = build(spent: 10, end: DateTime(2026, 12, 22, 23, 59));
    expect(s.body, endsWith('Last day'));
  });

  test('survives the round trip the background isolate reads it through', () {
    const s = QuickAddSummary(title: 'a', body: 'b', detail: 'c', percent: 42);
    expect(QuickAddSummary.fromJson(s.toJson()), s);
    expect(QuickAddSummary.fromJson({'title': 1}), isNull);
    expect(QuickAddSummary.fromJson(null), isNull);
  });
}
