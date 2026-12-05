import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../core/currency.dart';
import '../../core/layout/desktop.dart';
import '../../core/money.dart';
import '../../core/platform/platform_features.dart';
import '../../core/theme/app_colors.dart';
import '../../core/widgets/app_surfaces.dart';
import '../../core/widgets/module_shortcuts.dart';
import '../../core/widgets/money_text.dart';
import '../../data/database.dart';
import '../../data/providers.dart';
import '../../data/tables.dart';
import 'recurring_rule_sheet.dart';
import 'skip_occurrence.dart';
import '../../core/widgets/nav_bar_inset.dart';
import '../../core/l10n/l10n.dart';
import 'repeat_every.dart';

/// Auto Expenses / Auto Income — transactions that post themselves on a
/// schedule, with no confirmation step. A rule whose amount varies (e.g. a
/// salary) still posts on schedule but flags the result for review — see
/// [AppDatabase.runDueRecurringRules].
class AutoScreen extends ConsumerWidget {
  const AutoScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final rulesAsync = ref.watch(recurringRulesProvider);

    return Scaffold(
      body: CustomScrollView(
        slivers: [
          SliverAppBar(
            pinned: true,
            flexibleSpace: const GlassScrollEdge(),
            leading: navMenuLeading(context),
            automaticallyImplyLeading: impliesBackArrow(context),
            title: const Tr('Auto'),
            actions: [
              GlassActionGroup(
                children: [
                  IconButton(
                    tooltip: tr('Archived auto rules'),
                    icon: const AppIcon(Icons.inventory_2_outlined),
                    onPressed: () => context.push('/more/auto/archived'),
                  ),
                  IconButton(
                    tooltip: tr('New auto rule'),
                    icon: const AppIcon(Icons.add_rounded),
                    onPressed: () => showRecurringRuleSheet(context),
                  ),
                ],
              ),
            ],
          ),
          SliverToBoxAdapter(
            child: ModuleShortcuts([
              ModuleShortcut(
                Icons.calendar_month_outlined,
                tr('Calendar'),
                '/more/calendar',
              ),
              ModuleShortcut(
                Icons.savings_outlined,
                tr('Goals & Loans'),
                '/more/goals',
              ),
              if (PlatformFeatures.notifications)
                ModuleShortcut(
                  Icons.notifications_outlined,
                  tr('Notifications'),
                  '/more/settings/notifications',
                ),
            ]),
          ),
          rulesAsync.when(
            loading: () => const SliverToBoxAdapter(
              child: Padding(
                padding: EdgeInsets.all(48),
                child: Center(child: CircularProgressIndicator()),
              ),
            ),
            error: (_, _) => SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.all(32),
                child: Tr(
                  'Could not load your auto rules.',
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
            ),
            data: (rules) {
              if (rules.isEmpty) {
                return const SliverToBoxAdapter(child: _EmptyAuto());
              }
              final expenses = rules
                  .where(
                    (r) =>
                        r.toAccountId == null && r.kind == CategoryKind.expense,
                  )
                  .toList();
              final income = rules
                  .where(
                    (r) =>
                        r.toAccountId == null && r.kind == CategoryKind.income,
                  )
                  .toList();
              final transfers = rules
                  .where((r) => r.toAccountId != null)
                  .toList();
              return SliverList.list(
                children: [
                  if (expenses.isNotEmpty) ...[
                    _sectionHeader(theme, tr('Money out')),
                    _section(context, theme, expenses),
                  ],
                  if (income.isNotEmpty) ...[
                    _sectionHeader(theme, tr('Money in')),
                    _section(context, theme, income),
                  ],
                  if (transfers.isNotEmpty) ...[
                    _sectionHeader(theme, tr('Transfers')),
                    _section(context, theme, transfers),
                  ],
                ],
              );
            },
          ),
          const SliverToBoxAdapter(child: SizedBox(height: 32)),
        const NavBarInsetSliver(),],
      ),
    );
  }

  Widget _sectionHeader(ThemeData theme, String title) => Padding(
    padding: const EdgeInsets.fromLTRB(24, 20, 24, 10),
    child: Text(
      title.toUpperCase(),
      style: theme.textTheme.labelSmall?.copyWith(
        color: theme.colorScheme.onSurfaceVariant,
        fontWeight: FontWeight.w700,
        letterSpacing: 1.1,
      ),
    ),
  );

  /// Active rules always show. Paused ones never do (see GitHub #61) — a
  /// summary row stands in their place and opens [ArchivedAutoRulesScreen],
  /// the only place they're still visible and can be resumed from.
  Widget _section(
    BuildContext context,
    ThemeData theme,
    List<RecurringRuleRow> rules,
  ) {
    final active = rules.where((r) => r.isActive).toList();
    final pausedCount = rules.length - active.length;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20),
      child: AppCard(
        child: Column(
          children: [
            for (var i = 0; i < active.length; i++) ...[
              if (i > 0) const Divider(height: 1, indent: 20),
              _RuleTile(rule: active[i]),
            ],
            if (pausedCount > 0) ...[
              if (active.isNotEmpty) const Divider(height: 1, indent: 20),
              AppListTile(
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 4,
                ),
                leading: AppIcon(
                  Icons.pause_circle_outline,
                  color: theme.colorScheme.onSurfaceVariant,
                ),
                title: Text(
                  tr('{0} paused', [pausedCount]),
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
                trailing: const AppIcon(Icons.chevron_right_rounded),
                onTap: () => context.push('/more/auto/archived'),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// A transfer rule's icon, by where the money goes: a loan, a savings goal,
/// or another everyday account.
IconData transferRuleIcon(AccountRow? destination) =>
    switch (destination?.type) {
      AccountType.loan => Icons.account_balance_rounded,
      AccountType.goal => Icons.savings_rounded,
      _ => Icons.swap_horiz_rounded,
    };

class _EmptyAuto extends StatelessWidget {
  const _EmptyAuto();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(32, 48, 32, 24),
      child: Column(
        children: [
          AppIcon(
            Icons.autorenew_rounded,
            size: 48,
            color: theme.colorScheme.onSurfaceVariant,
          ),
          const SizedBox(height: 16),
          Tr(
            'Nothing set up yet — tap + to automate a fixed payment like '
            'rent or a subscription, money in like salary, or a fixed '
            'contribution toward a goal or loan payment.',
            textAlign: TextAlign.center,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}

/// [AutoScreen] only ever renders this for an active rule — pausing one
/// (via [_showActions]) removes it from here entirely, onto
/// [ArchivedAutoRulesScreen] (see GitHub #61).
class _RuleTile extends ConsumerWidget {
  const _RuleTile({required this.rule});

  final RecurringRuleRow rule;

  bool get _isExpense => rule.kind == CategoryKind.expense;

  bool get _isTransfer => rule.toAccountId != null;

  bool get _onPromo =>
      rule.promoAmount != null && (rule.promoOccurrencesLeft ?? 0) > 0;

  /// The paying account's own currency, or null (the parent one).
  Currency? _ruleCurrency(Map<int, AccountRow> accounts) {
    final account = accounts[rule.accountId];
    final code = account?.linkedAccountId == null
        ? account?.currencyCode
        : accounts[account!.linkedAccountId]?.currencyCode;
    return code == null ? null : currencyForCode(code);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final accounts = ref.watch(accountMapProvider);
    final destination = _isTransfer ? accounts[rule.toAccountId] : null;
    final source = _isTransfer ? accounts[rule.accountId] : null;
    final color = _isTransfer
        ? AppColors.transfer
        : (_isExpense ? AppColors.expense : AppColors.income);
    final icon = _isTransfer
        ? transferRuleIcon(destination)
        : (_isExpense ? Icons.north_east_rounded : Icons.south_west_rounded);

    return AppListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      leading: CircleAvatar(
        backgroundColor: color.withValues(alpha: 0.14),
        foregroundColor: color,
        child: AppIcon(icon),
      ),
      title: Text(
        rule.name,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: theme.textTheme.bodyLarge?.copyWith(fontWeight: FontWeight.w500),
      ),
      subtitle: Text(
        tr('{0} · Next {1}'
        '{2}'
        '{3}'
        '{4}', [_frequencyLabel(rule), DateFormat('d MMM').format(rule.nextDueDate), destination != null ? ' · ${source?.name ?? '—'} → ${destination.name}' : '', rule.isEstimate ? ' · ${tr('Estimate')}' : '', _onPromo ? ' · ${tr('Promo')} ×${rule.promoOccurrencesLeft}' : '']),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: theme.textTheme.bodySmall?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
        ),
      ),
      // A card bill (#183) pays whatever the statement says, on the day.
      trailing: rule.payCardStatement
          ? Tr(
              'Statement',
              style: theme.textTheme.titleSmall?.copyWith(
                color: color,
                fontWeight: FontWeight.w600,
              ),
            )
          : ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 110),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerRight,
                child: MoneyText(
                  _onPromo ? rule.promoAmount! : rule.amount,
                  // A rule on a $ account posts in $ (GitHub #218).
                  currency: _ruleCurrency(accounts),
                  color: color,
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ),
      onTap: () => context.push('/more/auto/rule/${rule.id}'),
      onLongPress: () => _showActions(context, ref),
    );
  }

  static String _frequencyLabel(RecurringRuleRow r) {
    final everyN = everyNLabel(r.frequency, r.repeatEvery);
    if (everyN != null) return everyN;
    switch (r.frequency) {
      case RecurringFrequency.daily:
        return tr('Daily');
      case RecurringFrequency.weekly:
        return tr('Weekly');
      case RecurringFrequency.biweekly:
        return tr('Every 2 weeks');
      case RecurringFrequency.monthly:
        return tr('Monthly on the {0}{1}', [r.dayOfMonth, _ordinalSuffix(r.dayOfMonth ?? 1)]);
      case RecurringFrequency.yearly:
        final month = DateFormat.MMMM().format(DateTime(2000, r.monthOfYear ?? 1));
        return tr('Yearly on {0} {1}{2}', [month, r.dayOfMonth, _ordinalSuffix(r.dayOfMonth ?? 1)]);
    }
  }

  static String _ordinalSuffix(int day) {
    // English only; other languages write the plain number.
    if (L10n.code != 'en') return '';
    if (day >= 11 && day <= 13) return 'th';
    switch (day % 10) {
      case 1:
        return 'st';
      case 2:
        return 'nd';
      case 3:
        return 'rd';
      default:
        return 'th';
    }
  }

  Future<void> _showActions(BuildContext context, WidgetRef ref) async {
    final theme = Theme.of(context);
    final action = await showAppSheet<_RuleAction>(
      context: context,
      showDragHandle: true,
      // Sized to its actions, scrolling if a small screen can't fit them.
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      builder: (sheetContext) => SafeArea(
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 4, 20, 8),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    rule.name,
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
              AppListTile(
                leading: const AppIcon(Icons.bolt_outlined),
                title: const Tr('Pay now'),
                subtitle: Text(
                  rule.nextDueDate.isAfter(DateTime.now())
                      ? tr("Pay it early, ahead of {0} — "
                            "posts today instead", [DateFormat('d MMM').format(rule.nextDueDate)])
                      : tr('Posts today instead of waiting for the app to catch '
                            'it up'),
                ),
                onTap: () => Navigator.of(sheetContext).pop(_RuleAction.payNow),
              ),
              SkipNextTile(
                rule: rule,
                onTap: () => Navigator.of(sheetContext).pop(_RuleAction.skip),
              ),
              AppListTile(
                leading: const AppIcon(Icons.pause_circle_outline),
                title: const Tr('Pause'),
                subtitle: const Tr(
                  'Move it to Archived auto rules until you restore it. '
                  'Nothing is deleted.',
                ),
                onTap: () => Navigator.of(sheetContext).pop(_RuleAction.pause),
              ),
              AppListTile(
                leading: AppIcon(
                  Icons.delete_outline,
                  color: theme.colorScheme.error,
                ),
                title: Tr(
                  'Delete',
                  style: TextStyle(color: theme.colorScheme.error),
                ),
                subtitle: const Tr(
                  'Removes the rule. Past auto-posted transactions stay.',
                ),
                onTap: () => Navigator.of(sheetContext).pop(_RuleAction.delete),
              ),
              const SizedBox(height: 8),
            ],
          ),
        ),
      ),
    );
    if (action == null || !context.mounted) return;
    switch (action) {
      case _RuleAction.payNow:
        await _confirmPayNow(context, ref);
      case _RuleAction.skip:
        await skipNextOccurrence(ref, rule);
      case _RuleAction.pause:
        await ref.read(dbProvider).setRecurringActive(rule.id, false);
      case _RuleAction.delete:
        await _confirmDelete(context, ref);
    }
  }

  /// GitHub #86 — post this rule's next occurrence today rather than
  /// waiting for its due date (or for the app to next catch it up).
  Future<void> _confirmPayNow(BuildContext context, WidgetRef ref) async {
    final amount = _onPromo ? rule.promoAmount! : rule.amount;
    final accountName = ref.read(accountMapProvider)[rule.accountId]?.name;
    // The date this dialog asks about (GitHub #203).
    final confirmedDue = rule.nextDueDate;
    final confirmed = await showAppDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(tr('Pay "{0}" now?', [rule.name])),
        content: Text(
          tr('Posts {0}'
          '{1} today, '
          "instead of {2}. "
          'The next one will still be due on schedule.', [rule.payCardStatement ? tr("what's left of the statement") : MoneyFormat.symbol(amount), accountName != null ? tr(' from {0}', [accountName]) : '', DateFormat('d MMM').format(rule.nextDueDate)]),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Tr('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Tr('Pay now'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    if (!context.mounted) return;
    await payNowAndReport(context, ref, rule, confirmedDue: confirmedDue);
  }

  Future<void> _confirmDelete(BuildContext context, WidgetRef ref) async {
    final confirmed = await showAppDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(tr('Delete "{0}"?', [rule.name])),
        content: const Tr(
          "Its transactions already posted stay in your ledger — only the "
          "rule itself, and future auto-posting, goes away.",
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Tr('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            style: TextButton.styleFrom(
              foregroundColor: Theme.of(ctx).colorScheme.error,
            ),
            child: const Tr('Delete'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    await ref.read(dbProvider).deleteRecurringRule(rule.id);
    if (!context.mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(const SnackBar(content: Tr('Rule deleted')));
  }
}

enum _RuleAction { payNow, skip, pause, delete }
