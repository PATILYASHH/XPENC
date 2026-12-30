import 'package:flutter/widgets.dart' show Color;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../core/app_icons.dart';

import '../core/budget_cycle.dart';
import '../core/currency.dart';
import '../core/home_widget/home_widget_service.dart';
import '../core/loan_amortization.dart';
import '../core/group_split_math.dart';
import '../core/money.dart';
import '../core/notifications/notification_service.dart';
import '../core/notifications/quick_add_summary.dart';
import '../core/platform/platform_features.dart';
import '../core/routing/quick_actions.dart';
import '../core/routing/top_bar_buttons.dart';
import '../features/transactions/tx_swipe_action.dart';
import '../core/security/unlock_method.dart';
import '../core/theme/font_options.dart';
import '../core/theme/glass.dart' show GlassFeel;
import '../core/theme/theme_library.dart';
import '../core/theme/theme_preset.dart';
import '../core/country_features.dart';
import '../features/calculators/calculator_kind.dart' show indiaToolsFor;
import '../features/data_export/backup_password.dart';
import '../features/data_export/backup_service.dart';
import '../features/message_capture/capture_service.dart';
import '../features/message_capture/message_source.dart';
import '../features/message_capture/share_intake.dart';
import '../features/message_capture/sms_inbox.dart';
import '../features/transactions/transaction_filters.dart';
import 'card_statement.dart';
import 'currency_conversion.dart';
import 'database.dart';
import 'mode_providers.dart';
import 'multi_budgets_db.dart';
import 'modes_db.dart';
import 'tables.dart';

/// The database every screen reads: the real ledger — or, while a duress
/// PIN's decoy is open (GitHub #245), the decoy one. Everything built on it
/// follows along, so the decoy is the whole app, not a screen.
final dbProvider = Provider<AppDatabase>(
  (ref) => ref.watch(decoyActiveProvider)
      ? ref.watch(decoyDbProvider)
      : ref.watch(realDbProvider),
);

/// The real ledger, always — whatever [dbProvider] shows. Read it through
/// [realDb], which also works where a test overrides [dbProvider].
final realDbProvider = Provider<AppDatabase>((ref) {
  final db = AppDatabase();
  ref.onDispose(db.close);
  return db;
});

/// The decoy ledger (GitHub #245) — only ever opened by a duress PIN, or by
/// Settings resetting it.
final decoyDbProvider = Provider<AppDatabase>((ref) {
  final db = AppDatabase.decoy();
  ref.onDispose(db.close);
  return db;
});

/// Whether the duress PIN's decoy is what's open (GitHub #245). Only ever
/// in memory: a restart always comes back to the real lock screen, and
/// nothing written anywhere says a decoy was ever shown.
final decoyActiveProvider = StateProvider<bool>((ref) => false);

/// The real ledger — [dbProvider] itself unless the decoy is open.
AppDatabase realDb(WidgetRef ref) => ref.read(decoyActiveProvider)
    ? ref.read(realDbProvider)
    : ref.read(dbProvider);

/// Opens the database once at startup and surfaces the failure loudly.
///
/// Drift opens lazily on first query, so a broken native library (a missing
/// `libsqlite3.so`, for instance) used to show up as every screen spinning
/// forever. Touching the DB here turns that into a visible error with a retry.
final databaseReadyProvider = FutureProvider<bool>((ref) async {
  await ref.watch(dbProvider).getSettings();
  return true;
});

// ── Accounts ────────────────────────────────────────────────────────────────

final accountsProvider = StreamProvider<List<AccountRow>>(
  (ref) => ref.watch(dbProvider).watchAccounts(),
);

final archivedAccountsProvider = StreamProvider<List<AccountRow>>(
  (ref) => ref.watch(dbProvider).watchArchivedAccounts(),
);

/// Accounts that hold money. Debit cards / UPI instruments excluded.
final balanceAccountsProvider = StreamProvider<List<AccountRow>>(
  (ref) => ref.watch(dbProvider).watchBalanceHoldingAccounts(),
);

/// Total money — every account (GitHub #198). See
/// [AppDatabase.watchNetWorth].
final netWorthProvider = StreamProvider<Money>(
  (ref) => ref.watch(dbProvider).watchNetWorth(),
);

/// Available balance — the accounts the user counts as spendable (GitHub
/// #198). See [AppDatabase.watchAvailableBalance].
final availableBalanceProvider = StreamProvider<Money>(
  (ref) => ref.watch(dbProvider).watchAvailableBalance(),
);

/// Net worth as what you own and what you owe (GitHub #183).
final assetsAndLiabilitiesProvider =
    StreamProvider<({Money assets, Money liabilities})>(
      (ref) => ref.watch(dbProvider).watchAssetsAndLiabilities(),
    );

// ── Categories ──────────────────────────────────────────────────────────────

final categoriesProvider =
    StreamProvider.family<List<CategoryRow>, CategoryKind>(
      (ref, kind) => ref.watch(dbProvider).watchCategories(kind),
    );

/// The subcategories of a kind used most lately, most used first — the
/// category picker's Frequent row (GitHub #218). Read once per sheet.
final frequentSubcategoryIdsProvider = FutureProvider.autoDispose
    .family<List<int>, CategoryKind>(
      (ref, kind) => ref.watch(dbProvider).frequentSubcategoryIds(kind),
    );

final archivedCategoriesProvider = StreamProvider<List<CategoryRow>>(
  (ref) => ref.watch(dbProvider).watchArchivedCategories(),
);

/// Categories made for one mode (a trip) — see [Categories.modeId]. Never in
/// everyday lists; [categoryMapProvider] still resolves them.
final modeOwnCategoriesProvider = StreamProvider<List<CategoryRow>>(
  (ref) => ref.watch(dbProvider).watchModeOwnCategories(),
);

/// Every category, keyed by id — for resolving names/icons on list rows.
final categoryMapProvider = Provider<Map<int, CategoryRow>>((ref) {
  final income =
      ref.watch(categoriesProvider(CategoryKind.income)).valueOrNull ?? [];
  final expense =
      ref.watch(categoriesProvider(CategoryKind.expense)).valueOrNull ?? [];
  final ofModes = ref.watch(modeOwnCategoriesProvider).valueOrNull ?? [];
  return {
    for (final c in [...income, ...expense, ...ofModes]) c.id: c,
  };
});

/// Saved category templates (GitHub #101), newest first.
final categoryTemplatesProvider = StreamProvider<List<CategoryTemplateRow>>(
  (ref) => ref.watch(dbProvider).watchCategoryTemplates(),
);

/// One template's own category items, for previewing before applying it.
final categoryTemplateItemsProvider =
    StreamProvider.family<List<CategoryTemplateItemRow>, int>(
      (ref, templateId) =>
          ref.watch(dbProvider).watchCategoryTemplateItems(templateId),
    );

/// A category's top-level ancestor. The tree is two deep, so a child resolves
/// to its parent and a parent (or an unknown id) resolves to itself. Used to
/// roll subcategory spend up into the parent it belongs to.
int topLevelCategoryId(Map<int, CategoryRow> byId, int id) {
  final parent = byId[id]?.parentId;
  return parent ?? id;
}

/// Re-keys a per-category map onto top-level parents, summing children into the
/// parent they roll up under. A spend map keyed by leaf category becomes a spend
/// map keyed by parent — the shape the dashboard and reports show.
Map<int, Money> rollUpToParents(
  Map<int, Money> byCategory,
  Map<int, CategoryRow> byId,
) {
  final out = <int, Money>{};
  byCategory.forEach((id, amount) {
    final top = topLevelCategoryId(byId, id);
    out[top] = (out[top] ?? const Money.zero()) + amount;
  });
  return out;
}

final accountMapProvider = Provider<Map<int, AccountRow>>((ref) {
  final accounts = ref.watch(accountsProvider).valueOrNull ?? [];
  return {for (final a in accounts) a.id: a};
});

/// Every account by id, archived ones included — for showing transactions
/// already logged (GitHub #252: archiving an account must not blank its name
/// on past entries). Pickers, totals and lists of live accounts keep using
/// [accountMapProvider], which leaves archived accounts out on purpose.
final allAccountMapProvider = Provider<Map<int, AccountRow>>((ref) {
  final archived = ref.watch(archivedAccountsProvider).valueOrNull ?? const [];
  final active = ref.watch(accountsProvider).valueOrNull ?? const [];
  return {for (final a in archived) a.id: a, for (final a in active) a.id: a};
});

// ── Transactions ────────────────────────────────────────────────────────────

final recentTransactionsProvider = StreamProvider<List<TransactionRow>>(
  (ref) => ref.watch(dbProvider).watchTransactions(limit: 8),
);

final allTransactionsProvider = StreamProvider<List<TransactionRow>>(
  (ref) => ref.watch(dbProvider).watchTransactions(),
);

/// The "month" period currently being viewed — an anchor `budgetPeriodFor`
/// resolves into an actual date range, not necessarily today's calendar
/// month once a custom [budgetStartDayProvider] is set. Defaults to whichever
/// period contains today.
final selectedMonthProvider = StateProvider<DateTime>(
  (ref) =>
      budgetPeriodAnchorFor(DateTime.now(), ref.watch(budgetStartDayProvider)),
);

/// The Dashboard's month button set to "All time" (GitHub #260). The This
/// Month card and the Spending breakdown then cover every entry ever;
/// everything about a budget period — budgets, Ready to assign, Safe to
/// spend, Upcoming — keeps showing the current one, since an all-time
/// budget means nothing. Kept apart from [selectedMonthProvider] rather
/// than stored as a pretend month, so the many readers of that never see
/// one. Picking any month turns it off: it watches the month, and resets.
final dashboardAllTimeProvider = StateProvider<bool>((ref) {
  ref.watch(selectedMonthProvider);
  return false;
});

/// The Dashboard to "All time": the month goes back to the current period
/// first (budgets and the like keep showing it), then the switch goes on —
/// in that order, since a month change turns it off again.
void showDashboardAllTime(WidgetRef ref) {
  final startDay = ref.read(budgetStartDayProvider);
  ref.read(selectedMonthProvider.notifier).state = budgetPeriodAnchorFor(
    DateTime.now(),
    startDay,
  );
  ref.read(dashboardAllTimeProvider.notifier).state = true;
}

/// The Dashboard to one [month] (a period anchor), "All time" off.
void showDashboardMonth(WidgetRef ref, DateTime month) {
  ref.read(selectedMonthProvider.notifier).state = month;
  ref.read(dashboardAllTimeProvider.notifier).state = false;
}

/// The widest range a date can fall in — "All time" as a range.
final allTimeStart = DateTime(1900);
final allTimeEnd = DateTime(9999, 12, 31, 23, 59, 59);

/// [monthTotalsProvider] across every entry ever.
final allTimeTotalsProvider = StreamProvider<({Money income, Money expense})>(
  (ref) => ref
      .watch(dbProvider)
      .watchTransactionsBetween(allTimeStart, allTimeEnd)
      .map((rows) {
        var income = const Money.zero();
        var expense = const Money.zero();
        for (final t in rows) {
          if (t.type == TxType.income) income += t.amount;
          if (t.type == TxType.expense) expense += t.amount;
        }
        return (income: income, expense: expense);
      }),
);

/// [spendByCategoryProvider] across every entry ever.
final allTimeSpendByCategoryProvider = StreamProvider<Map<int, Money>>(
  (ref) =>
      ref.watch(dbProvider).watchSpendByCategory(allTimeStart, allTimeEnd),
);

/// The day the last entry was saved for, from Add or Type it — this session
/// only. The date sheet offers it beside Today and Yesterday, so a batch of
/// entries for one past day is a tap each instead of a calendar hunt each
/// (GitHub #231).
final lastEntryDayProvider = StateProvider<DateTime?>((ref) => null);

final monthTotalsProvider = StreamProvider<({Money income, Money expense})>((
  ref,
) {
  final month = ref.watch(selectedMonthProvider);
  final startDay = ref.watch(budgetStartDayProvider);
  return ref.watch(dbProvider).watchMonthTotals(month, startDay);
});

/// Stats-screen only: false shows one month (the existing, shared
/// [selectedMonthProvider] behaviour Dashboard and Budgets also depend on),
/// true shows the whole calendar year of [selectedMonthProvider]'s year.
/// Deliberately local to Stats — [spendByCategoryProvider] below stays
/// month-only so nothing else silently starts aggregating a year.
final statsShowYearProvider = StateProvider<bool>((ref) => false);

/// The "Spending by category" pie: main categories (rolled up, the default)
/// or a per-subcategory breakdown. See GitHub #40.
final statsShowSubcategoriesProvider = StateProvider<bool>((ref) => false);

/// Stats "Standings" section: ranks either individual transactions or
/// categories (the latter respecting [statsShowSubcategoriesProvider], same
/// grouping as the pie above). See GitHub #95.
enum StandingsMetric { transactions, categories }

final statsStandingsMetricProvider = StateProvider<StandingsMetric>(
  (ref) => StandingsMetric.transactions,
);

/// Standings sort direction: false (the default) ranks the highest amount
/// first; true reverses it to lowest first.
final statsStandingsAscendingProvider = StateProvider<bool>((ref) => false);

// ── Transactions search & filter ───────────────────────────────────────────
// Shared between the shared top bar (which owns the search/filter buttons —
// see `AppShell`) and `TransactionsScreen` (which applies them to the list),
// since the buttons no longer live inside the screen they act on.

final txSearchActiveProvider = StateProvider<bool>((ref) => false);
final txSearchQueryProvider = StateProvider<String>((ref) => '');

/// `null` == the "All" chip.
final txQuickFilterProvider = StateProvider<TxType?>((ref) => null);

/// The "Linked" chip — narrows the list to transactions with at least one
/// manual link and regroups it by link-cluster instead of by day (GitHub
/// #68). Mutually exclusive with [txQuickFilterProvider] in the UI (see
/// `_FilterChips` in `transactions_screen.dart`), not enforced here.
final txLinkedOnlyProvider = StateProvider<bool>((ref) => false);

/// Opens on this month — see [TransactionFilters.thisMonth].
final txAdvancedFiltersProvider = StateProvider<TransactionFilters>(
  (ref) => TransactionFilters.thisMonth(),
);

/// Bumped by `AppShell` whenever the Transactions tab is tapped while it's
/// already the active tab, so `TransactionsScreen` can scroll itself back to
/// the top — see GitHub #66. The value itself is meaningless, only the change
/// matters (a `ref.listen` trigger).
final txScrollToTopProvider = StateProvider<int>((ref) => 0);

/// Bumped by `AppShell`'s top bar when Calendar is the active tab and its
/// "Today" action is tapped — `CalendarScreen` listens and jumps to today.
/// The value itself is meaningless, only the change matters, same idiom as
/// `txScrollToTopProvider` above (GitHub #70).
final calendarGoToTodaySignalProvider = StateProvider<int>((ref) => 0);

/// Same idiom, for the ➕ action: money in, money out or a reminder on the
/// selected day.
final calendarAddSignalProvider = StateProvider<int>((ref) => 0);

/// True while the embedded `CalendarScreen` has anything but today selected
/// — another day of this month included — so `AppShell` shows its "Today"
/// action only when there's somewhere to go back from. Written by the
/// screen; never read for anything else.
final calendarAwayFromTodayProvider = StateProvider<bool>((ref) => false);

/// Same split-aware category aggregation as [spendByCategoryProvider], for a
/// whole calendar year instead of one month — composed locally so the
/// shared, month-scoped provider never has to know "year" exists.
final yearSpendByCategoryProvider = Provider.family<Map<int, Money>, int>((
  ref,
  year,
) {
  final txs = ref.watch(allTransactionsProvider).valueOrNull ?? const [];
  final splitsByTx = ref.watch(transactionSplitsByTxProvider);
  final kinds = ref.watch(_categoryKindsProvider);
  final refundHome = ref.watch(refundHomeDatesProvider);
  final out = <int, Money>{};
  for (final t in txs) {
    // A refund gives back to its category (GitHub #201), in the year of the
    // purchase it's linked to, else its own.
    if (AppDatabase.isRefund(t, kinds)) {
      if (t.modeId == null && (refundHome[t.id] ?? t.date).year == year) {
        out[t.categoryId!] =
            (out[t.categoryId!] ?? const Money.zero()) - t.amount;
      }
      continue;
    }
    if (t.type != TxType.expense || t.date.year != year) continue;
    // A mode's (trip's) spending is one slice of its own — see
    // `yearModeSpendProvider`.
    if (t.modeId != null) continue;
    if (t.categoryId != null) {
      out[t.categoryId!] =
          (out[t.categoryId!] ?? const Money.zero()) + t.amount;
    } else {
      for (final s in splitsByTx[t.id] ?? const []) {
        out[s.categoryId] =
            (out[s.categoryId] ?? const Money.zero()) + s.amount;
      }
    }
  }
  return out;
});

final spendByCategoryProvider = StreamProvider<Map<int, Money>>((ref) {
  final month = ref.watch(selectedMonthProvider);
  final startDay = ref.watch(budgetStartDayProvider);
  final period = budgetPeriodFor(month, startDay);
  return ref.watch(dbProvider).watchSpendByCategory(period.start, period.end);
});

