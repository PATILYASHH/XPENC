import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/budget_cycle.dart';
import '../core/group_split_math.dart';
import '../core/money.dart';
import 'database.dart';
import 'modes_db.dart';
import 'providers.dart';
import 'tables.dart';

// Modes — see `Modes` in tables.dart and `modes_db.dart`.

/// A mode's limits and auto-tags. An empty [accountIds] or [categoryIds]
/// means no limit; [tagIds] are added to every new transaction in it.
typedef ModeConfig = ({
  Set<int> accountIds,
  Set<int> categoryIds,
  Set<int> tagIds,
});

/// What a mode came to. [spent] counts money out (expenses) only; transfers
/// and lending in the mode show on its page but don't add to it.
typedef ModeSummary = ({
  Money spent,
  int count,
  DateTime? first,
  DateTime? last,
  Map<int, Money> byCategory,
  Map<int, Money> byAccount,
});

final modesProvider = StreamProvider<List<ModeRow>>(
  (ref) => ref.watch(dbProvider).watchModes(),
);

final modeMapProvider = Provider<Map<int, ModeRow>>((ref) {
  final modes = ref.watch(modesProvider).valueOrNull ?? const [];
  return {for (final m in modes) m.id: m};
});

/// The mode that's ON, if any.
final activeModeProvider = Provider<ModeRow?>((ref) {
  final id = ref.watch(settingsProvider).valueOrNull?.activeModeId;
  if (id == null) return null;
  return ref.watch(modeMapProvider)[id];
});

/// "Exit to full app": the mode stays ON (new spends still join it) but the
/// everyday app comes back. Per session — a relaunch goes back to the trip.
final modeFullAppProvider = StateProvider<bool>((ref) => false);

/// The mode the app is focused on — the active one, unless the person
/// stepped out to the full app.
final focusedModeProvider = Provider<ModeRow?>((ref) {
  if (ref.watch(modeFullAppProvider)) return null;
  return ref.watch(activeModeProvider);
});

final _modeAccountLinksProvider = StreamProvider<List<ModeAccountRow>>(
  (ref) => ref.watch(dbProvider).watchModeAccounts(),
);
final _modeCategoryLinksProvider = StreamProvider<List<ModeCategoryRow>>(
  (ref) => ref.watch(dbProvider).watchModeCategories(),
);
final _modeTagLinksProvider = StreamProvider<List<ModeTagRow>>(
  (ref) => ref.watch(dbProvider).watchModeTags(),
);

final modeConfigProvider = Provider.family<ModeConfig, int>((ref, modeId) {
  final accounts = ref.watch(_modeAccountLinksProvider).valueOrNull ?? const [];
  final cats = ref.watch(_modeCategoryLinksProvider).valueOrNull ?? const [];
  final tags = ref.watch(_modeTagLinksProvider).valueOrNull ?? const [];
  return (
    accountIds: {
      for (final l in accounts)
        if (l.modeId == modeId) l.accountId,
    },
    categoryIds: {
      for (final l in cats)
        if (l.modeId == modeId) l.categoryId,
    },
    tagIds: {
      for (final l in tags)
        if (l.modeId == modeId) l.tagId,
    },
  );
});

/// Every transaction in a mode, newest first.
final modeTransactionsProvider = Provider.family<List<TransactionRow>, int>((
  ref,
  modeId,
) {
  final txs = ref.watch(allTransactionsProvider).valueOrNull ?? const [];
  return [
    for (final t in txs)
      if (t.modeId == modeId) t,
  ];
});

final modeSummaryProvider = Provider.family<ModeSummary, int>((ref, modeId) {
  final txs = ref.watch(modeTransactionsProvider(modeId));
  final splitsByTx = ref.watch(transactionSplitsByTxProvider);
  return summarizeMode(txs, splitsByTx);
});

