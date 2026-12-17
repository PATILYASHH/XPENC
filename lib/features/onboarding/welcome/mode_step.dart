import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/l10n/l10n.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/widgets/app_surfaces.dart';
import '../../../core/widgets/motion.dart';
import '../../../data/tables.dart' show AppMode;
import 'welcome_flow.dart';
import 'welcome_motion.dart';

/// Page 2: Basic, Moderate or Expert. The picture on top is the same three
/// tiles rearranged — a list of entries, a set of accounts, a row of
/// envelopes — so what each level adds is seen before it's read.
class ModeStep extends StatelessWidget {
  const ModeStep({required this.selected, required this.onChanged, super.key});

  final AppMode selected;
  final ValueChanged<AppMode> onChanged;

  @override
  Widget build(BuildContext context) {
    return WelcomePage(
      title: tr('How do you want to track money?'),
      subtitle: tr('You can change this any time in Settings.'),
      children: [
        _ModeScene(mode: selected),
        const SizedBox(height: 18),
        _ModeCard(
          icon: Icons.receipt_long_rounded,
          title: tr('Basic'),
          tagline: tr('What came in, what went out, who owes whom'),
          points: [
            tr('Add a transaction in seconds, no bank accounts to set up'),
            tr('Dues: what you owe and what people owe you'),
            tr('Goals and loans are included'),
          ],
          selected: selected == AppMode.basic,
          onTap: () => onChanged(AppMode.basic),
        ),
        _ModeCard(
          icon: Icons.account_balance_rounded,
          title: tr('Moderate'),
          tagline: tr('Every account and its balance'),
          points: [
            tr('Everything in Basic'),
            tr('Cash, banks and cards, each with its own balance'),
            tr('Budgets per category, and your net worth'),
          ],
          selected: selected == AppMode.medium,
          onTap: () => onChanged(AppMode.medium),
        ),
        _ModeCard(
          icon: Icons.mail_rounded,
          title: tr('Expert'),
          tagline: tr('Envelope budgeting'),
          points: [
            tr('Everything in Moderate'),
            tr('Put the money you have into envelopes before you spend it'),
            tr("Carry what's left over into next month"),
          ],
          selected: selected == AppMode.pro,
          onTap: () => onChanged(AppMode.pro),
        ),
      ],
    );
  }
}

