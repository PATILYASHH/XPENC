import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/money.dart';
import '../../core/routing/app_router.dart' show appRouter;
import '../../core/theme/app_colors.dart';
import '../../core/widgets/amount_keypad_field.dart';
import '../../core/widgets/app_surfaces.dart';
import '../../core/widgets/custom_icon_badge.dart';
import '../../core/widgets/module_shortcuts.dart';
import '../../core/widgets/money_text.dart';
import '../../data/database.dart';
import '../../data/mode_providers.dart';
import '../../data/providers.dart';
import '../../data/tables.dart';
import '../../core/widgets/nav_bar_inset.dart';
import '../modes/mode_sandbox_views.dart';
import '../../core/l10n/l10n.dart';
import 'own_budget_view.dart';

/// A top-level category paired with its live (non-archived) children, in the
/// tree shape the budgets list renders — see [_categoryTree].
typedef _CategoryNode = ({CategoryRow category, List<CategoryRow> children});

/// Groups a flat, sortOrder-ordered category list into top-level categories
/// each carrying their own children — the shape the threaded budgets list
/// renders. A child whose parent isn't in [categories] (archived, or a stray
/// id) is dropped rather than shown parentless.
List<_CategoryNode> _categoryTree(List<CategoryRow> categories) {
  final topLevelIds = {
    for (final c in categories)
      if (c.parentId == null) c.id,
  };
  final childrenByParent = <int, List<CategoryRow>>{};
  for (final c in categories) {
    if (c.parentId != null && topLevelIds.contains(c.parentId)) {
      childrenByParent.putIfAbsent(c.parentId!, () => []).add(c);
    }
  }
  return [
    for (final c in categories)
      if (c.parentId == null)
        (category: c, children: childrenByParent[c.id] ?? const []),
  ];
}

/// One budget at a time, picked at the top: Monthly (a limit per category,
/// for the selected month) or one the user made. It opens on the main one.
/// Only expenses count — transfers between your own accounts are never
/// budgeted.
///
/// [budgetId] opens it on that budget instead.
/// [embedded] is true when this screen is a bottom-nav tab (GitHub #70) —
/// `AppShell`'s shared top bar owns the title/actions then. Default `false`
/// keeps `/more/budgets` exactly as it was.
class BudgetsScreen extends ConsumerStatefulWidget {
  const BudgetsScreen({this.embedded = false, this.budgetId, super.key});

  final bool embedded;
  final int? budgetId;

  @override
  ConsumerState<BudgetsScreen> createState() => _BudgetsScreenState();
}

class _BudgetsScreenState extends ConsumerState<BudgetsScreen> {
  static const _monthly = 0;

  /// The budget being looked at, [_monthly] for the category limits. Null
  /// until one is picked: the main one.
  late int? _viewed = widget.budgetId;

  bool get embedded => widget.embedded;

  /// The editor hands back the id it saved, so a new budget is shown at once.
  Future<void> _newBudget() async {
    final id = await appRouter.push<int>('/more/budgets/multi/new');
    if (id != null && mounted) setState(() => _viewed = id);
  }

