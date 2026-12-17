import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../core/branding/app_info.dart';
import '../../../core/branding/brand_mark.dart';
import '../../../core/l10n/l10n.dart';
import '../../../core/platform/platform_features.dart';
import '../../../core/widgets/app_surfaces.dart';
import '../../../core/widgets/motion.dart';
import '../../../core/widgets/open_link.dart';
import 'welcome_motion.dart';

/// Page 1: new here, or coming back? The two answers fill the first screen;
/// what XPENC is — open source, private, free — is a small scroll below.
class HelloStep extends StatefulWidget {
  const HelloStep({required this.onNew, required this.onExisting, super.key});

  final VoidCallback onNew;
  final VoidCallback onExisting;

  @override
  State<HelloStep> createState() => _HelloStepState();
}

class _HelloStepState extends State<HelloStep> {
  final _scroll = ScrollController();

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _toAbout() => _scroll.animateTo(
    _scroll.position.viewportDimension * 0.8,
    duration: const Duration(milliseconds: 700),
    curve: Curves.easeInOutCubic,
  );

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;

    final newHere = _AnswerCard(
      key: const Key('welcome-new'),
      icon: Icons.auto_awesome_rounded,
      title: tr("I'm new here"),
      subtitle: tr('Set XPENC up your way, one small step at a time.'),
      filled: true,
      onTap: widget.onNew,
    );
    final existing = _AnswerCard(
      key: const Key('welcome-existing'),
      icon: Icons.settings_backup_restore_rounded,
      title: tr('I already use XPENC'),
      subtitle: tr('Go to Backup & Restore and bring your data back.'),
      filled: false,
      onTap: widget.onExisting,
    );

