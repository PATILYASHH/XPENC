import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

import '../../../data/database.dart';
import '../../../data/investments_db.dart';
import '../../money.dart';
import '../../platform/platform_features.dart';

/// Live prices — Settings → Advanced Features → Connector advanced features.
///
/// XPENC has no internet. While this is on, it asks the Connector app for
/// the latest price of each holding the user matched to a fund or a coin
/// ([HoldingRow.priceCode]), when XPENC opens. Only those codes and the
/// currency go to Connector: never a quantity, a price paid or a name.
///
/// A wrong price is worse than an old one, so nothing is guessed: a holding
/// has no live price until the user picks its match, a price older than the
/// one here is ignored, and one that moved more than [livePriceJump] waits
/// for the user ([LivePricesState.held]).

/// Where a price comes from, and what its codes start with. Kept in step
/// with Connector's `Prices.kt`.
enum PriceSource {
  /// Indian mutual funds, from AMFI's own list. In rupees only.
  amfi,

  /// Coins, from CoinGecko.
  coingecko,
}

/// How far a price may move in one go before the user is asked.
const livePriceJump = 0.4;

/// How long between asking on XPENC's own accord.
const livePriceEvery = Duration(hours: 6);

typedef LiveQuote = ({double price, DateTime asOf});
typedef PriceMatch = ({String code, String name, String detail});

enum LivePriceProblem {
  /// No Connector, or one from before live prices.
  connector,
  offline,

  /// The price source wants fewer questions for now.
  busy,

  /// Something else; nothing changed.
  failed,
}

class LivePriceException implements Exception {
  const LivePriceException(this.problem);
  final LivePriceProblem problem;
}

/// `xpenc/connector`'s `prices` and `priceSearch` — see `ConnectorChannel.kt`.
abstract final class PricesBridge {
  static const _channel = MethodChannel('xpenc/connector');

  static Future<Map<String, Object?>> _ask(
    String method,
    Map<String, Object?> request,
  ) async {
    if (!PlatformFeatures.connectorFriendsApp) {
      throw const LivePriceException(LivePriceProblem.connector);
    }
    String? json;
    try {
      json = await _channel.invokeMethod<String>(method, jsonEncode(request));
    } on MissingPluginException {
      json = null;
    } on PlatformException {
      json = null;
    }
    if (json == null) {
      throw const LivePriceException(LivePriceProblem.connector);
    }
    try {
      final reply = (jsonDecode(json) as Map).cast<String, Object?>();
      if (reply['error'] case final error?) {
        throw LivePriceException(switch (error) {
          'offline' => LivePriceProblem.offline,
          'busy' => LivePriceProblem.busy,
          _ => LivePriceProblem.failed,
        });
      }
      return reply;
    } on FormatException {
      throw const LivePriceException(LivePriceProblem.failed);
    } on TypeError {
      throw const LivePriceException(LivePriceProblem.failed);
    }
  }

  /// The latest price of each of [codes] that has one, in [currency].
  static Future<({Map<String, LiveQuote> quotes, bool someFailed})> quotes(
    Iterable<String> codes,
    String currency,
  ) async {
    final reply = await _ask('prices', {
      'currency': currency,
      'codes': codes.toList(),
    });
    final failed = reply['failed'];
    return (
      quotes: parseQuotes(reply['quotes']),
      someFailed: failed is List && failed.isNotEmpty,
    );
  }

  static Future<List<PriceMatch>> search(
    PriceSource source,
    String query,
  ) async {
    final results = (await _ask('priceSearch', {
      'kind': source.name,
      'query': query,
    }))['results'];
    return [
      if (results is List)
        for (final r in results.whereType<Map>())
          if (r['code'] is String && r['name'] is String)
            (
              code: r['code'] as String,
              name: r['name'] as String,
              detail: r['detail']?.toString() ?? '',
            ),
    ];
  }
}

/// Pure: Connector's quotes, without any that make no sense.
Map<String, LiveQuote> parseQuotes(Object? raw) {
  if (raw is! Map) return const {};
  final out = <String, LiveQuote>{};
  for (final MapEntry(:key, :value) in raw.entries) {
    if (key is! String || value is! Map) continue;
    final price = value['price'], at = value['asOf'];
    if (price is! num || !price.isFinite || price <= 0) continue;
    final asOf = switch (at) {
      final int ms => DateTime.fromMillisecondsSinceEpoch(ms),
      final String day => DateTime.tryParse(day),
      _ => null,
    };
    if (asOf == null) continue;
    out[key] = (price: price.toDouble(), asOf: asOf);
  }
  return out;
}

