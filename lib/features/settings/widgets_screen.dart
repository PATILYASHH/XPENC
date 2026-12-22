import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/home_widget/home_widget_service.dart';
import '../../core/widgets/app_surfaces.dart';
import '../../data/providers.dart';
import '../../core/l10n/l10n.dart';

/// Home-screen widgets — eight presets, not a from-scratch designer (Android's
/// RemoteViews format has hard limits on what a widget can even be: no
/// free-form layouts, no real text entry, so "design your own" here means
/// "pick one of these", not a canvas). Each card can prompt the launcher to
/// pin it directly; where that isn't supported, the fallback is the
/// system's own "long-press home screen → Widgets" picker.
class WidgetsScreen extends ConsumerWidget {
  const WidgetsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final canPin = ref.watch(_canRequestPinProvider).valueOrNull ?? false;

    return Scaffold(
      appBar: AppTopBar(title: const Tr('Widgets')),
      body: ListView(
        // Explicit padding drops ListView's nav-bar inset; re-add it (#137).
        padding: EdgeInsets.fromLTRB(
          20,
          12,
          20,
          32 + MediaQuery.of(context).padding.bottom,
        ),
        children: [
          _IntroCard(canPin: canPin),
          const SizedBox(height: 20),
          _WidgetCard(
            widget: HomeScreenWidget.balance,
            icon: Icons.account_balance_wallet_outlined,
            title: tr('Balance'),
            description: tr(
              'Your total balance, plus "+ Money out" / "+ Money in" '
              'shortcuts.',
            ),
            canPin: canPin,
          ),
          const SizedBox(height: 12),
          _WidgetCard(
            widget: HomeScreenWidget.budgets,
            icon: Icons.pie_chart_outline_rounded,
            title: tr('Budgets'),
            description: tr(
              'Your top budgets, closest to their limit first — up to '
              '{0}.',
              [HomeWidgetService.maxBudgetLines],
            ),
            canPin: canPin,
          ),
          const SizedBox(height: 12),
          _WidgetCard(
            widget: HomeScreenWidget.quickAdd,
            icon: Icons.flash_on_outlined,
            title: tr('Quick Add'),
            description: tr(
              '"+ Money out" / "+ Money in", enlarged, plus Type it and '
              'Voice — the whole entry in one line, typed or said.',
            ),
            canPin: canPin,
          ),
          const SizedBox(height: 12),
          _WidgetCard(
            widget: HomeScreenWidget.monthSummary,
            icon: Icons.calendar_month_outlined,
            title: tr('This Month'),
            description: tr(
              "This month's money in and out totals, side by side.",
            ),
            canPin: canPin,
          ),
          const SizedBox(height: 12),
          _WidgetCard(
            widget: HomeScreenWidget.budgetRing,
            icon: Icons.donut_large_rounded,
            title: tr('Budget ring'),
            description: tr(
              'Every budget as one arc of a ring, filled as far as it\'s '
              'spent, with what you\'ve spent of your budgets in the middle.',
            ),
            canPin: canPin,
          ),
          const SizedBox(height: 12),
          _WidgetCard(
            widget: HomeScreenWidget.budgetRings,
            icon: Icons.track_changes_rounded,
            title: tr('Budget rings'),
            description: tr(
              'Your top three budgets as rings inside each other, each '
              'closing as you spend.',
            ),
            canPin: canPin,
          ),
          const SizedBox(height: 12),
          _WidgetCard(
            widget: HomeScreenWidget.goals,
            icon: Icons.savings_outlined,
            title: tr('Goals'),
            description: tr(
              "What you've saved toward each goal, most funded first — up "
              'to {0}.',
              [HomeWidgetService.maxProgressLines],
            ),
            canPin: canPin,
          ),
          const SizedBox(height: 12),
          _WidgetCard(
            widget: HomeScreenWidget.loans,
            icon: Icons.request_quote_outlined,
            title: tr('Loans'),
            description: tr(
              "What's left on each loan, and a bar for how much is paid "
              'off — up to {0}.',
              [HomeWidgetService.maxProgressLines],
            ),
            canPin: canPin,
          ),
        ],
      ),
    );
  }
}

final _canRequestPinProvider = FutureProvider<bool>(
  (ref) => ref.read(homeWidgetServiceProvider).canRequestPin(),
);

class _IntroCard extends StatelessWidget {
  const _IntroCard({required this.canPin});

  final bool canPin;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    return AppCard(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            AppIcon(Icons.widgets_outlined, color: cs.onSurfaceVariant),
            const SizedBox(width: 14),
            Expanded(
              child: Text(
                canPin
                    ? tr(
                        'Tap "Add to home screen" on any of these, or add '
                        'them the usual way: long-press your home screen '
                        '→ Widgets → XPENC.',
                      )
                    : tr(
                        'Add any of these the usual way: long-press your '
                        'home screen → Widgets → XPENC — your launcher '
                        "doesn't support adding widgets from inside an "
                        'app.',
                      ),
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: cs.onSurfaceVariant,
                  height: 1.4,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _WidgetCard extends ConsumerWidget {
  const _WidgetCard({
    required this.widget,
    required this.icon,
    required this.title,
    required this.description,
    required this.canPin,
  });

  final HomeScreenWidget widget;
  final IconData icon;
  final String title;
  final String description;
  final bool canPin;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    return AppCard(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    color: cs.surfaceContainerHighest,
                    shape: BoxShape.circle,
                  ),
                  child: AppIcon(icon, color: cs.onSurface, size: 22),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Text(
                    title,
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Text(
              description,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: cs.onSurfaceVariant,
                height: 1.4,
              ),
            ),
            if (canPin) ...[
              const SizedBox(height: 16),
              FilledButton.tonal(
                onPressed: () =>
                    ref.read(homeWidgetServiceProvider).requestPin(widget),
                child: const Tr('Add to home screen'),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
