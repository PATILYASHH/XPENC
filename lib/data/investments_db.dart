import 'package:drift/drift.dart';

import '../core/money.dart';
import 'database.dart';
import 'tables.dart';
import '../core/l10n/l10n.dart';

/// Investments — groups of holdings with their prices, buys and sells. See
/// [Holdings]. None of it touches an account, a transaction or a balance:
/// a holding's value floats, so it's tracked here and nowhere else.
extension InvestmentsDb on AppDatabase {
  // ── Reads ─────────────────────────────────────────────────────────────────

  Stream<List<InvestmentGroupRow>> watchInvestmentGroups() =>
      (select(investmentGroups)..orderBy([
            (g) => OrderingTerm(expression: g.sortOrder),
            (g) => OrderingTerm(expression: g.id),
          ]))
          .watch();

  Stream<List<HoldingRow>> watchHoldings() =>
      (select(holdings)..orderBy([(h) => OrderingTerm(expression: h.name)]))
          .watch();

  Stream<List<HoldingEventRow>> watchHoldingEvents() =>
      (select(holdingEvents)..orderBy([
            (e) => OrderingTerm(expression: e.date),
            (e) => OrderingTerm(expression: e.id),
          ]))
          .watch();

  // ── Groups ────────────────────────────────────────────────────────────────

  Future<int> addInvestmentGroup({
    required String name,
    required int colorValue,
    String iconKey = 'stocks',
  }) async {
    final trimmed = _groupName(name);
    final last = await (select(investmentGroups)
          ..orderBy([
            (g) => OrderingTerm(expression: g.sortOrder, mode: OrderingMode.desc),
          ])
          ..limit(1))
        .getSingleOrNull();
    return into(investmentGroups).insert(
      InvestmentGroupsCompanion.insert(
        name: trimmed,
        colorValue: colorValue,
        iconKey: Value(iconKey),
        sortOrder: Value((last?.sortOrder ?? -1) + 1),
      ),
    );
  }

  Future<void> updateInvestmentGroup({
    required int id,
    required String name,
    required int colorValue,
    required String iconKey,
  }) =>
      (update(investmentGroups)..where((g) => g.id.equals(id))).write(
        InvestmentGroupsCompanion(
          name: Value(_groupName(name)),
          colorValue: Value(colorValue),
          iconKey: Value(iconKey),
        ),
      );

  /// The groups in this order, top to bottom.
  Future<void> reorderInvestmentGroups(List<int> ids) => transaction(() async {
    for (var i = 0; i < ids.length; i++) {
      await (update(investmentGroups)..where((g) => g.id.equals(ids[i])))
          .write(InvestmentGroupsCompanion(sortOrder: Value(i)));
    }
  });

  /// Deletes the group and everything in it.
  Future<void> deleteInvestmentGroup(int id) => transaction(() async {
    final ids = (await (select(
      holdings,
    )..where((h) => h.groupId.equals(id))).get()).map((h) => h.id).toList();
    await (delete(holdingEvents)..where((e) => e.holdingId.isIn(ids))).go();
    await (delete(holdings)..where((h) => h.groupId.equals(id))).go();
    await (delete(investmentGroups)..where((g) => g.id.equals(id))).go();
  });

  String _groupName(String name) {
    final trimmed = name.trim();
    if (trimmed.isEmpty) throw ArgumentError(tr('Give the group a name.'));
    return trimmed;
  }

  // ── Holdings ──────────────────────────────────────────────────────────────

  Future<int> addHolding({
    required int groupId,
    required String name,
    String? symbol,
    required double quantity,
    required double buyPrice,
    double? currentPrice,
    required DateTime boughtAt,
    String? note,
  }) {
    _checkHolding(name, quantity, buyPrice, currentPrice);
    final now = DateTime.now();
    final price = currentPrice ?? buyPrice;
    return transaction(() async {
      final id = await into(holdings).insert(
        HoldingsCompanion.insert(
          groupId: groupId,
          name: name.trim(),
          symbol: Value(_symbol(symbol)),
          quantity: quantity,
          buyPrice: buyPrice,
          currentPrice: price,
          priceUpdatedAt: currentPrice == null ? boughtAt : now,
          boughtAt: boughtAt,
          note: Value(_note(note)),
        ),
      );
      await _event(id, 'buy', boughtAt, buyPrice, quantity);
      if (currentPrice != null) await _event(id, 'price', now, currentPrice);
      return id;
    });
  }

  /// Name, symbol, group and note; and — a typo, not a trade — the
  /// quantity and average price. Buying and selling go through [buyMore]
  /// and [sellHolding] so the history stays true.
  Future<void> updateHolding({
    required int id,
    required int groupId,
    required String name,
    String? symbol,
    required double quantity,
    required double buyPrice,
    String? note,
  }) {
    _checkHolding(name, quantity, buyPrice, null);
    return (update(holdings)..where((h) => h.id.equals(id))).write(
      HoldingsCompanion(
        groupId: Value(groupId),
        name: Value(name.trim()),
        symbol: Value(_symbol(symbol)),
        quantity: Value(quantity),
        buyPrice: Value(buyPrice),
        note: Value(_note(note)),
      ),
    );
  }