/// [ModeSummary] of [txs] — every one already in the mode.
ModeSummary summarizeMode(
  List<TransactionRow> txs,
  Map<int, List<TransactionSplitRow>> splitsByTx,
) {
  var spent = const Money.zero();
  DateTime? first;
  DateTime? last;
  final byCategory = <int, Money>{};
  final byAccount = <int, Money>{};
  for (final t in txs) {
    if (first == null || t.date.isBefore(first)) first = t.date;
    if (last == null || t.date.isAfter(last)) last = t.date;
    if (t.type != TxType.expense) continue;
    spent += t.amount;
    byAccount[t.accountId] =
        (byAccount[t.accountId] ?? const Money.zero()) + t.amount;
    if (t.categoryId != null) {
      byCategory[t.categoryId!] =
          (byCategory[t.categoryId!] ?? const Money.zero()) + t.amount;
    } else {
      for (final s in splitsByTx[t.id] ?? const <TransactionSplitRow>[]) {
        byCategory[s.categoryId] =
            (byCategory[s.categoryId] ?? const Money.zero()) + s.amount;
      }
    }
  }
  return (
    spent: spent,
    count: txs.length,
    first: first,
    last: last,
    byCategory: byCategory,
    byAccount: byAccount,
  );
}

/// Each mode's spending in the selected month — the one slice per mode that
/// category breakdowns show in place of its transactions.
final modeSpendForPeriodProvider = Provider<Map<int, Money>>((ref) {
  final month = ref.watch(selectedMonthProvider);
  final period = budgetPeriodFor(month, ref.watch(budgetStartDayProvider));
  return _modeSpend(
    ref.watch(allTransactionsProvider).valueOrNull ?? const [],
    (d) => !d.isBefore(period.start) && !d.isAfter(period.end),
  );
});

/// [modeSpendForPeriodProvider] across every entry ever — the Dashboard's
/// "All time" (GitHub #260).
final allTimeModeSpendProvider = Provider<Map<int, Money>>(
  (ref) => _modeSpend(
    ref.watch(allTransactionsProvider).valueOrNull ?? const [],
    (_) => true,
  ),
);

/// [modeSpendForPeriodProvider] for a whole calendar year.
final yearModeSpendProvider = Provider.family<Map<int, Money>, int>((
  ref,
  year,
) {
  return _modeSpend(
    ref.watch(allTransactionsProvider).valueOrNull ?? const [],
    (d) => d.year == year,
  );
});

/// [modeSpendForPeriodProvider] under Stats' filter (GitHub #257).
final statsModeSpendForPeriodProvider = Provider<Map<int, Money>>((ref) {
  if (ref.watch(statsFilterProvider).isEmpty) {
    return ref.watch(modeSpendForPeriodProvider);
  }
  final month = ref.watch(selectedMonthProvider);
  final period = budgetPeriodFor(month, ref.watch(budgetStartDayProvider));
  return _modeSpend(
    ref.watch(statsTransactionsProvider).valueOrNull ?? const [],
    (d) => !d.isBefore(period.start) && !d.isAfter(period.end),
  );
});

/// [yearModeSpendProvider] under Stats' filter.
final statsYearModeSpendProvider = Provider.family<Map<int, Money>, int>((
  ref,
  year,
) {
  if (ref.watch(statsFilterProvider).isEmpty) {
    return ref.watch(yearModeSpendProvider(year));
  }
  return _modeSpend(
    ref.watch(statsTransactionsProvider).valueOrNull ?? const [],
    (d) => d.year == year,
  );
});

Map<int, Money> _modeSpend(
  List<TransactionRow> txs,
  bool Function(DateTime) inRange,
) {
  final out = <int, Money>{};
  for (final t in txs) {
    final mode = t.modeId;
    if (mode == null || t.type != TxType.expense || !inRange(t.date)) continue;
    out[mode] = (out[mode] ?? const Money.zero()) + t.amount;
  }
  return out;
}

