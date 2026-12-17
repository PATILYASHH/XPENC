import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/l10n/l10n.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/glass.dart';
import '../../../core/theme/theme_preset.dart';
import '../../../core/widgets/app_surfaces.dart';
import '../../../core/widgets/motion.dart';
import '../../../data/providers.dart';
import 'welcome_flow.dart';
import 'welcome_motion.dart';

/// Page 3: the look. Saved the moment it's tapped, so this page — and every
/// one after it — is already wearing it.
class ThemeStep extends ConsumerWidget {
  const ThemeStep({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final current = ref.watch(themeChoiceProvider);
    final platform = MediaQuery.platformBrightnessOf(context);

    void save(ThemeChoice choice) {
      HapticFeedback.selectionClick();
      final db = ref.read(dbProvider);
      db.setThemeName(choice.storageName);
      // Glass's floating tab bar shows icons only; the others, labels.
      db.setShowBottomNavLabels(choice.style != ThemeStyle.glass);
    }

    return WelcomePage(
      title: tr('Pick your look'),
      subtitle: tr('Tap one to try it on. The whole app changes with it.'),
      children: [
        const SizedBox(height: 10),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final style in ThemeStyle.values) ...[
              if (style.index > 0) const SizedBox(width: 12),
              Expanded(
                child: Enter(
                  index: 3 + style.index,
                  from: const Offset(0, 90),
                  child: _ThemePhone(
                    choice: current.withStyle(style),
                    platform: platform,
                    selected: style == current.style,
                    onTap: () => save(current.withStyle(style)),
                  ),
                ),
              ),
            ],
          ],
        ),
        const SizedBox(height: 14),
        AnimatedSwitcher(
          duration: const Duration(milliseconds: 260),
          child: Text(
            current.style.description,
            key: ValueKey(current.style),
            textAlign: TextAlign.center,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ),
        const SizedBox(height: 20),
        AnimatedSize(
          duration: const Duration(milliseconds: 280),
          curve: Curves.easeOutCubic,
          child: !current.style.supportsModes
              ? const SizedBox(width: double.infinity)
              : SegmentedButton<ThemeMode>(
                  showSelectedIcon: false,
                  segments: const [
                    ButtonSegment(
                      value: ThemeMode.system,
                      icon: AppIcon(Icons.brightness_auto_rounded),
                      label: Tr('System'),
                    ),
                    ButtonSegment(
                      value: ThemeMode.light,
                      icon: AppIcon(Icons.light_mode_rounded),
                      label: Tr('Light'),
                    ),
                    ButtonSegment(
                      value: ThemeMode.dark,
                      icon: AppIcon(Icons.dark_mode_rounded),
                      label: Tr('Dark'),
                    ),
                  ],
                  selected: {current.mode},
                  onSelectionChanged: (s) => save(current.withMode(s.first)),
                ),
        ),
      ],
    );
  }
}

/// A small phone showing the Dashboard in one theme's own colours, corners
/// and outlines. The one picked stands taller than the rest.
class _ThemePhone extends StatelessWidget {
  const _ThemePhone({
    required this.choice,
    required this.platform,
    required this.selected,
    required this.onTap,
  });

  final ThemeChoice choice;
  final Brightness platform;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final p = choice.resolve(platform);
    final shape = choice.style.shape;
    final length = welcomeMotionOff(context)
        ? Duration.zero
        : const Duration(milliseconds: 420);
    final cardColor = shape.isGlass
        ? Colors.white.withValues(alpha: 0.12)
        : p.surfaceHigh;
    final line = shape.isGlass
        ? Colors.white.withValues(alpha: 0.22)
        : p.border;

