import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../core/app_icons.dart';
import '../../core/loan_amortization.dart';
import '../../core/money.dart';
import '../../core/theme/app_colors.dart';
import '../../core/widgets/amount_keypad_field.dart';
import '../../core/widgets/app_surfaces.dart';
import '../../core/widgets/module_shortcuts.dart';
import '../../core/widgets/custom_icon_badge.dart';
import '../../data/database.dart';
import '../../data/providers.dart';
import '../../data/tables.dart';
import '../../core/widgets/nav_bar_inset.dart';
import '../../core/l10n/l10n.dart';
import 'goal_interest.dart';

const _presetColors = <int>[
  0xFF16A34A,
  0xFF2563EB,
  0xFFDC2626,
  0xFFA855F7,
  0xFFF97316,
  0xFF0EA5E9,
  0xFF78716C,
  0xFFEC4899,
];

const _iconKeys = <String>[
  'savings',
  'travel',
  'education',
  'shopping',
  'health',
  'gift',
  'card',
  'other',
];

/// Goals & Loans hub — two-tab screen combining savings goals (Goals tab) with
/// loan tracking (Loans tab). Goals are [AccountType.goal]; loans are
/// [AccountType.loan]. Both are real accounts in the ledger.
class SavingsGoalsScreen extends ConsumerStatefulWidget {
  const SavingsGoalsScreen({super.key});

  @override
  ConsumerState<SavingsGoalsScreen> createState() => _SavingsGoalsScreenState();
}

