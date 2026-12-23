import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/budget_cycle.dart';
import '../../core/money.dart';
import '../../data/database.dart';
import '../../data/providers.dart';
import '../../data/tables.dart';

/// Safe to spend per day (GitHub #257): what's left of this cycle's money in,
/// after what's gone out and the bills still due before the cycle ends,
/// spread over the days left in the cycle, today included.
///
/// The daily figure is fixed at the start of the day: today's own spending
/// comes off [leftToday], not off [perDay], so spending today doesn't
/// quietly lower today's allowance as you go.
class SafeToSpend {
  const SafeToSpend({
    required this.cycleStart,
    required this.cycleEnd,
    required this.daysLeft,
    required this.moneyIn,
    required this.spentEarlier,
    required this.spentToday,
    required this.billsDue,
    required this.billCount,
  });

  final DateTime cycleStart;

  /// The cycle's last day.
  final DateTime cycleEnd;

  /// Days from today to [cycleEnd], both counted — never less than 1.
  final int daysLeft;

  /// Money in this cycle so far.
  final Money moneyIn;

  /// Money out this cycle on any day but today — a future-dated entry is
  /// money already promised, so it counts here too.
  final Money spentEarlier;

  /// Money out dated today.
  final Money spentToday;

  /// Auto rules and Pay reminders due from now to the cycle's end, overdue
  /// ones included: they'll still be paid.
  final Money billsDue;
  final int billCount;

  /// What the rest of the cycle has to live on, as the day began.
  Money get left => moneyIn - spentEarlier - billsDue;

  /// [left] a day, rounded down to the paisa.
  Money get perDay => Money((left.paise / daysLeft).floor());

  /// What's left of today's [perDay] after today's spending.
  Money get leftToday => perDay - spentToday;

  /// Nothing came in yet this cycle — there's nothing to divide.
  bool get noIncome => moneyIn.isZero;
}

/// Works out [SafeToSpend] for the cycle [today] falls in.
///
/// Only money in and money out count — transfers between your own accounts
/// never do. A recurring rule counts as a bill when it spends: money out, or
/// a transfer into a goal or a loan (a SIP or an EMI is money you can't
/// spend). Paying a card bill from the bank isn't one — what was bought on
/// the card already counted when it was bought. A repeating rule counts
/// each time it falls due before the cycle ends.
SafeToSpend computeSafeToSpend({
  required DateTime today,
  required int startDay,
  required List<TransactionRow> transactions,
  required List<RecurringRuleRow> rules,
  required List<ReminderRow> reminders,
  required Map<int, AccountRow> accounts,
}) {
  final day = DateTime(today.year, today.month, today.day);
  final period = budgetPeriodFor(budgetPeriodAnchorFor(day, startDay), startDay);
  final lastDay = DateTime(
    period.end.year,
    period.end.month,
    period.end.day,
  );
  final daysLeft =
      DateTime.utc(lastDay.year, lastDay.month, lastDay.day)
          .difference(DateTime.utc(day.year, day.month, day.day))
          .inDays +
      1;
  final tomorrow = DateTime(day.year, day.month, day.day + 1);

  var moneyIn = const Money.zero();
  var spentEarlier = const Money.zero();
  var spentToday = const Money.zero();
  for (final t in transactions) {
    if (t.date.isBefore(period.start) || t.date.isAfter(period.end)) continue;
    if (t.type == TxType.income) {
      moneyIn += t.amount;
    } else if (t.type == TxType.expense) {
      final isToday = !t.date.isBefore(day) && t.date.isBefore(tomorrow);
      if (isToday) {
        spentToday += t.amount;
      } else {
        spentEarlier += t.amount;
      }
    }
  }

  var bills = const Money.zero();
  var billCount = 0;
  bool spends(RecurringRuleRow r) {
    if (r.toAccountId == null) return r.kind == CategoryKind.expense;
    final to = accounts[r.toAccountId];
    return to != null &&
        (to.type == AccountType.goal || to.type == AccountType.loan);
  }

  for (final r in rules) {
    if (!r.isActive || !spends(r)) continue;
    var promoLeft = r.promoAmount == null ? 0 : (r.promoOccurrencesLeft ?? 0);
    // Capped, so a rule that somehow never moves forward can't hang this.
    var due = r.nextDueDate;
    for (var n = 0; n < 400 && !due.isAfter(period.end); n++) {
      bills += promoLeft > 0 ? r.promoAmount! : r.amount;
      if (promoLeft > 0) promoLeft--;
      billCount++;
      final next = AppDatabase.nextOccurrence(
        r.frequency,
        due,
        dayOfMonth: r.dayOfMonth ?? due.day,
        monthOfYear: r.monthOfYear ?? due.month,
        every: r.repeatEvery,
      );
      if (!next.isAfter(due)) break;
      due = next;
    }
  }
  for (final r in reminders) {
    if (r.status != ReminderStatus.open ||
        r.direction != ReminderDirection.pay ||
        r.amount == null ||
        r.dueDate.isAfter(period.end)) {
      continue;
    }
    bills += r.amount!;
    billCount++;
  }

  return SafeToSpend(
    cycleStart: period.start,
    cycleEnd: lastDay,
    daysLeft: daysLeft < 1 ? 1 : daysLeft,
    moneyIn: moneyIn,
    spentEarlier: spentEarlier,
    spentToday: spentToday,
    billsDue: bills,
    billCount: billCount,
  );
}

/// Composes providers already watched — never opens its own query.
final safeToSpendProvider = Provider<SafeToSpend>((ref) {
  return computeSafeToSpend(
    today: DateTime.now(),
    startDay: ref.watch(budgetStartDayProvider),
    transactions: ref.watch(allTransactionsProvider).valueOrNull ?? const [],
    rules: ref.watch(recurringRulesProvider).valueOrNull ?? const [],
    reminders: ref.watch(remindersProvider).valueOrNull ?? const [],
    accounts: ref.watch(allAccountMapProvider),
  );
});
