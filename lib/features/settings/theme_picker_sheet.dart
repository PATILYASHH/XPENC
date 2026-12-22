import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/branding/app_info.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/glass.dart';
import '../../core/theme/theme_library.dart';
import '../../core/theme/theme_motifs.dart';
import '../../core/theme/theme_pack.dart';
import '../../core/theme/theme_pack_import.dart';
import '../../core/theme/theme_pack_store.dart';
import '../../core/theme/theme_preset.dart';
import '../../core/theme/theme_shape.dart';
import '../../core/widgets/app_surfaces.dart';
import '../../core/widgets/motion.dart';
import '../../core/widgets/open_link.dart';
import '../../data/providers.dart';
import '../../core/l10n/l10n.dart';

/// Pick a theme: a style, then — for styles that come in both — light, dark
/// or follow the device. Each style row previews the palette it will apply,
/// so the choice is made by looking rather than by reading.
class ThemePickerSheet extends ConsumerWidget {
  const ThemePickerSheet({super.key});

  static Future<void> show(BuildContext context) => showAppSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => const ThemePickerSheet(),
  );

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final current = ref.watch(themeChoiceProvider);
    final platform = MediaQuery.platformBrightnessOf(context);

    void save(ThemeChoice choice) {
      final db = ref.read(dbProvider);
      db.setThemeName(choice.storageName);
      // Glass's floating tab bar is icons only — its own look, like iOS's.
      if (choice.style == ThemeStyle.glass) db.setShowBottomNavLabels(false);
    }

    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                AppIcon(
                  Icons.palette_rounded,
                  color: theme.colorScheme.secondary,
                ),
                const SizedBox(width: 10),
                Tr(
                  'Theme',
                  style: theme.textTheme.titleLarge?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Tr(
              'Money colours stay the same in every theme — pick them in '
              'Settings → General → Colours.',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 16),
            for (var i = 0; i < ThemeStyle.values.length; i++) ...[
              if (i > 0) const SizedBox(height: 10),
              Reveal(
                index: i,
                child: _PresetTile(
                  choice: current.withStyle(ThemeStyle.values[i]),
                  selected:
                      current.pack == null &&
                      ThemeStyle.values[i] == current.style,
                  platformBrightness: platform,
                  onTap: () => save(current.withStyle(ThemeStyle.values[i])),
                ),
              ),
            ],
            _ImportedThemes(
              current: current,
              platformBrightness: platform,
              onPick: save,
            ),
            const SizedBox(height: 20),
            Tr(
              'Appearance',
              style: theme.textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 10),
            AnimatedSize(
              duration: const Duration(milliseconds: 320),
              curve: Curves.easeOutCubic,
              alignment: Alignment.topCenter,
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 220),
                switchInCurve: Curves.easeOutCubic,
                switchOutCurve: Curves.easeInCubic,
                layoutBuilder: (current, previous) => Stack(
                  alignment: Alignment.topCenter,
                  children: [...previous, ?current],
                ),
                child: current.style.supportsModes
                    ? SizedBox(
                        key: const ValueKey('modes'),
                        width: double.infinity,
                        child: SegmentedButton<ThemeMode>(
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
                          onSelectionChanged: (s) =>
                              save(current.withMode(s.first)),
                        ),
                      )
                    : Column(
                        key: const ValueKey('glass-note'),
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            current.isIce
                                ? tr(
                                    'Ice is always dark, with the tab bar '
                                    'showing icons only. Your light/dark '
                                    'choice is kept for the other themes.',
                                  )
                                : tr(
                                    'Glass sits on black, with the tab bar '
                                    'showing icons only. Your light/dark '
                                    'choice is kept for the other themes.',
                                  ),
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                          ),
                          const SizedBox(height: 18),
                          const _GlassSection(),
                        ],
                      ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Themes imported from xpenc.in/themes (GitHub #258), and the ways to get
/// more. What went wrong with an import is said right here: a SnackBar would
/// be hidden behind the sheet.
class _ImportedThemes extends ConsumerStatefulWidget {
  const _ImportedThemes({
    required this.current,
    required this.platformBrightness,
    required this.onPick,
  });

  final ThemeChoice current;
  final Brightness platformBrightness;
  final ValueChanged<ThemeChoice> onPick;

  @override
  ConsumerState<_ImportedThemes> createState() => _ImportedThemesState();
}

class _ImportedThemesState extends ConsumerState<_ImportedThemes> {
  String? _error;

  Future<void> _import() async {
    final result = await importThemePackFile();
    if (!mounted) return;
    setState(() => _error = result.error);
    // Importing one is asking to see it.
    if (result.pack case final pack?) {
      widget.onPick(widget.current.withPack(pack));
    }
  }

  Future<void> _remove(ThemePack pack) async {
    final sure = await showAppDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(tr('Remove {0}?', [pack.name])),
        content: Tr('To use it again, import its file again.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Tr('Cancel'),
          ),
          FilledButton(
            key: const Key('theme-remove-confirm'),
            // The theme makes buttons full-width; a dialog's sits in a row.
            style: FilledButton.styleFrom(minimumSize: const Size(0, 44)),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Tr('Remove'),
          ),
        ],
      ),
    );
    if (sure != true || !mounted) return;
    // Off first, so the app is never left naming a theme it doesn't have.
    final current = widget.current;
    if (current.pack?.id == pack.id) {
      widget.onPick(current.withStyle(ThemeStyle.classic));
    }
    try {
      await ThemePackStore.remove(pack.id);
      if (mounted) setState(() => _error = null);
    } catch (e) {
      if (mounted) {
        setState(() => _error = tr("Couldn't remove the theme: {0}", [e]));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    return ValueListenableBuilder<int>(
      valueListenable: ThemeLibrary.changes,
      builder: (context, _, _) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final pack in ThemeLibrary.packs) ...[
            const SizedBox(height: 10),
            _PresetTile(
              key: Key('theme-pack-${pack.id}'),
              choice: widget.current.withPack(pack),
              selected: widget.current.pack?.id == pack.id,
              platformBrightness: widget.platformBrightness,
              onTap: () => widget.onPick(widget.current.withPack(pack)),
              onRemove: () => _remove(pack),
            ),
          ],
          const SizedBox(height: 8),
          Wrap(
            spacing: 4,
            children: [
              TextButton.icon(
                key: const Key('theme-import'),
                onPressed: _import,
                icon: const AppIcon(Icons.file_open_outlined, size: 18),
                label: const Tr('Import theme'),
              ),
              TextButton.icon(
                key: const Key('themes-more'),
                onPressed: () => openLink(context, AppInfo.themesUrl),
                icon: const AppIcon(Icons.open_in_new_rounded, size: 18),
                label: const Tr('Get more themes'),
              ),
            ],
          ),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 4, 12, 0),
              child: Text(
                _error!,
                key: const Key('theme-import-error'),
                style: theme.textTheme.bodySmall?.copyWith(color: cs.error),
              ),
            ),
        ],
      ),
    );
  }
}