class _SavingsGoalsScreenState extends ConsumerState<SavingsGoalsScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tabController;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 2, vsync: this);
    _tabController.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isGoalsTab = _tabController.index == 0;

    return Scaffold(
      appBar: AppTopBar(
        title: const Tr('Goals & Loans'),
        actions: [
          IconButton(
            tooltip: tr('Archived goals & loans'),
            icon: const AppIcon(Icons.inventory_2_outlined),
            onPressed: () => context.push('/more/goals/archived'),
          ),
        ],
        bottom: TabBar(
          controller: _tabController,
          tabs: [
            Tab(text: tr('Goals')),
            Tab(text: tr('Loans')),
          ],
        ),
      ),
      body: Column(
        children: [
          ModuleShortcuts([
            ModuleShortcut(
              Icons.account_balance_wallet_outlined,
              tr('Accounts'),
              '/more/accounts',
            ),
            ModuleShortcut(Icons.autorenew_rounded, tr('Auto'), '/more/auto'),
            ModuleShortcut(
              Icons.request_quote_outlined,
              tr('Loan EMI'),
              '/more/calculators/loan',
            ),
            ModuleShortcut(
              Icons.trending_up_rounded,
              tr('SIP & Lumpsum'),
              '/more/calculators/sip',
            ),
          ], padding: EdgeInsets.fromLTRB(20, 10, 20, 0)),
          Expanded(
            child: TabBarView(
              controller: _tabController,
              children: const [_GoalsTab(), _LoansTab()],
            ),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton(
        tooltip: isGoalsTab ? tr('New goal') : tr('New loan'),
        onPressed: isGoalsTab
            ? () => _openNewGoalChoice(context)
            : () => _openLoanEditor(context),
        child: const AppIcon(Icons.add),
      ),
    );
  }
}

// ── Goals tab ────────────────────────────────────────────────────────────────

class _GoalsTab extends ConsumerWidget {
  const _GoalsTab();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final detailsAsync = ref.watch(goalDetailsProvider);
    final progress = ref.watch(goalProgressListProvider);

    return detailsAsync.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (_, _) => Center(
        child: Tr(
          "Couldn't load savings goals.",
          style: theme.textTheme.bodyMedium?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      ),
      data: (_) {
        if (progress.isEmpty) {
          return Padding(
            padding: const EdgeInsets.fromLTRB(32, 48, 32, 24),
            child: Column(
              children: [
                AppIcon(
                  Icons.savings_outlined,
                  size: 48,
                  color: theme.colorScheme.onSurfaceVariant,
                ),
                const SizedBox(height: 16),
                Tr(
                  'No savings goals yet — tap + to set one, either fresh '
                  'or by turning an account you already have into a goal.',
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          );
        }
        return ListView.builder(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 96).plusNavBar(context),
          itemCount: progress.length,
          itemBuilder: (context, i) => _GoalCard(progress: progress[i]),
        );
      },
    );
  }
}

class _GoalCard extends StatelessWidget {
  const _GoalCard({required this.progress});

  final GoalProgress progress;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final account = progress.account;
    final detail = progress.detail;
    final color = Color(account.colorValue);
    final daysLeft = detail.targetDate?.difference(DateTime.now()).inDays;

    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: AppCard(
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => context.push('/more/goals/goal/${account.id}'),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      width: 40,
                      height: 40,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: color.withValues(alpha: 0.14),
                        shape: BoxShape.circle,
                      ),
                      child: IconWell(
                        AppIcons.resolve(account.iconKey),
                        color: color,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        account.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodyLarge?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    if (progress.reached)
                      AppIcon(
                        Icons.check_circle_rounded,
                        color: AppColors.income,
                        size: 20,
                      ),
                  ],
                ),
                const SizedBox(height: 14),
                ClipRRect(
                  borderRadius: BorderRadius.circular(999),
                  child: LinearProgressIndicator(
                    value: progress.fraction,
                    minHeight: 8,
                    backgroundColor: theme.colorScheme.surfaceContainerHighest,
                    color: color,
                  ),
                ),
                const SizedBox(height: 10),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Flexible(
                      child: Text.rich(
                        TextSpan(
                          children: [
                            TextSpan(
                              text: MoneyFormat.symbol(progress.saved),
                              style: theme.textTheme.bodyMedium?.copyWith(
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            TextSpan(
                              text:
                                  tr(' of {0}', [MoneyFormat.symbol(detail.targetAmount)]),
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: theme.colorScheme.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    if (daysLeft != null) ...[
                      const SizedBox(width: 8),
                      Text(
                        daysLeft >= 0 ? tr('{0} days left', [daysLeft]) : tr('Past due'),
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: daysLeft >= 0
                              ? theme.colorScheme.onSurfaceVariant
                              : AppColors.expense,
                        ),
                      ),
                    ],
                  ],
                ),
                if (_termsLine(detail) case final line?) ...[
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      AppIcon(
                        detail.lockUntil != null &&
                                detail.lockUntil!.isAfter(DateTime.now())
                            ? Icons.lock_outline_rounded
                            : Icons.percent_rounded,
                        size: 14,
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          line,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// "7.1% · quarterly · locked till Mar 2028" — a deposit-like goal's terms
/// at a glance; null for a plain goal.
String? _termsLine(GoalDetailRow detail) {
  final parts = <String>[];
  final rate = detail.interestRatePct;
  if (rate != null) {
    parts.add(
      '${formatRatePct(rate)} · '
      '${tr(compoundingLabel(effectiveCompounding(detail.compounding)))}',
    );
  }
  final lock = detail.lockUntil;
  if (lock != null) {
    parts.add(
      lock.isAfter(DateTime.now())
          ? tr('locked till {0}', [DateFormat('MMM yyyy').format(lock)])
          : tr('matured {0}', [DateFormat('MMM yyyy').format(lock)]),
    );
  }
  return parts.isEmpty ? null : parts.join(' · ');
}

// ── Loans tab ────────────────────────────────────────────────────────────────

class _LoansTab extends ConsumerWidget {
  const _LoansTab();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final detailsAsync = ref.watch(loanDetailsProvider);
    final loans = ref.watch(loanProgressListProvider);

    return detailsAsync.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (_, _) => Center(
        child: Tr(
          "Couldn't load loans.",
          style: theme.textTheme.bodyMedium?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      ),
      data: (_) {
        if (loans.isEmpty) {
          return Padding(
            padding: const EdgeInsets.fromLTRB(32, 48, 32, 24),
            child: Column(
              children: [
                AppIcon(
                  Icons.account_balance_outlined,
                  size: 48,
                  color: theme.colorScheme.onSurfaceVariant,
                ),
                const SizedBox(height: 16),
                Tr(
                  'No loans tracked yet — tap + to add a loan you have taken.',
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          );
        }
        return ListView.builder(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 96).plusNavBar(context),
          itemCount: loans.length,
          itemBuilder: (context, i) => _LoanCard(loan: loans[i]),
        );
      },
    );
  }
}

class _LoanCard extends StatelessWidget {
  const _LoanCard({required this.loan});

  final LoanProgress loan;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final account = loan.account;
    final color = Color(account.colorValue);
    final paid = loan.fraction;

    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: AppCard(
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => context.push('/more/goals/loan/${account.id}'),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      width: 40,
                      height: 40,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: color.withValues(alpha: 0.14),
                        shape: BoxShape.circle,
                      ),
                      child: IconWell(
                        AppIcons.resolve(account.iconKey),
                        color: color,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        account.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodyLarge?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    if (loan.outstanding.isZero)
                      AppIcon(
                        Icons.check_circle_rounded,
                        color: AppColors.income,
                        size: 20,
                      ),
                  ],
                ),
                const SizedBox(height: 14),
                ClipRRect(
                  borderRadius: BorderRadius.circular(999),
                  child: LinearProgressIndicator(
                    value: paid,
                    minHeight: 8,
                    backgroundColor: theme.colorScheme.surfaceContainerHighest,
                    color: color,
                  ),
                ),
                const SizedBox(height: 10),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Flexible(
                      child: Text.rich(
                        TextSpan(
                          children: [
                            TextSpan(
                              text: MoneyFormat.symbol(loan.outstanding),
                              style: theme.textTheme.bodyMedium?.copyWith(
                                fontWeight: FontWeight.w700,
                                color: AppColors.expense,
                              ),
                            ),
                            TextSpan(
                              text:
                                  tr(' of {0} left', [MoneyFormat.symbol(loan.principal)]),
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: theme.colorScheme.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    if (loan.detail.emiAmount != null) ...[
                      const SizedBox(width: 8),
                      Text(
                        tr('EMI {0}', [MoneyFormat.compact(loan.detail.emiAmount!)]),
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// ── New goal choice ──────────────────────────────────────────────────────────

enum _NewGoalChoice { fresh, fromAccount }

Future<void> _openNewGoalChoice(BuildContext context) async {
  final theme = Theme.of(context);
  final choice = await showAppSheet<_NewGoalChoice>(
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
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 8),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Tr(
                'New goal',
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ),
          AppListTile(
            leading: const AppIcon(Icons.add_circle_outline_rounded),
            title: const Tr('Start fresh'),
            subtitle: const Tr('A new goal, empty until you fund it.'),
            onTap: () => Navigator.of(sheetContext).pop(_NewGoalChoice.fresh),
          ),
          AppListTile(
            leading: const AppIcon(Icons.savings_outlined),
            title: const Tr('Turn an account into a goal'),
            subtitle: const Tr(
              'Move its balance in and set it aside for this.',
            ),
            onTap: () =>
                Navigator.of(sheetContext).pop(_NewGoalChoice.fromAccount),
          ),
          const SizedBox(height: 8),
        ],
      ),
    ),
  );
  if (choice == null || !context.mounted) return;
  await _openGoalEditor(
    context,
    fromExistingAccount: choice == _NewGoalChoice.fromAccount,
  );
}

Future<void> _openGoalEditor(
  BuildContext context, {
  GoalProgress? existing,
  bool fromExistingAccount = false,
}) {
  return showAppSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
    ),
    builder: (_) => _GoalEditorSheet(
      existing: existing,
      fromExistingAccount: fromExistingAccount,
    ),
  );
}

class _GoalEditorSheet extends ConsumerStatefulWidget {
  const _GoalEditorSheet({this.existing, this.fromExistingAccount = false});

  final GoalProgress? existing;
  final bool fromExistingAccount;

  @override
  ConsumerState<_GoalEditorSheet> createState() => _GoalEditorSheetState();
}

class _GoalEditorSheetState extends ConsumerState<_GoalEditorSheet> {
  late final TextEditingController _nameController;
  final _nameFocus = FocusNode();
  late final AmountKeypadController _amountController;
  late final TextEditingController _notesController;
  late int _colorValue;
  late String _iconKey;
  int? _sourceAccountId;
  DateTime? _targetDate;
  int? _categoryId;
  bool _submitting = false;

  /// A rate makes this a deposit-like goal — a fixed or recurring deposit,
  /// a savings scheme — whose interest the goal page estimates.
  late final TextEditingController _rateController;
  GoalCompounding _compounding = GoalCompounding.quarterly;
  DateTime? _lockUntil;
  late final TextEditingController _penaltyController;

  bool get _isEdit => widget.existing != null;
  bool get _fromExistingAccount => !_isEdit && widget.fromExistingAccount;

  @override
  void initState() {
    super.initState();
    final existing = widget.existing;
    _nameController = TextEditingController(text: existing?.account.name ?? '');
    _amountController = AmountKeypadController();
    if (existing != null) {
      _amountController.setAmount(existing.detail.targetAmount);
    }
    _notesController = TextEditingController(
      text: existing?.detail.notes ?? '',
    );
    _colorValue = existing?.account.colorValue ?? _presetColors.first;
    _iconKey = existing?.account.iconKey ?? _iconKeys.first;
    _targetDate = existing?.detail.targetDate;
    _categoryId = existing?.detail.categoryId;
    final rate = existing?.detail.interestRatePct;
    _rateController = TextEditingController(
      text: rate == null ? '' : formatRatePct(rate).replaceAll('%', ''),
    );
    _compounding = effectiveCompounding(existing?.detail.compounding);
    _lockUntil = existing?.detail.lockUntil;
    final penalty = existing?.detail.earlyPenaltyPct;
    _penaltyController = TextEditingController(
      text: penalty == null ? '' : formatRatePct(penalty).replaceAll('%', ''),
    );
  }

  @override
  void dispose() {
    _nameController.dispose();
    _nameFocus.dispose();
    _amountController.dispose();
    _notesController.dispose();
    _rateController.dispose();
    _penaltyController.dispose();
    super.dispose();
  }

  void _showError(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  bool get _hasRate => _rateController.text.trim().isNotEmpty;

  Future<void> _pickLockUntil() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: _lockUntil ?? DateTime(now.year + 1, now.month, now.day),
      firstDate: DateTime(now.year - 30),
      lastDate: DateTime(now.year + 50),
    );
    if (picked == null) return;
    setState(() => _lockUntil = picked);
  }

  Future<void> _pickTargetDate() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: _targetDate ?? now,
      firstDate: now,
      lastDate: DateTime(now.year + 30),
    );
    if (picked == null) return;
    setState(() => _targetDate = picked);
  }

  void _onSourceAccountChanged(int? id) {
    setState(() {
      _sourceAccountId = id;
      if (id != null && _nameController.text.trim().isEmpty) {
        final account = ref.read(accountMapProvider)[id];
        if (account != null) _nameController.text = account.name;
      }
    });
  }

  Future<void> _save() async {
    final name = _nameController.text.trim();
    if (name.isEmpty) {
      _showError(tr('Give the goal a name.'));
      return;
    }
    final amount = Money.tryParse(_amountController.text);
    if (amount == null || !amount.isPositive) {
      _showError(tr('Enter a target amount greater than zero.'));
      return;
    }
    if (_fromExistingAccount && _sourceAccountId == null) {
      _showError(tr('Pick the account to turn into this goal.'));
      return;
    }
    double? rate;
    if (_hasRate) {
      rate = double.tryParse(_rateController.text.trim().replaceAll(',', '.'));
      if (rate == null) {
        _showError(tr('Enter the interest rate as a number, e.g. 7.1.'));
        return;
      }
    }
    double? penalty;
    final penaltyText = _penaltyController.text.trim();
    if (_lockUntil != null && penaltyText.isNotEmpty) {
      penalty = double.tryParse(penaltyText.replaceAll(',', '.'));
      if (penalty == null) {
        _showError(tr('Enter the penalty as a number, e.g. 1.'));
        return;
      }
    }

    setState(() => _submitting = true);
    final db = ref.read(dbProvider);
    final navigator = Navigator.of(context);
    final notes = _notesController.text.trim();
    try {
      if (_isEdit) {
        await db.updateGoal(
          accountId: widget.existing!.account.id,
          name: name,
          targetAmount: amount,
          targetDate: _targetDate,
          colorValue: _colorValue,
          iconKey: _iconKey,
          categoryId: _categoryId,
          notes: notes.isEmpty ? null : notes,
          interestRatePct: rate,
          compounding: _compounding,
          lockUntil: _lockUntil,
          earlyPenaltyPct: penalty,
        );
      } else {
        final goalAccountId = await db.addGoal(
          name: name,
          targetAmount: amount,
          targetDate: _targetDate,
          colorValue: _colorValue,
          iconKey: _iconKey,
          categoryId: _categoryId,
          notes: notes.isEmpty ? null : notes,
          interestRatePct: rate,
          compounding: _compounding,
          lockUntil: _lockUntil,
          earlyPenaltyPct: penalty,
        );
        if (_fromExistingAccount && mounted) {
          await _fundFromSourceAccount(db, goalAccountId);
        }
      }
      if (!mounted) return;
      navigator.pop();
    } on ArgumentError catch (e) {
      if (!mounted) return;
      setState(() => _submitting = false);
      _showError(e.message?.toString() ?? tr('Could not save the goal.'));
    } catch (_) {
      if (!mounted) return;
      setState(() => _submitting = false);
      _showError(tr('Could not save the goal.'));
    }
  }

  Future<void> _fundFromSourceAccount(AppDatabase db, int goalAccountId) async {
    final sourceId = _sourceAccountId;
    if (sourceId == null) return;
    final source = ref.read(accountMapProvider)[sourceId];
    if (source == null || !source.currentBalance.isPositive) return;

    final move = await showAppDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Tr('Move the balance in?'),
        content: Text(
          tr('Transfer {0} from '
          '"{1}" into this goal now?', [MoneyFormat.symbol(source.currentBalance), source.name]),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Tr('Not now'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Tr('Move it'),
          ),
        ],
      ),
    );
    if (move == true) {
      await db.addTransaction(
        type: TxType.transfer,
        accountId: sourceId,
        toAccountId: goalAccountId,
        amount: source.currentBalance,
        date: DateTime.now(),
      );
    }
    if (!mounted) return;

    final archive = await showAppDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(tr('Archive "{0}"?', [source.name])),
        content: const Tr(
          'It stays in your history — this only hides it from active '
          "accounts, if you don't need it day-to-day anymore.",
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Tr('Keep it'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Tr('Archive'),
          ),
        ],
      ),
    );
    if (archive == true) {
      await db.archiveAccount(sourceId);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final categories = [
      ...ref.watch(categoriesProvider(CategoryKind.expense)).valueOrNull ?? [],
      ...ref.watch(categoriesProvider(CategoryKind.income)).valueOrNull ?? [],
    ];

    return Padding(
      padding: EdgeInsets.only(
        left: 20,
        right: 20,
        bottom:
            MediaQuery.of(context).padding.bottom +
            MediaQuery.of(context).viewInsets.bottom +
            20,
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              _isEdit
                  ? tr('Edit goal')
                  : _fromExistingAccount
                  ? tr('Turn an account into a goal')
                  : tr('New savings goal'),
              style: theme.textTheme.headlineSmall?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 20),
            if (_fromExistingAccount) ...[
              _SourceAccountPicker(
                selected: _sourceAccountId,
                onChanged: _onSourceAccountChanged,
              ),
              const SizedBox(height: 16),
            ],
            TextField(
              controller: _nameController,
              focusNode: _nameFocus,
              autofocus: !_isEdit,
              textCapitalization: TextCapitalization.words,
              maxLength: 60,
              decoration: InputDecoration(
                labelText: tr('Name'),
                hintText: tr('e.g. Emergency fund, Goa trip'),
                counterText: '',
              ),
            ),
            const SizedBox(height: 16),
            AmountKeypadField(
              controller: _amountController,
              label: tr('Target amount'),
              hintText: '0.00',
              yieldTo: [_nameFocus],
            ),
            const SizedBox(height: 16),
            DropdownButtonFormField<int?>(
              initialValue: _categoryId,
              isExpanded: true,
              decoration: InputDecoration(
                labelText: tr('Category (optional)'),
                helperText: tr('Tag contributions to this category.'),
              ),
              items: [
                const DropdownMenuItem(value: null, child: Tr('None')),
                for (final c in categories)
                  DropdownMenuItem(value: c.id, child: Text(c.name)),
              ],
              onChanged: (v) => setState(() => _categoryId = v),
            ),
            const SizedBox(height: 16),
            OutlinedButton.icon(
              onPressed: _pickTargetDate,
              icon: const AppIcon(Icons.event_outlined, size: 18),
              label: Text(
                _targetDate == null
                    ? tr('Target date (optional)')
                    : DateFormat('d MMM yyyy').format(_targetDate!),
              ),
            ),
            if (_targetDate != null)
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton(
                  onPressed: () => setState(() => _targetDate = null),
                  child: const Tr('Clear date'),
                ),
              ),
            const SizedBox(height: 20),
            ..._interestFields(theme),
            const SizedBox(height: 16),
            TextField(
              controller: _notesController,
              maxLines: 3,
              maxLength: 500,
              decoration: InputDecoration(
                labelText: tr('Notes (optional)'),
                hintText:
                    tr('What this goal is for, or anything else worth noting'),
                alignLabelWithHint: true,
              ),
            ),
            const SizedBox(height: 12),
            _fieldLabel(theme, tr('Colour')),
            const SizedBox(height: 12),
            Wrap(
              spacing: 14,
              runSpacing: 14,
              children: [for (final c in _presetColors) _colorDot(theme, c)],
            ),
            const SizedBox(height: 24),
            _fieldLabel(theme, tr('Icon')),
            const SizedBox(height: 12),
            Wrap(
              spacing: 12,
              runSpacing: 12,
              children: [for (final k in _iconKeys) _iconTile(theme, k)],
            ),
            const SizedBox(height: 28),
            FilledButton(
              onPressed: _submitting ? null : _save,
              child: _submitting
                  ? const SizedBox(
                      height: 22,
                      width: 22,
                      child: CircularProgressIndicator(strokeWidth: 2.4),
                    )
                  : const Tr('Save'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _fieldLabel(ThemeData theme, String text) {
    return Text(
      text.toUpperCase(),
      style: theme.textTheme.labelSmall?.copyWith(
        color: theme.colorScheme.onSurfaceVariant,
        fontWeight: FontWeight.w700,
        letterSpacing: 1.1,
      ),
    );
  }

  Widget _colorDot(ThemeData theme, int value) {
    final selected = _colorValue == value;
    return GestureDetector(
      onTap: () => setState(() => _colorValue = value),
      child: Container(
        width: 40,
        height: 40,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: Color(value),
          shape: BoxShape.circle,
          border: selected
              ? Border.all(color: theme.colorScheme.onSurface, width: 2.5)
              : null,
        ),
        child: selected
            ? const AppIcon(Icons.check_rounded, color: Colors.white, size: 20)
            : null,
      ),
    );
  }

  Widget _iconTile(ThemeData theme, String key) {
    final selected = _iconKey == key;
    final color = Color(_colorValue);
    return GestureDetector(
      onTap: () => setState(() => _iconKey = key),
      child: Container(
        width: 52,
        height: 52,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: selected
              ? color.withValues(alpha: 0.15)
              : theme.colorScheme.surface,
          shape: BoxShape.circle,
          border: Border.all(
            color: selected ? color : theme.colorScheme.outline,
            width: selected ? 2.5 : 1,
          ),
        ),
        child: IconWell(
          AppIcons.resolve(key),
          color: selected ? color : theme.colorScheme.onSurfaceVariant,
        ),
      ),
    );
  }

  /// Interest and lock-in: for a goal that's really a deposit or scheme.
  /// All optional — a plain savings goal leaves them empty.
  List<Widget> _interestFields(ThemeData theme) {
    final cs = theme.colorScheme;
    final lockEnded =
        _lockUntil != null && !_lockUntil!.isAfter(DateTime.now());
    return [
      _fieldLabel(theme, tr('Interest & lock-in (optional)')),
      const SizedBox(height: 4),
      Text(
        tr('For a fixed deposit, recurring deposit or savings scheme. The '
            'goal page then estimates the interest and what it matures to.'),
        style: theme.textTheme.bodySmall?.copyWith(color: cs.onSurfaceVariant),
      ),
      const SizedBox(height: 12),
      Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: TextField(
              key: const Key('goal-rate'),
              controller: _rateController,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(
                labelText: tr('Interest rate'),
                hintText: '7.1',
                suffixText: tr('% / yr'),
              ),
            ),
          ),
          if (_hasRate) ...[
            const SizedBox(width: 12),
            Expanded(
              child: DropdownButtonFormField<GoalCompounding>(
                key: const Key('goal-compounding'),
                initialValue: _compounding,
                isExpanded: true,
                decoration: InputDecoration(labelText: tr('Compounds')),
                items: [
                  for (final c in GoalCompounding.values)
                    DropdownMenuItem(
                      value: c,
                      child: Text(tr(compoundingLabel(c))),
                    ),
                ],
                onChanged: (v) => setState(() => _compounding = v!),
              ),
            ),
          ],
        ],
      ),
      const SizedBox(height: 12),
      OutlinedButton.icon(
        key: const Key('goal-lock-until'),
        onPressed: _pickLockUntil,
        icon: const AppIcon(Icons.lock_clock_outlined, size: 18),
        label: Text(
          _lockUntil == null
              ? tr('Locked until (optional)')
              : tr('Locked until {0}', [
                  DateFormat('d MMM yyyy').format(_lockUntil!),
                ]),
        ),
      ),
      if (_lockUntil != null) ...[
        Row(
          children: [
            Expanded(
              child: Text(
                lockEnded
                    ? tr('That date has passed — the money is free to take out.')
                    : tr('Maturity or lock-in date. Taking money out before '
                          'it asks first.'),
                style: theme.textTheme.bodySmall?.copyWith(
                  color: cs.onSurfaceVariant,
                ),
              ),
            ),
            TextButton(
              onPressed: () => setState(() => _lockUntil = null),
              child: const Tr('Clear'),
            ),
          ],
        ),
        if (_hasRate) ...[
          const SizedBox(height: 4),
          TextField(
            key: const Key('goal-penalty'),
            controller: _penaltyController,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: InputDecoration(
              labelText: tr('Early withdrawal penalty (optional)'),
              hintText: '1',
              suffixText: tr('% less'),
              helperText: tr('How much the rate drops if you break it early.'),
            ),
          ),
        ],
      ],
    ];
  }
}

// ── Loan editor ──────────────────────────────────────────────────────────────

Future<void> _openLoanEditor(BuildContext context, {LoanProgress? existing}) {
  return showAppSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
    ),
    builder: (_) => _LoanEditorSheet(existing: existing),
  );
}

