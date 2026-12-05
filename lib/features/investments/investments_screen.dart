import 'dart:math' as math;

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../core/app_icons.dart';
import '../../core/money.dart';
import '../../core/theme/app_colors.dart';
import '../../core/widgets/app_surfaces.dart';
import '../../core/widgets/nav_bar_inset.dart';
import '../../core/l10n/l10n.dart';
import '../../data/database.dart';
import '../../data/investments_db.dart';
import '../../data/providers.dart';
import 'investment_sheets.dart';
import 'investments_math.dart';

enum _Sort { value, pnl, pnlPct, name }

enum _ChartView { value, pnl }

enum _Range { month, sixMonths, year, all }

/// Investments: everything the person holds — shares, crypto, funds, gold —
/// in groups they make, at the prices they enter. Shows what it's worth now
/// against what it cost (the floating profit or loss), how that moved, and
/// where the money sits. Kept apart from accounts and net worth: a holding's
/// value floats, and nothing here moves money.
class InvestmentsScreen extends ConsumerStatefulWidget {
  const InvestmentsScreen({super.key});

  @override
  ConsumerState<InvestmentsScreen> createState() => _InvestmentsScreenState();
}

class _InvestmentsScreenState extends ConsumerState<InvestmentsScreen> {
  _Sort _sort = _Sort.value;
  _ChartView _chart = _ChartView.value;
  _Range _range = _Range.all;
  bool _grouped = true;
  final _collapsed = <int>{};
  bool _showSold = false;

  Future<void> _add(List<InvestmentGroupRow> groups) async {
    if (groups.isEmpty) {
      final id = await showInvestmentGroupSheet(context);
      if (id == null || !mounted) return;
      await showHoldingSheet(context, groupId: id);
      return;
    }
    await showHoldingSheet(context, groupId: groups.first.id);
  }

  List<HoldingRow> _sorted(Iterable<HoldingRow> list) {
    final out = list.toList();
    switch (_sort) {
      case _Sort.value:
        out.sort((a, b) => b.value.compareTo(a.value));
      case _Sort.pnl:
        out.sort((a, b) => b.floating.compareTo(a.floating));
      case _Sort.pnlPct:
        out.sort((a, b) => b.floatingPct.compareTo(a.floatingPct));
      case _Sort.name:
        out.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    }
    return out;
  }

