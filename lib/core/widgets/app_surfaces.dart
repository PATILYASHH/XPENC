import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app_icons.dart';
import '../icon_packs/logo_glyph.dart';
import '../icon_packs/logo_library.dart';
import '../layout/desktop.dart';
import '../theme/app_motion.dart';
import '../theme/glass.dart';
import '../theme/snowy_card.dart';
import '../theme/theme_shape.dart';
import '../theme/zoom_origin.dart';
import 'glass_sheet.dart';
import 'nav_bar_inset.dart';
import 'sharp_glyphs.dart';

export 'glass_sheet.dart' show GlassBarScope, GlassSheetRoute;

/// Pass as `persist:` on every [SnackBar] that has an `action` (Undo, Edit,
/// Review…).
///
/// Flutter 3.38 (CI builds with 3.38.9) defaults `SnackBar.persist` to
/// `action != null`, so a snackbar with a button never timed out: "Saved
/// €21.99 · Edit" sat over every screen until the app was killed (GitHub
/// #220). Older Flutter kept one up only while a screen reader was on, so
/// TalkBack users have time to reach the button; this keeps that and lets
/// it time out for everyone else. `test/snack_bar_persist_test.dart` fails
/// any SnackBar with an action that doesn't set `persist`.
bool get snackBarWithActionPersists => WidgetsBinding
    .instance
    .platformDispatcher
    .accessibilityFeatures
    .accessibleNavigation;

/// The app's card. Outside Glass it *is* a [Card] — same arguments, same
/// result. Under Glass it becomes a frosted [GlassPane] that blurs the
/// wallpaper behind it.
///
/// Use this instead of [Card] everywhere in `lib/`, or that card stays an
/// opaque slab when Glass is on.
class AppCard extends StatelessWidget {
  const AppCard({
    super.key,
    this.child,
    this.margin,
    this.clipBehavior,
    this.shape,
    this.color,
  });

  final Widget? child;
  final EdgeInsetsGeometry? margin;
  final Clip? clipBehavior;
  final ShapeBorder? shape;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final cardTheme = Theme.of(context).cardTheme;
    final resolved = shape ?? cardTheme.shape;
    final radius = resolved is RoundedRectangleBorder
        ? resolved.borderRadius.resolve(Directionality.of(context))
        : BorderRadius.circular(AppSurface.of(context).isGlass ? 26 : 12);

    if (!AppSurface.of(context).isGlass) {
      return SnowyCard(
        radius: radius.topLeft.x,
        margin: margin ?? cardTheme.margin ?? const EdgeInsets.all(4),
        child: Card(
          margin: margin,
          clipBehavior: clipBehavior,
          shape: shape,
          color: color,
          // Inside the card's margin, so a page zooms out of the card itself.
          child: ZoomSource(radius: radius.topLeft.x, child: child),
        ),
      );
    }

    return Semantics(
      container: true,
      child: Padding(
        padding: margin ?? cardTheme.margin ?? EdgeInsets.zero,
        child: SnowyCard(
          radius: radius.topLeft.x,
          child: ZoomSource(
            radius: radius.topLeft.x,
            child: GlassPane(
              borderRadius: radius,
              tint: color,
              // A transparent Material so ink splashes from the card's
              // InkWells/ListTiles still have somewhere to draw, as on a Card.
              child: Material(type: MaterialType.transparency, child: child),
            ),
          ),
        ),
      ),
    );
  }
}

/// [Icon], with the same arguments. Under Glass, the chrome glyphs swap for
/// their SF-Symbols-style Cupertino counterparts (see [_glassGlyphs]);
/// anything without one — category icons included — stays as given. Under
/// a theme with [ThemeShape.sharpIcons] (Noir) a rounded glyph turns
/// square-cornered instead (see [sharpGlyphs]).
class AppIcon extends StatelessWidget {
  const AppIcon(this.icon, {super.key, this.size, this.color});

  final IconData? icon;
  final double? size;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final glass = AppSurface.of(context).isGlass;
    if (icon != null && !glass && ThemeShape.of(context).sharpIcons) {
      return Icon(sharpGlyphs[icon] ?? icon, size: size, color: color);
    }
    final glyph = icon == null || !glass ? null : _glassGlyphs[icon];
    if (glyph == null) return Icon(icon, size: size, color: color);
    final (data, scale) = glyph;
    final base = size ?? IconTheme.of(context).size ?? 24;
    // A disclosure chevron is a quiet grey on iOS, never the tint colour —
    // unless the call site asked for a colour of its own.
    final quiet = data == CupertinoIcons.chevron_forward && color == null;
    return Icon(
      data,
      size: base * scale,
      color: quiet ? AppSurface.of(context).tone.quiet : color,
    );
  }
}

/// `AppIcon(AppIcons.resolve(iconKey), size: size, color: color)` for an icon
/// key that may be a user's own emoji (see [AppIcons.emojiOf]) — a
/// category's. An emoji keeps its own colours; [color] only tints an icon.
class KeyIcon extends StatelessWidget {
  const KeyIcon(this.iconKey, {super.key, this.size, this.color});

  final String iconKey;
  final double? size;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    if (AppIcons.isLogo(iconKey)) {
      return LogoGlyph(iconKey, size: size ?? IconTheme.of(context).size ?? 24);
    }
    final emoji = AppIcons.emojiOf(iconKey);
    if (emoji == null) {
      return AppIcon(AppIcons.resolve(iconKey), size: size, color: color);
    }
    return EmojiGlyph(
      emoji,
      size: size ?? IconTheme.of(context).size ?? 24,
      color: color,
    );
  }
}

/// An emoji in the same [size] square an [Icon] takes, so it stands in for
/// one without shifting the row around it. [color] only shows on a plain
/// character (a letter, a ₹) — colour emoji ignore it.
class EmojiGlyph extends StatelessWidget {
  const EmojiGlyph(this.emoji, {required this.size, this.color, super.key});

