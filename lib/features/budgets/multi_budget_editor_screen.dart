import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/l10n/l10n.dart';
import '../../core/money.dart';
import '../../core/theme/app_colors.dart';
import '../../core/widgets/amount_keypad_field.dart';
import '../../core/widgets/app_surfaces.dart';
import '../../core/widgets/color_swatch_picker.dart';
import '../../core/widgets/custom_icon_badge.dart';
import '../../core/widgets/icon_picker_sheet.dart';
import '../../core/widgets/nav_bar_inset.dart';
import '../../data/database.dart';
import '../../data/multi_budgets_db.dart';
import '../../data/providers.dart';
import '../../data/tables.dart';
import 'own_budget_view.dart';

/// Makes or edits a budget of its own (GitHub #229), such as "2027". A new
/// one starts empty: the user adds only the categories it's for, each with
/// its own limit, and any of the extras ([_Extra]). Monthly, the category
/// limits, is never read or changed here. Pops the saved budget's id.
class MultiBudgetEditorScreen extends ConsumerStatefulWidget {
  const MultiBudgetEditorScreen({this.budgetId, super.key});

  /// Null for a new one.
  final int? budgetId;

  @override
  ConsumerState<MultiBudgetEditorScreen> createState() =>
      _MultiBudgetEditorScreenState();
}

/// What a budget can do without, added from the chips at the bottom.
enum _Extra { total, alerts, colour, note }

