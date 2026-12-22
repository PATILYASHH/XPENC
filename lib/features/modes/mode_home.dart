import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/money.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/bar_page_transition.dart';
import '../../core/widgets/app_surfaces.dart';
import '../../core/widgets/money_text.dart';
import '../../core/widgets/nav_bar_inset.dart';
import '../../data/database.dart';
import '../../data/mode_providers.dart';
import '../../data/providers.dart';
import '../persons/person_avatar.dart';
import 'mode_widgets.dart';
import '../../core/l10n/l10n.dart';

/// The Dashboard while a mode (a trip) is the focus — nothing but the mode,
/// organised around its money: what's left to spend first, then today and
/// the daily allowance, its limits, its accounts, its people, the costs
/// still to pay and the latest spends. "Full app" in the mode bar brings
/// the everyday Dashboard back.
class ModeHome extends ConsumerWidget {
  const ModeHome({required this.mode, super.key});

  final ModeRow mode;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final txs = ref.watch(modeTransactionsProvider(mode.id));
    final limits = ref.watch(modeCategoryLimitsProvider(mode.id));
    final accounts = ref.watch(modeAccountBalancesProvider(mode.id));
    final people = ref.watch(modePeopleProvider(mode.id));
    final planned = ref.watch(modePlannedCostsProvider(mode.id));

    return Scaffold(
      body: CustomScrollView(
        slivers: [
          const TopBarInsetSliver(),
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
            sliver: SliverList.list(
              children: [
                ModeLeftToSpendCard(mode: mode),
                const SizedBox(height: 12),
                _TodayRow(mode: mode),
                if (limits.isNotEmpty) ...[
                  modeSectionLabel(theme, 'LIMITS'),
                  ModeLimitsCard(lines: limits),
                ] else
                  _WhereItWent(mode: mode),
                if (accounts.isNotEmpty) ...[
                  modeSectionLabel(theme, 'ACCOUNTS'),
                  ModeAccountsCard(balances: accounts),
                ],
                if (people.isNotEmpty) ...[
                  modeSectionLabel(theme, tr('PEOPLE')),
                  _PeopleCard(mode: mode, people: people),
                  const SizedBox(height: 10),
                  _PeopleActions(mode: mode),
                ],
                if (planned.isNotEmpty) ...[
                  modeSectionLabel(theme, 'PLANNED'),
                  ModePlannedCostsCard(mode: mode, costs: planned),
                ],
                modeSectionLabel(theme, 'LATEST'),
                if (txs.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 24),
                    child: Text(
                      tr('Tap ➕ — everything you add joins {0}.', [mode.name]),
                      textAlign: TextAlign.center,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  )
                else ...[
                  for (final t in txs.take(8)) ModeTxRow(t),
                  if (txs.length > 8)
                    TextButton(
                      onPressed: () => context.push('/mode/${mode.id}'),
                      child: Text(tr('All {0} transactions', [txs.length])),
                    ),
                ],
              ],
            ),
          ),
          const NavBarInsetSliver(),
        ],
      ),
    );
  }
}

/// Today's spend (against the daily limit if any) and the per-day
/// allowance that keeps the mode in budget until its end date.
class _TodayRow extends ConsumerWidget {
  const _TodayRow({required this.mode});

  final ModeRow mode;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final b = ref.watch(modeBudgetProvider(mode.id));
    final daily = mode.dailyLimit;
    final overToday = daily != null && b.today.paise > daily.paise;
    final day = modeDayNumber(mode, DateTime.now());
    return Row(
      children: [
        Expanded(
          child: _Stat(
            label: daily == null
                ? tr('Today')
                : tr('Today of {0}', [_s(daily)]),
            value: _s(b.today),
            warn: overToday,
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: b.perDayLeft != null
              ? _Stat(
                  label: b.daysLeft == 1
                      ? tr('For the last day')
                      : tr('Per day · {0} days', [b.daysLeft]),
                  value: _s(b.perDayLeft!),
                  warn: b.perDayLeft!.isNegative,
                )
              : _Stat(
                  label: tr('Per day so far'),
                  value: _s(
                    Money(
                      b.spent.paise ~/ modeDaysElapsed(mode, DateTime.now()),
                    ),
                  ),
                ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: _Stat(
            label: b.daysLeft != null ? tr('Days left') : tr('Day'),
            value: '${b.daysLeft ?? day ?? '—'}',
          ),
        ),
      ],
    );
  }

  static String _s(Money m) => MoneyFormat.compact(m);
}

class _Stat extends StatelessWidget {
  const _Stat({required this.label, required this.value, this.warn = false});