  final String emoji;
  final double size;
  final Color? color;

  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: size,
    child: Center(
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Text(
          emoji,
          maxLines: 1,
          textScaler: TextScaler.noScaling,
          style: TextStyle(fontSize: size * 0.85, height: 1.15, color: color),
        ),
      ),
    ),
  );
}

/// [ListTile], with the same arguments. Under Glass a leading [AppIcon]
/// sits on a glossy [GlassIconTile], iOS Settings–style; everything else
/// (and every other theme) is a plain ListTile.
class AppListTile extends StatelessWidget {
  const AppListTile({
    super.key,
    this.leading,
    this.title,
    this.subtitle,
    this.trailing,
    this.onTap,
    this.onLongPress,
    this.contentPadding,
    this.selected = false,
    this.shape,
    this.dense,
    this.isThreeLine = false,
    this.enabled = true,
  });

  final Widget? leading;
  final Widget? title;
  final Widget? subtitle;
  final Widget? trailing;
  final GestureTapCallback? onTap;
  final GestureLongPressCallback? onLongPress;
  final EdgeInsetsGeometry? contentPadding;
  final bool selected;
  final ShapeBorder? shape;
  final bool? dense;
  final bool isThreeLine;
  final bool enabled;

  // A row is a zoom source of its own: a page opened from a row in a grouped
  // card grows out of that row, not the whole card.
  @override
  Widget build(BuildContext context) => ZoomSource(
    radius: 0,
    child: ListTile(
      leading: glassLeadingTile(context, leading),
      title: title,
      subtitle: subtitle,
      trailing: trailing,
      onTap: onTap,
      onLongPress: onLongPress,
      contentPadding: contentPadding,
      selected: selected,
      shape: shape,
      dense: dense,
      isThreeLine: isThreeLine,
      enabled: enabled,
    ),
  );
}

/// [SwitchListTile], with the same arguments; its [secondary] gets the same
/// Glass tile as [AppListTile]'s leading icon.
class AppSwitchListTile extends StatelessWidget {
  const AppSwitchListTile({
    required this.value,
    required this.onChanged,
    super.key,
    this.title,
    this.subtitle,
    this.secondary,
    this.contentPadding,
  });

  final bool value;
  final ValueChanged<bool>? onChanged;
  final Widget? title;
  final Widget? subtitle;
  final Widget? secondary;
  final EdgeInsetsGeometry? contentPadding;

  @override
  Widget build(BuildContext context) => SwitchListTile(
    value: value,
    // A light tick as the switch flips — on the same frame as the thumb
    // starts to move, so the two read as one event.
    onChanged: onChanged == null
        ? null
        : (v) {
            HapticFeedback.selectionClick();
            onChanged!(v);
          },
    title: title,
    subtitle: subtitle,
    secondary: glassLeadingTile(context, secondary),
    contentPadding: contentPadding,
  );
}

/// Under Glass, a row's leading [AppIcon] on a glossy tile: its own colour
/// when it has a real one, else a stable colour from iOS's system palette
/// (a grey "muted" icon colour would make a column of grey tiles).
Widget? glassLeadingTile(BuildContext context, Widget? leading) {
  if (leading is KeyIcon && AppSurface.of(context).isGlass) {
    if (AppIcons.isLogo(leading.iconKey)) {
      return LogoTile(leading.iconKey, extent: 30);
    }
    final emoji = AppIcons.emojiOf(leading.iconKey);
    if (emoji == null) {
      leading = AppIcon(
        AppIcons.resolve(leading.iconKey),
        size: leading.size,
        color: leading.color,
      );
    } else {
      return GlassIconTile(
        color: leading.color ?? GlassIconTile.forIcon(null),
        extent: 30,
        child: EmojiGlyph(emoji, size: 19),
      );
    }
  }
  if (leading is! AppIcon || !AppSurface.of(context).isGlass) return leading;
  final own = leading.color;
  final vivid = own != null && HSLColor.fromColor(own).saturation > 0.25;
  return GlassIconTile(
    color: vivid ? own : GlassIconTile.forIcon(leading.icon),
    extent: 30,
    child: AppIcon(leading.icon, size: 17, color: Colors.white),
  );
}

/// [AppBar], with the same arguments. Under Glass the actions are gathered
/// into one floating glass capsule (iOS groups toolbar buttons the same
/// way); elsewhere they lay out exactly as on a plain AppBar.
///
/// On a PC ([DesktopLayout]) a page the sidebar leads to has no back arrow:
/// it's somewhere you went, not something to go back from. On a tablet such
/// a page has the ☰ there instead ([navMenuLeading]).
class AppTopBar extends StatelessWidget implements PreferredSizeWidget {
  const AppTopBar({
    super.key,
    this.leading,
    this.automaticallyImplyLeading = true,
    this.title,
    this.actions,
    this.bottom,
    this.backgroundColor,
    this.iconTheme,
  });

  final Widget? leading;
  final bool automaticallyImplyLeading;
  final Widget? title;
  final List<Widget>? actions;
  final PreferredSizeWidget? bottom;
  final Color? backgroundColor;
  final IconThemeData? iconTheme;

  /// What [AppBar] reports for the same arguments.
  @override
  Size get preferredSize =>
      Size.fromHeight(kToolbarHeight + (bottom?.preferredSize.height ?? 0));

  @override
  Widget build(BuildContext context) {
    final actions = this.actions;
    return AppBar(
      leading:
          leading ??
          (automaticallyImplyLeading ? navMenuLeading(context) : null),
      automaticallyImplyLeading:
          automaticallyImplyLeading && impliesBackArrow(context),
      title: title,
      actions: actions == null || actions.isEmpty
          ? actions
          : [GlassActionGroup(children: actions)],
      bottom: bottom,
      backgroundColor: backgroundColor,
      iconTheme: iconTheme,
      flexibleSpace: AppSurface.of(context).isGlass
          ? const GlassScrollEdge()
          : null,
    );
  }
}

