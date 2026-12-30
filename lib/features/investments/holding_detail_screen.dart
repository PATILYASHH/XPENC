import 'dart:math' as math;

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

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
import 'live_prices_ui.dart';

/// One holding: what it's worth against what it cost, its price over time
/// (with the average paid as a line to beat), and every buy, sell and price.
class HoldingDetailScreen extends ConsumerWidget {
  const HoldingDetailScreen({required this.holdingId, super.key});

  final int holdingId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final h = (ref.watch(holdingsProvider).valueOrNull ?? const [])
        .where((h) => h.id == holdingId)
        .firstOrNull;
    if (h == null) {
      return Scaffold(
        appBar: AppTopBar(title: const Tr('Holding')),
        body: Center(
          child: ref.watch(holdingsProvider).hasValue
              ? const Tr('This holding is gone.')
              : const CircularProgressIndicator(),
        ),
      );
    }
    final group = (ref.watch(investmentGroupsProvider).valueOrNull ?? const [])
        .where((g) => g.id == h.groupId)
        .firstOrNull;
    final events =
        (ref.watch(holdingEventsProvider).valueOrNull ?? const [])
            .where((e) => e.holdingId == h.id)
            .toList();

    return Scaffold(
      appBar: AppTopBar(
        title: Text(h.symbol == null ? h.name : '${h.name} · ${h.symbol}'),
        actions: [
          IconButton(
            tooltip: tr('Edit'),
            icon: const AppIcon(Icons.edit_outlined),
            onPressed: () => showHoldingSheet(context, existing: h),
          ),
          IconButton(
            tooltip: tr('Delete'),
            icon: const AppIcon(Icons.delete_outline_rounded),
            onPressed: () => _delete(context, ref, h),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32).plusNavBar(context),
        children: [
          AppCard(
            child: Padding(
              padding: const EdgeInsets.all(18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    group?.name ?? '',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: cs.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    h.isClosed
                        ? tr('Sold')
                        : MoneyFormat.symbol(h.value),
                    style: theme.textTheme.headlineMedium?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    h.isClosed
                        ? tr('{0} booked', [signedMoney(h.realizedPnl)])
                        : tr('{0} ({1}) floating', [
                            signedMoney(h.floating),
                            formatPct(h.floatingPct),
                          ]),
                    style: theme.textTheme.titleSmall?.copyWith(
                      color: pnlColor(
                        h.isClosed ? h.realizedPnl : h.floating,
                        cs,
                      ),
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              if (!h.isClosed) ...[
                Expanded(
                  child: FilledButton.tonalIcon(
                    key: const Key('holding-update-price'),
                    onPressed: () => showHoldingPriceSheet(context, h),
                    icon: const AppIcon(Icons.price_change_outlined),
                    label: const Tr('Price'),
                  ),
                ),
                const SizedBox(width: 8),
              ],
              Expanded(
                child: OutlinedButton.icon(
                  key: const Key('holding-buy-more'),
                  onPressed: () =>
                      showHoldingTradeSheet(context, h, sell: false),
                  icon: const AppIcon(Icons.add_rounded),
                  label: const Tr('Buy'),
                ),
              ),
              if (!h.isClosed) ...[
                const SizedBox(width: 8),
                Expanded(
                  child: OutlinedButton.icon(
                    key: const Key('holding-sell'),
                    onPressed: () =>
                        showHoldingTradeSheet(context, h, sell: true),
                    icon: const AppIcon(Icons.remove_rounded),
                    label: const Tr('Sell'),
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: 12),
          LivePriceCard(holding: h),
          AppCard(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 4),
              child: Column(
                children: [
                  if (!h.isClosed) ...[
                    _row(theme, tr('Quantity'), formatUnits(h.quantity)),
                    _row(
                      theme,
                      tr('Average price paid'),
                      formatUnits(h.buyPrice),
                    ),
                    _row(
                      theme,
                      tr('Price now'),
                      '${formatUnits(h.currentPrice)} · '
                          '${DateFormat('d MMM yyyy').format(h.priceUpdatedAt)}',
                    ),
                    _row(theme, tr('Invested'), MoneyFormat.symbol(h.invested)),
                    _row(theme, tr('Worth now'), MoneyFormat.symbol(h.value)),
                  ],
                  if (!h.realizedPnl.isZero)
                    _row(
                      theme,
                      tr('Booked by selling'),
                      signedMoney(h.realizedPnl),
                      color: pnlColor(h.realizedPnl, cs),
                    ),
                  _row(
                    theme,
                    tr('First bought'),
                    DateFormat('d MMM yyyy').format(h.boughtAt),
                  ),
                ],
              ),
            ),
          ),
          if (events.length >= 2) ...[
            const SizedBox(height: 12),
            AppCard(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Tr('Price over time', style: theme.textTheme.titleSmall),
                    const SizedBox(height: 12),
                    _PriceChart(events: events, avgPaid: h.buyPrice),
                    const SizedBox(height: 4),
                    Tr(
                      'Dashed: your average price. Above it is profit.',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: cs.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
          if (h.note != null) ...[
            const SizedBox(height: 12),
            AppCard(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Text(h.note!, style: theme.textTheme.bodyMedium),
              ),
            ),
          ],
          const SizedBox(height: 20),
          Tr(
            'History',
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 8),
          for (final e in events.reversed) _EventTile(event: e),
        ],
      ),
    );
  }

  Widget _row(ThemeData theme, String label, String value, {Color? color}) =>
      Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Row(
          children: [
            Expanded(
              child: Text(
                label,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ),
            Flexible(
              child: Text(
                value,
                textAlign: TextAlign.end,
                style: theme.textTheme.bodyLarge?.copyWith(
                  fontWeight: FontWeight.w600,
                  color: color,
                ),
              ),
            ),
          ],
        ),
      );

  Future<void> _delete(BuildContext context, WidgetRef ref, HoldingRow h) async {
    final navigator = Navigator.of(context);
    final ok = await showAppDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(tr('Delete "{0}"?', [h.name])),
        content: const Tr(
          'Its price history goes too. Sold it instead? Use Sell, so the '
          'profit or loss stays counted.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Tr('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Tr('Delete'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    await ref.read(dbProvider).deleteHolding(h.id);
    navigator.pop();
  }
}

class _EventTile extends StatelessWidget {
  const _EventTile({required this.event});

  final HoldingEventRow event;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final e = event;
    final (icon, title, color) = switch (e.kind) {
      'buy' => (
        Icons.add_circle_outline_rounded,
        tr('Bought {0} at {1}', [formatUnits(e.quantity ?? 0), formatUnits(e.price)]),
        AppColors.income,
      ),
      'sell' => (
        Icons.remove_circle_outline_rounded,
        tr('Sold {0} at {1}', [formatUnits(e.quantity ?? 0), formatUnits(e.price)]),
        AppColors.expense,
      ),
      _ => (
        Icons.price_change_outlined,
        tr('Price {0}', [formatUnits(e.price)]),
        cs.onSurfaceVariant,
      ),
    };
    final total = e.quantity == null ? null : moneyOf(e.quantity!, e.price);
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 4),
      leading: AppIcon(icon, color: color),
      title: Text(title),
      subtitle: Text(DateFormat('d MMM yyyy').format(e.date)),
      trailing: total == null
          ? null
          : Text(
              MoneyFormat.symbol(total),
              style: theme.textTheme.bodyMedium?.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
    );
  }
}

/// The holding's price at every buy, sell and update, against the average
/// price paid.
class _PriceChart extends StatelessWidget {
  const _PriceChart({required this.events, required this.avgPaid});

  final List<HoldingEventRow> events;
  final double avgPaid;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final first = events.first.date;
    double x(DateTime d) => d.difference(first).inHours / 24;
    final spots = [for (final e in events) FlSpot(x(e.date), e.price)];
    final lastX = math.max(1.0, spots.last.x);
    final ys = [...spots.map((s) => s.y), avgPaid];
    final minY = ys.reduce(math.min);
    final maxY = ys.reduce(math.max);
    final pad = (maxY - minY) * 0.12 + maxY * 0.01 + 1e-9;
    final up = events.last.price >= avgPaid;
    final line = up ? AppColors.income : AppColors.expense;

    return SizedBox(
      height: 180,
      child: LineChart(
        LineChartData(
          minX: 0,
          maxX: lastX,
          minY: math.max(0, minY - pad),
          maxY: maxY + pad,
          gridData: const FlGridData(show: false),
          borderData: FlBorderData(show: false),
          titlesData: FlTitlesData(
            leftTitles: const AxisTitles(),
            rightTitles: const AxisTitles(),
            topTitles: const AxisTitles(),
            bottomTitles: AxisTitles(
              sideTitles: SideTitles(
                showTitles: true,
                reservedSize: 22,
                interval: lastX / 3,
                getTitlesWidget: (v, meta) => SideTitleWidget(
                  meta: meta,
                  child: Text(
                    DateFormat('d MMM').format(
                      first.add(Duration(hours: (v * 24).round())),
                    ),
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: cs.onSurfaceVariant,
                      fontSize: 10,
                    ),
                  ),
                ),
              ),
            ),
          ),
          extraLinesData: ExtraLinesData(
            horizontalLines: [
              HorizontalLine(
                y: avgPaid,
                color: cs.onSurfaceVariant.withValues(alpha: 0.6),
                strokeWidth: 1.5,
                dashArray: const [6, 4],
              ),
            ],
          ),
          lineTouchData: LineTouchData(
            touchTooltipData: LineTouchTooltipData(
              getTooltipColor: (_) => cs.inverseSurface,
              getTooltipItems: (spots) => [
                for (final s in spots)
                  LineTooltipItem(
                    formatUnits(s.y),
                    theme.textTheme.labelMedium?.copyWith(
                          color: cs.onInverseSurface,
                          fontWeight: FontWeight.w600,
                        ) ??
                        const TextStyle(),
                  ),
              ],
            ),
          ),
          lineBarsData: [
            LineChartBarData(
              spots: spots,
              color: line,
              barWidth: 3,
              dotData: FlDotData(show: spots.length <= 15),
              belowBarData: BarAreaData(
                show: true,
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [line.withValues(alpha: 0.2), line.withValues(alpha: 0)],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
