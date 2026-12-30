import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../core/l10n/l10n.dart';
import '../../core/money.dart';
import '../../core/routing/app_router.dart' show appRouter;
import '../../core/theme/app_colors.dart';
import '../../core/widgets/app_surfaces.dart';
import '../../core/widgets/custom_icon_badge.dart';
import '../../data/multi_budgets_db.dart';
import '../../data/providers.dart';

/// "24 Dec 2026 – 2 Jan 2027".
String multiBudgetDatesLabel(DateTime start, DateTime end) {
  final last = DateFormat('d MMM yyyy').format(end);
  final first = DateFormat(
    start.year == end.year ? 'd MMM' : 'd MMM yyyy',
  ).format(start);
  return '$first – $last';
}

/// The Budgets list's own-name budgets, each over several categories
/// (GitHub #229), and the button that makes one.
class MultiBudgetSection extends ConsumerWidget {
  const MultiBudgetSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final budgets = ref.watch(multiBudgetProgressProvider);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Tr(
                'Your own budgets',
                style: theme.textTheme.titleSmall?.copyWith(
                  color: cs.onSurfaceVariant,
                ),
              ),
            ),
            TextButton.icon(
              key: const Key('newMultiBudget'),
              onPressed: () => appRouter.push('/more/budgets/multi/new'),
              icon: const AppIcon(Icons.add_rounded, size: 18),
              label: const Tr('New budget'),
            ),
          ],
        ),
        const SizedBox(height: 4),
        if (budgets.isEmpty)
          Tr(
            'Make a separate budget, like 2027 or Home. It starts empty, '
            'and the category budgets below stay as they are.',
            style: theme.textTheme.bodySmall?.copyWith(
              color: cs.onSurfaceVariant,
            ),
          )
        else
          for (final p in budgets) _MultiBudgetTile(progress: p),
      ],
    );
  }
}

class _MultiBudgetTile extends StatelessWidget {
  const _MultiBudgetTile({required this.progress});

  final MultiBudgetProgress progress;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final p = progress;
    final b = p.budget;
    final color = Color(b.colorValue);
    final muted = theme.textTheme.bodySmall?.copyWith(
      color: cs.onSurfaceVariant,
    );
    return AppCard(
      margin: const EdgeInsets.only(bottom: 12),
      child: InkWell(
        borderRadius: BorderRadius.circular(24),
        onTap: () => appRouter.push('/more/budgets/multi/${b.id}'),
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
                child: IconWell.forKey(b.iconKey, color: color, size: 22),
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
                            b.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.titleMedium,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          '${(p.fraction * 100).round()}%',
                          style: theme.textTheme.labelLarge?.copyWith(
                            fontWeight: FontWeight.w700,
                            color: p.overspent
                                ? AppColors.expense
                                : cs.onSurfaceVariant,
                            fontFeatures: kTabularFigures,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      p.categories.isEmpty
                          ? tr('No categories picked')
                          : p.categories.map((c) => c.name).join(', '),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: muted,
                    ),
                    if (b.hasDates)
                      Text(
                        multiBudgetDatesLabel(p.window.start, p.window.end),
                        style: muted,
                      ),
                    const SizedBox(height: 4),
                    Text(
                      tr('{0} of {1}', [
                        MoneyFormat.symbol(p.spent),
                        MoneyFormat.symbol(b.amount),
                      ]),
                      style: muted,
                    ),
                    const SizedBox(height: 8),
                    MultiBudgetBar(progress: p),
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

class MultiBudgetBar extends StatelessWidget {
  const MultiBudgetBar({required this.progress, super.key});

  final MultiBudgetProgress progress;

  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(6),
    child: LinearProgressIndicator(
      value: progress.fraction.clamp(0.0, 1.0),
      minHeight: 8,
      backgroundColor: Theme.of(context).colorScheme.surfaceContainerHighest,
      color: progress.overspent
          ? AppColors.expense
          : progress.nearingLimit
          ? Colors.amber
          : Color(progress.budget.colorValue),
    ),
  );
}