class _PresetTile extends StatelessWidget {
  const _PresetTile({
    required this.choice,
    required this.selected,
    required this.platformBrightness,
    required this.onTap,
    this.onRemove,
    super.key,
  });

  /// Imported themes only: the built-in ones stay.
  final VoidCallback? onRemove;

  final ThemeChoice choice;
  final bool selected;
  final Brightness platformBrightness;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final style = choice.style;
    final palette = choice.resolve(platformBrightness);

    return PressScale(
      child: Material(
        // A tile is a card, not a groove: it takes the card tone.
        color: selected
            ? cs.secondary.withValues(alpha: 0.08)
            : theme.cardTheme.color ?? cs.surface,
        borderRadius: BorderRadius.circular(20),
        child: InkWell(
          borderRadius: BorderRadius.circular(20),
          onTap: onTap,
          child: Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(20),
              border: Border.all(
                color: selected ? cs.secondary : cs.outline,
                width: selected ? 1.6 : 1,
              ),
            ),
            child: Row(
              children: [
                _Swatch(
                  palette: palette,
                  shape: style.shape,
                  backdrop: choice.glassPage,
                  motifs: choice.pack?.motifs ?? const [],
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          AppIcon(
                            choice.pack == null
                                ? style.icon
                                : Icons.palette_outlined,
                            size: 16,
                            color: cs.onSurface,
                          ),
                          const SizedBox(width: 6),
                          Flexible(
                            child: Text(
                              choice.label,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.bodyLarge?.copyWith(
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ],
                      ),
                      if (choice.description.isNotEmpty) ...[
                        const SizedBox(height: 2),
                        Text(
                          choice.description,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: cs.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                AnimatedScale(
                  scale: selected ? 1 : 0,
                  duration: const Duration(milliseconds: 180),
                  curve: Curves.easeOutBack,
                  child: AppIcon(
                    Icons.check_circle_rounded,
                    color: cs.secondary,
                    size: 22,
                  ),
                ),
                if (onRemove != null)
                  IconButton(
                    key: Key('theme-remove-${choice.pack?.id}'),
                    tooltip: tr('Remove'),
                    icon: AppIcon(
                      Icons.delete_outline_rounded,
                      color: cs.onSurfaceVariant,
                    ),
                    onPressed: onRemove,
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// A miniature of the theme: its page, a card on it, and the accent. The
/// card's own corner scales with [shape], and Glass's page is its gradient —
/// each style shows at a glance, the same way its colour shows in the fill.
class _Swatch extends StatelessWidget {
  const _Swatch({
    required this.palette,
    required this.shape,
    this.backdrop,
    this.motifs = const [],
  });

  /// An imported theme's shapes, drawn small.
  final List<ThemeMotif> motifs;

  final Palette palette;
  final ThemeShape shape;

  /// Glass's page is its chosen wallpaper, not a flat tone.
  final GlassBackdrop? backdrop;

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(shape.controlRadius * 0.7);
    return Container(
      width: 52,
      height: 52,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: backdrop == null ? palette.bg : null,
        borderRadius: radius,
        border: Border.all(color: palette.border),
      ),
      child: CustomPaint(
        painter: backdrop == null ? null : _BackdropPainter(backdrop!),
        child: ThemeMotifs(
          motifs: motifs,
          scale: 0.22,
          animate: false,
          brightness: palette.brightness,
          child: Padding(
            padding: const EdgeInsets.all(7),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  height: 12,
                  decoration: BoxDecoration(
                    color: palette.surfaceHigh,
                    borderRadius: BorderRadius.circular(shape.cardRadius / 6),
                    border: Border.all(color: palette.border),
                  ),
                ),
                const SizedBox(height: 5),
                Row(
                  children: [
                    Container(
                      width: 12,
                      height: 12,
                      decoration: BoxDecoration(
                        color: palette.accent,
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 4),
                    // Income green, always. It is the point of the sentence above.
                    Container(
                      width: 8,
                      height: 8,
                      decoration: BoxDecoration(
                        color: AppColors.income,
                        shape: BoxShape.circle,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _BackdropPainter extends CustomPainter {
  _BackdropPainter(this.backdrop);

  final GlassBackdrop backdrop;

  @override
  void paint(Canvas canvas, Size size) => backdrop.paint(canvas, size);

  @override
  bool shouldRepaint(_BackdropPainter old) => old.backdrop != backdrop;
}

/// Glass's own settings: what the glass is made of, and how glassy it is —
/// from Clear to Frosted, the way iOS lets you choose. The app behind the
/// sheet follows the slider live.
class _GlassSection extends ConsumerWidget {
  const _GlassSection();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final feel = ref.watch(glassFeelProvider);
    final ice = AppSurface.of(context).isIce;

    void save(GlassFeel f) {
      ref.read(dbProvider).setGlassStyle(f.storageName);
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          ice ? tr('Ice type') : tr('Glass type'),
          style: theme.textTheme.titleSmall?.copyWith(
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            for (final m in GlassMaterial.values) ...[
              if (m.index > 0) const SizedBox(width: 10),
              Expanded(
                child: _MaterialTile(
                  material: m,
                  selected: feel.material == m,
                  onTap: () {
                    HapticFeedback.selectionClick();
                    save(feel.withMaterial(m));
                  },
                ),
              ),
            ],
          ],
        ),
        const SizedBox(height: 20),
        Row(
          children: [
            Expanded(
              child: Text(
                ice ? tr('Frost') : tr('Glassiness'),
                style: theme.textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            AnimatedSwitcher(
              duration: const Duration(milliseconds: 120),
              child: Text(
                '${(feel.intensity * 100).round()}%',
                key: ValueKey((feel.intensity * 100).round()),
                style: theme.textTheme.labelLarge?.copyWith(
                  color: cs.onSurfaceVariant,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        const _GlassPreview(),
        const SizedBox(height: 6),
        _GlassinessSlider(feel: feel, onSave: save),
        const SizedBox(height: 2),
        Text(
          ice
              ? tr(
                  'Less frost shows more of what\'s beneath the ice; more is '
                  'calmer and easier to read over busy lists.',
                )
              : tr(
                  'Clearer glass shows more of what\'s beneath it; more '
                  'frosted glass is calmer and easier to read over busy '
                  'lists.',
                ),
          style: theme.textTheme.bodySmall?.copyWith(
            color: cs.onSurfaceVariant,
          ),
        ),
      ],
    );
  }
}

class _GlassinessSlider extends ConsumerStatefulWidget {
  const _GlassinessSlider({required this.feel, required this.onSave});

  final GlassFeel feel;
  final ValueChanged<GlassFeel> onSave;

  @override
  ConsumerState<_GlassinessSlider> createState() => _GlassinessSliderState();
}

class _GlassinessSliderState extends ConsumerState<_GlassinessSlider> {
  /// The last quarter-mark passed, for a tick under the finger at each.
  int _notch = -1;

  void _changed(double v) {
    final notch = (v * 4).round();
    if ((v * 4 - notch).abs() < 0.04 && notch != _notch) {
      _notch = notch;
      HapticFeedback.selectionClick();
    }
    ref.read(glassFeelPreviewProvider.notifier).state = widget.feel
        .withIntensity(v);
  }

  void _ended(double v) {
    final f = widget.feel.withIntensity(v);
    widget.onSave(f);
    // The live value is held until the saved one comes back round (see
    // build), so the glass doesn't flick to the old value for a frame — and
    // let go of regardless after a moment, should the write never land.
    final preview = ref.read(glassFeelPreviewProvider.notifier);
    Future<void>.delayed(const Duration(seconds: 1), () {
      if (preview.state == f) preview.state = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(savedGlassFeelProvider, (_, saved) {
      final preview = ref.read(glassFeelPreviewProvider.notifier);
      if (preview.state == saved) preview.state = null;
    });
    final cs = Theme.of(context).colorScheme;
    return Row(
      children: [
        Tooltip(
          message: tr('Clear'),
          child: AppIcon(
            Icons.lens_outlined,
            size: 18,
            color: cs.onSurfaceVariant,
          ),
        ),
        Expanded(
          child: Slider(
            value: widget.feel.intensity,
            onChanged: _changed,
            onChangeEnd: _ended,
            semanticFormatterCallback: (v) =>
                '${AppSurface.of(context).isIce ? tr('Frost') : tr('Glassiness')} '
                '${(v * 100).round()}%',
          ),
        ),
        Tooltip(
          message: tr('Frosted'),
          child: AppIcon(
            Icons.blur_on_rounded,
            size: 20,
            color: cs.onSurfaceVariant,
          ),
        ),
      ],
    );
  }
}

class _MaterialTile extends StatelessWidget {
  const _MaterialTile({
    required this.material,
    required this.selected,
    required this.onTap,
  });

  final GlassMaterial material;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final ice = AppSurface.of(context).isIce;
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final radius = BorderRadius.circular(18);
    return PressScale(
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 260),
        curve: Curves.easeOutCubic,
        decoration: BoxDecoration(
          borderRadius: radius,
          color: selected
              ? cs.secondary.withValues(alpha: 0.12)
              : theme.cardTheme.color ?? cs.surface,
          border: Border.all(
            color: selected ? cs.secondary : cs.outline,
            width: selected ? 1.6 : 1,
          ),
        ),
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            borderRadius: radius,
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      AppIcon(
                        ice ? material.iceIcon : material.icon,
                        size: 18,
                        color: cs.secondary,
                      ),
                      const Spacer(),
                      AnimatedScale(
                        scale: selected ? 1 : 0,
                        duration: const Duration(milliseconds: 260),
                        curve: Curves.easeOutBack,
                        child: AppIcon(
                          Icons.check_circle_rounded,
                          size: 18,
                          color: cs.secondary,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Text(
                    ice ? material.iceLabel : material.label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    ice ? material.iceDescription : material.description,
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: cs.onSurfaceVariant,
                    ),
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

/// A strip of colour with glass floating over it — a capsule control and a
/// pane — so the slider's effect shows right where it's being moved.
class _GlassPreview extends StatelessWidget {
  const _GlassPreview();

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(20);
    return ClipRRect(
      borderRadius: radius,
      child: SizedBox(
        height: 92,
        child: Stack(
          fit: StackFit.expand,
          children: [
            CustomPaint(
              painter: _PreviewBackdrop(ice: AppSurface.of(context).isIce),
            ),
            Center(
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  SizedBox(
                    width: 120,
                    height: 52,
                    child: GlassPane(
                      borderRadius: BorderRadius.circular(16),
                      shadow: false,
                      child: const Center(child: Text('₹ 1,240')),
                    ),
                  ),
                  const SizedBox(width: 14),
                  GlassButton(
                    size: 52,
                    onPressed: () {},
                    child: const AppIcon(Icons.add_rounded, size: 26),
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

/// Bold stripes and dots behind the preview: detail for the lens to bend
/// and the frost to soften.
class _PreviewBackdrop extends CustomPainter {
  const _PreviewBackdrop({required this.ice});

  final bool ice;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    canvas.drawRect(
      rect,
      Paint()
        ..shader = LinearGradient(
          colors: ice
              ? const [Color(0xFF0B3F63), Color(0xFF1D7F9C), Color(0xFF8FD8EE)]
              : const [Color(0xFF3A1C71), Color(0xFFD76D77), Color(0xFFFFAF7B)],
        ).createShader(rect),
    );
    final stripe = Paint()..color = Colors.white.withValues(alpha: 0.35);
    for (var x = -size.height; x < size.width; x += 18) {
      canvas.drawLine(
        Offset(x, size.height),
        Offset(x + size.height, 0),
        stripe..strokeWidth = 4,
      );
    }
    final dots = [
      (const Color(0xFF34C759), Offset(size.width * 0.22, size.height * 0.3)),
      (const Color(0xFF0A84FF), Offset(size.width * 0.5, size.height * 0.75)),
      (const Color(0xFFFFD60A), Offset(size.width * 0.78, size.height * 0.35)),
    ];
    for (final (c, o) in dots) {
      canvas.drawCircle(o, 16, Paint()..color = c);
    }
  }

  @override
  bool shouldRepaint(_PreviewBackdrop old) => old.ice != ice;
}
