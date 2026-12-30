import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../core/budget_cycle.dart';
import '../../core/l10n/l10n.dart';
import '../../core/money.dart';
import '../../core/routing/app_router.dart' show appRouter;
import '../../core/theme/app_colors.dart';
import '../../core/widgets/app_surfaces.dart';
import '../../core/widgets/custom_icon_badge.dart';
import '../../data/database.dart';
import '../../data/multi_budgets_db.dart';
import '../../data/providers.dart';
import 'budget_detail_screen.dart' show BudgetTxRow;
import 'budgets_screen.dart' show BudgetSummaryCard;

/// "24 Dec 2026 – 2 Jan 2027".
String multiBudgetDatesLabel(DateTime start, DateTime end) {
  final last = DateFormat('d MMM yyyy').format(end);
  final first = DateFormat(
    start.year == end.year ? 'd MMM' : 'd MMM yyyy',
  ).format(start);
  return '$first – $last';
}

/// The top of the Budgets page: Monthly, the user's own budgets, and New. A
/// star marks the main one once there's more than Monthly to pick from.
class BudgetSwitcher extends ConsumerWidget {
  const BudgetSwitcher({
    required this.budgets,
    required this.viewed,
    required this.onPick,
    required this.onNew,
    super.key,
  });

  final List<MultiBudgetRow> budgets;

  /// Null for Monthly, here and in [onPick].
  final int? viewed;
  final ValueChanged<int?> onPick;
  final VoidCallback onNew;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final main = ref.watch(settingsProvider).valueOrNull?.mainBudgetId;
    Widget chip(int? id, String name) => Padding(
      padding: const EdgeInsets.only(right: 8),
      child: ChoiceChip(
        key: ValueKey('budgetChip-${id ?? 'monthly'}'),
        showCheckmark: false,
        avatar: budgets.isNotEmpty && id == main
            ? const AppIcon(Icons.star_rounded, size: 18)
            : null,
        label: Text(name),
        selected: id == viewed,
        onSelected: (_) => onPick(id),
      ),
    );
    // As a tab the page has no Scaffold of its own for the chips to sit on.
    return Material(
      type: MaterialType.transparency,
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: [
            chip(null, tr('Monthly')),
            for (final b in budgets) chip(b.id, b.name),
            ActionChip(
              key: const Key('newMultiBudget'),
              avatar: const AppIcon(Icons.add_rounded, size: 18),
              label: const Tr('New budget'),
              onPressed: onNew,
            ),
          ],
        ),
      ),
    );
  }
}

/// What being the main budget means for the one on screen, and the button
/// that makes it that. Nothing while Monthly is the only budget.
class MainBudgetNote extends ConsumerWidget {
  const MainBudgetNote({required this.viewed, super.key});

  /// Null for Monthly.
  final MultiBudgetRow? viewed;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final all = ref.watch(multiBudgetsProvider).valueOrNull ?? const [];
    if (all.isEmpty) return const SizedBox.shrink();
    final picked = ref.watch(settingsProvider).valueOrNull?.mainBudgetId;
    final main = all
        .where((b) => b.budget.id == picked)
        .map((b) => b.budget)
        .firstOrNull;
    final now = DateTime.now();
    final waiting = main != null && !main.runsDuring(now, now);
    final isMain = viewed?.id == main?.id;

    String text() {
      if (main != null && waiting && (isMain || viewed == null)) {
        final day = DateFormat('d MMM yyyy').format;
        return main.dateWindow.start.isAfter(now)
            ? tr('{0} is your main budget from {1}. Until then, Monthly '
                'stands in.', [main.name, day(main.dateWindow.start)])
            : tr('{0} ended on {1}, so Monthly stands in as your main budget.', [
                main.name,
                day(main.dateWindow.end),
              ]);
      }
      if (isMain) {
        return tr('Your main budget: the one on your dashboard, and the one '
            'that alerts you.');
      }
      if (viewed == null || viewed!.alertLevelsPct.isEmpty) {
        return tr("Not your main budget, so it doesn't alert you.");
      }
      return tr('Not your main budget. It still alerts you at {0}.', [
        viewed!.alertLevelsPct.map((l) => '$l%').join(', '),
      ]);
    }

    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(
        children: [
          Expanded(
            child: Text(
              text(),
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
          if (!isMain)
            TextButton(
              key: const Key('makeMainBudget'),
              onPressed: () =>
                  ref.read(dbProvider).setMainBudget(viewed?.id),
              child: const Tr('Make main'),
            ),
        ],
      ),
    );
  }
}

