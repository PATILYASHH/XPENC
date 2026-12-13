import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/branding/app_info.dart';
import '../../core/branding/brand_mark.dart';
import '../../core/l10n/l10n.dart';
import '../../core/routing/top_bar_buttons.dart';
import '../../core/security/unlock_method.dart';
import '../../core/widgets/app_surfaces.dart';
import '../../data/providers.dart';

/// Settings ▸ Advanced Features ▸ Customize top bar (GitHub #248): which of
/// the top bar's own buttons show, in what order — Lock now among them. A
/// tab's working buttons (search, filters, the month) aren't touched.
class TopBarSettingsScreen extends ConsumerWidget {
  const TopBarSettingsScreen({super.key});

  static String label(TopBarButton b) => switch (b) {
    TopBarButton.lock => tr('Lock now'),
    TopBarButton.inbox => tr('Review Inbox'),
    TopBarButton.privacy => tr('Hide amounts'),
    TopBarButton.search => tr('Search'),
    TopBarButton.settings => tr('Settings'),
    TopBarButton.about => tr('About {0}', [AppInfo.name]),
  };

  static String _what(TopBarButton b) => switch (b) {
    TopBarButton.lock => tr('Locks XPENC now, without waiting for the timeout'),
    TopBarButton.inbox => tr('Settled takes its place on Persons'),
    TopBarButton.privacy => tr('Hides or shows every amount'),
    TopBarButton.search => tr('Search everything'),
    TopBarButton.settings => tr('Opens Settings'),
    TopBarButton.about => tr('Version, licences and links'),
  };

  static Widget icon(TopBarButton b) => switch (b) {
    TopBarButton.lock => const AppIcon(Icons.lock_outline_rounded),
    TopBarButton.inbox => const AppIcon(Icons.inbox_outlined),
    TopBarButton.privacy => const AppIcon(Icons.visibility_rounded),
    TopBarButton.search => const AppIcon(Icons.search_rounded),
    TopBarButton.settings => const AppIcon(Icons.settings_outlined),
    TopBarButton.about => const BrandMark(size: 22),
  };

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final muted = theme.textTheme.bodySmall?.copyWith(
      color: cs.onSurfaceVariant,
    );
    final stored = ref.watch(topBarButtonsProvider);
    final shown = stored ?? defaultTopBarButtons;
    final rest = [
      for (final b in TopBarButton.values)
        if (!shown.contains(b)) b,
    ];
    final full = shown.length >= kTopBarMaxButtons;
    final settings = ref.watch(settingsProvider).valueOrNull;
    final lockReady = settings != null && hasUnlockCredential(settings);

    Future<void> save(List<TopBarButton> next) =>
        ref.read(dbProvider).setTopBarButtons([for (final b in next) b.name]);

    String? note(TopBarButton b) => b == TopBarButton.lock && !lockReady
        ? tr('Needs an app lock — set one in Settings ▸ Security')
        : null;

    return Scaffold(
      appBar: AppTopBar(
        title: const Tr('Customize top bar'),
        actions: [
          if (stored != null)
            TextButton(
              key: const ValueKey('top-bar-reset'),
              onPressed: () => ref.read(dbProvider).setTopBarButtons(null),
              child: const Tr('Reset'),
            ),
        ],
      ),
      body: ListView(
        // Explicit padding drops ListView's nav-bar inset; re-add it (#137).
        padding: EdgeInsets.fromLTRB(
          20,
          4,
          20,
          32 + MediaQuery.of(context).padding.bottom,
        ),
        children: [
          Text(
            tr(
              'Pick up to {0} buttons for the top bar. They show on every '
              'tab, after that tab\'s own buttons.',
              [kTopBarMaxButtons],
            ),
            style: muted?.copyWith(height: 1.5),
          ),
          const SizedBox(height: 16),
          _Preview(shown: shown),
          const SizedBox(height: 20),
          Text(
            tr('In the top bar'),
            style: theme.textTheme.titleSmall?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 8),
          AppCard(
            child: shown.isEmpty
                ? Padding(
                    padding: const EdgeInsets.all(16),
                    child: Tr(
                      'No buttons — the top bar keeps only the tab\'s own.',
                      style: muted,
                    ),
                  )
                : ReorderableListView(
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    buildDefaultDragHandles: false,
                    onReorder: (from, to) {
                      final next = [...shown];
                      final b = next.removeAt(from);
                      next.insert(to > from ? to - 1 : to, b);
                      save(next);
                    },
                    children: [
                      for (var i = 0; i < shown.length; i++)
                        AppListTile(
                          key: ValueKey('top-bar-shown-${shown[i].name}'),
                          leading: icon(shown[i]),
                          title: Text(label(shown[i])),
                          subtitle: Text(
                            note(shown[i]) ?? _what(shown[i]),
                            style: muted?.copyWith(
                              color: note(shown[i]) != null ? cs.error : null,
                            ),
                          ),
                          trailing: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              IconButton(
                                key: ValueKey(
                                  'top-bar-remove-${shown[i].name}',
                                ),
                                tooltip: tr('Remove'),
                                icon: const AppIcon(
                                  Icons.remove_circle_outline_rounded,
                                ),
                                onPressed: () => save([
                                  for (final b in shown)
                                    if (b != shown[i]) b,
                                ]),
                              ),
                              ReorderableDragStartListener(
                                index: i,
                                child: const Padding(
                                  padding: EdgeInsets.all(8),
                                  child: AppIcon(Icons.drag_handle_rounded),
                                ),
                              ),
                            ],
                          ),
                        ),
                    ],
                  ),
          ),
          if (rest.isNotEmpty) ...[
            const SizedBox(height: 20),
            Text(
              full
                  ? tr('Full — remove one to add another')
                  : tr('Add to the top bar'),
              style: theme.textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 8),
            AppCard(
              child: Column(
                children: [
                  for (final b in rest)
                    AppListTile(
                      key: ValueKey('top-bar-add-${b.name}'),
                      enabled: !full,
                      leading: icon(b),
                      title: Text(label(b)),
                      subtitle: Text(
                        note(b) ?? _what(b),
                        style: muted?.copyWith(
                          color: note(b) != null ? cs.error : null,
                        ),
                      ),
                      trailing: AppIcon(
                        Icons.add_circle_outline_rounded,
                        color: full ? cs.outline : cs.primary,
                      ),
                      onTap: full ? null : () => save([...shown, b]),
                    ),
                ],
              ),
            ),
          ],
          if (!lockReady) ...[
            const SizedBox(height: 12),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: () => context.push('/more/settings/security'),
                icon: const AppIcon(Icons.shield_outlined, size: 18),
                label: const Tr('Set an app lock'),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// How the bar's right end will look — the buttons, in order.
class _Preview extends StatelessWidget {
  const _Preview({required this.shown});

  final List<TopBarButton> shown;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Container(
      key: const ValueKey('top-bar-preview'),
      height: 56,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      decoration: BoxDecoration(
        color: cs.surfaceContainerHighest.withValues(alpha: 0.5),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: cs.outlineVariant),
      ),
      child: Row(
        children: [
          Expanded(
            child: Text(
              tr('Dashboard'),
              style: Theme.of(context).textTheme.titleMedium,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          for (final b in shown)
            Padding(
              padding: const EdgeInsets.only(left: 6),
              child: Container(
                width: 38,
                height: 38,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: cs.secondaryContainer,
                  shape: BoxShape.circle,
                ),
                child: IconTheme.merge(
                  data: IconThemeData(color: cs.onSecondaryContainer, size: 20),
                  child: TopBarSettingsScreen.icon(b),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