  @override
  Widget build(BuildContext context) {
    // Inside a mode (a trip), budgets are the mode's own.
    final mode = ref.watch(focusedModeProvider);
    if (mode != null) return ModeBudgetsView(mode: mode, embedded: embedded);
    final theme = Theme.of(context);
    final cs = theme.colorScheme;

    final own = ref.watch(multiBudgetProgressProvider);
    final viewedId = _viewed ?? ref.watch(mainBudgetIdProvider);
    // One removed since falls back to Monthly.
    final viewed = own.where((p) => p.budget.id == viewedId).firstOrNull;
    final switcher = BudgetSwitcher(
      budgets: [for (final p in own) p.budget],
      viewed: viewed?.budget.id,
      onPick: (id) => setState(() => _viewed = id ?? _monthly),
      onNew: _newBudget,
    );

    final categoriesAsync = ref.watch(categoriesProvider(CategoryKind.expense));
    final progress = ref.watch(budgetProgressProvider);
    final progressById = {for (final p in progress) p.category.id: p};
    final shortcuts = [
      ModuleShortcut(
        Icons.category_outlined,
        tr('Categories'),
        '/more/categories',
      ),
      if (ref.watch(appModeProvider) == AppMode.pro &&
          ref.watch(rtaEnabledProvider))
        ModuleShortcut(
          Icons.savings_outlined,
          tr('Ready to Assign'),
          '/more/ready-to-assign',
        ),
      ModuleShortcut(Icons.autorenew_rounded, tr('Auto'), '/more/auto'),
      ModuleShortcut(Icons.insights_outlined, tr('Stats'), '/more/stats'),
      ModuleShortcut(
        Icons.tune_rounded,
        tr('Budget cycle'),
        '/more/settings/mode-budgeting',
      ),
    ];

    var totalBudgeted = const Money.zero();
    var totalSpent = const Money.zero();
    for (final p in progress) {
      // A child's budget is a sub-allocation within its parent's cap, and a
      // budgeted parent's `spent` already rolls up every child's — when the
      // parent is budgeted too, counting the child's line again would double
      // both figures (Food 2000 + Junk food 1000 + Dinner 1000 must read as
      // 2000, not 4000).
      final parentId = p.category.parentId;
      if (parentId != null && progressById.containsKey(parentId)) continue;
      totalBudgeted += p.effectiveAmount;
      totalSpent += p.spent;
    }

    if (embedded) {
      return categoriesAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Text(
              tr('Could not load budgets.\n{0}', [e]),
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium?.copyWith(color: cs.error),
            ),
          ),
        ),
        data: (categories) => _body(
          context,
          theme,
          cs,
          categories,
          progressById,
          totalBudgeted,
          totalSpent,
          shortcuts,
          switcher,
          viewed,
        ),
      );
    }

    return Scaffold(
      appBar: AppTopBar(
        title: const Tr('Budgets'),
        actions: [
          // The statement is Monthly's.
          if (viewed == null)
            IconButton(
              icon: const AppIcon(Icons.picture_as_pdf_outlined),
              tooltip: tr('Download budget statement'),
              onPressed: () => _downloadBudgetStatement(context, ref),
            ),
        ],
      ),
      body: categoriesAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Text(
              tr('Could not load budgets.\n{0}', [e]),
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium?.copyWith(color: cs.error),
            ),
          ),
        ),
        data: (categories) => _body(
          context,
          theme,
          cs,
          categories,
          progressById,
          totalBudgeted,
          totalSpent,
          shortcuts,
          switcher,
          viewed,
        ),
      ),
    );
  }

  Widget _body(
    BuildContext context,
    ThemeData theme,
    ColorScheme cs,
    List<CategoryRow> categories,
    Map<int, BudgetProgress> progressById,
    Money totalBudgeted,
    Money totalSpent,
    List<ModuleShortcut> shortcuts,
    Widget switcher,
    MultiBudgetProgress? viewed,
  ) => ListView(
    padding: const EdgeInsets.fromLTRB(
      20,
      12,
      20,
      32,
    ).plusNavBar(context).plusTopBar(context),
    children: [
      switcher,
      const SizedBox(height: 12),
      if (viewed == null)
        BudgetSummaryCard(
          label: tr('This month'),
          budgeted: totalBudgeted,
          spent: totalSpent,
        )
      else
        OwnBudgetSummary(viewed),
      const SizedBox(height: 12),
      MainBudgetNote(viewed: viewed?.budget),
      ModuleShortcuts(shortcuts, padding: EdgeInsets.zero),
      const SizedBox(height: 16),
      Tr(
        'Categories',
        style: theme.textTheme.titleSmall?.copyWith(color: cs.onSurfaceVariant),
      ),
      const SizedBox(height: 12),
      if (viewed != null)
        OwnBudgetLines(viewed)
      else if (categories.isEmpty)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 24),
          child: Tr(
            'No money-out categories yet.',
            textAlign: TextAlign.center,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: cs.onSurfaceVariant,
            ),
          ),
        )
      else
        ..._categoryTree(categories).expand(
          (node) => [
            _BudgetTile(
              category: node.category,
              progress: progressById[node.category.id],
              onTap: () => _openDetail(node.category.id),
            ),
            if (node.children.isNotEmpty)
              _ChildBudgetThread(
                parentColor: Color(node.category.colorValue),
                children: node.children,
                progressById: progressById,
                onTapChild: (c) => _openDetail(c.id),
              ),
          ],
        ),
      const SizedBox(height: 8),
      Tr(
        'Budgets only count money out. Transfers between your own '
        'accounts are never counted.',
        style: theme.textTheme.bodySmall?.copyWith(color: cs.onSurfaceVariant),
      ),
    ],
  );

  void _openDetail(int categoryId) {
    appRouter.push('/more/budgets/$categoryId');
  }

  Future<void> _downloadBudgetStatement(
    BuildContext context,
    WidgetRef ref,
  ) async {
    final month = await _pickStatementMonth(context);
    if (month == null || !context.mounted) return;

    final messenger = ScaffoldMessenger.of(context);
    final service = ref.read(backupServiceProvider);
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(const SnackBar(content: Tr('Generating statement...')));
    try {
      final file = await service.writeBudgetStatementPdf(
        month,
        ref.read(budgetStartDayProvider),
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

  /// A day picker stands in for a month picker — only the year/month of
  /// whatever day is picked is used.
  Future<DateTime?> _pickStatementMonth(BuildContext context) async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: now,
      firstDate: DateTime(2000),
      lastDate: now,
      helpText: tr('Pick any day in the month to statement'),
    );
    if (picked == null) return null;
    return DateTime(picked.year, picked.month);
  }
}

