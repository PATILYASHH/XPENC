import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/currency.dart';
import '../../core/money.dart';
import '../../core/theme/bar_page_transition.dart';
import '../../core/widgets/app_surfaces.dart';
import '../../core/widgets/money_text.dart';
import '../../data/database.dart';
import '../../data/mode_providers.dart';
import '../../data/providers.dart';
import '../../data/tables.dart';
import 'mode_saving.dart' show modeAmount;
import 'mode_widgets.dart';
import '../../core/l10n/l10n.dart';

/// Each of a trip's accounts: what it held before the trip, what it holds
/// after it (or now), and how much of the change was the trip's.
class ModeBalancesCard extends ConsumerWidget {
  const ModeBalancesCard({required this.mode, super.key});

  final ModeRow mode;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final accounts = ref.watch(allAccountMapProvider);
    final view = ref.watch(modeBalancesProvider(mode.id));
    if (view == null || view.lines.isEmpty) return const SizedBox.shrink();
    final small = theme.textTheme.bodySmall?.copyWith(
      color: cs.onSurfaceVariant,
    );
    final strong = theme.textTheme.titleSmall?.copyWith(
      fontWeight: FontWeight.w600,
    );

    Widget figure(String label, Money value, Currency currency) => Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: small),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: BalanceText(value, style: strong, currency: currency),
          ),
        ],
      ),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        modeSectionLabel(theme, tr('ACCOUNTS, BEFORE AND AFTER')),
        AppCard(
          margin: EdgeInsets.zero,
          clipBehavior: Clip.antiAlias,
          child: Column(
            children: [
              for (final (i, l) in view.lines.indexed) ...[
                if (i > 0) const Divider(height: 1),
                InkWell(
                  onTap: () => pushZoom(context, '/account/${l.accountId}'),
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          accounts[l.accountId]?.name ?? tr('Account'),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodyLarge?.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Builder(
                          builder: (context) {
                            final currency = currencyForCode(
                              accounts[l.accountId]?.currencyCode ??
                                  ref.watch(currencyProvider).code,
                            );
                            return Row(
                              children: [
                                figure(tr('Before'), l.before, currency),
                                const SizedBox(width: 8),
                                figure(
                                  mode.status == ModeStatus.ended
                                      ? tr('After')
                                      : tr('Now'),
                                  l.after,
                                  currency,
                                ),
                                const SizedBox(width: 8),
                                figure(tr('On the trip'), l.trip, currency),
                              ],
                            );
                          },
                        ),
                        if (!l.other.isZero) ...[
                          const SizedBox(height: 6),
                          Tr(
                            'The rest of the change is everyday money, not '
                            'the trip.',
                            style: small,
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
        if (!view.outside.isZero)
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 8, 4, 0),
            child: Text(
              tr(
                '{0} of the spending was paid before the trip started or '
                "after it ended, so it isn't in these changes.",
                [modeAmount(context, view.outside)],
              ),
              style: small,
            ),
          ),
      ],
    );
  }
}
