import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../core/app_icons.dart';
import '../../core/money.dart';
import '../../core/security/nct.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/bar_page_transition.dart';
import '../../core/widgets/app_surfaces.dart';
import '../../core/widgets/custom_icon_badge.dart';
import '../../core/widgets/money_text.dart';
import '../../data/database.dart';
import '../../data/mode_providers.dart';
import '../../data/modes_db.dart';
import '../../data/providers.dart';
import '../../data/tables.dart';
import '../../core/l10n/l10n.dart';

/// A mode's icon on its colour, in a circle.
class ModeBadge extends StatelessWidget {
  const ModeBadge(this.mode, {this.size = 40, super.key});

  final ModeRow mode;
  final double size;

  @override
  Widget build(BuildContext context) => Container(
    width: size,
    height: size,
    alignment: Alignment.center,
    decoration: BoxDecoration(
      color: Color(mode.colorValue),
      shape: BoxShape.circle,
    ),
    child: KeyIcon(mode.iconKey, color: Colors.white, size: size * 0.5),
  );
}

/// "🧳 Goa trip" — marks a transaction that's in a mode, wherever it's
/// listed outside that mode. Taps through to the mode's page.
class ModeChip extends ConsumerWidget {
  const ModeChip(this.modeId, {super.key});

  final int modeId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final mode = ref.watch(modeMapProvider)[modeId];
    if (mode == null) return const SizedBox.shrink();
    final color = Color(mode.colorValue);
    final theme = Theme.of(context);
    return GestureDetector(
      onTap: () => context.push('/mode/${mode.id}'),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.14),
          borderRadius: BorderRadius.circular(999),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            KeyIcon(mode.iconKey, color: color, size: 12),
            const SizedBox(width: 4),
            Flexible(
              child: Text(
                mode.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.labelSmall?.copyWith(
                  color: color,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// "12–18 Oct", "From 12 Oct", or null when the mode has no dates at all.
/// Prefers when it actually ran over what was planned.
String? modeDateRange(ModeRow mode) {
  final start = mode.startedAt ?? mode.startDate;
  final end = mode.status == ModeStatus.ended
      ? (mode.endedAt ?? mode.endDate)
      : mode.endDate;
  if (start == null) return null;
  final day = DateFormat('d MMM');
  if (end == null) return 'From ${day.format(start)}';
  if (start.year == end.year && start.month == end.month) {
    if (start.day == end.day) return day.format(start);
    return '${start.day}–${day.format(end)}';
  }
  return '${day.format(start)} – ${day.format(end)}';
}

/// What a mode is doing right now, in a few words.
String modeStatusLine(ModeRow mode, DateTime now) {
  final range = modeDateRange(mode);
  switch (mode.status) {
    case ModeStatus.active:
      final day = modeDayNumber(mode, now);
      return ['ON', if (day != null) 'Day $day', ?range].join(' · ');
    case ModeStatus.planned:
      return range == null ? tr('Not started') : tr('Planned · {0}', [range]);
    case ModeStatus.ended:
      return range == null ? tr('Completed') : tr('Completed · {0}', [range]);
  }
}

/// Starts [mode], confirming first when another one is ON (it ends).
Future<void> startModeWithConfirm(
  BuildContext context,
  WidgetRef ref,
  ModeRow mode,
) async {
  final db = ref.read(dbProvider);
  final active = ref.read(activeModeProvider);
  if (active != null && active.id != mode.id) {
    final ok = await showAppDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(tr('Start {0}?', [mode.name])),
        content: Text(
          tr('{0} is ON. Only one mode runs at a time, so it ends.', [
            active.name,
          ]),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Tr('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Tr('Start'),
          ),
        ],
      ),
    );
    if (ok != true) return;
  }
  await db.startMode(mode.id);
  ref.read(modeFullAppProvider.notifier).state = false;
}

/// Asks before completing [mode]; true = go on.
Future<bool> confirmCompleteMode(BuildContext context, ModeRow mode) async {
  final unpaid = ProviderScope.containerOf(context, listen: false)
      .read(modePlannedCostsProvider(mode.id))
      .where((c) => c.transactionId == null)
      .length;
  return await showAppDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(tr('Complete {0}?', [mode.name])),
        content: Text(
          [
            tr(
              'It moves to Completed and new spends stop joining it. You can '
              'reopen it any time.',
            ),
            if (unpaid > 0)
              plural(
                unpaid,
                "1 planned cost isn't paid yet.",
                "{0} planned costs aren't paid yet.",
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
            child: const Tr('Complete'),
          ),
        ],
      ),
    ) ==
    true;
}

/// Completes [mode] after a confirm, then shows its summary.
Future<void> completeModeWithConfirm(
  BuildContext context,
  WidgetRef ref,
  ModeRow mode,
) async {
  if (!await confirmCompleteMode(context, mode) || !context.mounted) return;
  final router = GoRouter.of(context);
  await ref.read(dbProvider).completeMode(mode.id);
  ref.read(modeFullAppProvider.notifier).state = false;
  // The trip, told back: what it came to and who owes whom.
  await router.push('/mode/${mode.id}/summary');
}

/// ON / OFF for one mode — the same switch on its card and its page. On
/// ends whichever other mode was ON (after asking); off completes it (after
/// asking), then shows its summary. A completed one shows a tick: it's
/// reopened from its page.
class ModeSwitch extends ConsumerWidget {
  const ModeSwitch(this.mode, {this.color, super.key});

