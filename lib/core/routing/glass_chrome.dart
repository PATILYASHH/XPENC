part of 'app_shell.dart';

// The Ice theme's shell chrome: the top bar's floating buttons, and the
// floating tab bar that can grow into the month picker. Everything here runs only under Glass; the classic bars live in
// app_shell.dart.

/// The visible tab's scroll offset: the top of the screen hazes over once
/// something has scrolled under it. One shell, one notifier; per-tab offsets
/// are kept for switching tabs.
final _glassScroll = ValueNotifier<double>(0);
final _glassBranchScroll = <int, double>{};
int? _glassBranch;

/// Whether the tab bar is open as the month picker (Dashboard's month
/// button opens it; a pick, a tap outside, or Back closes it).
final _glassMonthPicker = ValueNotifier<bool>(false);

/// A damped spring, integrated per frame: the glass's "liquid" lag. A little
/// under critical damping, so it settles with one soft overshoot.
class _Spring {
  _Spring(this.value);

  double value;
  double velocity = 0;

  static const double _stiffness = 380;
  static final double _damping = 2 * math.sqrt(_stiffness) * 0.62;

  /// Advances toward [target]; true once it has come to rest there.
  bool step(double target, double dt) {
    final accel = _stiffness * (target - value) - _damping * velocity;
    velocity += accel * dt;
    value += velocity * dt;
    if ((target - value).abs() < 0.0005 && velocity.abs() < 0.002) {
      value = target;
      velocity = 0;
      return true;
    }
    return false;
  }
}

/// Ice's top bar: each of the tab's actions is a ball of ice of its own,
/// floating at the top right, and the tab scrolls under them to the top of
/// the screen. They stay as they are while it does. No title: the tab bar
/// below already says where you are (a screen reader still hears it).
///
/// Searching Transactions stretches a capsule for the search field out from
/// the buttons, on a spring.
class _GlassTopBar extends ConsumerStatefulWidget
    implements PreferredSizeWidget {
  const _GlassTopBar({required this.currentIndex});

  final int currentIndex;

  static const double _bar = 64;

  @override
  Size get preferredSize => const Size.fromHeight(_bar);

  @override
  ConsumerState<_GlassTopBar> createState() => _GlassTopBarState();
}

