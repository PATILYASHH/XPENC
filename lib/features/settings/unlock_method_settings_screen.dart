import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/widgets/app_surfaces.dart';
import '../../data/providers.dart';
import '../../data/tables.dart' show UnlockMethod;
import '../security/key_file_setup_screen.dart' show verifyKeyFile;
import 'master_phrase_attempts_sheet.dart';
import 'security_privacy_settings_screen.dart' show toggleUnlockMethod;
import 'settings_common.dart';
import '../../core/l10n/l10n.dart';

/// One unlock method's own page (GitHub #245), opened from Security &
/// Privacy once it's set up: whether it unlocks the app, and changing or
/// removing it. Keeps the main list to one row per method.
class UnlockMethodSettingsScreen extends ConsumerWidget {
  const UnlockMethodSettingsScreen({required this.method, super.key});

  final UnlockMethod method;

  /// `pin`, `phrase`, `totp` or `key-file` — the route's last segment.
  static UnlockMethod? fromPath(String? name) => switch (name) {
    'pin' => UnlockMethod.pin,
    'phrase' => UnlockMethod.masterPhrase,
    'totp' => UnlockMethod.totp,
    'key-file' => UnlockMethod.keyFile,
    _ => null,
  };

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final subtitleStyle = theme.textTheme.bodySmall?.copyWith(
      color: cs.onSurfaceVariant,
    );
    Widget chevron() =>
        AppIcon(Icons.chevron_right_rounded, color: cs.onSurfaceVariant);

    final (title, configured, on) = switch (method) {
      UnlockMethod.pin => (
        'PIN',
        ref.watch(hasPasscodeProvider),
        ref.watch(pinUnlockEnabledProvider),
      ),
      UnlockMethod.masterPhrase => (
        tr('Recovery phrase'),
        ref.watch(hasMasterPhraseProvider),
        ref.watch(masterPhraseUnlockEnabledProvider),
      ),
      UnlockMethod.totp => (
        tr('Authenticator app'),
        ref.watch(hasTotpProvider),
        ref.watch(totpUnlockEnabledProvider),
      ),
      UnlockMethod.keyFile => (
        tr('Key file'),
        ref.watch(hasKeyFileProvider),
        ref.watch(keyFileUnlockEnabledProvider),
      ),
    };

    // Removed from here: nothing left to show.
    // (Only once settings have loaded — before that, everything reads as
    // not set up.)
    if (!configured && ref.watch(settingsProvider).hasValue) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (context.mounted) Navigator.of(context).maybePop();
      });
    }

    final about = switch (method) {
      UnlockMethod.pin => tr(
        'Turned off, your PIN is kept for when you turn it back on. '
        'Fingerprint or face unlock and the duress PIN both need it on.',
      ),
      UnlockMethod.masterPhrase => tr(
        'Your recovery phrase is also asked for after too many wrong '
        'attempts at any other method — even with this switch off.',
      ),
      UnlockMethod.totp => tr(
        'A 6-digit code from your authenticator app unlocks XPENC.',
      ),
      UnlockMethod.keyFile => tr(
        'Choosing your key file on the lock screen unlocks XPENC — nothing '
        'to type, so nothing for a keylogger to see. XPENC reads the '
        "file's exact bytes: don't open and save it in an editor.",
      ),
    };

    return Scaffold(
      appBar: AppTopBar(title: Text(title)),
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
            child: Column(
              children: [
                AppSwitchListTile(
                  contentPadding: const EdgeInsets.symmetric(horizontal: 16),
                  secondary: const AppIcon(Icons.lock_open_rounded),
                  title: Text(tr('Unlock with {0}', [title])),
                  value: configured && on,
                  onChanged: (v) => toggleUnlockMethod(context, ref, method, v),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                  child: Text(about, style: subtitleStyle),
                ),
              ],
            ),
          ),
          settingsSectionLabel(context, tr('Manage')),
          AppCard(
            child: Column(
              children: [
                ...switch (method) {
                  UnlockMethod.pin => [
                    AppListTile(
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 16,
                      ),
                      leading: const AppIcon(Icons.password_rounded),
                      title: const Tr('Change PIN'),
                      trailing: chevron(),
                      onTap: () => context.push('/more/settings/passcode'),
                    ),
                    const Divider(height: 1, indent: 60),
                    _danger(
                      context,
                      icon: Icons.lock_open_outlined,
                      label: tr('Remove PIN'),
                      onTap: () =>
                          context.push('/more/settings/passcode?remove=true'),
                    ),
                  ],
                  UnlockMethod.masterPhrase => [
                    AppListTile(
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 16,
                      ),
                      leading: const AppIcon(Icons.pin_outlined),
                      title: const Tr('Ask for it after'),
                      subtitle: Tr(
                        'This many wrong attempts at any method',
                        style: subtitleStyle,
                      ),
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            MasterPhraseAttemptsSheet.label(
                              ref.watch(masterPhraseAttemptThresholdProvider),
                            ),
                            style: settingsTrailingStyle(context),
                          ),
                          const SizedBox(width: 4),
                          chevron(),
                        ],
                      ),
                      onTap: () => MasterPhraseAttemptsSheet.show(context),
                    ),
                    const Divider(height: 1, indent: 60),
                    _danger(
                      context,
                      icon: Icons.key_off_outlined,
                      label: tr('Turn off recovery phrase'),
                      onTap: () =>
                          context.push('/more/settings/master-phrase/disable'),
                    ),
                  ],
                  UnlockMethod.totp => [
                    _danger(
                      context,
                      icon: Icons.qr_code_2_rounded,
                      label: tr('Turn off authenticator app'),
                      onTap: () => context.push('/more/settings/totp/disable'),
                    ),
                  ],
                  UnlockMethod.keyFile => [
                    AppListTile(
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 16,
                      ),
                      leading: const AppIcon(Icons.fact_check_outlined),
                      title: const Tr('Verify a key file'),
                      subtitle: Tr(
                        'Check a copy or a re-made file. Never counts as a '
                        'wrong attempt.',
                        style: subtitleStyle,
                      ),
                      trailing: chevron(),
                      onTap: () => verifyKeyFile(context, ref),
                    ),
                    const Divider(height: 1, indent: 60),
                    AppListTile(
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 16,
                      ),
                      leading: const AppIcon(Icons.swap_horiz_rounded),
                      title: const Tr('Replace key file'),
                      trailing: chevron(),
                      onTap: () =>
                          context.push('/more/settings/key-file/setup'),
                    ),
                    const Divider(height: 1, indent: 60),
                    _danger(
                      context,
                      icon: Icons.key_off_outlined,
                      label: tr('Turn off key file'),
                      onTap: () => _removeKeyFile(context, ref),
                    ),
                  ],
                },
              ],
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _removeKeyFile(BuildContext context, WidgetRef ref) async {
    final confirmed = await showAppDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Tr('Turn off key file?'),
        content: const Tr(
          'XPENC forgets this key file. The file itself stays where it is; '
          'delete it yourself if you no longer need it.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Tr('Cancel'),
          ),
          TextButton(
            style: TextButton.styleFrom(
              foregroundColor: Theme.of(dialogContext).colorScheme.error,
            ),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Tr('Turn off'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    await ref.read(dbProvider).clearKeyFile();
  }

  Widget _danger(
    BuildContext context, {
    required IconData icon,
    required String label,
    required VoidCallback onTap,
  }) {
    final error = Theme.of(context).colorScheme.error;
    return AppListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 16),
      leading: AppIcon(icon, color: error),
      title: Text(label, style: TextStyle(color: error)),
      onTap: onTap,
    );
  }
}