  final ModeRow mode;

  /// The completed tick's colour, on a coloured cover.
  final Color? color;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (mode.status == ModeStatus.ended) {
      return Padding(
        padding: const EdgeInsets.all(12),
        child: Semantics(
          label: tr('Completed'),
          child: AppIcon(Icons.check_circle_rounded, color: color),
        ),
      );
    }
    final on = mode.status == ModeStatus.active;
    return Switch(
      value: on,
      onChanged: (v) => v
          ? startModeWithConfirm(context, ref, mode)
          : completeModeWithConfirm(context, ref, mode),
    );
  }
}

/// The mode that's ON, as one floating circle in the top-left corner of the
/// tabs: filled in its colour while the app is the mode, a ring once you've
/// stepped out to the full app. Tap it for the mode's name and day, Full
/// app / Back, its page and End.
class ModeOrb extends ConsumerWidget {
  const ModeOrb({this.size = 40, super.key});

  final double size;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final mode = ref.watch(activeModeProvider);
    if (mode == null) return const SizedBox.shrink();
    final fullApp = ref.watch(modeFullAppProvider);
    final color = Color(mode.colorValue);
    return Tooltip(
      message: fullApp ? tr('{0} is ON', [mode.name]) : mode.name,
      child: Semantics(
        button: true,
        label: tr('{0} mode', [mode.name]),
        child: GestureDetector(
          key: const ValueKey('modeOrb'),
          onTap: () => showModeOrbSheet(context, mode),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 220),
            width: size,
            height: size,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: fullApp ? color.withValues(alpha: 0.12) : color,
              border: Border.all(color: color, width: fullApp ? 2 : 0),
              boxShadow: fullApp
                  ? null
                  : [
                      BoxShadow(
                        color: color.withValues(alpha: 0.35),
                        blurRadius: 10,
                        offset: const Offset(0, 3),
                      ),
                    ],
            ),
            child: KeyIcon(
              mode.iconKey,
              color: fullApp ? color : Colors.white,
              size: size * 0.5,
            ),
          ),
        ),
      ),
    );
  }
}

enum _OrbAction { open, toggle, end }