/// Budgeted vs spent, with an overall progress bar: the same card for every
/// budget. [sub] is a line under [label], and [below] goes under it all.
class BudgetSummaryCard extends StatelessWidget {
  const BudgetSummaryCard({
    required this.label,
    required this.budgeted,
    required this.spent,
    this.sub,
    this.below,
    super.key,
  });

  final String label;
  final String? sub;
  final Widget? below;

  final Money budgeted;
  final Money spent;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;

    final fraction = budgeted.isZero ? 0.0 : spent.paise / budgeted.paise;
    final over = fraction > 1.0;
    final remaining = budgeted - spent;
    final barColor = over ? AppColors.expense : cs.secondary;

    return AppCard(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              label,
              style: theme.textTheme.labelLarge?.copyWith(
                color: cs.onSurfaceVariant,
              ),
            ),
            if (sub != null)
              Text(
                sub!,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: cs.onSurfaceVariant,
                ),
              ),
            const SizedBox(height: 16),
            Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Expanded(child: _stat(context, tr('Spent'), spent)),
                Expanded(
                  child: _stat(context, tr('Budgeted'), budgeted, alignEnd: true),
                ),
              ],
            ),
            const SizedBox(height: 16),
            ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: LinearProgressIndicator(
                value: fraction.clamp(0.0, 1.0),
                minHeight: 10,
                backgroundColor: cs.surfaceContainerHighest,
                color: barColor,
              ),
            ),
            const SizedBox(height: 12),
            Text(
              budgeted.isZero
                  ? tr('No budgets set yet — tap a category below to add one.')
                  : over
                  ? tr('{0} over budget', [MoneyFormat.symbol(remaining.abs)])
                  : tr('{0} left to spend', [MoneyFormat.symbol(remaining)]),
              style: theme.textTheme.bodyMedium?.copyWith(
                color: over ? AppColors.expense : cs.onSurfaceVariant,
              ),
            ),
            ?below,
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

/// One expense category. Shows progress if a budget exists, otherwise a Set
/// button. Tapping anywhere opens the set/edit sheet. [compact] renders a
/// visibly smaller tile for a subcategory threaded under its parent — see
/// [_ChildBudgetThread].
class _BudgetTile extends ConsumerWidget {
  const _BudgetTile({
    required this.category,
    required this.progress,
    required this.onTap,
    this.compact = false,
  });

  final CategoryRow category;
  final BudgetProgress? progress;
  final VoidCallback onTap;
  final bool compact;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final catColor = Color(category.colorValue);
    final p = progress;
    final iconSize = compact ? 32.0 : 44.0;
    final rtaOn = ref.watch(rtaEnabledProvider);
    final fundingState = rtaOn
        ? ref.watch(categoryFundingStateProvider(category.id))
        : null;

