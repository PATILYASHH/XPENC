import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../core/connector/prices/live_prices.dart';
import '../../core/l10n/l10n.dart';
import '../../core/money.dart';
import '../../core/widgets/app_surfaces.dart';
import '../../data/database.dart';
import '../../data/providers.dart';
import 'investments_math.dart';

/// Whether live prices are on for this phone, and what waits for an answer.
final livePricesProvider = FutureProvider<LivePricesState>(
  (ref) => LivePricesStore.read(),
);

String livePriceProblemText(Object error) => switch (error) {
  LivePriceException(problem: LivePriceProblem.connector) => tr(
    'Install or update the Connector app: it looks up the prices.',
  ),
  LivePriceException(problem: LivePriceProblem.offline) => tr(
    "Connector couldn't reach the price source. Check the internet.",
  ),
  LivePriceException(problem: LivePriceProblem.busy) => tr(
    'The price source is busy. Try again in a few minutes.',
  ),
  _ => tr("Couldn't get prices. Nothing changed."),
};

/// Whose price it is. CoinGecko's terms ask for it wherever one shows.
String priceCredit(String code) => code.startsWith('coingecko:')
    ? tr('Price data by {0}', ['CoinGecko'])
    : tr('Price data by {0}', ['AMFI']);

String _price(double p) => '${MoneyFormat.currency.symbol}${formatUnits(p)}';
String _day(DateTime d) => DateFormat('d MMM yyyy').format(d);

/// On a holding's page while live prices are on: its match, or the way to
/// one, and a price that waits because it moved too far.
class LivePriceCard extends ConsumerWidget {
  const LivePriceCard({required this.holding, super.key});

