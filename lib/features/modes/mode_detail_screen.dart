import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/money.dart';
import '../../core/theme/bar_page_transition.dart';
import '../../core/widgets/app_surfaces.dart';
import '../../core/widgets/money_text.dart';
import '../../core/widgets/nav_bar_inset.dart';
import '../../data/database.dart';
import '../../data/mode_providers.dart';
import '../../data/modes_db.dart';
import '../../data/providers.dart';
import '../../data/tables.dart';
import '../persons/person_avatar.dart';
import '../share/share_flows.dart';
import 'mode_export.dart';
import 'mode_balances.dart';
import 'mode_saving.dart';
import 'mode_summary_screen.dart' show buildModeShare;
import 'mode_widgets.dart';
import '../../core/l10n/l10n.dart';

/// A mode's own page (`/mode/:id`): the whole story of a trip — what it
/// came to, where it went, and every transaction in it. The one line a mode
/// becomes in the everyday app opens here.
class ModeDetailScreen extends ConsumerWidget {
  const ModeDetailScreen({required this.modeId, super.key});

  final int modeId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final modesAsync = ref.watch(modesProvider);
    final mode = ref.watch(modeMapProvider)[modeId];
    if (mode == null) {
      return Scaffold(
        appBar: AppTopBar(title: const Tr('Mode')),
        body: Center(
          child: modesAsync.isLoading
              ? const CircularProgressIndicator()
              : const Tr('This mode no longer exists'),
        ),
      );
    }

    final summary = ref.watch(modeSummaryProvider(modeId));
    final txs = ref.watch(modeTransactionsProvider(modeId));
    final categories = ref.watch(categoryMapProvider);
    final accounts = ref.watch(allAccountMapProvider);
    final people = ref.watch(modePeopleProvider(modeId));
    final picked = ref.watch(modeAccountBalancesProvider(modeId));
    final balances = ref.watch(tripBalancesProvider(modeId));
    final group = mode.groupId == null
        ? null
        : ref.watch(allGroupsMapProvider)[mode.groupId];
    final byCategory = summary.byCategory.entries.toList()
      ..sort((a, b) => b.value.paise.compareTo(a.value.paise));
    final byAccount = summary.byAccount.entries.toList()
      ..sort((a, b) => b.value.paise.compareTo(a.value.paise));

    return Scaffold(
      appBar: AppTopBar(
        title: Text(mode.name),
        actions: [
          IconButton(
            icon: const AppIcon(Icons.edit_outlined),
            tooltip: tr('Edit'),
            onPressed: () => context.push('/mode/${mode.id}/edit'),
          ),
          PopupMenuButton<String>(
            onSelected: (v) {
              if (v == 'complete') completeModeWithConfirm(context, ref, mode);
              if (v == 'summary') context.push('/mode/${mode.id}/summary');
              if (v == 'people') context.push('/mode/${mode.id}/people');
              if (v == 'csv') exportModeCsv(context, ref, mode);
              if (v == 'delete') _delete(context, ref, mode);
            },
            itemBuilder: (_) => [
              // Any trip that isn't over, even one dated ahead.
              if (mode.status != ModeStatus.ended)
                const PopupMenuItem(value: 'complete', child: Tr('Complete')),
              const PopupMenuItem(
                value: 'summary',
                child: Tr('Summary & share'),
              ),
              const PopupMenuItem(
                value: 'people',
                child: Tr('People & settle up'),
              ),
              const PopupMenuItem(value: 'csv', child: Tr('Export as CSV')),
              const PopupMenuItem(value: 'delete', child: Tr('Delete mode')),
            ],
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 32).plusNavBar(context),
        children: [
          _Header(mode: mode),
          const SizedBox(height: 12),
          _Actions(mode: mode),
          if (ModeSavingCard.shows(ref, mode)) ...[
            const SizedBox(height: 12),
            ModeSavingCard(mode: mode),
          ],
          const SizedBox(height: 12),
          ModeSpendCard(
            mode: mode,
            summary: summary,
            currencyNote: mode.currencyCode,
          ),
          // Nothing before and after to compare until it starts.
          if (mode.status == ModeStatus.planned && picked.isNotEmpty) ...[
            modeSectionLabel(theme, tr('ACCOUNTS')),
            ModeAccountsCard(balances: picked),
          ],
          ModeBalancesCard(mode: mode),
          if (ModeDailyBars.buckets(txs).length > 1) ...[
            modeSectionLabel(theme, tr('DAY BY DAY')),
            ModeDailyBars(txs: txs, color: Color(mode.colorValue)),
          ],
          if (byCategory.isNotEmpty) ...[
            modeSectionLabel(theme, tr('BY CATEGORY')),
            AppCard(
              margin: EdgeInsets.zero,
              clipBehavior: Clip.antiAlias,
              child: Column(
                children: [
                  for (final (i, e) in byCategory.indexed) ...[
                    if (i > 0) Divider(height: 1, indent: 60),
                    ModeShareRow(
                      iconKey: categories[e.key]?.iconKey ?? 'other',
                      colorValue:
                          categories[e.key]?.colorValue ??
                          theme.colorScheme.onSurfaceVariant.toARGB32(),
                      label: categories[e.key]?.name ?? tr('Uncategorised'),
                      amount: e.value,
                      total: summary.spent,
                      onTap: categories[e.key] == null
                          ? null
                          : () => context.push('/more/categories/${e.key}'),
                    ),
                  ],
                ],
              ),
            ),
          ],
          if (byAccount.length > 1) ...[
            modeSectionLabel(theme, tr('BY ACCOUNT')),
            AppCard(
              margin: EdgeInsets.zero,
              clipBehavior: Clip.antiAlias,
              child: Column(
                children: [
                  for (final (i, e) in byAccount.indexed) ...[
                    if (i > 0) Divider(height: 1, indent: 60),
                    ModeShareRow(
                      iconKey: accounts[e.key]?.iconKey ?? 'bank',
                      colorValue:
                          accounts[e.key]?.colorValue ??
                          theme.colorScheme.onSurfaceVariant.toARGB32(),
                      label: accounts[e.key]?.name ?? tr('Account'),
                      amount: e.value,
                      total: summary.spent,
                      onTap: () => pushZoom(context, '/account/${e.key}'),
                    ),
                  ],
                ],
              ),
            ),
          ],
          if (group != null) ...[
            modeSectionLabel(theme, tr('PEOPLE')),
            AppCard(
              margin: EdgeInsets.zero,
              clipBehavior: Clip.antiAlias,
              child: Column(
                children: [
                  for (final p in people)
                    AppListTile(
                      onTap: () => pushZoom(context, '/person/${p.id}'),
                      leading: PersonAvatar(
                        name: p.name,
                        photoPath: p.photoPath,
                        radius: 18,
                        glow: false,
                      ),
                      title: Text(p.name),
                      subtitle: Text(
                        (balances[p.id]?.paise ?? 0) == 0
                            ? tr('Even')
                            : balances[p.id]!.isPositive
                            ? tr('Owes you')
                            : tr('You owe'),
                      ),
                      trailing: (balances[p.id]?.paise ?? 0) == 0
                          ? null
                          : MoneyText(balances[p.id]!.abs),
                    ),
                  AppListTile(
                    leading: const AppIcon(Icons.groups_outlined),
                    title: const Tr('People & settle up'),
                    subtitle: Text(
                      tr('The trip cost all of you {0}', [
                        MoneyFormat.symbol(
                          ref.watch(modeGroupViewProvider(mode.id)).total,
                        ),
                      ]),
                    ),
                    trailing: MoneyText(
                      ref.watch(groupBalanceProvider(group.id)),
                      signed: true,
                    ),
                    onTap: () => context.push('/mode/${mode.id}/people'),
                  ),
                ],
              ),
            ),
          ],
          if (ref.watch(modePlannedCostsProvider(mode.id)).isNotEmpty) ...[
            modeSectionLabel(theme, tr('PLANNED COSTS')),
            ModePlannedCostsCard(
              mode: mode,
              costs: ref.watch(modePlannedCostsProvider(mode.id)),
            ),
          ],
          modeSectionLabel(theme, 'TRANSACTIONS'),
          if (txs.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 24),
              child: Text(
                mode.status == ModeStatus.active
                    ? tr('Everything you add now joins {0}.', [mode.name])
                    : tr('Nothing in {0} yet.', [mode.name]),
                textAlign: TextAlign.center,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            )
          else
            for (final t in txs) ModeTxRow(t),
        ],
      ),
    );
  }

