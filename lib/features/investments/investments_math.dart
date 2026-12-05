import '../../core/money.dart';
import '../../data/database.dart';

/// Quantity × unit price, rounded to paise once. Unit prices and quantities
/// are doubles on purpose (see the note above [Holdings]); totals never are.
Money moneyOf(double quantity, double unitPrice) =>
    Money((quantity * unitPrice * 100).round());

extension HoldingMath on HoldingRow {
  /// What the units held now cost, at the average price paid.
  Money get invested => moneyOf(quantity, buyPrice);

  /// What they're worth at the latest price.
  Money get value => moneyOf(quantity, currentPrice);

  /// Unrealized profit (or, negative, loss) — the floating amount.
  Money get floating => value - invested;

  /// [floating] as a percentage of [invested]; 0 when nothing's invested.
  double get floatingPct =>
      invested.isZero ? 0 : floating.paise / invested.paise * 100;
}

/// Totals over some holdings — the whole portfolio, or one group.
typedef PortfolioTotals = ({
  Money invested,
  Money value,
  Money floating,
  double floatingPct,
  Money realized,
  int count,
});

PortfolioTotals portfolioTotals(Iterable<HoldingRow> holdings) {
  var invested = const Money.zero();
  var value = const Money.zero();
  var realized = const Money.zero();
  var count = 0;
  for (final h in holdings) {
    realized += h.realizedPnl;
    if (h.isClosed) continue;
    invested += h.invested;
    value += h.value;
    count++;
  }
  final floating = value - invested;
  return (
    invested: invested,
    value: value,
    floating: floating,
    floatingPct: invested.isZero ? 0 : floating.paise / invested.paise * 100,
    realized: realized,
    count: count,
  );
}

/// One day on the portfolio chart.
typedef PortfolioPoint = ({DateTime day, Money value, Money invested});

/// The portfolio's value and what was invested, day by day, replayed from
/// every buy, sell and price update in [events], plus [now]'s figures from
/// [holdings] at the end. Only the days something happened are points; the
/// chart joins them.
List<PortfolioPoint> portfolioTimeline(
  Iterable<HoldingRow> holdings,
  Iterable<HoldingEventRow> events, {
  DateTime? now,
}) {
  final ids = {for (final h in holdings) h.id};
  final sorted =
      events.where((e) => ids.contains(e.holdingId)).toList()
        ..sort((a, b) {
          final byDate = a.date.compareTo(b.date);
          return byDate != 0 ? byDate : a.id.compareTo(b.id);
        });

  final qty = <int, double>{};
  final avg = <int, double>{};
  final price = <int, double>{};
  final byDay = <DateTime, PortfolioPoint>{};

  PortfolioPoint snapshot(DateTime day) {
    var value = 0.0;
    var invested = 0.0;
    for (final id in qty.keys) {
      final q = qty[id]!;
      value += q * (price[id] ?? 0);
      invested += q * (avg[id] ?? 0);
    }
    return (
      day: day,
      value: Money((value * 100).round()),
      invested: Money((invested * 100).round()),
    );
  }

  for (final e in sorted) {
    final id = e.holdingId;
    final q = qty[id] ?? 0;
    switch (e.kind) {
      case 'buy':
        final bought = e.quantity ?? 0;
        final total = q + bought;
        avg[id] = total <= 0
            ? e.price
            : (q * (avg[id] ?? 0) + bought * e.price) / total;
        qty[id] = total;
      case 'sell':
        qty[id] = (q - (e.quantity ?? 0)).clamp(0, double.infinity);
    }
    price[id] = e.price;
    final day = DateTime(e.date.year, e.date.month, e.date.day);
    byDay[day] = snapshot(day);
  }

  // End on today's real figures, so edits to a holding (not trades) show.
  final today = now ?? DateTime.now();
  final totals = portfolioTotals(holdings);
  final day = DateTime(today.year, today.month, today.day);
  byDay[day] = (day: day, value: totals.value, invested: totals.invested);

  return byDay.values.toList()..sort((a, b) => a.day.compareTo(b.day));
}

/// `1,234.5`, `0.0025` — a quantity or unit price without trailing zeros,
/// up to 8 decimals for crypto.
String formatUnits(double v) {
  if (v == v.roundToDouble() && v.abs() < 1e15) {
    return v.toStringAsFixed(0);
  }
  final digits = v.abs() >= 1 ? 4 : 8;
  return v
      .toStringAsFixed(digits)
      .replaceFirst(RegExp(r'0+$'), '')
      .replaceFirst(RegExp(r'\.$'), '');
}

/// `+12.4%` / `-3.1%`.
String formatPct(double pct) =>
    '${pct >= 0 ? '+' : ''}${pct.toStringAsFixed(pct.abs() >= 100 ? 0 : 1)}%';
