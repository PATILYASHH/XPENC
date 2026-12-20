import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../core/budget_cycle.dart';
import '../../core/money.dart';
import '../../core/security/nct.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/bar_page_transition.dart';
import '../../core/widgets/app_surfaces.dart';
import '../../core/widgets/money_text.dart';
import '../../data/providers.dart';
import 'budgets_screen.dart' show BudgetEditSheet;
import '../../core/widgets/nav_bar_inset.dart';
import '../../core/l10n/l10n.dart';

/// One category's budget: this period's transactions (a parent's page rolls
/// up its children's, same as the summary tile that links here), with a
/// shortcut to the same set/edit sheet the Budgets list already uses.
class BudgetDetailScreen extends ConsumerWidget {
  const BudgetDetailScreen({required this.categoryId, super.key});

  final int categoryId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final category = ref.watch(categoryMapProvider)[categoryId];
    if (category == null) {
      return Scaffold(
        appBar: AppTopBar(title: const Tr('Budget')),
        body: const Center(child: Tr('Category not found')),
      );
    }

    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final catColor = Color(category.colorValue);
    final month = ref.watch(selectedMonthProvider);
    final periodLabel = DateFormat('MMMM yyyy').format(month);
    final startDay = ref.watch(budgetStartDayProvider);

    final progress = ref
        .watch(budgetProgressProvider)
        .where((p) => p.category.id == categoryId)
        .firstOrNull;
    final rtaOn = ref.watch(rtaEnabledProvider);
    final fundingState = rtaOn
        ? ref.watch(categoryFundingStateProvider(categoryId))
        : null;
    final txs = ref.watch(categoryTransactionsProvider(categoryId));
    final accounts = ref.watch(allAccountMapProvider);

    return Scaffold(
      appBar: AppTopBar(
        title: Text(category.name),
        actions: [
          // Every month, not just this one (GitHub #169).
          IconButton(
            icon: const AppIcon(Icons.history_rounded),
            tooltip: tr('History'),
            onPressed: () => context.push('/more/categories/$categoryId'),
          ),
          IconButton(
            icon: const AppIcon(Icons.picture_as_pdf_outlined),
            tooltip: tr('Download statement'),
            onPressed: () => _downloadStatement(context, ref, month),
          ),
          IconButton(
            icon: const AppIcon(Icons.edit_outlined),
            tooltip: progress == null ? tr('Set budget') : tr('Edit budget'),
            onPressed: () => showAppSheet<void>(
              context: context,
              isScrollControlled: true,
              builder: (_) =>
                  BudgetEditSheet(category: category, existing: progress),
            ),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 32).plusNavBar(context),
        children: [
          _SummaryCard(
            color: catColor,
            periodLabel: periodLabel,
            periodRangeLabel: startDay == 1
                ? null
                : budgetPeriodRangeLabel(month, startDay),
            progress: progress,
            rtaOn: rtaOn,
            fundingState: fundingState,
          ),
          const SizedBox(height: 24),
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
              child: Text(
                tr('No transactions in {0}.', [periodLabel]),
                textAlign: TextAlign.center,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: cs.onSurfaceVariant,
                ),
              ),
            )
          else
            for (final ct in txs)
              BudgetTxRow(entry: ct, accountName: accounts[ct.tx.accountId]?.name),
        ],
      ),
    );
  }

  Future<void> _downloadStatement(
    BuildContext context,
    WidgetRef ref,
    DateTime month,
  ) async {
    final messenger = ScaffoldMessenger.of(context);
    final service = ref.read(backupServiceProvider);
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(const SnackBar(content: Tr('Generating statement...')));
    try {
      final file = await service.writeCategoryStatementPdf(
        categoryId: categoryId,
        month: month,
        startDay: ref.read(budgetStartDayProvider),
      );
      await service.share(file, subject: tr('Budget statement'));
      if (!context.mounted) return;
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(tr('Exported {0}', [file.name]))));
    } catch (e) {
      if (!context.mounted) return;
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(content: Text(tr("Couldn't generate statement: {0}", [e]))),
        );
    }
  }
}

class _SummaryCard extends StatelessWidget {
  const _SummaryCard({
    required this.color,
    required this.periodLabel,
    this.periodRangeLabel,
    required this.progress,
    required this.rtaOn,
    required this.fundingState,
  });