class _MultiBudgetEditorScreenState
    extends ConsumerState<MultiBudgetEditorScreen> {
  final _name = TextEditingController();
  final _note = TextEditingController();
  final _amount = AmountKeypadController();
  final _keypads = AmountKeypadFieldGroup();
  final _nameFocus = FocusNode();
  final _noteFocus = FocusNode();

  var _iconKey = 'other';
  int _colorValue = kSwatchColors[1];
  DateTimeRange? _dates;
  var _renewsMonthly = false;

  /// The categories in it, in the order they were added, with their limits.
  final _limits = <int, AmountKeypadController>{};
  final _levels = <int>{};
  final _extras = <_Extra>{};
  var _loaded = false;
  var _missing = false;
  var _saving = false;

  bool get _isNew => widget.budgetId == null;

  @override
  void initState() {
    super.initState();
    _isNew ? _loaded = true : _load();
  }

  Future<void> _load() async {
    final db = ref.read(dbProvider);
    final found = (await db.watchMultiBudgets().first)
        .where((b) => b.budget.id == widget.budgetId)
        .firstOrNull;
    if (!mounted) return;
    setState(() {
      _loaded = true;
      if (found == null) {
        _missing = true;
        return;
      }
      final b = found.budget;
      _name.text = b.name;
      _note.text = b.note ?? '';
      _iconKey = b.iconKey;
      _colorValue = b.colorValue;
      if (b.hasDates) {
        _dates = DateTimeRange(start: b.startDate!, end: b.endDate!);
        _renewsMonthly = b.renewsMonthly;
      }
      for (final id in found.categoryIds) {
        _addCategory(id, found.limits[id]);
      }
      _levels.addAll(b.alertLevelsPct);
      if (!found.totalIsSum) {
        _amount.setAmount(b.amount);
        _extras.add(_Extra.total);
      }
      if (_levels.isNotEmpty) _extras.add(_Extra.alerts);
      if (_note.text.isNotEmpty) _extras.add(_Extra.note);
    });
  }

  void _addCategory(int id, [Money? limit]) {
    if (_limits.containsKey(id)) return;
    final c = AmountKeypadController()..addListener(_limitChanged);
    _limits[id] = c;
    if (limit != null) c.setAmount(limit);
  }

  void _removeCategory(int id) {
    final c = _limits.remove(id);
    if (c == null) return;
    // Its field goes with this frame, and still listens until then.
    WidgetsBinding.instance.addPostFrameCallback((_) => c.dispose());
  }

  /// The sum below the limits follows them.
  void _limitChanged() {
    if (mounted) setState(() {});
  }

  Money get _sum => sumOfLimits([for (final c in _limits.values) c.amount]);

  Future<void> _pickCategories(List<CategoryRow> all) async {
    FocusScope.of(context).unfocus();
    _keypads.clear();
    final picked = await showAppSheet<Set<int>>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => _CategoriesSheet(all: all, picked: {..._limits.keys}),
    );
    if (picked == null || !mounted) return;
    setState(() {
      for (final id in [..._limits.keys]) {
        if (!picked.contains(id)) _removeCategory(id);
      }
      picked.forEach(_addCategory);
    });
  }

  @override
  void dispose() {
    _name.dispose();
    _note.dispose();
    _amount.dispose();
    for (final c in _limits.values) {
      c.dispose();
    }
    _keypads.dispose();
    _nameFocus.dispose();
    _noteFocus.dispose();
    super.dispose();
  }

  Future<void> _pickDates() async {
    final picked = await showDateRangePicker(
      context: context,
      initialDateRange: _dates,
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
    );
    if (picked != null && mounted) setState(() => _dates = picked);
  }

  Future<void> _save() async {
    if (_saving) return;
    setState(() => _saving = true);
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    try {
      final id = await ref
          .read(dbProvider)
          .saveMultiBudget(
            id: widget.budgetId,
            name: _name.text,
            amount: _extras.contains(_Extra.total) && _amount.text.isNotEmpty
                ? _amount.amount
                : null,
            categoryIds: {..._limits.keys},
            limits: {
              for (final MapEntry(key: id, value: c) in _limits.entries)
                if (c.text.isNotEmpty) id: c.amount,
            },
            iconKey: _iconKey,
            colorValue: _colorValue,
            startDate: _dates?.start,
            endDate: _dates?.end,
            renewsMonthly: _renewsMonthly,
            alertLevels: _levels.toList(),
            note: _note.text,
          );
      navigator.pop(id);
    } on ArgumentError catch (e) {
      messenger.showSnackBar(
        SnackBar(
          content: Text(e.message?.toString() ?? tr('Could not save budget')),
        ),
      );
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _remove() async {
    final sure = await showAppDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Tr('Remove this budget?'),
        content: const Tr('Its categories and transactions stay as they are.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Tr('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Tr('Remove'),
          ),
        ],
      ),
    );
    if (sure != true || !mounted) return;
    final navigator = Navigator.of(context);
    await ref.read(dbProvider).deleteMultiBudget(widget.budgetId!);
    navigator.pop();
  }

  /// The year most worth planning now: the next one from October on.
  static int get _planYear {
    final now = DateTime.now();
    return now.month >= 10 ? now.year + 1 : now.year;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final title = _isNew ? tr('New budget') : tr('Edit budget');
    if (!_loaded || _missing) {
      return Scaffold(
        appBar: AppTopBar(title: Text(title)),
        body: Center(
          child: _missing
              ? const Tr('Budget not found')
              : const CircularProgressIndicator(),
        ),
      );
    }
    final all = [
      ...?ref.watch(categoriesProvider(CategoryKind.expense)).valueOrNull,
      // One already picked can still be seen, and unpicked, once archived.
      for (final c
          in ref.watch(archivedCategoriesProvider).valueOrNull ??
              const <CategoryRow>[])
        if (_limits.containsKey(c.id)) c,
    ];
    final byId = {for (final c in all) c.id: c};
    final year = DateTimeRange(
      start: DateTime(_planYear),
      end: DateTime(_planYear, 12, 31),
    );
    final isYear = _dates == year && _renewsMonthly;
    // By name on the chips; what isn't in the budget yet is offered there.
    final extras = {
      _Extra.total: tr('Total limit'),
      _Extra.alerts: tr('Alert me at'),
      _Extra.colour: tr('Colour'),
      _Extra.note: tr('Note'),
    };
    final muted = theme.textTheme.bodySmall?.copyWith(
      color: cs.onSurfaceVariant,
    );
    Widget label(String text) => Padding(
      padding: const EdgeInsets.only(top: 24, bottom: 10),
      child: Text(text, style: theme.textTheme.titleSmall),
    );
    Widget line(int id, AmountKeypadController limit) {
      final c = byId[id];
      final parent = byId[c?.parentId]?.name;
      final name = c?.name ?? '';
      return AppCard(
        key: ValueKey('budgetLine-$id'),
        margin: const EdgeInsets.only(bottom: 12),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  if (c != null)
                    KeyIcon(c.iconKey, color: Color(c.colorValue), size: 20),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      parent == null ? name : '$parent › $name',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleMedium,
                    ),
                  ),
                  IconButton(
                    tooltip: tr('Remove'),
                    onPressed: () => setState(() => _removeCategory(id)),
                    icon: const AppIcon(Icons.close_rounded, size: 20),
                  ),
                ],
              ),
              AmountKeypadField(
                controller: limit,
                label: tr('Limit'),
                group: _keypads,
                yieldTo: [_nameFocus, _noteFocus],
                isDense: true,
                displayKey: ValueKey('budgetLimit-$id'),
              ),
            ],
          ),
        ),
      );
    }

    return Scaffold(
      appBar: AppTopBar(
        title: Text(title),
        actions: [
          TextButton(
            key: const Key('saveMultiBudget'),
            onPressed: _saving ? null : _save,
            child: const Tr('Save'),
          ),
        ],
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 32).plusNavBar(context),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Tooltip(
                  message: tr('Icon'),
                  child: InkWell(
                    customBorder: const CircleBorder(),
                    onTap: () async {
                      final picked = await showIconPickerSheet(
                        context,
                        selected: _iconKey,
                        accentColor: Color(_colorValue),
                        allowEmoji: true,
                      );
                      if (picked != null && mounted) {
                        setState(() => _iconKey = picked);
                      }
                    },
                    child: Container(
                      width: 52,
                      height: 52,
                      decoration: BoxDecoration(
                        color: Color(_colorValue).withValues(alpha: 0.15),
                        shape: BoxShape.circle,
                      ),
                      child: IconWell.forKey(
                        _iconKey,
                        color: Color(_colorValue),
                        size: 26,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: TextField(
                    key: const Key('multiBudgetName'),
                    controller: _name,
                    focusNode: _nameFocus,
                    maxLength: 60,
                    textCapitalization: TextCapitalization.sentences,
                    decoration: InputDecoration(
                      labelText: tr('Name'),
                      hintText: tr('e.g. Home'),
                      counterText: '',
                    ),
                  ),
                ),
              ],
            ),
            label(tr('Time period')),
            Wrap(
              spacing: 8,
              children: [
                ChoiceChip(
                  label: const Tr('Every month'),
                  selected: _dates == null,
                  onSelected: (_) => setState(() => _dates = null),
                ),
                ChoiceChip(
                  key: const Key('budgetYear'),
                  label: Text('$_planYear'),
                  selected: isYear,
                  onSelected: (_) => setState(() {
                    _dates = year;
                    _renewsMonthly = true;
                  }),
                ),
                ChoiceChip(
                  label: Text(
                    _dates == null || isYear
                        ? tr('Set dates')
                        : multiBudgetDatesLabel(_dates!.start, _dates!.end),
                  ),
                  selected: _dates != null && !isYear,
                  onSelected: (_) => _pickDates(),
                ),
              ],
            ),
            if (_dates != null)
              AppSwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Tr('Start again every month'),
                subtitle: Text(
                  _renewsMonthly
                      ? tr('The limits are for each month in these dates')
                      : tr('The limits are for all of these dates together'),
                  style: muted,
                ),
                value: _renewsMonthly,
                onChanged: (v) => setState(() => _renewsMonthly = v),
              ),
            label(tr('Categories')),
            if (_limits.isEmpty) ...[
              Text(
                tr('Add only the ones this budget is for. Your other budgets '
                    'stay as they are.'),
                style: muted,
              ),
              const SizedBox(height: 12),
            ],
            for (final MapEntry(key: id, value: limit) in _limits.entries)
              line(id, limit),
            OutlinedButton.icon(
              key: const Key('addBudgetCategories'),
              onPressed: () => _pickCategories(all),
              icon: const AppIcon(Icons.add_rounded, size: 18),
              label: const Tr('Add categories'),
            ),
            if (_sum.isPositive) ...[
              const SizedBox(height: 12),
              Text(
                tr('Limits add up to {0}', [MoneyFormat.symbol(_sum)]),
                style: theme.textTheme.titleSmall,
              ),
            ],
            if (_extras.contains(_Extra.total)) ...[
              const SizedBox(height: 24),
              AmountKeypadField(
                controller: _amount,
                label: extras[_Extra.total],
                group: _keypads,
                yieldTo: [_nameFocus, _noteFocus],
              ),
              const SizedBox(height: 6),
              Text(
                tr('One limit over everything. With it, a category can do '
                    'without its own.'),
                style: muted,
              ),
            ],
            if (_extras.contains(_Extra.alerts)) ...[
              label(extras[_Extra.alerts]!),
              Text(
                tr('With none picked, it only alerts you while it is your main '
                    'budget, when you go over.'),
                style: muted,
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                children: [
                  for (final level in {
                    50,
                    75,
                    80,
                    90,
                    100,
                    ..._levels,
                  }.toList()..sort())
                    FilterChip(
                      label: Text('$level%'),
                      selected: _levels.contains(level),
                      onSelected: (on) => setState(
                        () => on ? _levels.add(level) : _levels.remove(level),
                      ),
                    ),
                ],
              ),
            ],
            if (_extras.contains(_Extra.colour)) ...[
              label(extras[_Extra.colour]!),
              ColorSwatchPicker(
                selected: _colorValue,
                onChanged: (c) => setState(() => _colorValue = c),
              ),
            ],
            if (_extras.contains(_Extra.note)) ...[
              const SizedBox(height: 24),
              TextField(
                controller: _note,
                focusNode: _noteFocus,
                maxLength: 200,
                minLines: 1,
                maxLines: 3,
                textCapitalization: TextCapitalization.sentences,
                decoration: InputDecoration(labelText: tr('Note (optional)')),
              ),
            ],
            const SizedBox(height: 24),
            Wrap(
              spacing: 8,
              children: [
                for (final MapEntry(key: extra, value: name) in extras.entries)
                  if (!_extras.contains(extra))
                    ActionChip(
                      key: ValueKey('budgetExtra-${extra.name}'),
                      avatar: const AppIcon(Icons.add_rounded, size: 18),
                      label: Text(name),
                      onPressed: () => setState(() => _extras.add(extra)),
                    ),
              ],
            ),
            if (!_isNew)
              TextButton(
                onPressed: _remove,
                style: TextButton.styleFrom(foregroundColor: AppColors.expense),
                child: const Tr('Remove budget'),
              ),
          ],
        ),
      ),
    );
  }
}