  /// Today's price, as the person read it. Kept in the history so the
  /// chart can show how the value moved.
  Future<void> updateHoldingPrice(int id, double price, {DateTime? at}) {
    if (!(price >= 0) || !price.isFinite) {
      throw ArgumentError(tr('Enter a price of zero or more.'));
    }
    final when = at ?? DateTime.now();
    return transaction(() async {
      await (update(holdings)..where((h) => h.id.equals(id))).write(
        HoldingsCompanion(
          currentPrice: Value(price),
          priceUpdatedAt: Value(when),
        ),
      );
      await _event(id, 'price', when, price);
    });
  }

  /// What a holding's live price comes from; null for none.
  Future<void> setPriceMatch(
    int id, {
    required String? code,
    required String? name,
  }) => (update(holdings)..where((h) => h.id.equals(id))).write(
    HoldingsCompanion(priceCode: Value(code), priceName: Value(name)),
  );

  /// A price Connector found, from [asOf]. One entry a day in the history,
  /// however often it's asked: the day's last.
  Future<void> setLivePrice(
    int id,
    double price, {
    required DateTime asOf,
    required DateTime now,
  }) {
    // A price for a whole day stands for its end, but never for the future.
    final end = asOf.hour == 0 && asOf.minute == 0
        ? DateTime(asOf.year, asOf.month, asOf.day, 23, 59)
        : asOf;
    final when = end.isAfter(now) ? now : end;
    return transaction(() async {
      final day = DateTime(when.year, when.month, when.day);
      await (delete(holdingEvents)..where(
            (e) =>
                e.holdingId.equals(id) &
                e.kind.equals('price') &
                e.date.isBiggerOrEqualValue(day) &
                e.date.isSmallerThanValue(
                  DateTime(day.year, day.month, day.day + 1),
                ),
          ))
          .go();
      await updateHoldingPrice(id, price, at: when);
    });
  }

  /// Bought [quantity] more at [price] each: the average price becomes the
  /// weighted average of both, and the latest price is this one.
  Future<void> buyMore(
    int id, {
    required double quantity,
    required double price,
    DateTime? at,
  }) {
    if (!(quantity > 0) || !(price >= 0)) {
      throw ArgumentError(tr('Enter a quantity and price.'));
    }
    final when = at ?? DateTime.now();
    return transaction(() async {
      final h = await _holding(id);
      final total = h.quantity + quantity;
      final avg = (h.quantity * h.buyPrice + quantity * price) / total;
      await (update(holdings)..where((r) => r.id.equals(id))).write(
        HoldingsCompanion(
          quantity: Value(total),
          buyPrice: Value(avg),
          currentPrice: Value(price),
          priceUpdatedAt: Value(when),
          isClosed: const Value(false),
        ),
      );
      await _event(id, 'buy', when, price, quantity);
    });
  }

  /// Sold [quantity] at [price] each: books (price − average) × quantity
  /// as realized profit or loss; the average of what's left doesn't change.
  /// Selling all of it closes the holding.
  Future<Money> sellHolding(
    int id, {
    required double quantity,
    required double price,
    DateTime? at,
  }) {
    if (!(quantity > 0) || !(price >= 0)) {
      throw ArgumentError(tr('Enter a quantity and price.'));
    }
    final when = at ?? DateTime.now();
    return transaction(() async {
      final h = await _holding(id);
      // A hair over from rounding still means "all of it".
      if (quantity > h.quantity * (1 + 1e-9)) {
        throw ArgumentError(tr("You can't sell more than you hold."));
      }
      final left = h.quantity - quantity;
      final closed = left <= h.quantity * 1e-9;
      final booked = Money(((price - h.buyPrice) * quantity * 100).round());
      await (update(holdings)..where((r) => r.id.equals(id))).write(
        HoldingsCompanion(
          quantity: Value(closed ? 0 : left),
          currentPrice: Value(price),
          priceUpdatedAt: Value(when),
          realizedPnl: Value(h.realizedPnl + booked),
          isClosed: Value(closed),
        ),
      );
      await _event(id, 'sell', when, price, quantity);
      return booked;
    });
  }

  Future<void> deleteHolding(int id) => transaction(() async {
    await (delete(holdingEvents)..where((e) => e.holdingId.equals(id))).go();
    await (delete(holdings)..where((h) => h.id.equals(id))).go();
  });

  Future<HoldingRow> _holding(int id) =>
      (select(holdings)..where((h) => h.id.equals(id))).getSingle();

  Future<void> _event(
    int holdingId,
    String kind,
    DateTime date,
    double price, [
    double? quantity,
  ]) => into(holdingEvents).insert(
    HoldingEventsCompanion.insert(
      holdingId: holdingId,
      kind: kind,
      date: date,
      price: price,
      quantity: Value(quantity),
    ),
  );

  void _checkHolding(
    String name,
    double quantity,
    double buyPrice,
    double? currentPrice,
  ) {
    if (name.trim().isEmpty) throw ArgumentError(tr('Give it a name.'));
    if (!(quantity > 0) || !quantity.isFinite) {
      throw ArgumentError(tr('Enter how many you hold.'));
    }
    if (!(buyPrice >= 0) || !buyPrice.isFinite) {
      throw ArgumentError(tr('Enter the price you paid.'));
    }
    if (currentPrice != null && (!(currentPrice >= 0) || !currentPrice.isFinite)) {
      throw ArgumentError(tr('Enter a price of zero or more.'));
    }
  }

  String? _symbol(String? s) {
    final t = s?.trim().toUpperCase();
    return t == null || t.isEmpty ? null : t;
  }

  String? _note(String? s) {
    final t = s?.trim();
    return t == null || t.isEmpty ? null : t;
  }
}