  final Color color;
  final String periodLabel;

  /// The exact date range, e.g. "15 Sep – 14 Oct" — only passed once a
  /// payday-anchored cycle is on; null keeps this card exactly as it was.
  final String? periodRangeLabel;
  final BudgetProgress? progress;
  final bool rtaOn;
  final CategoryFundingState? fundingState;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final p = progress;

    return AppCard(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              periodLabel,
              style: theme.textTheme.labelLarge?.copyWith(
                color: cs.onSurfaceVariant,
              ),
            ),
            if (periodRangeLabel != null)
              Text(
                periodRangeLabel!,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: cs.onSurfaceVariant,
                ),
              ),
            const SizedBox(height: 16),
            if (p == null)
              Tr(
                'No budget set for this category yet — tap the edit icon '
                'above to set one.',
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: cs.onSurfaceVariant,
                ),
              )
            else ...[
              Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Expanded(child: _stat(context, tr('Spent'), p.spent)),
                  Expanded(
                    child: _stat(
                      context,
                      tr('Budgeted'),
                      p.effectiveAmount,
                      alignEnd: true,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: LinearProgressIndicator(
                  value: p.fraction.clamp(0.0, 1.0),
                  minHeight: 10,
                  backgroundColor: cs.surfaceContainerHighest,
                  color: !rtaOn
                      ? (p.overspent ? AppColors.expense : color)
                      : switch (fundingState) {
                          CategoryFundingState.overspent => AppColors.expense,
                          CategoryFundingState.funded => AppColors.income,
                          CategoryFundingState.underfunded => Colors.amber,
                          null => color,
                        },
                ),
              ),
              const SizedBox(height: 12),
              Text(
                p.overspent
                    ? tr('{0} over budget', [MoneyFormat.symbol((p.effectiveAmount - p.spent).abs)])
                    : tr('{0} left to spend', [MoneyFormat.symbol(p.effectiveAmount - p.spent)]),
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: p.overspent ? AppColors.expense : cs.onSurfaceVariant,
                ),
              ),
              if (p.budget.note != null && p.budget.note!.isNotEmpty) ...[
                const SizedBox(height: 12),
                Text(
                  p.budget.note!,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: cs.onSurfaceVariant,
                  ),
                ),
              ],
            ],
          ],
        ),
      ),
    );
  }

  Widget _stat(
    BuildContext context,
    String label,
    Money amount, {
    bool alignEnd = false,
  }) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: alignEnd
          ? CrossAxisAlignment.end
          : CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 4),
        MoneyText(
          amount,
          style: theme.textTheme.titleLarge?.copyWith(
            fontWeight: FontWeight.w700,
          ),
        ),
      ],
    );
  }
}

/// One line of what a budget counted, on either kind of budget's page.
class BudgetTxRow extends StatelessWidget {
  const BudgetTxRow({required this.entry, required this.accountName, super.key});

  final CategoryTx entry;
  final String? accountName;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tx = entry.tx;
    final iconColor = txIconColor(tx.type, AppColors.expense);
    final note = tx.note?.trim();
    final title = (note != null && note.isNotEmpty)
        ? note
        : (tx.payee ?? tr('Money out'));
    final dateStr = DateFormat('d MMM').format(tx.date);
    final subtitle = [
      dateStr,
      ?accountName,
      if (entry.isSplit) 'split',
    ].join(' · ');

    return NctVeil(
      active: tx.isNct,
      child: AppListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
        leading: CircleAvatar(
          backgroundColor: iconColor.withValues(alpha: 0.14),
          foregroundColor: iconColor,
          child: const AppIcon(Icons.north_east_rounded, size: 20),
        ),
        title: Text(
          title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: theme.textTheme.bodyLarge?.copyWith(
            fontWeight: FontWeight.w500,
          ),
        ),
        subtitle: Text(
          subtitle,
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
        trailing: MoneyText(
          -entry.amount,
          signed: true,
          color: AppColors.expense,
          style: theme.textTheme.titleMedium?.copyWith(
            fontWeight: FontWeight.w600,
          ),
        ),
        onTap: () => pushZoom(context, '/transaction/${tx.id}'),
      ),
    );
  }
}