class _LoanEditorSheet extends ConsumerStatefulWidget {
  const _LoanEditorSheet({this.existing});

  final LoanProgress? existing;

  @override
  ConsumerState<_LoanEditorSheet> createState() => _LoanEditorSheetState();
}

class _LoanEditorSheetState extends ConsumerState<_LoanEditorSheet> {
  late final TextEditingController _nameController;
  final _nameFocus = FocusNode();
  final _rateFocus = FocusNode();
  final _tenureFocus = FocusNode();
  late final AmountKeypadController _principalController;
  late final AmountKeypadController _emiController;
  late final TextEditingController _rateController;
  late final TextEditingController _tenureController;

  /// Coordinates the two money fields above so only one keypad is open at a
  /// time — same idea as one real `TextField`'s focus blurring another.
  final _amountGroup = AmountKeypadFieldGroup();
  late int _colorValue;
  late String _iconKey;
  int? _categoryId;
  late DateTime _startDate;
  bool _submitting = false;

  /// New loans only: also create a monthly transfer Auto rule for the EMI, so
  /// it shows up (and posts itself) in Auto without a second trip there.
  bool _autoPay = true;
  int? _autoPayFromId;
  DateTime? _autoPayStartOverride;

  bool get _isEdit => widget.existing != null;

  @override
  void initState() {
    super.initState();
    final existing = widget.existing;
    _nameController = TextEditingController(text: existing?.account.name ?? '');
    _principalController = AmountKeypadController();
    if (existing != null) _principalController.setAmount(existing.principal);
    _emiController = AmountKeypadController();
    if (existing?.detail.emiAmount != null) {
      _emiController.setAmount(existing!.detail.emiAmount!);
    }
    final existingRate = existing?.detail.interestRatePct;
    _rateController = TextEditingController(
      text: existingRate == null ? '' : _formatRate(existingRate),
    );
    _tenureController = TextEditingController(
      text: existing?.detail.tenureMonths?.toString() ?? '',
    );
    // A loan saved without a rate before 1.6.7 never kept its date; when it
    // was added is closer to the truth than today.
    _startDate =
        existing?.detail.startDate ??
        existing?.account.createdAt ??
        DateTime.now();
    _colorValue = existing?.account.colorValue ?? _presetColors.first;
    _iconKey = existing?.account.iconKey ?? _iconKeys.first;
    _categoryId = existing?.detail.categoryId;
    _rateController.addListener(_onProjectionInputsChanged);
    _tenureController.addListener(_onProjectionInputsChanged);
    _principalController.addListener(_onProjectionInputsChanged);
    _emiController.addListener(_onProjectionInputsChanged);
  }