/// [spendByCategoryProvider] with Overflow (Medium/Pro — see
/// [Budgets.overflowTargetCategoryId]) applied on top: for every budgeted
/// category whose own spend exceeds its budget and has an overflow target,
/// the excess (never the whole spend, only the part over the cap) is moved
/// into the target's entry. Off entirely in Basic mode, since the flag is
/// meaningless without budgets. Runs to a fixed point (repeating the pass
/// until nothing changes, capped at one pass per budget) so a chain
/// (A -> B -> C) cascades correctly regardless of list order, not just a
/// direct A -> B move.
///
/// Only [budgetProgressProvider] reads this. [categoryTransactionsProvider]
/// and [spendByCategoryProvider] itself deliberately keep showing every
/// transaction under its real category — Overflow re-labels a *summary*
/// number, it never rewrites the ledger.
final overflowAdjustedSpendProvider = Provider<Map<int, Money>>((ref) {
  final raw = ref.watch(spendByCategoryProvider).valueOrNull ?? {};
  if (ref.watch(appModeProvider) == AppMode.basic) return raw;
  final budgetsList = ref.watch(budgetsProvider).valueOrNull ?? const [];

  final out = Map<int, Money>.from(raw);
  for (var pass = 0; pass < budgetsList.length; pass++) {
    var changed = false;
    for (final b in budgetsList) {
      final target = b.overflowTargetCategoryId;
      if (target == null) continue;
      final spent = out[b.categoryId] ?? const Money.zero();
      if (spent.paise <= b.amount.paise) continue;
      final excess = spent - b.amount;
      if (excess.isZero) continue;
      out[b.categoryId] = b.amount;
      out[target] = (out[target] ?? const Money.zero()) + excess;
      changed = true;
    }
    if (!changed) break;
  }
  return out;
});

// ── Budgets ─────────────────────────────────────────────────────────────────

final budgetsProvider = StreamProvider<List<BudgetRow>>(
  (ref) => ref.watch(dbProvider).watchBudgets(),
);

/// One expense line on a category's Budget Detail page — either a normal
/// transaction wholly in that category, or one leg of a split expense, in
/// which case [amount] is that leg's slice, not the whole transaction.
typedef CategoryTx = ({TransactionRow tx, Money amount, bool isSplit});

/// Every expense in [categoryId] for the currently [selectedMonthProvider]
/// window — a parent category also pulls in its live children's spend, same
/// roll-up rule [budgetProgressProvider] already uses, so the numbers on this
/// page always agree with the summary tile that links to it.
final categoryTransactionsProvider = Provider.family<List<CategoryTx>, int>((
  ref,
  categoryId,
) {
  final month = ref.watch(selectedMonthProvider);
  final startDay = ref.watch(budgetStartDayProvider);
  final cats = ref.watch(categoryMapProvider);
  return _budgetLines(ref, {
    categoryId,
    for (final c in cats.values)
      if (c.parentId == categoryId) c.id,
  }, budgetPeriodFor(month, startDay));
});

/// What budgets count in [categoryIds] over [window], newest first — line
/// for line what `AppDatabase.watchSpendByCategory` adds up.
List<CategoryTx> _budgetLines(
  Ref ref,
  Set<int> categoryIds,
  ({DateTime start, DateTime end}) window,
) {
  final (:start, :end) = window;
  final txs = ref.watch(allTransactionsProvider).valueOrNull ?? const [];
  final splitsByTx = ref.watch(transactionSplitsByTxProvider);
  final kinds = ref.watch(_categoryKindsProvider);
  final refundHome = ref.watch(refundHomeDatesProvider);

  final out = <CategoryTx>[];
  for (final t in txs) {
    // A refund gives back to its category (GitHub #201) — a minus line, in
    // the period of the purchase it's linked to, else its own.
    if (AppDatabase.isRefund(t, kinds)) {
      final home = refundHome[t.id] ?? t.date;
      if (t.modeId == null &&
          categoryIds.contains(t.categoryId) &&
          !home.isBefore(start) &&
          !home.isAfter(end)) {
        out.add((tx: t, amount: -t.amount, isSplit: false));
      }
      continue;
    }
    if (t.date.isBefore(start) || t.date.isAfter(end)) continue;
    // Budgets don't count a mode's (trip's) spending.
    if (t.modeId != null) continue;
    if (t.type == TxType.expense) {
      if (t.categoryId != null) {
        if (categoryIds.contains(t.categoryId)) {
          out.add((tx: t, amount: t.amount, isSplit: false));
        }
        continue;
      }
      for (final s in splitsByTx[t.id] ?? const []) {
        if (categoryIds.contains(s.categoryId)) {
          out.add((tx: t, amount: s.amount, isSplit: true));
        }
      }
      continue;
    }
    // A categorized goal/loan transfer counts toward category drill-down.
    if (t.type == TxType.transfer && t.categoryId != null) {
      if (categoryIds.contains(t.categoryId)) {
        out.add((tx: t, amount: t.amount, isSplit: false));
      }
    }
  }
  out.sort((a, b) => b.tx.date.compareTo(a.tx.date));
  return out;
}

/// How far back a category's own page looks (GitHub #169).
enum CategoryRange { thisMonth, thisYear, allTime }

/// One line on a category's page: a transaction in the category or one of
/// its subcategories ([categoryId] says which), or one leg of a split
/// expense — then [amount] is that leg's slice, not the whole transaction.
typedef CategoryLine = ({
  TransactionRow tx,
  int categoryId,
  Money amount,
  bool isSplit,
});

/// Everything in a category over a [CategoryRange], newest first (GitHub
/// #169) — "where did the money go" for one category, all time if asked.
/// A parent pulls in every subcategory, archived ones too: past spending
/// stays where it happened. An expense category counts expenses, split legs
/// and categorized goal/loan transfers (same as [categoryTransactionsProvider]);
/// an income category counts money in.
final categoryLinesProvider =
    Provider.family<List<CategoryLine>, (int, CategoryRange)>(
      (ref, args) => _categoryLines(ref, args.$1, args.$2, null),
    );

/// [categoryLinesProvider] for one budget period, anchored at [month] (a
/// [selectedMonthProvider] value) instead of the current one — the
/// Dashboard's Spending list drills in at the month it's showing, past
/// months included.
final categoryMonthLinesProvider =
    Provider.family<List<CategoryLine>, (int, DateTime)>(
      (ref, args) =>
          _categoryLines(ref, args.$1, CategoryRange.thisMonth, args.$2),
    );

List<CategoryLine> _categoryLines(
  Ref ref,
  int categoryId,
  CategoryRange range,
  DateTime? month,
) {
  final all = [
    ...ref.watch(categoryMapProvider).values,
    ...?ref.watch(archivedCategoriesProvider).valueOrNull,
  ];
  final self = all.where((c) => c.id == categoryId).firstOrNull;
  if (self == null) return const [];
  final ids = {
    categoryId,
    for (final c in all)
      if (c.parentId == categoryId) c.id,
  };

  final now = DateTime.now();
  final ({DateTime start, DateTime end})? window = switch (range) {
    CategoryRange.allTime => null,
    CategoryRange.thisYear => (
      start: DateTime(now.year),
      end: DateTime(now.year + 1).subtract(const Duration(milliseconds: 1)),
    ),
    CategoryRange.thisMonth => () {
      final startDay = ref.watch(budgetStartDayProvider);
      return budgetPeriodFor(
        month ?? budgetPeriodAnchorFor(now, startDay),
        startDay,
      );
    }(),
  };

  final txs = ref.watch(allTransactionsProvider).valueOrNull ?? const [];
  final splitsByTx = ref.watch(transactionSplitsByTxProvider);
  final isIncome = self.kind == CategoryKind.income;
  final kinds = ref.watch(_categoryKindsProvider);
  final refundHome = ref.watch(refundHomeDatesProvider);
  // An everyday category leaves a mode's (trip's) spending to the mode;
  // a mode's own category is nothing but.
  final everyday = self.modeId == null;

  final out = <CategoryLine>[];
  for (final t in txs) {
    // A refund under this money-out category gives back to it (GitHub
    // #201): a minus line, dated by the purchase it's linked to.
    if (!isIncome && AppDatabase.isRefund(t, kinds)) {
      final home = refundHome[t.id] ?? t.date;
      if (ids.contains(t.categoryId) &&
          !(everyday && t.modeId != null) &&
          (window == null ||
              (!home.isBefore(window.start) && !home.isAfter(window.end)))) {
        out.add((
          tx: t,
          categoryId: t.categoryId!,
          amount: -t.amount,
          isSplit: false,
        ));
      }
      continue;
    }
    if (window != null &&
        (t.date.isBefore(window.start) || t.date.isAfter(window.end))) {
      continue;
    }
    if (everyday && t.modeId != null) continue;
    if (isIncome) {
      if (t.type == TxType.income && ids.contains(t.categoryId)) {
        out.add((
          tx: t,
          categoryId: t.categoryId!,
          amount: t.amount,
          isSplit: false,
        ));
      }
      continue;
    }
    if (t.type == TxType.expense) {
      if (t.categoryId != null) {
        if (ids.contains(t.categoryId)) {
          out.add((
            tx: t,
            categoryId: t.categoryId!,
            amount: t.amount,
            isSplit: false,
          ));
        }
        continue;
      }
      for (final split in splitsByTx[t.id] ?? const <TransactionSplitRow>[]) {
        if (ids.contains(split.categoryId)) {
          out.add((
            tx: t,
            categoryId: split.categoryId,
            amount: split.amount,
            isSplit: true,
          ));
        }
      }
      continue;
    }
    if (t.type == TxType.transfer && ids.contains(t.categoryId)) {
      out.add((
        tx: t,
        categoryId: t.categoryId!,
        amount: t.amount,
        isSplit: false,
      ));
    }
  }
  out.sort((a, b) {
    final byDate = b.tx.date.compareTo(a.tx.date);
    return byDate != 0 ? byDate : b.tx.id.compareTo(a.tx.id);
  });
  return out;
}

/// Live "previous period unspent" per rollover-enabled budgeted category —
/// max(0, previous period's [Budgets.amount] minus previous period's actual
/// spend), computed fresh from transactions exactly like
/// [spendByCategoryProvider], never from a stored ledger — a real device's
/// prior-period transactions never go away, so this can always be
/// recomputed on demand instead of needing its own running total. Doesn't
/// gate on [appModeProvider] itself — [effectiveBudgetAmountsProvider] does
/// — so a mode switch can never leave a stale carried-in amount cached here.
final _previousPeriodUnspentProvider = FutureProvider<Map<int, Money>>((
  ref,
) async {
  final month = ref.watch(selectedMonthProvider);
  final startDay = ref.watch(budgetStartDayProvider);
  final prevAnchor = DateTime(month.year, month.month - 1);
  final prevPeriod = budgetPeriodFor(prevAnchor, startDay);
  final prevSpend = await ref
      .watch(dbProvider)
      .watchSpendByCategory(prevPeriod.start, prevPeriod.end)
      .first;
  final budgetsList = ref.watch(budgetsProvider).valueOrNull ?? const [];

  final out = <int, Money>{};
  for (final b in budgetsList) {
    if (!b.rolloverEnabled) continue;
    final spent = prevSpend[b.categoryId] ?? const Money.zero();
    final unspent = b.amount - spent;
    out[b.categoryId] = unspent.isPositive ? unspent : const Money.zero();
  }
  return out;
});

/// Each budget's effective amount for the currently viewed period — base
/// [Budgets.amount] plus, when [Budgets.rolloverEnabled] (Pro only — see
/// [AppMode]), the previous period's unspent times [Budgets.rolloverDecayPct]
/// percent. Everything that shows or compares against "the budget" must read
/// this, not [BudgetRow.amount] directly, or Rollover silently does nothing.
final effectiveBudgetAmountsProvider = Provider<Map<int, Money>>((ref) {
  final budgetsList = ref.watch(budgetsProvider).valueOrNull ?? const [];
  final out = <int, Money>{for (final b in budgetsList) b.categoryId: b.amount};
  if (ref.watch(appModeProvider) != AppMode.pro) return out;
  final prevUnspent =
      ref.watch(_previousPeriodUnspentProvider).valueOrNull ?? const {};
  for (final b in budgetsList) {
    if (!b.rolloverEnabled) continue;
    final carried = prevUnspent[b.categoryId] ?? const Money.zero();
    if (carried.isZero) continue;
    final decayed = Money.fromPaise(
      (carried.paise * b.rolloverDecayPct) ~/ 100,
    );
    out[b.categoryId] = out[b.categoryId]! + decayed;
  }
  return out;
});

/// A budget joined with what has actually been spent this period.
typedef BudgetProgress = ({
  BudgetRow budget,
  CategoryRow category,
  Money spent,
  Money effectiveAmount,
  double fraction,
  bool overspent,
  bool nearingLimit,
});

final budgetProgressProvider = Provider<List<BudgetProgress>>((ref) {
  final budgets = ref.watch(budgetsProvider).valueOrNull ?? [];
  final spend = ref.watch(overflowAdjustedSpendProvider);
  final amounts = ref.watch(effectiveBudgetAmountsProvider);
  final cats = ref.watch(categoryMapProvider);

  final out = <BudgetProgress>[];
  for (final b in budgets) {
    final cat = cats[b.categoryId];
    if (cat == null) continue;
    // A budget on a parent covers its whole subtree: the category's own spend
    // plus every live child's. A budget on a child (or a childless category)
    // is just its own line.
    var spent = spend[b.categoryId] ?? const Money.zero();
    for (final c in cats.values) {
      if (c.parentId == b.categoryId) {
        spent += spend[c.id] ?? const Money.zero();
      }
    }
    final effectiveAmount = amounts[b.categoryId] ?? b.amount;
    // Refunds can take a period's spend below zero (GitHub #201) — the
    // bar just reads empty then.
    final fraction = effectiveAmount.isZero || !spent.isPositive
        ? 0.0
        : spent.paise / effectiveAmount.paise;
    out.add((
      budget: b,
      category: cat,
      spent: spent,
      effectiveAmount: effectiveAmount,
      fraction: fraction,
      overspent: fraction > 1.0,
      nearingLimit: fraction >= b.alertThresholdPct / 100 && fraction <= 1.0,
    ));
  }
  out.sort((a, b) => b.fraction.compareTo(a.fraction));
  return out;
});

// ── Budgets over several categories (GitHub #229) ───────────────────────────

final multiBudgetsProvider = StreamProvider<List<MultiBudget>>(
  (ref) => ref.watch(dbProvider).watchMultiBudgets(),
);

final _spendBetweenProvider = StreamProvider.autoDispose
    .family<Map<int, Money>, ({DateTime start, DateTime end})>(
      (ref, window) =>
          ref.watch(dbProvider).watchSpendByCategory(window.start, window.end),
    );

/// A budget over several categories joined with what was spent. [categories]
/// are the ones picked (archived ones included), [lines] the same with each
/// one's own limit and spend; [window] is the dates it covers.
typedef MultiBudgetProgress = ({
  MultiBudgetRow budget,
  List<CategoryRow> categories,
  List<MultiBudgetLine> lines,
  ({DateTime start, DateTime end}) window,
  Money spent,
  double fraction,
  bool overspent,
  bool nearingLimit,
});

typedef MultiBudgetLine = ({CategoryRow category, Money? limit, Money spent});

/// Each one over its own dates, or the month being viewed. Reads the real
/// spend, not [overflowAdjustedSpendProvider]: Overflow moves an excess
/// between two single-category limits, and would count here as money spent
/// in a category it wasn't. Never added to the Budgets total either — the
/// same spending may already be in a category's own budget.
final multiBudgetProgressProvider =
    Provider.autoDispose<List<MultiBudgetProgress>>((ref) {
      final budgets = ref.watch(multiBudgetsProvider).valueOrNull ?? const [];
      if (budgets.isEmpty) return const [];
      final all = {
        ...ref.watch(categoryMapProvider),
        for (final c
            in ref.watch(archivedCategoriesProvider).valueOrNull ??
                const <CategoryRow>[])
          c.id: c,
      };
      final month = ref.watch(selectedMonthProvider);
      final startDay = ref.watch(budgetStartDayProvider);
      return [
        for (final (:budget, :categoryIds, :limits) in budgets)
          () {
            final window = budget.windowFor(month, startDay);
            final spend = budget.hasDates
                ? ref.watch(_spendBetweenProvider(window)).valueOrNull
                : ref.watch(spendByCategoryProvider).valueOrNull;
            Money spentIn(Set<int> picked) => sumOfLimits([
              for (final id in multiBudgetCoverage(picked, all.values))
                ?spend?[id],
            ]);
            final spent = spentIn(categoryIds);
            final fraction = budget.amount.isZero || !spent.isPositive
                ? 0.0
                : spent.paise / budget.amount.paise;
            final levels = budget.alertLevelsPct;
            return (
              budget: budget,
              categories: [
                for (final c in all.values)
                  if (categoryIds.contains(c.id)) c,
              ],
              lines: [
                for (final c in all.values)
                  if (categoryIds.contains(c.id))
                    (category: c, limit: limits[c.id], spent: spentIn({c.id})),
              ],
              window: window,
              spent: spent,
              fraction: fraction,
              overspent: fraction > 1.0,
              nearingLimit:
                  fraction <= 1.0 &&
                  levels.isNotEmpty &&
                  fraction >= levels.first / 100,
            );
          }(),
      ];
    });

/// The transactions behind one [MultiBudgetProgress.spent].
final multiBudgetTransactionsProvider = Provider.autoDispose
    .family<List<CategoryTx>, int>((ref, budgetId) {
      final progress = ref
          .watch(multiBudgetProgressProvider)
          .where((p) => p.budget.id == budgetId)
          .firstOrNull;
      if (progress == null) return const [];
      return _budgetLines(
        ref,
        multiBudgetCoverage(
          {for (final c in progress.categories) c.id},
          [
            ...ref.watch(categoryMapProvider).values,
            ...?ref.watch(archivedCategoriesProvider).valueOrNull,
          ],
        ),
        progress.window,
      );
    });