/// Ticks the categories a budget is for. Nothing is ticked to begin with in
/// a new one. Pops the ones ticked.
class _CategoriesSheet extends StatefulWidget {
  const _CategoriesSheet({required this.all, required this.picked});

  final List<CategoryRow> all;
  final Set<int> picked;

  @override
  State<_CategoriesSheet> createState() => _CategoriesSheetState();
}

class _CategoriesSheetState extends State<_CategoriesSheet> {
  late final _picked = {...widget.picked};

  void _toggle(CategoryRow c, bool on) => setState(() {
    if (!on) {
      _picked.remove(c.id);
      return;
    }
    _picked.add(c.id);
    // Its subcategories now count through it.
    _picked.removeAll([
      for (final s in widget.all)
        if (s.parentId == c.id) s.id,
    ]);
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final ids = {for (final c in widget.all) c.id};
    Widget tile(CategoryRow c, {bool sub = false, bool counted = false}) =>
        CheckboxListTile(
          key: ValueKey('budgetCategory-${c.id}'),
          contentPadding: EdgeInsets.only(left: sub ? 44 : 20, right: 12),
          secondary: KeyIcon(c.iconKey, color: Color(c.colorValue), size: 22),
          title: Text(c.name),
          value: counted || _picked.contains(c.id),
          onChanged: counted ? null : (on) => _toggle(c, on ?? false),
        );
    return SafeArea(
      top: false,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.8,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 8),
              child: Text(
                tr('A main category brings its subcategories with it. Spending '
                    'inside a mode is never counted.'),
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ),
            Flexible(
              child: Material(
                type: MaterialType.transparency,
                child: ListView(
                  shrinkWrap: true,
                  children: [
                    for (final c in widget.all)
                      if (c.parentId == null || !ids.contains(c.parentId)) ...[
                        tile(c),
                        for (final s in widget.all)
                          if (s.parentId == c.id)
                            tile(s, sub: true, counted: _picked.contains(c.id)),
                      ],
                  ],
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
              child: FilledButton(
                key: const Key('budgetCategoriesDone'),
                onPressed: () => Navigator.of(context).pop(_picked),
                child: const Tr('Done'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
