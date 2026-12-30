import 'package:drift/drift.dart';

import '../core/budget_cycle.dart';
import '../core/l10n/l10n.dart';
import '../core/money.dart';
import 'database.dart';
import 'tables.dart';

/// A budget over several categories, with the ones it was given and the
/// [limits] of those that have their own.
typedef MultiBudget = ({
  MultiBudgetRow budget,
  Set<int> categoryIds,
  Map<int, Money> limits,
});

extension MultiBudgetTotal on MultiBudget {
  /// Every category has a limit and the total is just their sum, so it
  /// follows them when one changes.
  bool get totalIsSum =>
      categoryIds.isNotEmpty &&
      categoryIds.every(limits.containsKey) &&
      sumOfLimits(limits.values) == budget.amount;
}

Money sumOfLimits(Iterable<Money> limits) =>
    limits.fold(const Money.zero(), (sum, m) => sum + m);

/// Every category a budget given [picked] counts: those, and the
/// subcategories of each — a set, so a subcategory picked beside its main
/// category is still counted once. Pass archived categories in [all] too:
/// what was spent in one stays spent.
Set<int> multiBudgetCoverage(Set<int> picked, Iterable<CategoryRow> all) => {
  ...picked,
  for (final c in all)
    if (picked.contains(c.parentId)) c.id,
};

/// The ones in [picked] whose main category is picked too, each with that
/// main category: they count through it, so a budget doesn't keep them.
Map<int, int> countedInMain(Set<int> picked, Iterable<CategoryRow> all) => {
  for (final c in all)
    if (picked.contains(c.id) && picked.contains(c.parentId))
      c.id: c.parentId!,
};

extension MultiBudgetPeriod on MultiBudgetRow {
  /// Runs once over its own dates, rather than every budget month.
  bool get hasDates => startDate != null && endDate != null;

  /// [startDate] to the last moment of [endDate]. Only with [hasDates].
  ({DateTime start, DateTime end}) get dateWindow {
    final s = startDate!, e = endDate!;
    return (
      start: DateTime(s.year, s.month, s.day),
      end: DateTime(
        e.year,
        e.month,
        e.day + 1,
      ).subtract(const Duration(milliseconds: 1)),
    );
  }

  /// The dates it counts for the budget month [anchor]: that month, its own
  /// dates, or — with [renewsMonthly] — the part of that month inside them.
  /// A month before the first or after the last gives the first or the last,
  /// so next year's budget can be looked at today.
  ({DateTime start, DateTime end}) windowFor(DateTime anchor, int startDay) {
    if (!hasDates) return budgetPeriodFor(anchor, startDay);
    final dates = dateWindow;
    if (!renewsMonthly) return dates;
    final first = budgetPeriodAnchorFor(dates.start, startDay);
    final last = budgetPeriodAnchorFor(dates.end, startDay);
    final month = budgetPeriodFor(
      anchor.isBefore(first)
          ? first
          : anchor.isAfter(last)
          ? last
          : anchor,
      startDay,
    );
    return (
      start: month.start.isBefore(dates.start) ? dates.start : month.start,
      end: month.end.isAfter(dates.end) ? dates.end : month.end,
    );
  }

  List<int> get alertLevelsPct => parseBudgetAlertLevels(alertLevels) ?? const [];
}

/// Budgets that span several categories (GitHub #229) — see [MultiBudgets].
/// Kept apart from [AppDatabase] for the same reason as `ModesDb`.
extension MultiBudgetsDb on AppDatabase {
  /// Oldest first, so one doesn't move as its numbers change.
  Stream<List<MultiBudget>> watchMultiBudgets() {
    final query = select(multiBudgets).join([
      leftOuterJoin(
        multiBudgetCategories,
        multiBudgetCategories.budgetId.equalsExp(multiBudgets.id),
      ),
    ])..orderBy([OrderingTerm(expression: multiBudgets.id)]);
    return query.watch().map((rows) {
      final out = <int, MultiBudget>{};
      for (final row in rows) {
        final budget = row.readTable(multiBudgets);
        final link = row.readTableOrNull(multiBudgetCategories);
        final entry = out.putIfAbsent(
          budget.id,
          () => (budget: budget, categoryIds: <int>{}, limits: <int, Money>{}),
        );
        if (link == null) continue;
        entry.categoryIds.add(link.categoryId);
        if (link.amount case final limit?) {
          entry.limits[link.categoryId] = limit;
        }
      }
      return out.values.toList();
    });
  }

