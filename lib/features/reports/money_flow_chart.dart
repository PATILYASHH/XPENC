import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/budget_cycle.dart';
import '../../core/l10n/l10n.dart';
import '../../core/money.dart';
import '../../core/theme/app_colors.dart';
import '../../core/widgets/app_surfaces.dart';
import '../../data/database.dart';
import '../../data/mode_providers.dart';
import '../../data/providers.dart';
import '../../data/tables.dart';

/// One block of the money flow: where money came from, or where it went.
typedef FlowNode = ({String label, Money value, Color color});

/// The two columns of a money flow (GitHub #257): money in by source on the
/// left, money out by category on the right, each the same height — what
/// was kept shows on the right as Saved, or what came out of savings on the
/// left, so both add up to the same total.
class MoneyFlow {
  const MoneyFlow({required this.sources, required this.uses});

  final List<FlowNode> sources;
  final List<FlowNode> uses;

  Money get total =>
      sources.fold(const Money.zero(), (s, n) => s + n.value);

  bool get isEmpty => total.paise <= 0;
}

/// Builds the flow from what came in by category and went out by category.
/// The biggest [maxPerSide] blocks on a side stay apart; the rest join as
/// "Other", so a busy month stays readable.
MoneyFlow buildMoneyFlow({
  required Map<String, ({Money value, Color color})> moneyIn,
  required Map<String, ({Money value, Color color})> moneyOut,
  int maxPerSide = 6,
}) {
  List<FlowNode> side(Map<String, ({Money value, Color color})> raw) {
    final nodes = [
      for (final e in raw.entries)
        if (e.value.value.paise > 0)
          (label: e.key, value: e.value.value, color: e.value.color),
    ]..sort((a, b) => b.value.compareTo(a.value));
    if (nodes.length <= maxPerSide) return nodes;
    final rest = nodes
        .skip(maxPerSide - 1)
        .fold(const Money.zero(), (s, n) => s + n.value);
    return [
      ...nodes.take(maxPerSide - 1),
      (label: tr('Other'), value: rest, color: Colors.grey),
    ];
  }

  final sources = side(moneyIn);
  final uses = side(moneyOut);
  final inTotal = sources.fold(const Money.zero(), (s, n) => s + n.value);
  final outTotal = uses.fold(const Money.zero(), (s, n) => s + n.value);
  if (inTotal > outTotal) {
    uses.add((
      label: tr('Saved'),
      value: inTotal - outTotal,
      color: AppColors.income,
    ));
  } else if (outTotal > inTotal) {
    sources.add((
      label: tr('From savings'),
      value: outTotal - inTotal,
      color: Colors.blueGrey,
    ));
  }
  return MoneyFlow(sources: sources, uses: uses);
}

/// The money flow for the period Stats is on, under Stats' filter.
final statsMoneyFlowProvider = Provider<MoneyFlow>((ref) {
  final period = budgetPeriodFor(
    ref.watch(selectedMonthProvider),
    ref.watch(budgetStartDayProvider),
  );
  final categories = ref.watch(categoryMapProvider);
  final txs = ref.watch(statsTransactionsProvider).valueOrNull ?? const [];

  // Money in, by source. A refund isn't a source: it gave back to what it
  // refunded, which is already netted on the spending side.
  final kinds = {for (final c in categories.values) c.id: c.kind};
  final inByCategory = <int, Money>{};
  var inOther = const Money.zero();
  for (final t in txs) {
    if (t.type != TxType.income ||
        t.date.isBefore(period.start) ||
        t.date.isAfter(period.end) ||
        AppDatabase.isRefund(t, kinds)) {
      continue;
    }
    final id = t.categoryId;
    if (id == null) {
      inOther += t.amount;
    } else {
      inByCategory[id] = (inByCategory[id] ?? const Money.zero()) + t.amount;
    }
  }

  ({Money value, Color color}) node(Money v, Color c) => (value: v, color: c);
  final moneyIn = <String, ({Money value, Color color})>{};
  void addTo(
    Map<String, ({Money value, Color color})> side,
    String label,
    Money value,
    Color color,
  ) {
    final had = side[label];
    side[label] = node((had?.value ?? const Money.zero()) + value, color);
  }

  rollUpToParents(inByCategory, categories).forEach((id, v) {
    final c = categories[id];
    if (c != null) addTo(moneyIn, c.name, v, Color(c.colorValue));
  });
  if (inOther.isPositive) {
    addTo(moneyIn, tr('Uncategorised'), inOther, Colors.grey);
  }

  final moneyOut = <String, ({Money value, Color color})>{};
  final spend = ref.watch(statsSpendByCategoryProvider).valueOrNull ?? const {};
  rollUpToParents(spend, categories).forEach((id, v) {
    final c = categories[id];
    if (c != null) addTo(moneyOut, c.name, v, Color(c.colorValue));
  });
  final modes = ref.watch(modeMapProvider);
  ref.watch(statsModeSpendForPeriodProvider).forEach((id, v) {
    final m = modes[id];
    if (m != null) addTo(moneyOut, m.name, v, Colors.teal);
  });

  return buildMoneyFlow(moneyIn: moneyIn, moneyOut: moneyOut);
});

