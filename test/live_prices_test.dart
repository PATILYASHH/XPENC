import 'dart:convert';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:xpenc/core/connector/prices/live_prices.dart';
import 'package:xpenc/core/platform/platform_features.dart';
import 'package:xpenc/core/theme/app_theme.dart';
import 'package:xpenc/data/database.dart';
import 'package:xpenc/data/investments_db.dart';
import 'package:xpenc/data/providers.dart';
import 'package:xpenc/features/investments/holding_detail_screen.dart';
import 'package:xpenc/features/settings/live_prices_screen.dart';

/// Live prices: from the Connector app, for holdings matched to a fund or
/// a coin.
void main() {
  const channel = MethodChannel('xpenc/connector');
  final now = DateTime(2026, 12, 30, 21);
  late AppDatabase db;
  late int id;
  final calls = <MethodCall>[];
  Object? Function(MethodCall c) answer = (_) => null;

  String quotes(Map<String, Object?> q, {List<String> failed = const []}) =>
      jsonEncode({'quotes': q, 'failed': failed});
  Map<String, Object?> nav(double price, String day) => {
    'price': price,
    'asOf': day,
  };

  setUp(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    PlatformFeatures.debugIsIOS = false;
    LivePricesStore.debugDir = Directory.systemTemp.createTempSync('xpenc_lp_');
    LivePricesStore.debugForget();
    db = AppDatabase(NativeDatabase.memory());
    id = await db.addHolding(
      groupId: await db.addInvestmentGroup(name: 'Funds', colorValue: 1),
      name: 'Parag Flexi',
      quantity: 10,
      buyPrice: 80,
      boughtAt: DateTime(2026, 12, 1),
    );
    calls.clear();
    answer = (_) => null;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (c) async {
          calls.add(c);
          return answer(c);
        });
  });
  tearDown(() async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
    PlatformFeatures.debugIsIOS = null;
    await db.close();
    LivePricesStore.debugDir!.deleteSync(recursive: true);
    LivePricesStore.debugDir = null;
  });

  Future<HoldingRow> held() async =>
      (await db.watchHoldings().first).singleWhere((h) => h.id == id);
  Future<void> matched() =>
      db.setPriceMatch(id, code: 'amfi:122639', name: 'Parag Parikh');
  Future<void> turnOn() => LivePricesStore.setOn(true);

  group('judgeQuote', () {
    QuoteVerdict judge(
      double price,
      DateTime asOf, {
      DateTime? updatedAt,
      DateTime? seen,
    }) => judgeQuote(
      q: (price: price, asOf: asOf),
      current: 100,
      updatedAt: updatedAt ?? DateTime(2026, 12, 28, 10),
      now: now,
      seen: seen,
    );

    test('a newer one goes in, an older or seen one does not', () {
      expect(judge(101, DateTime(2026, 12, 29)), QuoteVerdict.use);
      expect(judge(101, DateTime(2026, 12, 28)), QuoteVerdict.use);
      expect(judge(101, DateTime(2026, 12, 27)), QuoteVerdict.skip);
      expect(
        judge(101, DateTime(2026, 12, 29), seen: DateTime(2026, 12, 29)),
        QuoteVerdict.skip,
      );
      expect(judge(101, DateTime(2027, 6, 1)), QuoteVerdict.skip);
    });

    test('one that moved too far waits, up or down', () {
      expect(judge(139, DateTime(2026, 12, 29)), QuoteVerdict.use);
      expect(judge(141, DateTime(2026, 12, 29)), QuoteVerdict.hold);
      expect(judge(59, DateTime(2026, 12, 29)), QuoteVerdict.hold);
    });
  });

  test('quotes that make no sense are left out', () {
    final q = parseQuotes({
      'a': {'price': 0, 'asOf': '2026-12-29'},
      'b': {'price': 'x', 'asOf': '2026-12-29'},
      'c': {'price': 5, 'asOf': 'soon'},
      'd': {'price': 5, 'asOf': 1798614783000},
      'e': 5,
    });
    expect(q.keys, ['d']);
  });

  test('off, or nothing matched: Connector is not asked', () async {
    await matched();
    expect(await refreshLivePrices(db, at: now), isNull);
    await turnOn();
    await db.setPriceMatch(id, code: null, name: null);
    expect(await refreshLivePrices(db, at: now), isNull);
    expect(calls, isEmpty);
  });

  test('a new price goes in; only codes and the currency go out', () async {
    await matched();
    await turnOn();
    answer = (_) => quotes({'amfi:122639': nav(95.6, '2026-12-29')});
    final r = await refreshLivePrices(db, at: now);
    expect((r!.updated, r.held), (1, 0));
    final h = await held();
    expect(h.currentPrice, 95.6);
    expect(h.quantity, 10);
    expect(h.buyPrice, 80);
    expect(h.priceUpdatedAt, DateTime(2026, 12, 29, 23, 59));
    expect(jsonDecode(calls.single.arguments as String), {
      'currency': 'INR',
      'codes': ['amfi:122639'],
    });

    // Not again for a while, unless asked to.
    final later = now.add(const Duration(hours: 1));
    expect(await refreshLivePrices(db, at: later), isNull);
    expect((await refreshLivePrices(db, at: later, force: true))!.updated, 0);
    expect(calls, hasLength(2));
  });

  test('one entry a day in the history', () async {
    await matched();
    await turnOn();
    for (final (hour, price) in [(9, 81.0), (15, 82.0)]) {
      final at = DateTime(2026, 12, 30, hour);
      answer = (_) => quotes({
        'amfi:122639': {'price': price, 'asOf': at.millisecondsSinceEpoch},
      });
      await refreshLivePrices(db, at: at);
    }
    final prices = (await db.watchHoldingEvents().first).where(
      (e) => e.kind == 'price',
    );
    expect(prices.single.price, 82);
  });

  test('a price typed after one was seen stays until a newer one', () async {
    await matched();
    await turnOn();
    answer = (_) => quotes({'amfi:122639': nav(95.6, '2026-12-30')});
    await refreshLivePrices(db, at: now);
    await db.updateHoldingPrice(id, 97, at: now);
    await refreshLivePrices(db, at: now, force: true);
    expect((await held()).currentPrice, 97);
    answer = (_) => quotes({'amfi:122639': nav(98, '2026-12-31')});
    await refreshLivePrices(
      db,
      at: now.add(const Duration(days: 1)),
      force: true,
    );
    expect((await held()).currentPrice, 98);
  });

  test('a big jump waits for the user, either answer sticks', () async {
    await matched();
    await turnOn();
    answer = (_) => quotes({'amfi:122639': nav(9.56, '2026-12-29')});
    final r = await refreshLivePrices(db, at: now);
    expect((r!.updated, r.held), (0, 1));
    expect((await held()).currentPrice, 80);

    await answerHeld(db, id, use: false);
    await refreshLivePrices(db, at: now, force: true);
    expect((await LivePricesStore.read()).held, isEmpty);
    expect((await held()).currentPrice, 80);

    answer = (_) => quotes({'amfi:122639': nav(9.6, '2026-12-30')});
    await refreshLivePrices(db, at: now, force: true);
    await answerHeld(db, id, use: true);
    expect((await held()).currentPrice, 9.6);
  });

  test('offline or no Connector: nothing changes, and it tries again', () async {
    await matched();
    await turnOn();
    Matcher fails(LivePriceProblem p) => throwsA(
      isA<LivePriceException>().having((e) => e.problem, 'problem', p),
    );
    await expectLater(
      refreshLivePrices(db, at: now),
      fails(LivePriceProblem.connector),
    );
    answer = (_) => '{"error":"offline"}';
    await expectLater(
      refreshLivePrices(db, at: now),
      fails(LivePriceProblem.offline),
    );
    answer = (_) => 'nonsense';
    await expectLater(
      refreshLivePrices(db, at: now),
      fails(LivePriceProblem.failed),
    );
    expect((await held()).currentPrice, 80);
    expect((await LivePricesStore.read()).checkedAt, isNull);
  });

  test('a sold holding is not asked about', () async {
    await matched();
    await turnOn();
    await db.sellHolding(id, quantity: 10, price: 90);
    expect(await refreshLivePrices(db, at: now), isNull);
    expect(calls, isEmpty);
  });

  test('a match travels in a backup, being on does not', () async {
    await matched();
    await turnOn();
    final json = jsonEncode(await db.exportAll());
    expect(json, contains('amfi:122639'));
    expect(json, isNot(contains('checkedAt')));
  });

  group('on screen', () {
    /// Lets real file writes and the fake clock take turns until [done].
    Future<void> settle(WidgetTester tester, [Finder? done]) async {
      for (var i = 0; i < (done == null ? 12 : 150); i++) {
        if (done != null && done.evaluate().isNotEmpty) return;
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)),
        );
        await tester.pump(const Duration(milliseconds: 50));
      }
    }

    Future<void> pump(WidgetTester tester, Widget screen) async {
      tester.view.physicalSize = const Size(1080, 9000);
      tester.view.devicePixelRatio = 3.0;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [dbProvider.overrideWithValue(db)],
          child: MaterialApp(theme: AppTheme.light, home: screen),
        ),
      );
      await settle(tester);
    }

    Future<void> unmount(WidgetTester tester) async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(seconds: 5));
    }

    testWidgets('it turns on only once everything is ticked as read', (
      tester,
    ) async {
      await pump(tester, const LivePricesScreen());
      for (final (_, title, _) in LivePricesScreen.points()) {
        expect(find.text(title), findsOneWidget);
      }
      final button = find.byKey(const Key('live-prices-on'));
      expect(tester.widget<FilledButton>(button).onPressed, isNull);
      await tester.tap(find.byKey(const Key('live-prices-read')));
      await settle(tester);
      await tester.tap(button);
      await settle(tester, find.text('Parag Flexi'));
      expect((await tester.runAsync(LivePricesStore.read))!.on, isTrue);
      expect(find.text('Parag Flexi'), findsOneWidget);

      await tester.tap(find.byKey(const Key('live-prices-off')));
      await settle(tester, button);
      expect((await tester.runAsync(LivePricesStore.read))!.on, isFalse);
      expect(button, findsOneWidget);
      await unmount(tester);
    });

    testWidgets('a holding is matched from its page, price seen first', (
      tester,
    ) async {
      await tester.runAsync(turnOn);
      answer = (c) => c.method == 'priceSearch'
          ? jsonEncode({
              'results': [
                {
                  'code': 'amfi:122639',
                  'name': 'Parag Parikh Flexi Cap Fund',
                  'detail': 'Direct Plan · Growth Option',
                },
              ],
            })
          : quotes({'amfi:122639': nav(95.6431, '2026-12-29')});
      await pump(tester, HoldingDetailScreen(holdingId: id));
      await tester.tap(find.byKey(const Key('live-price')));
      await settle(tester);
      await tester.tap(find.byKey(const Key('live-price-search')));
      await settle(tester);
      await tester.tap(find.byKey(const ValueKey('match-amfi:122639')));
      await settle(tester);
      expect((await tester.runAsync(held))!.priceCode, isNull);
      expect(find.textContaining('95.64'), findsOneWidget);
      await tester.tap(find.byKey(const Key('live-price-confirm')));
      await settle(tester, find.textContaining('Growth Option\nPrice data'));
      final sheet = find.byKey(const Key('live-price-confirm'));
      for (var i = 0; i < 15 && sheet.evaluate().isNotEmpty; i++) {
        await settle(tester);
      }
      expect(sheet, findsNothing);
      final h = (await tester.runAsync(held))!;
      expect(h.priceCode, 'amfi:122639');
      expect(h.currentPrice, 95.6431);
      expect(find.textContaining('Price data by AMFI'), findsOneWidget);
      await unmount(tester);
    });

    testWidgets('while it is off, a holding says nothing of it', (
      tester,
    ) async {
      await pump(tester, HoldingDetailScreen(holdingId: id));
      expect(find.byKey(const Key('live-price')), findsNothing);
      await unmount(tester);
    });
  });
}