/// The orb's sheet. Everything it does runs after the sheet has closed,
/// through what was captured before — under Glass a sheet can take its
/// opener out of the tree.
Future<void> showModeOrbSheet(BuildContext context, ModeRow mode) async {
  final container = ProviderScope.containerOf(context, listen: false);
  final router = GoRouter.of(context);
  final fullApp = container.read(modeFullAppProvider);
  final day = modeDayNumber(mode, DateTime.now());
  final action = await showAppSheet<_OrbAction>(
    context: context,
    showDragHandle: true,
    builder: (context) => SafeArea(
      top: false,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AppListTile(
            leading: ModeBadge(mode, size: 44),
            title: Text(
              mode.name,
              style: Theme.of(
                context,
              ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
            ),
            subtitle: Text(
              [
                fullApp ? tr('ON · showing the full app') : 'ON',
                if (day != null) 'Day $day',
              ].join(' · '),
            ),
          ),
          const Divider(height: 1),
          AppListTile(
            leading: const AppIcon(Icons.open_in_new_rounded),
            title: Text(tr('Open {0}', [mode.name])),
            subtitle: const Tr('Its page — spent, people, every transaction'),
            onTap: () => Navigator.of(context).pop(_OrbAction.open),
          ),
          AppListTile(
            leading: AppIcon(
              fullApp ? Icons.filter_center_focus_rounded : Icons.apps_rounded,
            ),
            title: Text(
              fullApp ? tr('Back to {0}', [mode.name]) : tr('Full app'),
            ),
            subtitle: Text(
              fullApp
                  ? tr('Show only the mode again')
                  : tr('Everything, for now — the mode stays ON'),
            ),
            onTap: () => Navigator.of(context).pop(_OrbAction.toggle),
          ),
          AppListTile(
            leading: const AppIcon(Icons.check_circle_outline_rounded),
            title: Text(tr('Complete {0}', [mode.name])),
            subtitle: const Tr('See its summary'),
            onTap: () => Navigator.of(context).pop(_OrbAction.end),
          ),
          const SizedBox(height: 12),
        ],
      ),
    ),
  );
  switch (action) {
    case null:
      return;
    case _OrbAction.open:
      await router.push('/mode/${mode.id}');
    case _OrbAction.toggle:
      container.read(modeFullAppProvider.notifier).state = !fullApp;
    case _OrbAction.end:
      final dialogContext = router.routerDelegate.navigatorKey.currentContext;
      if (dialogContext == null || !dialogContext.mounted) return;
      if (!await confirmCompleteMode(dialogContext, mode)) return;
      await container.read(dbProvider).completeMode(mode.id);
      container.read(modeFullAppProvider.notifier).state = false;
      await router.push('/mode/${mode.id}/summary');
  }
}

/// Spent so far, against the budget if there is one, with the per-day
/// average — the top of a mode's page and of its home.
class ModeSpendCard extends StatelessWidget {
  const ModeSpendCard({
    required this.mode,
    required this.summary,
    this.currencyNote,
    super.key,
  });

  final ModeRow mode;
  final ModeSummary summary;
  final String? currencyNote;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final budget = mode.budget;
    final days = modeDaysElapsed(mode, DateTime.now());
    final perDay = Money(summary.spent.paise ~/ days);
    final share = budget == null || budget.paise == 0
        ? 0.0
        : summary.spent.paise / budget.paise;
    final over = budget != null && summary.spent.paise > budget.paise;