    BoxDecoration card(double radius) => BoxDecoration(
      color: cardColor,
      // The light that catches the top edge of a pane of glass.
      gradient: shape.isGlass
          ? LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [
                Colors.white.withValues(alpha: 0.34),
                Colors.white.withValues(alpha: 0.07),
              ],
            )
          : null,
      borderRadius: BorderRadius.circular(radius),
      border: Border.all(color: line, width: shape.borderWidth),
    );
    Widget bar(double width, Color color, {double height = 5}) => Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(height / 2),
      ),
    );
    Widget row(Color dot, double width) => Padding(
      padding: const EdgeInsets.only(top: 7),
      child: Row(
        children: [
          Container(
            width: 11,
            height: 11,
            decoration: BoxDecoration(color: dot, shape: BoxShape.circle),
          ),
          const SizedBox(width: 6),
          bar(width, p.textMuted.withValues(alpha: 0.55)),
          const Spacer(),
          bar(12, dot),
        ],
      ),
    );

    return Semantics(
      button: true,
      selected: selected,
      label: choice.style.label,
      child: PressScale(
        child: GestureDetector(
          key: Key('welcome-theme-${choice.style.name}'),
          behavior: HitTestBehavior.opaque,
          onTap: onTap,
          child: ExcludeSemantics(
            child: Column(
              children: [
                AnimatedSlide(
                  offset: Offset(0, selected ? 0 : 0.05),
                  duration: length,
                  curve: Curves.easeOutBack,
                  child: AnimatedScale(
                    scale: selected ? 1 : 0.9,
                    duration: length,
                    curve: Curves.easeOutBack,
                    child: AnimatedContainer(
                      duration: length,
                      curve: Curves.easeOutCubic,
                      padding: const EdgeInsets.all(4),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(24),
                        border: Border.all(
                          color: selected ? cs.secondary : cs.outline,
                          width: 2,
                        ),
                      ),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(18),
                        child: AspectRatio(
                          aspectRatio: 0.52,
                          child: CustomPaint(
                            painter: _PagePainter(
                              p.bg,
                              shape.isGlass ? ThemeChoice.glassBackdrop : null,
                            ),
                            // Drawn at one size and scaled, so the picture
                            // is the same on a phone and in a wide window.
                            child: FittedBox(
                              child: SizedBox(
                                width: 104,
                                height: 200,
                                child: Padding(
                                  padding: const EdgeInsets.all(9),
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      const SizedBox(height: 5),
                                      bar(34, p.text, height: 6),
                                      const SizedBox(height: 9),
                                      Container(
                                        width: double.infinity,
                                        padding: const EdgeInsets.all(9),
                                        decoration: card(shape.cardRadius / 2),
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            bar(24, p.textMuted, height: 4),
                                            const SizedBox(height: 6),
                                            bar(52, p.text, height: 9),
                                          ],
                                        ),
                                      ),
                                      const SizedBox(height: 7),
                                      Container(
                                        width: double.infinity,
                                        padding: const EdgeInsets.fromLTRB(
                                          8,
                                          1,
                                          8,
                                          8,
                                        ),
                                        decoration: card(shape.cardRadius / 2),
                                        child: Column(
                                          children: [
                                            row(AppColors.income, 26),
                                            row(AppColors.expense, 20),
                                            row(AppColors.transfer, 24),
                                          ],
                                        ),
                                      ),
                                      const Spacer(),
                                      Center(
                                        child: Container(
                                          width: 24,
                                          height: 24,
                                          decoration: BoxDecoration(
                                            color: p.accent,
                                            borderRadius: BorderRadius.circular(
                                              shape.controlRadius / 2,
                                            ),
                                          ),
                                          child: Icon(
                                            Icons.add_rounded,
                                            size: 16,
                                            color:
                                                ThemeData.estimateBrightnessForColor(
                                                      p.accent,
                                                    ) ==
                                                    Brightness.dark
                                                ? Colors.white
                                                : Colors.black,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                Text(
                  choice.style.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: selected ? FontWeight.w800 : FontWeight.w500,
                    color: selected ? cs.onSurface : cs.onSurfaceVariant,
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

class _PagePainter extends CustomPainter {
  _PagePainter(this.color, this.backdrop);

  final Color color;
  final GlassBackdrop? backdrop;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size, Paint()..color = color);
    backdrop?.paint(canvas, size);
  }

  @override
  bool shouldRepaint(_PagePainter old) =>
      old.color != color || old.backdrop != backdrop;
}
