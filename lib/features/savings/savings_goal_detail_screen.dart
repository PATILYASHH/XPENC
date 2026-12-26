import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../core/money.dart';
import '../../core/theme/app_colors.dart';
import '../../core/widgets/amount_keypad_field.dart';
import '../../core/widgets/app_surfaces.dart';
import '../../core/widgets/money_text.dart';
import '../../core/widgets/transaction_history.dart';
import '../../data/database.dart';
import '../../data/providers.dart';
import '../../data/tables.dart';
import '../auto/linked_auto_rules_card.dart';
import 'goal_interest.dart';
import 'savings_goals_screen.dart';
import '../../core/widgets/nav_bar_inset.dart';
import '../../core/l10n/l10n.dart';

/// One goal: progress ring, target date, and the two shortcuts that move
/// money in and out of it — each just posts an ordinary transfer, the same
/// as doing it through Add Transaction. [goalId] is the goal's own account id.
class SavingsGoalDetailScreen extends ConsumerWidget {
  const SavingsGoalDetailScreen({required this.goalId, super.key});

  final int goalId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final progress = ref.watch(goalProgressProvider(goalId));
    final txAsync = ref.watch(accountTransactionsProvider(goalId));
    final accountMap = ref.watch(allAccountMapProvider);
    final categoryMap = ref.watch(categoryMapProvider);

    if (progress == null) {
      return Scaffold(
        appBar: AppTopBar(title: const Tr('Savings goal')),
        body: const Center(child: Tr('Goal not found')),
      );
    }

    final account = progress.account;
    final detail = progress.detail;
    final theme = Theme.of(context);
    final color = Color(account.colorValue);
    final remaining = detail.targetAmount - progress.saved;
    final daysLeft = detail.targetDate?.difference(DateTime.now()).inDays;
    final interest = goalInterestSummary(
      detail,
      txAsync.valueOrNull ?? const [],
    );