    return AppCard(
      margin: compact ? EdgeInsets.zero : const EdgeInsets.only(bottom: 12),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(compact ? 18 : 24),
        child: Padding(
          padding: EdgeInsets.all(compact ? 10 : 16),
          child: Row(
            children: [
              Container(
                width: iconSize,
                height: iconSize,
                decoration: BoxDecoration(
                  color: catColor.withValues(alpha: 0.15),
                  shape: BoxShape.circle,
                ),
                child: IconWell.forKey(
                  category.iconKey,
                  color: catColor,
                  size: compact ? 16 : 22,
                ),
              ),
              SizedBox(width: compact ? 10 : 14),
              Expanded(
                child: p == null
                    ? _noBudget(context)
                    : _withBudget(context, p, catColor, rtaOn, fundingState),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _noBudget(BuildContext context) {
    final theme = Theme.of(context);
    return Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                category.name,
                style: compact
                    ? theme.textTheme.bodyMedium
                    : theme.textTheme.titleMedium,
              ),
              const SizedBox(height: 2),
              Tr(
                'No budget set',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(width: 8),
        compact
            ? TextButton(onPressed: onTap, child: const Tr('Set'))
            : OutlinedButton(onPressed: onTap, child: const Tr('Set')),
      ],
    );
  }

  Widget _withBudget(
    BuildContext context,
    BudgetProgress p,
    Color catColor,
    bool rtaOn,
    CategoryFundingState? fundingState,
  ) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final pct = (p.fraction * 100).round();
    // RTA off: unchanged from before — overspent/nearing-limit/plain.
    // RTA on: the three-state funding indicator replaces nearing-limit
    // (GitHub #100 v2) — overspent still wins regardless of funding.
    final barColor = !rtaOn
        ? (p.overspent
              ? AppColors.expense
              : p.nearingLimit
              ? Colors.amber
              : catColor)
        : switch (fundingState) {
            CategoryFundingState.overspent => AppColors.expense,
            CategoryFundingState.funded => AppColors.income,
            CategoryFundingState.underfunded => Colors.amber,
            null => catColor,
          };

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Row(
                children: [
                  if (p.budget.note != null && p.budget.note!.isNotEmpty) ...[
                    Tooltip(
                      message: p.budget.note!,
                      child: AppIcon(
                        Icons.notes_rounded,
                        size: compact ? 14 : 16,
                        color: cs.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(width: 4),
                  ],
                  Flexible(
                    child: Text(
                      category.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: compact
                          ? theme.textTheme.bodyMedium
                          : theme.textTheme.titleMedium,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            if (p.overspent) ...[_overChip(), const SizedBox(width: 6)],
            Text(
              '$pct%',
              style:
                  (compact
                          ? theme.textTheme.labelMedium
                          : theme.textTheme.labelLarge)
                      ?.copyWith(
                        fontWeight: FontWeight.w700,
                        color: p.overspent
                            ? AppColors.expense
                            : cs.onSurfaceVariant,
                        fontFeatures: kTabularFigures,
                      ),
            ),
          ],
        ),
        SizedBox(height: compact ? 4 : 6),
        Text(
          tr('{0} of {1}', [MoneyFormat.symbol(p.spent), MoneyFormat.symbol(p.effectiveAmount)]),
          style: theme.textTheme.bodySmall?.copyWith(
            color: cs.onSurfaceVariant,
          ),
        ),
        SizedBox(height: compact ? 6 : 8),
        ClipRRect(
          borderRadius: BorderRadius.circular(6),
          child: LinearProgressIndicator(
            value: p.fraction.clamp(0.0, 1.0),
            minHeight: compact ? 6 : 8,
            backgroundColor: cs.surfaceContainerHighest,
            color: barColor,
          ),
        ),
      ],
    );
  }

  Widget _overChip() => Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
    decoration: BoxDecoration(
      color: AppColors.expense.withValues(alpha: 0.15),
      borderRadius: BorderRadius.circular(8),
    ),
    child: Text(
      'OVER',
      style: TextStyle(
        color: AppColors.expense,
        fontSize: 11,
        fontWeight: FontWeight.w700,
      ),
    ),
  );
}

/// A parent category's subcategories, threaded underneath it comment-style —
/// each child sits indented with a line running down from the category above
/// it, branching right into the child's tile, so it reads at a glance as
/// "part of" the category it's threaded under rather than a peer of it.
class _ChildBudgetThread extends StatelessWidget {
  const _ChildBudgetThread({
    required this.children,
    required this.progressById,
    required this.parentColor,
    required this.onTapChild,
  });

  final List<CategoryRow> children;
  final Map<int, BudgetProgress> progressById;
  final Color parentColor;
  final ValueChanged<CategoryRow> onTapChild;

  @override
  Widget build(BuildContext context) {
    final lineColor = Theme.of(context).colorScheme.outlineVariant;

    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(
        children: [
          for (var i = 0; i < children.length; i++)
            Padding(
              padding: EdgeInsets.only(
                bottom: i == children.length - 1 ? 0 : 8,
              ),
              child: IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    SizedBox(
                      width: 30,
                      child: CustomPaint(
                        painter: _ThreadLinePainter(
                          isLast: i == children.length - 1,
                          color: lineColor,
                        ),
                      ),
                    ),
                    Expanded(
                      child: _BudgetTile(
                        category: children[i],
                        progress: progressById[children[i].id],
                        onTap: () => onTapChild(children[i]),
                        compact: true,
                      ),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Draws one elbow of a Reddit-style reply thread: a vertical line down from
/// the parent above, branching right into the child tile beside it. The last
/// child in a group stops its vertical stroke at the branch instead of
/// running past it, so the thread doesn't dangle below the final reply.
class _ThreadLinePainter extends CustomPainter {
  const _ThreadLinePainter({required this.isLast, required this.color});

  final bool isLast;
  final Color color;

  static const _branchY = 26.0;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = 2;
    final x = size.width / 2;
    canvas.drawLine(
      Offset(x, 0),
      Offset(x, isLast ? _branchY : size.height),
      paint,
    );
    canvas.drawLine(Offset(x, _branchY), Offset(size.width, _branchY), paint);
  }

  @override
  bool shouldRepaint(covariant _ThreadLinePainter oldDelegate) =>
      oldDelegate.isLast != isLast || oldDelegate.color != color;
}

/// Set / edit / remove a category's budget. Public so [BudgetDetailScreen]
/// (`budget_detail_screen.dart`) can reuse the exact same sheet instead of
/// building a second edit flow.
class BudgetEditSheet extends ConsumerStatefulWidget {
  const BudgetEditSheet({
    required this.category,
    required this.existing,
    super.key,
  });

  final CategoryRow category;
  final BudgetProgress? existing;

  @override
  ConsumerState<BudgetEditSheet> createState() => _BudgetEditSheetState();
}

class _BudgetEditSheetState extends ConsumerState<BudgetEditSheet> {
  final _amountCtrl = AmountKeypadController();
  late final TextEditingController _noteCtrl;
  final _noteFocus = FocusNode();

  /// The levels this budget alerts at (#186); see [Budgets.alertLevels].
  late final Set<int> _levels;
  int? _overflowTarget;
  late bool _rolloverEnabled;
  late double _rolloverDecayPct;

  @override
  void initState() {
    super.initState();
    final existing = widget.existing;
    if (existing != null) _amountCtrl.setAmount(existing.budget.amount);
    _noteCtrl = TextEditingController(text: existing?.budget.note ?? '');
    _levels = {...?existing?.budget.alertLevelsPct};
    if (existing == null) _levels.add(80);
    _overflowTarget = existing?.budget.overflowTargetCategoryId;
    _rolloverEnabled = existing?.budget.rolloverEnabled ?? false;
    _rolloverDecayPct = (existing?.budget.rolloverDecayPct ?? 100)
        .clamp(0, 100)
        .toDouble();
  }

  @override
  void dispose() {
    _amountCtrl.dispose();
    _noteCtrl.dispose();
    _noteFocus.dispose();
    super.dispose();
  }

  /// The alert levels offered as chips; "Other" adds any 1–100.
  static const _commonLevels = [50, 75, 80, 90, 100];

  Future<void> _addLevel() async {
    final controller = TextEditingController();
    final level = await showAppDialog<int>(
      context: context,
      builder: (ctx) {
        void submit() {
          final v = int.tryParse(controller.text.trim());
          if (v != null && v >= 1 && v <= 100) Navigator.of(ctx).pop(v);
        }

        return AlertDialog(
          title: const Tr('Alert at'),
          content: TextField(
            controller: controller,
            autofocus: true,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(
              suffixText: '%',
              hintText: '1–100',
            ),
            onSubmitted: (_) => submit(),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Tr('Cancel'),
            ),
            TextButton(onPressed: submit, child: const Tr('Add')),
          ],
        );
      },
    );
    controller.dispose();
    if (level != null && mounted) setState(() => _levels.add(level));
  }

  Future<void> _save() async {
    final amount = Money.tryParse(_amountCtrl.text);
    if (amount == null || !amount.isPositive) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Tr('Enter an amount greater than zero')),
      );
      return;
    }
    final messenger = ScaffoldMessenger.of(context);
    final db = ref.read(dbProvider);
    try {
      await db.upsertBudget(
        categoryId: widget.category.id,
        amount: amount,
        alertLevels: _levels.toList(),
        note: _noteCtrl.text,
      );
    } on ArgumentError catch (e) {
      messenger.showSnackBar(
        SnackBar(
          content: Text(e.message?.toString() ?? tr('Could not save budget')),
        ),
      );
      return;
    }
    // Overflow is Medium/Pro-only UI (see AppMode) — only touch it when the
    // control was actually shown, so a Basic-mode save never clears a value
    // set before a downgrade.
    if (widget.existing != null &&
        ref.read(appModeProvider) != AppMode.basic) {
      try {
        await db.setBudgetOverflowTarget(widget.category.id, _overflowTarget);
      } on ArgumentError catch (e) {
        messenger.showSnackBar(
          SnackBar(
            content: Text(e.message?.toString() ?? tr('Could not set overflow')),
          ),
        );
        return;
      }
    }
    // Rollover is Pro-only UI (see AppMode) — same "only touch what was
    // actually shown" rule as Overflow above.
    if (widget.existing != null && ref.read(appModeProvider) == AppMode.pro) {
      await db.setBudgetRollover(
        widget.category.id,
        enabled: _rolloverEnabled,
        decayPct: _rolloverDecayPct.round(),
      );
    }
    if (mounted) Navigator.of(context).pop();
  }

  Future<void> _remove() async {
    await ref.read(dbProvider).deleteBudget(widget.category.id);
    if (mounted) Navigator.of(context).pop();
  }

  /// Surfaces the parent/child budget cap ([AppDatabase.upsertBudget]) up
  /// front, rather than letting the user hit it as a save-time error.
  List<Widget> _budgetHint(BuildContext context) {
    final theme = Theme.of(context);
    final cats = ref.watch(categoryMapProvider);
    final progress = ref.watch(budgetProgressProvider);
    final byCategoryId = {for (final p in progress) p.category.id: p};

    String? hint;
    if (widget.category.parentId != null) {
      final parentProgress = byCategoryId[widget.category.parentId];
      if (parentProgress != null) {
        final parentName =
            cats[widget.category.parentId]?.name ?? tr('the parent category');
        hint =
            tr("Can't be more than {0}'s "
            '{1} budget.', [parentName, MoneyFormat.symbol(parentProgress.budget.amount)]);
      }
    } else {
      BudgetProgress? tightest;
      for (final p in progress) {
        if (cats[p.category.id]?.parentId != widget.category.id) continue;
        if (tightest == null || p.budget.amount > tightest.budget.amount) {
          tightest = p;
        }
      }
      if (tightest != null) {
        hint =
            tr('Must be at least {0} — '
            '{1} is already budgeted that much.', [MoneyFormat.symbol(tightest.budget.amount), tightest.category.name]);
      }
    }

    if (hint == null) return const [];
    return [
      const SizedBox(height: 8),
      Text(
        hint,
        style: theme.textTheme.bodySmall?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
        ),
      ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final catColor = Color(widget.category.colorValue);
    final hasBudget = widget.existing != null;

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
          Center(
            child: Container(
              width: 40,
              height: 4,
              margin: const EdgeInsets.only(bottom: 20),
              decoration: BoxDecoration(
                color: cs.outlineVariant,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ),
          Row(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: catColor.withValues(alpha: 0.15),
                  shape: BoxShape.circle,
                ),
                child: IconWell.forKey(
                  widget.category.iconKey,
                  color: catColor,
                  size: 20,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      hasBudget ? tr('Edit budget') : tr('Set budget'),
                      style: theme.textTheme.titleLarge?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    Text(
                      widget.category.name,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: cs.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 20),
          AmountKeypadField(
            controller: _amountCtrl,
            autofocus: !hasBudget,
            label: tr('Monthly budget'),
            yieldTo: [_noteFocus],
          ),
          ..._budgetHint(context),
          const SizedBox(height: 16),
          TextField(
            controller: _noteCtrl,
            focusNode: _noteFocus,
            textCapitalization: TextCapitalization.sentences,
            maxLength: 200,
            maxLines: 3,
            minLines: 1,
            decoration: InputDecoration(
              labelText: tr('Note (optional)'),
              hintText: tr('What this budget is for, or anything to remember'),
            ),
          ),
          const SizedBox(height: 8),
          Tr('Alert me at', style: theme.textTheme.bodyMedium),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              // The usual stops, and any other level this budget has.
              for (final level in {
                ..._commonLevels,
                ..._levels,
              }.toList()..sort())
                FilterChip(
                  label: Text('$level%'),
                  selected: _levels.contains(level),
                  onSelected: (on) => setState(
                    () => on ? _levels.add(level) : _levels.remove(level),
                  ),
                ),
              ActionChip(
                avatar: const AppIcon(Icons.add_rounded, size: 18),
                label: const Tr('Other'),
                onPressed: _addLevel,
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            _levels.isEmpty
                ? tr("No early alerts — you'll hear only if it goes over.")
                : tr('Each one alerts once a budget period. Going over always '
                      'alerts too.'),
            style: theme.textTheme.bodySmall?.copyWith(
              color: cs.onSurfaceVariant,
            ),
          ),
          if (hasBudget && ref.watch(appModeProvider) != AppMode.basic) ...[
            const SizedBox(height: 8),
            _OverflowTargetTile(
              targetCategoryId: _overflowTarget,
              onTap: () async {
                final chosen = await _pickOverflowTargetCategory(
                  context: context,
                  excludeCategoryId: widget.category.id,
                  currentTarget: _overflowTarget,
                );
                if (chosen == null) return; // dismissed — no change
                setState(
                  () => _overflowTarget = identical(
                    chosen,
                    _clearOverflowTarget,
                  )
                      ? null
                      : chosen as int,
                );
              },
            ),
          ],
          if (hasBudget && ref.watch(appModeProvider) == AppMode.pro) ...[
            const SizedBox(height: 8),
            Material(
              color: cs.surfaceContainerHigh,
              borderRadius: BorderRadius.circular(14),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 4,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    AppSwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Tr('Rollover'),
                      subtitle: Text(
                        _rolloverEnabled
                            ? tr('Unspent budget carries into next period')
                            : tr('Off — each period starts fresh'),
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: cs.onSurfaceVariant,
                        ),
                      ),
                      value: _rolloverEnabled,
                      onChanged: (v) => setState(() => _rolloverEnabled = v),
                    ),
                    if (_rolloverEnabled) ...[
                      Text(
                        tr('Carries in {0}% of what '
                        "was left over last period", [_rolloverDecayPct.round()]),
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: cs.onSurfaceVariant,
                        ),
                      ),
                      Slider(
                        value: _rolloverDecayPct,
                        min: 0,
                        max: 100,
                        divisions: 20,
                        label: '${_rolloverDecayPct.round()}%',
                        onChanged: (v) =>
                            setState(() => _rolloverDecayPct = v),
                      ),
                      const SizedBox(height: 4),
                    ],
                  ],
                ),
              ),
            ),
          ],
          const SizedBox(height: 12),
          FilledButton(
            onPressed: _save,
            child: const Padding(
              padding: EdgeInsets.symmetric(vertical: 4),
              child: Tr('Save'),
            ),
          ),
          if (hasBudget) ...[
            const SizedBox(height: 4),
            TextButton(
              onPressed: _remove,
              style: TextButton.styleFrom(foregroundColor: AppColors.expense),
              child: const Tr('Remove budget'),
            ),
          ],
        ],
      ),
    );
  }
}

