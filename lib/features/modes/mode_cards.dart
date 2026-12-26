import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/money.dart';
import '../../core/theme/app_colors.dart';
import '../../core/widgets/app_surfaces.dart';
import '../../core/widgets/money_text.dart';
import '../../data/database.dart';
import '../../data/mode_providers.dart';
import '../../data/tables.dart';
import '../persons/person_avatar.dart';
import 'mode_detail_screen.dart' show modeSpentLabel;
import 'mode_widgets.dart';
import '../../core/l10n/l10n.dart';

/// A trip or event as a big card (GitHub #251): its colour across the top
/// with its icon, name and dates, then what it came to against its budget
/// and who's on it. Tap for its page; the switch turns it ON or off.
class ModeBigCard extends ConsumerWidget {
  const ModeBigCard({required this.mode, super.key});

  final ModeRow mode;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final color = Color(mode.colorValue);
    final b = ref.watch(modeBudgetProvider(mode.id));
    final people = ref.watch(modePeopleProvider(mode.id));
    final group = ref.watch(modeGroupViewProvider(mode.id));
    final count = ref.watch(modeSummaryProvider(mode.id)).count;
    final budget = b.budget;
    final used = budget == null || budget.isZero
        ? null
        : (b.spent.paise / budget.paise).clamp(0.0, 1.0);
    final over = budget != null && b.spent.paise > budget.paise;