  final String label;
  final String value;
  final bool warn;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return AppCard(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.labelSmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 4),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(
                value,
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                  color: warn ? AppColors.expense : null,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _WhereItWent extends ConsumerWidget {
  const _WhereItWent({required this.mode});

  final ModeRow mode;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final summary = ref.watch(modeSummaryProvider(mode.id));
    final categories = ref.watch(categoryMapProvider);
    final byCategory = summary.byCategory.entries.toList()
      ..sort((a, b) => b.value.paise.compareTo(a.value.paise));
    if (byCategory.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        modeSectionLabel(theme, tr('WHERE IT WENT')),
        AppCard(
          margin: EdgeInsets.zero,
          clipBehavior: Clip.antiAlias,
          child: Column(
            children: [
              for (final (i, e) in byCategory.take(5).indexed) ...[
                if (i > 0) Divider(height: 1, indent: 60),
                ModeShareRow(
                  iconKey: categories[e.key]?.iconKey ?? 'other',
                  colorValue:
                      categories[e.key]?.colorValue ??
                      theme.colorScheme.onSurfaceVariant.toARGB32(),
                  label: categories[e.key]?.name ?? tr('Uncategorised'),
                  amount: e.value,
                  total: summary.spent,
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

/// The mode's people and their trip-only balances.
class _PeopleCard extends ConsumerWidget {
  const _PeopleCard({required this.mode, required this.people});

  final ModeRow mode;
  final List<PersonRow> people;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final balances = ref.watch(tripBalancesProvider(mode.id));
    return AppCard(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          for (final (i, p) in people.indexed) ...[
            if (i > 0) Divider(height: 1, indent: 60),
            Builder(
              builder: (context) {
                final bal = balances[p.id] ?? const Money.zero();
                return AppListTile(
                  onTap: () => pushZoom(context, '/person/${p.id}'),
                  leading: PersonAvatar(
                    name: p.name,
                    photoPath: p.photoPath,
                    radius: 18,
                    glow: false,
                  ),
                  title: Text(
                    p.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  subtitle: Text(
                    bal.isZero
                        ? tr('Even on this trip')
                        : bal.isPositive
                        ? tr('Owes you')
                        : tr('You owe'),
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: cs.onSurfaceVariant,
                    ),
                  ),
                  trailing: bal.isZero
                      ? null
                      : MoneyText(
                          bal.abs,
                          color: bal.isPositive
                              ? AppColors.income
                              : AppColors.expense,
                          style: theme.textTheme.titleSmall?.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                );
              },
            ),
          ],
        ],
      ),
    );
  }
}

/// Split a bill with the trip's people, or see who paid what and settle up.
class _PeopleActions extends StatelessWidget {
  const _PeopleActions({required this.mode});

  final ModeRow mode;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Expanded(
        child: FilledButton.tonalIcon(
          onPressed: () => context.push('/group/${mode.groupId}/add-expense'),
          icon: const AppIcon(Icons.call_split_rounded),
          label: const Tr('Split a bill'),
        ),
      ),
      const SizedBox(width: 10),
      Expanded(
        child: FilledButton.tonalIcon(
          onPressed: () => context.push('/mode/${mode.id}/people'),
          icon: const AppIcon(Icons.handshake_outlined),
          label: const Tr('Settle up'),
        ),
      ),
    ],
  );
}
