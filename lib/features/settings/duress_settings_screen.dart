import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/platform/platform_features.dart';
import '../../core/widgets/app_surfaces.dart';
import '../../data/duress_db.dart';
import '../../data/providers.dart';
import '../../data/tables.dart' show DuressAction;
import 'settings_common.dart';
import '../../core/l10n/l10n.dart';

/// The duress PIN (GitHub #245): a second PIN for when someone forces you
/// to unlock XPENC. Typed on the lock screen in place of the real one, it
/// unlocks exactly as the real one does — and then does what's picked here.
class DuressSettingsScreen extends ConsumerWidget {
  const DuressSettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final subtitleStyle = theme.textTheme.bodySmall?.copyWith(
      color: cs.onSurfaceVariant,
    );
    final hasPasscode = ref.watch(hasPasscodeProvider);
    final pinOn = ref.watch(pinUnlockEnabledProvider);
    final hasDuressPin = ref.watch(hasDuressPinProvider);
    final action = ref.watch(duressActionProvider);
    final biometric = ref.watch(biometricEnabledProvider);
    final encrypts = ref.watch(_encryptsBackupsProvider).valueOrNull;

    final actions = [
      DuressAction.decoy,
      DuressAction.wipe,
      // Nowhere to keep an encryption key on the web, so no backup to make.
      if (!PlatformFeatures.isWeb) DuressAction.backupWipe,
    ];