    return AppCard(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => context.push('/mode/${mode.id}'),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _Cover(
              mode: mode,
              height: 92,
              trailing: ModeSwitch(mode, color: Colors.white),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Tr(
                              'You spent',
                              style: theme.textTheme.labelSmall?.copyWith(
                                color: cs.onSurfaceVariant,
                              ),
                            ),
                            FittedBox(
                              fit: BoxFit.scaleDown,
                              alignment: Alignment.centerLeft,
                              child: MoneyText(
                                b.spent,
                                color: b.spent.isZero
                                    ? null
                                    : AppColors.expense,
                                style: theme.textTheme.headlineSmall?.copyWith(
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (people.isNotEmpty)
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            Tr(
                              'All of you',
                              style: theme.textTheme.labelSmall?.copyWith(
                                color: cs.onSurfaceVariant,
                              ),
                            ),
                            MoneyText(
                              group.total,
                              style: theme.textTheme.titleMedium?.copyWith(
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                    ],
                  ),
                  if (used != null && budget != null) ...[
                    const SizedBox(height: 10),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(4),
                      child: LinearProgressIndicator(
                        value: used,
                        minHeight: 6,
                        color: over ? AppColors.expense : color,
                        backgroundColor: cs.surfaceContainerHighest,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      over
                          ? tr('{0} over the {1} budget', [
                              MoneyFormat.symbol(b.spent - budget),
                              MoneyFormat.symbol(budget),
                            ])
                          : tr('{0} left of {1}', [
                              MoneyFormat.symbol(budget - b.spent),
                              MoneyFormat.symbol(budget),
                            ]),
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: over ? AppColors.expense : cs.onSurfaceVariant,
                      ),
                    ),
                  ],
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      if (people.isNotEmpty) ...[
                        ModePeopleStack(people: people),
                        const SizedBox(width: 8),
                      ],
                      Expanded(
                        child: Text(
                          [
                            if (people.isNotEmpty)
                              plural(
                                people.length + 1,
                                '1 person',
                                '{0} people',
                              ),
                            plural(count, '1 transaction', '{0} transactions'),
                          ].join(' · '),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: cs.onSurfaceVariant,
                          ),
                        ),
                      ),
                      if (canCompleteMode(mode, DateTime.now()))
                        TextButton.icon(
                          onPressed: () =>
                              completeModeWithConfirm(context, ref, mode),
                          icon: const AppIcon(Icons.check_rounded, size: 18),
                          label: const Tr('Complete'),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// A trip or event as a small square, two to a row.
class ModeGridCard extends ConsumerWidget {
  const ModeGridCard({required this.mode, super.key});

  final ModeRow mode;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final spent = ref.watch(modeSummaryProvider(mode.id)).spent;
    final people = ref.watch(modePeopleProvider(mode.id));
    return AppCard(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => context.push('/mode/${mode.id}'),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _Cover(
              mode: mode,
              height: 64,
              compact: true,
              trailing: canCompleteMode(mode, DateTime.now())
                  ? IconButton(
                      tooltip: tr('Complete'),
                      visualDensity: VisualDensity.compact,
                      icon: const AppIcon(
                        Icons.check_circle_outline_rounded,
                        color: Colors.white,
                      ),
                      onPressed: () =>
                          completeModeWithConfirm(context, ref, mode),
                    )
                  : null,
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    modeSpentLabel(spent),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                      color: spent.isZero ? null : AppColors.expense,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    people.isEmpty
                        ? modeStatusLine(mode, DateTime.now())
                        : plural(people.length + 1, '1 person', '{0} people'),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: cs.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The colour band across the top of a card: icon, name, dates.
class _Cover extends StatelessWidget {
  const _Cover({
    required this.mode,
    required this.height,
    this.trailing,
    this.compact = false,
  });

  final ModeRow mode;
  final double height;
  final Widget? trailing;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = Color(mode.colorValue);
    final hsl = HSLColor.fromColor(color);
    final deep = hsl
        .withLightness((hsl.lightness - 0.18).clamp(0.0, 1.0))
        .toColor();
    final on = mode.status == ModeStatus.active;
    return Container(
      height: height,
      padding: EdgeInsets.fromLTRB(compact ? 12 : 16, 0, compact ? 8 : 8, 0),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [color, deep],
        ),
      ),
      child: Stack(
        children: [
          Positioned(
            right: compact ? -6 : 40,
            bottom: compact ? -12 : -18,
            child: Opacity(
              opacity: 0.18,
              child: KeyIcon(
                mode.iconKey,
                color: Colors.white,
                size: compact ? 64 : 96,
              ),
            ),
          ),
          Row(
            children: [
              Container(
                width: compact ? 32 : 44,
                height: compact ? 32 : 44,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.22),
                  shape: BoxShape.circle,
                ),
                child: KeyIcon(
                  mode.iconKey,
                  color: Colors.white,
                  size: compact ? 18 : 24,
                ),
              ),
              SizedBox(width: compact ? 8 : 12),
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      mode.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style:
                          (compact
                                  ? theme.textTheme.titleSmall
                                  : theme.textTheme.titleLarge)
                              ?.copyWith(
                                color: Colors.white,
                                fontWeight: FontWeight.w700,
                              ),
                    ),
                    const SizedBox(height: 2),
                    Row(
                      children: [
                        if (on) ...[
                          Container(
                            width: 7,
                            height: 7,
                            decoration: const BoxDecoration(
                              color: Colors.white,
                              shape: BoxShape.circle,
                            ),
                          ),
                          const SizedBox(width: 5),
                        ],
                        Expanded(
                          child: Text(
                            compact
                                ? (modeDateRange(mode) ??
                                      modeStatusLine(mode, DateTime.now()))
                                : modeStatusLine(mode, DateTime.now()),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: Colors.white.withValues(alpha: 0.88),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              ?trailing,
            ],
          ),
        ],
      ),
    );
  }
}

/// Up to four of a trip's people as overlapping circles, then "+n".
class ModePeopleStack extends StatelessWidget {
  const ModePeopleStack({required this.people, super.key});

  final List<PersonRow> people;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    const r = 12.0;
    final shown = people.take(4).toList();
    final extra = people.length - shown.length;
    final count = shown.length + (extra > 0 ? 1 : 0);
    return SizedBox(
      width: r * 2 + (count - 1) * r * 1.3,
      height: r * 2,
      child: Stack(
        children: [
          for (final (i, p) in shown.indexed)
            Positioned(
              left: i * r * 1.3,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(color: cs.surface, width: 1.5),
                ),
                child: PersonAvatar(
                  name: p.name,
                  photoPath: p.photoPath,
                  radius: r - 1.5,
                  glow: false,
                ),
              ),
            ),
          if (extra > 0)
            Positioned(
              left: shown.length * r * 1.3,
              child: CircleAvatar(
                radius: r,
                backgroundColor: cs.surfaceContainerHighest,
                child: Text(
                  '+$extra',
                  style: Theme.of(context).textTheme.labelSmall,
                ),
              ),
            ),
        ],
      ),
    );
  }
}
