import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../core/app_icons.dart';
import '../../core/money.dart';
import '../../core/platform/platform_features.dart';
import '../../core/security/nct.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/bar_page_transition.dart';
import '../../core/widgets/amount_keypad_field.dart';
import '../../core/widgets/app_surfaces.dart';
import '../../core/widgets/module_shortcuts.dart';
import '../../core/widgets/custom_icon_badge.dart';
import '../../core/widgets/first_use_hint.dart';
import '../../core/widgets/money_text.dart';
import '../../data/database.dart';
import '../../data/mode_providers.dart';
import '../../data/providers.dart';
import '../../data/tables.dart';
import '../auto/recurring_rule_sheet.dart';
import '../../core/widgets/nav_bar_inset.dart';
import '../../core/week_start.dart';
import '../../core/l10n/l10n.dart';

/// A month calendar built by hand (no calendar package). Each day cell shows the
/// money in / out for that day and a dot when an open reminder falls on it.
/// Tapping a day reveals its reminders and transactions below the grid.
///
/// This screen keeps its own shown month in [State]; it deliberately never
/// touches [selectedMonthProvider] so it stays independent of the rest of the app.
///
/// [embedded] is true when this screen is a bottom-nav tab (GitHub #70) —
/// `AppShell`'s shared top bar owns the title/actions then, reached via
/// [calendarGoToTodaySignalProvider]/[calendarNewReminderSignalProvider]
/// rather than this widget's own `AppBar`. Default `false` keeps every
/// existing `/more/calendar` push exactly as it was.
/// The heatmap's shading rule, apart from the screen so it can be tested.
abstract final class CalendarScreenHeat {
  /// A day's money out as one of 0–[levels] shades against [maxOut], the
  /// month's biggest-spending day: 0 for nothing spent, and any spending at
  /// all at least 1, so a small day still shows.
  static int level(Money? out, int maxOut) {
    if (out == null || out.paise <= 0 || maxOut <= 0) return 0;
    return (out.paise * levels / maxOut).ceil().clamp(1, levels);
  }

  static const levels = 4;

  static Color color(int level) => level == 0
      ? Colors.transparent
      : AppColors.expense.withValues(
          alpha: const <double>[0, .14, .28, .46, .68][level],
        );
}

class CalendarScreen extends ConsumerStatefulWidget {
  const CalendarScreen({this.embedded = false, super.key});

  final bool embedded;

  @override
  ConsumerState<CalendarScreen> createState() => _CalendarScreenState();
}

class _CalendarScreenState extends ConsumerState<CalendarScreen> {
  /// First day of the month currently on screen.
  late DateTime _shownMonth;