/// The categories of [kind] a picker offers for a transaction in mode
/// [modeId] (null = not in a mode): everyday ones — only the allowed ones if
/// the mode limits them — plus the mode's own.
final pickerCategoriesProvider =
    Provider.family<List<CategoryRow>, (CategoryKind, int?)>((ref, args) {
      final (kind, modeId) = args;
      final everyday =
          ref.watch(categoriesProvider(kind)).valueOrNull ?? const [];
      if (modeId == null) return everyday;
      final allowed = ref.watch(modeConfigProvider(modeId)).categoryIds;
      final own = ref.watch(modeOwnCategoriesProvider).valueOrNull ?? const [];
      return [
        for (final c in own)
          if (c.modeId == modeId && c.kind == kind) c,
        for (final c in everyday)
          if (allowed.isEmpty ||
              allowed.contains(c.id) ||
              (c.parentId != null && allowed.contains(c.parentId)))
            c,
      ];
    });

/// The tags a picker offers in mode [modeId]: everyday ones plus the mode's
/// own.
final pickerTagsProvider = Provider.family<List<TagRow>, int?>((ref, modeId) {
  final tags = ref.watch(tagsProvider).valueOrNull ?? const [];
  return [
    for (final t in tags)
      if (t.modeId == null || (modeId != null && t.modeId == modeId)) t,
  ];
});

/// The accounts a picker offers in mode [modeId]: the allowed ones, or all
/// of them when the mode sets no limit.
final pickerAccountsProvider = Provider.family<List<AccountRow>, int?>((
  ref,
  modeId,
) {
  final accounts = ref.watch(accountsProvider).valueOrNull ?? const [];
  if (modeId == null) return accounts;
  final allowed = ref.watch(modeConfigProvider(modeId)).accountIds;
  if (allowed.isEmpty) return accounts;
  return [
    for (final a in accounts)
      if (allowed.contains(a.id)) a,
  ];
});

/// Which day of the mode [now] is (1 on its first day), or null before it
/// started.
int? modeDayNumber(ModeRow mode, DateTime now) {
  final start = mode.startedAt ?? mode.startDate;
  if (start == null) return null;
  final from = DateTime(start.year, start.month, start.day);
  final today = DateTime(now.year, now.month, now.day);
  if (today.isBefore(from)) return null;
  return today.difference(from).inDays + 1;
}

/// Whether a mode can be closed as completed: it's ON, or it was planned and
/// its time has come. One still ahead can only be started or deleted.
bool canCompleteMode(ModeRow mode, DateTime now) => switch (mode.status) {
  ModeStatus.active => true,
  ModeStatus.ended => false,
  ModeStatus.planned => mode.startDate == null || !mode.startDate!.isAfter(now),
};

// ── Saving up for a planned trip ───────────────────────────────────────────

/// A trip's goal and the Auto rule that fills it. Null when it isn't saving,
/// or its goal was archived.
typedef ModeSavingView = ({GoalProgress goal, RecurringRuleRow? rule});

final modeSavingProvider = Provider.family<ModeSavingView?, int>((ref, modeId) {
  final mode = ref.watch(modeMapProvider)[modeId];
  final goalId = mode?.goalAccountId;
  if (goalId == null) return null;
  final goal = ref
      .watch(goalProgressListProvider)
      .where((g) => g.account.id == goalId)
      .firstOrNull;
  if (goal == null) return null;
  final rules =
      ref.watch(recurringRulesProvider).valueOrNull ??
      const <RecurringRuleRow>[];
  return (
    goal: goal,
    rule: rules.where((r) => r.id == mode!.savingRuleId).firstOrNull,
  );
});

/// What to suggest saving: the trip's budget, or its planned costs when
/// those come to more.
final modeSuggestedSavingProvider = Provider.family<Money?, int>((ref, modeId) {
  final b = ref.watch(modeBudgetProvider(modeId));
  final budget = b.budget ?? const Money.zero();
  final most = b.planned.paise > budget.paise ? b.planned : budget;
  return most.isPositive ? most : null;
});