class _GlassTopBarState extends ConsumerState<_GlassTopBar>
    with SingleTickerProviderStateMixin {
  // Made in initState, not lazily: a lazy ticker first touched in
  // dispose() looks up TickerMode on a deactivated element.
  late final Ticker _ticker;
  Duration _last = Duration.zero;

  /// How far the search field is out: 0 put away, 1 across the bar.
  final _Spring _field = _Spring(0);
  bool _searching = false;

  @override
  void initState() {
    super.initState();
    _ticker = createTicker(_tick);
    GlassBarMorph.top.progress.addListener(_onHandover);
  }

  void _onHandover() {
    if (mounted) setState(() {});
  }

  void _wake() {
    if (!mounted || _ticker.isActive) return;
    _last = Duration.zero;
    _ticker.start();
  }

  void _tick(Duration elapsed) {
    final dt = ((elapsed - _last).inMicroseconds / 1e6).clamp(0.0, 1 / 30);
    _last = elapsed;
    final settled = _field.step(_searching ? 1 : 0, dt);
    setState(() {});
    if (settled) _ticker.stop();
  }

  @override
  void dispose() {
    GlassBarMorph.top.progress.removeListener(_onHandover);
    _ticker.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tone = AppSurface.of(context).tone;
    final top = MediaQuery.paddingOf(context).top;
    final index = widget.currentIndex;
    final classic = _TopBar(currentIndex: index);
    final searching = index == 1 && ref.watch(txSearchActiveProvider);
    if (searching != _searching) {
      _searching = searching;
      WidgetsBinding.instance.addPostFrameCallback((_) => _wake());
    }
    // A tab switch melts the old tab's buttons away as the new ones form;
    // what stays slides over on the bar's spring.
    Widget swap(Widget child) => AnimatedSize(
      duration: const Duration(milliseconds: 500),
      curve: const GlassBarSpring(),
      alignment: Alignment.centerRight,
      clipBehavior: Clip.none,
      child: AnimatedSwitcher(
        duration: const Duration(milliseconds: 300),
        switchInCurve: Curves.easeOutCubic,
        switchOutCurve: Curves.easeInCubic,
        transitionBuilder: (child, animation) => FadeTransition(
          opacity: animation,
          child: ScaleTransition(
            scale: Tween<double>(begin: 0.6, end: 1).animate(animation),
            child: child,
          ),
        ),
        // Only the new buttons take up room; the old ones fade out over
        // them, pinned to the right end.
        layoutBuilder: (current, previous) => Stack(
          alignment: Alignment.centerRight,
          clipBehavior: Clip.none,
          children: [
            for (final old in previous)
              Positioned(top: 0, bottom: 0, right: 0, child: old),
            ?current,
          ],
        ),
        child: child,
      ),
    );
    // The person's own buttons (GitHub #248) — Inbox, until they pick —
    // stay put across a switch to a tab that has them too. The search field
    // gets their room while it's out.
    final own = ref.watch(topBarButtonsProvider);
    final trailing = searching
        ? const SizedBox.shrink(key: ValueKey('none'))
        : Row(
            key: ValueKey(
              'own:${index == 2}:${own?.map((b) => b.name).join(',')}',
            ),
            mainAxisSize: MainAxisSize.min,
            children: _TopBar.ownButtons(context, ref, index),
          );
    final actions = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        swap(
          Row(
            key: ValueKey(index),
            mainAxisSize: MainAxisSize.min,
            children: classic._tabActions(context, ref, index),
          ),
        ),
        swap(trailing),
        if (DesktopLayout.of(context)) const _ProfileButton(),
      ],
    );

    const bar = _GlassTopBar._bar;
    const ball = _TonalIconButton.ball;
    // A page growing out of a button takes its ice over.
    final handover = GlassBarMorph.top.progress.value;
    final ownGlass = handover == null
        ? 1.0
        : 1 -
              Curves.easeIn.transform(
                (handover.clamp(0.0, 1.0) / 0.3).clamp(0.0, 1.0),
              );
    final out = _field.value.clamp(0.0, 1.0);
    final veil = tone.isDark ? AppPalettes.ice.bg : const Color(0xFFF4F5FA);

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: tone.isDark
          ? SystemUiOverlayStyle.light
          : SystemUiOverlayStyle.dark,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          // The scroll edge: content softens into the top of the screen once
          // there's content up there to soften.
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            height: top + bar + 18,
            child: IgnorePointer(
              child: ValueListenableBuilder<double>(
                valueListenable: _glassScroll,
                builder: (context, offset, child) => Opacity(
                  opacity: (offset / 32).clamp(0.0, 1.0),
                  child: child,
                ),
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      // Near-solid behind the status bar, where nothing
                      // should read through the clock.
                      colors: [
                        veil.withValues(alpha: 0.94),
                        veil.withValues(alpha: 0.7),
                        veil.withValues(alpha: 0),
                      ],
                      stops: const [0, 0.5, 1],
                    ),
                  ),
                ),
              ),
            ),
          ),
          Positioned(
            top: top,
            left: 12,
            right: 12,
            height: bar,
            child: Row(
              children: [
                // A tablet's ☰, then the mode that's ON (a trip), at the
                // bar's left end.
                if (DesktopLayout.isTablet(context)) ...[
                  const SizedBox.square(
                    dimension: ball,
                    child: NavMenuButton(glassExtent: ball),
                  ),
                  const SizedBox(width: 8),
                ],
                if (ref.watch(activeModeProvider) != null) ...[
                  const SizedBox.square(
                    dimension: ball,
                    child: LiquidGlass(child: Center(child: ModeOrb(size: 34))),
                  ),
                  const SizedBox(width: 8),
                ],
                Semantics(
                  header: true,
                  label: tr(_TopBar.titleFor(ref, index)),
                  child: const SizedBox(width: 1, height: ball),
                ),
                Expanded(
                  child: Opacity(
                    opacity: ownGlass,
                    child: LayoutBuilder(
                      builder: (context, box) => Row(
                        mainAxisAlignment: MainAxisAlignment.end,
                        children: [
                          if (searching || out > 0.05)
                            Expanded(
                              child: Align(
                                alignment: Alignment.centerRight,
                                child: FractionallySizedBox(
                                  widthFactor: math.max(out, 0.05),
                                  child: Padding(
                                    padding: const EdgeInsets.only(right: 8),
                                    child: SizedBox(
                                      height: ball,
                                      child: LiquidGlass(
                                        child: searching
                                            ? const _GlassTxSearch()
                                            : const SizedBox.expand(),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          // A long row of picked buttons on a narrow phone
                          // shrinks to fit.
                          ConstrainedBox(
                            constraints: BoxConstraints(maxWidth: box.maxWidth),
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              alignment: Alignment.centerRight,
                              child: actions,
                            ),
                          ),
                        ],
                      ),
                    ),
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

/// The Transactions search, inside the top capsule: its own controller,
/// seeded from (and writing to) the shared query, so leaving the tab and
/// coming back finds the search as it was.
class _GlassTxSearch extends ConsumerStatefulWidget {
  const _GlassTxSearch();

  @override
  ConsumerState<_GlassTxSearch> createState() => _GlassTxSearchState();
}

class _GlassTxSearchState extends ConsumerState<_GlassTxSearch> {
  late final _controller = TextEditingController(
    text: ref.read(txSearchQueryProvider),
  );

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // Fades in as the capsule stretches to take it.
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: const Duration(milliseconds: 260),
      curve: Curves.easeOutCubic,
      builder: (context, v, child) => Opacity(
        opacity: v,
        child: Transform.translate(
          offset: Offset(12 * (1 - v), 0),
          child: child,
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.only(left: 6),
        child: GlassSearchField(
          controller: _controller,
          hint: tr('Search transactions'),
          onChanged: (v) => ref.read(txSearchQueryProvider.notifier).state = v,
        ),
      ),
    );
  }
}

/// Glass's tab bar, after iOS: a floating Liquid Glass capsule of tabs with
/// a droplet that slides to the selected one, and the ➕ as its own disc.
///
/// The bar can also *become* the month picker: on a spring it grows up
/// into a card — the tab icons dissolving as "‹ year ›" and the month grid
/// form in their place, the ➕ sliding away — and folds back into the bar
/// when a month is picked. Every sheet opened from the shell grows out of it
/// the same way ([GlassSheetRoute]): while one is up the bar hands its glass
/// over to the sheet ([GlassBarMorph]), dissolving its tabs and sliding the
/// ➕ away in step with the sheet's spring.
///
/// The ➕'s blue lights the near end of the capsule, the way a bright object
/// beside glass colours it.
class _LiquidTabBar extends StatefulWidget {
  const _LiquidTabBar({
    required this.tabs,
    required this.currentBranch,
    required this.showLabels,
    required this.onSelect,
    required this.add,
    this.onHoldEdit,
  });

  static const double height = kGlassBarHeight;
  static const double _panel = 286;

  final List<_TabSpec> tabs;
  final int currentBranch;
  final bool showLabels;
  final ValueChanged<int> onSelect;
  final Widget add;

  /// Holding the capsule opens the bar editor (see `nav_editor.dart`) with
  /// the capsule's rect and its tabs' rects. Null: no editing.
  final void Function(Rect bar, List<Rect> slots)? onHoldEdit;

  @override
  State<_LiquidTabBar> createState() => _LiquidTabBarState();
}

/// Cuts the ➕ off beside the capsule as it slides away, but not the snow on
/// it, nor whoever is holding it.
class _SnowRoomClipper extends CustomClipper<Rect> {
  const _SnowRoomClipper();

  @override
  Rect getClip(Size size) =>
      Rect.fromLTRB(-6, -80, size.width + kGlassBarSide, size.height + 12);

  @override
  bool shouldReclip(_SnowRoomClipper old) => false;
}

class _LiquidTabBarState extends State<_LiquidTabBar>
    with SingleTickerProviderStateMixin {
  // Unbounded: the spring may carry it a hair past 0 or 1.
  late final _morph = AnimationController.unbounded(
    vsync: this,
    value: _glassMonthPicker.value ? 1 : 0,
  );

  static final _spring = SpringDescription.withDampingRatio(
    mass: 1,
    stiffness: 240,
    ratio: 0.78,
  );

  @override
  void initState() {
    super.initState();
    _glassMonthPicker.addListener(_toggle);
  }

  void _toggle() {
    _morph.animateWith(
      SpringSimulation(
        _spring,
        _morph.value,
        _glassMonthPicker.value ? 1 : 0,
        _morph.velocity,
      ),
    );
  }

  @override
  void didUpdateWidget(_LiquidTabBar old) {
    super.didUpdateWidget(old);
    // Switching tabs puts the bar back — after this frame, since this runs
    // mid-build and the notifier has listeners of its own to rebuild.
    if (old.currentBranch != widget.currentBranch && _glassMonthPicker.value) {
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => _glassMonthPicker.value = false,
      );
    }
  }

  @override
  void dispose() {
    _glassMonthPicker.removeListener(_toggle);
    _morph.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final selected = widget.tabs.indexWhere(
      (t) => t.branch == widget.currentBranch,
    );
    final accent = Theme.of(context).colorScheme.secondary;
    final tone = AppSurface.of(context).tone;
    return RepaintBoundary(
      child: SafeArea(
        top: false,
        minimum: const EdgeInsets.only(bottom: 8),
        // Centred at a phone-like width on a wide phone, as the sheets that
        // grow out of it are. (A tablet has the rail instead.)
        child: Align(
          heightFactor: 1,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: kGlassBarMaxWidth),
            child: Padding(
              // Room for whoever holds the ➕, so a page's last row and its own
              // buttons end clear of them.
              padding: EdgeInsets.fromLTRB(
                kGlassBarSide,
                math.max(
                  0,
                  (ThemeEffects.of(context)?.holder?.above ?? 0) -
                      _LiquidTabBar.height / 2 -
                      8,
                ),
                kGlassBarSide,
                0,
              ),
              child: AnimatedBuilder(
                animation: Listenable.merge([_morph, GlassBarMorph.progress]),
                builder: (context, _) {
                  final t = _morph.value;
                  final open = t.clamp(0.0, 1.0);
                  // A sheet grown out of the bar: the bar's glass hands over to
                  // the sheet's (fading out as that fades in), and the tabs and
                  // the ➕ clear away.
                  final sheet = GlassBarMorph.progress.value;
                  final handedOver = sheet != null;
                  final sheetOpen = (sheet ?? 0).clamp(0.0, 1.0);
                  final away = math.max(open, sheetOpen);
                  final ownGlass = handedOver
                      ? 1 -
                            Curves.easeIn.transform(
                              (sheetOpen / 0.3).clamp(0, 1),
                            )
                      : 1.0;
                  final height =
                      _LiquidTabBar.height +
                      (_LiquidTabBar._panel - _LiquidTabBar.height) * t;
                  final tabsOut = Curves.easeOut.transform(
                    (away * 1.8).clamp(0.0, 1.0),
                  );
                  final panelIn = Curves.easeOut.transform(
                    ((open - 0.3) / 0.7).clamp(0.0, 1.0),
                  );
                  final body = Stack(
                    children: [
                      // The ➕'s light on the capsule's near end.
                      if (away < 1)
                        Positioned.fill(
                          child: IgnorePointer(
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                gradient: RadialGradient(
                                  center: const Alignment(1.05, 0.15),
                                  radius: 2.2,
                                  colors: [
                                    accent.withValues(alpha: 0.3 * (1 - away)),
                                    accent.withValues(alpha: 0),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                      if (tabsOut < 1)
                        Positioned(
                          left: 0,
                          right: 0,
                          bottom: 0,
                          height: _LiquidTabBar.height,
                          child: Opacity(
                            opacity: 1 - tabsOut,
                            child: Transform.scale(
                              scale: 1 - 0.18 * tabsOut,
                              child: _tabs(context, selected),
                            ),
                          ),
                        ),
                      if (panelIn > 0)
                        Positioned(
                          left: 0,
                          right: 0,
                          top: 0,
                          height: _LiquidTabBar._panel,
                          child: Opacity(
                            opacity: panelIn,
                            child: Transform.translate(
                              offset: Offset(0, 14 * (1 - panelIn)),
                              child: const _GlassMonthPanel(),
                            ),
                          ),
                        ),
                    ],
                  );
                  const addExtent = _LiquidTabBar.height + kGlassAddGap;
                  return Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Expanded(
                        child: _NavHoldToEdit(
                          // Not while the bar is the month picker or a sheet.
                          enabled: widget.onHoldEdit != null && away <= 0,
                          onTriggered: (bar) {
                            final w = bar.width / widget.tabs.length;
                            widget.onHoldEdit!(bar, [
                              for (var i = 0; i < widget.tabs.length; i++)
                                Rect.fromLTWH(
                                  bar.left + w * i,
                                  bar.top,
                                  w,
                                  bar.height,
                                ),
                            ]);
                          },
                          child: SizedBox(
                            height: height,
                            child: ownGlass <= 0
                                ? body
                                : Opacity(
                                    opacity: ownGlass,
                                    // Opening into the picker, the clear lens of
                                    // the bar thickens into a sheet's frost — the
                                    // month grid is something to read, and through
                                    // clear glass the page behind read through it.
                                    child: SnowyCard(
                                      radius: 32 - 4 * open,
                                      fixed: true,
                                      child: LiquidGlass(
                                        borderRadius: BorderRadius.circular(
                                          32 - 4 * open,
                                        ),
                                        frost: Color.lerp(
                                          tone.barFrost,
                                          tone.sheetFrost,
                                          open,
                                        ),
                                        blur:
                                            GlassStyle.barBlur +
                                            (24 - GlassStyle.barBlur) * open,
                                        refraction: open > 0.95
                                            ? 0
                                            : 18 * (1 - open),
                                        light: (1 - open / 0.85).clamp(
                                          0.0,
                                          1.0,
                                        ),
                                        child: body,
                                      ),
                                    ),
                                  ),
                          ),
                        ),
                      ),
                      // The ➕ slides away while the bar is the picker or a sheet.
                      ClipRect(
                        clipper: const _SnowRoomClipper(),
                        child: SizedBox(
                          width: addExtent * (1 - away),
                          height: _LiquidTabBar.height,
                          child: away >= 1
                              ? null
                              : OverflowBox(
                                  alignment: Alignment.centerRight,
                                  minWidth: addExtent,
                                  maxWidth: addExtent,
                                  child: Padding(
                                    padding: const EdgeInsets.only(
                                      left: kGlassAddGap,
                                    ),
                                    // Coming back, it swells up out of a
                                    // smaller disc and runs a touch past its
                                    // size before settling — a pop, not a
                                    // slide out from under the capsule.
                                    child: Opacity(
                                      opacity: Curves.easeOut.transform(
                                        ((1 - away) * 1.6).clamp(0.0, 1.0),
                                      ),
                                      child: Transform.scale(
                                        scale:
                                            0.5 +
                                            0.5 *
                                                Curves.easeOutBack.transform(
                                                  (1 - away).clamp(0.0, 1.0),
                                                ),
                                        child: AddHolder(
                                          child: SnowyCard(
                                            radius: _LiquidTabBar.height / 2,
                                            fixed: true,
                                            child: widget.add,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                        ),
                      ),
                    ],
                  );
                },
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// Where a finger dragging along the tabs holds the droplet, in tabs
  /// (0 = the first tab's centre). Null when nobody is dragging.
  double? _scrub;

  /// The tab under a [_scrub], whose glyph lights up as the droplet passes.
  int? get _scrubTab => _scrub?.round().clamp(0, widget.tabs.length - 1);

  double _tabAt(double dx, double itemWidth, bool rtl) {
    final n = widget.tabs.length;
    var t = dx / itemWidth - 0.5;
    if (rtl) t = n - 1 - t;
    // A little give past either end, like a rubber band.
    if (t < 0) t = -math.sqrt(-t) * 0.25;
    if (t > n - 1) t = n - 1 + math.sqrt(t - n + 1) * 0.25;
    return t;
  }

  void _scrubTo(double t) {
    final before = _scrubTab;
    setState(() => _scrub = t);
    if (_scrubTab != before) HapticFeedback.selectionClick();
  }

  void _endScrub() {
    final tab = _scrubTab;
    if (tab == null) return;
    setState(() => _scrub = null);
    widget.onSelect(widget.tabs[tab].branch);
  }

  Widget _tabs(BuildContext context, int selected) {
    return LayoutBuilder(
      builder: (context, box) {
        final itemWidth = box.maxWidth / widget.tabs.length;
        final rtl = Directionality.of(context) == ui.TextDirection.rtl;
        final shown = _scrubTab ?? selected;
        return GestureDetector(
          // Drag along the bar to scrub between tabs: the droplet lifts
          // under the finger and drops into the tab it's let go over. A
          // hold without moving still opens the bar editor.
          onHorizontalDragStart: (d) {
            HapticFeedback.lightImpact();
            _scrubTo(_tabAt(d.localPosition.dx, itemWidth, rtl));
          },
          onHorizontalDragUpdate: (d) =>
              _scrubTo(_tabAt(d.localPosition.dx, itemWidth, rtl)),
          onHorizontalDragEnd: (_) => _endScrub(),
          onHorizontalDragCancel: _endScrub,
          child: Stack(
            children: [
              if (selected >= 0 || _scrub != null)
                _LiquidDroplet(
                  index: selected < 0 ? 0 : selected,
                  itemWidth: itemWidth,
                  color: AppSurface.of(context).tone.selected,
                  drag: _scrub,
                  count: widget.tabs.length,
                ),
              Row(
                children: [
                  for (var i = 0; i < widget.tabs.length; i++)
                    Expanded(
                      child: _LiquidTab(
                        tab: widget.tabs[i],
                        selected: i == shown,
                        showLabel: widget.showLabels,
                        onTap: () => widget.onSelect(widget.tabs[i].branch),
                      ),
                    ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }
}

/// The month picker the tab bar grows into: "‹ year ›" over a 4×3 grid of
/// months, and a way back to this month.
class _GlassMonthPanel extends ConsumerStatefulWidget {
  const _GlassMonthPanel();

  @override
  ConsumerState<_GlassMonthPanel> createState() => _GlassMonthPanelState();
}

class _GlassMonthPanelState extends ConsumerState<_GlassMonthPanel> {
  late int _year = ref.read(selectedMonthProvider).year;

  void _pick(DateTime month) {
    HapticFeedback.selectionClick();
    ref.read(selectedMonthProvider.notifier).state = month;
    _glassMonthPicker.value = false;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final selected = ref.watch(selectedMonthProvider);
    final startDay = ref.watch(budgetStartDayProvider);
    final current = budgetPeriodAnchorFor(DateTime.now(), startDay);
    final canGoForward = _year < current.year;

    Widget chevron(IconData icon, String tip, VoidCallback? onTap) =>
        IconButton(
          tooltip: tip,
          onPressed: onTap,
          icon: AppIcon(icon, size: 22),
          style: IconButton.styleFrom(foregroundColor: cs.onSurface),
        );

    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
      child: Column(
        children: [
          Row(
            children: [
              chevron(
                Icons.chevron_left_rounded,
                tr('Previous year'),
                () => setState(() => _year--),
              ),
              Expanded(
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 180),
                  transitionBuilder: (child, a) => FadeTransition(
                    opacity: a,
                    child: ScaleTransition(
                      scale: Tween<double>(begin: 0.85, end: 1).animate(a),
                      child: child,
                    ),
                  ),
                  child: Text(
                    '$_year',
                    key: ValueKey(_year),
                    textAlign: TextAlign.center,
                    style: theme.textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.w800,
                      letterSpacing: -0.5,
                    ),
                  ),
                ),
              ),
              chevron(
                Icons.chevron_right_rounded,
                tr('Next year'),
                canGoForward ? () => setState(() => _year++) : null,
              ),
            ],
          ),
          const SizedBox(height: 8),
          for (var row = 0; row < 3; row++) ...[
            if (row > 0) const SizedBox(height: 8),
            Row(
              children: [
                for (var col = 0; col < 4; col++) ...[
                  if (col > 0) const SizedBox(width: 8),
                  Expanded(
                    child: _monthCell(
                      context,
                      DateTime(_year, row * 4 + col + 1),
                      selected: selected,
                      current: current,
                    ),
                  ),
                ],
              ],
            ),
          ],
          const Spacer(),
          SizedBox(
            height: 40,
            width: double.infinity,
            child: TextButton.icon(
              onPressed: selected == current ? null : () => _pick(current),
              icon: const AppIcon(Icons.today_rounded, size: 18),
              label: const Tr('This month'),
            ),
          ),
        ],
      ),
    );
  }

  Widget _monthCell(
    BuildContext context,
    DateTime month, {
    required DateTime selected,
    required DateTime current,
  }) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final tone = AppSurface.of(context).tone;
    final isSelected = month == selected;
    final isCurrent = month == current;
    final disabled = month.isAfter(current);
    return SizedBox(
      height: 42,
      child: Material(
        color: isSelected ? cs.secondary : tone.fill,
        shape: StadiumBorder(
          side: isCurrent && !isSelected
              ? BorderSide(color: cs.secondary, width: 1.4)
              : BorderSide.none,
        ),
        child: InkWell(
          customBorder: const StadiumBorder(),
          onTap: disabled ? null : () => _pick(month),
          child: Center(
            child: Text(
              DateFormat('MMM').format(month),
              style: theme.textTheme.titleSmall?.copyWith(
                fontWeight: isSelected ? FontWeight.w800 : FontWeight.w600,
                color: isSelected
                    ? Colors.white
                    : disabled
                    ? cs.onSurface.withValues(alpha: 0.3)
                    : cs.onSurface,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// While the tab bar is the month picker: a dim over the page that folds it
/// back on a tap anywhere, and Back folds it too.
class _GlassMonthScrim extends StatelessWidget {
  const _GlassMonthScrim();

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<bool>(
      valueListenable: _glassMonthPicker,
      builder: (context, open, _) => PopScope(
        canPop: !open,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop) _glassMonthPicker.value = false;
        },
        child: IgnorePointer(
          ignoring: !open,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => _glassMonthPicker.value = false,
            child: AnimatedOpacity(
              opacity: open ? 1 : 0,
              duration: const Duration(milliseconds: 240),
              child: const ColoredBox(
                color: Color(0x59000000),
                child: SizedBox.expand(),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