  @override
  Widget build(BuildContext context) {
    final groups = ref.watch(investmentGroupsProvider).valueOrNull ?? const [];
    final all = ref.watch(holdingsProvider).valueOrNull ?? const [];
    final events = ref.watch(holdingEventsProvider).valueOrNull ?? const [];
    final open = all.where((h) => !h.isClosed).toList();
    final sold = all.where((h) => h.isClosed).toList();
    final totals = portfolioTotals(all);
    final loading = !ref.watch(holdingsProvider).hasValue;

    return Scaffold(
      appBar: AppTopBar(
        title: const Tr('Investments'),
        actions: [
          if (all.isNotEmpty)
            PopupMenuButton<Object>(
              key: const Key('investments-menu'),
              icon: const AppIcon(Icons.tune_rounded),
              tooltip: tr('Sort and view'),
              onSelected: (v) => setState(() {
                if (v is _Sort) _sort = v;
                if (v == 'grouped') _grouped = !_grouped;
              }),
              itemBuilder: (_) => [
                PopupMenuItem(
                  enabled: false,
                  child: Tr('Sort by', style: Theme.of(context).textTheme.labelSmall),
                ),
                for (final (s, label) in [
                  (_Sort.value, tr('Value')),
                  (_Sort.pnl, tr('Profit / loss')),
                  (_Sort.pnlPct, tr('Profit / loss %')),
                  (_Sort.name, tr('Name')),
                ])
                  CheckedPopupMenuItem(
                    value: s,
                    checked: _sort == s,
                    child: Text(label),
                  ),
                const PopupMenuDivider(),
                CheckedPopupMenuItem(
                  value: 'grouped',
                  checked: _grouped,
                  child: const Tr('Group by group'),
                ),
              ],
            ),
          IconButton(
            tooltip: tr('Groups'),
            icon: const AppIcon(Icons.folder_outlined),
            onPressed: () => _showGroupsManager(context, groups),
          ),
          IconButton(
            key: const Key('investments-add'),
            tooltip: tr('Add a holding'),
            icon: const AppIcon(Icons.add_rounded),
            onPressed: () => _add(groups),
          ),
        ],
      ),
      body: loading
          ? const Center(child: CircularProgressIndicator())
          : all.isEmpty
          ? _EmptyState(groups: groups, onAdd: () => _add(groups))
          : ListView(
              padding: const EdgeInsets.fromLTRB(
                16,
                8,
                16,
                32,
              ).plusNavBar(context),
              children: [
                _SummaryCard(totals: totals),
                const SizedBox(height: 12),
                _chartCard(context, all, events),
                if (groups.length > 1 && open.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  _AllocationCard(groups: groups, holdings: open),
                ],
                const SizedBox(height: 20),
                if (_grouped)
                  for (final g in groups)
                    if (open.any((h) => h.groupId == g.id) ||
                        !all.any((h) => h.groupId == g.id))
                      _groupSection(
                        context,
                        g,
                        _sorted(open.where((h) => h.groupId == g.id)),
                      ),
                if (!_grouped)
                  for (final h in _sorted(open))
                    _HoldingTile(
                      holding: h,
                      group: groups.where((g) => g.id == h.groupId).firstOrNull,
                      showGroup: true,
                    ),
                if (sold.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  ListTile(
                    contentPadding: const EdgeInsets.symmetric(horizontal: 4),
                    title: Text(
                      tr('Sold ({0})', [sold.length]),
                      style: Theme.of(context).textTheme.titleSmall,
                    ),
                    trailing: AppIcon(
                      _showSold
                          ? Icons.expand_less_rounded
                          : Icons.expand_more_rounded,
                    ),
                    onTap: () => setState(() => _showSold = !_showSold),
                  ),
                  if (_showSold)
                    for (final h in sold)
                      _HoldingTile(
                        holding: h,
                        group: groups
                            .where((g) => g.id == h.groupId)
                            .firstOrNull,
                        showGroup: true,
                      ),
                ],
                const SizedBox(height: 16),
                Tr(
                  'Prices are the ones you enter. Investments are tracked here '
                  'only — they aren\'t counted in your accounts, net worth or '
                  'income.',
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
    );
  }

  Widget _groupSection(
    BuildContext context,
    InvestmentGroupRow g,
    List<HoldingRow> holdings,
  ) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final t = portfolioTotals(holdings);
    final collapsed = _collapsed.contains(g.id);
    final color = Color(g.colorValue);
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: AppCard(
        key: Key('investment-group-${g.id}'),
        clipBehavior: Clip.antiAlias,
        child: Column(
          children: [
            InkWell(
              onTap: () => setState(
                () => collapsed ? _collapsed.remove(g.id) : _collapsed.add(g.id),
              ),
              onLongPress: () => showInvestmentGroupSheet(context, existing: g),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(14, 12, 8, 12),
                child: Row(
                  children: [
                    CircleAvatar(
                      radius: 18,
                      backgroundColor: color.withValues(alpha: 0.15),
                      child: AppIcon(
                        AppIcons.resolve(g.iconKey),
                        color: color,
                        size: 20,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            g.name,
                            style: theme.textTheme.titleSmall?.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          Text(
                            holdings.isEmpty
                                ? tr('Nothing here yet')
                                : plural(
                                    holdings.length,
                                    '1 holding',
                                    '{0} holdings',
                                  ),
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: cs.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (holdings.isNotEmpty)
                      _figures(
                        children: [
                          Text(
                            MoneyFormat.symbol(t.value),
                            style: theme.textTheme.titleSmall?.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          Text(
                            '${signedMoney(t.floating)} · '
                            '${formatPct(t.floatingPct)}',
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: pnlColor(t.floating, cs),
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                    AppIcon(
                      collapsed
                          ? Icons.expand_more_rounded
                          : Icons.expand_less_rounded,
                      color: cs.onSurfaceVariant,
                    ),
                  ],
                ),
              ),
            ),
            if (!collapsed) ...[
              for (final h in holdings) ...[
                const Divider(height: 1),
                _HoldingTile(holding: h, group: g, inCard: true),
              ],
              const Divider(height: 1),
              TextButton.icon(
                onPressed: () => showHoldingSheet(context, groupId: g.id),
                icon: const AppIcon(Icons.add_rounded, size: 18),
                label: Text(tr('Add to {0}', [g.name])),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _chartCard(
    BuildContext context,
    List<HoldingRow> all,
    List<HoldingEventRow> events,
  ) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final now = DateTime.now();
    final points = portfolioTimeline(all, events, now: now);
    final from = switch (_range) {
      _Range.month => DateTime(now.year, now.month - 1, now.day),
      _Range.sixMonths => DateTime(now.year, now.month - 6, now.day),
      _Range.year => DateTime(now.year - 1, now.month, now.day),
      _Range.all => null,
    };
    var shown = from == null
        ? points
        : points.where((p) => !p.day.isBefore(from)).toList();
    // Start the window on the value it had going in, not empty.
    if (from != null) {
      final before = points.where((p) => p.day.isBefore(from)).toList();
      if (before.isNotEmpty) {
        shown = [(day: from, value: before.last.value, invested: before.last.invested), ...shown];
      }
    }

    return AppCard(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: SegmentedButton<_ChartView>(
                    segments: [
                      ButtonSegment(
                        value: _ChartView.value,
                        label: Text(tr('Value')),
                      ),
                      ButtonSegment(
                        value: _ChartView.pnl,
                        label: Text(tr('Profit / loss')),
                      ),
                    ],
                    selected: {_chart},
                    showSelectedIcon: false,
                    onSelectionChanged: (s) => setState(() => _chart = s.first),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            if (shown.length < 2)
              SizedBox(
                height: 160,
                child: Center(
                  child: Tr(
                    'Update prices over time and the chart fills in.',
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: cs.onSurfaceVariant,
                    ),
                  ),
                ),
              )
            else
              _PortfolioChart(points: shown, view: _chart),
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              alignment: WrapAlignment.center,
              children: [
                for (final (r, label) in [
                  (_Range.month, tr('1M')),
                  (_Range.sixMonths, tr('6M')),
                  (_Range.year, tr('1Y')),
                  (_Range.all, tr('All')),
                ])
                  ChoiceChip(
                    label: Text(label),
                    selected: _range == r,
                    onSelected: (_) => setState(() => _range = r),
                  ),
              ],
            ),
            if (_chart == _ChartView.value) ...[
              const SizedBox(height: 6),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  _legend(theme, cs.primary, tr('Worth'), dashed: false),
                  const SizedBox(width: 16),
                  _legend(theme, cs.onSurfaceVariant, tr('Invested'), dashed: true),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _legend(ThemeData theme, Color c, String text, {required bool dashed}) =>
      Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 14,
            height: 3,
            color: dashed ? c.withValues(alpha: 0.6) : c,
          ),
          const SizedBox(width: 6),
          Text(text, style: theme.textTheme.bodySmall),
        ],
      );

  Future<void> _showGroupsManager(
    BuildContext context,
    List<InvestmentGroupRow> groups,
  ) => showAppSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (_) => const _GroupsManager(),
  );
}

// ── Summary ─────────────────────────────────────────────────────────────────

class _SummaryCard extends StatelessWidget {
  const _SummaryCard({required this.totals});

  final PortfolioTotals totals;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final up = !totals.floating.isNegative;
    return AppCard(
      key: const Key('investments-summary'),
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Tr(
              'Current value',
              style: theme.textTheme.bodySmall?.copyWith(
                color: cs.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 2),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(
                MoneyFormat.symbol(totals.value),
                style: theme.textTheme.headlineMedium?.copyWith(
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
            const SizedBox(height: 6),
            Row(
              children: [
                AppIcon(
                  up ? Icons.trending_up_rounded : Icons.trending_down_rounded,
                  size: 18,
                  color: pnlColor(totals.floating, cs),
                ),
                const SizedBox(width: 6),
                Flexible(
                  child: Text(
                    tr('{0} ({1}) floating', [
                      signedMoney(totals.floating),
                      formatPct(totals.floatingPct),
                    ]),
                    style: theme.textTheme.titleSmall?.copyWith(
                      color: pnlColor(totals.floating, cs),
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
            const Divider(height: 24),
            Row(
              children: [
                _stat(theme, tr('Invested'), MoneyFormat.symbol(totals.invested)),
                _stat(
                  theme,
                  tr('Booked'),
                  signedMoney(totals.realized),
                  color: totals.realized.isZero
                      ? null
                      : pnlColor(totals.realized, cs),
                ),
                _stat(
                  theme,
                  tr('Overall'),
                  signedMoney(totals.floating + totals.realized),
                  color: pnlColor(totals.floating + totals.realized, cs),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _stat(ThemeData theme, String label, String value, {Color? color}) =>
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              label,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 2),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(
                value,
                style: theme.textTheme.bodyLarge?.copyWith(
                  fontWeight: FontWeight.w700,
                  color: color,
                ),
              ),
            ),
          ],
        ),
      );
}

// ── Chart ───────────────────────────────────────────────────────────────────

/// The portfolio over time: worth (solid) against invested (dashed), or the
/// floating profit/loss between them, green above zero and red below.
class _PortfolioChart extends StatelessWidget {
  const _PortfolioChart({required this.points, required this.view});

  final List<PortfolioPoint> points;
  final _ChartView view;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final first = points.first.day;
    double x(DateTime d) => d.difference(first).inHours / 24;
    final lastX = math.max(1.0, x(points.last.day));

    final worth = [
      for (final p in points) FlSpot(x(p.day), p.value.paise / 100),
    ];
    final invested = [
      for (final p in points) FlSpot(x(p.day), p.invested.paise / 100),
    ];
    final pnl = [
      for (final p in points)
        FlSpot(x(p.day), (p.value - p.invested).paise / 100),
    ];

    final ys = view == _ChartView.value
        ? [...worth, ...invested].map((s) => s.y)
        : pnl.map((s) => s.y);
    var minY = ys.reduce(math.min);
    var maxY = ys.reduce(math.max);
    if (view == _ChartView.pnl) {
      minY = math.min(minY, 0);
      maxY = math.max(maxY, 0);
    }
    final pad = (maxY - minY).abs() * 0.1 + 1;
    final lastPnl = pnl.last.y;
    final pnlLine = lastPnl >= 0 ? AppColors.income : AppColors.expense;

    String dayLabel(double v) =>
        DateFormat('d MMM').format(first.add(Duration(hours: (v * 24).round())));

    return SizedBox(
      height: 200,
      child: LineChart(
        LineChartData(
          minX: 0,
          maxX: lastX,
          minY: view == _ChartView.value ? math.max(0, minY - pad) : minY - pad,
          maxY: maxY + pad,
          gridData: const FlGridData(show: false),
          borderData: FlBorderData(show: false),
          extraLinesData: view == _ChartView.pnl
              ? ExtraLinesData(
                  horizontalLines: [
                    HorizontalLine(
                      y: 0,
                      color: cs.outlineVariant,
                      strokeWidth: 1,
                      dashArray: const [4, 4],
                    ),
                  ],
                )
              : null,
          titlesData: FlTitlesData(
            leftTitles: const AxisTitles(),
            rightTitles: const AxisTitles(),
            topTitles: const AxisTitles(),
            bottomTitles: AxisTitles(
              sideTitles: SideTitles(
                showTitles: true,
                reservedSize: 24,
                interval: lastX / 3,
                getTitlesWidget: (value, meta) => SideTitleWidget(
                  meta: meta,
                  child: Text(
                    dayLabel(value),
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: cs.onSurfaceVariant,
                      fontSize: 10,
                    ),
                  ),
                ),
              ),
            ),
          ),
          lineTouchData: LineTouchData(
            touchTooltipData: LineTouchTooltipData(
              getTooltipColor: (_) => cs.inverseSurface,
              getTooltipItems: (spots) => [
                for (final s in spots)
                  LineTooltipItem(
                    '${s.barIndex == 0 ? dayLabel(s.x) : ''}'
                    '${s.barIndex == 0 ? '\n' : ''}'
                    '${view == _ChartView.pnl ? signedMoney(Money.fromRupees(s.y)) : (s.barIndex == 0 ? tr('Worth {0}', [MoneyFormat.compact(Money.fromRupees(s.y))]) : tr('Invested {0}', [MoneyFormat.compact(Money.fromRupees(s.y))]))}',
                    theme.textTheme.labelMedium?.copyWith(
                          color: cs.onInverseSurface,
                          fontWeight: FontWeight.w600,
                        ) ??
                        const TextStyle(),
                  ),
              ],
            ),
          ),
          lineBarsData: view == _ChartView.value
              ? [
                  LineChartBarData(
                    spots: worth,
                    color: cs.primary,
                    barWidth: 3,
                    dotData: FlDotData(show: worth.length <= 12),
                    belowBarData: BarAreaData(
                      show: true,
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [
                          cs.primary.withValues(alpha: 0.22),
                          cs.primary.withValues(alpha: 0),
                        ],
                      ),
                    ),
                  ),
                  LineChartBarData(
                    spots: invested,
                    isStepLineChart: true,
                    color: cs.onSurfaceVariant.withValues(alpha: 0.6),
                    barWidth: 2,
                    dashArray: const [6, 4],
                    dotData: const FlDotData(show: false),
                  ),
                ]
              : [
                  LineChartBarData(
                    spots: pnl,
                    color: pnlLine,
                    barWidth: 3,
                    dotData: FlDotData(show: pnl.length <= 12),
                    belowBarData: BarAreaData(
                      show: true,
                      applyCutOffY: true,
                      cutOffY: 0,
                      color: AppColors.income.withValues(alpha: 0.18),
                    ),
                    aboveBarData: BarAreaData(
                      show: true,
                      applyCutOffY: true,
                      cutOffY: 0,
                      color: AppColors.expense.withValues(alpha: 0.18),
                    ),
                  ),
                ],
        ),
      ),
    );
  }
}

// ── Allocation ──────────────────────────────────────────────────────────────

/// Where the money sits, by group: a donut and a line per group with its
/// share, value and profit/loss.
class _AllocationCard extends StatelessWidget {
  const _AllocationCard({required this.groups, required this.holdings});

  final List<InvestmentGroupRow> groups;
  final List<HoldingRow> holdings;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final rows = [
      for (final g in groups)
        (group: g, totals: portfolioTotals(holdings.where((h) => h.groupId == g.id))),
    ].where((r) => r.totals.value.isPositive).toList()
      ..sort((a, b) => b.totals.value.compareTo(a.totals.value));
    final total = rows.fold(const Money.zero(), (s, r) => s + r.totals.value);
    if (total.isZero) return const SizedBox.shrink();

    return AppCard(
      key: const Key('investments-allocation'),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Tr('Where it\'s invested', style: theme.textTheme.titleSmall),
            const SizedBox(height: 12),
            Row(
              children: [
                SizedBox(
                  width: 110,
                  height: 110,
                  child: PieChart(
                    PieChartData(
                      sectionsSpace: 2,
                      centerSpaceRadius: 30,
                      sections: [
                        for (final r in rows)
                          PieChartSectionData(
                            value: r.totals.value.paise.toDouble(),
                            color: Color(r.group.colorValue),
                            radius: 22,
                            showTitle: false,
                          ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    children: [
                      for (final r in rows)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 4),
                          child: Row(
                            children: [
                              Container(
                                width: 10,
                                height: 10,
                                decoration: BoxDecoration(
                                  color: Color(r.group.colorValue),
                                  shape: BoxShape.circle,
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  r.group.name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: theme.textTheme.bodyMedium,
                                ),
                              ),
                              Text(
                                '${(r.totals.value.paise / total.paise * 100).round()}%',
                                style: theme.textTheme.bodyMedium?.copyWith(
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              const SizedBox(width: 8),
                              SizedBox(
                                width: 52,
                                child: Text(
                                  formatPct(r.totals.floatingPct),
                                  textAlign: TextAlign.end,
                                  style: theme.textTheme.bodySmall?.copyWith(
                                    color: pnlColor(r.totals.floating, cs),
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                    ],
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

// ── Holding tile ────────────────────────────────────────────────────────────

class _HoldingTile extends StatelessWidget {
  const _HoldingTile({
    required this.holding,
    required this.group,
    this.inCard = false,
    this.showGroup = false,
  });

  final HoldingRow holding;
  final InvestmentGroupRow? group;
  final bool inCard;
  final bool showGroup;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final h = holding;
    final subtitle = h.isClosed
        ? tr('Sold · {0} booked', [signedMoney(h.realizedPnl)])
        : '${formatUnits(h.quantity)} × ${formatUnits(h.currentPrice)}'
              '${showGroup && group != null ? ' · ${group!.name}' : ''}';
    final tile = InkWell(
      key: Key('holding-${h.id}'),
      onTap: () => context.push('/more/investments/holding/${h.id}'),
      onLongPress: h.isClosed ? null : () => showHoldingPriceSheet(context, h),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    h.symbol == null ? h.name : '${h.name} · ${h.symbol}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodyLarge?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: cs.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
            if (!h.isClosed)
              _figures(
                children: [
                  Text(
                    MoneyFormat.symbol(h.value),
                    style: theme.textTheme.bodyLarge?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  Text(
                    '${signedMoney(h.floating)} · ${formatPct(h.floatingPct)}',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: pnlColor(h.floating, cs),
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
          ],
        ),
      ),
    );
    if (inCard) return tile;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: AppCard(clipBehavior: Clip.antiAlias, child: tile),
    );
  }
}

// ── Empty state ─────────────────────────────────────────────────────────────

class _EmptyState extends ConsumerWidget {
  const _EmptyState({required this.groups, required this.onAdd});

  final List<InvestmentGroupRow> groups;
  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final names = {for (final g in groups) g.name.toLowerCase()};
    return ListView(
      padding: const EdgeInsets.fromLTRB(24, 40, 24, 32).plusNavBar(context),
      children: [
        AppIcon(Icons.show_chart_rounded, size: 56, color: cs.primary),
        const SizedBox(height: 16),
        Tr(
          'Track your investments',
          textAlign: TextAlign.center,
          style: theme.textTheme.titleLarge?.copyWith(
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 8),
        Tr(
          'Shares, crypto, mutual funds, gold — add what you hold and what you '
          'paid, update the price now and then, and see your profit or loss.',
          textAlign: TextAlign.center,
          style: theme.textTheme.bodyMedium?.copyWith(
            color: cs.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 24),
        Tr(
          'Start with a group',
          textAlign: TextAlign.center,
          style: theme.textTheme.labelLarge,
        ),
        const SizedBox(height: 8),
        Wrap(
          alignment: WrapAlignment.center,
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final (name, icon, color) in investmentGroupPresets)
              if (!names.contains(tr(name).toLowerCase()))
                ActionChip(
                  key: Key('investment-preset-$name'),
                  avatar: AppIcon(AppIcons.resolve(icon), size: 16),
                  label: Text(tr(name)),
                  onPressed: () => ref
                      .read(dbProvider)
                      .addInvestmentGroup(
                        name: tr(name),
                        colorValue: color,
                        iconKey: icon,
                      ),
                ),
          ],
        ),
        if (groups.isNotEmpty) ...[
          const SizedBox(height: 16),
          Text(
            tr('Your groups: {0}', [groups.map((g) => g.name).join(', ')]),
            textAlign: TextAlign.center,
            style: theme.textTheme.bodySmall,
          ),
        ],
        const SizedBox(height: 24),
        FilledButton.icon(
          key: const Key('investments-empty-add'),
          onPressed: onAdd,
          icon: const AppIcon(Icons.add_rounded),
          label: const Tr('Add a holding'),
        ),
      ],
    );
  }
}

// ── Groups manager ──────────────────────────────────────────────────────────

/// Rename, recolour, reorder (drag) and delete groups.
class _GroupsManager extends ConsumerWidget {
  const _GroupsManager();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final groups = ref.watch(investmentGroupsProvider).valueOrNull ?? const [];
    final holdings = ref.watch(holdingsProvider).valueOrNull ?? const [];
    return ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.of(context).size.height * 0.75,
      ),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 4),
              child: Tr('Groups', style: theme.textTheme.titleLarge),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
              child: Tr(
                'Drag to reorder. Tap one to rename or delete it.',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ),
            Flexible(
              child: ReorderableListView(
                shrinkWrap: true,
                onReorder: (from, to) {
                  final ids = groups.map((g) => g.id).toList();
                  if (to > from) to--;
                  ids.insert(to, ids.removeAt(from));
                  ref.read(dbProvider).reorderInvestmentGroups(ids);
                },
                children: [
                  for (final g in groups)
                    ListTile(
                      key: ValueKey(g.id),
                      leading: CircleAvatar(
                        radius: 16,
                        backgroundColor: Color(g.colorValue).withValues(alpha: 0.15),
                        child: AppIcon(
                          AppIcons.resolve(g.iconKey),
                          color: Color(g.colorValue),
                          size: 18,
                        ),
                      ),
                      title: Text(g.name),
                      subtitle: Text(
                        plural(
                          holdings.where((h) => h.groupId == g.id && !h.isClosed).length,
                          '1 holding',
                          '{0} holdings',
                        ),
                      ),
                      trailing: const AppIcon(Icons.drag_handle_rounded),
                      onTap: () => showInvestmentGroupSheet(context, existing: g),
                    ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
              child: OutlinedButton.icon(
                onPressed: () => showInvestmentGroupSheet(context),
                icon: const AppIcon(Icons.add_rounded),
                label: const Tr('New group'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// A value over its profit/loss, right-aligned beside a name: never wider
/// than a third of a phone, shrinking to fit rather than squeezing the name.
Widget _figures({required List<Widget> children}) => ConstrainedBox(
  constraints: const BoxConstraints(maxWidth: 150),
  child: FittedBox(
    fit: BoxFit.scaleDown,
    alignment: Alignment.centerRight,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: children,
    ),
  ),
);
