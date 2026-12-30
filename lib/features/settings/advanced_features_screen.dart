import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/l10n/l10n.dart';
import '../../core/platform/platform_features.dart';
import '../../core/widgets/app_surfaces.dart';
import '../../core/widgets/beta_badge.dart';
import '../../data/providers.dart';
import '../investments/live_prices_ui.dart';
import '../transactions/swipe_actions_screen.dart';
import 'top_bar_settings_screen.dart';

/// Settings → Advanced Features: what still runs as a BETA — it works, but
/// may change, so it lives here instead of in the everyday settings.
class AdvancedFeaturesScreen extends ConsumerWidget {
  const AdvancedFeaturesScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final muted = theme.textTheme.bodySmall?.copyWith(
      color: cs.onSurfaceVariant,
    );

    return Scaffold(
      appBar: AppTopBar(title: const Tr('Advanced Features')),
      body: ListView(
        // Explicit padding drops ListView's nav-bar inset; re-add it (#137).
        padding: EdgeInsets.fromLTRB(
          20,
          4,
          20,
          32 + MediaQuery.of(context).padding.bottom,
        ),
        children: [
          Tr(
            'Early features. They work, but may change before they move '
            'into the rest of Settings — tell us on GitHub what breaks.',
            style: muted?.copyWith(height: 1.5),
          ),
          const SizedBox(height: 16),
          AppCard(
            child: Column(
              children: [
                AppListTile(
                  key: const ValueKey('advanced-top-bar'),
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 4,
                  ),
                  leading: const AppIcon(Icons.web_asset_rounded),
                  title: Text(
                    tr('Customize top bar'),
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                  subtitle: Text(_topBarSubtitle(ref), style: muted),
                  trailing: AppIcon(
                    Icons.chevron_right_rounded,
                    color: cs.onSurfaceVariant,
                  ),
                  onTap: () => context.push('/more/settings/advanced/top-bar'),
                ),
                AppListTile(
                  key: const ValueKey('advanced-swipe'),
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 4,
                  ),
                  leading: const AppIcon(Icons.swipe_rounded),
                  title: Text(
                    tr('Swipe actions'),
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                  subtitle: Text(_swipeSubtitle(ref), style: muted),
                  trailing: AppIcon(
                    Icons.chevron_right_rounded,
                    color: cs.onSurfaceVariant,
                  ),
                  onTap: () => context.push('/more/settings/advanced/swipe'),
                ),
                if (PlatformFeatures.smsCapture)
                  AppListTile(
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 4,
                    ),
                    leading: const AppIcon(Icons.sms_outlined),
                    title: Row(
                      children: [
                        Flexible(
                          child: Text(
                            tr('Auto money tracking'),
                            style: const TextStyle(fontWeight: FontWeight.w600),
                          ),
                        ),
                        const SizedBox(width: 8),
                        const BetaBadge(),
                      ],
                    ),
                    subtitle: Text(_smsSubtitle(ref), style: muted),
                    trailing: AppIcon(
                      Icons.chevron_right_rounded,
                      color: cs.onSurfaceVariant,
                    ),
                    onTap: () => context.push('/more/settings/advanced/sms'),
                  ),
              ],
            ),
          ),
          // What needs the Connector app: XPENC itself has no internet.
          if (PlatformFeatures.connectorFriendsApp) ...[
            const SizedBox(height: 24),
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 0, 4, 4),
              child: Text(
                tr('Connector advanced features'),
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 0, 4, 12),
              child: Tr(
                'XPENC stays offline. These use the Connector app to get '
                'something from the internet, and each says what that means '
                'before you turn it on.',
                style: muted?.copyWith(height: 1.5),
              ),
            ),
            AppCard(
              child: AppListTile(
                key: const ValueKey('advanced-live-prices'),
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 4,
                ),
                leading: const AppIcon(Icons.sync_rounded),
                title: Row(
                  children: [
                    Flexible(
                      child: Text(
                        tr('Live prices'),
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                    ),
                    const SizedBox(width: 8),
                    const BetaBadge(),
                  ],
                ),
                subtitle: Text(
                  ref.watch(livePricesProvider).valueOrNull?.on ?? false
                      ? tr('Prices of your funds and crypto · On')
                      : tr('Prices of your funds and crypto · Off'),
                  style: muted,
                ),
                trailing: AppIcon(
                  Icons.chevron_right_rounded,
                  color: cs.onSurfaceVariant,
                ),
                onTap: () =>
                    context.push('/more/settings/advanced/live-prices'),
              ),
            ),
          ],
        ],
      ),
    );
  }

  String _topBarSubtitle(WidgetRef ref) {
    final picked = ref.watch(topBarButtonsProvider);
    if (picked == null) return tr('Add a Lock button, search and more');
    if (picked.isEmpty) return tr('No buttons');
    return picked.map(TopBarSettingsScreen.label).join(' · ');
  }

  String _swipeSubtitle(WidgetRef ref) {
    final a = ref.watch(txSwipeActionsProvider);
    return tr('Left: {0} · Right: {1}', [
      swipeActionLabel(a.left),
      swipeActionLabel(a.right),
    ]);
  }

  String _smsSubtitle(WidgetRef ref) {
    final declared = ref.watch(smsDeclaredProvider).valueOrNull;
    if (declared == false) return tr('Not in this version of XPENC');
    final on =
        ref.watch(settingsProvider).valueOrNull?.messageCaptureEnabled ?? false;
    if (!on) return tr('Reads bank SMS from the senders you pick · Off');
    final banks = {
      for (final r in ref.watch(senderRulesProvider).valueOrNull ?? const [])
        if (r.enabled) r.bankName,
    }.length;
    return plural(banks, 'On · 1 bank', 'On · {0} banks');
  }
}