/// Glass's scroll edge, for a page's own top bar (an [AppBar]'s or
/// [SliverAppBar]'s `flexibleSpace`; [AppTopBar] adds it itself). The bar is
/// clear glass over the page, so once content scrolls up to it — under it,
/// on a pinned [SliverAppBar] — a veil gathers behind the bar's title and
/// buttons and runs a little way past its foot, so the content dissolves
/// into the top of the screen instead of reading through the title or
/// ending on a hard line. It follows the scroll offset, deepening over the
/// first few points of scroll, rather than snapping on. Draws nothing
/// outside Glass, or while the page sits at its top.
class GlassScrollEdge extends StatefulWidget {
  const GlassScrollEdge({super.key});

  /// How far past the bar's foot the veil fades out.
  static const double fade = 30;

  @override
  State<GlassScrollEdge> createState() => _GlassScrollEdgeState();
}

class _GlassScrollEdgeState extends State<GlassScrollEdge> {
  ScrollNotificationObserverState? _observer;

  /// 0 at the top of the page, 1 once there's content under the bar.
  double _under = 0;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _observer?.removeListener(_onScroll);
    _observer = ScrollNotificationObserver.maybeOf(context)
      ?..addListener(_onScroll);
  }

  @override
  void dispose() {
    _observer?.removeListener(_onScroll);
    super.dispose();
  }

  // The same scrolls an AppBar counts as "scrolled under": the page's own
  // vertical list, not a carousel or a list nested inside it.
  void _onScroll(ScrollNotification n) {
    if (n is! ScrollUpdateNotification ||
        n.depth != 0 ||
        n.metrics.axisDirection != AxisDirection.down) {
      return;
    }
    final under = (n.metrics.extentBefore / 24).clamp(0.0, 1.0);
    if (under != _under) setState(() => _under = under);
  }

  @override
  Widget build(BuildContext context) {
    final surface = AppSurface.of(context);
    if (!surface.isGlass || _under <= 0) return const SizedBox.expand();
    return IgnorePointer(
      child: CustomPaint(
        size: Size.infinite,
        painter: _ScrollEdgePainter(
          strength: _under,
          veil: surface.tone.isDark
              ? const Color(0xFF000000)
              : const Color(0xFFF4F5FA),
        ),
      ),
    );
  }
}

/// The veil: near-solid behind the status bar, still deep at the bar's
/// foot, clear [GlassScrollEdge.fade] below it — painted past the bar's own
/// box, over the top of the page (the bar paints after the page; nothing
/// clips its flexible space).
class _ScrollEdgePainter extends CustomPainter {
  _ScrollEdgePainter({required this.strength, required this.veil});

  final double strength;
  final Color veil;

  @override
  void paint(Canvas canvas, Size size) {
    const fade = GlassScrollEdge.fade;
    final rect = Rect.fromLTWH(0, 0, size.width, size.height + fade);
    // Eased below the foot, not a straight ramp, whose end reads as an edge
    // of its own.
    final foot = size.height / rect.height;
    double below(double t) => foot + (1 - foot) * t;
    canvas.drawRect(
      rect,
      Paint()
        ..shader = ui.Gradient.linear(
          rect.topCenter,
          rect.bottomCenter,
          [
            veil.withValues(alpha: 0.96 * strength),
            veil.withValues(alpha: 0.9 * strength),
            veil.withValues(alpha: 0.5 * strength),
            veil.withValues(alpha: 0.16 * strength),
            veil.withValues(alpha: 0),
          ],
          [0, foot, below(0.35), below(0.7), 1],
        ),
    );
  }

  @override
  bool shouldRepaint(_ScrollEdgePainter old) =>
      old.strength != strength || old.veil != veil;
}

/// A search field that lives *in* a Glass top bar, taking the title's place:
/// no box of its own — the bar's glass is its surface — just a search glyph,
/// the text, and a hint.
///
/// It takes focus itself once it's on screen rather than through
/// `TextField.autofocus`, which does nothing when the page already has a
/// focused node — and then the keyboard never comes up.
class GlassSearchField extends StatefulWidget {
  const GlassSearchField({
    required this.controller,
    required this.onChanged,
    this.hint = 'Search',
    this.autofocus = true,
    super.key,
  });

  final TextEditingController controller;
  final ValueChanged<String> onChanged;
  final String hint;
  final bool autofocus;

  @override
  State<GlassSearchField> createState() => _GlassSearchFieldState();
}

class _GlassSearchFieldState extends State<GlassSearchField> {
  final _focus = FocusNode(debugLabel: 'GlassSearchField');

  @override
  void initState() {
    super.initState();
    if (widget.autofocus) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _focus.requestFocus();
      });
    }
  }

  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    const none = OutlineInputBorder(borderSide: BorderSide.none);
    return TextField(
      controller: widget.controller,
      focusNode: _focus,
      onChanged: widget.onChanged,
      textInputAction: TextInputAction.search,
      cursorColor: cs.secondary,
      style: theme.textTheme.bodyLarge?.copyWith(
        fontSize: 17,
        fontWeight: FontWeight.w500,
        letterSpacing: -0.3,
      ),
      decoration: InputDecoration(
        isDense: true,
        filled: false,
        hintText: widget.hint,
        hintStyle: theme.textTheme.bodyLarge?.copyWith(
          fontSize: 17,
          color: cs.onSurfaceVariant.withValues(alpha: 0.75),
          letterSpacing: -0.3,
        ),
        prefixIcon: AppIcon(
          CupertinoIcons.search,
          size: 19,
          color: cs.onSurfaceVariant,
        ),
        prefixIconConstraints: const BoxConstraints(minWidth: 40),
        contentPadding: const EdgeInsets.symmetric(vertical: 12),
        border: none,
        enabledBorder: none,
        focusedBorder: none,
      ),
    );
  }
}

