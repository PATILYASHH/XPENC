import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/branding/app_info.dart';
import '../../core/countries.dart';
import '../../core/icon_packs/icon_pack.dart';
import '../../core/icon_packs/icon_pack_import.dart';
import '../../core/icon_packs/icon_pack_store.dart';
import '../../core/icon_packs/logo_glyph.dart';
import '../../core/icon_packs/logo_library.dart';
import '../../core/l10n/l10n.dart';
import '../../core/platform/platform_features.dart';
import '../../core/widgets/app_surfaces.dart';
import '../../core/widgets/open_link.dart';
import '../../data/providers.dart';

/// Settings → Appearance → Logos (GitHub #244): the logo packs on this
/// phone. A pack — banks, wallets and apps for one country — comes from
/// xpenc.in/icons; opened with XPENC (or imported here) its logos join
/// every account and category icon picker.
class LogoPacksScreen extends ConsumerStatefulWidget {
  const LogoPacksScreen({super.key});

  @override
  ConsumerState<LogoPacksScreen> createState() => _LogoPacksScreenState();
}

class _LogoPacksScreenState extends ConsumerState<LogoPacksScreen> {
  void _say(String message) => ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(message)));

  Future<void> _import() async {
    final result = await importIconPackFile();
    if (mounted && result.message != null) _say(result.message!);
  }

  Future<void> _remove(IconPack pack) async {
    final sure = await showAppDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(tr('Remove the {0} logos?', [pack.name])),
        content: Tr(
          'Accounts and categories wearing one of them show a letter '
          'instead, until you add the pack again.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Tr('Cancel'),
          ),
          FilledButton(
            key: const Key('logo-pack-remove-confirm'),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Tr('Remove'),
          ),
        ],
      ),
    );
    if (sure != true) return;
    try {
      await IconPackStore.remove(pack.id);
    } catch (e) {
      if (mounted) _say(tr("Couldn't remove the pack: {0}", [e]));
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final muted = theme.textTheme.bodySmall?.copyWith(
      color: cs.onSurfaceVariant,
    );
    final country = ref.watch(homeCountryProvider);
    return Scaffold(
      appBar: AppTopBar(title: const Tr('Logos')),
      body: ValueListenableBuilder<int>(
        valueListenable: LogoLibrary.changes,
        builder: (context, _, _) {
          final packs = LogoLibrary.packs;
          final home = LogoLibrary.forCountry(country);
          return ListView(
            padding: EdgeInsets.fromLTRB(
              20,
              4,
              20,
              32 + MediaQuery.of(context).padding.bottom,
            ),
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(4, 4, 4, 16),
                child: Tr(
                  'Give your accounts and categories the real logos of your '
                  'bank, wallet and the apps you pay. Logo packs are made '
                  'for each country, so XPENC stays small.',
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: cs.onSurfaceVariant,
                  ),
                ),
              ),
              if (packs.isNotEmpty) ...[
                AppCard(
                  margin: EdgeInsets.zero,
                  clipBehavior: Clip.antiAlias,
                  child: Column(
                    children: [
                      for (final (i, pack) in packs.indexed) ...[
                        if (i > 0) const Divider(height: 1, indent: 16),
                        _PackTile(pack: pack, onRemove: () => _remove(pack)),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: 16),
              ],
              AppCard(
                margin: EdgeInsets.zero,
                clipBehavior: Clip.antiAlias,
                child: Column(
                  children: [
                    AppListTile(
                      key: const Key('logos-more'),
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 16,
                      ),
                      leading: const AppIcon(Icons.public_rounded),
                      title: Text(
                        packs.isEmpty
                            ? tr('Get logo packs')
                            : tr('More logo packs'),
                      ),
                      subtitle: Text(
                        home == null && countryForCode(country) != null
                            ? tr('Pick {0} on {1}', [
                                countryForCode(country)!.name,
                                'xpenc.in/icons',
                              ])
                            : tr('Download from {0}', ['xpenc.in/icons']),
                        style: muted,
                      ),
                      trailing: AppIcon(
                        Icons.open_in_new_rounded,
                        color: cs.onSurfaceVariant,
                      ),
                      onTap: () => openLink(context, AppInfo.iconsUrl),
                    ),
                    if (IconPackStore.supported)
                      AppListTile(
                        key: const Key('logos-import'),
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 16,
                        ),
                        leading: const AppIcon(Icons.file_open_outlined),
                        title: const Tr('Import logo pack'),
                        subtitle: Tr(
                          'A pack file already on this device',
                          style: muted,
                        ),
                        onTap: _import,
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 8),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4),
                child: Text(
                  [
                    if (PlatformFeatures.shareIntake)
                      tr(
                        'Downloaded a pack? Open it and choose XPENC — its '
                        'logos are added straight away.',
                      ),
                    tr(
                      'To use one, tap an account or category icon and open '
                      'the Logos tab. Logos belong to their owners and are '
                      'shown only to tell your accounts apart.',
                    ),
                  ].join(' '),
                  style: muted,
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _PackTile extends StatelessWidget {
  const _PackTile({required this.pack, required this.onRemove});

  final IconPack pack;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    return Padding(
      key: Key('logo-pack-${pack.id}'),
      padding: const EdgeInsets.fromLTRB(16, 12, 8, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              if (pack.flag.isNotEmpty) ...[
                Text(pack.flag, style: const TextStyle(fontSize: 22)),
                const SizedBox(width: 12),
              ],
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(pack.title, style: theme.textTheme.titleMedium),
                    Text(
                      [
                        tr('{0} logos', [pack.logos.length]),
                        if (pack.updated != null)
                          tr('updated {0}', [pack.updated!]),
                      ].join(' · '),
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: cs.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              IconButton(
                key: Key('logo-pack-remove-${pack.id}'),
                tooltip: tr('Remove'),
                icon: AppIcon(
                  Icons.delete_outline_rounded,
                  color: cs.onSurfaceVariant,
                ),
                onPressed: onRemove,
              ),
            ],
          ),
          const SizedBox(height: 10),
          // A taste of what's inside.
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final l in pack.logos.take(12))
                LogoGlyph(IconPack.keyFor(pack.id, l.id), size: 26),
            ],
          ),
        ],
      ),
    );
  }
}