  /// The tapped day, or `null` when nothing is selected.
  DateTime? _selectedDay;

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    _shownMonth = DateTime(now.year, now.month, 1);
    _selectedDay = _dateOnly(now);
    // A calendar left on another day, then rebuilt, starts on today again.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _publishAway();
    });
  }

  static DateTime _dateOnly(DateTime d) => DateTime(d.year, d.month, d.day);

  /// Anything but today selected — another day of this month too — which
  /// is when the Today action shows. A selection only ever falls in the
  /// shown month, so this also covers being on another month.
  bool get _awayFromToday => _selectedDay != _dateOnly(DateTime.now());

  /// Tells `AppShell`'s top bar, which owns the embedded tab's Today action.
  void _publishAway() {
    if (!widget.embedded) return;
    ref.read(calendarAwayFromTodayProvider.notifier).state = _awayFromToday;
  }

  void _goToToday() {
    final now = DateTime.now();
    setState(() {
      _shownMonth = DateTime(now.year, now.month, 1);
      _selectedDay = _dateOnly(now);
    });
    _publishAway();
  }

  void _stepMonth(int delta) {
    setState(() {
      _shownMonth = DateTime(_shownMonth.year, _shownMonth.month + delta, 1);
      // Selection belongs to whatever month it was made in; drop it on navigation.
      _selectedDay = null;
    });
    _publishAway();
  }

  void _selectDay(DateTime day) {
    setState(() => _selectedDay = day);
    _publishAway();
  }

  // ── Actions ─────────────────────────────────────────────────────────────────

  Future<void> _confirmMarkPaid(int id) async {
    final confirmed = await showAppDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Tr('Mark as paid'),
        content: const Tr(
          'This will not post anything by itself. '
          'Confirm to record the transaction.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Tr('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Tr('Confirm'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    final messenger = ScaffoldMessenger.of(context);
    try {
      await ref.read(dbProvider).setReminderStatus(id, ReminderStatus.done);
    } catch (_) {
      messenger.showSnackBar(
        const SnackBar(content: Tr('Could not update reminder')),
      );
      return;
    }
    messenger.showSnackBar(
      const SnackBar(
        content: Tr(
          "Marked done — add the transaction from + when you're ready.",
        ),
      ),
    );
  }

  Future<void> _deleteReminder(int id) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      await ref.read(dbProvider).deleteReminder(id);
      messenger.showSnackBar(const SnackBar(content: Tr('Reminder deleted')));
    } catch (_) {
      messenger.showSnackBar(
        const SnackBar(content: Tr('Could not delete reminder')),
      );
    }
  }

  void _openReminderSheet() {
    final initial = _selectedDay ?? _dateOnly(DateTime.now());
    showAppSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (_) => _ReminderSheet(initialDate: initial),
    );
  }

  /// The ➕: money in or out on the selected day (today when none is
  /// picked), or a reminder for it.
  Future<void> _openAddSheet() async {
    final day = _selectedDay ?? _dateOnly(DateTime.now());
    // Taken before the sheet opens: under Glass a sheet can take its opener
    // out of the tree, and the context with it. The router outlives both.
    final router = GoRouter.of(context);
    final choice = await showAppSheet<_AddChoice>(
      context: context,
      showDragHandle: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      builder: (_) => _AddForDaySheet(day: day),
    );
    final date = DateFormat('yyyy-MM-dd').format(day);
    switch (choice) {
      case null:
        return;
      case _AddChoice.moneyIn:
        router.push('/add?type=income&date=$date');
      case _AddChoice.moneyOut:
        router.push('/add?type=expense&date=$date');
      case _AddChoice.reminder:
        if (mounted) _openReminderSheet();
    }
  }

  // ── Build ─────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    // A focused mode's sandbox, or everything.
    final txAsync = ref.watch(viewTransactionsProvider);
    final categoryMap = ref.watch(categoryMapProvider);
    final accountMap = ref.watch(allAccountMapProvider);
    final openReminders = ref.watch(openRemindersProvider);
    final recurringRules =
        ref.watch(recurringRulesProvider).valueOrNull ?? const [];
    final showDayTotals = ref.watch(showCalendarDayTotalsProvider);

    if (widget.embedded) {
      ref.listen<int>(calendarGoToTodaySignalProvider, (_, _) => _goToToday());
      ref.listen<int>(calendarAddSignalProvider, (_, _) => _openAddSheet());
    }

    final body = txAsync.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (e, _) => Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(
            tr('Could not load calendar.\n{0}', [e]),
            textAlign: TextAlign.center,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.error,
            ),
          ),
        ),
      ),
      data: (txns) => _content(
        theme,
        txns,
        categoryMap,
        accountMap,
        openReminders,
        recurringRules,
        showDayTotals,
      ),
    );

    if (widget.embedded) return body;

    return Scaffold(
      appBar: AppTopBar(
        title: const Tr('Calendar'),
        actions: [
          if (_awayFromToday)
            IconButton(
              tooltip: tr('Today'),
              icon: const AppIcon(Icons.today_rounded),
              onPressed: _goToToday,
            ),
          IconButton(
            tooltip: tr('Add'),
            icon: const AppIcon(Icons.add_rounded),
            onPressed: _openAddSheet,
          ),
        ],
      ),
      body: body,
    );
  }

  Widget _content(
    ThemeData theme,
    List<TransactionRow> txns,
    Map<int, CategoryRow> categoryMap,
    Map<int, AccountRow> accountMap,
    List<ReminderRow> openReminders,
    List<RecurringRuleRow> recurringRules,
    bool showDayTotals,
  ) {
    // Per-day money in / out, plus which days carry a transfer (neither
    // income nor expense — a lateral move between the user's own accounts).
    final incomeByDay = <DateTime, Money>{};
    final expenseByDay = <DateTime, Money>{};
    final transferDays = <DateTime>{};
    for (final tx in txns) {
      final day = _dateOnly(tx.date);
      if (tx.type == TxType.transfer) {
        transferDays.add(day);
        continue;
      }
      if (tx.type == TxType.income) {
        incomeByDay[day] = (incomeByDay[day] ?? const Money.zero()) + tx.amount;
      } else {
        expenseByDay[day] =
            (expenseByDay[day] ?? const Money.zero()) + tx.amount;
      }
    }

    // Every open reminder and active Auto rule's next run — a probable event
    // ahead of today, or the day it lands and becomes an actual one (#67).
    final dueDays = <DateTime>{
      for (final r in openReminders) _dateOnly(r.dueDate),
      for (final r in recurringRules)
        if (r.isActive) _dateOnly(r.nextDueDate),
    };

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(
        20,
        8,
        20,
        32,
      ).plusNavBar(context).plusTopBar(context),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          FirstUseHint(
            id: 'calendar',
            icon: Icons.calendar_month_outlined,
            title: tr('Your month, day by day'),
            body: tr(
              'Each day shows what came in and went out. Tap a day for its '
              'entries, or to add one on that day.',
            ),
            padding: const EdgeInsets.only(bottom: 16),
          ),
          _monthHeader(theme),
          const SizedBox(height: 16),
          _weekdayHeader(theme),
          const SizedBox(height: 8),
          _grid(theme, incomeByDay, expenseByDay, transferDays, dueDays),
          const SizedBox(height: 8),
          _heatmapRow(theme),
          const SizedBox(height: 12),
          ModuleShortcuts([
            ModuleShortcut(Icons.autorenew_rounded, tr('Auto'), '/more/auto'),
            if (PlatformFeatures.notifications)
              ModuleShortcut(
                Icons.notifications_outlined,
                tr('Notifications'),
                '/more/settings/notifications',
              ),
            ModuleShortcut(
              Icons.receipt_long_outlined,
              tr('Transactions'),
              '/more/transactions',
            ),
          ], padding: EdgeInsets.zero),
          const SizedBox(height: 24),
          if (_selectedDay != null)
            ..._daySections(
              theme,
              txns,
              categoryMap,
              accountMap,
              openReminders,
              recurringRules,
              showDayTotals,
              incomeByDay[_selectedDay!],
              expenseByDay[_selectedDay!],
            ),
          const SizedBox(height: 20),
          Tr(
            'Reminders never post money on their own — you confirm each one.',
            textAlign: TextAlign.center,
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }

  // ── Month + weekday headers ─────────────────────────────────────────────────

  Widget _monthHeader(ThemeData theme) {
    return Row(
      children: [
        IconButton(
          tooltip: tr('Previous month'),
          icon: const AppIcon(Icons.chevron_left_rounded),
          onPressed: () => _stepMonth(-1),
        ),
        Expanded(
          child: Center(
            child: Text(
              DateFormat('MMMM yyyy').format(_shownMonth),
              style: theme.textTheme.titleLarge?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ),
        IconButton(
          tooltip: tr('Next month'),
          icon: const AppIcon(Icons.chevron_right_rounded),
          onPressed: () => _stepMonth(1),
        ),
      ],
    );
  }

  Widget _weekdayHeader(ThemeData theme) {
    final labels = ref.watch(weekStartProvider).initials;
    return Row(
      children: [
        for (final label in labels)
          Expanded(
            child: Center(
              child: Text(
                label,
                style: theme.textTheme.labelMedium?.copyWith(
                  fontWeight: FontWeight.w600,
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ),
          ),
      ],
    );
  }

  // ── Grid ────────────────────────────────────────────────────────────────────

  Widget _grid(
    ThemeData theme,
    Map<DateTime, Money> incomeByDay,
    Map<DateTime, Money> expenseByDay,
    Set<DateTime> transferDays,
    Set<DateTime> dueDays,
  ) {
    final daysInMonth = DateTime(
      _shownMonth.year,
      _shownMonth.month + 1,
      0,
    ).day;
    // Blank cells before the 1st — the week starts where the person chose
    // (GitHub #166).
    final leadingBlanks = ref
        .watch(weekStartProvider)
        .leadingBlanks(_shownMonth);
    final cellCount = leadingBlanks + daysInMonth;
    final today = _dateOnly(DateTime.now());
    // Figures instead of dots when asked for (GitHub #218) — never while
    // amounts are hidden, which is what the dots were for (#28).
    final amounts =
        ref.watch(calendarShowsAmountsProvider) &&
        !ref.watch(hideAmountsProvider);
    // The day, two lines of figures and a transfer dot; the lines grow
    // with the system font size.
    final line = MediaQuery.textScalerOf(context).scale(_amountFontSize) * 1.3;
    // Spending heatmap (GitHub #257): each day against the month's
    // biggest-spending day.
    final heatmap = ref.watch(calendarHeatmapProvider);
    var maxOut = 0;
    if (heatmap) {
      for (final e in expenseByDay.entries) {
        if (e.key.year == _shownMonth.year &&
            e.key.month == _shownMonth.month &&
            e.value.paise > maxOut) {
          maxOut = e.value.paise;
        }
      }
    }

    return GridView.builder(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      itemCount: cellCount,
      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 7,
        childAspectRatio: 0.8,
        mainAxisExtent: amounts ? 26 + 4 + 2 * line + 9 : null,
        crossAxisSpacing: 4,
        mainAxisSpacing: 4,
      ),
      itemBuilder: (context, index) {
        if (index < leadingBlanks) return const SizedBox.shrink();
        final dayNum = index - leadingBlanks + 1;
        final date = DateTime(_shownMonth.year, _shownMonth.month, dayNum);
        // Yellow while the reminder/Auto rule is still ahead of today; once
        // today catches up to it, it's no longer probable but actual (#67).
        final dueColor = !dueDays.contains(date)
            ? null
            : (date.isAfter(today) ? Colors.amber : AppColors.expense);
        return _dayCell(
          theme,
          date: date,
          income: incomeByDay[date],
          expense: expenseByDay[date],
          hasTransfer: transferDays.contains(date),
          dueColor: dueColor,
          isToday: date == today,
          isSelected: _selectedDay == date,
          amounts: amounts,
          heat: heatmap ? CalendarScreenHeat.level(expenseByDay[date], maxOut) : 0,
        );
      },
    );
  }

  /// The heatmap's switch, with its Less → More key while it's on.
  Widget _heatmapRow(ThemeData theme) {
    final on = ref.watch(calendarHeatmapProvider);
    final muted = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: on
                  ? Wrap(
                      key: const Key('heatLegend'),
                      spacing: 3,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(tr('Less'), style: muted),
                        const SizedBox(width: 3),
                        for (var l = 1; l <= CalendarScreenHeat.levels; l++)
                          Container(
                            width: 14,
                            height: 14,
                            decoration: BoxDecoration(
                              color: CalendarScreenHeat.color(l),
                              borderRadius: BorderRadius.circular(4),
                            ),
                          ),
                        const SizedBox(width: 3),
                        Text(tr('More'), style: muted),
                      ],
                    )
                  : const SizedBox.shrink(),
            ),
            // Embedded as a tab, the calendar has no Scaffold of its own
            // for the chip's ink to land on.
            Material(
              type: MaterialType.transparency,
              child: FilterChip(
                key: const Key('calendarHeatmap'),
                avatar: const AppIcon(
                  Icons.local_fire_department_outlined,
                  size: 18,
                ),
                label: const Tr('Heatmap'),
                selected: on,
                showCheckmark: false,
                onSelected: (v) => ref.read(dbProvider).setCalendarHeatmap(v),
              ),
            ),
          ],
        ),
        if (on)
          Tr('Each day is shaded by how much went out.', style: muted),
      ],
    );
  }

  static const _amountFontSize = 10.0;

  Widget _dayCell(
    ThemeData theme, {
    required DateTime date,
    required Money? income,
    required Money? expense,
    required bool hasTransfer,
    required Color? dueColor,
    required bool isToday,
    required bool isSelected,
    required bool amounts,
    int heat = 0,
  }) {
    final cs = theme.colorScheme;
    final inMoney = (income != null && !income.isZero) ? income : null;
    final outMoney = (expense != null && !expense.isZero) ? expense : null;
    final dots = [
      if (inMoney != null) AppColors.income,
      if (outMoney != null) AppColors.expense,
      if (hasTransfer) AppColors.transfer,
    ];

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => _selectDay(date),
      child: DecoratedBox(
        key: heat == 0 ? null : Key('heat-${date.day}-$heat'),
        decoration: BoxDecoration(
          color: CalendarScreenHeat.color(heat),
          borderRadius: BorderRadius.circular(10),
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.start,
          children: [
            Stack(
              clipBehavior: Clip.none,
              alignment: Alignment.center,
              children: [
                Container(
                  width: 26,
                  height: 26,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: isSelected ? cs.secondary : Colors.transparent,
                    shape: BoxShape.circle,
                  ),
                  child: Text(
                    '${date.day}',
                    style: theme.textTheme.labelLarge?.copyWith(
                      fontWeight: isToday ? FontWeight.w800 : FontWeight.w500,
                      color: isSelected
                          ? Colors.white
                          : (isToday ? cs.secondary : cs.onSurface),
                      fontFeatures: kTabularFigures,
                    ),
                  ),
                ),
                if (dueColor != null && !isSelected)
                  Positioned(
                    right: 1,
                    top: 1,
                    child: Container(
                      width: 6,
                      height: 6,
                      decoration: BoxDecoration(
                        color: dueColor,
                        shape: BoxShape.circle,
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 4),
            if (amounts) ...[
              // The day's money in over its money out, small and compact
              // ("1.2K") — a transfer, which is neither, keeps its dot.
              if (inMoney != null)
                _cellAmount(theme, inMoney, AppColors.income),
              if (outMoney != null)
                _cellAmount(theme, outMoney, AppColors.expense),
              if (hasTransfer) ...[
                const SizedBox(height: 2),
                _cellDot(AppColors.transfer),
              ],
            ]
            // A plain dot per direction, not the amount itself — keeps the grid
            // readable at a glance and, unlike a printed figure, gives away
            // nothing if the screen is glimpsed by someone else (GitHub #28).
            else if (dots.isNotEmpty)
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (var i = 0; i < dots.length; i++) ...[
                    if (i > 0) const SizedBox(width: 4),
                    _cellDot(dots[i]),
                  ],
                ],
              ),
          ],
        ),
      ),
    );
  }

  /// One line of a day cell's figures: shrinks to fit, never wraps.
  Widget _cellAmount(ThemeData theme, Money amount, Color color) => SizedBox(
    width: double.infinity,
    child: FittedBox(
      fit: BoxFit.scaleDown,
      child: Text(
        MoneyFormat.compactBare(amount),
        maxLines: 1,
        style: theme.textTheme.labelSmall?.copyWith(
          color: color,
          fontSize: _amountFontSize,
          fontWeight: FontWeight.w600,
          height: 1.3,
          fontFeatures: kTabularFigures,
        ),
      ),
    ),
  );

  Widget _cellDot(Color color) => Container(
    width: 5,
    height: 5,
    decoration: BoxDecoration(color: color, shape: BoxShape.circle),
  );

  // ── Selected-day sections ───────────────────────────────────────────────────

  List<Widget> _daySections(
    ThemeData theme,
    List<TransactionRow> txns,
    Map<int, CategoryRow> categoryMap,
    Map<int, AccountRow> accountMap,
    List<ReminderRow> openReminders,
    List<RecurringRuleRow> recurringRules,
    bool showDayTotals,
    Money? dayIncome,
    Money? dayExpense,
  ) {
    final day = _selectedDay!;
    final dayReminders =
        openReminders.where((r) => _dateOnly(r.dueDate) == day).toList()
          ..sort((a, b) => a.dueDate.compareTo(b.dueDate));
    // The yellow/red dot on this day may come from an Auto rule rather than
    // a Reminder — without this, tapping that day showed nothing at all for
    // it (GitHub #69), even though the dot promised something was there.
    final dueRules =
        recurringRules
            .where((r) => r.isActive && _dateOnly(r.nextDueDate) == day)
            .toList()
          ..sort((a, b) => a.name.compareTo(b.name));
    final dayTx = txns.where((t) => _dateOnly(t.date) == day).toList()
      ..sort((a, b) => b.date.compareTo(a.date));

    final widgets = <Widget>[
      Text(
        DateFormat('EEE, d MMM yyyy').format(day),
        style: theme.textTheme.titleMedium?.copyWith(
          fontWeight: FontWeight.w700,
        ),
      ),
      const SizedBox(height: 12),
      if (showDayTotals &&
          ((dayIncome != null && !dayIncome.isZero) ||
              (dayExpense != null && !dayExpense.isZero))) ...[
        _dayTotalsStrip(theme, dayIncome, dayExpense),
        const SizedBox(height: 16),
      ],
    ];

    if (dayReminders.isEmpty && dueRules.isEmpty && dayTx.isEmpty) {
      widgets.add(_emptyCard(theme, tr('Nothing on this day.')));
      return widgets;
    }

    if (dueRules.isNotEmpty) {
      widgets
        ..add(_sectionLabel(theme, tr('Auto rules due')))
        ..add(const SizedBox(height: 8))
        ..addAll(dueRules.map((r) => _dueRuleTile(theme, r)))
        ..add(const SizedBox(height: 16));
    }

    if (dayReminders.isNotEmpty) {
      widgets
        ..add(_sectionLabel(theme, tr('Reminders')))
        ..add(const SizedBox(height: 8))
        ..addAll(dayReminders.map((r) => _reminderTile(theme, r)))
        ..add(const SizedBox(height: 16));
    }

    if (dayTx.isNotEmpty) {
      widgets
        ..add(_sectionLabel(theme, tr('Transactions')))
        ..add(const SizedBox(height: 8))
        ..addAll(dayTx.map((t) => _txTile(theme, t, categoryMap, accountMap)));
    }

    return widgets;
  }

  /// The selected day's money in/out — only the sides that actually have
  /// something, per GitHub #75 (a day with only expenses shows just the
  /// outflow total, and vice versa). Toggled off entirely from Settings.
  Widget _dayTotalsStrip(ThemeData theme, Money? income, Money? expense) {
    final showIncome = income != null && !income.isZero;
    final showExpense = expense != null && !expense.isZero;

    Widget totalTile(String label, Money amount, Color color, IconData icon) {
      return Expanded(
        child: AppCard(
          color: color.withValues(alpha: 0.08),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            child: Row(
              children: [
                AppIcon(icon, color: color, size: 20),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        label,
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                      MoneyText(
                        amount,
                        color: color,
                        style: theme.textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    return Row(
      children: [
        if (showIncome)
          totalTile(
            tr('In'),
            income,
            AppColors.income,
            Icons.arrow_downward_rounded,
          ),
        if (showIncome && showExpense) const SizedBox(width: 12),
        if (showExpense)
          totalTile(
            tr('Out'),
            expense,
            AppColors.expense,
            Icons.arrow_upward_rounded,
          ),
      ],
    );
  }

  Widget _sectionLabel(ThemeData theme, String text) => Text(
    text,
    style: theme.textTheme.titleSmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    ),
  );

  Widget _emptyCard(ThemeData theme, String text) => AppCard(
    child: Padding(
      padding: const EdgeInsets.symmetric(vertical: 28, horizontal: 20),
      child: Center(
        child: Text(
          text,
          style: theme.textTheme.bodyMedium?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      ),
    ),
  );

  Widget _reminderTile(ThemeData theme, ReminderRow r) {
    final cs = theme.colorScheme;
    final isPay = r.direction == ReminderDirection.pay;
    final accent = isPay ? AppColors.expense : AppColors.income;

    return AppCard(
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 8, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: accent.withValues(alpha: 0.15),
                    shape: BoxShape.circle,
                  ),
                  child: IconWell(
                    isPay
                        ? Icons.arrow_upward_rounded
                        : Icons.arrow_downward_rounded,
                    color: accent,
                    size: 20,
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        r.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.titleMedium,
                      ),
                      const SizedBox(height: 4),
                      Row(
                        children: [
                          _directionChip(isPay),
                          if (r.amount != null) ...[
                            const SizedBox(width: 8),
                            MoneyText(
                              r.amount!,
                              color: accent,
                              style: theme.textTheme.bodyMedium?.copyWith(
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: tr('Delete reminder'),
                  icon: AppIcon(
                    Icons.delete_outline_rounded,
                    color: cs.onSurfaceVariant,
                  ),
                  onPressed: () => _deleteReminder(r.id),
                ),
              ],
            ),
            Align(
              alignment: Alignment.centerRight,
              child: TextButton(
                onPressed: () => _confirmMarkPaid(r.id),
                child: const Tr('Mark as paid'),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// An Auto rule whose `nextDueDate` lands on the selected day — it posts
  /// itself on schedule with no confirmation step, so unlike [_reminderTile]
  /// there's no "mark as paid" here, just a way to see what the dot means
  /// and jump to the rule if it needs adjusting.
  Widget _dueRuleTile(ThemeData theme, RecurringRuleRow r) {
    final cs = theme.colorScheme;
    final isExpense = r.kind == CategoryKind.expense;
    final accent = isExpense ? AppColors.expense : AppColors.income;
    final onPromo = r.promoAmount != null && (r.promoOccurrencesLeft ?? 0) > 0;

    return AppCard(
      margin: const EdgeInsets.only(bottom: 12),
      child: AppListTile(
        leading: CircleAvatar(
          backgroundColor: accent.withValues(alpha: 0.15),
          foregroundColor: accent,
          child: AppIcon(
            isExpense ? Icons.north_east_rounded : Icons.south_west_rounded,
          ),
        ),
        title: Text(r.name, maxLines: 1, overflow: TextOverflow.ellipsis),
        subtitle: Text(
          onPromo
              ? tr('Auto rule · promo ×{0}', [r.promoOccurrencesLeft])
              : r.isEstimate
              ? tr('Auto rule · estimate')
              : tr('Auto rule'),
          style: theme.textTheme.bodySmall?.copyWith(
            color: cs.onSurfaceVariant,
          ),
        ),
        trailing: MoneyText(
          onPromo ? r.promoAmount! : r.amount,
          color: accent,
          style: theme.textTheme.bodyLarge?.copyWith(
            fontWeight: FontWeight.w600,
          ),
        ),
        onTap: () => showRecurringRuleSheet(context, existing: r),
      ),
    );
  }

  Widget _directionChip(bool isPay) {
    final color = isPay ? AppColors.expense : AppColors.income;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.15),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        isPay ? tr('Pay') : tr('Receive'),
        style: TextStyle(
          color: color,
          fontSize: 11,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }

  Widget _txTile(
    ThemeData theme,
    TransactionRow tx,
    Map<int, CategoryRow> categoryMap,
    Map<int, AccountRow> accountMap,
  ) {
    final isTransfer = tx.type == TxType.transfer;
    final category = tx.categoryId == null ? null : categoryMap[tx.categoryId];
    final account = accountMap[tx.accountId];
    final toAccount = tx.toAccountId == null
        ? null
        : accountMap[tx.toAccountId];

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
        : AppIcons.resolve(category?.iconKey ?? 'other');

    final title = isTransfer
        ? tr('Transfer')
        : (category?.name ?? tr('Uncategorised'));
    final base = isTransfer
        ? '${account?.name ?? '—'} → ${toAccount?.name ?? '—'}'
        : (account?.name ?? '—');
    final note = tx.note?.trim();
    final subtitle = (note != null && note.isNotEmpty) ? '$base · $note' : base;

    final displayAmount = tx.type.takesFromAccount ? -tx.amount : tx.amount;

    return AppCard(
      margin: const EdgeInsets.only(bottom: 12),
      child: NctVeil(
        active: tx.isNct,
        child: AppListTile(
          leading: CircleAvatar(
            backgroundColor: accent.withValues(alpha: 0.15),
            child: transactionRowIcon(
              customIcon:
                  tx.customIcon ??
                  (isTransfer ? null : AppIcons.badgeOf(category?.iconKey)),
              fallback: icon,
              size: 22,
              color: accent,
            ),
          ),
          title: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis),
          subtitle: Text(
            subtitle,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          trailing: MoneyText(
            displayAmount,
            signed: !isTransfer,
            color: colorForTxType(tx.type),
            style: theme.textTheme.bodyLarge?.copyWith(
              fontWeight: FontWeight.w600,
            ),
          ),
          // Same destination a tap in the Transactions tab opens (GitHub #56)
          // — the calendar's day list gave no way in before this.
          onTap: () => pushZoom(context, '/transaction/${tx.id}'),
        ),
      ),
    );
  }
}

// ── Add-on-a-day sheet ────────────────────────────────────────────────────────

enum _AddChoice { moneyIn, moneyOut, reminder }

/// What the calendar's ➕ can add on [day].
class _AddForDaySheet extends StatelessWidget {
  const _AddForDaySheet({required this.day});

  final DateTime day;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    void pick(_AddChoice choice) => Navigator.of(context).pop(choice);

    Widget money(TxType type, _AddChoice choice) => AppListTile(
      leading: AppIcon(iconForTxType(type), color: colorForTxType(type)),
      title: Text(labelForTxType(type)),
      onTap: () => pick(choice),
    );

    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.only(bottom: 8).plusNavBar(context),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 8),
              child: Text(
                tr('Add on {0}', [DateFormat('EEE, d MMM yyyy').format(day)]),
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            money(TxType.income, _AddChoice.moneyIn),
            money(TxType.expense, _AddChoice.moneyOut),
            AppListTile(
              leading: const AppIcon(Icons.notifications_outlined),
              title: const Tr('Reminder'),
              subtitle: const Tr('Never posts money on its own.'),
              onTap: () => pick(_AddChoice.reminder),
            ),
          ],
        ),
      ),
    );
  }
}

// ── Add-reminder sheet ────────────────────────────────────────────────────────

class _ReminderSheet extends ConsumerStatefulWidget {
  const _ReminderSheet({required this.initialDate});

  final DateTime initialDate;

  @override
  ConsumerState<_ReminderSheet> createState() => _ReminderSheetState();
}

class _ReminderSheetState extends ConsumerState<_ReminderSheet> {
  final TextEditingController _titleCtrl = TextEditingController();
  final _titleFocus = FocusNode();
  final _amountCtrl = AmountKeypadController();

  ReminderDirection _direction = ReminderDirection.pay;
  late DateTime _dueDate;
  double _notifyDays = 0;

  @override
  void initState() {
    super.initState();
    _dueDate = widget.initialDate;
  }

  @override
  void dispose() {
    _titleCtrl.dispose();
    _titleFocus.dispose();
    _amountCtrl.dispose();
    super.dispose();
  }

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _dueDate,
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
    );
    if (picked != null) setState(() => _dueDate = picked);
  }

  Future<void> _save() async {
    final messenger = ScaffoldMessenger.of(context);
    final title = _titleCtrl.text.trim();
    if (title.isEmpty) {
      messenger.showSnackBar(const SnackBar(content: Tr('Enter a title')));
      return;
    }

    Money? amount;
    final amtText = _amountCtrl.text.trim();
    if (amtText.isNotEmpty) {
      amount = Money.tryParse(amtText);
      if (amount == null || !amount.isPositive) {
        messenger.showSnackBar(
          const SnackBar(content: Tr('Enter a valid amount')),
        );
        return;
      }
    }

    final navigator = Navigator.of(context);
    try {
      await ref
          .read(dbProvider)
          .addReminder(
            title: title,
            amount: amount,
            direction: _direction,
            dueDate: _dueDate,
            notifyDaysBefore: _notifyDays.round(),
          );
    } catch (_) {
      messenger.showSnackBar(
        const SnackBar(content: Tr('Could not save reminder')),
      );
      return;
    }
    navigator.pop();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;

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
          Tr(
            'New reminder',
            style: theme.textTheme.titleLarge?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 20),
          TextField(
            controller: _titleCtrl,
            focusNode: _titleFocus,
            autofocus: true,
            textCapitalization: TextCapitalization.sentences,
            decoration: InputDecoration(
              labelText: tr('Title'),
              hintText: tr('e.g. Electricity bill'),
            ),
          ),
          const SizedBox(height: 16),
          AmountKeypadField(
            controller: _amountCtrl,
            label: tr('Amount (optional)'),
            yieldTo: [_titleFocus],
          ),
          const SizedBox(height: 20),
          SegmentedButton<ReminderDirection>(
            segments: const [
              ButtonSegment(
                value: ReminderDirection.pay,
                label: Tr('Pay'),
                icon: AppIcon(Icons.arrow_upward_rounded),
              ),
              ButtonSegment(
                value: ReminderDirection.receive,
                label: Tr('Receive'),
                icon: AppIcon(Icons.arrow_downward_rounded),
              ),
            ],
            selected: {_direction},
            onSelectionChanged: (s) => setState(() => _direction = s.first),
          ),
          const SizedBox(height: 20),
          InkWell(
            onTap: _pickDate,
            borderRadius: BorderRadius.circular(16),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 4),
              child: Row(
                children: [
                  AppIcon(Icons.event_rounded, color: cs.onSurfaceVariant),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Tr(
                          'Due date',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: cs.onSurfaceVariant,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          DateFormat('EEE, d MMM yyyy').format(_dueDate),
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
          const SizedBox(height: 16),
          Text(
            _notifyDays.round() == 0
                ? tr('Notify me on the day')
                : tr(
                    'Notify me {0} '
                    'day{1} before',
                    [_notifyDays.round(), _notifyDays.round() == 1 ? '' : 's'],
                  ),
            style: theme.textTheme.bodyMedium,
          ),
          Slider(
            value: _notifyDays,
            min: 0,
            max: 7,
            divisions: 7,
            label: '${_notifyDays.round()}',
            onChanged: (v) => setState(() => _notifyDays = v),
          ),
          const SizedBox(height: 12),
          FilledButton(
            onPressed: _save,
            child: const Padding(
              padding: EdgeInsets.symmetric(vertical: 4),
              child: Tr('Save reminder'),
            ),
          ),
        ],
      ),
    );
  }
}