/// A row of top-bar actions — one glass capsule under Glass, a plain row
/// otherwise.
class GlassActionGroup extends StatelessWidget {
  const GlassActionGroup({required this.children, super.key});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final row = Row(mainAxisSize: MainAxisSize.min, children: children);
    if (!AppSurface.of(context).isGlass) return row;
    return Padding(
      padding: const EdgeInsets.only(right: 12, left: 4),
      child: Center(
        child: SizedBox(
          height: 42,
          child: LiquidGlass(
            // Top bars sit on the still wallpaper; no backdrop pass needed.
            backdrop: false,
            child: IconButtonTheme(
              data: IconButtonThemeData(
                style: IconButton.styleFrom(
                  iconSize: 21,
                  minimumSize: const Size(40, 40),
                  padding: const EdgeInsets.all(8),
                  visualDensity: VisualDensity.compact,
                ),
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 1),
                child: row,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// [showModalBottomSheet], with the same arguments. Under Glass the sheet is
/// a floating pane of Liquid Glass inset from the screen edges, as on iOS,
/// that grows out of the tab bar (see [GlassSheetRoute]) — always on the root
/// navigator, so it sits above that bar; [useRootNavigator] and [shape] only
/// apply outside Glass.
Future<T?> showAppSheet<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  bool isScrollControlled = false,
  bool? showDragHandle,
  bool useRootNavigator = false,
  ShapeBorder? shape,
  bool useSafeArea = false,
}) {
  // A PC screen has no bottom edge in reach to slide a sheet up from: the
  // same content opens as a dialog in the middle of the page instead.
  if (DesktopLayout.of(context)) {
    return showAppDialog<T>(
      context: context,
      builder: (dialogContext) => Dialog(
        insetPadding: const EdgeInsets.symmetric(horizontal: 48, vertical: 40),
        clipBehavior: Clip.antiAlias,
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: 560,
            maxHeight: MediaQuery.sizeOf(dialogContext).height * 0.85,
          ),
          // A sheet built to sit under a drag handle starts at its very top;
          // in a dialog the handle's room becomes plain padding.
          child: Padding(
            padding: EdgeInsets.only(top: showDragHandle == true ? 20 : 0),
            child: Builder(builder: builder),
          ),
        ),
      ),
    );
  }
  if (!AppSurface.of(context).isGlass) {
    return showModalBottomSheet<T>(
      context: context,
      builder: builder,
      isScrollControlled: isScrollControlled,
      showDragHandle: showDragHandle,
      useRootNavigator: useRootNavigator,
      shape: shape,
      useSafeArea: useSafeArea,
      // Classic: up a little quicker than Material's 250 ms, down quicker.
      sheetAnimationStyle: AppMotion.isBrisk(context)
          ? const AnimationStyle(
              duration: Duration(milliseconds: 200),
              reverseDuration: Duration(milliseconds: 150),
            )
          : null,
    );
  }
  return pushGlassSheet<T>(
    context: context,
    builder: builder,
    isScrollControlled: isScrollControlled,
    showHandle: showDragHandle ?? false,
    useSafeArea: useSafeArea,
  );
}

/// [showDialog], with the same arguments. Under Glass the page behind
/// frosts over while the dialog is open.
Future<T?> showAppDialog<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  bool barrierDismissible = true,
}) {
  if (!AppSurface.of(context).isGlass) {
    return showDialog<T>(
      context: context,
      builder: builder,
      barrierDismissible: barrierDismissible,
    );
  }
  final navigator = Navigator.of(context, rootNavigator: true);
  return navigator.push(
    _GlassDialogRoute<T>(
      context: context,
      builder: builder,
      barrierColor:
          Theme.of(context).dialogTheme.barrierColor ??
          AppSurface.of(context).tone.barrier,
      barrierDismissible: barrierDismissible,
      barrierLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
      themes: InheritedTheme.capture(from: context, to: navigator.context),
    ),
  );
}

class _GlassDialogRoute<T> extends DialogRoute<T> {
  _GlassDialogRoute({
    required super.context,
    required super.builder,
    super.barrierColor,
    super.barrierDismissible,
    super.barrierLabel,
    super.themes,
  });

  @override
  Widget buildModalBarrier() =>
      _BlurIn(animation: animation!, child: super.buildModalBarrier());

  @override
  Duration get transitionDuration => const Duration(milliseconds: 280);

  @override
  Duration get reverseTransitionDuration => const Duration(milliseconds: 160);

  // iOS's alert: materialises — settles down from a touch larger as it
  // fades in, with no overshoot (nothing was thrown, so nothing bounces),
  // while the page behind frosts over. It leaves the way it came, fading
  // and easing back a hair, quickly. Strong ease-out both ways: the motion
  // is front-loaded onto the frames the eye is on.
  static const _easeOut = Cubic(0.23, 1, 0.32, 1);

  @override
  Widget buildTransitions(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    final curved = CurvedAnimation(
      parent: animation,
      curve: _easeOut,
      reverseCurve: _easeOut.flipped,
    );
    if (MediaQuery.disableAnimationsOf(context)) {
      return FadeTransition(opacity: curved, child: child);
    }
    return FadeTransition(
      opacity: curved,
      child: ScaleTransition(
        scale: Tween<double>(begin: 1.06, end: 1).animate(curved),
        child: child,
      ),
    );
  }
}

/// The page frosting over as a route opens (and clearing as it closes),
/// rather than snapping to full blur on the first frame.
class _BlurIn extends AnimatedWidget {
  const _BlurIn({required Animation<double> animation, required this.child})
    : super(listenable: animation);

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final t = Curves.easeOut.transform(
      (listenable as Animation<double>).value.clamp(0.0, 1.0),
    );
    if (t == 0) return child;
    final sigma = GlassStyle.barrierBlur * t;
    return BackdropFilter(
      filter: ui.ImageFilter.blur(sigmaX: sigma, sigmaY: sigma),
      child: child,
    );
  }
}

