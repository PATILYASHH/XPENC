import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/security/key_file.dart';
import '../../core/widgets/app_surfaces.dart';
import '../../data/providers.dart';
import '../../data/tables.dart' show UnlockMethod;
import '../settings/settings_common.dart';
import 'key_file_io.dart';
import 'lock_screen.dart' show keyFileCheckMessage;
import '../../core/l10n/l10n.dart';

/// Setting up (or replacing) the key file (GitHub #242): XPENC makes a new
/// one, or any file the user already has becomes the key.
class KeyFileSetupScreen extends ConsumerStatefulWidget {
  const KeyFileSetupScreen({super.key});

  @override
  ConsumerState<KeyFileSetupScreen> createState() => _KeyFileSetupScreenState();
}

class _KeyFileSetupScreenState extends ConsumerState<KeyFileSetupScreen> {
  bool _busy = false;
  String? _error;

  /// A file XPENC just made and saved: its text, for the backup card.
  String? _madeText;
  bool _showText = false;

  Future<void> _create() async {
    final bytes = KeyFile.generate();
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      if (!await KeyFileIo.save(bytes)) {
        if (mounted) setState(() => _busy = false);
        return;
      }
      if (!await _enroll(bytes)) return;
      if (mounted) {
        setState(() {
          _busy = false;
          _madeText = utf8.decode(bytes);
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = tr("Couldn't save the key file: {0}", [e]);
        });
      }
    }
  }

  Future<void> _useExisting() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final bytes = await KeyFileIo.pick();
      if (bytes == null) {
        if (mounted) setState(() => _busy = false);
        return;
      }
      if (bytes.isEmpty) {
        if (mounted) {
          setState(() {
            _busy = false;
            _error = keyFileCheckMessage(KeyFileCheck.unusable);
          });
        }
        return;
      }
      if (!await _enroll(bytes)) return;
      if (!mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          const SnackBar(content: Tr('Key file set — it now unlocks XPENC')),
        );
      context.pop();
    } catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = tr("Couldn't read the file: {0}", [e]);
        });
      }
    }
  }

  Future<bool> _enroll(Uint8List bytes) async {
    final enrolled = await KeyFileIo.enroll(bytes);
    final ok = await ref
        .read(dbProvider)
        .setupKeyFile(verifier: enrolled.verifier, salt: enrolled.salt);
    if (!ok && mounted) {
      setState(() {
        _busy = false;
        _error = tr('Set up another way to unlock first.');
      });
    }
    return ok;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final subtitleStyle = theme.textTheme.bodySmall?.copyWith(
      color: cs.onSurfaceVariant,
    );
    // Only beside another way in (see `AppDatabase.canSetUpKeyFile`).
    final otherWayIn = ref
        .watch(readyUnlockMethodsProvider)
        .any((m) => m != UnlockMethod.keyFile);
    final made = _madeText;

    return Scaffold(
      appBar: AppTopBar(title: const Tr('Key file')),
      body: ListView(
        padding: EdgeInsets.fromLTRB(
          20,
          12,
          20,
          32 + MediaQuery.of(context).padding.bottom,
        ),
        children: [
          AppCard(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Tr(
                'Unlock XPENC by choosing a file instead of typing — nothing '
                'for a keylogger to see. Keep the file somewhere only you '
                'can reach, and keep your other unlock method: it still '
                'works if the file is ever lost.',
                style: theme.textTheme.bodyMedium,
              ),
            ),
          ),
          if (made != null) ...[
            settingsSectionLabel(context, tr('Back it up')),
            AppCard(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      tr(
                        'Key file saved as "{0}", with no extension on '
                        'purpose. Its whole content is the text below. Keep '
                        'it in your password manager: saving exactly this '
                        'text as a file — no newline at the end — makes the '
                        'key file again.',
                        [KeyFile.suggestedName],
                      ),
                      style: subtitleStyle,
                    ),
                    const SizedBox(height: 12),
                    SelectableText(
                      _showText ? made : '•' * 24,
                      style: theme.textTheme.bodySmall?.copyWith(
                        fontFamily: 'monospace',
                      ),
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        TextButton(
                          onPressed: () =>
                              setState(() => _showText = !_showText),
                          child: Text(_showText ? tr('Hide') : tr('Show')),
                        ),
                        TextButton(
                          onPressed: () async {
                            await Clipboard.setData(ClipboardData(text: made));
                            if (!context.mounted) return;
                            ScaffoldMessenger.of(context)
                              ..hideCurrentSnackBar()
                              ..showSnackBar(
                                const SnackBar(
                                  content: Tr('Key file text copied'),
                                ),
                              );
                          },
                          child: const Tr('Copy text'),
                        ),
                        const Spacer(),
                        FilledButton(
                          onPressed: () => context.pop(),
                          child: const Tr('Done'),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ] else if (!otherWayIn) ...[
            const SizedBox(height: 16),
            AppCard(
              child: AppListTile(
                contentPadding: const EdgeInsets.symmetric(horizontal: 16),
                leading: const AppIcon(Icons.pin_outlined),
                title: const Tr('Set up a PIN first'),
                subtitle: Tr(
                  'A key file only works beside another way in, so a lost '
                  'file never locks you out of your data.',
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
            settingsSectionLabel(context, tr('Choose one')),
            AppCard(
              child: Column(
                children: [
                  AppListTile(
                    contentPadding: const EdgeInsets.symmetric(horizontal: 16),
                    leading: const AppIcon(Icons.add_circle_outline_rounded),
                    title: const Tr('Create a new key file'),
                    subtitle: Tr(
                      '512 random bits, saved wherever you pick',
                      style: subtitleStyle,
                    ),
                    enabled: !_busy,
                    onTap: _create,
                  ),
                  const Divider(height: 1, indent: 60),
                  AppListTile(
                    contentPadding: const EdgeInsets.symmetric(horizontal: 16),
                    leading: const AppIcon(Icons.file_open_outlined),
                    title: const Tr('Use a file you already have'),
                    subtitle: Tr(
                      'Any file that never changes — a KeePass key file, '
                      'say. Its exact bytes are the key.',
                      style: subtitleStyle,
                    ),
                    enabled: !_busy,
                    onTap: _useExisting,
                  ),
                ],
              ),
            ),
            if (_busy)
              const Padding(
                padding: EdgeInsets.only(top: 24),
                child: Center(child: CircularProgressIndicator()),
              ),
          ],
          if (_error != null)
            Padding(
              padding: const EdgeInsets.only(top: 16),
              child: Text(
                _error!,
                textAlign: TextAlign.center,
                style: theme.textTheme.bodySmall?.copyWith(color: cs.error),
              ),
            ),
        ],
      ),
    );
  }
}

/// Settings' "Verify a key file" (GitHub #242): checks a file against the
/// key file and says which of [KeyFileCheck] it is — never counted as a
/// wrong attempt, never locks anything.
Future<void> verifyKeyFile(BuildContext context, WidgetRef ref) async {
  final Uint8List? bytes;
  try {
    bytes = await KeyFileIo.pick();
  } catch (_) {
    return;
  }
  if (bytes == null || !context.mounted) return;
  final settings = await ref.read(dbProvider).getSettings();
  final result = await KeyFileIo.check(settings, bytes);
  if (!context.mounted) return;
  final cs = Theme.of(context).colorScheme;
  await showAppDialog<void>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      icon: AppIcon(
        result == KeyFileCheck.valid
            ? Icons.check_circle_outline_rounded
            : Icons.error_outline_rounded,
        color: result == KeyFileCheck.valid ? cs.primary : cs.error,
      ),
      title: Text(switch (result) {
        KeyFileCheck.valid => tr('This is your key file'),
        KeyFileCheck.formattingDrift => tr('Your key, but changed'),
        KeyFileCheck.wrong => tr('Not your key file'),
        KeyFileCheck.unusable => tr("Can't be a key file"),
      }),
      content: Text(keyFileCheckMessage(result) ?? tr('It unlocks XPENC.')),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(dialogContext).pop(),
          child: const Tr('OK'),
        ),
      ],
    ),
  );
}