/// The main budget's id in the month being viewed; null for Monthly, also
/// when the one picked doesn't run in that month — see [runningMainBudget].
final mainBudgetIdProvider = Provider<int?>((ref) {
  final picked = ref.watch(settingsProvider).valueOrNull?.mainBudgetId;
  if (picked == null) return null;
  final (:start, :end) = budgetPeriodFor(
    ref.watch(selectedMonthProvider),
    ref.watch(budgetStartDayProvider),
  );
  return runningMainBudget(
    ref.watch(multiBudgetsProvider).valueOrNull ?? const [],
    picked,
    start,
    end,
  )?.budget.id;
});

/// One limit of the main budget. [category] is null for a named budget
/// shown whole, because it has a total of its own.
typedef MainBudgetLine = ({
  CategoryRow? category,
  String name,
  int colorValue,
  String iconKey,
  Money spent,
  Money amount,
  double fraction,
  bool overspent,
  bool nearingLimit,
});

/// The main budget's limits, fullest first: what the Dashboard, Stats, More,
/// the score and the home-screen widgets show. Only the Budgets page shows
/// the others.
final mainBudgetLinesProvider = Provider<List<MainBudgetLine>>((ref) {
  final id = ref.watch(mainBudgetIdProvider);
  if (id == null) {
    return [
      for (final p in ref.watch(budgetProgressProvider))
        (
          category: p.category,
          name: p.category.name,
          colorValue: p.category.colorValue,
          iconKey: p.category.iconKey,
          spent: p.spent,
          amount: p.effectiveAmount,
          fraction: p.fraction,
          overspent: p.overspent,
          nearingLimit: p.nearingLimit,
        ),
    ];
  }
  final p = ref
      .watch(multiBudgetProgressProvider)
      .where((p) => p.budget.id == id)
      .firstOrNull;
  if (p == null) return const [];
  final b = p.budget;
  final limits = [for (final l in p.lines) ?l.limit];
  if (limits.length < p.lines.length || sumOfLimits(limits) != b.amount) {
    return [
      (
        category: null,
        name: b.name,
        colorValue: b.colorValue,
        iconKey: b.iconKey,
        spent: p.spent,
        amount: b.amount,
        fraction: p.fraction,
        overspent: p.overspent,
        nearingLimit: p.nearingLimit,
      ),
    ];
  }
  final near = (b.alertLevelsPct.firstOrNull ?? 80) / 100;
  final lines = <MainBudgetLine>[
    for (final (:category, :limit, :spent) in p.lines)
      () {
        final fraction = spent.isPositive ? spent.paise / limit!.paise : 0.0;
        return (
          category: category,
          name: category.name,
          colorValue: category.colorValue,
          iconKey: category.iconKey,
          spent: spent,
          amount: limit!,
          fraction: fraction,
          overspent: fraction > 1.0,
          nearingLimit: fraction >= near && fraction <= 1.0,
        );
      }(),
  ]..sort((a, b) => b.fraction.compareTo(a.fraction));
  return lines;
});

/// The Budgets home-screen widget's content — the same most-pressing-first
/// order [mainBudgetLinesProvider] already sorts into, capped to however
/// many rows the widget's static layout has. See `HomeWidgetService`.
final widgetBudgetSummaryProvider = Provider<List<WidgetBudgetLine>>((ref) {
  final progress = ref.watch(mainBudgetLinesProvider);
  return [
    for (final p in progress.take(HomeWidgetService.maxBudgetLines))
      _widgetBudgetLine(p),
  ];
});

WidgetBudgetLine _widgetBudgetLine(MainBudgetLine p) => (
  name: p.name,
  color: Color(p.colorValue),
  icon: AppIcons.resolve(p.iconKey),
  spent: p.spent,
  limit: p.amount,
);

/// The Budget ring widget's arcs (GitHub #256): every budget not inside
/// another budgeted category (whose spend already counts it, as on the
/// Budgets screen), in the categories' own order so the arcs don't swap
/// places as spending changes.
final widgetBudgetRingProvider = Provider<List<WidgetBudgetLine>>((ref) {
  final progress = ref.watch(mainBudgetLinesProvider);
  final budgeted = {for (final p in progress) ?p.category?.id};
  final top = [
    for (final p in progress)
      if (!budgeted.contains(p.category?.parentId)) p,
  ]..sort(
      (a, b) =>
          (a.category?.sortOrder ?? 0).compareTo(b.category?.sortOrder ?? 0),
    );
  return [for (final p in top) _widgetBudgetLine(p)];
});

/// The Goals widget's rows — most funded first, as on the Goals screen.
final widgetGoalsProvider = Provider<List<WidgetProgressLine>>((ref) {
  return [
    for (final g in ref.watch(goalProgressListProvider))
      (
        name: g.account.name,
        color: Color(g.account.colorValue),
        done: g.saved,
        total: g.detail.targetAmount,
      ),
  ];
});

/// The Loans widget's rows — paid off of each loan, oldest loan first.
final widgetLoansProvider = Provider<List<WidgetProgressLine>>((ref) {
  return [
    for (final l in ref.watch(loanProgressListProvider))
      if (l.outstanding.isPositive)
        (
          name: l.account.name,
          color: Color(l.account.colorValue),
          done: l.principal - l.outstanding,
          total: l.principal,
        ),
  ];
});

/// The "This Month" home-screen widget's content — this calendar month's
/// income and expense totals. Deliberately not [monthTotalsProvider]: that
/// one follows [selectedMonthProvider], which Stats/Calendar can point at a
/// different month, and the widget must always mean "this month", not
/// "whatever month was last browsed". See `HomeWidgetService`.
final widgetMonthSummaryProvider = Provider<({Money income, Money expense})>((
  ref,
) {
  final months = ref.watch(monthlyTotalsProvider(1));
  if (months.isEmpty) {
    return (income: const Money.zero(), expense: const Money.zero());
  }
  final current = months.single;
  return (income: current.income, expense: current.expense);
});

/// What the quick-add notification shows (GitHub #256) — null while it's
/// off, or its summary is. This budget period's figures, like the Budgets
/// screen: see [buildQuickAddSummary].
final quickAddSummaryProvider = Provider<QuickAddSummary?>((ref) {
  if (!PlatformFeatures.quickAddNotification) return null;
  if (!ref.watch(notificationQuickAddEnabledProvider)) return null;
  if (!ref.watch(notificationSummaryEnabledProvider)) return null;
  final totals = ref.watch(monthTotalsProvider).valueOrNull;
  final spend = ref.watch(spendByCategoryProvider).valueOrNull;
  if (totals == null || spend == null) return null;

  final cats = ref.watch(categoryMapProvider);
  final top = [
    for (final e in spend.entries)
      if (e.value.isPositive && cats[e.key] != null)
        (cats[e.key]!.name, e.value),
  ]..sort((a, b) => b.$2.paise.compareTo(a.$2.paise));

  final period = budgetPeriodFor(
    ref.watch(selectedMonthProvider),
    ref.watch(budgetStartDayProvider),
  );
  return buildQuickAddSummary(
    budgets: [
      for (final p in ref.watch(budgetProgressProvider))
        (
          parentId: p.category.parentId,
          categoryId: p.category.id,
          spent: p.spent,
          limit: p.effectiveAmount,
        ),
    ],
    periodSpent: totals.expense,
    periodIncome: totals.income,
    topCategories: top,
    periodEnd: period.end,
    now: DateTime.now(),
    hideAmounts: ref.watch(hideAmountsProvider),
  );
});

// ── Envelope Mode ────────────────────────────────────────────────────────────
//
// `category_balance` and `ready_to_assign` are derived here, reactively,
// from `allocations` + the ledger — never stored as a column. That is
// exactly the discipline that would have prevented the 1.3.0 parent/child
// budget double-count bug: a derived money value must be recomputed from its
// source rows every time, not cached and trusted.

final allAllocationsProvider = StreamProvider<List<AllocationRow>>(
  (ref) => ref.watch(dbProvider).watchAllAllocations(),
);

/// Every allocation, summed per (account, category) — see
/// [Allocations.amount] for the sign convention.
final _envelopeAllocatedProvider = Provider<Map<(int, int), Money>>((ref) {
  final rows = ref.watch(allAllocationsProvider).valueOrNull ?? const [];
  final out = <(int, int), Money>{};
  for (final a in rows) {
    final key = (a.accountId, a.categoryId);
    out[key] = (out[key] ?? const Money.zero()) + a.amount;
  }
  return out;
});

/// Every expense, summed per (account, category) it was actually paid from —
/// unlike [spendByCategoryProvider], this is scoped to one account (Envelope
/// Mode is per-account) and carries no month window (an envelope's balance
/// rolls forward, it never resets). Split legs count toward whichever
/// category they name, same as [spendByCategoryProvider].
final _envelopeSpentProvider = Provider<Map<(int, int), Money>>((ref) {
  final txs = ref.watch(allTransactionsProvider).valueOrNull ?? const [];
  final splitsByTx = ref.watch(transactionSplitsByTxProvider);

  final out = <(int, int), Money>{};
  void add(int accountId, int categoryId, Money amount) {
    final key = (accountId, categoryId);
    out[key] = (out[key] ?? const Money.zero()) + amount;
  }

  for (final t in txs) {
    if (t.type != TxType.expense) continue;
    if (t.categoryId != null) {
      add(t.accountId, t.categoryId!, t.amount);
    } else {
      for (final s in splitsByTx[t.id] ?? const []) {
        add(t.accountId, s.categoryId, s.amount);
      }
    }
  }
  return out;
});

/// Every account currently in Envelope Mode, in the same order
/// `watchAccounts()` returns (by `sortOrder`) — the shared "which accounts
/// feed the pool" set behind [categoryBalanceProvider] and
/// [readyToAssignProvider]. GitHub #48: multiple accounts can each opt in,
/// but there is exactly one pool across all of them, not one per account.
final envelopeModeAccountsProvider = Provider<List<AccountRow>>((ref) {
  final accounts = ref.watch(accountsProvider).valueOrNull ?? const [];
  return [
    for (final a in accounts)
      if (a.envelopeMode) a,
  ];
});

/// The account [addAllocation]/[moveAllocation] record a manual assign
/// against when there's no real transaction-level account to attribute it
/// to (e.g. a move made from the shared Ready to Assign screen rather than
/// alongside a specific transfer). Purely an audit trail — see
/// [Allocations.accountId] — never read back by [categoryBalanceProvider]
/// or [readyToAssignProvider], both of which pool across every account in
/// [envelopeModeAccountsProvider] regardless of which one a row names.
final defaultEnvelopeAccountIdProvider = Provider<int?>((ref) {
  final accounts = ref.watch(envelopeModeAccountsProvider);
  return accounts.isEmpty ? null : accounts.first.id;
});

/// `SUM(allocations) − SUM(expenses)` for one category, pooled across every
/// account in [envelopeModeAccountsProvider] — GitHub #48: one shared
/// balance per category, not one per account. An account that isn't (or is
/// no longer) in Envelope Mode never contributes here, even if it shares a
/// category with an Envelope-Mode account; otherwise an ordinary account's
/// everyday spending would silently drain the shared pool. Never touches
/// [Accounts.currentBalance] or `net worth` — Envelope Mode only re-labels
/// money already correctly tracked by the ledger, it never moves any.
final categoryBalanceProvider = Provider.family<Money, int>((ref, categoryId) {
  final poolAccountIds = {
    for (final a in ref.watch(envelopeModeAccountsProvider)) a.id,
  };
  final allocated = ref.watch(_envelopeAllocatedProvider);
  final spent = ref.watch(_envelopeSpentProvider);

  var balance = const Money.zero();
  for (final accountId in poolAccountIds) {
    final pairKey = (accountId, categoryId);
    balance +=
        (allocated[pairKey] ?? const Money.zero()) -
        (spent[pairKey] ?? const Money.zero());
  }
  return balance;
});

/// The three-state (RTA on) / two-state (RTA off) funding indicator for a
/// category with a [Budgets] ceiling — GitHub #100 v2. `overspent` always
/// wins regardless of funding; `funded`/`underfunded` only distinguish
/// whether the pooled envelope balance ([categoryBalanceProvider]) fully
/// backs the ceiling yet. Callers should only use this while
/// [rtaEnabledProvider] is on — with RTA off, fall back to
/// [BudgetProgress.nearingLimit] instead, which this deliberately doesn't
/// touch or replace.
enum CategoryFundingState { overspent, funded, underfunded }

/// Returns null when [categoryId] has no [Budgets] row — there's nothing to
/// color either way, in RTA on or off.
final categoryFundingStateProvider =
    Provider.family<CategoryFundingState?, int>((ref, categoryId) {
      final p = ref
          .watch(budgetProgressProvider)
          .where((p) => p.budget.categoryId == categoryId)
          .firstOrNull;
      if (p == null) return null;
      if (p.overspent) return CategoryFundingState.overspent;
      final balance = ref.watch(categoryBalanceProvider(categoryId));
      return balance >= p.effectiveAmount
          ? CategoryFundingState.funded
          : CategoryFundingState.underfunded;
    });

/// `Σ(currentBalance) − Σ(category_balance > 0)`, across every account in
/// [envelopeModeAccountsProvider] — GitHub #48: one shared Ready to Assign
/// figure, not one per account. A category that has gone negative
/// (overspent — allowed, shown in red, never blocked) does *not* reduce
/// this further: those rupees already left an account and are already
/// reflected in its `currentBalance`, so only a category still holding a
/// **positive**, unspent balance counts as "claimed". This keeps
/// `ready_to_assign` bounded by the pool's real combined balance in every
/// case.
final readyToAssignProvider = Provider<Money>((ref) {
  final poolAccounts = ref.watch(envelopeModeAccountsProvider);
  if (poolAccounts.isEmpty) return const Money.zero();
  final poolAccountIds = {for (final a in poolAccounts) a.id};

  final allocated = ref.watch(_envelopeAllocatedProvider);
  final spent = ref.watch(_envelopeSpentProvider);
  final categoryIds = <int>{
    for (final k in allocated.keys)
      if (poolAccountIds.contains(k.$1)) k.$2,
    for (final k in spent.keys)
      if (poolAccountIds.contains(k.$1)) k.$2,
  };

  var claimed = const Money.zero();
  for (final categoryId in categoryIds) {
    final balance = ref.watch(categoryBalanceProvider(categoryId));
    if (balance.isPositive) claimed += balance;
  }

  var totalBalance = const Money.zero();
  for (final a in poolAccounts) {
    totalBalance += a.currentBalance;
  }
  return totalBalance - claimed;
});

// ── Persons ─────────────────────────────────────────────────────────────────

final personsProvider = StreamProvider<List<PersonRow>>(
  (ref) => ref.watch(dbProvider).watchPersons(),
);

final archivedPersonsProvider = StreamProvider<List<PersonRow>>(
  (ref) => ref.watch(dbProvider).watchArchivedPersons(),
);

final personBalancesProvider = StreamProvider<Map<int, Money>>(
  (ref) => ref.watch(dbProvider).watchAllPersonBalances(),
);

/// Every person, archived included, by id — a payee linked to someone
/// archived still needs their name and photo.
final allPersonsByIdProvider = Provider<Map<int, PersonRow>>((ref) {
  final active = ref.watch(personsProvider).valueOrNull ?? const [];
  final archived = ref.watch(archivedPersonsProvider).valueOrNull ?? const [];
  return {
    for (final p in [...active, ...archived]) p.id: p,
  };
});

/// For naming the person on a `personOut` / `personIn` ledger row.
final personMapProvider = Provider<Map<int, PersonRow>>((ref) {
  final people = ref.watch(personsProvider).valueOrNull ?? const [];
  return {for (final p in people) p.id: p};
});

final personEntriesProvider = StreamProvider.family<List<PersonEntryRow>, int>(
  (ref, personId) => ref.watch(dbProvider).watchPersonEntries(personId),
);

/// Headline totals: what you'll collect, what you'll pay.
final personTotalsProvider = Provider<({Money youGet, Money youPay})>(
  (ref) => personTotalsOf(ref.watch(personBalancesProvider).valueOrNull ?? {}),
);

/// [personTotalsProvider]'s sum over any per-person balance map — the
/// dashboard also runs it over balances as they stood at a past month's end.
({Money youGet, Money youPay}) personTotalsOf(Map<int, Money> balances) {
  var youGet = const Money.zero();
  var youPay = const Money.zero();
  for (final b in balances.values) {
    if (b.isPositive) {
      youGet += b;
    } else if (b.isNegative) {
      youPay += b.abs;
    }
  }
  return (youGet: youGet, youPay: youPay);
}

// ── Groups ───────────────────────────────────────────────────────────────

final groupsProvider = StreamProvider<List<GroupRow>>(
  (ref) => ref.watch(dbProvider).watchGroups(),
);

final archivedGroupsProvider = StreamProvider<List<GroupRow>>(
  (ref) => ref.watch(dbProvider).watchArchivedGroups(),
);

final groupMembersProvider = StreamProvider.family<List<PersonRow>, int>(
  (ref, groupId) => ref.watch(dbProvider).watchGroupMembers(groupId),
);

final groupExpensesProvider = StreamProvider.family<List<GroupExpenseRow>, int>(
  (ref, groupId) => ref.watch(dbProvider).watchGroupExpenses(groupId),
);

/// Entry id → group id for every group-born person entry — see
/// [AppDatabase.watchPersonEntryGroupIds].
final personEntryGroupIdsProvider = StreamProvider<Map<int, int>>(
  (ref) => ref.watch(dbProvider).watchPersonEntryGroupIds(),
);

/// Transaction id → group id for every group-born transaction — see
/// [AppDatabase.watchTransactionGroupIds].
final transactionGroupIdsProvider = StreamProvider<Map<int, int>>(
  (ref) => ref.watch(dbProvider).watchTransactionGroupIds(),
);

