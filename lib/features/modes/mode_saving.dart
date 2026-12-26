import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../core/money.dart';
import '../../core/widgets/app_surfaces.dart';
import '../../core/widgets/money_text.dart';
import '../../data/database.dart';
import '../../data/mode_providers.dart';
import '../../data/modes_db.dart';
import '../../data/providers.dart';
import '../../data/tables.dart';
import '../savings/savings_goal_detail_screen.dart' show openGoalFunds;
import '../../core/l10n/l10n.dart';

/// [m] inside a sentence, hidden along with every other amount.
String modeAmount(BuildContext context, Money m) =>
    AmountVisibilityScope.of(context) ? '••••' : MoneyFormat.symbol(m);

/// Saving up for a trip before it starts: set it up, then how far it's got.
/// A trip that began or ended only shows what's still in the goal.
class ModeSavingCard extends ConsumerWidget {
  const ModeSavingCard({required this.mode, super.key});

  final ModeRow mode;

  /// Whether there's anything to show for [mode].
  static bool shows(WidgetRef ref, ModeRow mode) {
    final saving = ref.watch(modeSavingProvider(mode.id));
    if (mode.status == ModeStatus.planned) return true;
    return saving != null && saving.goal.saved.isPositive;
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final saving = ref.watch(modeSavingProvider(mode.id));
    final muted = theme.textTheme.bodyMedium?.copyWith(
      color: cs.onSurfaceVariant,
    );

    if (saving == null) {
      return AppCard(
        margin: EdgeInsets.zero,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Tr(
                'Save up for it',
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 4),
              Tr(
                'Set how much you need. XPENC works out the monthly amount '
                'and can move it for you.',
                style: muted,
              ),
              const SizedBox(height: 12),
              FilledButton.tonalIcon(
                onPressed: () => showModeSavingSheet(context, mode),
                icon: const AppIcon(Icons.savings_outlined),
                label: const Tr('Start saving'),
              ),
            ],
          ),
        ),
      );
    }

    final goal = saving.goal;
    final planned = mode.status == ModeStatus.planned;
    final rule = saving.rule;
    final auto = rule != null && rule.isActive;
    final left = goal.detail.targetAmount - goal.saved;
    final String line;
    if (!planned) {
      line = tr('Still in the goal. Take it out when you need it.');
    } else if (goal.reached) {
      line = tr('All saved. You are ready to go.');
    } else if (auto) {
      line = tr('{0} moves in on {1}, then every month', [
        modeAmount(context, rule.amount),
        DateFormat('d MMM yyyy').format(rule.nextDueDate),
      ]);
    } else {
      line = tr('{0} to go', [modeAmount(context, left)]);
    }

    return AppCard(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            InkWell(
              onTap: () => context.push('/more/goals/goal/${goal.account.id}'),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Tr(
                          'Saved',
                          style: theme.textTheme.labelLarge?.copyWith(
                            color: cs.onSurfaceVariant,
                          ),
                        ),
                        FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: Alignment.centerLeft,
                          child: MoneyText(
                            goal.saved,
                            style: theme.textTheme.headlineSmall?.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (planned)
                    Text(
                      tr('of {0}', [
                        modeAmount(context, goal.detail.targetAmount),
                      ]),
                      style: muted,
                    ),
                  const SizedBox(width: 4),
                  AppIcon(
                    Icons.chevron_right_rounded,
                    color: cs.onSurfaceVariant,
                  ),
                ],
              ),
            ),
            if (planned) ...[
              const SizedBox(height: 10),
              ClipRRect(
                borderRadius: BorderRadius.circular(999),
                child: LinearProgressIndicator(
                  value: goal.fraction,
                  minHeight: 8,
                  color: Color(mode.colorValue),
                  backgroundColor: cs.surfaceContainerHighest,
                ),
              ),
            ],
            const SizedBox(height: 8),
            Text(line, style: muted),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                if (planned && !goal.reached)
                  FilledButton.tonal(
                    onPressed: () =>
                        openGoalFunds(context, goal.account.id, isAdd: true),
                    child: const Tr('Add money'),
                  ),
                if (goal.saved.isPositive && (!planned || goal.reached))
                  FilledButton.tonal(
                    onPressed: () =>
                        openGoalFunds(context, goal.account.id, isAdd: false),
                    child: const Tr('Take it out'),
                  ),
                if (planned)
                  TextButton(
                    onPressed: () => showModeSavingSheet(context, mode),
                    child: const Tr('Change the plan'),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

Future<void> showModeSavingSheet(BuildContext context, ModeRow mode) =>
    showAppSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (_) => _SavingSheet(mode: mode),
    );

