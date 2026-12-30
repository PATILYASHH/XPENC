import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../core/connector/prices/live_prices.dart';
import '../../core/l10n/l10n.dart';
import '../../core/widgets/app_surfaces.dart';
import '../../data/database.dart';
import '../../data/providers.dart';
import '../investments/investment_sheets.dart';
import '../investments/live_prices_ui.dart';

/// Settings → Advanced Features → Live prices: what to know before turning
/// it on, all of it above the switch; then which holdings have a match.
class LivePricesScreen extends ConsumerStatefulWidget {
  const LivePricesScreen({super.key});

  /// What the user has to have read.
  static List<(IconData, String, String)> points() => [
    (
      Icons.category_outlined,
      tr('Mutual funds and crypto only'),
      tr(
        'Indian mutual funds, in rupees, and coins. Stocks, gold and '
        'everything else you still update by hand: there is no free, '
        'official source for them.',
      ),
    ),
    (
      Icons.rule_rounded,
      tr('You choose the match'),
      tr(
        'You match each holding yourself. The wrong fund, or Regular '
        'instead of Direct, gives a wrong price every day. Check it '
        'against your statement.',
      ),
    ),
    (
      Icons.schedule_rounded,
      tr('Not to the second'),
      tr(
        "A fund's price comes out once each working day, late in the "
        "evening. A coin's is a few minutes old. XPENC looks when you open "
        'it, at most every 6 hours, or when you tap Check now.',
      ),
    ),
    (
      Icons.edit_off_outlined,
      tr('It replaces the price you typed'),
      tr(
        'A newer price takes its place, and shows in the history. Your '
        'quantities, what you paid and your account balances never change.',
      ),
    ),
    (
      Icons.report_gmailerrorred_rounded,
      tr('Prices can be wrong'),
      tr(
        'They come from AMFI (funds) and CoinGecko (coins), as they are. '
        'Neither has anything to do with XPENC. XPENC asks you first when one '
        "moved more than {0}%. Check with your fund or exchange before you "
        'buy, sell or file taxes.',
        [(livePriceJump * 100).round()],
      ),
    ),
    (
      Icons.lock_outline_rounded,
      tr('What leaves your phone'),
      tr(
        'XPENC stays offline: the Connector app asks. For funds it downloads '
        "the whole list from AMFI, so nobody sees which are yours. For coins "
        'it asks CoinGecko, which sees which coins, and your internet '
        'address. How much you hold and what you paid stay in XPENC.',
      ),
    ),
    (
      Icons.hub_outlined,
      tr('It needs the Connector app'),
      tr(
        'On this phone, up to date, and online when XPENC looks. Without it '
        'your last prices stay.',
      ),
    ),
  ];

  @override
  ConsumerState<LivePricesScreen> createState() => _LivePricesScreenState();
}

class _LivePricesScreenState extends ConsumerState<LivePricesScreen> {
  bool _read = false;
  bool _busy = false;

  Future<void> _setOn(bool on) async {
    await LivePricesStore.setOn(on);
    if (!mounted) return;
    setState(() => _read = false);
    ref.invalidate(livePricesProvider);
    if (on) await _check(quiet: true);
  }

