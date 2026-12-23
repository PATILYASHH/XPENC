import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_slidable/flutter_slidable.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../core/app_icons.dart';
import '../../core/iso_week.dart';
import '../../core/currency.dart';
import '../../core/layout/desktop.dart';
import '../../core/money.dart';
import '../../core/security/nct.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/bar_page_transition.dart';
import '../../core/theme/glass.dart';
import '../../core/widgets/action_sheet.dart';
import '../../core/widgets/app_surfaces.dart';
import '../../core/widgets/custom_icon_badge.dart';
import '../../core/widgets/group_tag.dart';
import '../../core/widgets/module_shortcuts.dart';
import '../../core/widgets/money_text.dart';
import '../../core/widgets/motion.dart';
import '../../data/currency_conversion.dart';
import '../../data/database.dart';
import '../../data/mode_providers.dart';
import '../../data/providers.dart';
import '../../data/tables.dart';
import '../modes/mode_detail_screen.dart' show modeSpentLabel;
import '../modes/mode_widgets.dart';
import '../dashboard/month_picker_sheet.dart';
import 'duplicate_transaction.dart';
import 'swipe_actions_screen.dart';
import 'tx_swipe_action.dart';
import '../../core/widgets/first_use_hint.dart';
import 'recently_deleted_screen.dart';
import 'transaction_filters.dart';
import '../../core/widgets/nav_bar_inset.dart';
import '../persons/person_avatar.dart';
import '../share/share_flows.dart';
import '../../core/l10n/l10n.dart';

/// All transactions, grouped day-wise (newest first) with a per-day net total.
/// Searchable by note / category / account and filterable by [TxType].
///
/// [embedded] is true when this screen is a bottom-nav tab (GitHub #70) —
/// `AppShell`'s shared top bar owns the title/search/filter actions then.
/// Default `false` keeps `/more/transactions` reachable even if a user swaps
/// Transactions out of both bottom-nav slots (same dual-route pattern as
/// Accounts, Budgets, Stats, Payees, Calendar, Persons).
class TransactionsScreen extends ConsumerStatefulWidget {
  const TransactionsScreen({this.embedded = false, super.key});

  final bool embedded;

  @override
  ConsumerState<TransactionsScreen> createState() => _TransactionsScreenState();
}

class _TransactionsScreenState extends ConsumerState<TransactionsScreen> {
  // The search field itself still lives here (this is where it's drawn), but
  // whether it's *open* — and every filter value — lives in providers now:
  // the buttons that drive them moved to the shared top bar (see
  // `AppShell`'s `_TransactionsBarActions`), which is no longer a descendant
  // of this screen.
  final TextEditingController _searchController = TextEditingController();
  final ScrollController _scrollController = ScrollController();

  @override
  void dispose() {
    _searchController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  /// Deleting is still not done on a swipe alone, though it can be put back
  /// from Recently deleted (GitHub #257).
  Future<void> _confirmDelete(TransactionRow tx, String title) async {
    final ok = await showAppDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        icon: const AppIcon(Icons.delete_outline_rounded),
        title: const Tr('Delete this transaction?'),
        content: Text(
          tr(
            '{0} · {1}\n\n'
            'The account balance will be corrected. It stays in Recently '
            'deleted for 30 days.',
            [title, MoneyFormat.symbol(tx.amount)],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Tr('Cancel'),
          ),
          FilledButton.icon(
            style: FilledButton.styleFrom(
              // The theme stretches filled buttons full-width; a dialog's action
              // row gives unbounded width, which would throw.
              minimumSize: const Size(0, 44),
              backgroundColor: AppColors.expense,
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.pop(context, true),
            icon: const AppIcon(Icons.delete_outline_rounded, size: 18),
            label: const Tr('Delete'),
          ),
        ],
      ),
    );
    if (ok ?? false) await _deleteTransaction(tx.id);
  }