/// Every group, archived ones included, by id — so a row born in a group
/// that was later archived still names it.
final allGroupsMapProvider = Provider<Map<int, GroupRow>>((ref) {
  final active = ref.watch(groupsProvider).valueOrNull ?? const [];
  final archived = ref.watch(archivedGroupsProvider).valueOrNull ?? const [];
  return {
    for (final g in [...active, ...archived]) g.id: g,
  };
});

final groupExpenseSharesProvider =
    StreamProvider.family<List<GroupExpenseShareRow>, int>(
      (ref, groupId) => ref.watch(dbProvider).watchGroupExpenseShares(groupId),
    );

/// Every pairwise debt inside group [groupId] — see [computeGroupDebts].
/// Pairs involving me use [groupMemberBalancesProvider] (repayments
/// applied); pairs between two other members come straight from the
/// shares, since their settle-ups can't be recorded.
final groupDebtsProvider = Provider.family<List<GroupDebt>, int>((
  ref,
  groupId,
) {
  final expenses = ref.watch(groupExpensesProvider(groupId)).valueOrNull;
  final shares = ref.watch(groupExpenseSharesProvider(groupId)).valueOrNull;
  if (expenses == null || shares == null) return const [];
  final payerOf = {for (final e in expenses) e.id: e.payerId};
  return computeGroupDebts(
    shares: [
      for (final s in shares)
        if (payerOf.containsKey(s.groupExpenseId))
          (
            payerId: payerOf[s.groupExpenseId],
            memberId: s.personId,
            amount: s.amount,
          ),
    ],
    myBalances: ref.watch(groupMemberBalancesProvider(groupId)),
  );
});

/// Person id → (group id → amount): what each person owes (`+`) or is owed
/// (`-`) in each group, with their individual repayments applied to groups
/// first — see [allocateGroupDues]. The Individual tab keeps showing each
/// person's full total, which already includes these same group shares.
final groupDuesByPersonProvider = Provider<Map<int, Map<int, Money>>>((ref) {
  final entries = ref.watch(allPersonEntriesProvider).valueOrNull ?? const [];
  final groupOf =
      ref.watch(personEntryGroupIdsProvider).valueOrNull ?? const <int, int>{};
  final byPerson = <int, List<PersonLedgerItem>>{};
  for (final e in entries) {
    byPerson.putIfAbsent(e.personId, () => []).add((
      id: e.id,
      date: e.date,
      signed: e.direction == PersonDirection.theyOwe ? e.amount : -e.amount,
      groupId: groupOf[e.id],
    ));
  }
  return {
    for (final entry in byPerson.entries)
      entry.key: allocateGroupDues(entry.value),
  };
});

/// Each person's amount within group [groupId] (`+` they owe you, `-` you
/// owe them) — only what this group's split created, less repayments.
final groupMemberBalancesProvider = Provider.family<Map<int, Money>, int>((
  ref,
  groupId,
) {
  final dues = ref.watch(groupDuesByPersonProvider);
  return {for (final entry in dues.entries) entry.key: ?entry.value[groupId]};
});

/// A group's aggregate balance — the sum of [groupMemberBalancesProvider],
/// so it reflects only what this group's split created, never a member's
/// unrelated individual dues.
/// Every group's aggregate balance by id, in one pass — what
/// [groupBalanceProvider] gives one group at a time. A group with no
/// shares yet has no entry at all.
final allGroupBalancesProvider = Provider<Map<int, Money>>((ref) {
  final totals = <int, Money>{};
  for (final byGroup in ref.watch(groupDuesByPersonProvider).values) {
    for (final entry in byGroup.entries) {
      totals[entry.key] =
          (totals[entry.key] ?? const Money.zero()) + entry.value;
    }
  }
  return totals;
});

final groupBalanceProvider = Provider.family<Money, int>((ref, groupId) {
  return ref
      .watch(groupMemberBalancesProvider(groupId))
      .values
      .fold(const Money.zero(), (sum, b) => sum + b);
});

// ── Reminders ───────────────────────────────────────────────────────────────

final remindersProvider = StreamProvider<List<ReminderRow>>(
  (ref) => ref.watch(dbProvider).watchReminders(),
);

final openRemindersProvider = Provider<List<ReminderRow>>((ref) {
  final all = ref.watch(remindersProvider).valueOrNull ?? [];
  return all.where((r) => r.status == ReminderStatus.open).toList();
});

/// One row in the dashboard's "Upcoming" strip — a cash reminder or an Auto
/// rule's next occurrence, whichever comes first.
typedef UpcomingItem = ({
  DateTime date,
  String title,
  Money? amount,
  bool isOutgoing,
  bool isReminder,
  int id,
});

/// Every open reminder and active Auto rule due within [days], nearest first.
/// Composed from providers already watched elsewhere — see the "compose,
/// don't resubscribe" note on [monthlyTotalsProvider].
final upcomingPaymentsProvider = Provider.family<List<UpcomingItem>, int>((
  ref,
  days,
) {
  final reminders = ref.watch(openRemindersProvider);
  final rules = ref.watch(recurringRulesProvider).valueOrNull ?? const [];
  final windowEnd = DateTime.now()
      .add(Duration(days: days))
      .add(const Duration(days: 1));

  final items = <UpcomingItem>[
    for (final r in reminders)
      if (r.dueDate.isBefore(windowEnd))
        (
          date: r.dueDate,
          title: r.title,
          amount: r.amount,
          isOutgoing: r.direction == ReminderDirection.pay,
          isReminder: true,
          id: r.id,
        ),
    for (final r in rules)
      if (r.isActive && r.nextDueDate.isBefore(windowEnd))
        (
          date: r.nextDueDate,
          title: r.name,
          // A promo in its window quotes at the promo price — same check as
          // `_RuleTile._onPromo` in the Auto tab, so the two never disagree
          // about what the next occurrence actually costs (GitHub #94).
          amount: r.promoAmount != null && (r.promoOccurrencesLeft ?? 0) > 0
              ? r.promoAmount
              : r.amount,
          isOutgoing: r.kind == CategoryKind.expense,
          isReminder: false,
          id: r.id,
        ),
  ]..sort((a, b) => a.date.compareTo(b.date));
  return items;
});

// ── Recurring rules (Auto) ──────────────────────────────────────────────────

final recurringRulesProvider = StreamProvider<List<RecurringRuleRow>>(
  (ref) => ref.watch(dbProvider).watchRecurringRules(),
);

/// Paused rules, across both kinds — [AutoScreen] hides these from its main
/// list entirely and [ArchivedAutoRulesScreen] is the only place they still
/// show, with a way back in (see GitHub #61).
final archivedRecurringRulesProvider = Provider<List<RecurringRuleRow>>((ref) {
  final rules = ref.watch(recurringRulesProvider).valueOrNull ?? const [];
  return rules.where((r) => !r.isActive).toList();
});

/// Every Auto rule (active or paused) that pays into goal/loan [accountId] —
/// what the goal and loan detail screens show as their auto-save / auto-pay.
final recurringRulesIntoAccountProvider =
    Provider.family<List<RecurringRuleRow>, int>((ref, accountId) {
      final rules = ref.watch(recurringRulesProvider).valueOrNull ?? const [];
      return rules.where((r) => r.toAccountId == accountId).toList();
    });

/// For naming the rule behind a transaction's [TransactionRow.recurringRuleId].
final recurringRuleMapProvider = Provider<Map<int, RecurringRuleRow>>((ref) {
  final rules = ref.watch(recurringRulesProvider).valueOrNull ?? const [];
  return {for (final r in rules) r.id: r};
});

/// Every transaction a rule has actually posted, keyed by
/// [TransactionRow.recurringRuleId] — the Auto equivalent of
/// [accountTransactionsProvider] for a rule, which has no account id of its
/// own. Composed from [allTransactionsProvider] rather than a dedicated
/// query — same "compose, don't resubscribe" reasoning as
/// [upcomingPaymentsProvider].
final ruleTransactionsProvider =
    Provider.family<AsyncValue<List<TransactionRow>>, int>((ref, ruleId) {
      return ref
          .watch(allTransactionsProvider)
          .whenData(
            (txs) => txs.where((t) => t.recurringRuleId == ruleId).toList(),
          );
    });

// ── Settings ────────────────────────────────────────────────────────────────

final settingsProvider = StreamProvider<SettingRow>(
  (ref) => ref.watch(dbProvider).watchSettings(),
);

/// The account picked to start every new transaction (GitHub #226), as
/// stored: it may since have been archived or deleted, so a caller only
/// uses it when it's still among the accounts it offers.
final defaultAccountIdProvider = Provider<int?>(
  (ref) => ref.watch(settingsProvider).valueOrNull?.defaultAccountId,
);

/// Whether Add opens with every field showing rather than the short form
/// (GitHub #218). Null until settings have loaded.
final addShowsAllFieldsProvider = Provider<bool?>(
  (ref) => ref.watch(settingsProvider).valueOrNull?.addShowsAllFields,
);

/// The theme the user picked. Falls back to [ThemeChoice.fallback] while the
/// settings row is loading, and if the database never opens — the app must
/// still be able to paint its own error screen.
///
/// Follows [ThemeLibrary] too: an imported theme that is updated or removed
/// while it's on repaints the app.
final themeChoiceProvider = Provider<ThemeChoice>((ref) {
  void refresh() => ref.invalidateSelf();
  ThemeLibrary.changes.addListener(refresh);
  ref.onDispose(() => ThemeLibrary.changes.removeListener(refresh));
  final name = ref.watch(settingsProvider).valueOrNull?.themeName;
  return ThemeChoice.parse(name);
});

/// The Glass theme's material and glassiness, as saved.
final savedGlassFeelProvider = Provider<GlassFeel>((ref) {
  return GlassFeel.parse(ref.watch(settingsProvider).valueOrNull?.glassStyle);
});

/// While the glassiness slider is being dragged: the value under the
/// finger, so the whole app behind the sheet follows it live without a
/// database write per frame. Null once it's let go and saved.
final glassFeelPreviewProvider = StateProvider<GlassFeel?>((ref) => null);

/// The glass actually shown — the slider's live value, else the saved one.
final glassFeelProvider = Provider<GlassFeel>((ref) {
  return ref.watch(glassFeelPreviewProvider) ??
      ref.watch(savedGlassFeelProvider);
});

/// Text-size multiplier, as a percentage — 100 is normal. See
/// `Settings.fontScalePercent`.
final fontScalePercentProvider = Provider<int>((ref) {
  return ref.watch(settingsProvider).valueOrNull?.fontScalePercent ?? 100;
});

/// How much bolder/lighter than the theme's own weight text reads. See
/// `Settings.fontWeightDelta`.
final fontWeightDeltaProvider = Provider<int>((ref) {
  return ref.watch(settingsProvider).valueOrNull?.fontWeightDelta ?? 0;
});

/// The font family the user picked, or [AppFontFamily.system] to keep each
/// theme's own choice.
final fontFamilyProvider = Provider<AppFontFamily>((ref) {
  final name = ref.watch(settingsProvider).valueOrNull?.fontFamily;
  return AppFontFamily.fromName(name);
});

/// Currencies the person made themselves — see `customCurrencyList`, which
/// this keeps in step too.
final customCurrenciesProvider = StreamProvider<List<Currency>>(
  (ref) => ref.watch(dbProvider).watchCustomCurrencies().map((rows) {
    final list = [
      for (final r in rows)
        Currency(r.code, r.symbol, r.name, decimalDigits: r.decimalDigits),
    ];
    setCustomCurrencyList(list);
    return list;
  }),
);

/// The currency the user picked. An unknown code degrades to the default, so a
/// bad setting never blanks out every amount in the app.
final currencyProvider = Provider<Currency>((ref) {
  final code = ref.watch(settingsProvider).valueOrNull?.currencyCode;
  // A custom parent currency resolves once its row is loaded (or edited).
  ref.watch(customCurrenciesProvider);
  return currencyForCode(code);
});

/// Where the user lives (`Settings.countryCode`), as an ISO code. Before a
/// country was ever stored (databases from older versions), it falls back
/// to the parent currency's home when that's unambiguous — ₹ means India.
/// Null when neither says.
final homeCountryProvider = Provider<String?>((ref) {
  final stored = ref.watch(settingsProvider).valueOrNull?.countryCode;
  if (stored != null && stored.isNotEmpty) return stored.toUpperCase();
  return ref.watch(currencyProvider).code == 'INR' ? 'IN' : null;
});

/// Whether India-only tools (India's income tax, GST, PPF) are offered —
/// the user lives in India. Before a country was stored, ₹ stands for
/// India (see [homeCountryProvider] and `indiaToolsFor`).
final indiaToolsProvider = Provider<bool>((ref) {
  final country = ref.watch(settingsProvider).valueOrNull?.countryCode;
  if (country != null && country.isNotEmpty) return isIndia(country);
  return indiaToolsFor(ref.watch(currencyProvider).code);
});

/// Whether double-tapping ➕ starts voice add: it understands this
/// country's phrases ([voiceAddCountries]) and the phone can listen.
final voiceAddAvailableProvider = Provider<bool>((ref) {
  final country = ref.watch(homeCountryProvider);
  return PlatformFeatures.voiceAdd && voiceAddCountries.contains(country);
});

/// Whether to draw the currency symbol. Defaults to shown while settings load.
final showCurrencySymbolProvider = Provider<bool>((ref) {
  return ref.watch(settingsProvider).valueOrNull?.showCurrencySymbol ?? true;
});

/// Which day of the month Dashboard/Budgets/Stats treat as the start of a
/// "month" — 1 (an ordinary calendar month) while settings load or for
/// every install that hasn't opted into a payday-anchored cycle.
final budgetStartDayProvider = Provider<int>((ref) {
  return ref.watch(settingsProvider).valueOrNull?.budgetStartDay ?? 1;
});

/// One row per currency that has a rate entered, each the most recent — the
/// Currency settings screen's list.
final currencyRatesProvider = StreamProvider<List<CurrencyRateRow>>(
  (ref) => ref.watch(dbProvider).watchCurrentRates(),
);

/// Whether "Mark as repaid" (Persons) is offered at all. Off by default —
/// lending/borrowing stays out of income/expense unless asked for.
final countRepaymentsAsIncomeProvider = Provider<bool>((ref) {
  return ref.watch(settingsProvider).valueOrNull?.countRepaymentsAsIncome ??
      false;
});

/// The app user's own UPI VPA — set once in Settings, required to build a
/// `upi://collect` link (the "Request" button on a person who owes the
/// user). Null until set.
final myUpiIdProvider = Provider<String?>((ref) {
  return ref.watch(settingsProvider).valueOrNull?.myUpiId;
});

/// The app user's own display name, sent as `pn` on a collect link.
final myUpiNameProvider = Provider<String?>((ref) {
  return ref.watch(settingsProvider).valueOrNull?.myUpiName;
});

/// The app user's own PayPal.me id — set once in Settings, required to
/// build the "Request" link on a person who owes the user. Null until set.
final myPaypalProvider = Provider<String?>((ref) {
  return ref.watch(settingsProvider).valueOrNull?.myPaypal;
});

/// The app user's own Venmo username, for the "Request" link.
final myVenmoProvider = Provider<String?>((ref) {
  return ref.watch(settingsProvider).valueOrNull?.myVenmo;
});

/// The app user's own Cash App cashtag, for the "Request" link.
final myCashappProvider = Provider<String?>((ref) {
  return ref.watch(settingsProvider).valueOrNull?.myCashapp;
});

/// The app user's own Revolut.me username, for the "Request" link.
final myRevolutProvider = Provider<String?>((ref) {
  return ref.watch(settingsProvider).valueOrNull?.myRevolut;
});

/// Whether the UPI button/fields are offered at all — see "Payment
/// support" in Settings. Defaults true while settings load.
final upiEnabledProvider = Provider<bool>((ref) {
  return ref.watch(settingsProvider).valueOrNull?.upiEnabled ?? true;
});

/// Same as [upiEnabledProvider], for PayPal.
final paypalEnabledProvider = Provider<bool>((ref) {
  return ref.watch(settingsProvider).valueOrNull?.paypalEnabled ?? true;
});

/// Same as [upiEnabledProvider], for Venmo.
final venmoEnabledProvider = Provider<bool>((ref) {
  return ref.watch(settingsProvider).valueOrNull?.venmoEnabled ?? true;
});

/// Same as [upiEnabledProvider], for Cash App.
final cashappEnabledProvider = Provider<bool>((ref) {
  return ref.watch(settingsProvider).valueOrNull?.cashappEnabled ?? true;
});

/// Same as [upiEnabledProvider], for Revolut.
final revolutEnabledProvider = Provider<bool>((ref) {
  return ref.watch(settingsProvider).valueOrNull?.revolutEnabled ?? true;
});

/// Whether the "Pay without internet" (USSD *99#) beta is on — gates both
/// its Settings sub-row and the Persons screen FAB. Defaults false: unlike
/// the payment methods above, this is new, unfamiliar UI, not something to
/// hide from users who don't need it.
final ussdPayEnabledProvider = Provider<bool>((ref) {
  if (!PlatformFeatures.ussdPay) return false;
  return ref.watch(settingsProvider).valueOrNull?.ussdPayEnabled ?? false;
});

/// Whether a key file is set up (GitHub #242), on or off.
final hasKeyFileProvider = Provider<bool>(
  (ref) => ref.watch(settingsProvider).valueOrNull?.keyFileHash != null,
);