class _SavingSheet extends ConsumerStatefulWidget {
  const _SavingSheet({required this.mode});

  final ModeRow mode;

  @override
  ConsumerState<_SavingSheet> createState() => _SavingSheetState();
}

class _SavingSheetState extends ConsumerState<_SavingSheet> {
  final _target = TextEditingController();
  final _monthly = TextEditingController();

  /// Once they type a monthly amount it stops following the target.
  bool _monthlyTyped = false;
  bool _auto = true;
  int? _from;
  DateTime? _by;
  late DateTime _first;
  bool _saving = false;

  /// A goal that's already there, instead of a new one.
  int? _goalId;

  ModeRow get mode => widget.mode;

  static String _plain(Money m) => m.paise % 100 == 0
      ? '${m.paise ~/ 100}'
      : (m.paise / 100).toStringAsFixed(2);

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    _first = DateTime(now.year, now.month + 1);
    _by = mode.startDate;
    final saving = ref.read(modeSavingProvider(mode.id));
    if (saving != null) {
      _goalId = saving.goal.account.id;
      _target.text = _plain(saving.goal.detail.targetAmount);
      _by = saving.goal.detail.targetDate ?? _by;
      final rule = saving.rule;
      _auto = rule != null && rule.isActive;
      if (rule != null) {
        _from = rule.accountId;
        if (rule.isActive) {
          _first = rule.nextDueDate;
          _monthly.text = _plain(rule.amount);
          _monthlyTyped = true;
        }
      }
    } else {
      final suggested = ref.read(modeSuggestedSavingProvider(mode.id));
      if (suggested != null) _target.text = _plain(suggested);
    }
    // With the trip a few days off there's no first of the month left.
    if (_by != null && !_first.isBefore(_by!)) {
      _first = DateTime(now.year, now.month, now.day);
    }
    _suggest();
  }

  @override
  void dispose() {
    _target.dispose();
    _monthly.dispose();
    super.dispose();
  }

  GoalProgress? get _goal =>
      _goalId == null ? null : ref.read(goalProgressProvider(_goalId!));

  Money get _remaining {
    final target = Money.tryParse(_target.text.trim()) ?? const Money.zero();
    return target - (_goal?.saved ?? const Money.zero());
  }

  void _suggest() {
    if (_monthlyTyped) return;
    final each = tripMonthlySaving(_remaining, _first, _by);
    _monthly.text = each == null ? '' : _plain(each);
  }

  Future<void> _pickDate({required bool first}) async {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final current = first ? _first : (_by ?? today);
    final picked = await showDatePicker(
      context: context,
      initialDate: current.isBefore(today) ? today : current,
      firstDate: today,
      lastDate: DateTime(now.year + 30),
    );
    if (picked == null || !mounted) return;
    setState(() {
      first ? _first = picked : _by = picked;
      _suggest();
    });
  }

  Future<void> _save() async {
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    final db = ref.read(dbProvider);
    setState(() => _saving = true);
    try {
      await db.saveForMode(
        modeId: mode.id,
        target: Money.tryParse(_target.text.trim()) ?? const Money.zero(),
        by: _by,
        existingGoalId: _goalId,
        auto: _auto,
        fromAccountId: _from,
        monthly: Money.tryParse(_monthly.text.trim()),
        firstDeposit: _first,
      );
      // A first deposit dated today goes in now, not on the next launch.
      await db.runDueRecurringRules();
      if (navigator.mounted) navigator.pop();
    } on ArgumentError catch (e) {
      messenger.showSnackBar(
        SnackBar(content: Text(e.message?.toString() ?? tr('Could not save'))),
      );
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final day = DateFormat('d MMM yyyy');
    final goals = ref.watch(goalProgressListProvider);
    final accounts = [
      for (final a
          in ref.watch(balanceAccountsProvider).valueOrNull ??
              const <AccountRow>[])
        if (a.type != AccountType.goal &&
            a.type != AccountType.loan &&
            a.type != AccountType.card &&
            a.currencyCode == null)
          a,
    ];
    final deposits = tripDepositCount(_first, _by);
    final monthly = Money.tryParse(_monthly.text.trim());
    final short =
        deposits != null &&
        monthly != null &&
        monthly.paise * deposits < _remaining.paise;
    final hint = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    const money = TextInputType.numberWithOptions(decimal: true);

    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(
        20,
        4,
        20,
        20 + MediaQuery.viewInsetsOf(context).bottom,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            tr('Save for {0}', [mode.name]),
            style: theme.textTheme.titleLarge,
          ),
          const SizedBox(height: 16),
          TextField(
            key: const Key('tripSavingTarget'),
            controller: _target,
            keyboardType: money,
            decoration: InputDecoration(
              labelText: tr('How much you need'),
              prefixText: MoneyFormat.inputPrefix,
            ),
            onChanged: (_) => setState(_suggest),
          ),
          const SizedBox(height: 12),
          OutlinedButton.icon(
            onPressed: () => _pickDate(first: false),
            icon: const AppIcon(Icons.event_outlined, size: 18),
            label: Text(
              _by == null
                  ? tr('Ready by: pick a date')
                  : tr('Ready by {0}', [day.format(_by!)]),
            ),
          ),
          // Once it has a goal, that's the one the plan changes.
          if (goals.isNotEmpty &&
              ref.watch(modeSavingProvider(mode.id)) == null) ...[
            const SizedBox(height: 12),
            DropdownButtonFormField<int?>(
              initialValue: goals.any((g) => g.account.id == _goalId)
                  ? _goalId
                  : null,
              isExpanded: true,
              decoration: InputDecoration(labelText: tr('Goal')),
              items: [
                const DropdownMenuItem(value: null, child: Tr('A new goal')),
                for (final g in goals)
                  DropdownMenuItem(
                    value: g.account.id,
                    child: Text(g.account.name),
                  ),
              ],
              onChanged: (v) => setState(() {
                _goalId = v;
                _suggest();
              }),
            ),
          ],
          const SizedBox(height: 8),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            value: _auto,
            onChanged: (v) => setState(() => _auto = v),
            title: const Tr('Save automatically'),
            subtitle: const Tr('Every month, until the trip starts'),
          ),
          if (_auto) ...[
            DropdownButtonFormField<int>(
              key: const Key('tripSavingFrom'),
              initialValue: accounts.any((a) => a.id == _from) ? _from : null,
              isExpanded: true,
              decoration: InputDecoration(labelText: tr('From')),
              items: [
                for (final a in accounts)
                  DropdownMenuItem(value: a.id, child: Text(a.name)),
              ],
              onChanged: (v) => setState(() => _from = v),
            ),
            const SizedBox(height: 12),
            TextField(
              key: const Key('tripSavingMonthly'),
              controller: _monthly,
              keyboardType: money,
              decoration: InputDecoration(
                labelText: tr('Each month'),
                prefixText: MoneyFormat.inputPrefix,
              ),
              onChanged: (_) => setState(() => _monthlyTyped = true),
            ),
            const SizedBox(height: 12),
            OutlinedButton.icon(
              onPressed: () => _pickDate(first: true),
              icon: const AppIcon(Icons.event_repeat_rounded, size: 18),
              label: Text(tr('First on {0}', [day.format(_first)])),
            ),
            if (deposits != null) ...[
              const SizedBox(height: 8),
              Text(
                deposits == 0
                    ? tr('That first date is too late to save before the trip.')
                    : short
                    ? tr(
                        "At this amount it won't be ready in time: {0} deposits "
                        'before {1}.',
                        [deposits, day.format(_by!)],
                      )
                    : plural(
                        deposits,
                        'Ready in time, with 1 deposit.',
                        'Ready in time, with {0} deposits.',
                      ),
                style: deposits == 0 || short
                    ? hint?.copyWith(color: theme.colorScheme.error)
                    : hint,
              ),
            ],
          ],
          const SizedBox(height: 20),
          FilledButton(
            onPressed: _saving ? null : _save,
            child: const Tr('Save the plan'),
          ),
        ],
      ),
    );
  }
}