/// Draws a [MoneyFlow]: two columns of blocks joined by bands, each source
/// feeding every use in proportion.
class MoneyFlowChart extends StatelessWidget {
  const MoneyFlowChart({required this.flow, this.height = 280, super.key});

  final MoneyFlow flow;
  final double height;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    if (flow.isEmpty) {
      return SizedBox(
        height: 80,
        child: Center(
          child: Tr(
            'Nothing came in or went out in this period.',
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ),
      );
    }
    return Semantics(
      label: [
        tr('Money flow'),
        for (final n in flow.sources)
          '${n.label} ${MoneyFormat.compact(n.value)}',
        for (final n in flow.uses)
          '${n.label} ${MoneyFormat.compact(n.value)}',
      ].join(', '),
      child: ExcludeSemantics(
        child: SizedBox(
          height: height,
          width: double.infinity,
          child: CustomPaint(
            painter: _FlowPainter(
              flow: flow,
              labelStyle: theme.textTheme.labelSmall!.copyWith(
                color: theme.colorScheme.onSurface,
                fontWeight: FontWeight.w600,
              ),
              valueStyle: theme.textTheme.labelSmall!.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _FlowPainter extends CustomPainter {
  _FlowPainter({
    required this.flow,
    required this.labelStyle,
    required this.valueStyle,
  });

  final MoneyFlow flow;
  final TextStyle labelStyle;
  final TextStyle valueStyle;

  static const _bar = 10.0;
  static const _gap = 6.0;

  /// Each node's top and height, stacked with [_gap] between them.
  List<(double, double)> _stack(List<FlowNode> nodes, double h, double scale) {
    var y = 0.0;
    return [
      for (final n in nodes)
        () {
          final top = y;
          final height = n.value.paise * scale;
          y += height + _gap;
          return (top, height);
        }(),
    ];
  }

  @override
  void paint(Canvas canvas, Size size) {
    final total = flow.total.paise.toDouble();
    final maxNodes = flow.sources.length > flow.uses.length
        ? flow.sources.length
        : flow.uses.length;
    final scale = (size.height - _gap * (maxNodes - 1)) / total;
    final left = _stack(flow.sources, size.height, scale);
    final right = _stack(flow.uses, size.height, scale);
    final x0 = 0.0;
    final x1 = size.width - _bar;

    // Bands: source i sends to use j its share of j — drawn first, under
    // the bars and labels.
    final outFill = List<double>.filled(flow.sources.length, 0);
    final inFill = List<double>.filled(flow.uses.length, 0);
    for (var i = 0; i < flow.sources.length; i++) {
      for (var j = 0; j < flow.uses.length; j++) {
        final share =
            flow.sources[i].value.paise * flow.uses[j].value.paise / total;
        final h = share * scale;
        if (h <= 0) continue;
        final ya = left[i].$1 + outFill[i];
        final yb = right[j].$1 + inFill[j];
        outFill[i] += h;
        inFill[j] += h;
        final a = x0 + _bar;
        final b = x1;
        final mid = (a + b) / 2;
        final path = Path()
          ..moveTo(a, ya)
          ..cubicTo(mid, ya, mid, yb, b, yb)
          ..lineTo(b, yb + h)
          ..cubicTo(mid, yb + h, mid, ya + h, a, ya + h)
          ..close();
        canvas.drawPath(
          path,
          Paint()..color = flow.sources[i].color.withValues(alpha: 0.28),
        );
      }
    }

    void bar(double x, (double, double) at, Color color) => canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(x, at.$1, _bar, at.$2 < 2 ? 2 : at.$2),
        const Radius.circular(3),
      ),
      Paint()..color = color,
    );

    void label(FlowNode n, (double, double) at, {required bool onLeft}) {
      // Too thin a block to label legibly: the bar and band still show.
      if (at.$2 < 12) return;
      final painter = TextPainter(
        text: TextSpan(
          children: [
            TextSpan(text: '${n.label}\n', style: labelStyle),
            if (at.$2 >= 26)
              TextSpan(
                text: MoneyFormat.compact(n.value),
                style: valueStyle,
              ),
          ],
        ),
        textAlign: onLeft ? TextAlign.left : TextAlign.right,
        textDirection: TextDirection.ltr,
        maxLines: 2,
        ellipsis: '…',
      )..layout(maxWidth: size.width * 0.4);
      final dx = onLeft ? x0 + _bar + 6 : x1 - 6 - painter.width;
      final dy = at.$1 + (at.$2 - painter.height) / 2;
      painter.paint(canvas, Offset(dx, dy < at.$1 ? at.$1 : dy));
    }

    for (var i = 0; i < flow.sources.length; i++) {
      bar(x0, left[i], flow.sources[i].color);
      label(flow.sources[i], left[i], onLeft: true);
    }
    for (var j = 0; j < flow.uses.length; j++) {
      bar(x1, right[j], flow.uses[j].color);
      label(flow.uses[j], right[j], onLeft: false);
    }
  }

  @override
  bool shouldRepaint(_FlowPainter old) =>
      old.flow != flow || old.labelStyle != labelStyle;
}

/// Stats → Cash flow's "Where it went": the flow for the period on show.
class MoneyFlowSection extends ConsumerWidget {
  const MoneyFlowSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return AppCard(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 16, 12, 16),
        child: MoneyFlowChart(flow: ref.watch(statsMoneyFlowProvider)),
      ),
    );
  }
}