/// Same as [pinUnlockEnabledProvider], for the key file.
final keyFileUnlockEnabledProvider = Provider<bool>(
  (ref) =>
      ref.watch(settingsProvider).valueOrNull?.keyFileUnlockEnabled ?? false,
);

/// Whether backups carry the receipt photos (GitHub #233).
final backupIncludesReceiptsProvider = Provider<bool>(
  (ref) =>
      ref.watch(settingsProvider).valueOrNull?.backupIncludesReceipts ?? false,
);

/// How many receipt photos there are and their total size — what turning
/// "Include receipt photos" on adds to each backup.
final receiptImagesSizeProvider =
    FutureProvider.autoDispose<({int count, int bytes})>((ref) {
      // Again whenever the ledger changes.
      ref.watch(allTransactionsProvider);
      return ref.watch(dbProvider).receiptImagesSize();
    });

/// Whether a duress PIN is set (GitHub #245). Always false inside the
/// decoy, whose settings never carry one.
final hasDuressPinProvider = Provider<bool>(
  (ref) => ref.watch(settingsProvider).valueOrNull?.duressPinHash != null,
);

/// What the duress PIN does — see [DuressAction].
final duressActionProvider = Provider<DuressAction>(
  (ref) =>
      ref.watch(settingsProvider).valueOrNull?.duressAction ??
      DuressAction.decoy,
);

/// Whether a passcode is set at all — the switch the app-lock gate checks on
/// every launch and resume.
final hasPasscodeProvider = Provider<bool>((ref) {
  return ref.watch(settingsProvider).valueOrNull?.passcodeHash != null;
});

final biometricEnabledProvider = Provider<bool>((ref) {
  // A backup from a phone with it on must not offer it in a browser.
  if (!PlatformFeatures.biometrics) return false;
  return ref.watch(settingsProvider).valueOrNull?.biometricEnabled ?? false;
});

/// The current passcode's digit count — 4, 5 or 6. Null in [Settings] means
/// 4 (every passcode set before length was configurable, see GitHub #18).
final passcodeLengthProvider = Provider<int>((ref) {
  return ref.watch(settingsProvider).valueOrNull?.passcodeLength ?? 4;
});

final preventScreenshotsProvider = Provider<bool>((ref) {
  return ref.watch(settingsProvider).valueOrNull?.preventScreenshots ?? false;
});

/// Whether a small on-screen reminder shows whenever [preventScreenshotsProvider]
/// is off. Off by default — opt-in, since leaving screenshot-blocking off can
/// be a deliberate choice, not an oversight (GitHub #90).
final screenshotReminderEnabledProvider = Provider<bool>((ref) {
  return ref.watch(settingsProvider).valueOrNull?.screenshotReminderEnabled ??
      false;
});

/// Whether the lock screen shows its screenshot-blocking shortcut (GitHub
/// #138). Off by default.
final lockScreenScreenshotShortcutProvider = Provider<bool>((ref) {
  return ref
          .watch(settingsProvider)
          .valueOrNull
          ?.lockScreenScreenshotShortcut ??
      false;
});

/// Whether a master recovery phrase is set — the switch the lock screen
/// checks alongside [failedPasscodeAttemptsProvider] (GitHub #74).
final hasMasterPhraseProvider = Provider<bool>((ref) {
  return ref.watch(settingsProvider).valueOrNull?.masterPhraseHash != null;
});

/// Which method the lock screen shows first when more than one is ready
/// (GitHub #104 → independent on/off toggles, OR semantics) — see
/// [Settings.unlockMethod]'s doc. Defaults to `pin`, matching the column's
/// own default. Widgets that need the method that's actually usable right
/// now (falling back off a stale/turned-off preference) should read
/// [readyUnlockMethodsProvider] instead — this is a raw display preference,
/// not a "which one is active" answer.
final unlockMethodProvider = Provider<UnlockMethod>((ref) {
  return ref.watch(settingsProvider).valueOrNull?.unlockMethod ??
      UnlockMethod.pin;
});

/// Whether an authenticator-app (TOTP) secret is set — alongside
/// [hasPasscodeProvider]/[hasMasterPhraseProvider], the third method's own
/// "is its credential configured" switch.
final hasTotpProvider = Provider<bool>((ref) {
  return ref.watch(settingsProvider).valueOrNull?.totpSecret != null;
});

/// Whether PIN is turned on as one of the (possibly several) OR'd unlock
/// methods — the Settings toggle's own value. Meaningless without
/// [hasPasscodeProvider] also true; see `isUnlockMethodReady`.
final pinUnlockEnabledProvider = Provider<bool>((ref) {
  return ref.watch(settingsProvider).valueOrNull?.pinUnlockEnabled ?? true;
});

/// Same as [pinUnlockEnabledProvider], for the master recovery phrase.
final masterPhraseUnlockEnabledProvider = Provider<bool>((ref) {
  return ref.watch(settingsProvider).valueOrNull?.masterPhraseUnlockEnabled ??
      false;
});

/// Same as [pinUnlockEnabledProvider], for the authenticator app (TOTP).
final totpUnlockEnabledProvider = Provider<bool>((ref) {
  return ref.watch(settingsProvider).valueOrNull?.totpUnlockEnabled ?? false;
});

/// Every unlock method that's both turned on and has its credential
/// configured, in [UnlockMethod.values] order — what the lock screen's "try
/// another method" offers, and what the Settings toggles must never
/// collectively empty out.
final readyUnlockMethodsProvider = Provider<List<UnlockMethod>>((ref) {
  final settings = ref.watch(settingsProvider).valueOrNull;
  return settings == null ? const [] : readyUnlockMethods(settings);
});

/// Whether *any* unlock method is ready right now — the single "is the app
/// really locked right now" answer from [hasUnlockCredential], exposed as a
/// provider so widgets don't each reconstruct the same switch over
/// [settingsProvider].
final hasUnlockCredentialProvider = Provider<bool>((ref) {
  final settings = ref.watch(settingsProvider).valueOrNull;
  return settings != null && hasUnlockCredential(settings);
});

final masterPhraseAttemptThresholdProvider = Provider<int>((ref) {
  return ref
          .watch(settingsProvider)
          .valueOrNull
          ?.masterPhraseAttemptThreshold ??
      5;
});

/// Consecutive wrong-PIN count, persisted with no time decay. The lock
/// screen forces master-phrase entry once this reaches the threshold.
final failedPasscodeAttemptsProvider = Provider<int>((ref) {
  return ref.watch(settingsProvider).valueOrNull?.failedPasscodeAttempts ?? 0;
});

/// Whether the calendar's selected-day section shows an inflow/outflow total
/// strip. On by default — see GitHub #75.
/// First-use hints already dismissed (GitHub #257). Null — no hints at
/// all — until settings have loaded, so a hint never flashes up for someone
/// who's seen it, and until the welcome flow is done: the tips are for the
/// app as it is once it's set up.
final seenHintsProvider = Provider<Set<String>?>((ref) {
  final settings = ref.watch(settingsProvider).valueOrNull;
  if (settings == null || !settings.onboarded) return null;
  final raw = settings.seenHints;
  return {
    for (final h in raw.split(','))
      if (h.isNotEmpty) h,
  };
});

final showCalendarDayTotalsProvider = Provider<bool>((ref) {
  return ref.watch(settingsProvider).valueOrNull?.showCalendarDayTotals ?? true;
});

/// Which day the week starts on — see [WeekStart].
final weekStartProvider = Provider<WeekStart>((ref) {
  return ref.watch(settingsProvider).valueOrNull?.weekStart ?? WeekStart.monday;
});

/// Calendar day cells show figures instead of dots (GitHub #218) — see
/// `Settings.calendarShowsAmounts`.
/// The Calendar's spending heatmap (GitHub #257).
final calendarHeatmapProvider = Provider<bool>((ref) {
  return ref.watch(settingsProvider).valueOrNull?.calendarHeatmap ?? false;
});

final calendarShowsAmountsProvider = Provider<bool>((ref) {
  return ref.watch(settingsProvider).valueOrNull?.calendarShowsAmounts ?? false;
});

/// The format Share opens on — whatever was sent last (see [ShareFormat]).
final shareFormatProvider = Provider<ShareFormat>((ref) {
  return ref.watch(settingsProvider).valueOrNull?.shareFormat ??
      ShareFormat.image;
});

/// Whether the bottom nav bar shows each item's small text label under its
/// icon. On by default; off collapses the bar to icon-only.
final showBottomNavLabelsProvider = Provider<bool>((ref) {
  return ref.watch(settingsProvider).valueOrNull?.showBottomNavLabels ?? true;
});

/// Holding ➕ always opens the quick-actions ring now — there's no switch
/// for it any more, so `Settings.holdMenuEnabled` is no longer read. (With
/// every slot left empty, holding ➕ still opens Search instead.)
final holdMenuEnabledProvider = Provider<bool>((ref) => true);

/// The hold-➕ radial menu's 8 stored slot ids, index-aligned with
/// `holdMenuSlotAngles` (`''` = empty). Unresolved here on purpose — see
/// [holdMenuActionsProvider] for what the menu actually shows.
final holdMenuSlotsProvider = Provider<List<String>>((ref) {
  final raw = ref.watch(settingsProvider).valueOrNull?.holdMenuSlots ?? '';
  return parseHoldMenuSlots(raw);
});

/// [holdMenuSlotsProvider] resolved against the live templates and app
/// mode — `null` per empty/unavailable slot (deleted template, Basic-hidden
/// module).
final holdMenuActionsProvider = Provider<List<QuickActionSpec?>>((ref) {
  final templates =
      ref.watch(transactionTemplatesProvider).valueOrNull ?? const [];
  final mode = ref.watch(appModeProvider);
  final india = ref.watch(indiaToolsProvider);
  return [
    for (final id in ref.watch(holdMenuSlotsProvider))
      resolveQuickAction(
        id,
        templates: templates,
        mode: mode,
        indiaTools: india,
      ),
  ];
});

/// Extra logical pixels of bottom clearance layered over the OS's own
/// reported nav-bar inset — 0 unless the user turned it up in Settings ▸
/// Customize bottom nav to fix an overlap the OS didn't account for
/// (GitHub #78). See `Settings.extraBottomInset`.
final extraBottomInsetProvider = Provider<int>((ref) {
  return ref.watch(settingsProvider).valueOrNull?.extraBottomInset ?? 0;
});

/// Icon keys most recently picked from the icon sheet, newest first — see
/// `Settings.frequentIconKeys` and `AppDatabase.recordIconUsed`.
final frequentIconKeysProvider = Provider<List<String>>((ref) {
  final raw = ref.watch(settingsProvider).valueOrNull?.frequentIconKeys ?? '';
  return raw.isEmpty ? const [] : raw.split(',');
});

/// Minutes the app may sit backgrounded before the next resume re-locks it —
/// `0` means immediately. See GitHub #60.
final pinTimeoutMinutesProvider = Provider<int>((ref) {
  return ref.watch(settingsProvider).valueOrNull?.pinTimeoutMinutes ?? 0;
});

/// Which numpad style the lock screen (and set/change-passcode screen) draws.
/// See GitHub #81.
final lockScreenStyleProvider = Provider<LockScreenStyle>((ref) {
  return ref.watch(settingsProvider).valueOrNull?.lockScreenStyle ??
      LockScreenStyle.classic;
});

/// How More → Trips & events lays out — see [ModesViewMode].
final modesViewModeProvider = Provider<ModesViewMode>((ref) {
  return ref.watch(settingsProvider).valueOrNull?.modesViewMode ??
      ModesViewMode.cards;
});

/// How the More hub lays out its items — see [MoreScreenViewMode].
final moreScreenViewModeProvider = Provider<MoreScreenViewMode>((ref) {
  return ref.watch(settingsProvider).valueOrNull?.moreScreenViewMode ??
      MoreScreenViewMode.list;
});

/// Settings → Colours (GitHub #156): each money direction's colour (null =
/// built-in) and how transaction icons are coloured.
typedef MoneyColorChoice = ({
  int? income,
  int? expense,
  int? transfer,
  int? person,
  TxIconBackground iconMode,
  int? iconColor,
});

final moneyColorChoiceProvider = Provider<MoneyColorChoice>((ref) {
  final s = ref.watch(settingsProvider).valueOrNull;
  return (
    income: s?.incomeColor,
    expense: s?.expenseColor,
    transfer: s?.transferColor,
    person: s?.personColor,
    iconMode: s?.txIconBackground ?? TxIconBackground.category,
    iconColor: s?.txIconColor,
  );
});

/// How the Dashboard's Accounts widget lays out — see
/// [DashboardAccountsStyle].
final dashboardAccountsStyleProvider = Provider<DashboardAccountsStyle>((ref) {
  return ref.watch(settingsProvider).valueOrNull?.dashboardAccountsStyle ??
      DashboardAccountsStyle.slider;
});

/// The top bar's own buttons, left to right (GitHub #248) — null while
/// nothing was picked, which keeps the built-in set.
final topBarButtonsProvider = Provider<List<TopBarButton>?>((ref) {
  return parseTopBarButtons(
    ref.watch(settingsProvider).valueOrNull?.topBarButtons,
  );
});

/// What swiping a transaction does each way (GitHub #243).
final txSwipeActionsProvider = Provider<TxSwipeActions>((ref) {
  return parseTxSwipeActions(
    ref.watch(settingsProvider).valueOrNull?.txSwipeActions,
  );
});

/// Bumped to lock XPENC now — the top bar's Lock button (GitHub #248).
/// `XpencApp` listens and shows the lock screen if an app lock is set.
final lockNowSignalProvider = StateProvider<int>((ref) => 0);

/// Whether every amount app-wide is masked — the top bar's eye icon. See
/// `AmountVisibilityScope` in `money_text.dart`.
final hideAmountsProvider = Provider<bool>((ref) {
  return ref.watch(settingsProvider).valueOrNull?.hideAmounts ?? false;
});

/// The active tier — see [AppMode]. Purely a UI/nav gate: `AppShell` and
/// `DashboardScreen` read this to decide what to show, but it never blocks a
/// database write the data layer would otherwise allow.
final appModeProvider = Provider<AppMode>((ref) {
  return ref.watch(settingsProvider).valueOrNull?.appMode ?? AppMode.medium;
});

/// Whether Ready to Assign — the shared envelope pool — is turned on
/// globally (GitHub #100 v2). Budget (the per-category ceiling system) is
/// always on regardless of this flag; see [BudgetingMode]'s doc comment for
/// the superseded enum this replaces.
final rtaEnabledProvider = Provider<bool>((ref) {
  return ref.watch(settingsProvider).valueOrNull?.rtaEnabled ?? false;
});

/// A standing notification with "Add expense" / "Add income" shortcuts —
/// off by default. See GitHub #38.
/// Settings → CONECTR → "Send dues to PLANR".
final shareDuesWithPlanrProvider = Provider<bool>((ref) {
  return ref.watch(settingsProvider).valueOrNull?.shareDuesWithPlanr ?? false;
});

final notificationQuickAddEnabledProvider = Provider<bool>((ref) {
  return ref.watch(settingsProvider).valueOrNull?.notificationQuickAddEnabled ??
      false;
});

final notificationSummaryEnabledProvider = Provider<bool>((ref) {
  return ref.watch(settingsProvider).valueOrNull?.notificationSummaryEnabled ??
      true;
});

/// The account a quick-add reply posts to — null means "use the first
/// account" (see `AppDatabase.resolveQuickAddAccountId`).
final quickAddAccountIdProvider = Provider<int?>((ref) {
  return ref.watch(settingsProvider).valueOrNull?.quickAddAccountId;
});

/// A daily nudge to log spending — hour/minute in the user's local wall
/// clock, defaulting to 8 PM.
typedef ExpenseReminderSettings = ({bool enabled, int hour, int minute});

final expenseReminderProvider = Provider<ExpenseReminderSettings>((ref) {
  final row = ref.watch(settingsProvider).valueOrNull;
  return (
    enabled: row?.expenseReminderEnabled ?? false,
    hour: row?.expenseReminderHour ?? 20,
    minute: row?.expenseReminderMinute ?? 0,
  );
});

// ── Message auto-capture ────────────────────────────────────────────────────

/// The phone's SMS inbox (Auto money tracking). Overridden in tests.
final smsInboxProvider = Provider<SmsInbox>((ref) => const ChannelSmsInbox());

/// Whether this build may read SMS at all — Android builds made with
/// XPENC_SMS=on, and debug builds (android/app/build.gradle.kts).
final smsDeclaredProvider = FutureProvider<bool>(
  (ref) => ref.watch(smsInboxProvider).declared(),
);

/// Bank SMS on Android; nothing elsewhere. A build that doesn't declare
/// READ_SMS reports itself unsupported, so capture stays a no-op there.
final messageSourceProvider = Provider<MessageSource>(
  (ref) => PlatformFeatures.smsCapture
      ? SmsMessageSource(ref.watch(smsInboxProvider))
      : const NullMessageSource(),
);

final captureServiceProvider = Provider<CaptureService>(
  (ref) => CaptureService(
    db: ref.watch(dbProvider),
    source: ref.watch(messageSourceProvider),
  ),
);

final shareIntakeServiceProvider = Provider<ShareIntakeService>(
  (ref) => ShareIntakeService(db: ref.watch(dbProvider)),
);

/// Cards awaiting review, plus auto-filled ones shown for information.
final pendingCardsProvider = StreamProvider<List<PendingTxnRow>>(
  (ref) => ref.watch(dbProvider).watchPendingCards(),
);

final pendingCountProvider = Provider<int>(
  (ref) => ref.watch(pendingCardsProvider).valueOrNull?.length ?? 0,
);

final allPendingProvider = StreamProvider<List<PendingTxnRow>>(
  (ref) => ref.watch(dbProvider).watchAllPendingTxns(),
);