/// A budget the user made, in the card Monthly has.
class OwnBudgetSummary extends ConsumerWidget {
  const OwnBudgetSummary(this.progress, {super.key});

  final MultiBudgetProgress progress;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = progress;
    final b = p.budget;
    final month = ref.watch(selectedMonthProvider);
    final startDay = ref.watch(budgetStartDayProvider);
    final theme = Theme.of(context);
    return BudgetSummaryCard(
      label: b.hasDates && !b.renewsMonthly
          ? multiBudgetDatesLabel(p.window.start, p.window.end)
          : DateFormat('MMMM yyyy').format(
              b.hasDates
                  ? budgetPeriodAnchorFor(p.window.start, startDay)
                  : month,
            ),
      sub: b.renewsMonthly
          ? multiBudgetDatesLabel(b.startDate!, b.endDate!)
          : !b.hasDates && startDay != 1
          ? budgetPeriodRangeLabel(month, startDay)
          : null,
      budgeted: b.amount,
      spent: p.spent,
      below: Padding(
        padding: const EdgeInsets.only(top: 12),
        child: Row(
          children: [
            Expanded(
              child: Text(
                b.note ?? '',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ),
            const SizedBox(width: 8),
            OutlinedButton.icon(
              key: const Key('editMultiBudget'),
              onPressed: () => _edit(b.id),
              icon: const AppIcon(Icons.edit_outlined, size: 18),
              label: const Tr('Edit budget'),
            ),
          ],
        ),
      ),
    );
  }
}

void _edit(int id) => appRouter.push('/more/budgets/multi/$id/edit');

/// The categories of a budget the user made, each against its own limit,
/// then every transaction it counted.
class OwnBudgetLines extends ConsumerWidget {
  const OwnBudgetLines(this.progress, {super.key});

  final MultiBudgetProgress progress;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final id = progress.budget.id;
    final txs = ref.watch(multiBudgetTransactionsProvider(id));
    final accounts = ref.watch(allAccountMapProvider);
    Widget empty(String text) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 24),
      child: Text(
        text,
        textAlign: TextAlign.center,
        style: theme.textTheme.bodyMedium?.copyWith(color: cs.onSurfaceVariant),
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (progress.lines.isEmpty) empty(tr('No categories picked')),
        for (final l in progress.lines)
          _OwnBudgetTile(line: l, onTap: () => _edit(id)),
        const SizedBox(height: 8),
        Tr(
          'Transactions',
          style: theme.textTheme.titleSmall?.copyWith(
            color: cs.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 12),
        if (txs.isEmpty) empty(tr('Nothing spent in these categories yet.')),
        for (final t in txs)
          BudgetTxRow(entry: t, accountName: accounts[t.tx.accountId]?.name),
        const SizedBox(height: 8),
      ],
    );
  }
}

class _OwnBudgetTile extends StatelessWidget {
  const _OwnBudgetTile({required this.line, required this.onTap});

  final MultiBudgetLine line;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final (:category, :limit, :spent) = line;
    final fraction = limit == null || !spent.isPositive
        ? 0.0
        : spent.paise / limit.paise;
    final over = fraction > 1.0;
    final color = Color(category.colorValue);
    return AppCard(
      margin: const EdgeInsets.only(bottom: 12),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(24),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: color.withValues(alpha: 0.15),
                  shape: BoxShape.circle,
                ),
                child: IconWell.forKey(
                  category.iconKey,
                  color: color,
                  size: 22,
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            category.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.titleMedium,
                          ),
                        ),
                        if (limit != null) ...[
                          const SizedBox(width: 8),
                          Text(
                            '${(fraction * 100).round()}%',
                            style: theme.textTheme.labelLarge?.copyWith(
                              fontWeight: FontWeight.w700,
                              color: over
                                  ? AppColors.expense
                                  : cs.onSurfaceVariant,
                              fontFeatures: kTabularFigures,
                            ),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text(
                      limit == null
                          ? tr('{0} spent, no limit of its own', [
                              MoneyFormat.symbol(spent),
                            ])
                          : tr('{0} of {1}', [
                              MoneyFormat.symbol(spent),
                              MoneyFormat.symbol(limit),
                            ]),
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: cs.onSurfaceVariant,
                      ),
                    ),
                    if (limit != null) ...[
                      const SizedBox(height: 8),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(6),
                        child: LinearProgressIndicator(
                          value: fraction.clamp(0.0, 1.0),
                          minHeight: 8,
                          backgroundColor: cs.surfaceContainerHighest,
                          color: over ? AppColors.expense : color,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
