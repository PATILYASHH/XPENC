import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/l10n/l10n.dart';
import '../../../core/widgets/app_surfaces.dart';
import '../../../data/providers.dart';
import '../../data_export/backup_screen.dart';
import 'account_step.dart';
import 'budget_step.dart';
import 'features_step.dart';
import 'hello_step.dart';
import 'mode_step.dart';
import 'region_step.dart';
import 'theme_step.dart';
import 'welcome_draft.dart';
import 'welcome_motion.dart';

/// The pages of the flow, in order. A page's index is also its sign on
/// [MorphMark].
enum WelcomeStep { hello, mode, theme, region, accounts, budgets, features }

/// The first run, on every platform: hello → how to track → theme → country,
/// currency and language → accounts → budgets → everything XPENC does.
/// Basic skips accounts and budgets, which it doesn't have.
class WelcomeFlow extends ConsumerStatefulWidget {
  const WelcomeFlow({super.key});

  @override
  ConsumerState<WelcomeFlow> createState() => _WelcomeFlowState();
}

class _WelcomeFlowState extends ConsumerState<WelcomeFlow>
    with SingleTickerProviderStateMixin {
  final _pages = PageController();
  final _accountForm = AccountFormController();
  late final _draft = WelcomeDraft.suggestedFor(
    WidgetsBinding.instance.platformDispatcher.locales,
  );

  /// The brand tile growing over the whole page as the app opens.
  late final _curtain = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 620),
  );

  int _page = 0;
  bool _moving = false;
  bool _saving = false;

  List<WelcomeStep> get _steps => [
    WelcomeStep.hello,
    WelcomeStep.mode,
    WelcomeStep.theme,
    WelcomeStep.region,
    if (_draft.asksForMoney) ...[WelcomeStep.accounts, WelcomeStep.budgets],
    WelcomeStep.features,
  ];

  WelcomeStep get _step => _steps[math.min(_page, _steps.length - 1)];

  bool get _canGoOn =>
      !_saving && (_step != WelcomeStep.region || _draft.currency != null);

  @override
  void dispose() {
    _pages.dispose();
    _accountForm.dispose();
    _curtain.dispose();
    super.dispose();
  }

  Future<void> _goTo(int page) async {
    if (_moving || page < 0 || page >= _steps.length) return;
    FocusManager.instance.primaryFocus?.unfocus();
    if (welcomeMotionOff(context)) {
      _pages.jumpToPage(page);
      return;
    }
    // One move at a time: a second tap mid-flight would skip a page.
    _moving = true;
    await _pages.animateToPage(
      page,
      duration: const Duration(milliseconds: 680),
      curve: Curves.easeInOutCubic,
    );
    _moving = false;
  }

  void _next() {
    if (_moving || !_canGoOn) return;
    // Next on a filled-in account keeps it; only Skip leaves it out.
    if (_step == WelcomeStep.accounts && !_accountForm.commit()) return;
    HapticFeedback.selectionClick();
    if (_page == _steps.length - 1) {
      _finish();
    } else {
      _goTo(_page + 1);
    }
  }

  void _skip() {
    if (_moving) return;
    setState(() {
      if (_step == WelcomeStep.accounts) _draft.accounts.clear();
      if (_step == WelcomeStep.budgets) _draft.budgets.clear();
    });
    _accountForm.clear();
    _goTo(_page + 1);
  }

  /// Someone who already has a ledger goes straight to Backup & Restore.
  /// It opens over this page, so Back still leads to a fresh start, and a
  /// restored backup (which is always past its own first run) opens the app.
  void _openBackups() {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (context) => ColoredBox(
          color: Theme.of(context).colorScheme.surface,
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 720),
              child: const BackupScreen(),
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _finish() async {
    if (_saving) return;
    final messenger = ScaffoldMessenger.of(context);
    final router = GoRouter.of(context);
    final still = welcomeMotionOff(context);
    setState(() => _saving = true);
    try {
      await _draft.save(ref.read(dbProvider));
      if (!mounted) return;
      if (!still) await _curtain.forward();
      if (!mounted) return;
      router.go('/dashboard');
    } catch (_) {
      if (!mounted) return;
      _curtain.value = 0;
      setState(() => _saving = false);
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(
          const SnackBar(
            content: Tr('Something went wrong. Please try again.'),
          ),
        );
    }
  }

  Widget _build(WelcomeStep step) => switch (step) {
    WelcomeStep.hello => HelloStep(
      onNew: () => _goTo(1),
      onExisting: _openBackups,
    ),
    WelcomeStep.mode => ModeStep(
      selected: _draft.mode,
      onChanged: (m) => setState(() => _draft.mode = m),
    ),
    WelcomeStep.theme => const ThemeStep(),
    WelcomeStep.region => RegionStep(
      draft: _draft,
      onChanged: () => setState(() {}),
    ),
    WelcomeStep.accounts => AccountStep(
      draft: _draft,
      form: _accountForm,
      onChanged: () => setState(() {}),
    ),
    WelcomeStep.budgets => BudgetStep(
      draft: _draft,
      onChanged: () => setState(() {}),
    ),
    WelcomeStep.features => const FeaturesStep(),
  };

  @override
  Widget build(BuildContext context) {
    // A backup restored on the page above brings its own "already set up".
    ref.listen(settingsProvider, (before, now) {
      final was = before?.valueOrNull?.onboarded ?? true;
      final done = now.valueOrNull?.onboarded ?? false;
      if (!was && done && !_saving) GoRouter.of(context).go('/dashboard');
    });

    final cs = Theme.of(context).colorScheme;
    final steps = _steps;

    return PopScope(
      canPop: _page == 0,
      onPopInvokedWithResult: (popped, _) {
        if (!popped) _goTo(_page - 1);
      },
      child: Scaffold(
        body: Stack(
          children: [
            Positioned.fill(
              child: IgnorePointer(
                child: _Backdrop(pages: _pages, steps: steps),
              ),
            ),
            SafeArea(
              child: Column(
                children: [
                  _TopBar(pages: _pages, steps: steps, page: _page),
                  Expanded(
                    child: PageView.builder(
                      controller: _pages,
                      physics: const NeverScrollableScrollPhysics(),
                      onPageChanged: (i) => setState(() => _page = i),
                      itemCount: steps.length,
                      itemBuilder: (context, i) => AnimatedBuilder(
                        animation: _pages,
                        child: KeyedSubtree(
                          key: ValueKey(steps[i]),
                          child: _build(steps[i]),
                        ),
                        builder: (context, child) {
                          final at = _pageOf(_pages);
                          return PageMotion(
                            delta: i - at,
                            boundary: math.min(i, at.floor()),
                            child: child!,
                          );
                        },
                      ),
                    ),
                  ),
                  _BottomBar(
                    visible: _page > 0,
                    last: _page == steps.length - 1,
                    skippable:
                        _step == WelcomeStep.accounts ||
                        _step == WelcomeStep.budgets,
                    enabled: _canGoOn,
                    saving: _saving,
                    onBack: () => _goTo(_page - 1),
                    onSkip: _skip,
                    onNext: _next,
                  ),
                ],
              ),
            ),
            Positioned.fill(
              child: IgnorePointer(
                child: AnimatedBuilder(
                  animation: _curtain,
                  builder: (context, _) => _curtain.value == 0
                      ? const SizedBox.shrink()
                      : CustomPaint(
                          painter: _CurtainPainter(
                            Curves.easeInCubic.transform(_curtain.value),
                            cs.secondary,
                            Theme.of(context).brightness == Brightness.dark
                                ? Colors.black
                                : Colors.white,
                          ),
                        ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

double _pageOf(PageController c) =>
    c.hasClients && c.position.hasContentDimensions ? c.page ?? 0 : 0;

/// The sign either side of where the pages are, and how far between.
({int from, int to, double t}) _signAt(
  PageController c,
  List<WelcomeStep> steps,
) {
  final at = _pageOf(c).clamp(0.0, steps.length - 1.0);
  final i = at.floor();
  final next = math.min(i + 1, steps.length - 1);
  return (from: steps[i].index, to: steps[next].index, t: at - i);
}

/// The brand's X, very large and faint behind every page, turning into each
/// page's sign as the pages move.
class _Backdrop extends StatelessWidget {
  const _Backdrop({required this.pages, required this.steps});

  final PageController pages;
  final List<WelcomeStep> steps;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return LayoutBuilder(
      builder: (context, box) {
        final size = math.max(box.maxWidth, box.maxHeight * 0.75) * 1.1;
        return AnimatedBuilder(
          animation: pages,
          builder: (context, _) {
            final sign = _signAt(pages, steps);
            final at = _pageOf(pages);
            // Drifts from one side to the other, page by page.
            final side = math.cos(at * math.pi);
            return OverflowBox(
              minWidth: size,
              maxWidth: size,
              minHeight: size,
              maxHeight: size,
              child: Transform.translate(
                offset: Offset(
                  box.maxWidth * 0.32 * side,
                  box.maxHeight * -0.08 * math.sin(at * 1.3),
                ),
                child: MorphMark(
                  from: sign.from,
                  to: sign.to,
                  t: sign.t,
                  size: size,
                  ghost: cs.onSurface.withValues(alpha: 0.035),
                ),
              ),
            );
          },
        );
      },
    );
  }
}

/// The small mark and the progress bar. Both away on the first page, which
/// has the mark in full.
class _TopBar extends StatelessWidget {
  const _TopBar({required this.pages, required this.steps, required this.page});

  final PageController pages;
  final List<WelcomeStep> steps;
  final int page;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    return AnimatedBuilder(
      animation: pages,
      builder: (context, _) {
        final at = _pageOf(pages);
        final sign = _signAt(pages, steps);
        final shown = Curves.easeOutCubic.transform(at.clamp(0.0, 1.0));
        final count = steps.length - 1;
        return ClipRect(
          child: Align(
            heightFactor: shown,
            alignment: Alignment.bottomCenter,
            child: Opacity(
              opacity: shown,
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 560),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(24, 14, 24, 6),
                    child: Row(
                      children: [
                        MorphMark(
                          from: sign.from,
                          to: sign.to,
                          t: sign.t,
                          size: 36,
                        ),
                        const SizedBox(width: 14),
                        for (var i = 1; i <= count; i++) ...[
                          if (i > 1) const SizedBox(width: 5),
                          Expanded(
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(3),
                              child: Container(
                                height: 5,
                                color: cs.onSurface.withValues(alpha: 0.12),
                                alignment: AlignmentDirectional.centerStart,
                                child: FractionallySizedBox(
                                  widthFactor: (at - i + 1).clamp(0.0, 1.0),
                                  heightFactor: 1,
                                  child: ColoredBox(color: cs.onSurface),
                                ),
                              ),
                            ),
                          ),
                        ],
                        const SizedBox(width: 14),
                        Text(
                          '${math.max(page, 1)}/$count',
                          style: theme.textTheme.labelMedium?.copyWith(
                            color: cs.onSurfaceVariant,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _BottomBar extends StatelessWidget {
  const _BottomBar({
    required this.visible,
    required this.last,
    required this.skippable,
    required this.enabled,
    required this.saving,
    required this.onBack,
    required this.onSkip,
    required this.onNext,
  });

  final bool visible;
  final bool last;
  final bool skippable;
  final bool enabled;
  final bool saving;
  final VoidCallback onBack;
  final VoidCallback onSkip;
  final VoidCallback onNext;

  @override
  Widget build(BuildContext context) {
    const ease = Curves.easeOutCubic;
    final quick = welcomeMotionOff(context)
        ? Duration.zero
        : const Duration(milliseconds: 360);
    return AnimatedSize(
      duration: quick,
      curve: ease,
      alignment: Alignment.topCenter,
      child: !visible
          ? const SizedBox(width: double.infinity)
          : Center(
              heightFactor: 1,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 560),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(20, 10, 20, 18),
                  child: Row(
                    children: [
                      IconButton(
                        tooltip: tr('Back'),
                        onPressed: saving ? null : onBack,
                        icon: const AppIcon(Icons.arrow_back_rounded),
                        constraints: const BoxConstraints.tightFor(
                          width: 52,
                          height: 52,
                        ),
                      ),
                      AnimatedSize(
                        duration: quick,
                        curve: ease,
                        child: skippable
                            ? TextButton(
                                onPressed: saving ? null : onSkip,
                                child: const Tr('Skip'),
                              )
                            : const SizedBox(height: 52),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: FilledButton(
                          key: const Key('welcome-next'),
                          onPressed: enabled ? onNext : null,
                          style: FilledButton.styleFrom(
                            padding: const EdgeInsets.symmetric(horizontal: 12),
                          ),
                          child: saving
                              ? const SizedBox.square(
                                  dimension: 22,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2.4,
                                  ),
                                )
                              : AnimatedSwitcher(
                                  duration: quick,
                                  // One label is gone before the next shows.
                                  switchInCurve: const Interval(0.5, 1),
                                  switchOutCurve: const Interval(0.5, 1),
                                  child: Row(
                                    key: ValueKey(last),
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: [
                                      Flexible(
                                        child: Text(
                                          last ? tr('Open XPENC') : tr('Next'),
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      ),
                                      // Beside Skip, a long language needs
                                      // the room more than the arrow.
                                      if (!skippable) ...[
                                        const SizedBox(width: 8),
                                        const AppIcon(
                                          Icons.arrow_forward_rounded,
                                          size: 20,
                                        ),
                                      ],
                                    ],
                                  ),
                                ),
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

/// Two discs growing out of the button until they cover the page: the
/// accent, then the page the app opens on.
class _CurtainPainter extends CustomPainter {
  _CurtainPainter(this.t, this.first, this.second);

  final double t;
  final Color first;
  final Color second;

  @override
  void paint(Canvas canvas, Size size) {
    final from = Offset(size.width / 2, size.height - 48);
    final reach = size.longestSide * 1.2;
    canvas.drawCircle(from, reach * (t * 1.4), Paint()..color = first);
    final late = ((t - 0.3) / 0.7).clamp(0.0, 1.0);
    canvas.drawCircle(from, reach * late, Paint()..color = second);
  }

  @override
  bool shouldRepaint(_CurtainPainter old) => old.t != t;
}

/// The title, the line under it and the content every page after the first
/// is made of — scrollable, and never wider than is comfortable to read.
class WelcomePage extends StatelessWidget {
  const WelcomePage({
    required this.title,
    required this.subtitle,
    required this.children,
    this.maxWidth = 560,
    super.key,
  });

  final String title;
  final String subtitle;

  /// Each comes in one beat after the one before.
  final List<Widget> children;
  final double maxWidth;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SingleChildScrollView(
      child: Center(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: maxWidth),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(24, 22, 24, 24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Enter(
                  child: Text(
                    title,
                    style: theme.textTheme.headlineMedium?.copyWith(
                      fontWeight: FontWeight.w800,
                      height: 1.12,
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                Enter(
                  index: 1,
                  child: Text(
                    subtitle,
                    style: theme.textTheme.bodyLarge?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                      height: 1.4,
                    ),
                  ),
                ),
                const SizedBox(height: 22),
                for (var i = 0; i < children.length; i++)
                  Enter(index: i + 2, child: children[i]),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