/// How many monthly deposits from [first] land before [by] — the day itself
/// is too late. Null without a date to be ready by.
int? tripDepositCount(DateTime first, DateTime? by) {
  if (by == null) return null;
  var n = 0;
  var next = DateTime(first.year, first.month, first.day);
  while (next.isBefore(by) && n < 1200) {
    n++;
    next = AppDatabase.nextOccurrence(
      RecurringFrequency.monthly,
      next,
      dayOfMonth: first.day,
    );
  }
  return n;
}

/// What to put in each month to have [remaining] in time, rounded up to a
/// whole rupee. Null with nothing left to save or no time to do it.
Money? tripMonthlySaving(Money remaining, DateTime first, DateTime? by) {
  final n = tripDepositCount(first, by);
  if (n == null || n == 0 || !remaining.isPositive) return null;
  return Money((remaining.paise / n / 100).ceil() * 100);
}

// ── What the trip did to its accounts ──────────────────────────────────────

/// One account over a trip: [before] it began, [after] it ended (or now),
/// [trip] what its own transactions changed, and [other] everything else.
typedef ModeBalanceLine = ({
  int accountId,
  Money before,
  Money after,
  Money trip,
  Money other,
});

/// [outside]: trip spending dated before it began or after it ended (a
/// flight booked in advance) — in the total, but not in these balances.
typedef ModeBalancesView = ({List<ModeBalanceLine> lines, Money outside});

/// The accounts a mode was limited to and every one it used. Null before it
/// starts, or until the ledger has loaded.
final modeBalancesProvider = Provider.family<ModeBalancesView?, int>((
  ref,
  modeId,
) {
  final mode = ref.watch(modeMapProvider)[modeId];
  final accounts = ref.watch(ledgerAccountsProvider);
  final txs = ref.watch(allTransactionsProvider).valueOrNull;
  if (mode == null || accounts == null || txs == null) return null;
  if (mode.status == ModeStatus.planned) return null;
  final own = [
    for (final t in txs)
      if (t.modeId == modeId) t,
  ];
  final start =
      mode.startedAt ?? mode.startDate ?? summarizeMode(own, const {}).first;
  if (start == null) return null;
  return modeBalances(
    accounts: accounts,
    txs: txs,
    own: own,
    limitedTo: ref.watch(modeConfigProvider(modeId)).accountIds,
    start: start,
    end: mode.status == ModeStatus.ended ? mode.endedAt ?? mode.endDate : null,
  );
});

/// See [modeBalancesProvider]. The trip runs from the start of [start]'s day
/// to [end] — the whole of that day when [end] is only a date.
ModeBalancesView modeBalances({
  required List<AccountRow> accounts,
  required List<TransactionRow> txs,
  required List<TransactionRow> own,
  required Set<int> limitedTo,
  required DateTime start,
  required DateTime? end,
}) {
  const instant = Duration(microseconds: 1);
  final from = DateTime(start.year, start.month, start.day).subtract(instant);
  final dateOnly = end != null && end == DateTime(end.year, end.month, end.day);
  final to = dateOnly
      ? DateTime(end.year, end.month, end.day + 1).subtract(instant)
      : end;
  bool during(TransactionRow t) =>
      t.date.isAfter(from) && (to == null || !t.date.isAfter(to));

  final before = accountBalancesAt(accounts: accounts, txs: txs, cutoff: from);
  final after = accountBalancesAt(accounts: accounts, txs: txs, cutoff: to);
  final today = accountBalancesAt(accounts: accounts, txs: const []);
  // Today's balances with only the trip's own transactions undone: the
  // difference is what the trip did.
  final without = accountBalancesAt(
    accounts: accounts,
    txs: own.where(during),
    cutoff: from,
  );

  final targetOf = {for (final a in accounts) a.id: a.linkedAccountId ?? a.id};
  final ids = <int>{
    for (final id in limitedTo) targetOf[id] ?? id,
    for (final t in own) ...[
      targetOf[t.accountId] ?? t.accountId,
      if (t.toAccountId case final to?) targetOf[to] ?? to,
    ],
  };
  const zero = Money.zero();
  return (
    lines: [
      for (final id in ids)
        if (today.containsKey(id))
          () {
            final b = before[id] ?? zero;
            final a = after[id] ?? zero;
            final trip = today[id]! - (without[id] ?? zero);
            return (
              accountId: id,
              before: b,
              after: a,
              trip: trip,
              other: a - b - trip,
            );
          }(),
    ],
    outside: own
        .where((t) => t.type == TxType.expense && !during(t))
        .fold(zero, (a, t) => a + t.amount),
  );
}

