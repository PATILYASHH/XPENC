import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/providers.dart';
import '../l10n/l10n.dart';
import 'app_surfaces.dart';

/// A short card at the top of a screen the first time it's opened, saying
/// what the screen is for and the one thing worth trying (GitHub #257).
/// × hides it for good; Settings → General → "Show hints again" brings
/// every hint back.
///
/// [id] is what [AppDatabase.markHintSeen] stores — letters only, and never
/// renamed, or the hint shows again for everyone who'd dismissed it.
class FirstUseHint extends ConsumerWidget {
  const FirstUseHint({
    required this.id,
    required this.icon,
    required this.title,
    required this.body,
    this.padding = EdgeInsets.zero,
    super.key,
  });

  final String id;
  final IconData icon;

  /// Already translated.
  final String title;
  final String body;

  /// Around the card, only when it shows.
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final seen = ref.watch(seenHintsProvider);
    if (seen == null || seen.contains(id)) return const SizedBox.shrink();
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    return Padding(
      padding: padding,
      child: AppCard(
        key: Key('hint-$id'),
        margin: EdgeInsets.zero,
        color: cs.secondaryContainer,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 4, 14),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: AppIcon(icon, color: cs.onSecondaryContainer),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: theme.textTheme.titleSmall?.copyWith(
                        color: cs.onSecondaryContainer,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      body,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: cs.onSecondaryContainer,
                      ),
                    ),
                  ],
                ),
              ),
              IconButton(
                key: Key('hint-$id-close'),
                tooltip: tr('Got it'),
                visualDensity: VisualDensity.compact,
                onPressed: () => ref.read(dbProvider).markHintSeen(id),
                icon: AppIcon(
                  Icons.close_rounded,
                  size: 20,
                  color: cs.onSecondaryContainer,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