final pendingOcrCorrectionsProvider = StreamProvider<List<OcrCorrectionRow>>(
  (ref) => ref.watch(dbProvider).watchPendingOcrCorrections(),
);

final sentOcrCorrectionsProvider = StreamProvider<List<OcrCorrectionRow>>(
  (ref) => ref.watch(dbProvider).watchSentOcrCorrections(),
);

final merchantRulesProvider = StreamProvider<List<MerchantRuleRow>>(
  (ref) => ref.watch(dbProvider).watchMerchantRules(),
);

final senderRulesProvider = StreamProvider<List<SenderRuleRow>>(
  (ref) => ref.watch(dbProvider).watchSenderRules(),
);

// ── Notifications ───────────────────────────────────────────────────────────

final notificationServiceProvider = Provider<NotificationService>(
  (ref) => NotificationService(ref.watch(dbProvider)),
);

final homeWidgetServiceProvider = Provider<HomeWidgetService>(
  (ref) => const HomeWidgetService(),
);

// ── Categories management ───────────────────────────────────────────────────

final allCategoriesProvider = StreamProvider<List<CategoryRow>>(
  (ref) => ref.watch(dbProvider).watchAllCategories(),
);

// ── Per-account history ─────────────────────────────────────────────────────

/// Every transaction touching an account, including transfers in and out and
/// anything paid via a debit card linked to it.
final accountTransactionsProvider =
    StreamProvider.family<List<TransactionRow>, int>(
      (ref, accountId) =>
          ref.watch(dbProvider).watchTransactionsForAccount(accountId),
    );

final accountByIdProvider = StreamProvider.family<AccountRow?, int>(
  (ref, id) => ref.watch(dbProvider).watchAccount(id),
);

final transactionByIdProvider = StreamProvider.family<TransactionRow?, int>(
  (ref, id) => ref.watch(dbProvider).watchTransaction(id),
);

/// Every leg of the hybrid/split payment a transaction belongs to (itself
/// included), or empty for an ordinary one — see GitHub #43 and
/// `AppDatabase.paymentGroupLegs`. Re-reads whenever the ledger changes, so
/// a leg edited or deleted elsewhere is reflected without a manual refresh.
final paymentGroupLegsProvider =
    FutureProvider.family<List<TransactionRow>, int>((ref, id) {
      ref.watch(allTransactionsProvider);
      return ref.watch(dbProvider).paymentGroupLegs(id);
    });

/// Raw rows of every manual transaction-to-transaction link, across the
/// whole ledger — see GitHub #64 and `AppDatabase.watchTransactionLinks`.
final _transactionLinkRowsProvider = StreamProvider<List<TransactionLinkRow>>(
  (ref) => ref.watch(dbProvider).watchTransactionLinks(),
);

/// Every category's kind, archived ones too — what makes money in a refund
/// (GitHub #201): money in under a money-out category.
final _categoryKindsProvider = Provider<Map<int, CategoryKind>>((ref) {
  return {
    for (final c in ref.watch(categoryMapProvider).values) c.id: c.kind,
    for (final c
        in ref.watch(archivedCategoriesProvider).valueOrNull ??
            const <CategoryRow>[])
      c.id: c.kind,
  };
});

/// Refund → the date of the purchase it's linked to (GitHub #201), so it
/// counts in that purchase's budget period. See
/// [AppDatabase.refundHomeDates].
final refundHomeDatesProvider = Provider<Map<int, DateTime>>((ref) {
  final links = ref.watch(_transactionLinkRowsProvider).valueOrNull;
  if (links == null || links.isEmpty) return const {};
  final txs = ref.watch(allTransactionsProvider).valueOrNull ?? const [];
  return AppDatabase.refundHomeDates(
    links: links,
    transactions: {for (final t in txs) t.id: t},
    kinds: ref.watch(_categoryKindsProvider),
  );
});

/// The other transaction(s) manually linked to [id], either direction.
/// Re-reads whenever a link is added/removed or the ledger changes, so a
/// linked transaction edited or deleted elsewhere is reflected without a
/// manual refresh.
final linkedTransactionsProvider =
    FutureProvider.family<List<TransactionRow>, int>((ref, id) {
      ref.watch(allTransactionsProvider);
      ref.watch(_transactionLinkRowsProvider);
      return ref.watch(dbProvider).linkedTransactions(id);
    });

/// Every linked transaction id mapped to a canonical cluster id — a union-find
/// over [TransactionLinks] so `A-B` and `B-C` collapse into one cluster of 3
/// even though they're two separate rows (see the Transactions tab's "Linked"
/// chip, GitHub #68). A transaction absent from this map isn't linked to
/// anything.
final txLinkClusterProvider = Provider<Map<int, int>>((ref) {
  final links = ref.watch(_transactionLinkRowsProvider).valueOrNull ?? const [];
  final parent = <int, int>{};

  int find(int x) {
    parent.putIfAbsent(x, () => x);
    while (parent[x] != x) {
      parent[x] = parent[parent[x]!]!;
      x = parent[x]!;
    }
    return x;
  }

  for (final link in links) {
    final rootA = find(link.transactionAId);
    final rootB = find(link.transactionBId);
    if (rootA != rootB) parent[rootA] = rootB;
  }

  return {for (final id in parent.keys) id: find(id)};
});

// ── Shopping lists ──────────────────────────────────────────────────────────

final shoppingListsProvider = StreamProvider<List<ShoppingListRow>>(
  (ref) => ref.watch(dbProvider).watchShoppingLists(),
);

final shoppingItemsProvider = StreamProvider.family<List<ShoppingItemRow>, int>(
  (ref, listId) => ref.watch(dbProvider).watchShoppingItems(listId),
);

final allShoppingItemsProvider = StreamProvider<List<ShoppingItemRow>>(
  (ref) => ref.watch(dbProvider).watchAllShoppingItems(),
);

/// Item counts per list, for the lists overview — how many total and how
/// many already checked off.
typedef ShoppingListSummary = ({int total, int checked});

final shoppingListSummaryProvider = Provider<Map<int, ShoppingListSummary>>((
  ref,
) {
  final items = ref.watch(allShoppingItemsProvider).valueOrNull ?? const [];
  final out = <int, ({int total, int checked})>{};
  for (final item in items) {
    final listId = item.listId;
    if (listId == null) continue;
    final current = out[listId] ?? (total: 0, checked: 0);
    out[listId] = (
      total: current.total + 1,
      checked: current.checked + (item.isChecked ? 1 : 0),
    );
  }
  return out;
});

// ── Savings goals ───────────────────────────────────────────────────────────
//
// A goal is a real AccountType.goal account (see GoalDetails in tables.dart)
// — `saved` is simply that account's own balance, never a separate figure to
// keep in sync.

final goalDetailsProvider = StreamProvider<List<GoalDetailRow>>(
  (ref) => ref.watch(dbProvider).watchGoalDetails(),
);

final goalDetailProvider = StreamProvider.family<GoalDetailRow?, int>(
  (ref, accountId) => ref.watch(dbProvider).watchGoalDetail(accountId),
);

/// Goals with "Show in Money in / out" on (GitHub #173) — the only goals an
/// income/expense picker offers. Every other goal stays transfer-only.
final moneyInOutGoalIdsProvider = Provider<Set<int>>((ref) {
  final details = ref.watch(goalDetailsProvider).valueOrNull ?? const [];
  return {
    for (final d in details)
      if (d.showInMoneyInOut) d.accountId,
  };
});

/// Whether money in / out may post against [a] — anything but a loan, and a
/// goal only when its "Show in Money in / out" switch is on.
bool takesMoneyInOut(AccountRow a, Set<int> moneyInOutGoalIds) =>
    switch (a.type) {
      AccountType.loan => false,
      AccountType.goal => moneyInOutGoalIds.contains(a.id),
      _ => true,
    };

typedef GoalProgress = ({
  AccountRow account,
  GoalDetailRow detail,
  Money saved,
  double fraction,
  bool reached,
});

/// Archived goals drop out on their own: [accountMapProvider] only ever
/// holds non-archived accounts, so a goal whose account has been archived
/// simply has no match here.
final goalProgressListProvider = Provider<List<GoalProgress>>((ref) {
  final details = ref.watch(goalDetailsProvider).valueOrNull ?? const [];
  final accountMap = ref.watch(accountMapProvider);
  final out = <GoalProgress>[
    for (final d in details)
      if (accountMap[d.accountId] case final account?)
        _goalProgressOf(account, d),
  ];
  // Most-funded goal first (GitHub #77); ties keep creation order so the
  // list doesn't reshuffle unnecessarily among equally-funded goals.
  out.sort((a, b) {
    final byFraction = b.fraction.compareTo(a.fraction);
    if (byFraction != 0) return byFraction;
    return a.account.createdAt.compareTo(b.account.createdAt);
  });
  return out;
});

final goalProgressProvider = Provider.family<GoalProgress?, int>((
  ref,
  accountId,
) {
  final detail = ref.watch(goalDetailProvider(accountId)).valueOrNull;
  final account = ref.watch(accountMapProvider)[accountId];
  if (detail == null || account == null) return null;
  return _goalProgressOf(account, detail);
});

GoalProgress _goalProgressOf(AccountRow account, GoalDetailRow detail) {
  final saved = account.currentBalance;
  final fraction = detail.targetAmount.isZero
      ? 0.0
      : saved.paise / detail.targetAmount.paise;
  return (
    account: account,
    detail: detail,
    saved: saved,
    fraction: fraction.clamp(0.0, 1.0),
    reached: saved.paise >= detail.targetAmount.paise,
  );
}

// ── Loans ────────────────────────────────────────────────────────────────────

final loanDetailsProvider = StreamProvider<List<LoanDetailRow>>(
  (ref) => ref.watch(dbProvider).watchLoanDetails(),
);

final loanDetailProvider = Provider.family<LoanDetailRow?, int>((
  ref,
  accountId,
) {
  final details = ref.watch(loanDetailsProvider).valueOrNull ?? const [];
  for (final d in details) {
    if (d.accountId == accountId) return d;
  }
  return null;
});

typedef LoanProgress = ({
  AccountRow account,
  LoanDetailRow detail,
  Money outstanding,
  Money principal,
  double fraction,
  // Everything below is null for a "basic" loan — one with no
  // interestRatePct set — so an existing loan renders exactly as it always
  // has (see LoanDetailScreen).
  Money? emi,
  Money? nextInterest,
  Money? nextPrincipal,
  Money? totalInterestScheduled,
  Money? totalPayableScheduled,
  Money totalInterestPaid,
  Money? interestSaved,
  int? monthsSaved,
});

final loanProgressListProvider = Provider<List<LoanProgress>>((ref) {
  final details = ref.watch(loanDetailsProvider).valueOrNull ?? const [];
  final accountMap = ref.watch(accountMapProvider);
  final allTx = ref.watch(allTransactionsProvider).valueOrNull ?? const [];
  final out = <LoanProgress>[
    for (final d in details)
      if (accountMap[d.accountId] case final account?)
        _loanProgressOf(account, d, allTx),
  ];
  out.sort((a, b) => a.account.createdAt.compareTo(b.account.createdAt));
  return out;
});

final loanProgressProvider = Provider.family<LoanProgress?, int>((
  ref,
  accountId,
) {
  final detail = ref.watch(loanDetailProvider(accountId));
  final account = ref.watch(accountMapProvider)[accountId];
  if (detail == null || account == null) return null;
  final allTx = ref.watch(allTransactionsProvider).valueOrNull ?? const [];
  return _loanProgressOf(account, detail, allTx);
});

// ── Credit card statements (GitHub #91) ─────────────────────────────────────

/// `null` means the card isn't tracking a statement cycle.
final creditCardDetailsProvider =
    StreamProvider.family<CreditCardDetailRow?, int>(
      (ref, accountId) =>
          ref.watch(dbProvider).watchCreditCardDetails(accountId),
    );

/// The next payment-due date for a tracked card, recomputed live off
/// whatever "today" is — `null` means the card isn't tracking a cycle.
final creditCardNextDueDateProvider = Provider.family<DateTime?, int>((
  ref,
  accountId,
) {
  final detail = ref.watch(creditCardDetailsProvider(accountId)).valueOrNull;
  if (detail == null) return null;
  return AppDatabase.creditCardNextDueDate(
    today: DateTime.now(),
    statementDay: detail.statementDay,
    dueDay: detail.dueDay,
  );
});

/// The statement period currently accumulating charges — `null` means the
/// card isn't tracking a cycle.
final creditCardStatementPeriodProvider =
    Provider.family<({DateTime start, DateTime end})?, int>((ref, accountId) {
      final detail = ref
          .watch(creditCardDetailsProvider(accountId))
          .valueOrNull;
      if (detail == null) return null;
      return AppDatabase.creditCardStatementPeriod(
        today: DateTime.now(),
        statementDay: detail.statementDay,
      );
    });

/// The rule that pays a card's statement by itself (GitHub #183) — `null`
/// when it doesn't have one.
final cardAutoPayRuleProvider = StreamProvider.family<RecurringRuleRow?, int>(
  (ref, cardId) => ref.watch(dbProvider).watchCardAutoPayRule(cardId),
);

/// A tracked card's last statement (GitHub #183) — `null` when the card
/// isn't tracking a cycle, or until the ledger has loaded.
final creditCardStatementProvider = Provider.family<CardStatement?, int>((
  ref,
  accountId,
) {
  final detail = ref.watch(creditCardDetailsProvider(accountId)).valueOrNull;
  final txs = ref.watch(allTransactionsProvider).valueOrNull;
  final accounts = ref.watch(accountsProvider).valueOrNull;
  if (detail == null || txs == null || accounts == null) return null;
  for (final card in accounts) {
    if (card.id != accountId) continue;
    return cardStatementOf(
      card: card,
      txs: txs,
      today: DateTime.now(),
      statementDay: detail.statementDay,
      dueDay: detail.dueDay,
    );
  }
  return null;
});

LoanProgress _loanProgressOf(
  AccountRow account,
  LoanDetailRow detail,
  List<TransactionRow> allTx,
) {
  final principal = Money.fromPaise(-account.openingBalance.paise);
  final currentBalance = account.currentBalance;
  final outstanding = currentBalance.isNegative
      ? Money.fromPaise(-currentBalance.paise)
      : const Money.zero();
  final paid = principal - outstanding;
  final fraction = principal.isZero
      ? 1.0
      : (paid.paise / principal.paise).clamp(0.0, 1.0);

  // Every interest expense ever posted against this loan — any expense
  // leg sharing a paymentGroupId with a transfer into this loan account
  // (see AppDatabase._postLoanPaymentLegs). Zero for a loan that's never
  // had a split payment (old plain transfers, or a rate-less "basic" loan).
  final groupIds = <int>{
    for (final t in allTx)
      if (t.type == TxType.transfer &&
          t.toAccountId == account.id &&
          t.paymentGroupId != null)
        t.paymentGroupId!,
  };
  var totalInterestPaid = const Money.zero();
  if (groupIds.isNotEmpty) {
    for (final t in allTx) {
      if (t.type == TxType.expense &&
          t.paymentGroupId != null &&
          groupIds.contains(t.paymentGroupId)) {
        totalInterestPaid += t.amount;
      }
    }
  }

  final rate = detail.interestRatePct;
  if (rate == null) {
    return (
      account: account,
      detail: detail,
      outstanding: outstanding,
      principal: principal,
      fraction: fraction,
      emi: detail.emiAmount,
      nextInterest: null,
      nextPrincipal: null,
      totalInterestScheduled: null,
      totalPayableScheduled: null,
      totalInterestPaid: totalInterestPaid,
      interestSaved: null,
      monthsSaved: null,
    );
  }

  final tenure = detail.tenureMonths;
  final emi =
      detail.emiAmount ??
      (tenure != null && tenure > 0
          ? LoanAmortization.calculateEmi(
              principal: principal,
              annualRatePct: rate,
              tenureMonths: tenure,
            )
          : null);

  Money? nextInterest;
  Money? nextPrincipal;
  Money? totalInterestScheduled;
  Money? totalPayableScheduled;
  Money? interestSaved;
  int? monthsSaved;

  if (emi != null) {
    nextInterest = LoanAmortization.periodInterest(
      outstandingPrincipal: outstanding,
      annualRatePct: rate,
    );
    if (nextInterest.paise > emi.paise) nextInterest = emi;
    nextPrincipal = Money.fromPaise(emi.paise - nextInterest.paise);

    final original = LoanAmortization.amortizeToZero(
      startingBalance: principal,
      annualRatePct: rate,
      emi: emi,
    );
    totalInterestScheduled = original.totalInterest;
    totalPayableScheduled = principal + original.totalInterest;

    final startDate = detail.startDate;
    if (startDate != null && outstanding.isPositive) {
      final now = DateTime.now();
      // EMIs already due: the start date is the *first* EMI, so it counts
      // too once this month's due day has passed — comparing against one
      // payment fewer reported a phantom one-EMI "saving" on every loan.
      final elapsedMonths =
          (now.year - startDate.year) * 12 +
          (now.month - startDate.month) +
          (now.day >= startDate.day ? 1 : 0);
      if (elapsedMonths > 0) {
        // Where the ORIGINAL schedule (no prepayments) would be after the
        // same number of months, so it can be compared against where the
        // loan actually is now.
        final elapsed = LoanAmortization.amortizeFor(
          startingBalance: principal,
          annualRatePct: rate,
          emi: emi,
          months: elapsedMonths,
        );
        final originalRemainingInterest = Money.fromPaise(
          original.totalInterest.paise - elapsed.interestSoFar.paise,
        );
        final originalRemainingMonths = original.months - elapsed.monthsElapsed;

        final projected = LoanAmortization.amortizeToZero(
          startingBalance: outstanding,
          annualRatePct: rate,
          emi: emi,
        );

        final savedMoney = Money.fromPaise(
          originalRemainingInterest.paise - projected.totalInterest.paise,
        );
        if (savedMoney.isPositive) {
          interestSaved = savedMoney;
          final savedMonths = originalRemainingMonths - projected.months;
          monthsSaved = savedMonths > 0 ? savedMonths : 0;
        }
      }
    }
  }

  return (
    account: account,
    detail: detail,
    outstanding: outstanding,
    principal: principal,
    fraction: fraction,
    emi: emi,
    nextInterest: nextInterest,
    nextPrincipal: nextPrincipal,
    totalInterestScheduled: totalInterestScheduled,
    totalPayableScheduled: totalPayableScheduled,
    totalInterestPaid: totalInterestPaid,
    interestSaved: interestSaved,
    monthsSaved: monthsSaved,
  );
}

