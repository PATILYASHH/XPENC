import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../core/budget_cycle.dart';
import '../../core/l10n/l10n.dart';
import '../../core/money.dart';
import '../../core/theme/app_colors.dart';
import '../../core/widgets/app_surfaces.dart';
import '../../core/widgets/nav_bar_inset.dart';
import '../../data/multi_budgets_db.dart';
import '../../data/providers.dart';
import 'budget_detail_screen.dart' show BudgetTxRow;
import 'multi_budget_section.dart';

/// One budget over several categories (GitHub #229): where it stands, what
/// it covers, and every transaction it counted.
class MultiBudgetDetailScreen extends ConsumerWidget {
  const MultiBudgetDetailScreen({required this.budgetId, super.key});

  final int budgetId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = ref
        .watch(multiBudgetProgressProvider)
        .where((p) => p.budget.id == budgetId)
        .firstOrNull;
    if (p == null) {
      return Scaffold(
        appBar: AppTopBar(title: const Tr('Budget')),
        body: Center(
          child: ref.watch(multiBudgetsProvider).isLoading
              ? const CircularProgressIndicator()
              : const Tr('Budget not found'),
        ),
      );
    }
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final b = p.budget;
    final month = ref.watch(selectedMonthProvider);
    final startDay = ref.watch(budgetStartDayProvider);
    final txs = ref.watch(multiBudgetTransactionsProvider(budgetId));
    final accounts = ref.watch(allAccountMapProvider);
    final muted = theme.textTheme.bodySmall?.copyWith(
      color: cs.onSurfaceVariant,
    );
    final remaining = b.amount - p.spent;

    return Scaffold(
      appBar: AppTopBar(
        title: Text(b.name),
        actions: [
          IconButton(
            icon: const AppIcon(Icons.edit_outlined),
            tooltip: tr('Edit budget'),
            onPressed: () => context.push('/more/budgets/multi/$budgetId/edit'),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 32).plusNavBar(context),
        children: [
          AppCard(
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    b.hasDates && !b.renewsMonthly
                        ? multiBudgetDatesLabel(p.window.start, p.window.end)
                        : DateFormat('MMMM yyyy').format(
                            b.hasDates
                                ? budgetPeriodAnchorFor(
                                    p.window.start,
                                    startDay,
                                  )
                                : month,
                          ),
                    style: theme.textTheme.labelLarge?.copyWith(
                      color: cs.onSurfaceVariant,
                    ),
                  ),
                  if (b.renewsMonthly)
                    Text(
                      multiBudgetDatesLabel(b.startDate!, b.endDate!),
                      style: muted,
                    ),
                  if (!b.hasDates && startDay != 1)
                    Text(budgetPeriodRangeLabel(month, startDay), style: muted),
                  const SizedBox(height: 16),
                  Text(
                    tr('{0} of {1}', [
                      MoneyFormat.symbol(p.spent),
                      MoneyFormat.symbol(b.amount),
                    ]),
                    style: theme.textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 12),
                  MultiBudgetBar(progress: p),
                  const SizedBox(height: 12),
                  Text(
                    p.overspent
                        ? tr('{0} over budget', [
                            MoneyFormat.symbol(remaining.abs),
                          ])
                        : tr('{0} left to spend', [
                            MoneyFormat.symbol(remaining),
                          ]),
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: p.overspent
                          ? AppColors.expense
                          : cs.onSurfaceVariant,
                    ),
                  ),
                  if (b.note != null) ...[
                    const SizedBox(height: 12),
                    Text(b.note!, style: muted),
                  ],
                ],
              ),
            ),
          ),
          const SizedBox(height: 20),
          if (p.categories.isEmpty)
            Tr('No categories picked', style: muted)
          else if (p.lines.any((l) => l.limit != null))
            for (final l in p.lines) _LineTile(line: l)
          else
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final c in p.categories)
                  Chip(
                    avatar: KeyIcon(
                      c.iconKey,
                      color: Color(c.colorValue),
                      size: 18,
                    ),
                    label: Text(c.name),
                  ),
              ],
            ),
          const SizedBox(height: 20),
          Tr(
            'Transactions',
            style: theme.textTheme.titleSmall?.copyWith(
              color: cs.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 12),
          if (txs.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 24),
              child: Tr(
                'Nothing spent in these categories yet.',
                textAlign: TextAlign.center,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: cs.onSurfaceVariant,
                ),
              ),
            )
          else
            for (final t in txs)
              BudgetTxRow(entry: t, accountName: accounts[t.tx.accountId]?.name),
        ],
      ),
    );
  }
}

/// One category of a budget: what was spent of its own limit.
class _LineTile extends StatelessWidget {
  const _LineTile({required this.line});

  final MultiBudgetLine line;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final (:category, :limit, :spent) = line;
    final over = limit != null && spent > limit;
    final color = Color(category.colorValue);
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              KeyIcon(category.iconKey, color: color, size: 20),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  category.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodyLarge,
                ),
              ),
              const SizedBox(width: 8),
              Text(
                limit == null
                    ? MoneyFormat.symbol(spent)
                    : tr('{0} of {1}', [
                        MoneyFormat.symbol(spent),
                        MoneyFormat.symbol(limit),
                      ]),
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: over ? AppColors.expense : cs.onSurfaceVariant,
                  fontFeatures: kTabularFigures,
                ),
              ),
            ],
          ),
          if (limit != null) ...[
            const SizedBox(height: 6),
            ClipRRect(
              borderRadius: BorderRadius.circular(6),
              child: LinearProgressIndicator(
                value: (spent.paise / limit.paise).clamp(0.0, 1.0),
                minHeight: 6,
                backgroundColor: cs.surfaceContainerHighest,
                color: over ? AppColors.expense : color,
              ),
            ),
          ],
        ],
      ),
    );
  }
}