  /// Creates one, or rewrites [id]. [startDate] and [endDate] go together:
  /// both, or neither for one that renews every budget month. [limits] are
  /// the categories' own; a null [amount] is their sum. Never touches the
  /// single-category [Budgets]. Throws [ArgumentError] with a reason to show.
  Future<int> saveMultiBudget({
    int? id,
    required String name,
    required Money? amount,
    required Set<int> categoryIds,
    Map<int, Money> limits = const {},
    required String iconKey,
    required int colorValue,
    DateTime? startDate,
    DateTime? endDate,
    bool renewsMonthly = false,
    List<int> alertLevels = const [80],
    String? note,
  }) => transaction(() async {
    final cleanName = name.trim();
    if (cleanName.isEmpty || cleanName.length > 60) {
      throw ArgumentError(tr('Give the budget a name'));
    }
    if (categoryIds.isEmpty) {
      throw ArgumentError(tr('Pick at least one category'));
    }
    if ((startDate == null) != (endDate == null)) {
      throw ArgumentError(tr('Pick both the first and the last day'));
    }
    if (startDate != null && endDate!.isBefore(startDate)) {
      throw ArgumentError(tr('The last day is before the first'));
    }
    final picked = await (select(
      categories,
    )..where((c) => c.id.isIn(categoryIds))).get();
    if (picked.length != categoryIds.length) {
      throw ArgumentError(tr('That category no longer exists.'));
    }
    if (picked.any((c) => c.kind != CategoryKind.expense)) {
      throw ArgumentError(tr('Budgets only count money-out categories'));
    }
    final counted = countedInMain(categoryIds, picked);
    final stored = [
      for (final c in picked)
        if (!counted.containsKey(c.id)) c.id,
    ];
    final kept = {
      for (final id in stored) id: ?limits[id],
    };
    if (kept.values.any((m) => !m.isPositive) ||
        (amount != null && !amount.isPositive)) {
      throw ArgumentError(tr('Enter an amount greater than zero'));
    }
    if (amount == null && kept.length < stored.length) {
      throw ArgumentError(
        tr('Give every category a limit, or set one total'),
      );
    }
    final sum = sumOfLimits(kept.values);
    final total = amount ?? sum;
    if (sum > total) {
      throw ArgumentError(
        tr('The category limits add up to {0}, more than the total', [
          MoneyFormat.symbol(sum),
        ]),
      );
    }
    final levels = {
      for (final l in alertLevels)
        if (l >= 1 && l <= 100) l,
    }.toList()..sort();
    final cleanNote = note?.trim();
    final row = MultiBudgetsCompanion(
      name: Value(cleanName),
      amount: Value(total),
      iconKey: Value(iconKey),
      colorValue: Value(colorValue),
      startDate: Value(startDate),
      endDate: Value(endDate),
      renewsMonthly: Value(startDate != null && renewsMonthly),
      alertLevels: Value(levels.join(',')),
      note: Value(cleanNote == null || cleanNote.isEmpty ? null : cleanNote),
    );
    final int budgetId;
    if (id == null) {
      budgetId = await into(multiBudgets).insert(row);
    } else {
      budgetId = id;
      final updated = await (update(
        multiBudgets,
      )..where((b) => b.id.equals(id))).write(row);
      if (updated == 0) throw ArgumentError(tr('Budget not found'));
      await (delete(
        multiBudgetCategories,
      )..where((l) => l.budgetId.equals(id))).go();
    }
    for (final categoryId in stored) {
      await into(multiBudgetCategories).insert(
        MultiBudgetCategoriesCompanion.insert(
          budgetId: budgetId,
          categoryId: categoryId,
          amount: Value(kept[categoryId]),
        ),
      );
    }
    return budgetId;
  });

  /// Only the budget goes — its categories and their transactions stay.
  Future<void> deleteMultiBudget(int id) => transaction(() async {
    await (delete(
      multiBudgetCategories,
    )..where((l) => l.budgetId.equals(id))).go();
    await (delete(multiBudgets)..where((b) => b.id.equals(id))).go();
  });

  static Set<String> _sent(MultiBudgetRow b) =>
      b.alertsSent.split(',').where((k) => k.isNotEmpty).toSet();

  /// The alert [marks] already shown in [periodKey].
  Set<String> multiBudgetAlertsSent(MultiBudgetRow b, String periodKey) => {
    for (final k in _sent(b))
      if (k.startsWith('$periodKey@')) k.substring(periodKey.length + 1),
  };

  /// Records [marks] ("80", "over") as shown in [periodKey], dropping those
  /// of earlier periods. False when every one already was — read and write in
  /// one transaction, so two overlapping checks can't both alert (the same
  /// race `claimBudgetAlert` guards).
  Future<bool> claimMultiBudgetAlerts(
    int id,
    String periodKey,
    Set<String> marks,
  ) => transaction(() async {
    final row = await (select(
      multiBudgets,
    )..where((b) => b.id.equals(id))).getSingleOrNull();
    if (row == null) return false;
    final had = multiBudgetAlertsSent(row, periodKey);
    if (had.containsAll(marks)) return false;
    await _writeSent(id, periodKey, {...had, ...marks});
    return true;
  });

  /// Gives [marks] back when the notification couldn't be shown.
  Future<void> releaseMultiBudgetAlerts(
    int id,
    String periodKey,
    Set<String> marks,
  ) => transaction(() async {
    final row = await (select(
      multiBudgets,
    )..where((b) => b.id.equals(id))).getSingleOrNull();
    if (row == null) return;
    await _writeSent(
      id,
      periodKey,
      multiBudgetAlertsSent(row, periodKey).difference(marks),
    );
  });

  Future<void> _writeSent(int id, String periodKey, Set<String> marks) =>
      (update(multiBudgets)..where((b) => b.id.equals(id))).write(
        MultiBudgetsCompanion(
          alertsSent: Value([for (final m in marks) '$periodKey@$m'].join(',')),
        ),
      );
}