// ── Tags ────────────────────────────────────────────────────────────────────

final tagsProvider = StreamProvider<List<TagRow>>(
  (ref) => ref.watch(dbProvider).watchTags(),
);

/// Tags offered everywhere — a mode's own tags (see [Tags.modeId]) only
/// inside it. [tagMapProvider] still resolves them all.
final everydayTagsProvider = Provider<List<TagRow>>((ref) {
  final tags = ref.watch(tagsProvider).valueOrNull ?? const [];
  return [
    for (final t in tags)
      if (t.modeId == null) t,
  ];
});

final tagMapProvider = Provider<Map<int, TagRow>>((ref) {
  final tags = ref.watch(tagsProvider).valueOrNull ?? const [];
  return {for (final t in tags) t.id: t};
});

final _transactionTagLinksProvider = StreamProvider<List<TransactionTagRow>>(
  (ref) => ref.watch(dbProvider).watchAllTransactionTags(),
);

/// Every transaction's tags, keyed by transaction id — composed from the raw
/// links plus the tag map so list/detail rows never issue a query per row.
final transactionTagsByTxProvider = Provider<Map<int, List<TagRow>>>((ref) {
  final links = ref.watch(_transactionTagLinksProvider).valueOrNull ?? const [];
  final tagMap = ref.watch(tagMapProvider);
  final out = <int, List<TagRow>>{};
  for (final link in links) {
    final tag = tagMap[link.tagId];
    if (tag == null) continue;
    (out[link.transactionId] ??= []).add(tag);
  }
  return out;
});

final _personEntryTagLinksProvider = StreamProvider<List<PersonEntryTagRow>>(
  (ref) => ref.watch(dbProvider).watchAllPersonEntryTags(),
);

/// Every person entry's tags, keyed by entry id (GitHub #168) — the same
/// shape as [transactionTagsByTxProvider].
final personEntryTagsByEntryProvider = Provider<Map<int, List<TagRow>>>((ref) {
  final links = ref.watch(_personEntryTagLinksProvider).valueOrNull ?? const [];
  final tagMap = ref.watch(tagMapProvider);
  final out = <int, List<TagRow>>{};
  for (final link in links) {
    final tag = tagMap[link.tagId];
    if (tag == null) continue;
    (out[link.entryId] ??= []).add(tag);
  }
  return out;
});

// ── Tag groups ──────────────────────────────────────────────────────────────

final tagGroupsProvider = StreamProvider<List<TagGroupRow>>(
  (ref) => ref.watch(dbProvider).watchTagGroups(),
);

final _tagGroupTagLinksProvider = StreamProvider<List<TagGroupTagRow>>(
  (ref) => ref.watch(dbProvider).watchAllTagGroupTags(),
);

/// Every group's member tags, keyed by group id — same compose-don't-
/// resubscribe shape as [transactionTagsByTxProvider].
final tagGroupTagsByGroupProvider = Provider<Map<int, List<TagRow>>>((ref) {
  final links = ref.watch(_tagGroupTagLinksProvider).valueOrNull ?? const [];
  final tagMap = ref.watch(tagMapProvider);
  final out = <int, List<TagRow>>{};
  for (final link in links) {
    final tag = tagMap[link.tagId];
    if (tag == null) continue;
    (out[link.groupId] ??= []).add(tag);
  }
  return out;
});

// ── Transaction templates ────────────────────────────────────────────────────

/// Saved ➕-flow prefills (GitHub #125), newest first.
final transactionTemplatesProvider =
    StreamProvider<List<TransactionTemplateRow>>(
      (ref) => ref.watch(dbProvider).watchTransactionTemplates(),
    );

// ── Split expenses ──────────────────────────────────────────────────────────

final _transactionSplitLinksProvider =
    StreamProvider<List<TransactionSplitRow>>(
      (ref) => ref.watch(dbProvider).watchAllTransactionSplits(),
    );

/// Every transaction's split lines, keyed by transaction id — same
/// compose-don't-resubscribe shape as [transactionTagsByTxProvider].
final transactionSplitsByTxProvider =
    Provider<Map<int, List<TransactionSplitRow>>>((ref) {
      final links =
          ref.watch(_transactionSplitLinksProvider).valueOrNull ?? const [];
      final out = <int, List<TransactionSplitRow>>{};
      for (final s in links) {
        (out[s.transactionId] ??= []).add(s);
      }
      return out;
    });

// ── Payees ──────────────────────────────────────────────────────────────────
//
// A payee is free text on an expense or income (GitHub #62 — a salary needs
// one too), not its own table (see Transactions.payee in tables.dart) — these
// all derive their view by grouping that column out of transactions already
// being watched elsewhere. Compose, don't re-subscribe.

/// Distinct payee names used on past expenses/income, most recently used
/// first — the source for autocomplete suggestions on the add/edit screen.
final payeeSuggestionsProvider = Provider<List<String>>((ref) {
  final txs = ref.watch(allTransactionsProvider).valueOrNull ?? const [];
  final lastUsed = <String, DateTime>{};
  for (final t in txs) {
    final p = t.payee;
    if (!t.type.isIncomeOrExpense || p == null || p.isEmpty) continue;
    final seen = lastUsed[p];
    if (seen == null || t.date.isAfter(seen)) lastUsed[p] = t.date;
  }
  return lastUsed.keys.toList()
    ..sort((a, b) => lastUsed[b]!.compareTo(lastUsed[a]!));
});

/// One payee's net flow: income minus expense, how many transactions, and
/// when one last happened. [net] is signed — positive when a payee has paid
/// more than they've been paid (e.g. an employer, income-only), negative the
/// other way (e.g. a shop, expense-only). [person] is set when this payee is
/// one of the user's people (picked as a person, or connected later) — the
/// hub then shows their avatar and [payee] is their current name.
typedef PayeeSummary = ({
  String payee,
  PersonRow? person,
  Money net,
  int count,
  DateTime lastUsed,
});

/// Every payee named on an expense or income, ranked by absolute net flow —
/// the Payees hub. Rows linked to a person group by that person (so a rename
/// never splits them); everything else groups by the payee text.
final payeeSummariesProvider = Provider<List<PayeeSummary>>((ref) {
  final txs = ref.watch(viewTransactionsProvider).valueOrNull ?? const [];
  final people = ref.watch(allPersonsByIdProvider);
  final nets = <String, Money>{};
  final counts = <String, int>{};
  final lastUsed = <String, DateTime>{};
  final names = <String, String>{};
  final personOf = <String, PersonRow>{};
  for (final t in txs) {
    final p = t.payee;
    if (!t.type.isIncomeOrExpense || p == null || p.isEmpty) continue;
    final person = t.personId == null ? null : people[t.personId];
    final key = person == null ? 'n:$p' : 'p:${person.id}';
    if (person != null) personOf[key] = person;
    names[key] = person?.name ?? p;
    final signed = t.type == TxType.expense ? -t.amount : t.amount;
    nets[key] = (nets[key] ?? const Money.zero()) + signed;
    counts[key] = (counts[key] ?? 0) + 1;
    final seen = lastUsed[key];
    if (seen == null || t.date.isAfter(seen)) lastUsed[key] = t.date;
  }
  final out = [
    for (final key in nets.keys)
      (
        payee: names[key]!,
        person: personOf[key],
        net: nets[key]!,
        count: counts[key]!,
        lastUsed: lastUsed[key]!,
      ),
  ]..sort((a, b) => b.net.abs.paise.compareTo(a.net.abs.paise));
  return out;
});

/// One payee's expense/income history, newest first — by payee text, for a
/// payee that isn't a person (see [personPayeeTransactionsProvider]).
final payeeTransactionsProvider = Provider.family<List<TransactionRow>, String>(
  (ref, payee) {
    final txs = ref.watch(viewTransactionsProvider).valueOrNull ?? const [];
    return txs
        .where(
          (t) =>
              t.type.isIncomeOrExpense &&
              t.payee == payee &&
              t.personId == null,
        )
        .toList()
      ..sort((a, b) => b.date.compareTo(a.date));
  },
);

/// Every income/expense that named this person as its payee, newest first.
/// Shown on their page apart from lending/borrowing — none of it counts
/// toward owe/due. A repayment counted as income also carries the person but
/// has no payee (its entry already shows it), so it never appears here.
final personPayeeTransactionsProvider =
    Provider.family<List<TransactionRow>, int>((ref, personId) {
      final txs = ref.watch(viewTransactionsProvider).valueOrNull ?? const [];
      return txs
          .where(
            (t) =>
                t.type.isIncomeOrExpense &&
                t.personId == personId &&
                (t.payee?.isNotEmpty ?? false),
          )
          .toList()
        ..sort((a, b) => b.date.compareTo(a.date));
    });

/// Payee names not linked to any person, most recently used first — the
/// "Payees" half of the payee picker (people get their own half).
final plainPayeeNamesProvider = Provider<List<String>>((ref) {
  final txs = ref.watch(allTransactionsProvider).valueOrNull ?? const [];
  final lastUsed = <String, DateTime>{};
  for (final t in txs) {
    final p = t.payee;
    if (!t.type.isIncomeOrExpense || t.personId != null) continue;
    if (p == null || p.isEmpty) continue;
    final seen = lastUsed[p];
    if (seen == null || t.date.isAfter(seen)) lastUsed[p] = t.date;
  }
  return lastUsed.keys.toList()
    ..sort((a, b) => lastUsed[b]!.compareTo(lastUsed[a]!));
});

// ── Export / Backup ─────────────────────────────────────────────────────────

final backupServiceProvider = Provider<BackupService>(
  (ref) => BackupService(
    ref.watch(dbProvider),
    // The decoy's backups (GitHub #245) touch no file and know no key: they
    // must never overwrite, delete or open a real one.
    decoy: ref.watch(decoyActiveProvider),
    // An encrypted backup this phone has no key for (GitHub #41).
    askPassword: askBackupPassword,
  ),
);

/// The live list of known backups. Reads `AppDatabase.watchBackupRecords`
/// directly (a real stream) rather than `BackupService.listBackups` (a
/// one-shot snapshot), so the screen updates itself after every backup or
/// delete with no explicit `ref.invalidate` needed.
final backupRecordsProvider = StreamProvider<List<BackupRecordRow>>(
  (ref) => ref.watch(dbProvider).watchBackupRecords(),
);

/// Auto-backup schedule + retention, straight off [Settings] — a safe
/// default (off) while settings are still loading.
typedef AutoBackupSettings = ({
  bool enabled,
  AutoBackupFrequency frequency,
  int customDays,
  int customHours,
  int cooldownMinutes,
  BackupRetentionMode retentionMode,
  int retentionDays,
  int retentionCount,
  DateTime? lastAutoBackupAt,
});

final autoBackupSettingsProvider = Provider<AutoBackupSettings>((ref) {
  final s = ref.watch(settingsProvider).valueOrNull;
  return (
    enabled: s?.autoBackupEnabled ?? false,
    frequency: s?.autoBackupFrequency ?? AutoBackupFrequency.daily,
    customDays: s?.autoBackupCustomDays ?? 0,
    customHours: s?.autoBackupCustomHours ?? 0,
    cooldownMinutes: s?.autoBackupCooldownMinutes ?? 10,
    retentionMode: s?.backupRetentionMode ?? BackupRetentionMode.days,
    retentionDays: s?.backupRetentionDays ?? 180,
    retentionCount: s?.backupRetentionCount ?? 0,
    lastAutoBackupAt: s?.lastAutoBackupAt,
  );
});

// ── Reports ─────────────────────────────────────────────────────────────────

final allPersonEntriesProvider = StreamProvider<List<PersonEntryRow>>(
  (ref) => ref.watch(dbProvider).watchAllPersonEntries(),
);

/// These are plain [Provider]s that COMPOSE existing stream providers.
///
/// They must never open a drift query they already watch. Drift caches query
/// streams by query: subscribing to an identical query re-fetches and re-emits
/// to every listener, so `ref.watch(allTransactionsProvider)` plus an inner
/// `db.watchTransactions()` recomputes forever — the Stats screen would hang
/// and never render. Compose, don't re-subscribe.

/// Net worth at the end of each of the last N months, oldest first.
/// Rebuilt from the ledger, so it obeys every rule the ledger obeys.
final netWorthTrendProvider =
    Provider.family<List<({DateTime month, Money value})>, int>((ref, months) {
      final accounts =
          ref.watch(balanceAccountsProvider).valueOrNull ?? const [];
      final txs = ref.watch(allTransactionsProvider).valueOrNull ?? const [];
      final entries =
          ref.watch(allPersonEntriesProvider).valueOrNull ?? const [];

      final opening = accounts.fold(
        const Money.zero(),
        (sum, a) => sum + a.openingBalance,
      );

      final now = DateTime.now();
      final out = <({DateTime month, Money value})>[];

      for (var i = months - 1; i >= 0; i--) {
        // Last millisecond of the month `i` months back. DateTime normalises the
        // month overflow/underflow, so December and January need no special case.
        final end = DateTime(
          now.year,
          now.month - i + 1,
        ).subtract(const Duration(milliseconds: 1));
        var total = opening;

        for (final t in txs) {
          if (t.date.isAfter(end)) continue;
          // A transfer moves money between our own accounts: net zero.
          // Corrections are real balance changes, so they count here even
          // though they're never income or expense.
          if (t.type == TxType.income || t.type == TxType.correctionIn) {
            total += t.amount;
          }
          if (t.type == TxType.expense || t.type == TxType.correctionOut) {
            total -= t.amount;
          }
        }
        for (final e in entries) {
          if (e.accountId == null || e.date.isAfter(end)) continue;
          // theyOwe = money left us; iOwe = money came to us.
          total += e.direction == PersonDirection.theyOwe
              ? -e.amount
              : e.amount;
        }
        out.add((month: DateTime(end.year, end.month), value: total));
      }
      return out;
    });

/// Combined balance of every account of one [AccountType], at the end of each
/// of the last N months, oldest first. Dashboard's Savings tab uses this for
/// goal accounts; its Loan tab uses [debtTrendProvider], built on this for
/// loan and pay-later accounts.
///
/// A transfer between two accounts of the *same* type nets to zero (the money
/// never left the group); a transfer across the boundary counts as in/out,
/// same accounting [netWorthTrendProvider] uses for the whole ledger.
final accountTypeBalanceTrendProvider =
    Provider.family<
      List<({DateTime month, Money value})>,
      ({AccountType type, int months})
    >(
      (ref, args) => ref.watch(
        accountTypeBalanceTrendEndingProvider((
          type: args.type,
          months: args.months,
          end: _thisCalendarMonth(),
        )),
      ),
    );

/// [accountTypeBalanceTrendProvider], ending at the calendar month [end]
/// instead of this one — the dashboard's tabs while a past month is picked.
final accountTypeBalanceTrendEndingProvider =
    Provider.family<
      List<({DateTime month, Money value})>,
      ({AccountType type, int months, DateTime end})
    >((ref, args) {
      final accounts =
          ref.watch(balanceAccountsProvider).valueOrNull ?? const [];
      final txs = ref.watch(allTransactionsProvider).valueOrNull ?? const [];

      final matching = accounts.where((a) => a.type == args.type).toList();
      final ownIds = {for (final a in matching) a.id};
      final opening = matching.fold(
        const Money.zero(),
        (sum, a) => sum + a.openingBalance,
      );

      final last = args.end;
      final out = <({DateTime month, Money value})>[];

      for (var i = args.months - 1; i >= 0; i--) {
        final end = DateTime(
          last.year,
          last.month - i + 1,
        ).subtract(const Duration(milliseconds: 1));
        var total = opening;

        for (final t in txs) {
          if (t.date.isAfter(end)) continue;
          if (t.type == TxType.transfer) {
            final fromIn = ownIds.contains(t.accountId);
            final toIn =
                t.toAccountId != null && ownIds.contains(t.toAccountId);
            if (fromIn == toIn) continue;
            total += fromIn ? -t.amount : t.amount;
          } else if (ownIds.contains(t.accountId)) {
            total += t.type.addsToAccount ? t.amount : -t.amount;
          }
        }
        out.add((month: DateTime(end.year, end.month), value: total));
      }
      return out;
    });

/// Everything owed at the end of each of the last N months, oldest first —
/// the Dashboard hero card's Loan tab. Positive = owed. Three parts, kept
/// apart so the card can break them down:
///
/// * [loans] — outstanding on Loans-module accounts ([AccountType.loan]);
/// * [payLater] — outstanding on pay-later accounts;
/// * [people] — what you owe people: each person's net balance as of that
///   month end, summed over only the ones where you're the one owing (a
///   person who owes *you* never offsets someone you owe).
final debtTrendProvider = Provider.family<List<DebtPoint>, int>(
  (ref, months) => ref.watch(
    debtTrendEndingProvider((months: months, end: _thisCalendarMonth())),
  ),
);