    return Scaffold(
      appBar: AppTopBar(
        title: Text(account.name),
        actions: [
          IconButton(
            icon: const AppIcon(Icons.edit_outlined),
            tooltip: tr('Edit'),
            onPressed: () => openGoalEditor(context, progress),
          ),
          IconButton(
            icon: const AppIcon(Icons.more_vert_rounded),
            tooltip: tr('More'),
            onPressed: () => _showActions(context, ref, progress),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 32).plusNavBar(context),
        children: [
          Center(
            child: SizedBox(
              width: 160,
              height: 160,
              child: Stack(
                alignment: Alignment.center,
                children: [
                  SizedBox(
                    width: 160,
                    height: 160,
                    child: CircularProgressIndicator(
                      value: progress.fraction,
                      strokeWidth: 12,
                      backgroundColor:
                          theme.colorScheme.surfaceContainerHighest,
                      color: color,
                    ),
                  ),
                  Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      KeyIcon(account.iconKey, color: color, size: 28),
                      const SizedBox(height: 6),
                      Text(
                        '${(progress.fraction * 100).round()}%',
                        style: theme.textTheme.headlineSmall?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 20),
          Row(
            children: [
              Expanded(
                child: FilledButton.tonalIcon(
                  onPressed: () => _openFundsSheet(
                    context,
                    goalId,
                    isAdd: true,
                    defaultCategoryId: detail.categoryId,
                  ),
                  icon: const AppIcon(Icons.add_rounded),
                  label: const Tr('Add funds'),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: progress.saved.isPositive
                      ? () => _withdraw(context, detail, interest)
                      : null,
                  icon: const AppIcon(Icons.remove_rounded),
                  label: const Tr('Withdraw'),
                ),
              ),
            ],
          ),
          const SizedBox(height: 20),
          AppCard(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 6),
              child: Column(
                children: [
                  _row(
                    context,
                    tr('Saved'),
                    MoneyText(progress.saved, color: color),
                  ),
                  _divider(theme),
                  _row(
                    context,
                    tr('Target'),
                    _plainValue(
                      context,
                      MoneyFormat.symbol(detail.targetAmount),
                    ),
                  ),
                  _divider(theme),
                  _row(
                    context,
                    progress.reached ? tr('Reached') : tr('Remaining'),
                    progress.reached
                        ? AppIcon(
                            Icons.check_circle_rounded,
                            color: AppColors.income,
                          )
                        : _plainValue(context, MoneyFormat.symbol(remaining)),
                  ),
                  if (detail.targetDate != null) ...[
                    _divider(theme),
                    _row(
                      context,
                      tr('Target date'),
                      _plainValue(
                        context,
                        DateFormat('d MMM yyyy').format(detail.targetDate!),
                        color: (daysLeft ?? 0) < 0 ? AppColors.expense : null,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
          if (detail.interestRatePct != null || detail.lockUntil != null) ...[
            const SizedBox(height: 12),
            _termsCard(context, detail, interest),
          ],
          const SizedBox(height: 12),
          AppCard(
            child: AppSwitchListTile(
              contentPadding: const EdgeInsets.symmetric(horizontal: 20),
              title: const Tr('Show in Money in / out'),
              subtitle: const Tr(
                'Pay or receive straight from this goal, like a pocket of '
                'your bank account. Off: only transfers move its money.',
              ),
              value: detail.showInMoneyInOut,
              onChanged: (v) =>
                  ref.read(dbProvider).setGoalShowInMoneyInOut(account.id, v),
            ),
          ),
          if (!progress.reached) ...[
            const SizedBox(height: 12),
            () {
              final perMonth = _monthlyToReach(remaining, detail.targetDate);
              return LinkedAutoRulesCard(
                accountId: goalId,
                isLoan: false,
                accountName: account.name,
                suggestedAmount: perMonth,
                suggestionNote: perMonth == null
                    ? null
                    : tr('{0}/month reaches the '
                          'target by '
                          '{1}.', [MoneyFormat.symbol(perMonth), DateFormat('d MMM yyyy').format(detail.targetDate!)]),
              );
            }(),
          ],
          if (detail.notes != null && detail.notes!.trim().isNotEmpty) ...[
            const SizedBox(height: 20),
            AppCard(
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Tr(
                      'Notes',
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 1.1,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(detail.notes!, style: theme.textTheme.bodyMedium),
                  ],
                ),
              ),
            ),
          ],
          const SizedBox(height: 28),
          Row(
            children: [
              Expanded(
                child: Tr(
                  'History',
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              const RunningBalanceChip(),
            ],
          ),
          TransactionHistorySection(
            txAsync: txAsync,
            accountMap: accountMap,
            categoryMap: categoryMap,
            ownIds: {goalId},
            currency: null,
            emptyMessage: tr('No funding activity yet.'),
            openingBalance:
                (ref.watch(settingsProvider).valueOrNull?.showRunningBalance ??
                    false)
                ? account.openingBalance
                : null,
          ),
        ],
      ),
    );
  }

  /// Rate, lock-in and the interest estimate — for a goal that's a deposit
  /// or scheme.
  Widget _termsCard(
    BuildContext context,
    GoalDetailRow detail,
    GoalInterestSummary? interest,
  ) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final rate = detail.interestRatePct;
    final lock = detail.lockUntil;
    final locked = lock != null && lock.isAfter(DateTime.now());
    final rows = <Widget>[
      if (rate != null)
        _row(
          context,
          tr('Interest rate'),
          _plainValue(
            context,
            '${formatRatePct(rate)} · '
            '${tr(compoundingLabel(effectiveCompounding(detail.compounding)))}',
          ),
        ),
      if (lock != null)
        _row(
          context,
          locked ? tr('Locked until') : tr('Matured'),
          _plainValue(
            context,
            locked
                ? '${DateFormat('d MMM yyyy').format(lock)} · '
                      '${_timeLeft(lock)}'
                : DateFormat('d MMM yyyy').format(lock),
            color: locked ? null : AppColors.income,
          ),
        ),
      if (interest != null) ...[
        _row(
          context,
          tr('Interest earned so far'),
          _plainValue(
            context,
            '≈ ${MoneyFormat.symbol(interest.earnedSoFar)}',
            color: AppColors.income,
          ),
        ),
        if (interest.recorded.isPositive)
          _row(
            context,
            tr('Recorded'),
            _plainValue(context, MoneyFormat.symbol(interest.recorded)),
          ),
        if (interest.maturityValue != null)
          _row(
            context,
            tr('At maturity'),
            _plainValue(
              context,
              '≈ ${MoneyFormat.symbol(interest.maturityValue!)}',
            ),
          ),
        if (interest.breakCost != null && interest.breakCost!.isPositive)
          _row(
            context,
            tr('Breaking it today costs'),
            _plainValue(
              context,
              '≈ ${MoneyFormat.symbol(interest.breakCost!)}',
              color: AppColors.expense,
            ),
          ),
      ],
    ];

    return AppCard(
      key: const Key('goal-terms-card'),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 6, 20, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (var i = 0; i < rows.length; i++) ...[
              if (i > 0) _divider(theme),
              rows[i],
            ],
            if (interest != null) ...[
              const SizedBox(height: 4),
              Text(
                tr('Estimates from each deposit\'s date at this rate, on what '
                    'is in the goal now. The balance only changes when you '
                    'record interest.'),
                style: theme.textTheme.bodySmall?.copyWith(
                  color: cs.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 8),
              FilledButton.tonalIcon(
                key: const Key('goal-record-interest'),
                onPressed: () => _openInterestSheet(
                  context,
                  goalId,
                  suggested: interest.unrecorded,
                ),
                icon: const AppIcon(Icons.savings_outlined),
                label: Text(
                  interest.unrecorded.isPositive
                      ? tr('Record interest · ≈ {0} due', [
                          MoneyFormat.symbol(interest.unrecorded),
                        ])
                      : tr('Record interest'),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  /// "1 yr 3 mo left", "20 days left".
  String _timeLeft(DateTime until) {
    final now = DateTime.now();
    var months = (until.year - now.year) * 12 + until.month - now.month;
    if (until.day < now.day) months--;
    if (months < 1) {
      final days = until.difference(now).inDays + 1;
      return days == 1 ? tr('1 day left') : tr('{0} days left', [days]);
    }
    final years = months ~/ 12;
    final rest = months % 12;
    if (years == 0) return tr('{0} mo left', [rest]);
    if (rest == 0) return tr('{0} yr left', [years]);
    return tr('{0} yr {1} mo left', [years, rest]);
  }

  /// Taking money out of a goal that's still locked asks first, with what
  /// breaking it early costs — it's the person's money, so never refused.
  Future<void> _withdraw(
    BuildContext context,
    GoalDetailRow detail,
    GoalInterestSummary? interest,
  ) async {
    final lock = detail.lockUntil;
    if (lock != null && lock.isAfter(DateTime.now())) {
      final cost = interest?.breakCost;
      final go = await showAppDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Tr('Still locked'),
          content: Text(
            tr('This is locked until {0}.', [
                  DateFormat('d MMM yyyy').format(lock),
                ]) +
                (cost != null && cost.isPositive
                    ? tr(' Breaking it early loses about {0} of interest.', [
                        MoneyFormat.symbol(cost),
                      ])
                    : '') +
                tr(' Take money out anyway?'),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Tr('Keep it locked'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              child: const Tr('Withdraw anyway'),
            ),
          ],
        ),
      );
      if (go != true || !context.mounted) return;
    }
    _openFundsSheet(context, goalId, isAdd: false);
  }

  Widget _row(BuildContext context, String label, Widget value) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 14),
      child: Row(
        children: [
          // Both sides may wrap: a long label ("Interest earned so far")
          // beside a long value (a date and the time left) on a narrow phone.
          Flexible(
            flex: 2,
            child: Text(
              label,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
          const SizedBox(width: 12),
          Flexible(
            flex: 3,
            child: Align(alignment: Alignment.centerRight, child: value),
          ),
        ],
      ),
    );
  }

  Widget _plainValue(BuildContext context, String text, {Color? color}) {
    final theme = Theme.of(context);
    return Text(
      text,
      textAlign: TextAlign.end,
      style: theme.textTheme.bodyLarge?.copyWith(
        fontWeight: FontWeight.w500,
        color: color,
      ),
    );
  }

  Widget _divider(ThemeData theme) =>
      Divider(height: 1);

  Future<void> _showActions(
    BuildContext context,
    WidgetRef ref,
    GoalProgress progress,
  ) async {
    final action = await showAppSheet<_GoalAction>(
      context: context,
      showDragHandle: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      builder: (sheetContext) => SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            AppListTile(
              leading: const AppIcon(Icons.tune_rounded),
              title: const Tr('Fix starting amount'),
              subtitle: const Tr(
                'Correct "Saved" if it opened already showing money you '
                "hadn't actually put in — common right after updating from "
                '1.3.0.',
              ),
              onTap: () =>
                  Navigator.of(sheetContext).pop(_GoalAction.fixStartingAmount),
            ),
            AppListTile(
              leading: const AppIcon(Icons.archive_outlined),
              title: const Tr('Archive'),
              subtitle: const Tr(
                'Hides it from active goals. Its money and history stay.',
              ),
              onTap: () => Navigator.of(sheetContext).pop(_GoalAction.archive),
            ),
            AppListTile(
              leading: AppIcon(
                Icons.delete_outline,
                color: Theme.of(sheetContext).colorScheme.error,
              ),
              title: Tr(
                'Delete',
                style: TextStyle(
                  color: Theme.of(sheetContext).colorScheme.error,
                ),
              ),
              subtitle: const Tr(
                'Only for a goal with no funding history yet.',
              ),
              onTap: () => Navigator.of(sheetContext).pop(_GoalAction.delete),
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
    if (action == null || !context.mounted) return;
    if (action == _GoalAction.fixStartingAmount) {
      await _fixStartingAmount(context, ref, progress);
    } else if (action == _GoalAction.archive) {
      await _confirmArchive(context, ref, progress);
    } else {
      await _confirmDelete(context, ref, progress);
    }
  }

  Future<void> _fixStartingAmount(
    BuildContext context,
    WidgetRef ref,
    GoalProgress progress,
  ) async {
    final controller = AmountKeypadController()..setAmount(progress.saved);
    final messenger = ScaffoldMessenger.of(context);
    final newAmount = await showAppDialog<Money>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Tr('Fix starting amount'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Tr(
              'Sets "Saved" directly — it does not create or change any '
              'transaction.',
            ),
            const SizedBox(height: 16),
            AmountKeypadField(
              controller: controller,
              autofocus: true,
              label: tr('Saved so far'),
              yieldTo: const [],
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Tr('Cancel'),
          ),
          FilledButton(
            onPressed: () {
              final amount = Money.tryParse(controller.text);
              if (amount == null || amount.isNegative) {
                messenger
                  ..hideCurrentSnackBar()
                  ..showSnackBar(
                    const SnackBar(
                      content: Tr('Enter a valid amount, zero or more.'),
                    ),
                  );
                return;
              }
              Navigator.of(dialogContext).pop(amount);
            },
            child: const Tr('Save'),
          ),
        ],
      ),
    );
    // Deliberately not disposed — see the same note in
    // persons_screen.dart's _createGroup: disposing right after showDialog
    // resolves can crash the field mid exit-transition.
    if (newAmount == null) return;

    try {
      await ref
          .read(dbProvider)
          .correctGoalOpeningBalance(
            accountId: progress.account.id,
            openingBalance: newAmount,
          );
    } catch (e) {
      if (!context.mounted) return;
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(tr("Couldn't save: {0}", [e]))));
      return;
    }
    if (!context.mounted) return;
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(const SnackBar(content: Tr('Starting amount updated')));
  }

  Future<void> _confirmArchive(
    BuildContext context,
    WidgetRef ref,
    GoalProgress progress,
  ) async {
    final navigator = Navigator.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final confirmed = await showAppDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(tr('Archive "{0}"?', [progress.account.name])),
        content: const Tr(
          "It stays in your history and net worth — this only hides it from "
          'the active goals list.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Tr('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Tr('Archive'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    await ref.read(dbProvider).archiveAccount(progress.account.id);
    if (!navigator.mounted) return;
    navigator.pop();
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(const SnackBar(content: Tr('Goal archived')));
  }

  Future<void> _confirmDelete(
    BuildContext context,
    WidgetRef ref,
    GoalProgress progress,
  ) async {
    final navigator = Navigator.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final confirmed = await showAppDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(tr('Delete "{0}"?', [progress.account.name])),
        content: const Tr(
          'Permanent. A goal that has ever been funded refuses to delete — '
          'archive it instead.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Tr('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            style: TextButton.styleFrom(
              foregroundColor: Theme.of(dialogContext).colorScheme.error,
            ),
            child: const Tr('Delete'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;

    bool rtaAutoDisabled;
    try {
      rtaAutoDisabled = await ref
          .read(dbProvider)
          .deleteAccount(progress.account.id);
    } on ArgumentError catch (e) {
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(content: Text(e.message?.toString() ?? tr('Could not delete.'))),
        );
      return;
    } catch (e) {
      // Anything else (a database error) must still say so — a delete that
      // silently does nothing reads as a dead button.
      debugPrint('delete goal failed: $e');
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(tr('Could not delete.'))));
      return;
    }
    if (!navigator.mounted) return;
    navigator.pop();
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(
            rtaAutoDisabled
                ? tr('Goal deleted. Ready to Assign turned off — no accounts '
                      'left in the pool.')
                : tr('Goal deleted'),
          ),
        ),
      );
  }
}

enum _GoalAction { fixStartingAmount, archive, delete }

/// Add to or take from a goal, from anywhere — a trip saving into one.
void openGoalFunds(
  BuildContext context,
  int goalAccountId, {
  required bool isAdd,
}) => _openFundsSheet(context, goalAccountId, isAdd: isAdd);

void _openFundsSheet(
  BuildContext context,
  int goalAccountId, {
  required bool isAdd,
  int? defaultCategoryId,
}) {
  showAppSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
    ),
    builder: (_) => _FundsSheet(
      goalAccountId: goalAccountId,
      isAdd: isAdd,
      defaultCategoryId: defaultCategoryId,
    ),
  );
}

/// Add funds: pick a source, money moves source → goal. Withdraw: pick a
/// destination, money moves goal → destination. Either way it's exactly the
/// transfer the old doc comment said this screen would never offer a
/// shortcut for — now it does.
class _FundsSheet extends ConsumerStatefulWidget {
  const _FundsSheet({
    required this.goalAccountId,
    required this.isAdd,
    this.defaultCategoryId,
  });

  final int goalAccountId;
  final bool isAdd;
  final int? defaultCategoryId;

  @override
  ConsumerState<_FundsSheet> createState() => _FundsSheetState();
}

class _FundsSheetState extends ConsumerState<_FundsSheet> {
  final _amountController = AmountKeypadController();
  int? _otherAccountId;
  late int? _categoryId;
  bool _submitting = false;

  /// When the money moved — a deposit made before the goal was set up here
  /// earns interest from its real date.
  DateTime _date = DateTime.now();

  @override
  void initState() {
    super.initState();
    _categoryId = widget.defaultCategoryId;
  }

  @override
  void dispose() {
    _amountController.dispose();
    super.dispose();
  }

  void _showError(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _save() async {
    final amount = Money.tryParse(_amountController.text);
    if (amount == null || !amount.isPositive) {
      _showError(tr('Enter an amount greater than zero.'));
      return;
    }
    final otherId = _otherAccountId;
    if (otherId == null) {
      _showError(
        widget.isAdd ? tr('Choose a source account.') : tr('Choose where it goes.'),
      );
      return;
    }

    setState(() => _submitting = true);
    final navigator = Navigator.of(context);
    try {
      await ref
          .read(dbProvider)
          .addTransaction(
            type: TxType.transfer,
            accountId: widget.isAdd ? otherId : widget.goalAccountId,
            toAccountId: widget.isAdd ? widget.goalAccountId : otherId,
            amount: amount,
            date: _date,
            categoryId: widget.isAdd ? _categoryId : null,
          );
      if (!mounted) return;
      navigator.pop();
    } on ArgumentError catch (e) {
      if (!mounted) return;
      setState(() => _submitting = false);
      _showError(e.message?.toString() ?? tr('Could not save.'));
    } catch (_) {
      if (!mounted) return;
      setState(() => _submitting = false);
      _showError(tr('Could not save.'));
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    // Any account, goal or loan but this goal (GitHub #196): goals used as
    // pockets move money between each other, and a pocket can pay a loan.
    final accounts =
        (ref.watch(balanceAccountsProvider).valueOrNull ?? const [])
            .where((a) => a.id != widget.goalAccountId)
            .toList();
    final categories = widget.isAdd
        ? [
            ...ref
                    .watch(categoriesProvider(CategoryKind.expense))
                    .valueOrNull ??
                [],
            ...ref.watch(categoriesProvider(CategoryKind.income)).valueOrNull ??
                [],
          ]
        : const [];

    return Padding(
      padding: EdgeInsets.only(
        left: 20,
        right: 20,
        top: 8,
        bottom:
            MediaQuery.of(context).padding.bottom +
            MediaQuery.of(context).viewInsets.bottom +
            20,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            widget.isAdd ? tr('Add funds') : tr('Withdraw'),
            style: theme.textTheme.titleLarge?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 20),
          DropdownButtonFormField<int>(
            initialValue: _otherAccountId,
            isExpanded: true,
            decoration: InputDecoration(
              labelText: widget.isAdd ? tr('From') : tr('To'),
            ),
            items: [
              for (final a in accounts)
                DropdownMenuItem(
                  value: a.id,
                  child: Text(switch (a.type) {
                    AccountType.goal => tr('{0} · Goal', [a.name]),
                    AccountType.loan => tr('{0} · Loan', [a.name]),
                    _ => a.name,
                  }, overflow: TextOverflow.ellipsis),
                ),
            ],
            onChanged: (v) => setState(() => _otherAccountId = v),
          ),
          const SizedBox(height: 16),
          AmountKeypadField(
            controller: _amountController,
            autofocus: true,
            label: tr('Amount'),
            yieldTo: const [],
          ),
          const SizedBox(height: 12),
          _DateButton(
            date: _date,
            onChanged: (d) => setState(() => _date = d),
          ),
          if (widget.isAdd) ...[
            const SizedBox(height: 16),
            DropdownButtonFormField<int?>(
              initialValue: _categoryId,
              isExpanded: true,
              decoration: InputDecoration(
                labelText: tr('Category (optional)'),
              ),
              items: [
                const DropdownMenuItem(value: null, child: Tr('None')),
                for (final c in categories)
                  DropdownMenuItem(value: c.id, child: Text(c.name)),
              ],
              onChanged: (v) => setState(() => _categoryId = v),
            ),
          ],
          const SizedBox(height: 20),
          FilledButton(
            onPressed: _submitting ? null : _save,
            child: _submitting
                ? const SizedBox(
                    height: 22,
                    width: 22,
                    child: CircularProgressIndicator(strokeWidth: 2.4),
                  )
                : Text(widget.isAdd ? tr('Add funds') : tr('Withdraw')),
          ),
        ],
      ),
    );
  }
}

/// What to put aside each month to close [remaining] by [targetDate] —
/// null with no target date, or once it has passed. Rounded up to the
/// rupee so following it never falls a few paise short.
Money? _monthlyToReach(Money remaining, DateTime? targetDate) {
  if (targetDate == null || !remaining.isPositive) return null;
  final now = DateTime.now();
  if (!targetDate.isAfter(now)) return null;
  var months = (targetDate.year - now.year) * 12 + targetDate.month - now.month;
  if (months < 1) months = 1;
  final perMonthPaise = (remaining.paise / months / 100).ceil() * 100;
  return Money.fromPaise(perMonthPaise);
}


/// A date that defaults to today, tap to change.
class _DateButton extends StatelessWidget {
  const _DateButton({required this.date, required this.onChanged});

  final DateTime date;
  final ValueChanged<DateTime> onChanged;

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final isToday =
        date.year == now.year && date.month == now.month && date.day == now.day;
    return OutlinedButton.icon(
      key: const Key('goal-funds-date'),
      onPressed: () async {
        final picked = await showDatePicker(
          context: context,
          initialDate: date,
          firstDate: DateTime(now.year - 30),
          lastDate: now,
        );
        if (picked == null) return;
        // Today keeps the time of day, so it sorts after earlier entries.
        final sameDay = picked.year == now.year &&
            picked.month == now.month &&
            picked.day == now.day;
        onChanged(sameDay ? now : picked);
      },
      icon: const AppIcon(Icons.event_outlined, size: 18),
      label: Text(
        isToday ? tr('Today') : DateFormat('d MMM yyyy').format(date),
      ),
    );
  }
}

Future<void> _openInterestSheet(
  BuildContext context,
  int goalAccountId, {
  required Money suggested,
}) {
  return showAppSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
    ),
    builder: (_) => _InterestSheet(
      goalAccountId: goalAccountId,
      suggested: suggested,
    ),
  );
}

/// Record interest credited to the goal: real money in, counted as income
/// (see `AppDatabase.addGoalInterest`). Starts on the estimate not yet
/// recorded; the bank's statement has the exact figure.
class _InterestSheet extends ConsumerStatefulWidget {
  const _InterestSheet({required this.goalAccountId, required this.suggested});

  final int goalAccountId;
  final Money suggested;

  @override
  ConsumerState<_InterestSheet> createState() => _InterestSheetState();
}

class _InterestSheetState extends ConsumerState<_InterestSheet> {
  final _amountController = AmountKeypadController();
  DateTime _date = DateTime.now();
  int? _categoryId;
  bool _categoryChosen = false;
  bool _submitting = false;

  @override
  void initState() {
    super.initState();
    if (widget.suggested.isPositive) {
      _amountController.setAmount(widget.suggested);
    }
  }

  @override
  void dispose() {
    _amountController.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final amount = Money.tryParse(_amountController.text);
    final messenger = ScaffoldMessenger.of(context);
    if (amount == null || !amount.isPositive) {
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(content: Text(tr('Enter an amount greater than zero.'))),
        );
      return;
    }
    setState(() => _submitting = true);
    final navigator = Navigator.of(context);
    try {
      await ref
          .read(dbProvider)
          .addGoalInterest(
            goalAccountId: widget.goalAccountId,
            amount: amount,
            date: _date,
            categoryId: _categoryId,
          );
      if (!mounted) return;
      navigator.pop();
    } on ArgumentError catch (e) {
      if (!mounted) return;
      setState(() => _submitting = false);
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(content: Text(e.message?.toString() ?? tr('Could not save.'))),
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final categories =
        ref.watch(categoriesProvider(CategoryKind.income)).valueOrNull ??
        const [];
    // Starts on an income category called "Interest", if there is one.
    if (!_categoryChosen && _categoryId == null) {
      for (final c in categories) {
        if (c.name.toLowerCase().contains('interest')) {
          _categoryId = c.id;
          break;
        }
      }
    }

    return Padding(
      padding: EdgeInsets.only(
        left: 20,
        right: 20,
        top: 8,
        bottom:
            MediaQuery.of(context).padding.bottom +
            MediaQuery.of(context).viewInsets.bottom +
            20,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Tr(
            'Record interest',
            style: theme.textTheme.titleLarge?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 6),
          Tr(
            'Interest the bank credited to this goal. It counts as income and '
            'adds to the goal\'s balance.',
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 16),
          AmountKeypadField(
            controller: _amountController,
            autofocus: !widget.suggested.isPositive,
            label: tr('Interest'),
            yieldTo: const [],
          ),
          const SizedBox(height: 12),
          _DateButton(date: _date, onChanged: (d) => setState(() => _date = d)),
          const SizedBox(height: 16),
          DropdownButtonFormField<int?>(
            key: ValueKey('interest-category-$_categoryId'),
            initialValue: categories.any((c) => c.id == _categoryId)
                ? _categoryId
                : null,
            isExpanded: true,
            decoration: InputDecoration(labelText: tr('Category (optional)')),
            items: [
              const DropdownMenuItem(value: null, child: Tr('None')),
              for (final c in categories)
                DropdownMenuItem(value: c.id, child: Text(c.name)),
            ],
            onChanged: (v) => setState(() {
              _categoryId = v;
              _categoryChosen = true;
            }),
          ),
          const SizedBox(height: 20),
          FilledButton(
            key: const Key('goal-interest-save'),
            onPressed: _submitting ? null : _save,
            child: _submitting
                ? const SizedBox(
                    height: 22,
                    width: 22,
                    child: CircularProgressIndicator(strokeWidth: 2.4),
                  )
                : const Tr('Record interest'),
          ),
        ],
      ),
    );
  }
}