  final HoldingRow holding;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(livePricesProvider).valueOrNull;
    // The duress decoy (GitHub #245) has nothing to do with Connector.
    if (state == null || !state.on || holding.isClosed) {
      return const SizedBox.shrink();
    }
    if (ref.watch(decoyActiveProvider)) return const SizedBox.shrink();
    final h = holding;
    final matched = h.priceCode != null;
    // A price typed since the last check answers what waited.
    final waiting = matched && !h.priceUpdatedAt.isAfter(state.checkedAt ?? h.priceUpdatedAt)
        ? state.held[h.id]
        : null;
    final cs = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: AppCard(
        child: Column(
          children: [
            AppListTile(
              key: const Key('live-price'),
              contentPadding: const EdgeInsets.symmetric(horizontal: 16),
              leading: const AppIcon(Icons.sync_rounded),
              title: const Tr('Live price'),
              subtitle: Text(
                matched
                    ? '${h.priceName ?? h.priceCode!}\n'
                          '${priceCredit(h.priceCode!)}'
                    : tr('Match it to a mutual fund or a coin'),
              ),
              trailing: AppIcon(
                Icons.chevron_right_rounded,
                color: cs.onSurfaceVariant,
              ),
              onTap: () => showPriceMatchSheet(context, h),
            ),
            if (waiting != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      tr(
                        'New price: {0} on {1}. Yours is {2}, so it moved '
                        'more than {3}%. Is it right?',
                        [
                          _price(waiting.price),
                          _day(waiting.asOf),
                          _price(h.currentPrice),
                          (livePriceJump * 100).round(),
                        ],
                      ),
                    ),
                    const SizedBox(height: 8),
                    OverflowBar(
                      alignment: MainAxisAlignment.end,
                      spacing: 8,
                      children: [
                        TextButton(
                          key: const Key('live-price-keep'),
                          onPressed: () => _answer(ref, use: false),
                          child: const Tr('Keep mine'),
                        ),
                        FilledButton.tonal(
                          key: const Key('live-price-use'),
                          onPressed: () => _answer(ref, use: true),
                          child: const Tr('Use new price'),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }

  Future<void> _answer(WidgetRef ref, {required bool use}) async {
    final container = ProviderScope.containerOf(ref.context, listen: false);
    await answerHeld(ref.read(dbProvider), holding.id, use: use);
    container.invalidate(livePricesProvider);
  }
}

Future<void> showPriceMatchSheet(BuildContext context, HoldingRow h) =>
    showAppSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (_) => _MatchSheet(holding: h),
    );

/// Search, pick, then see the price beside your own before it counts.
class _MatchSheet extends ConsumerStatefulWidget {
  const _MatchSheet({required this.holding});

  final HoldingRow holding;

  @override
  ConsumerState<_MatchSheet> createState() => _MatchSheetState();
}

class _MatchSheetState extends ConsumerState<_MatchSheet> {
  // AMFI's prices are in rupees.
  final bool _rupees = MoneyFormat.currency.code == 'INR';
  late PriceSource _source =
      _rupees && !(_h.priceCode?.startsWith('coingecko:') ?? false)
      ? PriceSource.amfi
      : PriceSource.coingecko;
  late final _query = TextEditingController(text: _h.name);
  List<PriceMatch>? _results;
  (PriceMatch, LiveQuote)? _picked;
  String? _error;
  bool _busy = false;

  HoldingRow get _h => widget.holding;

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  Future<void> _run(Future<void> Function() ask) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ask();
    } catch (e) {
      if (mounted) setState(() => _error = livePriceProblemText(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _search() => _run(() async {
    final query = _query.text.trim();
    if (query.length < 2) return;
    final source = _source;
    final found = await PricesBridge.search(source, query);
    if (mounted && source == _source) setState(() => _results = found);
  });

  Future<void> _pick(PriceMatch match) => _run(() async {
    final q = (await PricesBridge.quotes([
      match.code,
    ], MoneyFormat.currency.code)).quotes[match.code];
    if (!mounted) return;
    setState(() {
      if (q == null) {
        _error = tr('There is no price for that one in {0}.', [
          MoneyFormat.currency.code,
        ]);
      } else {
        _picked = (match, q);
      }
    });
  });

  Future<void> _done(Future<void> Function() save) => _run(() async {
    final container = ProviderScope.containerOf(context, listen: false);
    final navigator = Navigator.of(context);
    await save();
    container.invalidate(livePricesProvider);
    if (mounted) navigator.pop();
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final muted = theme.textTheme.bodySmall?.copyWith(
      color: cs.onSurfaceVariant,
    );
    final media = MediaQuery.of(context);
    return Padding(
      padding: EdgeInsets.fromLTRB(
        20,
        4,
        20,
        media.padding.bottom + media.viewInsets.bottom + 20,
      ),
      child: Material(
        type: MaterialType.transparency,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                tr('Live price for {0}', [_h.name]),
                style: theme.textTheme.titleLarge?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 12),
              ...switch (_picked) {
                final picked? => _confirm(theme, muted, picked),
                null => _find(theme, muted),
              },
              if (_error != null) ...[
                const SizedBox(height: 12),
                Text(_error!, style: TextStyle(color: cs.error)),
              ],
            ],
          ),
        ),
      ),
    );
  }

  List<Widget> _find(ThemeData theme, TextStyle? muted) => [
    if (_h.priceCode != null) ...[
      AppListTile(
        contentPadding: EdgeInsets.zero,
        title: Text(_h.priceName ?? _h.priceCode!),
        subtitle: const Tr('Matched now'),
        trailing: TextButton(
          key: const Key('live-price-remove'),
          onPressed: _busy
              ? null
              : () => _done(() => unmatchHolding(ref.read(dbProvider), _h.id)),
          child: const Tr('Remove'),
        ),
      ),
      const SizedBox(height: 8),
    ],
    if (_rupees)
      SegmentedButton<PriceSource>(
        segments: [
          ButtonSegment(
            value: PriceSource.amfi,
            label: Text(tr('Mutual fund')),
          ),
          ButtonSegment(
            value: PriceSource.coingecko,
            label: Text(tr('Crypto')),
          ),
        ],
        selected: {_source},
        onSelectionChanged: _busy
            ? null
            : (s) => setState(() {
                _source = s.single;
                _results = null;
                _error = null;
              }),
      )
    else
      Tr('Crypto only: fund prices are in rupees.', style: muted),
    const SizedBox(height: 12),
    TextField(
      key: const Key('live-price-query'),
      controller: _query,
      textInputAction: TextInputAction.search,
      onSubmitted: (_) => _search(),
      decoration: InputDecoration(
        labelText: _source == PriceSource.amfi
            ? tr('Fund name or ISIN')
            : tr('Coin name or symbol'),
        suffixIcon: _busy
            ? const Padding(
                padding: EdgeInsets.all(14),
                child: SizedBox.square(
                  dimension: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
              )
            : IconButton(
                key: const Key('live-price-search'),
                tooltip: tr('Search'),
                icon: const AppIcon(Icons.search_rounded),
                onPressed: _search,
              ),
      ),
    ),
    const SizedBox(height: 8),
    if (_source == PriceSource.amfi)
      Tr(
        'Pick the same plan (Direct or Regular) and option (Growth or IDCW) '
        'as on your statement. Their prices differ.',
        style: muted,
      ),
    if (_results case final results?)
      if (results.isEmpty)
        Padding(
          padding: const EdgeInsets.only(top: 12),
          child: Tr('Nothing found. Try fewer words.', style: muted),
        )
      else
        for (final r in results)
          AppListTile(
            key: ValueKey('match-${r.code}'),
            contentPadding: EdgeInsets.zero,
            title: Text(r.name),
            subtitle: r.detail.isEmpty ? null : Text(r.detail),
            onTap: _busy ? null : () => _pick(r),
          ),
  ];

  List<Widget> _confirm(
    ThemeData theme,
    TextStyle? muted,
    (PriceMatch, LiveQuote) picked,
  ) {
    final (match, q) = picked;
    Widget row(String label, String value) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          Expanded(child: Text(label, style: muted)),
          Text(value, style: theme.textTheme.titleSmall),
        ],
      ),
    );
    return [
      Text(match.name, style: theme.textTheme.titleMedium),
      if (match.detail.isNotEmpty) Text(match.detail, style: muted),
      Text(priceCredit(match.code), style: muted),
      const SizedBox(height: 8),
      row(tr('Its price on {0}', [_day(q.asOf)]), _price(q.price)),
      row(
        tr('Yours, from {0}', [_day(_h.priceUpdatedAt)]),
        _price(_h.currentPrice),
      ),
      row(
        tr('Worth, with its price'),
        MoneyFormat.symbol(moneyOf(_h.quantity, q.price)),
      ),
      const SizedBox(height: 8),
      Tr(
        "If these are far apart, it's probably the wrong one. Its price "
        'takes the place of yours.',
        style: muted,
      ),
      const SizedBox(height: 16),
      FilledButton(
        key: const Key('live-price-confirm'),
        onPressed: _busy
            ? null
            : () => _done(
                () => matchHolding(ref.read(dbProvider), _h, match, q),
              ),
        child: const Tr('This is it'),
      ),
      TextButton(
        onPressed: _busy ? null : () => setState(() => _picked = null),
        child: const Tr('Back'),
      ),
    ];
  }
}
