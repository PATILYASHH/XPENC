import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/l10n/l10n.dart';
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
import 'multi_budget_section.dart';

/// Makes or edits a budget over several categories (GitHub #229): name,
/// amount, time period, colour and icon, the categories it counts, a note.
class MultiBudgetEditorScreen extends ConsumerStatefulWidget {
  const MultiBudgetEditorScreen({this.budgetId, super.key});

  /// Null for a new one.
  final int? budgetId;

  @override
  ConsumerState<MultiBudgetEditorScreen> createState() =>
      _MultiBudgetEditorScreenState();
}

class _MultiBudgetEditorScreenState
    extends ConsumerState<MultiBudgetEditorScreen> {
  final _name = TextEditingController();
  final _note = TextEditingController();
  final _amount = AmountKeypadController();
  final _nameFocus = FocusNode();
  final _noteFocus = FocusNode();

  var _iconKey = 'other';
  int _colorValue = kSwatchColors[1];
  DateTimeRange? _dates;
  final _picked = <int>{};
  final _levels = <int>{80};
  var _showSubcategories = false;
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
    final cats = await db.select(db.categories).get();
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
      _amount.setAmount(b.amount);
      _iconKey = b.iconKey;
      _colorValue = b.colorValue;
      if (b.hasDates) {
        _dates = DateTimeRange(start: b.startDate!, end: b.endDate!);
      }
      _picked.addAll(found.categoryIds);
      _levels
        ..clear()
        ..addAll(b.alertLevelsPct);
      _showSubcategories = cats.any(
        (c) => c.parentId != null && _picked.contains(c.id),
      );
    });
  }

  @override
  void dispose() {
    _name.dispose();
    _note.dispose();
    _amount.dispose();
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
      await ref
          .read(dbProvider)
          .saveMultiBudget(
            id: widget.budgetId,
            name: _name.text,
            amount: _amount.amount,
            categoryIds: {..._picked},
            iconKey: _iconKey,
            colorValue: _colorValue,
            startDate: _dates?.start,
            endDate: _dates?.end,
            alertLevels: _levels.toList(),
            note: _note.text,
          );
      navigator.pop();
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
    // Past the budget's own page too: there's nothing left to show there.
    navigator
      ..pop()
      ..pop();
  }

  void _toggle(CategoryRow c, bool on, List<CategoryRow> all) => setState(() {
    if (!on) {
      _picked.remove(c.id);
      return;
    }
    _picked.add(c.id);
    // Its subcategories now count through it.
    _picked.removeAll([
      for (final s in all)
        if (s.parentId == c.id) s.id,
    ]);
  });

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
        if (_picked.contains(c.id)) c,
    ];
    final byId = {for (final c in all) c.id: c};
    final mains = [
      for (final c in all)
        if (c.parentId == null) c,
    ];
    final subs = [
      for (final c in all)
        if (c.parentId != null && !_picked.contains(c.parentId)) c,
    ];
    final muted = theme.textTheme.bodySmall?.copyWith(
      color: cs.onSurfaceVariant,
    );
    Widget label(String text) => Padding(
      padding: const EdgeInsets.only(top: 24, bottom: 10),
      child: Text(text, style: theme.textTheme.titleSmall),
    );
    Widget chip(CategoryRow c) {
      final parent = byId[c.parentId]?.name;
      return FilterChip(
        key: ValueKey('budgetCategory-${c.id}'),
        avatar: KeyIcon(c.iconKey, color: Color(c.colorValue), size: 18),
        showCheckmark: true,
        label: Text(parent == null ? c.name : '$parent › ${c.name}'),
        selected: _picked.contains(c.id),
        onSelected: (on) => _toggle(c, on, all),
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
            const SizedBox(height: 16),
            ColorSwatchPicker(
              selected: _colorValue,
              onChanged: (c) => setState(() => _colorValue = c),
            ),
            const SizedBox(height: 16),
            AmountKeypadField(
              controller: _amount,
              label: tr('Amount'),
              yieldTo: [_nameFocus, _noteFocus],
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
                  label: Text(
                    _dates == null
                        ? tr('Set dates')
                        : multiBudgetDatesLabel(_dates!.start, _dates!.end),
                  ),
                  selected: _dates != null,
                  onSelected: (_) => _pickDates(),
                ),
              ],
            ),
            label(tr('Categories')),
            Text(
              tr('A main category brings its subcategories with it. Spending '
                  'inside a mode is never counted.'),
              style: muted,
            ),
            const SizedBox(height: 4),
            Wrap(
              children: [
                TextButton(
                  onPressed: () => setState(
                    () => _picked
                      ..clear()
                      ..addAll(mains.map((c) => c.id)),
                  ),
                  child: const Tr('Select all'),
                ),
                if (_picked.isNotEmpty)
                  TextButton(
                    onPressed: () => setState(_picked.clear),
                    child: const Tr('Clear'),
                  ),
                if (!_showSubcategories && subs.isNotEmpty)
                  TextButton(
                    onPressed: () => setState(() => _showSubcategories = true),
                    child: const Tr('Show subcategories'),
                  ),
              ],
            ),
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                for (final c in mains) chip(c),
                if (_showSubcategories)
                  for (final c in subs) chip(c),
              ],
            ),
            label(tr('Alert me at')),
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