/// Shows the current Overflow target (see [Budgets.overflowTargetCategoryId])
/// for this budget, or that it's off — tap to change.
class _OverflowTargetTile extends ConsumerWidget {
  const _OverflowTargetTile({required this.targetCategoryId, required this.onTap});

  final int? targetCategoryId;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final targetName = targetCategoryId == null
        ? null
        : ref.watch(categoryMapProvider)[targetCategoryId]?.name;

    return Material(
      color: cs.surfaceContainerHigh,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          child: Row(
            children: [
              AppIcon(Icons.call_split_rounded, color: cs.onSurfaceVariant),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Tr(
                      'Overflow',
                      style: theme.textTheme.bodyMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    Text(
                      targetName == null
                          ? tr('Off — spending over budget just shows overspent')
                          : tr('Excess counted against {0}', [targetName]),
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: cs.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              AppIcon(Icons.chevron_right_rounded, color: cs.onSurfaceVariant),
            ],
          ),
        ),
      ),
    );
  }
}

/// Sentinel [_pickOverflowTargetCategory] returns for "Off" (clear the
/// target) — distinct from `null`, which means the sheet was dismissed
/// without a choice and nothing should change.
const _clearOverflowTarget = Object();

/// Prompts for [BudgetEditSheet]'s overflow target. Returns the chosen
/// category id, [_clearOverflowTarget] for "Off", or `null` if the user
/// backed out. Excludes [excludeCategoryId] itself and its parent/child —
/// the DB layer ([AppDatabase.setBudgetOverflowTarget]) is the authority on
/// cycles and rejects those with a message surfaced on save; this is just a
/// head start that avoids the obvious, common round-trip.
Future<Object?> _pickOverflowTargetCategory({
  required BuildContext context,
  required int excludeCategoryId,
  required int? currentTarget,
}) {
  return showAppSheet<Object>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => _OverflowTargetSheet(
      excludeCategoryId: excludeCategoryId,
      currentTarget: currentTarget,
    ),
  );
}