enum QuoteVerdict { use, hold, skip }

/// Pure: what to do with [q] for a holding now at [current], whose price is
/// from [updatedAt]. [seen] is the last quote dealt with, so a price the
/// user typed since stays until there's a newer one.
QuoteVerdict judgeQuote({
  required LiveQuote q,
  required double current,
  required DateTime updatedAt,
  required DateTime now,
  DateTime? seen,
}) {
  DateTime day(DateTime d) => DateTime(d.year, d.month, d.day);
  if (seen != null && !q.asOf.isAfter(seen)) return QuoteVerdict.skip;
  // Older than what's here, or from a day that hasn't come yet.
  if (day(q.asOf).isBefore(day(updatedAt))) return QuoteVerdict.skip;
  if (day(q.asOf).isAfter(day(now).add(const Duration(days: 1)))) {
    return QuoteVerdict.skip;
  }
  if (current > 0 && (q.price / current - 1).abs() > livePriceJump) {
    return QuoteVerdict.hold;
  }
  return QuoteVerdict.use;
}

/// What this phone remembers about live prices, in `live_prices.json` beside
/// the database. Never in a backup: turning it on, after reading what it
/// means, is a choice per phone.
@immutable
class LivePricesState {
  const LivePricesState({
    this.on = false,
    this.checkedAt,
    this.seen = const {},
    this.held = const {},
  });

  final bool on;

  /// When Connector last answered.
  final DateTime? checkedAt;

  /// The last quote dealt with, by holding.
  final Map<int, DateTime> seen;

  /// Prices that moved too far to go in unasked, by holding.
  final Map<int, LiveQuote> held;
}

abstract final class LivePricesStore {
  /// Where the file goes instead, in tests.
  @visibleForTesting
  static Directory? debugDir;
  static Future<void> _writing = Future.value();

  @visibleForTesting
  static void debugForget() => _writing = Future.value();

  static Future<File> _file() async => File(
    '${(debugDir ?? await getApplicationSupportDirectory()).path}'
    '/live_prices.json',
  );

  /// Off when it can't be read.
  static Future<LivePricesState> read() async {
    try {
      final f = await _file();
      if (!await f.exists()) return const LivePricesState();
      final m = jsonDecode(await f.readAsString()) as Map;
      final seen = m['seen'], held = m['held'];
      return LivePricesState(
        on: m['on'] == true,
        checkedAt: DateTime.tryParse('${m['checkedAt']}'),
        seen: {
          if (seen is Map)
            for (final MapEntry(:key, :value) in seen.entries)
              int.parse('$key'): DateTime.parse('$value'),
        },
        held: {
          if (held is Map)
            for (final MapEntry(:key, :value) in held.entries)
              int.parse('$key'): (
                price: (value['price'] as num).toDouble(),
                asOf: DateTime.parse('${value['asOf']}'),
              ),
        },
      );
    } catch (e) {
      debugPrint('reading live prices failed: $e');
      return const LivePricesState();
    }
  }

  /// One change at a time.
  static Future<void> change(
    LivePricesState Function(LivePricesState s) edit,
  ) {
    final next = _writing.then((_) async {
      final s = edit(await read());
      final f = await _file();
      final temp = File('${f.path}.tmp');
      await temp.writeAsString(
        jsonEncode({
          'on': s.on,
          'checkedAt': ?s.checkedAt?.toIso8601String(),
          'seen': {
            for (final MapEntry(:key, :value) in s.seen.entries)
              '$key': value.toIso8601String(),
          },
          'held': {
            for (final MapEntry(:key, :value) in s.held.entries)
              '$key': {
                'price': value.price,
                'asOf': value.asOf.toIso8601String(),
              },
          },
        }),
        flush: true,
      );
      await temp.rename(f.path);
    });
    _writing = next.catchError((Object _) {});
    return next;
  }

  static Future<void> setOn(bool on) => change(
    // Off forgets what waited; the matches stay on the holdings.
    (s) => on
        ? LivePricesState(
            on: true,
            checkedAt: s.checkedAt,
            seen: s.seen,
            held: s.held,
          )
        : const LivePricesState(),
  );

  /// Notes that [id]'s quote from [asOf] is dealt with; null starts over,
  /// after the holding got another match.
  static Future<void> settle(int id, DateTime? asOf) => change(
    (s) => LivePricesState(
      on: s.on,
      checkedAt: s.checkedAt,
      seen: {
        for (final e in s.seen.entries)
          if (e.key != id) e.key: e.value,
        id: ?asOf,
      },
      held: {
        for (final e in s.held.entries)
          if (e.key != id) e.key: e.value,
      },
    ),
  );
}