/// Material chrome glyphs → their Cupertino (SF Symbols) counterparts, with
/// a size factor where the iOS glyph is drawn larger or smaller than
/// Material's at the same point size. Only icons with a faithful match are
/// listed; everything else keeps its Material glyph.
final Map<IconData, (IconData, double)> _glassGlyphs = {
  Icons.chevron_right_rounded: (CupertinoIcons.chevron_forward, 0.78),
  Icons.chevron_right: (CupertinoIcons.chevron_forward, 0.78),
  Icons.chevron_left_rounded: (CupertinoIcons.chevron_back, 0.86),
  Icons.delete_outline: (CupertinoIcons.trash, 0.92),
  Icons.delete_outline_rounded: (CupertinoIcons.trash, 0.92),
  Icons.delete_forever_outlined: (CupertinoIcons.trash, 0.92),
  Icons.delete_sweep_outlined: (CupertinoIcons.trash, 0.92),
  Icons.edit_outlined: (CupertinoIcons.pencil, 1),
  Icons.edit_note_rounded: (CupertinoIcons.square_pencil, 0.95),
  Icons.south_west_rounded: (CupertinoIcons.arrow_down_left, 0.95),
  Icons.north_east_rounded: (CupertinoIcons.arrow_up_right, 0.95),
  Icons.call_received_rounded: (CupertinoIcons.arrow_down_left, 0.95),
  Icons.call_made_rounded: (CupertinoIcons.arrow_up_right, 0.95),
  Icons.add_rounded: (CupertinoIcons.add, 1),
  Icons.add: (CupertinoIcons.add, 1),
  Icons.add_circle_outline_rounded: (CupertinoIcons.add_circled, 1),
  Icons.remove_rounded: (CupertinoIcons.minus, 1),
  Icons.visibility_off_outlined: (CupertinoIcons.eye_slash, 1),
  Icons.shopping_cart_outlined: (CupertinoIcons.cart, 1),
  Icons.attach_money_rounded: (CupertinoIcons.money_dollar, 0.95),
  Icons.paid_outlined: (CupertinoIcons.money_dollar_circle, 1),
  Icons.sync_rounded: (CupertinoIcons.arrow_2_circlepath, 0.95),
  Icons.verified_outlined: (CupertinoIcons.checkmark_seal, 1),
  Icons.apps_rounded: (CupertinoIcons.square_grid_2x2, 0.92),
  Icons.add_a_photo_outlined: (CupertinoIcons.camera, 0.95),
  Icons.all_inclusive_rounded: (CupertinoIcons.infinite, 1),
  Icons.shuffle_rounded: (CupertinoIcons.shuffle, 0.95),
  Icons.stop_circle_outlined: (CupertinoIcons.stop_circle, 1),
  Icons.auto_awesome_outlined: (CupertinoIcons.sparkles, 1),
  Icons.system_update_alt_rounded: (CupertinoIcons.tray_arrow_down, 0.95),
  Icons.upload_file_outlined: (CupertinoIcons.arrow_up_doc, 0.95),
  Icons.check_rounded: (CupertinoIcons.checkmark_alt, 1),
  Icons.check_circle_rounded: (CupertinoIcons.checkmark_circle_fill, 1),
  Icons.check_circle_outline_rounded: (CupertinoIcons.checkmark_circle, 1),
  Icons.check_circle_outline: (CupertinoIcons.checkmark_circle, 1),
  Icons.task_alt_rounded: (CupertinoIcons.checkmark_circle, 1),
  Icons.close_rounded: (CupertinoIcons.xmark, 0.86),
  Icons.close: (CupertinoIcons.xmark, 0.86),
  Icons.search_rounded: (CupertinoIcons.search, 0.95),
  Icons.search: (CupertinoIcons.search, 0.95),
  Icons.tune_rounded: (CupertinoIcons.slider_horizontal_3, 0.95),
  Icons.tune_outlined: (CupertinoIcons.slider_horizontal_3, 0.95),
  Icons.autorenew_rounded: (CupertinoIcons.arrow_2_circlepath, 0.95),
  Icons.event_repeat_outlined: (CupertinoIcons.arrow_2_circlepath, 0.95),
  Icons.swap_horiz_rounded: (CupertinoIcons.arrow_right_arrow_left, 0.95),
  Icons.sync_alt_rounded: (CupertinoIcons.arrow_right_arrow_left, 0.95),
  Icons.swap_vert_rounded: (CupertinoIcons.arrow_up_arrow_down, 0.95),
  Icons.receipt_long_outlined: (CupertinoIcons.doc_text, 1),
  Icons.receipt_long_rounded: (CupertinoIcons.doc_text_fill, 1),
  Icons.receipt_outlined: (CupertinoIcons.doc_text, 1),
  Icons.request_quote_outlined: (CupertinoIcons.doc_text, 1),
  Icons.picture_as_pdf_outlined: (CupertinoIcons.doc, 1),
  Icons.storefront_outlined: (CupertinoIcons.bag, 1),
  Icons.storefront_rounded: (CupertinoIcons.bag_fill, 1),
  Icons.shopping_bag_outlined: (CupertinoIcons.bag, 1),
  Icons.shopping_basket_outlined: (CupertinoIcons.cart, 1),
  Icons.shopping_cart_checkout_outlined: (CupertinoIcons.cart, 1),
  Icons.sell_outlined: (CupertinoIcons.tag, 0.95),
  Icons.sell_rounded: (CupertinoIcons.tag_fill, 0.95),
  Icons.calendar_month_outlined: (CupertinoIcons.calendar, 1),
  Icons.calendar_month_rounded: (CupertinoIcons.calendar, 1),
  Icons.calendar_today_outlined: (CupertinoIcons.calendar_today, 1),
  Icons.calendar_today_rounded: (CupertinoIcons.calendar_today, 1),
  Icons.today_rounded: (CupertinoIcons.calendar_today, 1),
  Icons.event_outlined: (CupertinoIcons.calendar, 1),
  Icons.event_rounded: (CupertinoIcons.calendar, 1),
  Icons.date_range_outlined: (CupertinoIcons.calendar, 1),
  Icons.event_available_outlined: (CupertinoIcons.calendar_badge_plus, 1),
  Icons.edit_calendar_outlined: (CupertinoIcons.calendar_badge_plus, 1),
  Icons.pie_chart_outline_rounded: (CupertinoIcons.chart_pie, 1),
  Icons.pie_chart_rounded: (CupertinoIcons.chart_pie_fill, 1),
  Icons.donut_large_rounded: (CupertinoIcons.chart_pie, 1),
  Icons.donut_large_outlined: (CupertinoIcons.chart_pie, 1),
  Icons.insights_outlined: (CupertinoIcons.graph_square, 1),
  Icons.insights_rounded: (CupertinoIcons.graph_square_fill, 1),
  Icons.show_chart_rounded: (CupertinoIcons.graph_square, 1),
  Icons.bar_chart_rounded: (CupertinoIcons.chart_bar, 1),
  Icons.trending_up_rounded: (CupertinoIcons.arrow_up_right, 0.95),
  Icons.trending_down_rounded: (CupertinoIcons.arrow_down_right, 0.95),
  Icons.arrow_upward_rounded: (CupertinoIcons.arrow_up, 0.95),
  Icons.arrow_downward_rounded: (CupertinoIcons.arrow_down, 0.95),
  Icons.person_outline_rounded: (CupertinoIcons.person, 1),
  Icons.person_rounded: (CupertinoIcons.person_fill, 1),
  Icons.person_add_alt_1_outlined: (CupertinoIcons.person_badge_plus, 1),
  Icons.groups_outlined: (CupertinoIcons.person_3, 1.1),
  Icons.groups_2_outlined: (CupertinoIcons.person_3, 1.1),
  Icons.group_outlined: (CupertinoIcons.person_2, 1),
  Icons.people_alt_outlined: (CupertinoIcons.person_2, 1),
  Icons.people_alt_rounded: (CupertinoIcons.person_2_fill, 1),
  Icons.people_outline_rounded: (CupertinoIcons.person_2, 1),
  Icons.people_outline: (CupertinoIcons.person_2, 1),
  Icons.contacts_outlined: (CupertinoIcons.person_crop_circle, 1),
  Icons.call_split_rounded: (CupertinoIcons.arrow_branch, 1),
  Icons.archive_outlined: (CupertinoIcons.archivebox, 1),
  Icons.inventory_2_outlined: (CupertinoIcons.archivebox, 1),
  Icons.inbox_outlined: (CupertinoIcons.tray, 1),
  Icons.qr_code_2_rounded: (CupertinoIcons.qrcode, 1),
  Icons.qr_code_outlined: (CupertinoIcons.qrcode, 1),
  Icons.error_outline_rounded: (CupertinoIcons.exclamationmark_circle, 1),
  Icons.error_outline: (CupertinoIcons.exclamationmark_circle, 1),
  Icons.warning_amber_rounded: (CupertinoIcons.exclamationmark_triangle, 1),
  Icons.info_outline_rounded: (CupertinoIcons.info_circle, 1),
  Icons.notifications_outlined: (CupertinoIcons.bell, 1),
  Icons.link_rounded: (CupertinoIcons.link, 1),
  Icons.credit_card_outlined: (CupertinoIcons.creditcard, 1),
  Icons.undo_rounded: (CupertinoIcons.arrow_uturn_left, 1),
  Icons.schedule_outlined: (CupertinoIcons.clock, 1),
  Icons.access_time_rounded: (CupertinoIcons.clock, 1),
  Icons.history_rounded: (CupertinoIcons.clock, 1),
  Icons.timer_outlined: (CupertinoIcons.timer, 1),
  Icons.hourglass_top_rounded: (CupertinoIcons.hourglass, 1),
  Icons.lock_outline_rounded: (CupertinoIcons.lock, 1),
  Icons.lock_outline: (CupertinoIcons.lock, 1),
  Icons.lock_open_outlined: (CupertinoIcons.lock_open, 1),
  Icons.mail_outline_rounded: (CupertinoIcons.mail, 1),
  Icons.email_outlined: (CupertinoIcons.mail, 1),
  Icons.more_vert_rounded: (CupertinoIcons.ellipsis_vertical, 1),
  Icons.more_vert: (CupertinoIcons.ellipsis_vertical, 1),
  Icons.more_horiz_rounded: (CupertinoIcons.ellipsis, 1),
  Icons.photo_camera_outlined: (CupertinoIcons.camera, 1),
  Icons.camera_alt_outlined: (CupertinoIcons.camera, 1),
  Icons.camera_alt_rounded: (CupertinoIcons.camera_fill, 1),
  Icons.image_outlined: (CupertinoIcons.photo, 1),
  Icons.photo_library_outlined: (CupertinoIcons.photo_on_rectangle, 1),
  Icons.share_rounded: (CupertinoIcons.share, 1),
  Icons.ios_share_rounded: (CupertinoIcons.share, 1),
  Icons.settings_outlined: (CupertinoIcons.settings, 1),
  Icons.settings_rounded: (CupertinoIcons.settings_solid, 1),
  Icons.send_rounded: (CupertinoIcons.paperplane, 1),
  Icons.refresh_rounded: (CupertinoIcons.arrow_clockwise, 1),
  Icons.restore_rounded: (CupertinoIcons.arrow_counterclockwise, 1),
  Icons.restart_alt_rounded: (CupertinoIcons.arrow_counterclockwise, 1),
  Icons.settings_backup_restore_rounded: (
    CupertinoIcons.arrow_counterclockwise,
    1,
  ),
  Icons.open_in_new_rounded: (CupertinoIcons.arrow_up_right_square, 1),
  Icons.download_outlined: (CupertinoIcons.arrow_down_to_line, 1),
  Icons.download_rounded: (CupertinoIcons.arrow_down_to_line, 1),
  Icons.cloud_download_outlined: (CupertinoIcons.cloud_download, 1),
  Icons.backup_outlined: (CupertinoIcons.cloud_upload, 1),
  Icons.content_copy_outlined: (CupertinoIcons.doc_on_doc, 1),
  Icons.copy_rounded: (CupertinoIcons.doc_on_doc, 1),
  Icons.visibility_outlined: (CupertinoIcons.eye, 1),
  Icons.visibility_rounded: (CupertinoIcons.eye_fill, 1),
  Icons.visibility_off_rounded: (CupertinoIcons.eye_slash, 1),
  Icons.backspace_outlined: (CupertinoIcons.delete_left, 1),
  Icons.home_outlined: (CupertinoIcons.house, 1),
  Icons.house_outlined: (CupertinoIcons.house, 1),
  Icons.star_rate_rounded: (CupertinoIcons.star_fill, 1),
  Icons.favorite_outline_rounded: (CupertinoIcons.heart, 1),
  Icons.bookmark_add_outlined: (CupertinoIcons.bookmark, 1),
  Icons.flag_outlined: (CupertinoIcons.flag, 1),
  Icons.place_outlined: (CupertinoIcons.location, 1),
  Icons.map_outlined: (CupertinoIcons.map, 1),
  Icons.phone_iphone_outlined: (CupertinoIcons.device_phone_portrait, 1),
  Icons.chat_bubble_outline: (CupertinoIcons.chat_bubble, 1),
  Icons.forum_outlined: (CupertinoIcons.chat_bubble_2, 1),
  Icons.sms_outlined: (CupertinoIcons.chat_bubble_text, 1),
  Icons.bolt_outlined: (CupertinoIcons.bolt, 1),
  Icons.bolt_rounded: (CupertinoIcons.bolt_fill, 1),
  Icons.flash_on_outlined: (CupertinoIcons.bolt, 1),
  Icons.category_outlined: (CupertinoIcons.square_grid_2x2, 1),
  Icons.category_rounded: (CupertinoIcons.square_grid_2x2_fill, 1),
  Icons.grid_view_rounded: (CupertinoIcons.square_grid_2x2_fill, 1),
  Icons.grid_view_outlined: (CupertinoIcons.square_grid_2x2, 1),
  Icons.dashboard_customize_outlined: (CupertinoIcons.square_grid_2x2, 1),
  Icons.dashboard_outlined: (CupertinoIcons.rectangle_grid_2x2, 1),
  Icons.checklist_outlined: (CupertinoIcons.list_bullet, 1),
  Icons.checklist_rounded: (CupertinoIcons.list_bullet, 1),
  Icons.view_list_rounded: (CupertinoIcons.list_bullet, 1),
  Icons.notes_rounded: (CupertinoIcons.doc_plaintext, 1),
  Icons.notes_outlined: (CupertinoIcons.doc_plaintext, 1),
  Icons.sticky_note_2_outlined: (CupertinoIcons.doc_plaintext, 1),
  Icons.palette_rounded: (CupertinoIcons.paintbrush, 1),
  Icons.light_mode_rounded: (CupertinoIcons.sun_max, 1),
  Icons.dark_mode_rounded: (CupertinoIcons.moon, 1),
  Icons.brightness_auto_rounded: (CupertinoIcons.circle_lefthalf_fill, 1),
  Icons.contrast_rounded: (CupertinoIcons.circle_lefthalf_fill, 1),
  Icons.text_fields_rounded: (CupertinoIcons.textformat, 1),
  Icons.language_rounded: (CupertinoIcons.globe, 1),
  Icons.public_rounded: (CupertinoIcons.globe, 1),
  Icons.shield_outlined: (CupertinoIcons.shield, 1),
  Icons.security_outlined: (CupertinoIcons.shield, 1),
  Icons.verified_user_outlined: (CupertinoIcons.checkmark_shield, 1),
  Icons.file_open_outlined: (CupertinoIcons.folder_open, 1),
  Icons.table_chart_outlined: (CupertinoIcons.table, 1),
  Icons.print_outlined: (CupertinoIcons.printer, 1),
  Icons.dialpad_outlined: (CupertinoIcons.circle_grid_3x3, 1),
  Icons.pause_circle_outline: (CupertinoIcons.pause_circle, 1),
  Icons.play_circle_outline: (CupertinoIcons.play_circle, 1),
  Icons.percent_rounded: (CupertinoIcons.percent, 1),
  Icons.pin_outlined: (CupertinoIcons.pin, 1),
  Icons.push_pin_outlined: (CupertinoIcons.pin, 1),
  Icons.emoji_emotions_outlined: (CupertinoIcons.smiley, 1),
  Icons.code_rounded: (CupertinoIcons.chevron_left_slash_chevron_right, 1),
  Icons.bug_report_outlined: (CupertinoIcons.ant, 1),
  Icons.menu_book_outlined: (CupertinoIcons.book, 1),
  Icons.work_outline_rounded: (CupertinoIcons.briefcase, 1),
  Icons.open_in_full_rounded: (
    CupertinoIcons.arrow_up_left_arrow_down_right,
    1,
  ),
  Icons.fullscreen_exit_rounded: (
    CupertinoIcons.arrow_down_right_arrow_up_left,
    1,
  ),
  Icons.radio_button_checked_rounded: (
    CupertinoIcons.largecircle_fill_circle,
    1,
  ),
  Icons.circle_outlined: (CupertinoIcons.circle, 1),
  Icons.wifi_off_rounded: (CupertinoIcons.wifi_slash, 1),
  Icons.gavel_rounded: (CupertinoIcons.hammer, 1),
};