    Widget warning(String text, {Widget? action}) => Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 1),
            child: AppIcon(
              Icons.info_outline_rounded,
              size: 18,
              color: cs.error,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(text, style: theme.textTheme.bodySmall),
                ?action,
              ],
            ),
          ),
        ],
      ),
    );

    return Scaffold(
      appBar: AppTopBar(title: const Tr('Duress PIN')),
      body: ListView(
        padding: EdgeInsets.fromLTRB(
          20,
          4,
          20,
          32 + MediaQuery.of(context).padding.bottom,
        ),
        children: [
          const SizedBox(height: 8),
          AppCard(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Tr(
                'If someone forces you to unlock XPENC, type your duress PIN '
                'instead of your PIN. XPENC opens just as it always does — '
                'and does what you pick below.',
                style: theme.textTheme.bodyMedium,
              ),
            ),
          ),

          if (!hasPasscode) ...[
            const SizedBox(height: 16),
            AppCard(
              child: AppListTile(
                contentPadding: const EdgeInsets.symmetric(horizontal: 16),
                leading: const AppIcon(Icons.pin_outlined),
                title: const Tr('Set up a PIN first'),
                subtitle: Tr(
                  'The duress PIN is typed where your PIN is.',
                  style: subtitleStyle,
                ),
                trailing: AppIcon(
                  Icons.chevron_right_rounded,
                  color: cs.onSurfaceVariant,
                ),
                onTap: () => context.push('/more/settings/passcode'),
              ),
            ),
          ] else ...[
            settingsSectionLabel(context, tr('What it does')),
            AppCard(
              child: Column(
                children: [
                  for (final (i, a) in actions.indexed) ...[
                    if (i > 0) const Divider(height: 1, indent: 60),
                    AppListTile(
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 16,
                      ),
                      leading: AppIcon(switch (a) {
                        DuressAction.decoy => Icons.theater_comedy_outlined,
                        DuressAction.wipe => Icons.delete_forever_outlined,
                        DuressAction.backupWipe => Icons.cloud_done_outlined,
                      }),
                      title: Text(switch (a) {
                        DuressAction.decoy => tr('Open a decoy'),
                        DuressAction.wipe => tr('Erase XPENC'),
                        DuressAction.backupWipe => tr('Back up, then erase'),
                      }),
                      subtitle: Text(switch (a) {
                        DuressAction.decoy => tr(
                          'A second, separate XPENC filled with made-up '
                          'spending. It works like the real one; your real '
                          'data stays hidden and untouched.',
                        ),
                        DuressAction.wipe => tr(
                          'Erases every account, entry and setting on this '
                          'phone, and the backup encryption keys. XPENC opens '
                          'as if just installed.',
                        ),
                        DuressAction.backupWipe => tr(
                          'Saves an encrypted backup to your backup folder, '
                          'checks it, then erases as above. Restore it later '
                          'with your backup password.',
                        ),
                      }, style: subtitleStyle),
                      trailing: a == action
                          ? AppIcon(Icons.check_rounded, color: cs.primary)
                          : null,
                      onTap: () => ref.read(dbProvider).setDuressAction(a),
                    ),
                  ],
                ],
              ),
            ),
            if (action == DuressAction.backupWipe && encrypts == false)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: AppCard(
                  child: Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: warning(
                      tr(
                        "Backup encryption is off, so no backup would be "
                        "made — XPENC would only be erased. A plain backup "
                        "would leave your data readable.",
                      ),
                      action: Align(
                        alignment: AlignmentDirectional.centerStart,
                        child: TextButton(
                          onPressed: () => context.push('/more/backup'),
                          child: const Tr('Turn on backup encryption'),
                        ),
                      ),
                    ),
                  ),
                ),
              ),

            settingsSectionLabel(context, tr('Duress PIN')),
            AppCard(
              child: Column(
                children: [
                  if (!hasDuressPin)
                    AppListTile(
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 16,
                      ),
                      leading: const AppIcon(Icons.shield_outlined),
                      title: const Tr('Set duress PIN'),
                      subtitle: Tr(
                        'As long as your PIN, and different from it',
                        style: subtitleStyle,
                      ),
                      trailing: AppIcon(
                        Icons.chevron_right_rounded,
                        color: cs.onSurfaceVariant,
                      ),
                      onTap: () =>
                          context.push('/more/settings/passcode?duress=true'),
                    )
                  else ...[
                    AppListTile(
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 16,
                      ),
                      leading: const AppIcon(Icons.password_rounded),
                      title: const Tr('Change duress PIN'),
                      trailing: AppIcon(
                        Icons.chevron_right_rounded,
                        color: cs.onSurfaceVariant,
                      ),
                      onTap: () =>
                          context.push('/more/settings/passcode?duress=true'),
                    ),
                    const Divider(height: 1, indent: 60),
                    AppListTile(
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 16,
                      ),
                      leading: AppIcon(Icons.shield_outlined, color: cs.error),
                      title: Tr(
                        'Turn off duress PIN',
                        style: TextStyle(color: cs.error),
                      ),
                      onTap: () => context.push(
                        '/more/settings/passcode?duress=true&remove=true',
                      ),
                    ),
                  ],
                ],
              ),
            ),

            // Never offered inside the decoy itself — it would throw away
            // the very ledger on screen.
            if (action == DuressAction.decoy &&
                hasDuressPin &&
                !ref.watch(decoyActiveProvider)) ...[
              settingsSectionLabel(context, tr('Decoy')),
              AppCard(
                child: Column(
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
                      child: Tr(
                        'To make the decoy your own, unlock with the duress '
                        'PIN and use it as normal — add, change or delete '
                        'anything. It adds made-up spending for the days it '
                        "wasn't opened, so it never looks abandoned. Lock "
                        'and type your real PIN to come back.',
                        style: subtitleStyle,
                      ),
                    ),
                    AppListTile(
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 16,
                      ),
                      leading: const AppIcon(Icons.restart_alt_rounded),
                      title: const Tr('Start the decoy over'),
                      subtitle: Tr(
                        'Throws away the decoy and makes a new one next time',
                        style: subtitleStyle,
                      ),
                      onTap: () => _resetDecoy(context, ref),
                    ),
                  ],
                ),
              ),
            ],

            if (!pinOn || biometric || action != DuressAction.decoy) ...[
              settingsSectionLabel(context, tr('Good to know')),
              AppCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const SizedBox(height: 12),
                    if (!pinOn)
                      warning(
                        tr(
                          'PIN unlock is off, so the lock screen has no PIN '
                          'pad to type the duress PIN on. Turn PIN unlock '
                          'on for it to work.',
                        ),
                      ),
                    if (biometric)
                      warning(
                        tr(
                          'Fingerprint or face unlock opens your real data. '
                          'Someone forcing you could make you use it — '
                          'consider turning it off.',
                        ),
                      ),
                    if (action != DuressAction.decoy)
                      warning(
                        tr(
                          'Backups already in your backup folder are not '
                          'erased. Keep backup encryption on so they stay '
                          'unreadable without your password.',
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ],
        ],
      ),
    );
  }

  Future<void> _resetDecoy(BuildContext context, WidgetRef ref) async {
    final confirmed = await showAppDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Tr('Start the decoy over?'),
        content: const Tr(
          'Everything in the decoy goes, including anything you changed. A '
          'new one is made the next time the duress PIN is used. Your real '
          'data is not touched.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Tr('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Tr('Start over'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    await ref.read(decoyDbProvider).resetDecoy();
    if (!context.mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(const SnackBar(content: Tr('Decoy cleared')));
  }
}

final _encryptsBackupsProvider = FutureProvider.autoDispose<bool>(
  (ref) => ref.watch(backupServiceProvider).encryptsBackups(),
);
