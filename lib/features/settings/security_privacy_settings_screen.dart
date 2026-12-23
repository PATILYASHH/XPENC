import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/platform/platform_features.dart';
import '../../core/widgets/app_surfaces.dart';
import '../../data/providers.dart';
import '../../data/tables.dart' show DuressAction, UnlockMethod;
import 'lock_screen_style_sheet.dart';
import 'pin_timeout_sheet.dart';
import 'settings_common.dart';
import '../../core/l10n/l10n.dart';

/// Security & Privacy (GitHub #245): one short list, in the order people
/// think about it —
///
/// - **App lock**: one row per way in. A method not set up yet opens its
///   setup; one that is opens its own page (on/off, change, remove), so the
///   top level never grows with each method's details. Fingerprint/face is
///   here from the start, and sets up a PIN first when there isn't one.
/// - **When locked**: how soon it locks, and how the pad looks.
/// - **Under pressure**: the duress PIN.
/// - **Privacy**: what's visible once you're in.
class SecurityPrivacySettingsScreen extends ConsumerWidget {
  const SecurityPrivacySettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final trailingStyle = settingsTrailingStyle(context);
    final subtitleStyle = theme.textTheme.bodySmall?.copyWith(
      color: cs.onSurfaceVariant,
    );

    final hasPasscode = ref.watch(hasPasscodeProvider);
    final pinOn = ref.watch(pinUnlockEnabledProvider);
    final pinLength = ref.watch(passcodeLengthProvider);
    final hasMasterPhrase = ref.watch(hasMasterPhraseProvider);
    final phraseOn = ref.watch(masterPhraseUnlockEnabledProvider);
    final hasTotp = ref.watch(hasTotpProvider);
    final totpOn = ref.watch(totpUnlockEnabledProvider);
    final hasKeyFile = ref.watch(hasKeyFileProvider);
    final keyFileOn = ref.watch(keyFileUnlockEnabledProvider);
    final hasUnlockCredential = ref.watch(hasUnlockCredentialProvider);
    final biometricEnabled = ref.watch(biometricEnabledProvider);
    final pinTimeoutMinutes = ref.watch(pinTimeoutMinutesProvider);
    final lockScreenStyle = ref.watch(lockScreenStyleProvider);
    final hasDuressPin = ref.watch(hasDuressPinProvider);
    final duressAction = ref.watch(duressActionProvider);
    final preventScreenshots = ref.watch(preventScreenshotsProvider);
    final screenshotReminderEnabled = ref.watch(
      screenshotReminderEnabledProvider,
    );

    String status(bool configured, bool on) => !configured
        ? tr('Not set up')
        : on
        ? tr('On')
        : tr('Off');

    Widget chevron() =>
        AppIcon(Icons.chevron_right_rounded, color: cs.onSurfaceVariant);