/// How many days the mode covers so far (at least 1) — the divisor of its
/// per-day average. An ended mode stops counting on its last day.
int modeDaysElapsed(ModeRow mode, DateTime now) {
  final start = mode.startedAt ?? mode.startDate;
  if (start == null) return 1;
  final stop = mode.status == ModeStatus.ended
      ? (mode.endedAt ?? mode.endDate ?? now)
      : now;
  final from = DateTime(start.year, start.month, start.day);
  final to = DateTime(stop.year, stop.month, stop.day);
  final days = to.difference(from).inDays + 1;
  return days < 1 ? 1 : days;
}

// ── v2: allocations, limits, people, planned costs, templates, sandbox ─────

final _modeCategoryLimitRowsProvider =
    StreamProvider<List<ModeCategoryLimitRow>>(
      (ref) => ref.watch(dbProvider).watchModeCategoryLimits(),
    );
final _modePlannedCostRowsProvider = StreamProvider<List<ModePlannedCostRow>>(
  (ref) => ref.watch(dbProvider).watchModePlannedCosts(),
);
final _modePersonEntryRowsProvider = StreamProvider<List<PersonEntryRow>>(
  (ref) => ref.watch(dbProvider).watchModePersonEntries(),
);

/// Each of a mode's accounts and what it was allocated (null = none).
final modeAllocationsProvider = Provider.family<Map<int, Money?>, int>((
  ref,
  modeId,
) {
  final links = ref.watch(_modeAccountLinksProvider).valueOrNull ?? const [];
  return {
    for (final l in links)
      if (l.modeId == modeId) l.accountId: l.allocation,
  };
});

/// A mode's planned costs, in their order.
final modePlannedCostsProvider = Provider.family<List<ModePlannedCostRow>, int>(
  (ref, modeId) {
    final rows =
        ref.watch(_modePlannedCostRowsProvider).valueOrNull ?? const [];
    return [
      for (final c in rows)
        if (c.modeId == modeId) c,
    ];
  },
);

/// One category cap in a mode, and what's gone against it (a parent's cap
/// counts its subcategories).
typedef ModeLimitLine = ({int categoryId, Money limit, Money spent});

final modeCategoryLimitsProvider = Provider.family<List<ModeLimitLine>, int>((
  ref,
  modeId,
) {
  final rows =
      ref.watch(_modeCategoryLimitRowsProvider).valueOrNull ?? const [];
  final cats = ref.watch(categoryMapProvider);
  final spentBy = ref.watch(modeSummaryProvider(modeId)).byCategory;
  return [
    for (final l in rows)
      if (l.modeId == modeId)
        (
          categoryId: l.categoryId,
          limit: l.amount,
          spent: spentBy.entries
              .where(
                (e) =>
                    e.key == l.categoryId ||
                    cats[e.key]?.parentId == l.categoryId,
              )
              .fold(const Money.zero(), (a, e) => a + e.value),
        ),
  ];
});