class _ModeCard extends StatelessWidget {
  const _ModeCard({
    required this.icon,
    required this.title,
    required this.tagline,
    required this.points,
    required this.selected,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String tagline;

  /// What it's good at — shown once it's picked.
  final List<String> points;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final length = welcomeMotionOff(context)
        ? Duration.zero
        : const Duration(milliseconds: 340);
    final ink = selected ? cs.onPrimary : cs.onSurface;

    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Semantics(
        selected: selected,
        button: true,
        child: PressScale(
          child: AnimatedContainer(
            duration: length,
            curve: Curves.easeOutCubic,
            clipBehavior: Clip.antiAlias,
            decoration: BoxDecoration(
              color: selected ? cs.primary : welcomeCardColor(context),
              borderRadius: BorderRadius.circular(selected ? 26 : 20),
              border: Border.all(color: selected ? cs.primary : cs.outline),
            ),
            child: Material(
              type: MaterialType.transparency,
              child: InkWell(
                onTap: () {
                  HapticFeedback.selectionClick();
                  onTap();
                },
                child: Padding(
                  padding: const EdgeInsets.all(18),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          AppIcon(icon, size: 26, color: ink),
                          const SizedBox(width: 16),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  title,
                                  style: theme.textTheme.titleLarge?.copyWith(
                                    fontWeight: FontWeight.w800,
                                    color: ink,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  tagline,
                                  style: theme.textTheme.bodyMedium?.copyWith(
                                    color: ink.withValues(alpha: 0.72),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          AnimatedScale(
                            scale: selected ? 1 : 0,
                            duration: length,
                            curve: Curves.easeOutBack,
                            child: AppIcon(
                              Icons.check_circle_rounded,
                              color: ink,
                            ),
                          ),
                        ],
                      ),
                      AnimatedSize(
                        duration: length,
                        curve: Curves.easeOutCubic,
                        alignment: Alignment.topCenter,
                        child: !selected
                            ? const SizedBox(width: double.infinity)
                            : Padding(
                                padding: const EdgeInsets.only(top: 14),
                                child: Column(
                                  children: [
                                    for (var i = 0; i < points.length; i++)
                                      Enter(
                                        index: i,
                                        from: const Offset(24, 0),
                                        scale: 1,
                                        child: Padding(
                                          padding: const EdgeInsets.only(
                                            top: 7,
                                          ),
                                          child: Row(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: [
                                              AppIcon(
                                                Icons.check_rounded,
                                                size: 20,
                                                color: ink,
                                              ),
                                              const SizedBox(width: 12),
                                              Expanded(
                                                child: Text(
                                                  points[i],
                                                  style: theme
                                                      .textTheme
                                                      .bodyMedium
                                                      ?.copyWith(
                                                        color: ink,
                                                        height: 1.35,
                                                      ),
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                      ),
                                  ],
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
    );
  }
}

/// Where one of the scene's three tiles sits, in fractions of the scene.
typedef _Spot = ({
  double x,
  double y,
  double w,
  double h,
  double turn,
  double fill,
});

class _ModeScene extends StatelessWidget {
  const _ModeScene({required this.mode});

  final AppMode mode;

  static const _height = 168.0;

  static const _layouts = <AppMode, List<_Spot>>{
    // Rows in a list.
    AppMode.basic: [
      (x: .12, y: .04, w: .76, h: .27, turn: 0, fill: 0),
      (x: .12, y: .36, w: .76, h: .27, turn: 0, fill: 0),
      (x: .12, y: .68, w: .76, h: .27, turn: 0, fill: 0),
    ],
    // Bank cards, fanned out.
    AppMode.medium: [
      (x: .10, y: .20, w: .42, h: .62, turn: -.16, fill: 0),
      (x: .29, y: .10, w: .42, h: .62, turn: 0, fill: 0),
      (x: .48, y: .20, w: .42, h: .62, turn: .16, fill: 0),
    ],
    // Envelopes, each with its share of the money.
    AppMode.pro: [
      (x: .08, y: .08, w: .255, h: .84, turn: 0, fill: .78),
      (x: .3725, y: .08, w: .255, h: .84, turn: 0, fill: .5),
      (x: .665, y: .08, w: .255, h: .84, turn: 0, fill: .3),
    ],
  };

  static const _icons = <AppMode, List<IconData>>{
    AppMode.basic: [
      Icons.south_west_rounded,
      Icons.north_east_rounded,
      Icons.people_alt_rounded,
    ],
    AppMode.medium: [
      Icons.payments_rounded,
      Icons.account_balance_rounded,
      Icons.credit_card_rounded,
    ],
    AppMode.pro: [
      Icons.home_rounded,
      Icons.restaurant_rounded,
      Icons.directions_bus_rounded,
    ],
  };

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    // In, out and people keep the colours they have all over the app.
    final tints = mode == AppMode.basic
        ? [AppColors.income, AppColors.expense, AppColors.person]
        : [cs.secondary, cs.secondary, cs.secondary];
    final off = welcomeMotionOff(context);

    return ExcludeSemantics(
      child: SizedBox(
        height: _height,
        child: LayoutBuilder(
          builder: (context, box) {
            final w = math.min(box.maxWidth, 420.0);
            final left = (box.maxWidth - w) / 2;
            final spots = _layouts[mode]!;
            return Stack(
              clipBehavior: Clip.none,
              children: [
                for (var i = 0; i < 3; i++)
                  AnimatedPositioned(
                    // Each sets off a beat after the last.
                    duration: off
                        ? Duration.zero
                        : Duration(milliseconds: 460 + 90 * i),
                    curve: Curves.easeOutBack,
                    left: left + spots[i].x * w,
                    top: spots[i].y * _height,
                    width: spots[i].w * w,
                    height: spots[i].h * _height,
                    child: AnimatedRotation(
                      turns: spots[i].turn / (2 * math.pi),
                      duration: off
                          ? Duration.zero
                          : const Duration(milliseconds: 520),
                      curve: Curves.easeOutBack,
                      child: _SceneTile(
                        icon: _icons[mode]![i],
                        tint: tints[i],
                        fill: spots[i].fill,
                        row: mode == AppMode.basic,
                        card: mode == AppMode.medium,
                        line: const [.62, .44, .54][i],
                      ),
                    ),
                  ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _SceneTile extends StatelessWidget {
  const _SceneTile({
    required this.icon,
    required this.tint,
    required this.fill,
    required this.row,
    required this.card,
    required this.line,
  });

  final IconData icon;
  final Color tint;

  /// How full the envelope is; 0 for a tile that isn't one.
  final double fill;

  /// Laid out as a list row: the icon at the start, a line of "text" after.
  final bool row;

  /// Laid out as a bank card: the icon in the corner the next one leaves
  /// uncovered.
  final bool card;
  final double line;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    const length = Duration(milliseconds: 560);
    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        // Solid even under Glass, or the fanned cards show through each other.
        color: Color.alphaBlend(
          welcomeCardColor(context),
          cs.brightness == Brightness.dark ? Colors.black : Colors.white,
        ),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: cs.outline),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.12),
            blurRadius: 14,
            offset: const Offset(0, 5),
          ),
        ],
      ),
      child: Stack(
        fit: StackFit.expand,
        children: [
          Align(
            alignment: Alignment.bottomCenter,
            child: TweenAnimationBuilder<double>(
              tween: Tween(end: fill),
              duration: length,
              curve: Curves.easeInOutCubic,
              builder: (context, t, _) => FractionallySizedBox(
                heightFactor: t,
                widthFactor: 1,
                child: ColoredBox(color: tint.withValues(alpha: 0.26)),
              ),
            ),
          ),
          AnimatedAlign(
            duration: length,
            curve: Curves.easeInOutCubic,
            alignment: row
                ? const Alignment(-0.9, 0)
                : card
                ? const Alignment(-0.76, -0.66)
                : Alignment.center,
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 260),
              transitionBuilder: (child, a) =>
                  ScaleTransition(scale: a, child: child),
              child: AppIcon(
                icon,
                key: ValueKey(icon),
                color: tint,
                size: row || card ? 24 : 30,
              ),
            ),
          ),
          AnimatedOpacity(
            opacity: row ? 1 : 0,
            duration: const Duration(milliseconds: 240),
            child: Padding(
              padding: const EdgeInsets.only(left: 54, right: 20),
              child: FractionallySizedBox(
                alignment: Alignment.centerLeft,
                widthFactor: line,
                child: Container(
                  height: 8,
                  decoration: BoxDecoration(
                    color: cs.onSurface.withValues(alpha: 0.16),
                    borderRadius: BorderRadius.circular(4),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