    Widget trailing(String text) => Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(text, style: trailingStyle),
        const SizedBox(width: 4),
        chevron(),
      ],
    );

    return Scaffold(
      appBar: AppTopBar(title: const Tr('Security & Privacy')),
      body: ListView(
        // Explicit padding drops ListView's nav-bar inset; re-add it (#137).
        padding: EdgeInsets.fromLTRB(
          20,
          4,
          20,
          32 + MediaQuery.of(context).padding.bottom,
        ),
        children: [
          settingsSectionLabel(context, tr('App lock')),
          AppCard(
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
                  child: Text(
                    hasUnlockCredential
                        ? tr(
                            'XPENC asks for one of these when it opens. Any '
                            'one that is on unlocks it.',
                          )
                        : tr(
                            'XPENC opens without asking. Set up a way to lock '
                            'it — a PIN is the quickest.',
                          ),
                    style: subtitleStyle,
                  ),
                ),
                AppListTile(
                  contentPadding: const EdgeInsets.symmetric(horizontal: 16),
                  leading: const AppIcon(Icons.pin_outlined),
                  title: const Text('PIN'),
                  subtitle: hasPasscode
                      ? Text(
                          tr('{0} digits', [pinLength]),
                          style: subtitleStyle,
                        )
                      : null,
                  trailing: trailing(status(hasPasscode, pinOn)),
                  onTap: () => context.push(
                    hasPasscode
                        ? '/more/settings/unlock/pin'
                        : '/more/settings/passcode',
                  ),
                ),
                if (PlatformFeatures.biometrics) ...[
                  const Divider(height: 1, indent: 60),
                  AppSwitchListTile(
                    contentPadding: const EdgeInsets.symmetric(horizontal: 16),
                    secondary: const AppIcon(Icons.fingerprint_rounded),
                    title: const Tr('Fingerprint or face'),
                    subtitle: Text(
                      !hasPasscode
                          ? tr(
                              "Sets up a PIN first — it's what you type when "
                              "a fingerprint or face isn't read",
                            )
                          : pinOn
                          ? tr('Instead of typing your PIN')
                          : tr('Works only while PIN unlock is on'),
                      style: subtitleStyle,
                    ),
                    value: hasPasscode && biometricEnabled,
                    onChanged: (v) {
                      if (v && !hasPasscode) {
                        context.push('/more/settings/passcode?biometric=true');
                        return;
                      }
                      ref.read(dbProvider).setBiometricEnabled(v);
                    },
                  ),
                ],
                const Divider(height: 1, indent: 60),
                AppListTile(
                  contentPadding: const EdgeInsets.symmetric(horizontal: 16),
                  leading: const AppIcon(Icons.qr_code_2_rounded),
                  title: const Tr('Authenticator app'),
                  subtitle: hasTotp
                      ? null
                      : Tr(
                          'A 6-digit code from Google Authenticator, Authy '
                          'or similar',
                          style: subtitleStyle,
                        ),
                  trailing: trailing(status(hasTotp, totpOn)),
                  onTap: () => context.push(
                    hasTotp
                        ? '/more/settings/unlock/totp'
                        : '/more/settings/totp/setup',
                  ),
                ),
                const Divider(height: 1, indent: 60),
                AppListTile(
                  contentPadding: const EdgeInsets.symmetric(horizontal: 16),
                  leading: const AppIcon(Icons.vpn_key_outlined),
                  title: const Tr('Key file'),
                  subtitle: hasKeyFile
                      ? null
                      : Tr(
                          'Unlock by choosing a file — nothing to type',
                          style: subtitleStyle,
                        ),
                  trailing: trailing(status(hasKeyFile, keyFileOn)),
                  onTap: () => context.push(
                    hasKeyFile
                        ? '/more/settings/unlock/key-file'
                        : '/more/settings/key-file/setup',
                  ),
                ),
                const Divider(height: 1, indent: 60),
                AppListTile(
                  contentPadding: const EdgeInsets.symmetric(horizontal: 16),
                  leading: const AppIcon(Icons.key_outlined),
                  title: const Tr('Recovery phrase'),
                  subtitle: hasMasterPhrase
                      ? null
                      : Tr(
                          '10 words that get you in if you forget the rest',
                          style: subtitleStyle,
                        ),
                  trailing: trailing(status(hasMasterPhrase, phraseOn)),
                  onTap: () => context.push(
                    hasMasterPhrase
                        ? '/more/settings/unlock/phrase'
                        : '/more/settings/master-phrase/setup',
                  ),
                ),
              ],
            ),
          ),

          if (hasUnlockCredential) ...[
            settingsSectionLabel(context, tr('When locked')),
            AppCard(
              child: Column(
                children: [
                  AppListTile(
                    contentPadding: const EdgeInsets.symmetric(horizontal: 16),
                    leading: const AppIcon(Icons.timer_outlined),
                    title: const Tr('Lock after'),
                    trailing: trailing(
                      PinTimeoutSheet.label(pinTimeoutMinutes),
                    ),
                    onTap: () => PinTimeoutSheet.show(context),
                  ),
                  const Divider(height: 1, indent: 60),
                  AppListTile(
                    contentPadding: const EdgeInsets.symmetric(horizontal: 16),
                    leading: const AppIcon(Icons.dialpad_outlined),
                    title: const Tr('Lock screen style'),
                    trailing: trailing(
                      LockScreenStyleSheet.label(lockScreenStyle),
                    ),
                    onTap: () => LockScreenStyleSheet.show(context),
                  ),
                ],
              ),
            ),
          ],

          settingsSectionLabel(context, tr('Under pressure')),
          AppCard(
            child: AppListTile(
              contentPadding: const EdgeInsets.symmetric(horizontal: 16),
              leading: const AppIcon(Icons.shield_outlined),
              title: const Tr('Duress PIN'),
              subtitle: Text(
                !hasPasscode
                    ? tr('Needs a PIN first')
                    : hasDuressPin
                    ? duressActionLabel(duressAction)
                    : tr(
                        'A second PIN to type if someone forces you to '
                        'unlock XPENC',
                      ),
                style: subtitleStyle,
              ),
              trailing: trailing(hasDuressPin ? tr('On') : tr('Off')),
              onTap: () => context.push('/more/settings/duress'),
            ),
          ),

          if (PlatformFeatures.screenshotBlocking) ...[
            settingsSectionLabel(context, tr('Privacy')),
            AppCard(
              child: Column(
                children: [
                  AppSwitchListTile(
                    contentPadding: const EdgeInsets.symmetric(horizontal: 16),
                    secondary: const AppIcon(Icons.screenshot_outlined),
                    title: const Tr('Block screenshots'),
                    subtitle: Tr(
                      'Hides XPENC from screenshots, screen recording and the '
                      'recent-apps thumbnail',
                      style: subtitleStyle,
                    ),
                    value: preventScreenshots,
                    onChanged: (v) =>
                        ref.read(dbProvider).setPreventScreenshots(v),
                  ),
                  const Divider(height: 1, indent: 60),
                  AppSwitchListTile(
                    contentPadding: const EdgeInsets.symmetric(horizontal: 16),
                    secondary: const AppIcon(Icons.visibility_outlined),
                    title: const Tr('Remind when screenshots are allowed'),
                    subtitle: Tr(
                      'A small tag in the corner whenever "Block screenshots" '
                      "is off — easy to forget it's still off. Off by default, "
                      "so leaving it off on purpose isn't disturbed.",
                      style: subtitleStyle,
                    ),
                    value: screenshotReminderEnabled,
                    onChanged: (v) =>
                        ref.read(dbProvider).setScreenshotReminderEnabled(v),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// What the duress PIN does, in a few words — Security & Privacy's row.
String duressActionLabel(DuressAction action) => switch (action) {
  DuressAction.decoy => tr('Opens a decoy'),
  DuressAction.wipe => tr('Erases XPENC'),
  DuressAction.backupWipe => tr('Backs up, then erases XPENC'),
};

/// Handles an unlock method's on/off switch — independent toggles, OR
/// semantics: any turned-on-and-configured method unlocks the app. Turning
/// off the last remaining ready method is refused by
/// [AppDatabase.setUnlockMethodEnabled] — the toggles alone must never leave
/// the app with no way back in.
Future<void> toggleUnlockMethod(
  BuildContext context,
  WidgetRef ref,
  UnlockMethod method,
  bool turnOn,
) async {
  final ok = await ref.read(dbProvider).setUnlockMethodEnabled(method, turnOn);
  if (!ok && context.mounted) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        const SnackBar(content: Tr('At least one unlock method must stay on')),
      );
  }
}