/// One month-end of [debtTrendProvider].
typedef DebtPoint = ({
  DateTime month,
  Money loans,
  Money payLater,
  Money people,
  Money total,
});

/// [debtTrendProvider], ending at the calendar month [end] instead of this
/// one — the dashboard's Loan tab while a past month is picked.
final debtTrendEndingProvider =
    Provider.family<List<DebtPoint>, ({int months, DateTime end})>((ref, args) {
      final loanTrend = ref.watch(
        accountTypeBalanceTrendEndingProvider((
          type: AccountType.loan,
          months: args.months,
          end: args.end,
        )),
      );
      final payLaterTrend = ref.watch(
        accountTypeBalanceTrendEndingProvider((
          type: AccountType.payLater,
          months: args.months,
          end: args.end,
        )),
      );
      final entries =
          ref.watch(allPersonEntriesProvider).valueOrNull ?? const [];

      Money owed(Money balance) =>
          balance.isNegative ? -balance : const Money.zero();

      return [
        for (var i = 0; i < loanTrend.length; i++)
          () {
            final month = loanTrend[i].month;
            final end = DateTime(
              month.year,
              month.month + 1,
            ).subtract(const Duration(milliseconds: 1));
            final byPerson = <int, Money>{};
            for (final e in entries) {
              if (e.date.isAfter(end)) continue;
              final signed = e.direction == PersonDirection.theyOwe
                  ? e.amount
                  : -e.amount;
              byPerson[e.personId] =
                  (byPerson[e.personId] ?? const Money.zero()) + signed;
            }
            final people = byPerson.values.fold(
              const Money.zero(),
              (sum, b) => sum + owed(b),
            );
            final loans = owed(loanTrend[i].value);
            final payLater = owed(payLaterTrend[i].value);
            return (
              month: month,
              loans: loans,
              payLater: payLater,
              people: people,
              total: loans + payLater + people,
            );
          }(),
      ];
    });

/// Income and expense per month for the last N months, oldest first.
final monthlyTotalsProvider =
    Provider.family<List<({DateTime month, Money income, Money expense})>, int>(
      (ref, months) => ref.watch(
        monthlyTotalsEndingProvider((
          months: months,
          end: _thisCalendarMonth(),
        )),
      ),
    );

/// [monthlyTotalsProvider], ending at the calendar month [end] instead of
/// this one — the dashboard's Income/Expense tabs while a past month is
/// picked.
final monthlyTotalsEndingProvider =
    Provider.family<
      List<({DateTime month, Money income, Money expense})>,
      ({int months, DateTime end})
    >((ref, args) {
      final months = args.months;
      final txs = ref.watch(allTransactionsProvider).valueOrNull ?? const [];
      final last = args.end;

      return List.generate(months, (i) {
        final m = DateTime(last.year, last.month - (months - 1 - i));
        var income = const Money.zero();
        var expense = const Money.zero();
        for (final t in txs) {
          if (t.date.year != m.year || t.date.month != m.month) continue;
          if (t.type == TxType.income) income += t.amount;
          if (t.type == TxType.expense) expense += t.amount;
        }
        return (month: m, income: income, expense: expense);
      });
    });

DateTime _thisCalendarMonth() {
  final now = DateTime.now();
  return DateTime(now.year, now.month);
}

// ── Dashboard: any month, as it stood ───────────────────────────────────────
//
// Picking a past month in the Dashboard's month pill used to move only the
// income/expense, budget and spend figures; Total money, the account
// balances and who-owes-whom kept showing today. These report that month as
// it stood at its close instead. Same "compose, don't re-subscribe" rule as
// the trend providers above.

/// Whether [selectedMonthProvider] points at a budget period that has
/// already closed. The dashboard then shows that period's closing figures
/// and hides what only makes sense today (Upcoming, Ready to Assign).
final viewingPastPeriodProvider = Provider<bool>((ref) {
  final startDay = ref.watch(budgetStartDayProvider);
  final current = budgetPeriodAnchorFor(DateTime.now(), startDay);
  return ref.watch(selectedMonthProvider).isBefore(current);
});

/// What each money-holding account held at [cutoff] (inclusive), by id —
/// walked *back* from [AccountRow.currentBalance] by undoing every
/// transaction dated after it, with the same per-type rules
/// [AppDatabase.recalculateBalances] replays forward. Walking back rather
/// than forward from [AccountRow.openingBalance] means the latest period
/// always closes on exactly the balance every other screen shows.
///
/// [accounts] must include instruments and archived accounts, so a row on a
/// debit card still lands on the bank it draws from. A null [cutoff] undoes
/// nothing — today's balances.
Map<int, Money> accountBalancesAt({
  required Iterable<AccountRow> accounts,
  required Iterable<TransactionRow> txs,
  DateTime? cutoff,
}) {
  final targetOf = {for (final a in accounts) a.id: a.linkedAccountId ?? a.id};
  final out = <int, Money>{
    for (final a in accounts)
      if (a.linkedAccountId == null) a.id: a.currentBalance,
  };
  if (cutoff == null) return out;

  void undo(int accountId, Money delta) {
    final t = targetOf[accountId] ?? accountId;
    out[t] = (out[t] ?? const Money.zero()) - delta;
  }

  for (final t in txs) {
    if (!t.date.isAfter(cutoff)) continue;
    switch (t.type) {
      case TxType.income:
      case TxType.personIn:
      case TxType.correctionIn:
        undo(t.accountId, t.amount);
      case TxType.expense:
      case TxType.personOut:
      case TxType.correctionOut:
        undo(t.accountId, -t.amount);
      case TxType.transfer:
        undo(t.accountId, -t.amount);
        undo(t.toAccountId!, t.toAmount ?? t.amount);
    }
  }
  return out;
}

/// Every account — archived and instruments included — for
/// [accountBalancesAt]. Null until both streams have landed.
final ledgerAccountsProvider = Provider<List<AccountRow>?>((ref) {
  final active = ref.watch(accountsProvider).valueOrNull;
  final archived = ref.watch(archivedAccountsProvider).valueOrNull;
  if (active == null || archived == null) return null;
  return [...active, ...archived];
});

/// Each balance-holding account's balance at the close of the selected
/// period, while a past one is picked — the dashboard's Accounts strip.
/// Null while today's period is picked (use [AccountRow.currentBalance]) or
/// until the ledger has loaded.
final periodEndAccountBalancesProvider = Provider<Map<int, Money>?>((ref) {
  if (!ref.watch(viewingPastPeriodProvider)) return null;
  final accounts = ref.watch(ledgerAccountsProvider);
  final txs = ref.watch(allTransactionsProvider).valueOrNull;
  if (accounts == null || txs == null) return null;
  final period = budgetPeriodFor(
    ref.watch(selectedMonthProvider),
    ref.watch(budgetStartDayProvider),
  );
  return accountBalancesAt(accounts: accounts, txs: txs, cutoff: period.end);
});

/// The dashboard hero's Total money for the selected period: [opening], as
/// it stood the instant before the period began, and [trend] — its close at
/// the end of each of the last [months] periods, oldest first, the selected
/// one last. Today's period closes on today's balances.
///
/// Counts exactly what [AppDatabase.watchNetWorth] counts — every
/// balance-holding account, foreign ones at today's rate — so [opening] to
/// [trend]'s last point is the ledger's movement alone, never an
/// exchange-rate swing. [available] is the period's close counting only the
/// accounts switched on for Available balance (GitHub #198). Null until
/// every source has loaded.
final periodNetWorthProvider =
    Provider.family<
      ({Money opening, List<Money> trend, Money available})?,
      int
    >((ref, months) {
      final holding = ref.watch(balanceAccountsProvider).valueOrNull;
      final accounts = ref.watch(ledgerAccountsProvider);
      final txs = ref.watch(allTransactionsProvider).valueOrNull;
      final rates = ref.watch(currencyRatesProvider).valueOrNull;
      if (holding == null || accounts == null || txs == null || rates == null) {
        return null;
      }
      final month = ref.watch(selectedMonthProvider);
      final startDay = ref.watch(budgetStartDayProvider);
      final past = ref.watch(viewingPastPeriodProvider);
      final rateOf = {
        for (final r in rates) r.currencyCode: r.rateToBaseMicros,
      };

      Money totalAt(DateTime? cutoff, {bool availableOnly = false}) {
        final balances = accountBalancesAt(
          accounts: accounts,
          txs: txs,
          cutoff: cutoff,
        );
        var total = const Money.zero();
        for (final a in holding) {
          if (availableOnly && !a.includeInNetWorth) continue;
          final balance = balances[a.id] ?? const Money.zero();
          final rate = a.currencyCode == null ? null : rateOf[a.currencyCode];
          total += rate == null ? balance : convertUsingRate(balance, rate);
        }
        return total;
      }

      final start = budgetPeriodFor(month, startDay).start;
      return (
        available: totalAt(
          past ? budgetPeriodFor(month, startDay).end : null,
          availableOnly: true,
        ),
        opening: totalAt(start.subtract(const Duration(milliseconds: 1))),
        trend: [
          for (var i = months - 1; i >= 0; i--)
            i == 0 && !past
                ? totalAt(null)
                : totalAt(
                    budgetPeriodFor(
                      DateTime(month.year, month.month - i),
                      startDay,
                    ).end,
                  ),
        ],
      );
    });

/// Each person's balance (`+` they owe you) at the close of the selected
/// period, while a past one is picked — the dashboard's People section.
/// Null while today's period is picked (use [personBalancesProvider]) or
/// until the entries have loaded.
final periodEndPersonBalancesProvider = Provider<Map<int, Money>?>((ref) {
  if (!ref.watch(viewingPastPeriodProvider)) return null;
  final entries = ref.watch(allPersonEntriesProvider).valueOrNull;
  if (entries == null) return null;
  final end = budgetPeriodFor(
    ref.watch(selectedMonthProvider),
    ref.watch(budgetStartDayProvider),
  ).end;
  final out = <int, Money>{};
  for (final e in entries) {
    if (e.date.isAfter(end)) continue;
    final signed = e.direction == PersonDirection.theyOwe
        ? e.amount
        : -e.amount;
    out[e.personId] = (out[e.personId] ?? const Money.zero()) + signed;
  }
  return out;
});

// ── Stats filter (GitHub #257) ──────────────────────────────────────────────
//
// Stats' money in and out — This month, Cash flow, Spending, Money in — for
// some accounts or tags only. Each provider below hands back its everyday
// twin untouched while nothing is picked, so an unfiltered Stats can't drift
// from the Dashboard; picked, it works the same figure out from the matching
// transactions by the same rules.

/// What Stats is narrowed to. Empty sets mean all.
class StatsFilter {
  const StatsFilter({this.accountIds = const {}, this.tagIds = const {}});

  final Set<int> accountIds;
  final Set<int> tagIds;

  bool get isEmpty => accountIds.isEmpty && tagIds.isEmpty;
  int get count => accountIds.length + tagIds.length;

  StatsFilter copyWith({Set<int>? accountIds, Set<int>? tagIds}) =>
      StatsFilter(
        accountIds: accountIds ?? this.accountIds,
        tagIds: tagIds ?? this.tagIds,
      );

  /// Whether [t] is in: from (or, a transfer, into) one of [accountIds] —
  /// a debit card or UPI handle counting as the bank it draws from — and
  /// carrying one of [tagIds]. Each set left empty lets everything through.
  bool matches(
    TransactionRow t,
    Map<int, AccountRow> accounts,
    Map<int, List<TagRow>> tagsByTx,
  ) {
    if (accountIds.isNotEmpty) {
      bool picked(int? id) {
        if (id == null) return false;
        if (accountIds.contains(id)) return true;
        final linked = accounts[id]?.linkedAccountId;
        return linked != null && accountIds.contains(linked);
      }

      if (!picked(t.accountId) && !picked(t.toAccountId)) return false;
    }
    if (tagIds.isNotEmpty) {
      final tags = tagsByTx[t.id] ?? const <TagRow>[];
      if (!tags.any((tag) => tagIds.contains(tag.id))) return false;
    }
    return true;
  }
}

final statsFilterProvider = StateProvider<StatsFilter>(
  (ref) => const StatsFilter(),
);

/// The ledger as Stats is filtered to see it.
final statsTransactionsProvider = Provider<AsyncValue<List<TransactionRow>>>((
  ref,
) {
  final all = ref.watch(allTransactionsProvider);
  final filter = ref.watch(statsFilterProvider);
  if (filter.isEmpty) return all;
  final accounts = ref.watch(allAccountMapProvider);
  final tagsByTx = ref.watch(transactionTagsByTxProvider);
  return all.whenData(
    (txs) => [
      for (final t in txs)
        if (filter.matches(t, accounts, tagsByTx)) t,
    ],
  );
});

/// [monthTotalsProvider], filtered.
final statsMonthTotalsProvider =
    Provider<AsyncValue<({Money income, Money expense})>>((ref) {
      if (ref.watch(statsFilterProvider).isEmpty) {
        return ref.watch(monthTotalsProvider);
      }
      final period = budgetPeriodFor(
        ref.watch(selectedMonthProvider),
        ref.watch(budgetStartDayProvider),
      );
      return ref.watch(statsTransactionsProvider).whenData((txs) {
        var income = const Money.zero();
        var expense = const Money.zero();
        for (final t in txs) {
          if (t.date.isBefore(period.start) || t.date.isAfter(period.end)) {
            continue;
          }
          if (t.type == TxType.income) income += t.amount;
          if (t.type == TxType.expense) expense += t.amount;
        }
        return (income: income, expense: expense);
      });
    });

/// [monthlyTotalsProvider], filtered.
final statsMonthlyTotalsProvider =
    Provider.family<List<({DateTime month, Money income, Money expense})>, int>(
      (ref, months) {
        if (ref.watch(statsFilterProvider).isEmpty) {
          return ref.watch(monthlyTotalsProvider(months));
        }
        final txs =
            ref.watch(statsTransactionsProvider).valueOrNull ?? const [];
        final last = _thisCalendarMonth();
        return List.generate(months, (i) {
          final m = DateTime(last.year, last.month - (months - 1 - i));
          var income = const Money.zero();
          var expense = const Money.zero();
          for (final t in txs) {
            if (t.date.year != m.year || t.date.month != m.month) continue;
            if (t.type == TxType.income) income += t.amount;
            if (t.type == TxType.expense) expense += t.amount;
          }
          return (month: m, income: income, expense: expense);
        });
      },
    );

/// Spend per category between [start] and [end] from [txs] — the rules of
/// [AppDatabase.watchSpendByCategory] (modes left out, splits by line,
/// refunds giving back in their purchase's period) over a list already in
/// memory.
Map<int, Money> spendByCategoryIn(
  Iterable<TransactionRow> txs, {
  required DateTime start,
  required DateTime end,
  required Map<int, CategoryKind> kinds,
  required Map<int, DateTime> refundHome,
  required Map<int, List<TransactionSplitRow>> splitsByTx,
}) {
  final out = <int, Money>{};
  void add(int id, Money amount) =>
      out[id] = (out[id] ?? const Money.zero()) + amount;
  bool inWindow(DateTime d) => !d.isBefore(start) && !d.isAfter(end);
  for (final t in txs) {
    if (t.modeId != null) continue;
    if (AppDatabase.isRefund(t, kinds)) {
      final home = refundHome[t.id] ?? t.date;
      if (inWindow(home)) add(t.categoryId!, -t.amount);
      continue;
    }
    if (!inWindow(t.date)) continue;
    if (t.type == TxType.expense) {
      if (t.categoryId != null) {
        add(t.categoryId!, t.amount);
      } else {
        for (final s in splitsByTx[t.id] ?? const <TransactionSplitRow>[]) {
          add(s.categoryId, s.amount);
        }
      }
    } else if (t.type == TxType.transfer && t.categoryId != null) {
      add(t.categoryId!, t.amount);
    }
  }
  return out;
}

/// [spendByCategoryProvider], filtered.
final statsSpendByCategoryProvider = Provider<AsyncValue<Map<int, Money>>>((
  ref,
) {
  if (ref.watch(statsFilterProvider).isEmpty) {
    return ref.watch(spendByCategoryProvider);
  }
  final period = budgetPeriodFor(
    ref.watch(selectedMonthProvider),
    ref.watch(budgetStartDayProvider),
  );
  final kinds = ref.watch(_categoryKindsProvider);
  final refundHome = ref.watch(refundHomeDatesProvider);
  final splitsByTx = ref.watch(transactionSplitsByTxProvider);
  return ref
      .watch(statsTransactionsProvider)
      .whenData(
        (txs) => spendByCategoryIn(
          txs,
          start: period.start,
          end: period.end,
          kinds: kinds,
          refundHome: refundHome,
          splitsByTx: splitsByTx,
        ),
      );
});

/// [yearSpendByCategoryProvider], filtered.
final statsYearSpendByCategoryProvider = Provider.family<Map<int, Money>, int>((
  ref,
  year,
) {
  if (ref.watch(statsFilterProvider).isEmpty) {
    return ref.watch(yearSpendByCategoryProvider(year));
  }
  return spendByCategoryIn(
    ref.watch(statsTransactionsProvider).valueOrNull ?? const [],
    start: DateTime(year),
    end: DateTime(year + 1).subtract(const Duration(milliseconds: 1)),
    kinds: ref.watch(_categoryKindsProvider),
    refundHome: ref.watch(refundHomeDatesProvider),
    splitsByTx: ref.watch(transactionSplitsByTxProvider),
  );
});