/// Glass's segmented switch for a [TabController]: the labels in a floating
/// Liquid Glass capsule, with a glass droplet that follows the controller's
/// *live* position — so it tracks a swipe between pages continuously — and
/// stretches mid-way like liquid, as the tab bar's droplet does. Tapping a
/// label glides there.
class GlassTabSwitch extends StatelessWidget {
  const GlassTabSwitch({
    required this.controller,
    required this.labels,
    super.key,
  });

  final TabController controller;
  final List<String> labels;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final tone = AppSurface.of(context).tone;
    final animation = controller.animation!;
    return SizedBox(
      height: GlassTabbedBody.switchHeight,
      // The pages scroll under it, so it frosts them like the top bar.
      child: LiquidGlass(
        child: LayoutBuilder(
          builder: (context, box) {
            final itemWidth = (box.maxWidth - 8) / labels.length;
            return AnimatedBuilder(
              animation: animation,
              builder: (context, _) {
                final v = animation.value;
                final frac = v - v.floorToDouble();
                final stretch = 1 + 0.22 * math.sin(math.pi * frac);
                final width = (itemWidth - 4) * stretch;
                final centre = 4 + v * itemWidth + itemWidth / 2;
                return Stack(
                  children: [
                    Positioned(
                      left: centre - width / 2,
                      width: width,
                      top: 4,
                      bottom: 4,
                      child: LiquidGlass(
                        frost: tone.selected,
                        backdrop: false,
                        shadow: false,
                        child: const SizedBox.expand(),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 4),
                      child: Row(
                        children: [
                          for (var i = 0; i < labels.length; i++)
                            Expanded(
                              child: Semantics(
                                button: true,
                                selected: controller.index == i,
                                child: GestureDetector(
                                  behavior: HitTestBehavior.opaque,
                                  onTap: () => controller.animateTo(
                                    i,
                                    duration: const Duration(milliseconds: 340),
                                    curve: Curves.easeOutCubic,
                                  ),
                                  child: Center(
                                    child: Text(
                                      labels[i],
                                      style: theme.textTheme.labelLarge
                                          ?.copyWith(
                                            fontWeight: FontWeight.w700,
                                            color: Color.lerp(
                                              cs.onSurfaceVariant,
                                              cs.onSurface,
                                              (1 - (v - i).abs()).clamp(
                                                0.0,
                                                1.0,
                                              ),
                                            ),
                                          ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ],
                );
              },
            );
          },
        ),
      ),
    );
  }
}

/// Glass's paged tab body (Persons' Individual / Group): the
/// [GlassTabSwitch] floats right under the top bar and the pages scroll all
/// the way up, under both. With a switch to hold, the page keeps its title
/// small in the bar — no large-title row to leave a gap — and the bar
/// follows the page on screen (blended between pages mid-swipe).
///
/// Each page gets the room above it as `MediaQuery.paddingOf(context).top`.
class GlassTabbedBody extends StatefulWidget {
  const GlassTabbedBody({
    required this.controller,
    required this.labels,
    required this.children,
    this.underShellBar = true,
    super.key,
  });

  static const double switchHeight = 46;

  final TabController controller;
  final List<String> labels;
  final List<Widget> children;

  /// Under the shell's Glass top bar (a tab), rather than a pushed screen's
  /// own app bar.
  final bool underShellBar;

  @override
  State<GlassTabbedBody> createState() => _GlassTabbedBodyState();
}

class _GlassTabbedBodyState extends State<GlassTabbedBody> {
  final _offsets = <int, double>{};
  double? _reported;

  Animation<double> get _page => widget.controller.animation!;

  @override
  void initState() {
    super.initState();
    _page.addListener(_report);
    WidgetsBinding.instance.addPostFrameCallback((_) => _report());
  }

  @override
  void didUpdateWidget(GlassTabbedBody old) {
    super.didUpdateWidget(old);
    if (old.controller != widget.controller) {
      old.controller.animation!.removeListener(_report);
      _page.addListener(_report);
    }
  }

  @override
  void dispose() {
    _page.removeListener(_report);
    super.dispose();
  }

  void _report() {
    if (!mounted || !widget.underShellBar || inHiddenTab(context)) return;
    final last = widget.children.length - 1;
    final v = _page.value.clamp(0.0, last.toDouble());
    final i = v.floor();
    final a = _offsets[i] ?? 0;
    final b = _offsets[math.min(i + 1, last)] ?? 0;
    final pixels =
        largeTitleExtentOf(context) + math.max(0.0, a + (b - a) * (v - i));
    if (pixels == _reported) return;
    _reported = pixels;
    TopBarScrollNotification(pixels).dispatch(context);
  }

  @override
  Widget build(BuildContext context) {
    final mq = MediaQuery.of(context);
    // The bar's bottom edge: the large-title row is given back.
    final barBottom = widget.underShellBar
        ? math.max(0.0, mq.padding.top - largeTitleExtentOf(context))
        : mq.padding.top;
    final switchTop = barBottom + 2;
    return Stack(
      children: [
        MediaQuery(
          data: mq.copyWith(
            padding: mq.padding.copyWith(
              top: switchTop + GlassTabbedBody.switchHeight + 10,
            ),
          ),
          child: TabBarView(
            controller: widget.controller,
            children: [
              for (var i = 0; i < widget.children.length; i++)
                NotificationListener<Notification>(
                  onNotification: (n) {
                    final (depth, metrics) = switch (n) {
                      ScrollNotification() => (n.depth, n.metrics),
                      ScrollMetricsNotification() => (n.depth, n.metrics),
                      _ => (-1, null),
                    };
                    if (depth == 0 && metrics?.axis == Axis.vertical) {
                      _offsets[i] = metrics!.pixels;
                      _report();
                    }
                    return false;
                  },
                  child: widget.children[i],
                ),
            ],
          ),
        ),
        Positioned(
          top: switchTop,
          left: 16,
          right: 16,
          child: GlassTabSwitch(
            controller: widget.controller,
            labels: widget.labels,
          ),
        ),
      ],
    );
  }
}

/// Under Glass, a pack logo on a glossy tile of its own brand colour — the
/// way Glass draws every icon well, but the logo's colour, not the row's.
class LogoTile extends StatelessWidget {
  const LogoTile(this.logoKey, {required this.extent, super.key});

  final String logoKey;
  final double extent;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<int>(
    valueListenable: LogoLibrary.changes,
    builder: (context, _, _) {
      final logo = LogoLibrary.lookup(logoKey);
      if (logo == null) return LogoGlyph(logoKey, size: extent);
      final colour = Color(logo.color);
      return GlassIconTile(
        color: colour,
        extent: extent,
        child: LogoMark(
          logo,
          size: extent * 0.55,
          color: LogoGlyph.inkOn(colour),
        ),
      );
    },
  );
}
