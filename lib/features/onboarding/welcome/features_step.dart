import 'package:flutter/material.dart';

import '../../../core/l10n/l10n.dart';
import '../../../core/widgets/app_surfaces.dart';
import '../../../core/widgets/motion.dart';
import '../../guide/guide_data.dart';
import 'welcome_flow.dart';
import 'welcome_motion.dart';

/// Page 7, the last: everything XPENC does, from the same list the in-app
/// guide shows — a feature added there is on this page too. A tap says what
/// one is for and where to find it.
class FeaturesStep extends StatelessWidget {
  const FeaturesStep({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final width = MediaQuery.sizeOf(context).width;
    final columns = width >= 840
        ? 4
        : width >= 600
        ? 3
        : 2;
    final sections = [
      for (final s in guideSections)
        if (s.shown.isNotEmpty) s,
    ];
    final total = sections.fold(0, (sum, s) => sum + s.shown.length);

    var tile = 0;
    return WelcomePage(
      title: tr("You're all set"),
      subtitle: tr('{0} features are waiting. Tap one to see what it does.', [
        total,
      ]),
      maxWidth: 840,
      children: [
        for (final section in sections) ...[
          Padding(
            padding: const EdgeInsets.only(top: 6, bottom: 12),
            child: Text(
              section.title,
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          for (var i = 0; i < section.shown.length; i += columns)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (var c = 0; c < columns; c++) ...[
                      if (c > 0) const SizedBox(width: 10),
                      Expanded(
                        child: i + c < section.shown.length
                            ? Enter(
                                index: 3 + tile++,
                                from: Offset(c.isEven ? -30 : 30, 40),
                                scale: 0.6,
                                child: _FeatureTile(section.shown[i + c]),
                              )
                            : const SizedBox.shrink(),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          const SizedBox(height: 10),
        ],
      ],
    );
  }
}

class _FeatureTile extends StatelessWidget {
  const _FeatureTile(this.entry);

  final GuideEntry entry;

  void _open(BuildContext context) => showAppSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (context) {
      final theme = Theme.of(context);
      final cs = theme.colorScheme;
      return SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(24, 0, 24, 28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              AppIcon(entry.icon, size: 34, color: cs.secondary),
              const SizedBox(height: 14),
              Text(
                entry.title,
                style: theme.textTheme.headlineSmall?.copyWith(
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 10),
              Text(
                entry.whatItDoes,
                style: theme.textTheme.bodyLarge?.copyWith(height: 1.45),
              ),
              const SizedBox(height: 18),
              Row(
                children: [
                  AppIcon(
                    Icons.place_outlined,
                    size: 20,
                    color: cs.onSurfaceVariant,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      entry.location,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: cs.onSurfaceVariant,
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      );
    },
  );

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    return PressScale(
      child: Material(
        color: welcomeCardColor(context),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: BorderSide(color: cs.outline),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => _open(context),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                AppIcon(entry.icon, size: 26, color: cs.secondary),
                const SizedBox(height: 18),
                Text(
                  entry.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                    height: 1.25,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