    return LayoutBuilder(
      builder: (context, box) {
        final wide = box.maxWidth >= 720;
        return SingleChildScrollView(
          controller: _scroll,
          child: Center(
            child: ConstrainedBox(
              constraints: BoxConstraints(maxWidth: wide ? 840 : 560),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 24),
                child: Column(
                  children: [
                    // Just short of the whole screen, so the first line of
                    // what's below always peeks in.
                    ConstrainedBox(
                      constraints: BoxConstraints(
                        minHeight: math.max(0, box.maxHeight - 56),
                      ),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          const SizedBox(height: 28),
                          const MarkIntro(size: 84),
                          const SizedBox(height: 18),
                          const Enter(
                            index: 2,
                            child: BrandWordmark(fontSize: 38),
                          ),
                          const SizedBox(height: 8),
                          Enter(
                            index: 3,
                            child: Tr(
                              'Money, tracked honestly.',
                              textAlign: TextAlign.center,
                              style: theme.textTheme.bodyLarge?.copyWith(
                                color: cs.onSurfaceVariant,
                              ),
                            ),
                          ),
                          const SizedBox(height: 34),
                          if (wide)
                            IntrinsicHeight(
                              child: Row(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  Expanded(
                                    child: Enter(
                                      index: 5,
                                      from: const Offset(-60, 30),
                                      child: newHere,
                                    ),
                                  ),
                                  const SizedBox(width: 18),
                                  Expanded(
                                    child: Enter(
                                      index: 6,
                                      from: const Offset(60, 30),
                                      child: existing,
                                    ),
                                  ),
                                ],
                              ),
                            )
                          else ...[
                            Enter(
                              index: 5,
                              from: const Offset(-60, 20),
                              child: newHere,
                            ),
                            const SizedBox(height: 16),
                            Enter(
                              index: 6,
                              from: const Offset(60, 20),
                              child: existing,
                            ),
                          ],
                          const SizedBox(height: 18),
                        ],
                      ),
                    ),
                    Enter(index: 9, child: _ScrollHint(onTap: _toAbout)),
                    const SizedBox(height: 36),
                    _About(controller: _scroll, wide: wide),
                    const SizedBox(height: 40),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _AnswerCard extends StatelessWidget {
  const _AnswerCard({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.filled,
    required this.onTap,
    super.key,
  });

  final IconData icon;
  final String title;
  final String subtitle;

  /// The answer most people opening this page will give.
  final bool filled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final ink = filled ? cs.onPrimary : cs.onSurface;
    return PressScale(
      child: Material(
        color: filled ? cs.primary : welcomeCardColor(context),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(28),
          side: filled ? BorderSide.none : BorderSide(color: cs.outline),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 152),
            child: Padding(
              padding: const EdgeInsets.all(22),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      AppIcon(icon, size: 34, color: ink),
                      AppIcon(Icons.arrow_forward_rounded, color: ink),
                    ],
                  ),
                  const SizedBox(height: 20),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: theme.textTheme.titleLarge?.copyWith(
                          fontWeight: FontWeight.w800,
                          fontSize: 23,
                          color: ink,
                        ),
                      ),
                      const SizedBox(height: 5),
                      Text(
                        subtitle,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: ink.withValues(alpha: 0.74),
                          height: 1.35,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// "What is XPENC?" over a chevron that keeps nudging downwards.
class _ScrollHint extends StatefulWidget {
  const _ScrollHint({required this.onTap});

  final VoidCallback onTap;

  @override
  State<_ScrollHint> createState() => _ScrollHintState();
}

class _ScrollHintState extends State<_ScrollHint>
    with SingleTickerProviderStateMixin {
  late final _nudge = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1500),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (welcomeMotionOff(context)) {
      _nudge.stop();
    } else if (!_nudge.isAnimating) {
      _nudge.repeat();
    }
  }

  @override
  void dispose() {
    _nudge.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return TextButton.icon(
      onPressed: widget.onTap,
      iconAlignment: IconAlignment.end,
      icon: AnimatedBuilder(
        animation: _nudge,
        builder: (context, child) => Transform.translate(
          offset: Offset(0, math.sin(_nudge.value * 2 * math.pi) * 3),
          child: child,
        ),
        child: const AppIcon(Icons.keyboard_arrow_down_rounded),
      ),
      label: const Tr('What is XPENC?'),
    );
  }
}

class _About extends StatelessWidget {
  const _About({required this.controller, required this.wide});

  final ScrollController controller;
  final bool wide;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;

    final facts = [
      _Fact(
        icon: Icons.lock_outline_rounded,
        title: tr('Private'),
        text: PlatformFeatures.isWeb
            ? tr(
                'Everything stays in this browser. Nothing is sent anywhere '
                'unless you turn on Connector yourself.',
              )
            : tr('Everything stays on this phone.'),
      ),
      _Fact(
        icon: Icons.wifi_off_rounded,
        title: tr('Works offline'),
        text: tr('No sign-up and no connection needed to use it.'),
      ),
      _Fact(
        icon: Icons.favorite_outline_rounded,
        title: tr('Free'),
        text: tr('No ads, no trackers, no paid tier.'),
      ),
      _Fact(
        icon: Icons.person_outline_rounded,
        title: tr('Who makes it'),
        text: tr('Built and maintained by Yash Patil (PATILYASHH).'),
      ),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ScrollReveal(
          controller: controller,
          child: Material(
            color: welcomeCardColor(context),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(28),
              side: BorderSide(color: cs.outline),
            ),
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  AppIcon(Icons.code_rounded, size: 34, color: cs.secondary),
                  const SizedBox(height: 16),
                  Tr(
                    'Fully open source',
                    style: theme.textTheme.headlineSmall?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Tr(
                    'Every line of XPENC is public under the MIT License. '
                    'Read it, check what it does with your data, or help '
                    'build it.',
                    style: theme.textTheme.bodyLarge?.copyWith(
                      color: cs.onSurfaceVariant,
                      height: 1.45,
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextButton.icon(
                    onPressed: () => openLink(context, AppInfo.repoUrl),
                    icon: const AppIcon(Icons.open_in_new_rounded, size: 18),
                    label: const Tr('See the code on GitHub'),
                  ),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(height: 14),
        for (var i = 0; i < facts.length; i += wide ? 2 : 1) ...[
          if (wide)
            IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(
                    child: ScrollReveal(
                      controller: controller,
                      child: facts[i],
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: ScrollReveal(
                      controller: controller,
                      fromLeft: false,
                      child: facts[i + 1],
                    ),
                  ),
                ],
              ),
            )
          else
            ScrollReveal(
              controller: controller,
              fromLeft: i.isOdd,
              child: facts[i],
            ),
          const SizedBox(height: 14),
        ],
      ],
    );
  }
}

class _Fact extends StatelessWidget {
  const _Fact({required this.icon, required this.title, required this.text});

  final IconData icon;
  final String title;
  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: welcomeCardColor(context),
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: cs.outline),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          AppIcon(icon, color: cs.secondary, size: 26),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  text,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: cs.onSurfaceVariant,
                    height: 1.4,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