typedef LivePricesResult = ({int updated, int held, bool someFailed});

Future<LivePricesResult>? _refreshing;

/// Asks Connector for the prices of every matched holding, and takes in the
/// ones that are newer. Null when there's nothing to do: it's off, nothing
/// is matched, or ([force] aside) it was done a short while ago. Throws
/// [LivePriceException].
Future<LivePricesResult?> refreshLivePrices(
  AppDatabase db, {
  bool force = false,
  DateTime? at,
}) async {
  if (_refreshing case final going?) return going;
  final now = at ?? DateTime.now();
  final state = await LivePricesStore.read();
  if (!state.on) return null;
  final last = state.checkedAt;
  if (!force &&
      last != null &&
      !last.isAfter(now) &&
      now.difference(last) < livePriceEvery) {
    return null;
  }
  if (!(await db.watchHoldings().first).any(_live)) return null;
  // Someone else may have started meanwhile.
  if (_refreshing case final going?) return going;
  final round = _refresh(db, now);
  _refreshing = round;
  try {
    return await round;
  } finally {
    _refreshing = null;
  }
}

bool _live(HoldingRow h) => !h.isClosed && h.priceCode != null;

Future<LivePricesResult> _refresh(AppDatabase db, DateTime now) async {
  final asked = {
    for (final h in await db.watchHoldings().first)
      if (_live(h)) h.id: h.priceCode!,
  };
  final currency = MoneyFormat.currency.code;
  final got = await PricesBridge.quotes(asked.values.toSet(), currency);
  // Turned off, or the currency changed, while Connector was asking around.
  final state = await LivePricesStore.read();
  if (!state.on || MoneyFormat.currency.code != currency) {
    return (updated: 0, held: 0, someFailed: false);
  }
  var updated = 0;
  final seen = <int, DateTime>{};
  final held = <int, LiveQuote>{};
  // Read again: the user may have sold it, or matched it to something else.
  for (final h in await db.watchHoldings().first) {
    if (!_live(h) || asked[h.id] != h.priceCode) continue;
    if (state.seen[h.id] case final before?) seen[h.id] = before;
    if (state.held[h.id] case final waiting?) held[h.id] = waiting;
    final q = got.quotes[h.priceCode];
    if (q == null) continue;
    switch (judgeQuote(
      q: q,
      current: h.currentPrice,
      updatedAt: h.priceUpdatedAt,
      now: now,
      seen: state.seen[h.id],
    )) {
      case QuoteVerdict.skip:
        // What waited is out of date once the user typed a newer price.
        if (held[h.id] case final waiting?
            when h.priceUpdatedAt.isAfter(waiting.asOf) &&
                h.priceUpdatedAt.isAfter(state.checkedAt ?? now)) {
          held.remove(h.id);
        }
      case QuoteVerdict.hold:
        held[h.id] = q;
      case QuoteVerdict.use:
        await db.setLivePrice(h.id, q.price, asOf: q.asOf, now: now);
        seen[h.id] = q.asOf;
        held.remove(h.id);
        updated++;
    }
  }
  await LivePricesStore.change(
    (s) => LivePricesState(
      on: s.on,
      checkedAt: s.on ? now : null,
      seen: s.on ? seen : const {},
      held: s.on ? held : const {},
    ),
  );
  return (updated: updated, held: held.length, someFailed: got.someFailed);
}

/// Matches holding [h] to [match], whose price [q] the user has just seen
/// and agreed to.
Future<void> matchHolding(
  AppDatabase db,
  HoldingRow h,
  PriceMatch match,
  LiveQuote q,
) async {
  await db.setPriceMatch(
    h.id,
    code: match.code,
    name: match.detail.isEmpty ? match.name : '${match.name} · ${match.detail}',
  );
  await db.setLivePrice(h.id, q.price, asOf: q.asOf, now: DateTime.now());
  await LivePricesStore.settle(h.id, q.asOf);
}

Future<void> unmatchHolding(AppDatabase db, int id) async {
  await db.setPriceMatch(id, code: null, name: null);
  await LivePricesStore.settle(id, null);
}

/// Takes in, or drops, the price that waited for the user.
Future<void> answerHeld(AppDatabase db, int id, {required bool use}) async {
  final q = (await LivePricesStore.read()).held[id];
  if (q == null) return;
  if (use) await db.setLivePrice(id, q.price, asOf: q.asOf, now: DateTime.now());
  await LivePricesStore.settle(id, q.asOf);
}