  void _onProjectionInputsChanged() => setState(() {});

  @override
  void dispose() {
    _nameController.dispose();
    _nameFocus.dispose();
    _rateFocus.dispose();
    _tenureFocus.dispose();
    _principalController.removeListener(_onProjectionInputsChanged);
    _principalController.dispose();
    _emiController.removeListener(_onProjectionInputsChanged);
    _emiController.dispose();
    _rateController.removeListener(_onProjectionInputsChanged);
    _rateController.dispose();
    _tenureController.removeListener(_onProjectionInputsChanged);
    _tenureController.dispose();
    _amountGroup.dispose();
    super.dispose();
  }

  void _showError(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  /// `8.5` stays `8.5`, `8.0` becomes `8` — a stored rate re-edited without
  /// a trailing `.0` cluttering the field.
  static String _formatRate(double rate) {
    return rate == rate.roundToDouble()
        ? rate.toStringAsFixed(0)
        : rate.toString();
  }

  Future<void> _pickStartDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _startDate,
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
    );
    if (picked == null) return;
    setState(() {
      _startDate = picked;
      // Auto-pay can't begin before the loan's own repayments do.
      if (_autoPayStartOverride?.isBefore(picked) ?? false) {
        _autoPayStartOverride = null;
      }
    });
  }

  /// The loan's declared principal for the projection preview — the
  /// existing amount when editing (it can't change), otherwise whatever's
  /// currently typed into the amount-borrowed field.
  Money? get _previewPrincipal =>
      widget.existing?.principal ?? Money.tryParse(_principalController.text);

  /// Live "total payable / total interest" preview once a rate and tenure
  /// are both entered — `null` otherwise, including while the principal
  /// itself isn't known yet.
  ({Money emi, Money totalInterest, Money totalPayable})? get _projection {
    final principal = _previewPrincipal;
    final rate = double.tryParse(_rateController.text.trim());
    final tenure = int.tryParse(_tenureController.text.trim());
    if (principal == null ||
        !principal.isPositive ||
        rate == null ||
        rate <= 0 ||
        tenure == null ||
        tenure <= 0) {
      return null;
    }
    final emi = LoanAmortization.calculateEmi(
      principal: principal,
      annualRatePct: rate,
      tenureMonths: tenure,
    );
    final schedule = LoanAmortization.amortizeToZero(
      startingBalance: principal,
      annualRatePct: rate,
      emi: emi,
    );
    return (
      emi: emi,
      totalInterest: schedule.totalInterest,
      totalPayable: principal + schedule.totalInterest,
    );
  }

  /// The EMI auto-pay would use — what's typed, else the rate-based
  /// suggestion (the same value [AppDatabase.addLoan] resolves to).
  Money? get _effectiveEmi {
    final typed = Money.tryParse(_emiController.text);
    if (typed != null && typed.isPositive) return typed;
    return _projection?.emi;
  }

  /// First auto-pay date: the next date *after today* on the repayment start
  /// date's day of month — never today or earlier, since an Auto rule
  /// backfills every missed date and this cycle's EMI may already have been
  /// paid by hand. Overridable from the date row.
  DateTime get _autoPayStart {
    if (_autoPayStartOverride != null) return _autoPayStartOverride!;
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    DateTime onDay(int year, int month) {
      final lastDay = DateTime(year, month + 1, 0).day;
      final day = _startDate.day > lastDay ? lastDay : _startDate.day;
      return DateTime(year, month, day);
    }

    var candidate = onDay(today.year, today.month);
    if (!candidate.isAfter(today)) {
      candidate = onDay(today.year, today.month + 1);
    }
    // A loan whose repayment starts later than that starts auto-pay then.
    final start = DateTime(_startDate.year, _startDate.month, _startDate.day);
    return start.isAfter(candidate) ? start : candidate;
  }

  /// Can go back as far as the repayment start date, so a loan being
  /// backfilled (e.g. one that started years ago) can have every past EMI
  /// posted by the rule's catch-up run.
  Future<void> _pickAutoPayStart() async {
    final first = DateTime(_startDate.year, _startDate.month, _startDate.day);
    final initial = _autoPayStart.isBefore(first) ? first : _autoPayStart;
    final picked = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: first,
      lastDate: DateTime(2100),
    );
    if (picked != null) setState(() => _autoPayStartOverride = picked);
  }

  bool get _autoPayStartsInPast {
    final now = DateTime.now();
    return !_autoPayStart.isAfter(DateTime(now.year, now.month, now.day));
  }

  Future<void> _save() async {
    final name = _nameController.text.trim();
    if (name.isEmpty) {
      _showError(tr('Give the loan a name.'));
      return;
    }
    final principal = Money.tryParse(_principalController.text);
    if (!_isEdit && (principal == null || !principal.isPositive)) {
      _showError(tr('Enter the amount borrowed (greater than zero).'));
      return;
    }
    final emiText = _emiController.text.trim();
    final emi = emiText.isEmpty ? null : Money.tryParse(emiText);
    if (emiText.isNotEmpty && (emi == null || !emi.isPositive)) {
      _showError(tr('EMI must be greater than zero, or leave it blank.'));
      return;
    }
    final rateText = _rateController.text.trim();
    final rate = rateText.isEmpty ? null : double.tryParse(rateText);
    if (rateText.isNotEmpty && (rate == null || rate <= 0)) {
      _showError(tr('Interest rate must be greater than zero, or leave it blank.'));
      return;
    }
    final tenureText = _tenureController.text.trim();
    final tenure = tenureText.isEmpty ? null : int.tryParse(tenureText);
    if (tenureText.isNotEmpty && (tenure == null || tenure <= 0)) {
      _showError(tr('Tenure must be a whole number of months, or leave it blank.'));
      return;
    }

    final wantsAutoPay = !_isEdit && _autoPay && _effectiveEmi != null;
    if (wantsAutoPay && _autoPayFromId == null) {
      _showError(tr('Choose the account that pays the EMI, or turn off auto-pay.'));
      return;
    }
    final autoPayStart = _autoPayStart;

    setState(() => _submitting = true);
    final db = ref.read(dbProvider);
    final navigator = Navigator.of(context);
    final messenger = ScaffoldMessenger.of(context);
    try {
      if (_isEdit) {
        await db.updateLoan(
          accountId: widget.existing!.account.id,
          name: name,
          colorValue: _colorValue,
          iconKey: _iconKey,
          categoryId: _categoryId,
          emiAmount: emi,
          interestRatePct: rate,
          tenureMonths: tenure,
          // Kept with or without a rate: the editor always shows the date,
          // and dropping it reopened the loan on today's date.
          startDate: _startDate,
        );
      } else {
        await db.addLoan(
          name: name,
          principal: principal!,
          colorValue: _colorValue,
          iconKey: _iconKey,
          categoryId: _categoryId,
          emiAmount: emi,
          interestRatePct: rate,
          tenureMonths: tenure,
          // Kept with or without a rate: the editor always shows the date,
          // and dropping it reopened the loan on today's date.
          startDate: _startDate,
          autoPayFromAccountId: wantsAutoPay ? _autoPayFromId : null,
          autoPayStartsOn: wantsAutoPay ? autoPayStart : null,
        );
      }
      // A backdated auto-pay start would otherwise sit unposted until the
      // next app resume — post the missed EMIs now, as the sheet promised.
      final backfilled = !_isEdit && wantsAutoPay && _autoPayStartsInPast
          ? await db.runDueRecurringRules()
          : 0;
      if (!mounted) return;
      navigator.pop();
      if (wantsAutoPay) {
        messenger
          ..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(
              content: Text(
                backfilled > 0
                    ? tr('Loan added · {0} posted (see Auto)', [
                        plural(backfilled, tr('1 past EMI'), tr('{0} past EMIs')),
                      ])
                    : tr('Loan added · EMI auto-pay starts '
                          '{0} '
                          '(see Auto)', [DateFormat('d MMM yyyy').format(autoPayStart)]),
              ),
            ),
          );
      }
    } on ArgumentError catch (e) {
      if (!mounted) return;
      setState(() => _submitting = false);
      _showError(e.message?.toString() ?? tr('Could not save the loan.'));
    } catch (_) {
      if (!mounted) return;
      setState(() => _submitting = false);
      _showError(tr('Could not save the loan.'));
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final categories = [
      ...ref.watch(categoriesProvider(CategoryKind.expense)).valueOrNull ?? [],
      ...ref.watch(categoriesProvider(CategoryKind.income)).valueOrNull ?? [],
    ];

    return Padding(
      padding: EdgeInsets.only(
        left: 20,
        right: 20,
        bottom:
            MediaQuery.of(context).padding.bottom +
            MediaQuery.of(context).viewInsets.bottom +
            20,
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              _isEdit ? tr('Edit loan') : tr('New loan'),
              style: theme.textTheme.headlineSmall?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 20),
            TextField(
              controller: _nameController,
              focusNode: _nameFocus,
              autofocus: true,
              textCapitalization: TextCapitalization.words,
              maxLength: 60,
              decoration: InputDecoration(
                labelText: tr('Name'),
                hintText: tr('e.g. Home loan, Car loan'),
                counterText: '',
              ),
            ),
            const SizedBox(height: 16),
            if (!_isEdit) ...[
              AmountKeypadField(
                controller: _principalController,
                group: _amountGroup,
                yieldTo: [_nameFocus, _rateFocus, _tenureFocus],
                label: tr('Amount borrowed'),
                hintText: '0.00',
              ),
              const SizedBox(height: 16),
            ],
            AmountKeypadField(
              controller: _emiController,
              group: _amountGroup,
              yieldTo: [_nameFocus, _rateFocus, _tenureFocus],
              label: tr('Monthly EMI (optional)'),
              hintText: '0.00',
            ),
            const SizedBox(height: 16),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: TextField(
                    controller: _rateController,
                    focusNode: _rateFocus,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    decoration: InputDecoration(
                      labelText: tr('Interest rate % / yr (optional)'),
                      hintText: 'e.g. 8.5',
                    ),
                  ),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: TextField(
                    controller: _tenureController,
                    focusNode: _tenureFocus,
                    keyboardType: TextInputType.number,
                    decoration: InputDecoration(
                      labelText: tr('Tenure, months (optional)'),
                      hintText: 'e.g. 60',
                    ),
                  ),
                ),
              ],
            ),
            if (_projection case final p?) ...[
              Padding(
                padding: const EdgeInsets.only(top: 8, left: 4, right: 4),
                child: Text(
                  tr('Suggested EMI ≈ {0} · '
                  'Total interest ≈ {1} · '
                  'Total payable ≈ {2}', [MoneyFormat.symbol(p.emi), MoneyFormat.symbol(p.totalInterest), MoneyFormat.symbol(p.totalPayable)]),
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
            ],
            const SizedBox(height: 16),
            InkWell(
              onTap: _pickStartDate,
              borderRadius: BorderRadius.circular(16),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  vertical: 12,
                  horizontal: 4,
                ),
                child: Row(
                  children: [
                    AppIcon(
                      Icons.event_rounded,
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Tr(
                            'Repayment start date',
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            DateFormat('EEE, d MMM yyyy').format(_startDate),
                            style: theme.textTheme.titleMedium,
                          ),
                        ],
                      ),
                    ),
                    AppIcon(
                      Icons.chevron_right_rounded,
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ],
                ),
              ),
            ),
            if (!_isEdit && _effectiveEmi != null) ...[
              const SizedBox(height: 8),
              _autoPaySection(theme, _effectiveEmi!),
            ],
            const SizedBox(height: 16),
            DropdownButtonFormField<int?>(
              initialValue: _categoryId,
              isExpanded: true,
              decoration: InputDecoration(
                labelText: tr('Category (optional)'),
                helperText: tr('Tag repayments to this category.'),
              ),
              items: [
                const DropdownMenuItem(value: null, child: Tr('None')),
                for (final c in categories)
                  DropdownMenuItem(value: c.id, child: Text(c.name)),
              ],
              onChanged: (v) => setState(() => _categoryId = v),
            ),
            const SizedBox(height: 16),
            _fieldLabel(theme, tr('Colour')),
            const SizedBox(height: 12),
            Wrap(
              spacing: 14,
              runSpacing: 14,
              children: [for (final c in _presetColors) _colorDot(theme, c)],
            ),
            const SizedBox(height: 24),
            _fieldLabel(theme, tr('Icon')),
            const SizedBox(height: 12),
            Wrap(
              spacing: 12,
              runSpacing: 12,
              children: [for (final k in _iconKeys) _iconTile(theme, k)],
            ),
            const SizedBox(height: 28),
            FilledButton(
              onPressed: _submitting ? null : _save,
              child: _submitting
                  ? const SizedBox(
                      height: 22,
                      width: 22,
                      child: CircularProgressIndicator(strokeWidth: 2.4),
                    )
                  : const Tr('Save'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _autoPaySection(ThemeData theme, Money emi) {
    final cs = theme.colorScheme;
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: cs.outline),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AppSwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Tr('Auto-pay EMI'),
            subtitle: Text(
              tr('Posts {0} every month on its own and '
              'shows up in Auto.', [MoneyFormat.symbol(emi)]),
            ),
            value: _autoPay,
            onChanged: (v) => setState(() => _autoPay = v),
          ),
          if (_autoPay) ...[
            _SourceAccountPicker(
              selected: _autoPayFromId,
              onChanged: (v) => setState(() => _autoPayFromId = v),
              labelText: tr('Pay from'),
              helperText: null,
            ),
            InkWell(
              onTap: _pickAutoPayStart,
              borderRadius: BorderRadius.circular(12),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 12),
                child: Row(
                  children: [
                    AppIcon(Icons.autorenew_rounded, color: cs.onSurfaceVariant),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Tr(
                            'First auto-payment',
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: cs.onSurfaceVariant,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            DateFormat('EEE, d MMM yyyy').format(_autoPayStart),
                            style: theme.textTheme.titleMedium,
                          ),
                        ],
                      ),
                    ),
                    AppIcon(
                      Icons.chevron_right_rounded,
                      color: cs.onSurfaceVariant,
                    ),
                  ],
                ),
              ),
            ),
            Text(
              _autoPayStartsInPast
                  ? tr('Every EMI from this date up to today is posted as soon '
                        'as you save. Stops by itself once the loan is paid off.')
                  : tr('Stops by itself once the loan is paid off.'),
              style: theme.textTheme.bodySmall?.copyWith(
                color: cs.onSurfaceVariant,
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _fieldLabel(ThemeData theme, String text) {
    return Text(
      text.toUpperCase(),
      style: theme.textTheme.labelSmall?.copyWith(
        color: theme.colorScheme.onSurfaceVariant,
        fontWeight: FontWeight.w700,
        letterSpacing: 1.1,
      ),
    );
  }

  Widget _colorDot(ThemeData theme, int value) {
    final selected = _colorValue == value;
    return GestureDetector(
      onTap: () => setState(() => _colorValue = value),
      child: Container(
        width: 40,
        height: 40,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: Color(value),
          shape: BoxShape.circle,
          border: selected
              ? Border.all(color: theme.colorScheme.onSurface, width: 2.5)
              : null,
        ),
        child: selected
            ? const AppIcon(Icons.check_rounded, color: Colors.white, size: 20)
            : null,
      ),
    );
  }

  Widget _iconTile(ThemeData theme, String key) {
    final selected = _iconKey == key;
    final color = Color(_colorValue);
    return GestureDetector(
      onTap: () => setState(() => _iconKey = key),
      child: Container(
        width: 52,
        height: 52,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: selected
              ? color.withValues(alpha: 0.15)
              : theme.colorScheme.surface,
          shape: BoxShape.circle,
          border: Border.all(
            color: selected ? color : theme.colorScheme.outline,
            width: selected ? 2.5 : 1,
          ),
        ),
        child: IconWell(
          AppIcons.resolve(key),
          color: selected ? color : theme.colorScheme.onSurfaceVariant,
        ),
      ),
    );
  }
}

