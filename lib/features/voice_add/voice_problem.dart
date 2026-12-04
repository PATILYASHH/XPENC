import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/l10n/l10n.dart';
import 'voice_add_controller.dart';

/// What stopped the mic ([VoiceAddState.error]), and the way out of it.
class VoiceProblem extends ConsumerWidget {
  const VoiceProblem({super.key, required this.code});

  final String code;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final controller = ref.read(voiceAddProvider.notifier);
    final message = switch (code) {
      'unsupported' => tr(
        'Voice add needs Android 12 or newer with offline speech '
        'recognition.',
      ),
      'language' => tr("Offline speech for Indian English isn't downloaded."),
      'permission' => tr('Allow the microphone to use voice add.'),
      'no-match' => tr("Didn't catch that — tap the mic to try again."),
      _ => tr("Couldn't listen — tap the mic to try again."),
    };
    final style = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    if (code != 'language') {
      return Text(message, style: style);
    }
    return Row(
      children: [
        Expanded(child: Text(message, style: style)),
        TextButton(
          onPressed: () async {
            final messenger = ScaffoldMessenger.of(context);
            final asked = await controller.downloadLanguage();
            messenger
              ..hideCurrentSnackBar()
              ..showSnackBar(
                SnackBar(
                  content: Text(
                    asked
                        ? tr('Downloading — try voice add again in a minute.')
                        : tr(
                            'Download "English (India)" for offline speech '
                            "in your phone's Settings → Languages.",
                          ),
                  ),
                ),
              );
          },
          child: const Tr('Download'),
        ),
      ],
    );
  }
}