  Future<void> _delete(
    BuildContext context,
    WidgetRef ref,
    ModeRow mode,
  ) async {
    final ok = await showAppDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(tr('Delete {0}?', [mode.name])),
        content: Text(
          [
            tr(
              'Its transactions stay exactly as they are — they just stop '
              'being in a mode. Its own categories are archived, its own tags '
              'become everyday tags.',
            ),
            if (mode.goalAccountId != null)
              tr(
                'What you saved for it stays in its goal, and saving '
                'automatically stops.',
              ),
          ].join('\n\n'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Tr('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Tr('Delete'),
          ),
        ],
      ),
    );
    if (ok != true || !context.mounted) return;
    final router = GoRouter.of(context);
    await ref.read(dbProvider).deleteMode(mode.id);
    if (router.canPop()) router.pop();
  }
}

/// Complete it, or — once it is — reopen it; and its report.
class _Actions extends ConsumerWidget {
  const _Actions({required this.mode});

  final ModeRow mode;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final data = buildModeShare(ref, mode);
    return Wrap(
      spacing: 8,
      runSpacing: 4,
      children: [
        if (canCompleteMode(mode, DateTime.now()))
          FilledButton.icon(
            onPressed: () => completeModeWithConfirm(context, ref, mode),
            icon: const AppIcon(Icons.check_rounded),
            label: const Tr('Complete'),
          ),
        if (data.count > 0)
          FilledButton.tonalIcon(
            onPressed: () => shareMode(context, data, format: ShareFormat.pdf),
            icon: const AppIcon(Icons.picture_as_pdf_outlined),
            label: const Tr('Share as PDF'),
          ),
        if (mode.status == ModeStatus.ended)
          OutlinedButton.icon(
            onPressed: () => startModeWithConfirm(context, ref, mode),
            icon: const AppIcon(Icons.replay_rounded),
            label: const Tr('Reopen'),
          ),
      ],
    );
  }
}

class _Header extends ConsumerWidget {
  const _Header({required this.mode});

  final ModeRow mode;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    return AppCard(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          children: [
            ModeBadge(mode, size: 48),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    mode.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    modeStatusLine(mode, DateTime.now()),
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            ModeSwitch(mode),
          ],
        ),
      ),
    );
  }
}

/// [Money] spent in the mode the way a list row says it: "−₹18,400".
String modeSpentLabel(Money spent) =>
    spent.isZero ? tr('Nothing spent') : '−${MoneyFormat.symbol(spent)}';