  Future<void> _check({bool quiet = false}) async {
    if (_busy) return;
    setState(() => _busy = true);
    String? message;
    try {
      final r = await refreshLivePrices(ref.read(dbProvider), force: true);
      message = r == null
          ? null
          : r.held > 0
          ? tr('{0} updated, {1} need a look', [r.updated, r.held])
          : r.someFailed
          ? tr("{0} updated. One source didn't answer.", [r.updated])
          : r.updated == 0
          ? tr('Already up to date')
          : tr('{0} updated', [r.updated]);
      if (quiet && r?.updated == 0) message = null;
    } catch (e) {
      message = livePriceProblemText(e);
    }
    if (!mounted) return;
    setState(() => _busy = false);
    ref.invalidate(livePricesProvider);
    if (message == null) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final muted = theme.textTheme.bodySmall?.copyWith(
      color: cs.onSurfaceVariant,
    );
    final state = ref.watch(livePricesProvider).valueOrNull;
    // The duress decoy (GitHub #245) changes nothing.
    final locked = ref.watch(decoyActiveProvider);
    final on = state?.on ?? false;
    final holdings = [
      for (final h in ref.watch(holdingsProvider).valueOrNull ?? const <HoldingRow>[])
        if (!h.isClosed) h,
    ];
    return Scaffold(
      appBar: AppTopBar(title: const Tr('Live prices')),
      body: state == null
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              // Explicit padding drops ListView's nav-bar inset; re-add it
              // (#137).
              padding: EdgeInsets.fromLTRB(
                20,
                4,
                20,
                32 + MediaQuery.of(context).padding.bottom,
              ),
              children: [
                Tr(
                  'The latest prices for your investments, through the '
                  'Connector app.',
                  style: muted?.copyWith(height: 1.5),
                ),
                const SizedBox(height: 16),
                if (on) ...[
                  ..._whenOn(theme, muted, state, holdings, locked),
                  const SizedBox(height: 24),
                ],
                _label(
                  theme,
                  on ? tr('Good to know') : tr('Read this first'),
                ),
                AppCard(
                  child: Column(
                    children: [
                      for (final (icon, title, text)
                          in LivePricesScreen.points())
                        AppListTile(
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 4,
                          ),
                          leading: AppIcon(icon),
                          title: Text(
                            title,
                            style: const TextStyle(
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          subtitle: Text(text, style: muted),
                        ),
                    ],
                  ),
                ),
                if (!on) ...[
                  const SizedBox(height: 12),
                  CheckboxListTile(
                    key: const Key('live-prices-read'),
                    contentPadding: const EdgeInsets.symmetric(horizontal: 4),
                    controlAffinity: ListTileControlAffinity.leading,
                    title: const Tr('I have read all of this'),
                    value: _read,
                    onChanged: locked
                        ? null
                        : (v) => setState(() => _read = v ?? false),
                  ),
                  const SizedBox(height: 8),
                  FilledButton(
                    key: const Key('live-prices-on'),
                    onPressed: _read && !locked ? () => _setOn(true) : null,
                    child: const Tr('Turn on live prices'),
                  ),
                ],
              ],
            ),
    );
  }

  List<Widget> _whenOn(
    ThemeData theme,
    TextStyle? muted,
    LivePricesState state,
    List<HoldingRow> holdings,
    bool locked,
  ) {
    final checked = state.checkedAt;
    return [
      AppCard(
        child: Column(
          children: [
            AppSwitchListTile(
              key: const Key('live-prices-off'),
              contentPadding: const EdgeInsets.symmetric(horizontal: 16),
              secondary: const AppIcon(Icons.sync_rounded),
              title: const Tr('Live prices'),
              subtitle: Tr(
                'Off keeps your matches and the last prices',
                style: muted,
              ),
              value: true,
              onChanged: locked ? null : (_) => _setOn(false),
            ),
            AppListTile(
              contentPadding: const EdgeInsets.symmetric(horizontal: 16),
              leading: const AppIcon(Icons.schedule_rounded),
              title: const Tr('Last checked'),
              subtitle: Text(
                checked == null
                    ? tr('Not yet')
                    : DateFormat('d MMM yyyy, h:mm a').format(checked),
                style: muted,
              ),
              trailing: TextButton(
                key: const Key('live-prices-check'),
                onPressed:
                    _busy ||
                        locked ||
                        !holdings.any((h) => h.priceCode != null)
                    ? null
                    : _check,
                child: const Tr('Check now'),
              ),
            ),
          ],
        ),
      ),
      const SizedBox(height: 20),
      _label(theme, tr('Your holdings')),
      if (locked)
        const SizedBox.shrink()
      else if (holdings.isEmpty)
        AppCard(
          child: AppListTile(
            contentPadding: const EdgeInsets.symmetric(horizontal: 16),
            leading: const AppIcon(Icons.show_chart_rounded),
            title: const Tr('No investments yet'),
            subtitle: Tr('Add them in Investments first', style: muted),
          ),
        )
      else
        AppCard(
          child: Column(
            children: [
              for (final h in holdings)
                AppListTile(
                  key: ValueKey('live-holding-${h.id}'),
                  contentPadding: const EdgeInsets.symmetric(horizontal: 16),
                  title: Text(h.name),
                  subtitle: Text(
                    state.held.containsKey(h.id)
                        ? tr('The price moved a lot. Open it to check.')
                        : h.priceName ?? tr('By hand · tap to match'),
                    style: state.held.containsKey(h.id)
                        ? muted?.copyWith(color: theme.colorScheme.error)
                        : muted,
                  ),
                  trailing: AppIcon(
                    Icons.chevron_right_rounded,
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                  onTap: () => state.held.containsKey(h.id)
                      ? context.push('/more/investments/holding/${h.id}')
                      : showPriceMatchSheet(context, h),
                ),
            ],
          ),
        ),
    ];
  }

  Widget _label(ThemeData theme, String text) => Padding(
    padding: const EdgeInsets.fromLTRB(4, 0, 4, 10),
    child: Text(
      text.toUpperCase(),
      style: theme.textTheme.labelSmall?.copyWith(
        color: theme.colorScheme.onSurfaceVariant,
        fontWeight: FontWeight.w700,
        letterSpacing: 1.1,
      ),
    ),
  );
}