/// Where a mode stands against its money: [budget] (its own, or its
/// allocations' total), [spent], unpaid [planned] costs, what's [left]
/// (budget − spent − planned), and — with an end date — [daysLeft] and the
/// [perDayLeft] that keeps it in budget. [today] is today's spend.
typedef ModeBudgetView = ({
  Money? budget,
  Money spent,
  Money planned,
  Money? left,
  int? daysLeft,
  Money? perDayLeft,
  Money today,
});

final modeBudgetProvider = Provider.family<ModeBudgetView, int>((ref, modeId) {
  final mode = ref.watch(modeMapProvider)[modeId];
  final summary = ref.watch(modeSummaryProvider(modeId));
  final budget = effectiveModeBudget(
    mode?.budget,
    ref.watch(modeAllocationsProvider(modeId)).values,
  );
  final planned = ref
      .watch(modePlannedCostsProvider(modeId))
      .where((c) => c.transactionId == null)
      .fold(const Money.zero(), (a, c) => a + c.amount);
  final now = DateTime.now();
  final today = ref
      .watch(modeTransactionsProvider(modeId))
      .where(
        (t) =>
            t.type == TxType.expense &&
            t.date.year == now.year &&
            t.date.month == now.month &&
            t.date.day == now.day,
      )
      .fold(const Money.zero(), (a, t) => a + t.amount);
  final left = budget == null ? null : budget - summary.spent - planned;
  final end = mode?.endDate;
  int? daysLeft;
  if (end != null) {
    final d = DateTime(
      end.year,
      end.month,
      end.day,
    ).difference(DateTime(now.year, now.month, now.day)).inDays;
    daysLeft = d < 0 ? 0 : d + 1;
  }
  return (
    budget: budget,
    spent: summary.spent,
    planned: planned,
    left: left,
    daysLeft: daysLeft,
    perDayLeft: left == null || daysLeft == null || daysLeft == 0
        ? null
        : Money(left.paise ~/ daysLeft),
    today: today,
  );
});

/// A mode account as the mode sees it: [allocation] (null = none) and its
/// [balance] — what's left of the allocation, or the real balance.
typedef ModeAccountBalance = ({Money? allocation, Money balance});

final modeAccountBalancesProvider =
    Provider.family<Map<int, ModeAccountBalance>, int>((ref, modeId) {
      final allocations = ref.watch(modeAllocationsProvider(modeId));
      final accounts = ref.watch(accountMapProvider);
      final txs = ref.watch(modeTransactionsProvider(modeId));
      return {
        for (final e in allocations.entries)
          if (accounts[e.key] != null)
            e.key: (
              allocation: e.value,
              balance: e.value == null
                  ? accounts[e.key]!.currentBalance
                  : allocatedBalance(e.value!, e.key, txs),
            ),
      };
    });

/// The people on a mode — its group's members.
final modePeopleProvider = Provider.family<List<PersonRow>, int>((ref, modeId) {
  final groupId = ref.watch(modeMapProvider)[modeId]?.groupId;
  if (groupId == null) return const [];
  return ref.watch(groupMembersProvider(groupId)).valueOrNull ?? const [];
});

/// Each person's balance inside a mode only — `+` they owe you, `-` you owe
/// them — from the entries made in it. Their real balance is untouched.
final tripBalancesProvider = Provider.family<Map<int, Money>, int>((
  ref,
  modeId,
) {
  final rows = ref.watch(_modePersonEntryRowsProvider).valueOrNull ?? const [];
  final out = <int, Money>{};
  for (final e in rows) {
    if (e.modeId != modeId) continue;
    final signed = e.direction == PersonDirection.theyOwe
        ? e.amount
        : -e.amount;
    out[e.personId] = (out[e.personId] ?? const Money.zero()) + signed;
  }
  return out;
});