  /// GitHub #125: prompts for a name, then snapshots [tx] into a new
  /// [TransactionTemplateRow]. [createTemplateFromTransaction] itself refuses
  /// a person movement or a split expense — surfaced here as a plain
  /// SnackBar rather than a dialog, since there's no screen navigation to
  /// bail out of the way `_loadForDuplicate`/`_loadForTemplate` do.
  Future<void> _createTemplateFrom(TransactionRow tx, String title) async {
    final controller = TextEditingController(text: title);
    final name = await showAppDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Tr('Save as template'),
        content: TextField(
          controller: controller,
          autofocus: true,
          maxLength: 60,
          textCapitalization: TextCapitalization.words,
          decoration: InputDecoration(
            labelText: tr('Template name'),
            counterText: '',
          ),
          onSubmitted: (v) => Navigator.of(dialogContext).pop(v.trim()),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Tr('Cancel'),
          ),
          FilledButton(
            onPressed: () =>
                Navigator.of(dialogContext).pop(controller.text.trim()),
            child: const Tr('Save'),
          ),
        ],
      ),
      // Deliberately not disposing `controller` here — see
      // persons_screen.dart's `_createGroup` for why disposing right after
      // showDialog resolves can crash a still-animating TextField.
    );
    if (name == null || name.isEmpty || !mounted) return;

    final messenger = ScaffoldMessenger.of(context);
    try {
      // Made inside a mode (a trip), the template is the mode's own.
      await ref
          .read(dbProvider)
          .createTemplateFromTransaction(
            transactionId: tx.id,
            name: name,
            modeId: ref.read(focusedModeProvider)?.id,
          );
      messenger.showSnackBar(
        SnackBar(content: Text(tr('Saved "{0}" as a template', [name]))),
      );
    } on ArgumentError catch (e) {
      messenger.showSnackBar(
        SnackBar(
          content: Text(e.message?.toString() ?? tr("Couldn't save template")),
        ),
      );
    }
  }

  /// Only reachable when [TransactionsScreen.embedded] is false — the shell's
  /// shared top bar (`AppShell._TransactionsBarActions`) opens the same sheet
  /// when this screen is a bottom-nav tab instead.
  Future<void> _openFilters(TransactionFilters current) async {
    final result = await showAppSheet<TransactionFilters>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => TransactionFiltersSheet(initial: current),
    );
    if (result == null) return;
    ref.read(txAdvancedFiltersProvider.notifier).state = result;
  }

  Future<void> _deleteTransaction(int id) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      final db = ref.read(dbProvider);
      showDeletedSnackBar(messenger, db, await db.deleteTransaction(id));
    } on ArgumentError catch (e) {
      // e.g. a person movement, which must be deleted from the person's page.
      messenger.showSnackBar(
        SnackBar(
          content: Text(e.message?.toString() ?? tr('Could not delete')),
        ),
      );
    } catch (_) {
      messenger.showSnackBar(
        const SnackBar(content: Tr('Could not delete transaction')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final txAsync = ref.watch(allTransactionsProvider);
    final categoryMap = ref.watch(categoryMapProvider);
    final accountMap = ref.watch(allAccountMapProvider);
    final personMap = ref.watch(personMapProvider);
    final tagsByTx = ref.watch(transactionTagsByTxProvider);
    final splitsByTx = ref.watch(transactionSplitsByTxProvider);
    final groupIdByTx =
        ref.watch(transactionGroupIdsProvider).valueOrNull ?? const {};
    final groupMap = ref.watch(allGroupsMapProvider);

    final searchActive = ref.watch(txSearchActiveProvider);
    final query = ref.watch(txSearchQueryProvider);
    // Under Glass the search field is in the top bar, in the title's place.
    final glass = AppSurface.of(context).isGlass;
    final quickFilter = ref.watch(txQuickFilterProvider);
    final linkedOnly = ref.watch(txLinkedOnlyProvider);
    final clusters = ref.watch(txLinkClusterProvider);
    final advanced = ref.watch(txAdvancedFiltersProvider);
    final searchOrFilterActive =
        query.trim().isNotEmpty ||
        quickFilter != null ||
        linkedOnly ||
        advanced.count > 0 ||
        advanced.dateRange != null;
    // A search, or the Linked view, looks past the month: what you're after
    // is rarely in the month you happen to be on, and a link often joins a
    // charge in one month to its refund in the next. A week or a range
    // picked on purpose still holds.
    final String? lifted = advanced.shownMonth == null
        ? null
        : query.trim().isNotEmpty
        ? tr('Searching every month')
        : linkedOnly
        ? tr('Linked entries from every month')
        : null;
    final period = lifted != null ? null : advanced.range;
    // While a mode (a trip) is the focus, this is that mode's list. Outside
    // it, each mode's transactions fold into one card — unless searching or
    // filtering, which looks at every row.
    final focused = ref.watch(focusedModeProvider);
    final foldModes = focused == null && !searchOrFilterActive;
    // The top bar's close-search button clears the provider directly; this
    // screen owns the actual TextField, so it's on the hook for clearing the
    // stale text left sitting in its controller.
    ref.listen<bool>(txSearchActiveProvider, (_, next) {
      if (!next) {
        _searchController.clear();
        return;
      }
      // Glass, in the shell: the large title gives way to the search field
      // in the bar, so carry the list up into the room it leaves.
      final title = largeTitleExtentOf(context);
      if (glass &&
          title > 0 &&
          widget.embedded &&
          _scrollController.hasClients &&
          _scrollController.offset < title) {
        _scrollController.animateTo(
          title,
          duration: const Duration(milliseconds: 380),
          curve: Curves.easeOutCubic,
        );
      }
    });
    // Re-tapping the already-active Transactions tab (AppShell._goBranch)
    // bumps this instead of navigating anywhere — see GitHub #66.
    ref.listen<int>(txScrollToTopProvider, (_, _) {
      if (!_scrollController.hasClients) return;
      _scrollController.animateTo(
        0,
        duration: const Duration(milliseconds: 350),
        curve: Curves.easeOutCubic,
      );
    });

    // Filtering runs once per build and feeds both the summary and the list.
    final matched = txAsync.hasValue
        ? _filtered(
            txAsync.value!,
            categoryMap,
            accountMap,
            tagsByTx,
            query: query,
            filter: quickFilter,
            advanced: advanced,
            period: period,
            linkedOnly: linkedOnly,
            clusters: clusters,
          ).where((t) => focused == null || t.modeId == focused.id).toList()
        : const <TransactionRow>[];

    final Widget body = txAsync.when(
      loading: () => const SliverFillRemaining(
        hasScrollBody: false,
        child: Center(child: CircularProgressIndicator()),
      ),
      error: (_, _) => SliverFillRemaining(
        hasScrollBody: false,
        child: _EmptyState(
          icon: Icons.error_outline_rounded,
          title: tr('Could not load transactions'),
          message: tr('Something went wrong reading your ledger.'),
        ),
      ),
      data: (_) {
        if (matched.isEmpty) {
          return SliverFillRemaining(
            hasScrollBody: false,
            child: linkedOnly
                ? _EmptyState(
                    icon: Icons.link_off_rounded,
                    title: tr('No linked transactions'),
                    message: tr(
                      "Open a transaction and tap the link icon to connect "
                      'it to another — they\'ll show up here.',
                    ),
                  )
                : searchOrFilterActive
                ? _EmptyState(
                    icon: Icons.search_off_rounded,
                    title: tr('Nothing matches'),
                    message: tr('Try a different search or filter.'),
                  )
                // Nothing this month, though there is elsewhere. (A brand new
                // ledger gets the first-run message below instead.)
                : advanced.shownMonth != null && txAsync.value!.isNotEmpty
                ? _EmptyState(
                    icon: Icons.event_busy_outlined,
                    title: tr('Nothing in {0}', [
                      DateFormat('MMMM yyyy').format(advanced.shownMonth!),
                    ]),
                    message: advanced.shownMonth == monthOf(DateTime.now())
                        ? tr(
                            "Tap ➕ to record this month's first one — or "
                            'use ‹ › above to look at another month.',
                          )
                        : tr(
                            'Use ‹ › above, or tap the month to pick '
                            'another one.',
                          ),
                  )
                : _EmptyState(
                    icon: Icons.receipt_long_outlined,
                    title: tr('No transactions yet'),
                    message: tr('Tap ➕ to record your first one.'),
                  ),
          );
        }

        final entries = linkedOnly
            ? _groupLinked(matched, clusters)
            : _group(matched, foldModes: foldModes);
        return SliverList.builder(
          itemCount: entries.length,
          itemBuilder: (context, i) {
            final entry = entries[i];
            return switch (entry) {
              _MonthHeaderEntry(
                :final month,
                :final count,
                :final income,
                :final expense,
              ) =>
                _MonthHeader(
                  month: month,
                  count: count,
                  income: income,
                  expense: expense,
                ),
              _HeaderEntry(:final day, :final net, :final count) => _DayHeader(
                day: day,
                net: net,
                count: count,
              ),
              _ModeEntry(:final modeId) => Reveal(
                index: i < 8 ? i : 0,
                child: _ModeCard(modeId: modeId),
              ),
              _TxEntry(:final tx) => Reveal(
                // Only the first screenful is worth staggering; past that the
                // rows are built during a scroll and should just appear.
                index: i < 8 ? i : 0,
                child: _TxCard(
                  tx: tx,
                  category: tx.categoryId == null
                      ? null
                      : categoryMap[tx.categoryId],
                  account: accountMap[tx.accountId],
                  toAccount: tx.toAccountId == null
                      ? null
                      : accountMap[tx.toAccountId],
                  person: tx.personId == null ? null : personMap[tx.personId],
                  tags: tagsByTx[tx.id] ?? const [],
                  hasReceipt: tx.imagePath != null,
                  group: groupMap[groupIdByTx[tx.id]],
                  splitCategories: [
                    for (final s in splitsByTx[tx.id] ?? const [])
                      if (categoryMap[s.categoryId] != null)
                        categoryMap[s.categoryId]!,
                  ],
                  onDelete: _confirmDelete,
                  onCreateTemplate: _createTemplateFrom,
                  showModeChip: focused == null,
                ),
              ),
              _ClusterHeaderEntry(:final count, :final start, :final end) =>
                _ClusterHeader(count: count, start: start, end: end),
              _ClusterTxEntry(:final tx, :final isFirst, :final isLast) =>
                Reveal(
                  index: i < 8 ? i : 0,
                  child: _LinkedTxRow(
                    tx: tx,
                    isFirst: isFirst,
                    isLast: isLast,
                    category: tx.categoryId == null
                        ? null
                        : categoryMap[tx.categoryId],
                    account: accountMap[tx.accountId],
                    toAccount: tx.toAccountId == null
                        ? null
                        : accountMap[tx.toAccountId],
                    person: tx.personId == null ? null : personMap[tx.personId],
                    tags: tagsByTx[tx.id] ?? const [],
                    hasReceipt: tx.imagePath != null,
                    group: groupMap[groupIdByTx[tx.id]],
                    splitCategories: [
                      for (final s in splitsByTx[tx.id] ?? const [])
                        if (categoryMap[s.categoryId] != null)
                          categoryMap[s.categoryId]!,
                    ],
                    onDelete: _confirmDelete,
                    onCreateTemplate: _createTemplateFrom,
                  ),
                ),
            };
          },
        );
      },
    );

    return Scaffold(
      body: CustomScrollView(
        controller: _scrollController,
        slivers: [
          if (widget.embedded) const TopBarInsetSliver(),
          if (!widget.embedded)
            SliverAppBar(
              pinned: true,
              flexibleSpace: const GlassScrollEdge(),
              title: glass && searchActive
                  ? GlassSearchField(
                      controller: _searchController,
                      hint: tr('Search transactions'),
                      onChanged: (value) =>
                          ref.read(txSearchQueryProvider.notifier).state =
                              value,
                    )
                  : const Tr('Transactions'),
              actions: [
                GlassActionGroup(
                  children: [
                    IconButton(
                      tooltip: tr('Filters'),
                      icon: Badge(
                        isLabelVisible: advanced.count > 0,
                        label: Text('${advanced.count}'),
                        child: const AppIcon(Icons.tune_rounded),
                      ),
                      onPressed: () => _openFilters(advanced),
                    ),
                    IconButton(
                      tooltip: searchActive ? tr('Close search') : tr('Search'),
                      icon: AppIcon(
                        searchActive
                            ? Icons.close_rounded
                            : Icons.search_rounded,
                      ),
                      onPressed: () {
                        final active = !searchActive;
                        ref.read(txSearchActiveProvider.notifier).state =
                            active;
                        if (!active) {
                          ref.read(txSearchQueryProvider.notifier).state = '';
                        }
                      },
                    ),
                  ],
                ),
              ],
            ),
          SliverPersistentHeader(
            pinned: true,
            delegate: _StickyHeaderDelegate(
              searchActive: searchActive && !glass,
              controller: _searchController,
              quickFilter: linkedOnly
                  ? _QuickFilter.linked
                  : switch (quickFilter) {
                      null => _QuickFilter.all,
                      TxType.income => _QuickFilter.income,
                      TxType.expense => _QuickFilter.expense,
                      TxType.transfer => _QuickFilter.transfer,
                      _ => _QuickFilter.all,
                    },
              background: theme.colorScheme.surface,
              onQueryChanged: (value) =>
                  ref.read(txSearchQueryProvider.notifier).state = value,
              onQuickFilterChanged: (value) {
                ref.read(txLinkedOnlyProvider.notifier).state =
                    value == _QuickFilter.linked;
                ref
                    .read(txQuickFilterProvider.notifier)
                    .state = switch (value) {
                  _QuickFilter.all || _QuickFilter.linked => null,
                  _QuickFilter.income => TxType.income,
                  _QuickFilter.expense => TxType.expense,
                  _QuickFilter.transfer => TxType.transfer,
                };
              },
            ),
          ),
          if (txAsync.hasValue)
            SliverToBoxAdapter(
              child: _PeriodCard(
                txns: matched,
                all: txAsync.value!,
                lifted: lifted,
              ),
            ),
          const SliverToBoxAdapter(child: ModuleShortcuts(_shortcuts)),
          SliverToBoxAdapter(
            child: FirstUseHint(
              id: 'transactions',
              icon: Icons.receipt_long_outlined,
              title: tr('Everything you’ve entered'),
              body: tr(
                'Tap an entry to see or change it, or swipe it for quick '
                'actions. Deleted one by mistake? It stays in More → '
                'Recently deleted for 30 days.',
              ),
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
            ),
          ),
          body,
          const SliverToBoxAdapter(child: SizedBox(height: 24)),
          const NavBarInsetSliver(),
        ],
      ),
    );
  }

  // ── Data shaping ────────────────────────────────────────────────────────────

  /// Applies the search box, the type chip, and every advanced filter.
  /// Newest first.
  List<TransactionRow> _filtered(
    List<TransactionRow> txns,
    Map<int, CategoryRow> categoryMap,
    Map<int, AccountRow> accountMap,
    Map<int, List<TagRow>> tagsByTx, {
    required String query,
    required TxType? filter,
    required TransactionFilters advanced,
    required DateTimeRange? period,
    required bool linkedOnly,
    required Map<int, int> clusters,
  }) {
    final q = query.trim().toLowerCase();
    final dateRange = period;
    // Inclusive of the whole end day, not just its midnight instant.
    final rangeEnd = dateRange == null
        ? null
        : DateTime(
            dateRange.end.year,
            dateRange.end.month,
            dateRange.end.day,
            23,
            59,
            59,
            999,
          );

    return txns.where((tx) {
      if (linkedOnly && !clusters.containsKey(tx.id)) return false;
      if (filter != null && tx.type != filter) return false;
      if (dateRange != null &&
          (tx.date.isBefore(dateRange.start) || tx.date.isAfter(rangeEnd!))) {
        return false;
      }
      if (advanced.accountIds.isNotEmpty &&
          !advanced.accountIds.contains(tx.accountId) &&
          !(tx.toAccountId != null &&
              advanced.accountIds.contains(tx.toAccountId))) {
        return false;
      }
      if (advanced.categoryIds.isNotEmpty &&
          !(tx.categoryId != null &&
              advanced.categoryIds.contains(tx.categoryId))) {
        return false;
      }
      if (advanced.tagIds.isNotEmpty) {
        final tagIds = (tagsByTx[tx.id] ?? const []).map((t) => t.id).toSet();
        if (tagIds.intersection(advanced.tagIds).isEmpty) return false;
      }
      if (q.isEmpty) return true;
      final cat = tx.categoryId == null ? null : categoryMap[tx.categoryId];
      final account = accountMap[tx.accountId];
      final toAccount = tx.toAccountId == null
          ? null
          : accountMap[tx.toAccountId];
      final tagNames = (tagsByTx[tx.id] ?? const []).map((t) => t.name);
      final haystack = [
        tx.note ?? '',
        tx.payee ?? '',
        cat?.name ?? '',
        account?.name ?? '',
        toAccount?.name ?? '',
        ...tagNames,
      ].join(' ').toLowerCase();
      return haystack.contains(q);
    }).toList()..sort((a, b) => b.date.compareTo(a.date));
  }

  /// Groups by calendar day and flattens into headers + rows. With
  /// [foldModes], a mode's transactions become one card on the day of its
  /// latest one (the day's figures leave them to the card).
  List<_Entry> _group(List<TransactionRow> filtered, {bool foldModes = false}) {
    final groups = <DateTime, List<TransactionRow>>{};
    final modeCards = <DateTime, List<int>>{};
    final placed = <int>{};
    for (final tx in filtered) {
      final day = DateTime(tx.date.year, tx.date.month, tx.date.day);
      final mode = tx.modeId;
      if (foldModes && mode != null) {
        // Newest first, so the first one seen is the mode's latest.
        if (placed.add(mode)) {
          modeCards.putIfAbsent(day, () => []).add(mode);
          groups.putIfAbsent(day, () => []);
        }
        continue;
      }
      groups.putIfAbsent(day, () => []).add(tx);
    }

    final days = groups.keys.toList()..sort((a, b) => b.compareTo(a));

    // More than one month on screen (all time, a range, a search): each
    // month opens with its own header — its entries, money in and out —
    // since a month is what people reckon their money by.
    final months = <DateTime, ({int count, Money income, Money expense})>{};
    for (final tx in filtered) {
      final m = DateTime(tx.date.year, tx.date.month);
      final s =
          months[m] ??
          (count: 0, income: const Money.zero(), expense: const Money.zero());
      months[m] = (
        count: s.count + 1,
        income: tx.type == TxType.income ? s.income + tx.baseAmount : s.income,
        expense: tx.type == TxType.expense
            ? s.expense + tx.baseAmount
            : s.expense,
      );
    }
    final monthHeaders = months.length > 1;

    final entries = <_Entry>[];
    DateTime? lastMonth;
    for (final day in days) {
      final rows = groups[day]!;
      final month = DateTime(day.year, day.month);
      if (monthHeaders && month != lastMonth) {
        lastMonth = month;
        final s = months[month];
        if (s != null) {
          entries.add(_MonthHeaderEntry(month, s.count, s.income, s.expense));
        }
      }
      // Same reasoning as _SummaryStrip: fold baseAmount, since a day's
      // rows can span accounts in different currencies.
      var net = const Money.zero();
      for (final tx in rows) {
        if (tx.type == TxType.income) {
          net += tx.baseAmount;
        } else if (tx.type == TxType.expense) {
          net -= tx.baseAmount;
        }
      }
      final cards = modeCards[day] ?? const <int>[];
      entries.add(_HeaderEntry(day, net, rows.length + cards.length));
      for (final mode in cards) {
        entries.add(_ModeEntry(mode));
      }
      for (final tx in rows) {
        entries.add(_TxEntry(tx));
      }
    }
    return entries;
  }

  /// Groups by link-cluster (the transitive closure of every manual link —
  /// `A-B` plus `B-C` become one cluster of 3) instead of by calendar day, so
  /// the "Linked" chip can draw a connecting rail between members that are
  /// actually adjacent on screen (GitHub #68). Newest cluster first by its
  /// most recent transaction; members oldest-to-newest within a cluster, so
  /// e.g. a charge reads above its later refund.
  List<_Entry> _groupLinked(
    List<TransactionRow> filtered,
    Map<int, int> clusters,
  ) {
    final byCluster = <int, List<TransactionRow>>{};
    for (final tx in filtered) {
      final root = clusters[tx.id];
      if (root == null) continue;
      byCluster.putIfAbsent(root, () => []).add(tx);
    }

    final clusterIds = byCluster.keys.toList()
      ..sort((a, b) {
        final aLatest = byCluster[a]!
            .map((t) => t.date)
            .reduce((x, y) => x.isAfter(y) ? x : y);
        final bLatest = byCluster[b]!
            .map((t) => t.date)
            .reduce((x, y) => x.isAfter(y) ? x : y);
        return bLatest.compareTo(aLatest);
      });

    final entries = <_Entry>[];
    for (final id in clusterIds) {
      final members = byCluster[id]!..sort((a, b) => a.date.compareTo(b.date));
      entries.add(
        _ClusterHeaderEntry(
          members.length,
          members.first.date,
          members.last.date,
        ),
      );
      for (var i = 0; i < members.length; i++) {
        entries.add(
          _ClusterTxEntry(
            members[i],
            isFirst: i == 0,
            isLast: i == members.length - 1,
          ),
        );
      }
    }
    return entries;
  }
}

// ── Flattened list model ──────────────────────────────────────────────────────

sealed class _Entry {
  const _Entry();
}

class _MonthHeaderEntry extends _Entry {
  const _MonthHeaderEntry(this.month, this.count, this.income, this.expense);
  final DateTime month;
  final int count;
  final Money income;
  final Money expense;
}

class _HeaderEntry extends _Entry {
  const _HeaderEntry(this.day, this.net, this.count);
  final DateTime day;
  final Money net;
  final int count;
}

class _ClusterHeaderEntry extends _Entry {
  const _ClusterHeaderEntry(this.count, this.start, this.end);
  final int count;
  final DateTime start;
  final DateTime end;
}

class _ClusterTxEntry extends _Entry {
  const _ClusterTxEntry(this.tx, {required this.isFirst, required this.isLast});
  final TransactionRow tx;
  final bool isFirst;
  final bool isLast;
}

class _TxEntry extends _Entry {
  const _TxEntry(this.tx);
  final TransactionRow tx;
}

/// A whole mode (a trip), folded into one card.
class _ModeEntry extends _Entry {
  const _ModeEntry(this.modeId);
  final int modeId;
}

/// "🧳 Goa trip · 12–18 Oct · 23 spends · −₹18,400" — a mode's transactions
/// as one line of the everyday list. Opens the mode's page.
class _ModeCard extends ConsumerWidget {
  const _ModeCard({required this.modeId});

  final int modeId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final mode = ref.watch(modeMapProvider)[modeId];
    if (mode == null) return const SizedBox.shrink();
    final summary = ref.watch(modeSummaryProvider(modeId));
    final range = modeDateRange(mode);
    final subtitle = [
      ?range,
      summary.count == 1
          ? tr('1 transaction')
          : tr('{0} transactions', [summary.count]),
    ].join(' · ');

    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 10),
      child: PressScale(
        child: AppCard(
          margin: EdgeInsets.zero,
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: () => context.push('/mode/${mode.id}'),
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Row(
                children: [
                  ModeBadge(mode, size: 44),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          mode.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodyLarge?.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          subtitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 10),
                  Flexible(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerRight,
                      child: Text(
                        modeSpentLabel(summary.spent),
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                          color: summary.spent.isZero
                              ? theme.colorScheme.onSurfaceVariant
                              : AppColors.expense,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// ── Summary of whatever is currently on screen ───────────────────────────────

/// What the list is showing — a month (the default), a week, a range or all
/// time — with that period's entries, money in and money out, and the ways
/// to move between periods: ‹ › step a month (or a week), the month itself
/// opens the month grid, and a swipe across the card steps too.
class _PeriodCard extends ConsumerWidget {
  const _PeriodCard({required this.txns, required this.all, this.lifted});

  /// The transactions on screen — what the figures add up.
  final List<TransactionRow> txns;

  /// Every transaction: the month grid's dots, and how far ahead it goes.
  final List<TransactionRow> all;

  /// Why the month doesn't apply right now (a search, the Linked view).
  final String? lifted;

  static bool _isWeek(DateTimeRange r) =>
      r.start.weekday == DateTime.monday &&
      r.end.difference(r.start).inDays == 6;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final filters = ref.watch(txAdvancedFiltersProvider);
    final thisMonth = monthOf(DateTime.now());
    final month = filters.shownMonth;
    final range = filters.dateRange;
    final week = range != null && _isWeek(range);
    // A future-dated entry (a planned payment) makes a later month worth
    // stepping to.
    var latest = thisMonth;
    for (final t in all) {
      final m = monthOf(t.date);
      if (m.isAfter(latest)) latest = m;
    }

    void set(TransactionFilters f) {
      HapticFeedback.selectionClick();
      ref.read(txAdvancedFiltersProvider.notifier).state = f;
    }

    Future<void> pick() async {
      final picked = await showMonthPickerSheet(
        context,
        selected:
            month ?? (filters.isAllTime ? MonthPickerSheet.allTime : thisMonth),
        current: thisMonth,
        startDay: 1,
        marked: transactionMonths(all),
        latest: latest,
        allowAllTime: true,
      );
      if (picked == null) return;
      set(
        picked == MonthPickerSheet.allTime
            ? filters.withPeriod()
            : filters.withPeriod(month: picked),
      );
    }

    DateTimeRange weekFrom(DateTime d, int weeks) =>
        weekRangeContaining(DateTime(d.year, d.month, d.day + 7 * weeks));

    final String title;
    VoidCallback? previous;
    VoidCallback? next;
    var stepper = false;
    String? caption = lifted;
    if (lifted != null) {
      title = tr('Every month');
    } else if (month != null) {
      stepper = true;
      title = DateFormat('MMMM yyyy').format(month);
      previous = () =>
          set(filters.withPeriod(month: DateTime(month.year, month.month - 1)));
      if (month.isBefore(latest)) {
        next = () => set(
          filters.withPeriod(month: DateTime(month.year, month.month + 1)),
        );
      }
      if (month == thisMonth) caption = tr('This month');
    } else if (range != null && week) {
      stepper = true;
      title = weekLabel(range.start);
      previous = () =>
          set(filters.withPeriod(range: weekFrom(range.start, -1)));
      next = () => set(filters.withPeriod(range: weekFrom(range.start, 1)));
    } else if (range != null) {
      title =
          '${DateFormat('d MMM yyyy').format(range.start)} – '
          '${DateFormat('d MMM yyyy').format(range.end)}';
      caption = tr('Custom range');
    } else {
      title = tr('All time');
      caption = tr('Every transaction');
    }
    // Anywhere but this month, one tap brings the list back to it.
    final showBack = lifted == null && month != thisMonth;

    // Folds each transaction's parent-currency baseAmount, not its raw
    // native amount — this card mixes transactions from every account, so
    // a foreign-currency one must be converted first or it silently
    // corrupts the total (see TransactionBaseValue).
    var income = const Money.zero();
    var expense = const Money.zero();
    for (final tx in txns) {
      if (tx.type == TxType.income) income += tx.baseAmount;
      if (tx.type == TxType.expense) expense += tx.baseAmount;
    }

    Widget arrow(IconData icon, String tooltip, VoidCallback? onTap) => stepper
        ? IconButton(tooltip: tooltip, onPressed: onTap, icon: AppIcon(icon))
        : const SizedBox(width: 48);

    return Padding(
      // Under Glass the chips' frost band runs a lip past them, which would
      // veil the card's top edge; it starts below that.
      padding: EdgeInsets.fromLTRB(
        20,
        AppSurface.of(context).isGlass ? _FrostBand.lip + 4 : 4,
        20,
        4,
      ),
      child: GestureDetector(
        // A swipe across the card turns the period like a page.
        onHorizontalDragEnd: (d) {
          final v = d.primaryVelocity ?? 0;
          if (v > 300) previous?.call();
          if (v < -300) next?.call();
        },
        child: AppCard(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(4, 6, 4, 12),
            child: Column(
              children: [
                Row(
                  children: [
                    arrow(
                      Icons.chevron_left_rounded,
                      week ? tr('Previous week') : tr('Previous month'),
                      previous,
                    ),
                    Expanded(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Material(
                            type: MaterialType.transparency,
                            child: InkWell(
                              key: const Key('txPeriodPicker'),
                              borderRadius: BorderRadius.circular(999),
                              onTap: pick,
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 6,
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    AppIcon(
                                      Icons.calendar_month_rounded,
                                      size: 18,
                                      color: cs.primary,
                                    ),
                                    const SizedBox(width: 6),
                                    Flexible(
                                      child: AnimatedSwitcher(
                                        duration: const Duration(
                                          milliseconds: 220,
                                        ),
                                        switchInCurve: Curves.easeOutBack,
                                        transitionBuilder: (child, a) =>
                                            FadeTransition(
                                              opacity: a,
                                              child: ScaleTransition(
                                                scale: Tween(
                                                  begin: 0.9,
                                                  end: 1.0,
                                                ).animate(a),
                                                child: child,
                                              ),
                                            ),
                                        child: Text(
                                          title,
                                          key: ValueKey(title),
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: theme.textTheme.titleMedium
                                              ?.copyWith(
                                                fontWeight: FontWeight.w700,
                                              ),
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 2),
                                    AppIcon(
                                      Icons.expand_more_rounded,
                                      size: 18,
                                      color: cs.onSurfaceVariant,
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                          if (showBack)
                            TextButton(
                              style: TextButton.styleFrom(
                                visualDensity: VisualDensity.compact,
                                minimumSize: const Size(0, 28),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                ),
                                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                              ),
                              onPressed: () =>
                                  set(filters.withPeriod(month: thisMonth)),
                              child: const Tr('Back to this month'),
                            )
                          else if (caption != null)
                            Text(
                              caption,
                              style: theme.textTheme.labelSmall?.copyWith(
                                color: cs.onSurfaceVariant,
                              ),
                            ),
                        ],
                      ),
                    ),
                    arrow(
                      Icons.chevron_right_rounded,
                      week ? tr('Next week') : tr('Next month'),
                      next,
                    ),
                  ],
                ),
                Divider(height: 18, indent: 16, endIndent: 16),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  child: Row(
                    children: [
                      Expanded(
                        child: _SummaryCell(
                          icon: Icons.receipt_long_rounded,
                          label: '${txns.length}',
                          sublabel: txns.length == 1
                              ? tr('entry')
                              : tr('entries'),
                          color: cs.onSurfaceVariant,
                        ),
                      ),
                      _cellDivider(context),
                      Expanded(
                        child: _SummaryCell(
                          icon: Icons.south_west_rounded,
                          amount: income,
                          sublabel: tr('in'),
                          color: AppColors.income,
                        ),
                      ),
                      _cellDivider(context),
                      Expanded(
                        child: _SummaryCell(
                          icon: Icons.north_east_rounded,
                          amount: expense,
                          sublabel: tr('out'),
                          color: AppColors.expense,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _cellDivider(BuildContext context) => Container(
    width: 1,
    height: 30,
    color: Theme.of(context).colorScheme.outline,
  );
}

class _SummaryCell extends StatelessWidget {
  const _SummaryCell({
    required this.icon,
    required this.sublabel,
    required this.color,
    this.label,
    this.amount,
  }) : assert((label == null) != (amount == null));

  final IconData icon;

  /// A plain figure (a count) — or, for money, [amount], which masks with
  /// the privacy eye like every other [MoneyText] (GitHub #249).
  final String? label;
  final Money? amount;
  final String sublabel;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        AppIcon(icon, size: 15, color: color),
        const SizedBox(height: 4),
        FittedBox(
          fit: BoxFit.scaleDown,
          child: amount != null
              ? MoneyText(
                  amount!,
                  compact: true,
                  color: color,
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                )
              : Text(
                  label!,
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                    color: color,
                    fontFeatures: kTabularFigures,
                  ),
                ),
        ),
        Text(
          sublabel,
          style: theme.textTheme.labelSmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      ],
    );
  }
}

// ── Month header ─────────────────────────────────────────────────────────────

/// Opens each month when more than one is on screen (all time, a range, a
/// search): its name, how many entries, and its money in and out.
class _MonthHeader extends StatelessWidget {
  const _MonthHeader({
    required this.month,
    required this.count,
    required this.income,
    required this.expense,
  });

  final DateTime month;
  final int count;
  final Money income;
  final Money expense;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final desktop = DesktopLayout.of(context);
    final label = DateFormat(
      month.year == DateTime.now().year ? 'MMMM' : 'MMMM yyyy',
    ).format(month);

    Widget figure(IconData icon, Money m, Color color) => Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        AppIcon(icon, size: 13, color: color),
        const SizedBox(width: 2),
        MoneyText(
          m,
          compact: true,
          color: color,
          style: theme.textTheme.labelMedium?.copyWith(
            fontWeight: FontWeight.w700,
          ),
        ),
      ],
    );

    return Padding(
      padding: desktop
          ? const EdgeInsets.fromLTRB(32, 30, 32, 0)
          : const EdgeInsets.fromLTRB(24, 28, 24, 0),
      child: Container(
        padding: const EdgeInsets.only(bottom: 8),
        decoration: BoxDecoration(
          border: Border(bottom: BorderSide(color: cs.outline)),
        ),
        child: Row(
          children: [
            Flexible(
              child: Text(
                label.toUpperCase(),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.labelLarge?.copyWith(
                  color: cs.primary,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 1.1,
                ),
              ),
            ),
            const SizedBox(width: 8),
            Text(
              count == 1 ? tr('1 entry') : tr('{0} entries', [count]),
              style: theme.textTheme.labelSmall?.copyWith(
                color: cs.onSurfaceVariant,
              ),
            ),
            const Spacer(),
            if (!income.isZero) ...[
              figure(Icons.south_west_rounded, income, AppColors.income),
              const SizedBox(width: 10),
            ],
            if (!expense.isZero)
              figure(Icons.north_east_rounded, expense, AppColors.expense),
          ],
        ),
      ),
    );
  }
}

// ── Day header ───────────────────────────────────────────────────────────────

class _DayHeader extends StatelessWidget {
  const _DayHeader({required this.day, required this.net, required this.count});

  final DateTime day;
  final Money net;
  final int count;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final netColor = net.isPositive
        ? AppColors.income
        : net.isNegative
        ? AppColors.expense
        : cs.onSurfaceVariant;

    final desktop = DesktopLayout.of(context);
    final total = FittedBox(
      fit: BoxFit.scaleDown,
      alignment: Alignment.centerRight,
      child: MoneyText(
        net,
        signed: true,
        color: netColor,
        style: theme.textTheme.titleSmall?.copyWith(
          fontWeight: FontWeight.w700,
        ),
      ),
    );
    final label = Text(
      _label,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: theme.textTheme.titleSmall?.copyWith(
        fontWeight: FontWeight.w700,
        color: cs.onSurface,
      ),
    );
    return Padding(
      // On a PC the day's total lines up with the amount column of the
      // table rows under it (see `_TxCard._desktopRow`).
      padding: desktop
          ? const EdgeInsets.fromLTRB(32, 22, 32, 6)
          : const EdgeInsets.fromLTRB(24, 20, 24, 8),
      child: LayoutBuilder(
        builder: (context, box) => Row(
          children: [
            AppIcon(_icon, size: 15, color: cs.onSurfaceVariant),
            const SizedBox(width: 8),
            // Capped, not flexible: a flexible label holds its share of the
            // row even when it's short, and the total — which needs the rest
            // to reach the row's end, over the amounts below — falls short.
            ConstrainedBox(
              constraints: BoxConstraints(
                maxWidth: desktop ? 320 : box.maxWidth / 2,
              ),
              child: label,
            ),
            const SizedBox(width: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
              decoration: BoxDecoration(
                color: cs.surfaceContainerHighest,
                borderRadius: BorderRadius.circular(999),
              ),
              child: Text(
                '$count',
                style: theme.textTheme.labelSmall?.copyWith(
                  color: cs.onSurfaceVariant,
                  fontWeight: FontWeight.w700,
                  fontFeatures: kTabularFigures,
                ),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Align(alignment: Alignment.centerRight, child: total),
            ),
          ],
        ),
      ),
    );
  }

  IconData get _icon {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final diff = today.difference(day).inDays;
    if (diff == 0) return Icons.today_rounded;
    if (diff == 1) return Icons.history_rounded;
    return Icons.calendar_today_rounded;
  }

  String get _label {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final diff = today.difference(day).inDays;
    if (diff == 0) return tr('Today');
    if (diff == 1) return tr('Yesterday');
    // Backfilled history spans years — only the current one goes unstated.
    return DateFormat(
      day.year == now.year ? 'EEE, d MMM' : 'EEE, d MMM yyyy',
    ).format(day);
  }
}

/// Header for one link-cluster in the "Linked" view — stands in for
/// [_DayHeader] there, since clusters replace calendar days as the grouping
/// (GitHub #68).
class _ClusterHeader extends StatelessWidget {
  const _ClusterHeader({
    required this.count,
    required this.start,
    required this.end,
  });

  final int count;
  final DateTime start;
  final DateTime end;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final sameDay =
        start.year == end.year &&
        start.month == end.month &&
        start.day == end.day;
    final span = sameDay
        ? DateFormat('d MMM').format(start)
        : '${DateFormat('d MMM').format(start)} – ${DateFormat('d MMM').format(end)}';

    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 20, 24, 8),
      child: Row(
        children: [
          AppIcon(Icons.link_rounded, size: 15, color: cs.onSurfaceVariant),
          const SizedBox(width: 8),
          Flexible(
            child: Text(
              tr('Linked · {0}', [span]),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.w700,
                color: cs.onSurface,
              ),
            ),
          ),
          const SizedBox(width: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
            decoration: BoxDecoration(
              color: cs.surfaceContainerHighest,
              borderRadius: BorderRadius.circular(999),
            ),
            child: Text(
              '$count',
              style: theme.textTheme.labelSmall?.copyWith(
                color: cs.onSurfaceVariant,
                fontWeight: FontWeight.w700,
                fontFeatures: kTabularFigures,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ── One transaction, one card ────────────────────────────────────────────────

/// Long-press quick actions: Duplicate ("publish another one" of this
/// transaction with today's date, GitHub #92, or on its own date, GitHub
/// #230), Save as template (GitHub
/// #125), Edit, Delete — the same destinations already reachable one at a
/// time from the detail screen, just surfaced without leaving the list.
Future<void> _openQuickActions(
  BuildContext context,
  TransactionRow tx,
  String title,
  Future<void> Function(TransactionRow tx, String title) onDelete,
  Future<void> Function(TransactionRow tx, String title) onCreateTemplate,
) async {
  final theme = Theme.of(context);
  await showActionSheet<void>(
    context: context,
    title: title,
    optionCount: tx.type.isCorrection
        ? 2
        : offersKeepDate(tx)
        ? 6
        : 5,
    options: (sheetContext) => [
      // A correction is only ever deleted — see the detail screen.
      if (!tx.type.isCorrection) ...[
        // Today's copy, and one on its own date when that's another day
        // (GitHub #230).
        ...duplicateTiles(
          tx,
          onPick: (keepDate) {
            Navigator.of(sheetContext).pop();
            context.push(duplicateRoute(tx.id, keepDate: keepDate));
          },
        ),
        AppListTile(
          leading: const AppIcon(Icons.bookmark_add_outlined),
          title: const Tr('Save as template'),
          subtitle: const Tr('Reuse these details from the ➕ button'),
          onTap: () {
            Navigator.of(sheetContext).pop();
            onCreateTemplate(tx, title);
          },
        ),
        AppListTile(
          leading: const AppIcon(Icons.edit_outlined),
          title: const Tr('Edit'),
          onTap: () {
            Navigator.of(sheetContext).pop();
            context.push('/add?id=${tx.id}');
          },
        ),
      ],
      AppListTile(
        leading: const AppIcon(Icons.ios_share_rounded),
        title: const Tr('Share'),
        subtitle: const Tr('As a PDF receipt or an image card'),
        onTap: () {
          Navigator.of(sheetContext).pop();
          shareTransaction(context, tx);
        },
      ),
      AppListTile(
        leading: AppIcon(
          Icons.delete_outline_rounded,
          color: theme.colorScheme.error,
        ),
        title: Tr('Delete', style: TextStyle(color: theme.colorScheme.error)),
        onTap: () {
          Navigator.of(sheetContext).pop();
          onDelete(tx, title);
        },
      ),
    ],
  );
}

class _TxCard extends StatelessWidget {
  const _TxCard({
    this.showModeChip = true,
    required this.tx,
    required this.category,
    required this.account,
    required this.toAccount,
    required this.person,
    required this.tags,
    required this.splitCategories,
    required this.hasReceipt,
    required this.group,
    required this.onDelete,
    required this.onCreateTemplate,
  });

  final TransactionRow tx;
  final CategoryRow? category;
  final AccountRow? account;
  final AccountRow? toAccount;
  final PersonRow? person;
  final List<TagRow> tags;

  /// Non-empty only for a split expense — the categories its amount is
  /// itemised across, in place of a single [category].
  final List<CategoryRow> splitCategories;
  final bool hasReceipt;

  /// The group this transaction was born in, if any.
  final GroupRow? group;
  final Future<void> Function(TransactionRow tx, String title) onDelete;
  final Future<void> Function(TransactionRow tx, String title) onCreateTemplate;

  /// Marks a transaction that's in a mode (a trip) — off inside that mode.
  final bool showModeChip;

  /// One swipe direction's action, or no pane for "Nothing" — or for one a
  /// correction can't take (it's only ever deleted, like its hold menu).
  ActionPane? _swipePane(
    BuildContext context,
    TxSwipeAction action,
    String title,
  ) {
    if (action == TxSwipeAction.none) return null;
    if (tx.type.isCorrection && action != TxSwipeAction.delete) return null;
    return ActionPane(
      motion: const DrawerMotion(),
      extentRatio: 0.30,
      children: [
        CustomSlidableAction(
          key: ValueKey('swipe-action-${action.name}'),
          onPressed: (_) => switch (action) {
            TxSwipeAction.delete => onDelete(tx, title),
            TxSwipeAction.edit => context.push('/add?id=${tx.id}'),
            TxSwipeAction.duplicate => context.push(duplicateRoute(tx.id)),
            TxSwipeAction.template => onCreateTemplate(tx, title),
            TxSwipeAction.share => shareTransaction(context, tx),
            TxSwipeAction.none => null,
          },
          backgroundColor: swipeActionColor(context, action),
          foregroundColor: Colors.white,
          borderRadius: BorderRadius.circular(20),
          padding: EdgeInsets.zero,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              AppIcon(swipeActionIcon(action), size: 20),
              const SizedBox(height: 4),
              Text(
                swipeActionLabel(action),
                maxLines: 2,
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 11),
              ),
            ],
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;

    final isTransfer = tx.type == TxType.transfer;
    final isPerson = tx.type.isPersonMovement;
    final isSplit = splitCategories.isNotEmpty;
    final hasCategory = category != null && !isPerson && !isTransfer;

    // The icon's colour is the *category's*, because that is what the icon
    // depicts. The amount's colour is the direction's. They are different jobs.
    final iconColor = txIconColor(
      tx.type,
      hasCategory
          ? Color(category!.colorValue)
          : isSplit
          ? theme.colorScheme.secondary
          : colorForTxType(tx.type),
    );
    final icon = hasCategory
        ? AppIcons.resolve(category!.iconKey)
        : isSplit
        ? Icons.call_split_rounded
        : iconForTxType(tx.type);
    final title = hasCategory
        ? category!.name
        : isSplit
        ? 'Split'
        : (tx.type == TxType.income || tx.type == TxType.expense)
        ? 'Uncategorised'
        : labelForTxType(tx.type, personName: person?.name);

    final note = tx.note?.trim();
    // The auto-generated note repeats the title; don't say it twice.
    final showNote = note != null && note.isNotEmpty && !isPerson;
    final payee = tx.payee?.trim();
    final showPayee = payee != null && payee.isNotEmpty;

    // Money that left the account reads negative so its sign matches its
    // colour; transfers stay as stored (they render without a sign).
    final displayAmount = tx.type.takesFromAccount ? -tx.amount : tx.amount;
    // The source account's own currency — this row always shows tx.amount,
    // which is native to accountId regardless of type (a transfer's amount
    // is its source leg). Doesn't follow a debit card to its linked bank
    // here, unlike account_detail_screen's fuller resolution — this list
    // only has the single AccountRow, not the whole map, to check with.
    final displayCurrency = account?.currencyCode == null
        ? null
        : currencyForCode(account!.currencyCode!);

    if (DesktopLayout.of(context)) {
      return _desktopRow(
        context,
        title: title,
        icon: icon,
        iconColor: iconColor,
        hasCategory: hasCategory,
        isTransfer: isTransfer,
        details: [?(showPayee ? payee : null), ?(showNote ? note : null)],
        amount: displayAmount,
        currency: displayCurrency,
      );
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 10),
      child: Consumer(
        builder: (context, ref, child) {
          final swipe = ref.watch(txSwipeActionsProvider);
          return Slidable(
            key: ValueKey(tx.id),
            // Swiping left shows the right end's action, and the other way
            // round — each picked in Swipe actions (GitHub #243).
            endActionPane: _swipePane(context, swipe.left, title),
            startActionPane: _swipePane(context, swipe.right, title),
            child: child!,
          );
        },
        child: PressScale(
          child: AppCard(
            clipBehavior: Clip.antiAlias,
            child: NctVeil(
              active: tx.isNct,
              child: InkWell(
                onTap: () => pushZoom(context, '/transaction/${tx.id}'),
                // An NCT row's hold is its peek (see NctVeil); its quick
                // actions are on its detail page.
                onLongPress: tx.isNct
                    ? null
                    : () => _openQuickActions(
                        context,
                        tx,
                        title,
                        onDelete,
                        onCreateTemplate,
                      ),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
                  child: Row(
                    children: [
                      // A person's money shows the person: their photo, or
                      // their initials.
                      if (person != null)
                        SizedBox.square(
                          dimension: 42,
                          child: PersonAvatar(
                            name: person!.name,
                            photoPath: person!.photoPath,
                            radius: 21,
                          ),
                        )
                      else
                        Container(
                          width: 42,
                          height: 42,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: iconColor.withValues(alpha: 0.14),
                            borderRadius: BorderRadius.circular(14),
                          ),
                          child: transactionRowIcon(
                            customIcon:
                                tx.customIcon ??
                                (hasCategory
                                    ? AppIcons.badgeOf(category!.iconKey)
                                    : null),
                            fallback: icon,
                            size: 21,
                            color: iconColor,
                          ),
                        ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Row(
                              children: [
                                if (tx.recurringRuleId != null) ...[
                                  AppIcon(
                                    Icons.autorenew_rounded,
                                    size: 13,
                                    color: cs.onSurfaceVariant,
                                  ),
                                  const SizedBox(width: 4),
                                ],
                                if (tx.needsAmountReview) ...[
                                  Tooltip(
                                    message: tr(
                                      'Posted from an estimate — tap to '
                                      'confirm the exact amount.',
                                    ),
                                    child: AppIcon(
                                      Icons.error_outline_rounded,
                                      size: 13,
                                      color: AppColors.expense,
                                    ),
                                  ),
                                  const SizedBox(width: 4),
                                ],
                                Flexible(
                                  child: Text(
                                    title,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: theme.textTheme.bodyLarge?.copyWith(
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 3),
                            _Meta(
                              isTransfer: isTransfer,
                              account: account,
                              toAccount: toAccount,
                              payee: showPayee ? payee : null,
                              note: showNote ? note : null,
                              tags: tags,
                              splitCategories: splitCategories,
                              hasReceipt: hasReceipt,
                              group: group,
                              modeId: showModeChip ? tx.modeId : null,
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 10),
                      // A crore-sized amount would otherwise size this column to
                      // its natural width and shove the card off the screen. Cap
                      // it, and let anything longer scale down instead.
                      ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 132),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            FittedBox(
                              fit: BoxFit.scaleDown,
                              alignment: Alignment.centerRight,
                              child: MoneyText(
                                displayAmount,
                                signed: !isTransfer,
                                color: colorForTxType(tx.type),
                                currency: displayCurrency,
                                style: theme.textTheme.titleMedium?.copyWith(
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              DateFormat('h:mm a').format(tx.date),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.labelSmall?.copyWith(
                                color: cs.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

extension on _TxCard {
  /// The card as a table row, for a PC: what it was for, the details, the
  /// account, its labels, the time and the amount, each in its own column.
  /// A click opens it; a right-click opens the quick actions a long press
  /// does on a phone (a mouse has no swipe to delete either — they're there).
  Widget _desktopRow(
    BuildContext context, {
    required String title,
    required IconData icon,
    required Color iconColor,
    required bool hasCategory,
    required bool isTransfer,
    required List<String> details,
    required Money amount,
    required Currency? currency,
  }) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final muted = theme.textTheme.bodySmall?.copyWith(
      color: cs.onSurfaceVariant,
    );
    void quickActions() =>
        _openQuickActions(context, tx, title, onDelete, onCreateTemplate);

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20),
      child: NctVeil(
        active: tx.isNct,
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            borderRadius: BorderRadius.circular(12),
            hoverColor: cs.onSurface.withValues(alpha: 0.05),
            onTap: () => pushZoom(context, '/transaction/${tx.id}'),
            onSecondaryTap: tx.isNct ? null : quickActions,
            onLongPress: tx.isNct ? null : quickActions,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
              decoration: BoxDecoration(
                border: Border(
                  bottom: BorderSide(color: cs.outline.withValues(alpha: 0.6)),
                ),
              ),
              child: Row(
                children: [
                  if (person != null)
                    PersonAvatar(
                      name: person!.name,
                      photoPath: person!.photoPath,
                      radius: 17,
                    )
                  else
                    Container(
                      width: 34,
                      height: 34,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: iconColor.withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: transactionRowIcon(
                        customIcon:
                            tx.customIcon ??
                            (hasCategory
                                ? AppIcons.badgeOf(category!.iconKey)
                                : null),
                        fallback: icon,
                        size: 18,
                        color: iconColor,
                      ),
                    ),
                  const SizedBox(width: 14),
                  // What it was for, and the payee / note under it.
                  Expanded(
                    flex: 5,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Row(
                          children: [
                            if (tx.recurringRuleId != null) ...[
                              AppIcon(
                                Icons.autorenew_rounded,
                                size: 13,
                                color: cs.onSurfaceVariant,
                              ),
                              const SizedBox(width: 4),
                            ],
                            if (tx.needsAmountReview) ...[
                              Tooltip(
                                message: tr(
                                  'Posted from an estimate — open it to '
                                  'confirm the exact amount.',
                                ),
                                child: AppIcon(
                                  Icons.error_outline_rounded,
                                  size: 13,
                                  color: AppColors.expense,
                                ),
                              ),
                              const SizedBox(width: 4),
                            ],
                            Flexible(
                              child: Text(
                                title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.bodyLarge?.copyWith(
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ],
                        ),
                        if (details.isNotEmpty || splitCategories.isNotEmpty)
                          Text(
                            [
                              ...details,
                              if (splitCategories.isNotEmpty)
                                splitCategories.map((c) => c.name).join(', '),
                            ].join(' · '),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: muted,
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 16),
                  // The account (both, for a transfer).
                  Expanded(
                    flex: 3,
                    child: Row(
                      children: [
                        KeyIcon(
                          account?.iconKey ?? 'wallet',
                          size: 15,
                          color: cs.onSurfaceVariant,
                        ),
                        const SizedBox(width: 6),
                        Flexible(
                          child: Text(
                            isTransfer
                                ? '${account?.name ?? '—'} → '
                                      '${toAccount?.name ?? '—'}'
                                : (account?.name ?? '—'),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.bodyMedium?.copyWith(
                              color: cs.onSurfaceVariant,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 16),
                  // Labels: tags, the group it came from, its mode, a receipt.
                  Expanded(
                    flex: 4,
                    child: ClipRect(
                      child: Wrap(
                        spacing: 5,
                        runSpacing: 4,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          if (group != null) GroupTag(group: group!),
                          if (showModeChip && tx.modeId != null)
                            ModeChip(tx.modeId!),
                          for (final tag in tags)
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 7,
                                vertical: 1,
                              ),
                              decoration: BoxDecoration(
                                color: Color(
                                  tag.colorValue,
                                ).withValues(alpha: 0.14),
                                borderRadius: BorderRadius.circular(999),
                              ),
                              child: Text(
                                tag.name,
                                style: theme.textTheme.labelSmall?.copyWith(
                                  color: Color(tag.colorValue),
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          if (hasReceipt)
                            AppIcon(
                              Icons.receipt_long_outlined,
                              size: 15,
                              color: cs.onSurfaceVariant,
                            ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(width: 16),
                  SizedBox(
                    width: 72,
                    child: Text(
                      DateFormat('h:mm a').format(tx.date),
                      maxLines: 1,
                      style: muted,
                    ),
                  ),
                  SizedBox(
                    width: 140,
                    child: Align(
                      alignment: Alignment.centerRight,
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerRight,
                        child: MoneyText(
                          amount,
                          signed: !isTransfer,
                          color: colorForTxType(tx.type),
                          currency: currency,
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The second line of a card: where the money sat, and why. Tags (if any) get
/// a third line of their own — there can be several, so they don't fight the
/// account/payee/note row for space.
class _Meta extends StatelessWidget {
  const _Meta({
    required this.isTransfer,
    required this.account,
    required this.toAccount,
    required this.payee,
    required this.note,
    required this.tags,
    required this.splitCategories,
    required this.hasReceipt,
    required this.group,
    this.modeId,
  });

  final bool isTransfer;
  final AccountRow? account;
  final AccountRow? toAccount;
  final String? payee;
  final String? note;
  final List<TagRow> tags;
  final List<CategoryRow> splitCategories;
  final bool hasReceipt;
  final GroupRow? group;
  final int? modeId;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final style = theme.textTheme.bodySmall?.copyWith(
      color: cs.onSurfaceVariant,
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            KeyIcon(
              account?.iconKey ?? 'wallet',
              size: 13,
              color: cs.onSurfaceVariant,
            ),
            const SizedBox(width: 5),
            Flexible(
              child: Text(
                isTransfer
                    ? '${account?.name ?? '—'} → ${toAccount?.name ?? '—'}'
                    : (account?.name ?? '—'),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: style,
              ),
            ),
            if (payee != null) ...[
              const SizedBox(width: 6),
              AppIcon(
                Icons.storefront_outlined,
                size: 13,
                color: cs.onSurfaceVariant,
              ),
              const SizedBox(width: 4),
              Flexible(
                child: Text(
                  payee!,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: style,
                ),
              ),
            ],
            if (note != null) ...[
              const SizedBox(width: 6),
              AppIcon(
                Icons.sticky_note_2_outlined,
                size: 13,
                color: cs.onSurfaceVariant,
              ),
              const SizedBox(width: 4),
              Flexible(
                child: Text(
                  note!,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: style,
                ),
              ),
            ],
            if (hasReceipt) ...[
              const SizedBox(width: 6),
              AppIcon(
                Icons.receipt_long_outlined,
                size: 13,
                color: cs.onSurfaceVariant,
              ),
            ],
          ],
        ),
        if (splitCategories.isNotEmpty) ...[
          const SizedBox(height: 2),
          Text(
            splitCategories.map((c) => c.name).join(' · '),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: style,
          ),
        ],
        if (group != null) ...[
          const SizedBox(height: 4),
          GroupTag(group: group!),
        ],
        if (modeId != null) ...[const SizedBox(height: 4), ModeChip(modeId!)],
        if (tags.isNotEmpty) ...[
          const SizedBox(height: 4),
          Wrap(
            spacing: 5,
            runSpacing: 4,
            children: [
              for (final tag in tags)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 7,
                    vertical: 1,
                  ),
                  decoration: BoxDecoration(
                    color: Color(tag.colorValue).withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    tag.name,
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: Color(tag.colorValue),
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
            ],
          ),
        ],
      ],
    );
  }
}

/// Wraps a [_TxCard] with a rail connecting it to its neighbours in the same
/// link-cluster — the "draw a line between linked transactions" part of
/// GitHub #68, styled after a Reddit reply thread. [_TxCard] itself is
/// untouched; this only adds a node-and-line column to its left.
class _LinkedTxRow extends StatelessWidget {
  const _LinkedTxRow({
    required this.tx,
    required this.isFirst,
    required this.isLast,
    required this.category,
    required this.account,
    required this.toAccount,
    required this.person,
    required this.tags,
    required this.splitCategories,
    required this.hasReceipt,
    required this.group,
    required this.onDelete,
    required this.onCreateTemplate,
  });

  final TransactionRow tx;
  final bool isFirst;
  final bool isLast;
  final CategoryRow? category;
  final AccountRow? account;
  final AccountRow? toAccount;
  final PersonRow? person;
  final List<TagRow> tags;
  final List<CategoryRow> splitCategories;
  final bool hasReceipt;

  /// The group this transaction was born in, if any.
  final GroupRow? group;
  final Future<void> Function(TransactionRow tx, String title) onDelete;
  final Future<void> Function(TransactionRow tx, String title) onCreateTemplate;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;

    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            width: 28,
            child: Column(
              children: [
                Expanded(
                  child: isFirst
                      ? const SizedBox.shrink()
                      : Center(
                          child: Container(width: 2, color: cs.outlineVariant),
                        ),
                ),
                Container(
                  width: 9,
                  height: 9,
                  margin: const EdgeInsets.symmetric(vertical: 6),
                  decoration: BoxDecoration(
                    color: cs.secondary,
                    shape: BoxShape.circle,
                  ),
                ),
                Expanded(
                  child: isLast
                      ? const SizedBox.shrink()
                      : Center(
                          child: Container(width: 2, color: cs.outlineVariant),
                        ),
                ),
              ],
            ),
          ),
          Expanded(
            child: _TxCard(
              tx: tx,
              category: category,
              account: account,
              toAccount: toAccount,
              person: person,
              tags: tags,
              splitCategories: splitCategories,
              hasReceipt: hasReceipt,
              group: group,
              onDelete: onDelete,
              onCreateTemplate: onCreateTemplate,
            ),
          ),
        ],
      ),
    );
  }
}

// ── Empty / error states ─────────────────────────────────────────────────────

class _EmptyState extends StatelessWidget {
  const _EmptyState({
    required this.icon,
    required this.title,
    required this.message,
  });

  final IconData icon;
  final String title;
  final String message;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;

    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 64,
              height: 64,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: cs.secondary.withValues(alpha: 0.10),
              ),
              child: IconWell(icon, size: 28, color: cs.secondary),
            ),
            const SizedBox(height: 16),
            Text(
              title,
              textAlign: TextAlign.center,
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              message,
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: cs.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ── Pinned search + filter header ─────────────────────────────────────────────

class _StickyHeaderDelegate extends SliverPersistentHeaderDelegate {
  _StickyHeaderDelegate({
    required this.searchActive,
    required this.controller,
    required this.quickFilter,
    required this.background,
    required this.onQueryChanged,
    required this.onQuickFilterChanged,
  });

  final bool searchActive;
  final TextEditingController controller;
  final _QuickFilter quickFilter;
  final Color background;
  final ValueChanged<String> onQueryChanged;
  final ValueChanged<_QuickFilter> onQuickFilterChanged;

  static const double _chipRowHeight = 60;
  static const double _searchRowHeight = 68;

  double get _extent =>
      searchActive ? _chipRowHeight + _searchRowHeight : _chipRowHeight;

  @override
  double get minExtent => _extent;

  @override
  double get maxExtent => _extent;

  @override
  Widget build(
    BuildContext context,
    double shrinkOffset,
    bool overlapsContent,
  ) {
    final content = Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (searchActive)
          SizedBox(
            height: _searchRowHeight,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 8),
              child: TextField(
                controller: controller,
                autofocus: true,
                onChanged: onQueryChanged,
                textInputAction: TextInputAction.search,
                decoration: InputDecoration(
                  isDense: true,
                  hintText: tr('Search note, payee, category or account'),
                  prefixIcon: const AppIcon(Icons.search_rounded),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(16),
                  ),
                ),
              ),
            ),
          ),
        SizedBox(
          height: _chipRowHeight,
          child: _FilterChips(
            selected: quickFilter,
            onChanged: onQuickFilterChanged,
          ),
        ),
      ],
    );
    // Glass: the chips float as glass themselves (see [_FilterChips]) over a
    // band of haze, so the rows passing under them soften instead of
    // reading through; the band fades out just below the chips.
    if (AppSurface.of(context).isGlass) {
      return Stack(
        clipBehavior: Clip.none,
        children: [
          Positioned(
            left: 0,
            right: 0,
            top: 0,
            bottom: -_FrostBand.lip,
            child: _FrostBand((shrinkOffset / 24).clamp(0.0, 1.0)),
          ),
          content,
        ],
      );
    }
    return Container(color: background, child: content);
  }

  @override
  bool shouldRebuild(covariant _StickyHeaderDelegate oldDelegate) {
    return oldDelegate.searchActive != searchActive ||
        oldDelegate.quickFilter != quickFilter ||
        oldDelegate.background != background;
  }
}

/// Glass: the frost behind the filter chips — the rows under it blurred and
/// veiled — easing off over a [lip] below them (a lighter blur, the veil
/// fading out) rather than ending on a hard edge. Draws nothing over the
/// still wallpaper, which has nothing to blur.
///
/// Ice: a cold haze instead, that rows passing under the chips fade into,
/// not there until something has scrolled under: [amount] 0–1. No blur:
/// over anything but a plain black page it left a dark box behind the chips.
class _FrostBand extends StatelessWidget {
  const _FrostBand(this.amount);

  final double amount;

  static const double lip = 14;

  @override
  Widget build(BuildContext context) {
    final surface = AppSurface.of(context);
    if (surface.isIce) return _iceHaze(surface.tone.isDark);
    final veil = surface.tone.isDark
        ? const Color(0xFF000000)
        : const Color(0xFFF4F5FA);
    Widget frost(double sigma, List<Color> colors) => ClipRect(
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: sigma, sigmaY: sigma),
        child: DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: colors,
            ),
          ),
        ),
      ),
    );
    return IgnorePointer(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: frost(9, [
              veil.withValues(alpha: 0.5),
              veil.withValues(alpha: 0.34),
            ]),
          ),
          SizedBox(
            height: lip,
            child: frost(3.5, [
              veil.withValues(alpha: 0.34),
              veil.withValues(alpha: 0),
            ]),
          ),
        ],
      ),
    );
  }

  Widget _iceHaze(bool dark) {
    final veil = dark ? AppPalettes.ice.bg : const Color(0xFFF4F5FA);
    return IgnorePointer(
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              veil.withValues(alpha: 0.86 * amount),
              veil.withValues(alpha: 0.8 * amount),
              veil.withValues(alpha: 0),
            ],
            stops: const [0, 0.72, 1],
          ),
        ),
      ),
    );
  }
}

/// Where a transaction's labels and the ledger's ways in and out are managed.
const _shortcuts = [
  ModuleShortcut(Icons.category_outlined, 'Categories', '/more/categories'),
  ModuleShortcut(Icons.sell_outlined, 'Tags', '/more/tags'),
  ModuleShortcut(Icons.storefront_outlined, 'Payees', '/more/payees'),
  ModuleShortcut(Icons.upload_file_outlined, 'Import CSV', '/import-csv'),
  ModuleShortcut(Icons.download_outlined, 'Download data', '/more/export'),
];

/// The chip row's own selection model — a superset of [TxType] with an extra
/// `linked` case (see the "Linked" chip, GitHub #68). Kept separate from
/// [TxType] itself since "linked" isn't a transaction type, just a filter,
/// and the two backing providers (`txQuickFilterProvider`/
/// `txLinkedOnlyProvider`) are translated to/from this at the one call site
/// in `_TransactionsScreenState.build`.
enum _QuickFilter { all, income, expense, transfer, linked }

class _FilterChips extends StatelessWidget {
  const _FilterChips({required this.selected, required this.onChanged});

  final _QuickFilter selected;
  final ValueChanged<_QuickFilter> onChanged;

  static const List<(String, IconData, _QuickFilter)> _options = [
    ('All', Icons.all_inclusive_rounded, _QuickFilter.all),
    ('Money in', Icons.south_west_rounded, _QuickFilter.income),
    ('Money out', Icons.north_east_rounded, _QuickFilter.expense),
    ('Transfer', Icons.swap_horiz_rounded, _QuickFilter.transfer),
    ('Linked', Icons.link_rounded, _QuickFilter.linked),
  ];

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    if (AppSurface.of(context).isGlass) return _glass(context);

    return ListView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
      children: [
        for (final (label, icon, value) in _options)
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: ChoiceChip(
              avatar: AppIcon(
                icon,
                size: 16,
                color: selected == value ? cs.secondary : cs.onSurfaceVariant,
              ),
              label: Tr(label),
              selected: selected == value,
              showCheckmark: false,
              onSelected: (_) => onChanged(value),
            ),
          ),
      ],
    );
  }

  /// Glass chips: panes of the same glass as every card ([GlassPane]) — the
  /// frost, the lit rim, the continuous corners — not blurred glass of
  /// their own with a glow under each, which read louder than the list
  /// they filter. The chosen one fills with the accent.
  Widget _glass(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    return ListView(
      scrollDirection: Axis.horizontal,
      // A card's ambient light spills a little past its own box.
      clipBehavior: Clip.none,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
      children: [
        for (final (label, icon, value) in _options)
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: _GlassFilterChip(
              key: ValueKey(value),
              label: label,
              icon: icon,
              selected: selected == value,
              accent: cs.secondary,
              onTap: () => onChanged(value),
            ),
          ),
      ],
    );
  }
}

/// One Glass filter chip: a [GlassPane] capsule, easing into the accent
/// when chosen and out of it when not.
class _GlassFilterChip extends StatelessWidget {
  const _GlassFilterChip({
    required this.label,
    required this.icon,
    required this.selected,
    required this.accent,
    required this.onTap,
    super.key,
  });

  final String label;
  final IconData icon;
  final bool selected;
  final Color accent;
  final VoidCallback onTap;

  static const _radius = BorderRadius.all(Radius.circular(21));

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    return Semantics(
      button: true,
      selected: selected,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: TweenAnimationBuilder<double>(
          tween: Tween(end: selected ? 1 : 0),
          duration: const Duration(milliseconds: 200),
          curve: Curves.easeOutCubic,
          builder: (context, t, _) {
            final ink = Color.lerp(cs.onSurface, Colors.white, t)!;
            return GlassPane(
              borderRadius: _radius,
              // Flat accent once chosen; the cards' own frost otherwise.
              frost: t == 0 ? null : accent.withValues(alpha: 0.9 * t),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 14),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    AppIcon(icon, size: 16, color: ink),
                    const SizedBox(width: 6),
                    Tr(
                      label,
                      style: theme.textTheme.labelLarge?.copyWith(
                        fontWeight: FontWeight.w700,
                        color: ink,
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

// Advanced filters (date range · account · category · tag) now live in
// `transaction_filters.dart` as `TransactionFilters`/`TransactionFiltersSheet`
// — shared with the top bar's filter button, which opens the sheet directly.