// ── Source account picker (goal editor, loan auto-pay) ───────────────────────

class _SourceAccountPicker extends ConsumerWidget {
  const _SourceAccountPicker({
    required this.selected,
    required this.onChanged,
    this.labelText = 'Account',
    this.helperText = 'Its balance can be moved into the goal next.',
  });

  final int? selected;
  final ValueChanged<int?> onChanged;
  final String labelText;
  final String? helperText;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final accounts =
        (ref.watch(balanceAccountsProvider).valueOrNull ?? const [])
            .where(
              (a) => a.type != AccountType.goal && a.type != AccountType.loan,
            )
            .toList();

    return DropdownButtonFormField<int>(
      initialValue: accounts.any((a) => a.id == selected) ? selected : null,
      isExpanded: true,
      decoration: InputDecoration(labelText: tr(labelText), helperText: helperText == null ? null : tr(helperText!)),
      items: [
        for (final a in accounts)
          DropdownMenuItem(
            value: a.id,
            child: Text('${a.name} · ${MoneyFormat.symbol(a.currentBalance)}'),
          ),
      ],
      onChanged: onChanged,
    );
  }
}

// ── Public API ───────────────────────────────────────────────────────────────

/// Opens the goal editor for an existing goal — used by the detail screen's
/// Edit action.
void openGoalEditor(BuildContext context, GoalProgress existing) {
  _openGoalEditor(context, existing: existing);
}

/// Opens the loan editor for an existing loan — used by the loan detail
/// screen's Edit action.
void openLoanEditor(BuildContext context, LoanProgress existing) {
  _openLoanEditor(context, existing: existing);
}