/// The whole trip as the group sees it (GitHub #251): what it cost all of
/// you together — every split bill, whoever paid, plus what I spent on my
/// own — and each person's part of it. `null` in [members] is me.
typedef ModeGroupView = ({
  Money total,
  Map<int?, TripMemberStat> members,
  List<GroupExpenseRow> expenses,
});

final modeGroupViewProvider = Provider.family<ModeGroupView, int>((
  ref,
  modeId,
) {
  final groupId = ref.watch(modeMapProvider)[modeId]?.groupId;
  final groupBorn =
      ref.watch(transactionGroupIdsProvider).valueOrNull ?? const <int, int>{};
  var solo = const Money.zero();
  for (final t in ref.watch(modeTransactionsProvider(modeId))) {
    if (t.type == TxType.expense && !groupBorn.containsKey(t.id)) {
      solo += t.amount;
    }
  }
  final expenses = groupId == null
      ? const <GroupExpenseRow>[]
      : ref.watch(groupExpensesProvider(groupId)).valueOrNull ??
            const <GroupExpenseRow>[];
  final shares = groupId == null
      ? const <GroupExpenseShareRow>[]
      : ref.watch(groupExpenseSharesProvider(groupId)).valueOrNull ??
            const <GroupExpenseShareRow>[];
  final known = {for (final e in expenses) e.id};
  var total = solo;
  for (final e in expenses) {
    total += e.amount;
  }
  return (
    total: total,
    members: computeTripMembers(
      expenses: [
        for (final e in expenses) (payerId: e.payerId, amount: e.amount),
      ],
      shares: [
        for (final s in shares)
          if (known.contains(s.groupExpenseId))
            (memberId: s.personId, amount: s.amount),
      ],
      mySolo: solo,
    ),
    expenses: expenses,
  );
});

/// Who still owes whom on the trip, everyone against everyone, and the
/// fewest payments that settle it — the trip group's debts.
typedef ModeSettleView = ({Map<int?, Money> net, List<GroupDebt> plan});

final modeSettleProvider = Provider.family<ModeSettleView, int>((ref, modeId) {
  final groupId = ref.watch(modeMapProvider)[modeId]?.groupId;
  if (groupId == null) return (net: const <int?, Money>{}, plan: const []);
  final net = groupNetBalances(ref.watch(groupDebtsProvider(groupId)));
  return (net: net, plan: simplifyGroupDebts(net));
});

/// Every person entry made in a mode.
final modePersonEntriesProvider = Provider.family<List<PersonEntryRow>, int>((
  ref,
  modeId,
) {
  final rows = ref.watch(_modePersonEntryRowsProvider).valueOrNull ?? const [];
  return [
    for (final e in rows)
      if (e.modeId == modeId) e,
  ];
});

/// A mode's own templates.
final modeTemplatesProvider =
    StreamProvider.family<List<TransactionTemplateRow>, int>(
      (ref, modeId) => ref.watch(dbProvider).watchModeTemplates(modeId),
    );

/// The ➕ templates to offer right now: the focused mode's own, or the
/// everyday ones.
final shownTemplatesProvider = Provider<List<TransactionTemplateRow>>((ref) {
  final mode = ref.watch(focusedModeProvider);
  if (mode != null) {
    return ref.watch(modeTemplatesProvider(mode.id)).valueOrNull ?? const [];
  }
  return ref.watch(transactionTemplatesProvider).valueOrNull ?? const [];
});

/// The ledger as the app shows it right now — a focused mode's sandbox
/// (only its transactions), or everything. For views only: anything that
/// walks balances needs the whole ledger ([allTransactionsProvider]).
final viewTransactionsProvider = Provider<AsyncValue<List<TransactionRow>>>((
  ref,
) {
  final all = ref.watch(allTransactionsProvider);
  final mode = ref.watch(focusedModeProvider);
  if (mode == null) return all;
  return all.whenData(
    (txs) => [
      for (final t in txs)
        if (t.modeId == mode.id) t,
    ],
  );
});