class _OverflowTargetSheet extends ConsumerWidget {
  const _OverflowTargetSheet({
    required this.excludeCategoryId,
    required this.currentTarget,
  });

  final int excludeCategoryId;
  final int? currentTarget;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final cats = ref.watch(categoryMapProvider);
    final self = cats[excludeCategoryId];
    final categoriesAsync = ref.watch(
      categoriesProvider(CategoryKind.expense),
    );

    return SafeArea(
      top: false,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.of(context).size.height * 0.7,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 4),
              child: Tr(
                'Overflow into which category?',
                style: theme.textTheme.titleLarge?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
              child: Tr(
                'Spending over this budget will show up against the chosen '
                "category's total instead — never the other way around.",
                style: theme.textTheme.bodySmall?.copyWith(
                  color: cs.onSurfaceVariant,
                ),
              ),
            ),
            Flexible(
              child: categoriesAsync.when(
                loading: () => const Padding(
                  padding: EdgeInsets.all(32),
                  child: Center(child: CircularProgressIndicator()),
                ),
                error: (_, _) => const SizedBox.shrink(),
                data: (categories) {
                  final options = categories.where((c) {
                    if (c.id == excludeCategoryId) return false;
                    if (self != null && c.id == self.parentId) return false;
                    if (c.parentId == excludeCategoryId) return false;
                    return true;
                  }).toList();
                  return ListView(
                    shrinkWrap: true,
                    children: [
                      AppListTile(
                        leading: const AppIcon(Icons.block_rounded),
                        title: const Tr('Off'),
                        selected: currentTarget == null,
                        onTap: () => Navigator.of(
                          context,
                        ).pop(_clearOverflowTarget),
                      ),
                      for (final c in options)
                        AppListTile(
                          leading: KeyIcon(
                            c.iconKey,
                            color: Color(c.colorValue),
                          ),
                          title: Text(c.name),
                          selected: currentTarget == c.id,
                          onTap: () => Navigator.of(context).pop(c.id),
                        ),
                    ],
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}
