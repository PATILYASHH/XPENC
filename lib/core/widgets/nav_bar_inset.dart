import 'package:flutter/widgets.dart';

import '../theme/glass.dart' show AppSurface;

/// The app draws edge-to-edge, so the system nav bar (3-button or gesture
/// pill) sits over the bottom of every screen. A scroll view with no
/// explicit padding adds that inset on its own — giving it any `padding:`
/// switches that off, and the last ~48dp can never be scrolled into view
/// (#137). These put it back.
///
/// Always safe to apply: wherever something above already consumed the
/// inset (the shell's bottom nav bar, a `SafeArea`, a sheet with
/// `useSafeArea`), `MediaQuery.paddingOf(...).bottom` is already 0 there.
extension NavBarInset on EdgeInsets {
  EdgeInsets plusNavBar(BuildContext context) =>
      copyWith(bottom: bottom + MediaQuery.paddingOf(context).bottom);
}

/// The sliver form of [NavBarInset] — a `CustomScrollView` never adds the
/// inset itself, so its last sliver should be this.
class NavBarInsetSliver extends StatelessWidget {
  const NavBarInsetSliver({super.key});

  @override
  Widget build(BuildContext context) => SliverToBoxAdapter(
    child: SizedBox(height: MediaQuery.paddingOf(context).bottom),
  );
}

// ── The Glass top bar ─────────────────────────────────────────────────────
//
// Under Glass the shell's tabs scroll *under* a floating glass top bar, so
// the shell hands each tab a top inset (`MediaQuery.paddingOf(...).top`):
// status bar + bar + the large-title row (Glass only; a theme on ice has no
// title). Everywhere else that inset is 0 (the shell's own bar sits above
// the body), so all of these are no-ops outside Glass.

/// The large-title row's height — the part of the Glass top inset that
/// collapses away as a tab scrolls.
const double glassLargeTitleExtent = 52;

/// [glassLargeTitleExtent] where there is a large title: none on ice.
double largeTitleExtentOf(BuildContext context) =>
    AppSurface.of(context).isIce ? 0 : glassLargeTitleExtent;

extension TopBarPadding on EdgeInsets {
  /// Adds the Glass top inset — for a plain scroll view's own padding.
  EdgeInsets plusTopBar(BuildContext context) =>
      copyWith(top: top + MediaQuery.paddingOf(context).top);
}

/// The first sliver of a tab's `CustomScrollView` under Glass: a clear,
/// pinned spacer the height of the top bar and large title, which shrinks to
/// just the bar as the tab scrolls — so a pinned header after it (the
/// Transactions filter row) ends up right under the bar, not under the
/// space the large title left behind.
class TopBarInsetSliver extends StatelessWidget {
  const TopBarInsetSliver({super.key});

  @override
  Widget build(BuildContext context) {
    final top = MediaQuery.paddingOf(context).top;
    if (top == 0) return const SliverToBoxAdapter(child: SizedBox.shrink());
    final collapsed = top - largeTitleExtentOf(context);
    return SliverPersistentHeader(
      pinned: true,
      delegate: _TopInsetDelegate(max: top, min: collapsed < 0 ? 0 : collapsed),
    );
  }
}

class _TopInsetDelegate extends SliverPersistentHeaderDelegate {
  _TopInsetDelegate({required this.max, required this.min});

  final double max;
  final double min;

  @override
  double get maxExtent => max;

  @override
  double get minExtent => min;

  @override
  Widget build(BuildContext context, double shrink, bool overlaps) =>
      const SizedBox.expand();

  @override
  bool shouldRebuild(_TopInsetDelegate old) => old.max != max || old.min != min;
}

/// For a tab whose scroll view isn't the shell's own child (Persons' pages
/// sit inside a horizontal pager, so their scrolls never reach the shell as
/// its own): tells the Glass top bar how far the tab has scrolled, in the
/// same terms as a scroll offset — `glassLargeTitleExtent` and up keeps the
/// title small in the bar.
class TopBarScrollNotification extends Notification {
  const TopBarScrollNotification(this.pixels);

  final double pixels;
}

/// Whether [context] is in a shell tab that isn't showing — go_router keeps
/// those built, offstage, and a list there reflowing as its data loads must
/// not move the showing tab's title.
bool inHiddenTab(BuildContext? context) {
  var hidden = false;
  context?.visitAncestorElements((e) {
    final w = e.widget;
    if (w is Offstage && w.offstage) hidden = true;
    return !hidden;
  });
  return hidden;
}