    return AppCard(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 20, 20, 18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Tr(
              'Spent',
              style: theme.textTheme.labelLarge?.copyWith(
                color: cs.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 4),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: MoneyText(
                summary.spent,
                color: AppColors.expense,
                style: theme.textTheme.displaySmall?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            if (budget != null) ...[
              const SizedBox(height: 14),
              ClipRRect(
                borderRadius: BorderRadius.circular(999),
                child: LinearProgressIndicator(
                  value: share.clamp(0.0, 1.0),
                  minHeight: 8,
                  color: over ? AppColors.expense : Color(mode.colorValue),
                  backgroundColor: cs.surfaceContainerHighest,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                over
                    ? tr(
                        'Over the {0} budget by '
                        '{1}',
                        [
                          MoneyFormat.symbol(budget),
                          MoneyFormat.symbol(summary.spent - budget),
                        ],
                      )
                    : tr(
                        '{0} left of '
                        '{1}',
                        [
                          MoneyFormat.symbol(budget - summary.spent),
                          MoneyFormat.symbol(budget),
                        ],
                      ),
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: over ? AppColors.expense : cs.onSurfaceVariant,
                  fontWeight: over ? FontWeight.w600 : null,
                ),
              ),
            ],
            const SizedBox(height: 14),
            Wrap(
              spacing: 18,
              runSpacing: 8,
              children: [
                _Fact(label: tr('Per day'), value: MoneyFormat.symbol(perDay)),
                _Fact(label: tr('Days'), value: '$days'),
                _Fact(label: tr('Spends'), value: '${summary.count}'),
                if (currencyNote != null)
                  _Fact(label: tr('Currency'), value: currencyNote!),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _Fact extends StatelessWidget {
  const _Fact({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          label,
          style: theme.textTheme.labelSmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
        Text(
          value,
          style: theme.textTheme.titleSmall?.copyWith(
            fontWeight: FontWeight.w600,
          ),
        ),
      ],
    );
  }
}

/// One slice of a mode's spending (a category, an account) with a bar for
/// its share.
class ModeShareRow extends StatelessWidget {
  const ModeShareRow({
    required this.iconKey,
    required this.colorValue,
    required this.label,
    required this.amount,
    required this.total,
    this.onTap,
    super.key,
  });

  final String iconKey;
  final int colorValue;
  final String label;
  final Money amount;
  final Money total;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = Color(colorValue);
    final share = total.paise == 0 ? 0.0 : amount.paise / total.paise;
    return AppListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 2),
      onTap: onTap,
      leading: Container(
        width: 36,
        height: 36,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.15),
          shape: BoxShape.circle,
        ),
        child: IconWell.forKey(iconKey, color: color, size: 18),
      ),
      title: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: Padding(
        padding: const EdgeInsets.only(top: 6),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(999),
          child: LinearProgressIndicator(
            value: share.clamp(0.0, 1.0),
            minHeight: 4,
            color: color,
            backgroundColor: theme.colorScheme.surfaceContainerHighest,
          ),
        ),
      ),
      trailing: MoneyText(
        amount,
        color: AppColors.expense,
        style: theme.textTheme.titleSmall?.copyWith(
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}

/// A transaction on a mode's page or home: signed from the person's side —
/// money out negative, money in positive, a transfer plain.
class ModeTxRow extends ConsumerWidget {
  const ModeTxRow(this.tx, {super.key});

  final TransactionRow tx;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final categories = ref.watch(categoryMapProvider);
    final accounts = ref.watch(allAccountMapProvider);
    final persons = ref.watch(allPersonsByIdProvider);
    final category = tx.categoryId == null ? null : categories[tx.categoryId];
    final isTransfer = tx.type == TxType.transfer;
    final accent = txIconColor(
      tx.type,
      isTransfer
          ? AppColors.transfer
          : (category != null
                ? Color(category.colorValue)
                : theme.colorScheme.onSurfaceVariant),
    );
    final icon = isTransfer
        ? Icons.swap_horiz_rounded
        : tx.type.isPersonMovement || tx.type.isCorrection
        ? iconForTxType(tx.type)
        : AppIcons.resolve(category?.iconKey ?? 'other');
    final payee = tx.payee?.trim();
    final note = tx.note?.trim();
    final title = (payee != null && payee.isNotEmpty)
        ? payee
        : tx.type.isPersonMovement
        ? (persons[tx.personId]?.name ?? tr('Person'))
        : isTransfer
        ? 'Transfer'
        : (note != null && note.isNotEmpty)
        ? note
        : (category?.name ?? tr('Uncategorised'));
    final subtitle = [
      DateFormat('d MMM').format(tx.date),
      if (category != null && title != category.name) category.name,
      if (isTransfer)
        '${accounts[tx.accountId]?.name ?? '?'} → '
            '${accounts[tx.toAccountId]?.name ?? '?'}'
      else
        ?accounts[tx.accountId]?.name,
    ].join(' · ');
    final signed = switch (tx.type) {
      TxType.expense || TxType.personOut || TxType.correctionOut => -tx.amount,
      _ => tx.amount,
    };

    return NctVeil(
      active: tx.isNct,
      child: AppListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
        onTap: () => pushZoom(context, '/transaction/${tx.id}'),
        leading: CircleAvatar(
          backgroundColor: accent.withValues(alpha: 0.14),
          child: transactionRowIcon(
            customIcon:
                tx.customIcon ??
                (isTransfer ? null : AppIcons.badgeOf(category?.iconKey)),
            fallback: icon,
            size: 20,
            color: accent,
          ),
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
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
        trailing: MoneyText(
          signed,
          signed: !isTransfer,
          color: colorForTxType(tx.type),
          style: theme.textTheme.titleSmall?.copyWith(
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    );
  }
}

/// Small uppercase section heading, as on every detail page.
Widget modeSectionLabel(ThemeData theme, String text) => Padding(
  padding: const EdgeInsets.fromLTRB(4, 22, 4, 10),
  child: Text(
    text,
    style: theme.textTheme.labelSmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
      fontWeight: FontWeight.w700,
      letterSpacing: 1.1,
    ),
  ),
);

/// Ask, then put [txId] in a mode (or none). Returns whether it changed.
Future<bool> pickModeForTransaction(
  BuildContext context,
  WidgetRef ref,
  int txId,
) async {
  final modes = ref.read(modesProvider).valueOrNull ?? const [];
  if (modes.isEmpty) {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Tr('No modes yet — make one in More → Modes')),
    );
    return false;
  }
  final picked = await showAppSheet<int>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (context) => SafeArea(
      top: false,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.of(context).size.height * 0.6,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
              child: Tr(
                'Add to a mode',
                style: Theme.of(context).textTheme.titleLarge,
              ),
            ),
            Flexible(
              child: ListView(
                shrinkWrap: true,
                children: [
                  for (final m in modes)
                    AppListTile(
                      leading: ModeBadge(m, size: 36),
                      title: Text(m.name),
                      subtitle: Text(modeStatusLine(m, DateTime.now())),
                      onTap: () => Navigator.of(context).pop(m.id),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    ),
  );
  if (picked == null) return false;
  await ref.read(dbProvider).setTransactionMode(txId, picked);
  return true;
}

/// A mode's planned costs: paid ones ticked (tap opens the payment),
/// unpaid ones open Add filled in to pay them.
class ModePlannedCostsCard extends ConsumerWidget {
  const ModePlannedCostsCard({
    required this.mode,
    required this.costs,
    super.key,
  });

  final ModeRow mode;
  final List<ModePlannedCostRow> costs;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final cats = ref.watch(categoryMapProvider);
    return AppCard(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          for (final (i, c) in costs.indexed) ...[
            if (i > 0) Divider(height: 1, indent: 60),
            AppListTile(
              onTap: () => c.transactionId != null
                  ? context.push('/transaction/${c.transactionId}')
                  : context.push('/add?type=expense&plannedCost=${c.id}'),
              leading: AppIcon(
                c.transactionId != null
                    ? Icons.check_circle_rounded
                    : Icons.radio_button_unchecked_rounded,
                color: c.transactionId != null
                    ? AppColors.income
                    : cs.onSurfaceVariant,
              ),
              title: Text(
                c.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: c.transactionId != null
                    ? TextStyle(
                        decoration: TextDecoration.lineThrough,
                        color: cs.onSurfaceVariant,
                      )
                    : null,
              ),
              subtitle: Text(
                [
                  c.transactionId != null ? 'Paid' : tr('Tap to pay'),
                  ?cats[c.categoryId]?.name,
                ].join(' · '),
                style: theme.textTheme.bodySmall?.copyWith(
                  color: cs.onSurfaceVariant,
                ),
              ),
              trailing: MoneyText(
                c.amount,
                style: theme.textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// The hero: what's left to spend — budget minus spent minus the planned
/// costs still to pay — or, with no budget, what's been spent.
class ModeLeftToSpendCard extends ConsumerWidget {
  const ModeLeftToSpendCard({required this.mode, super.key});

  final ModeRow mode;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final b = ref.watch(modeBudgetProvider(mode.id));
    final color = Color(mode.colorValue);
    final budget = b.budget;
    final left = b.left;
    final over = left != null && left.isNegative;
    final used = budget == null || budget.paise == 0
        ? 0.0
        : (b.spent + b.planned).paise / budget.paise;

    return AppCard(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 18, 20, 18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                ModeBadge(mode, size: 28),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    modeStatusLine(mode, DateTime.now()),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: cs.onSurfaceVariant,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            Text(
              left == null
                  ? tr('Spent')
                  : over
                  ? tr('Over budget by')
                  : tr('Left to spend'),
              style: theme.textTheme.labelLarge?.copyWith(
                color: cs.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 2),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: MoneyText(
                left == null ? b.spent : left.abs,
                color: left == null || over ? AppColors.expense : null,
                style: theme.textTheme.displaySmall?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            if (budget != null) ...[
              const SizedBox(height: 14),
              ClipRRect(
                borderRadius: BorderRadius.circular(999),
                child: LinearProgressIndicator(
                  value: used.clamp(0.0, 1.0),
                  minHeight: 8,
                  color: over ? AppColors.expense : color,
                  backgroundColor: cs.surfaceContainerHighest,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                [
                  tr('{0} spent', [MoneyFormat.symbol(b.spent)]),
                  if (b.planned.isPositive)
                    tr('{0} planned', [MoneyFormat.symbol(b.planned)]),
                  tr('of {0}', [MoneyFormat.symbol(budget)]),
                ].join(' · '),
                style: theme.textTheme.bodySmall?.copyWith(
                  color: cs.onSurfaceVariant,
                ),
              ),
            ] else ...[
              const SizedBox(height: 6),
              Tr(
                'Set a budget (or account allocations) to see what’s left.',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: cs.onSurfaceVariant,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class ModeLimitsCard extends ConsumerWidget {
  const ModeLimitsCard({required this.lines, super.key});

  final List<ModeLimitLine> lines;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final cats = ref.watch(categoryMapProvider);
    return AppCard(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          for (final (i, l) in lines.indexed) ...[
            if (i > 0) Divider(height: 1, indent: 60),
            Builder(
              builder: (context) {
                final cat = cats[l.categoryId];
                final color = cat == null
                    ? cs.onSurfaceVariant
                    : Color(cat.colorValue);
                final over = l.spent.paise > l.limit.paise;
                final share = l.limit.paise == 0
                    ? 0.0
                    : l.spent.paise / l.limit.paise;
                return AppListTile(
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 2,
                  ),
                  leading: Container(
                    width: 36,
                    height: 36,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: color.withValues(alpha: 0.15),
                      shape: BoxShape.circle,
                    ),
                    child: IconWell.forKey(
                      cat?.iconKey ?? 'other',
                      color: color,
                      size: 18,
                    ),
                  ),
                  title: Text(
                    cat?.name ?? tr('Category'),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  subtitle: Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(999),
                      child: LinearProgressIndicator(
                        value: share.clamp(0.0, 1.0),
                        minHeight: 4,
                        color: over ? AppColors.expense : color,
                        backgroundColor: cs.surfaceContainerHighest,
                      ),
                    ),
                  ),
                  trailing: Text(
                    over
                        ? tr('{0} over', [
                            MoneyFormat.compact(l.spent - l.limit),
                          ])
                        : tr('{0} left', [
                            MoneyFormat.compact(l.limit - l.spent),
                          ]),
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w600,
                      color: over ? AppColors.expense : null,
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

/// The mode's accounts — what's left of each allocation, or the real
/// balance where none was set.
class ModeAccountsCard extends ConsumerWidget {
  const ModeAccountsCard({required this.balances, super.key});

  final Map<int, ModeAccountBalance> balances;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final accounts = ref.watch(accountMapProvider);
    final entries = balances.entries.toList();
    return AppCard(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          for (final (i, e) in entries.indexed) ...[
            if (i > 0) Divider(height: 1, indent: 60),
            AppListTile(
              onTap: () => pushZoom(context, '/account/${e.key}'),
              leading: CircleAvatar(
                backgroundColor: Color(
                  accounts[e.key]?.colorValue ?? cs.primary.toARGB32(),
                ).withValues(alpha: 0.15),
                child: KeyIcon(
                  accounts[e.key]?.iconKey ?? 'bank',
                  size: 18,
                  color: Color(
                    accounts[e.key]?.colorValue ?? cs.primary.toARGB32(),
                  ),
                ),
              ),
              title: Text(
                accounts[e.key]?.name ?? tr('Account'),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              subtitle: Text(
                e.value.allocation == null
                    ? tr('Real balance')
                    : tr('Of {0} for the trip', [
                        MoneyFormat.symbol(e.value.allocation!),
                      ]),
                style: theme.textTheme.bodySmall?.copyWith(
                  color: cs.onSurfaceVariant,
                ),
              ),
              trailing: BalanceText(e.value.balance),
            ),
          ],
        ],
      ),
    );
  }
}

/// What a mode spent on each day, as bars (GitHub #251): one bar a day from
/// its first spend to its last, the tallest the biggest day. Past five weeks
/// the days are summed by week so the bars stay readable. Hold a bar for its
/// day and amount.
class ModeDailyBars extends StatelessWidget {
  const ModeDailyBars({required this.txs, required this.color, super.key});

  /// The mode's transactions; only expenses count.
  final List<TransactionRow> txs;
  final Color color;

  /// Day (or week start) → spent, oldest first, gaps filled with zero.
  static List<(DateTime, Money)> buckets(List<TransactionRow> txs) {
    final byDay = <DateTime, int>{};
    for (final t in txs) {
      if (t.type != TxType.expense) continue;
      final d = DateTime(t.date.year, t.date.month, t.date.day);
      byDay[d] = (byDay[d] ?? 0) + t.amount.paise;
    }
    if (byDay.isEmpty) return const [];
    final days = byDay.keys.toList()..sort();
    final first = days.first;
    final span = days.last.difference(first).inDays + 1;
    final step = span > 35 ? 7 : 1;
    final out = <(DateTime, Money)>[];
    for (var i = 0; i < span; i += step) {
      var sum = 0;
      for (var k = i; k < i + step && k < span; k++) {
        sum += byDay[DateTime(first.year, first.month, first.day + k)] ?? 0;
      }
      out.add((
        DateTime(first.year, first.month, first.day + i),
        Money.fromPaise(sum),
      ));
    }
    return out;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final data = buckets(txs);
    if (data.length < 2) return const SizedBox.shrink();
    final weekly =
        data.length > 1 && data[1].$1.difference(data[0].$1).inDays == 7;
    var max = 1;
    var peak = data.first;
    for (final d in data) {
      if (d.$2.paise > max) {
        max = d.$2.paise;
        peak = d;
      }
    }
    final day = DateFormat('d MMM');
    return AppCard(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              weekly
                  ? tr('Biggest week {0}: {1}', [
                      day.format(peak.$1),
                      MoneyFormat.symbol(peak.$2),
                    ])
                  : tr('Biggest day {0}: {1}', [
                      day.format(peak.$1),
                      MoneyFormat.symbol(peak.$2),
                    ]),
              style: theme.textTheme.bodySmall?.copyWith(
                color: cs.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 12),
            SizedBox(
              height: 96,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  for (final (d, m) in data)
                    Expanded(
                      child: Tooltip(
                        message: '${day.format(d)} · ${MoneyFormat.symbol(m)}',
                        child: Padding(
                          padding: EdgeInsets.symmetric(
                            horizontal: data.length > 20 ? 1 : 3,
                          ),
                          child: Align(
                            alignment: Alignment.bottomCenter,
                            child: FractionallySizedBox(
                              heightFactor: m.isZero
                                  ? 0.02
                                  : (m.paise / max).clamp(0.04, 1.0),
                              child: DecoratedBox(
                                decoration: BoxDecoration(
                                  color: d == peak.$1
                                      ? color
                                      : color.withValues(alpha: 0.45),
                                  borderRadius: const BorderRadius.vertical(
                                    top: Radius.circular(4),
                                  ),
                                ),
                                child: const SizedBox(width: double.infinity),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 6),
            Row(
              children: [
                Text(
                  day.format(data.first.$1),
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: cs.onSurfaceVariant,
                  ),
                ),
                const Spacer(),
                Text(
                  day.format(data.last.$1),
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: cs.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
