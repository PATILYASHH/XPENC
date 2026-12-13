import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/providers.dart';
import '../l10n/l10n.dart';
import 'app_surfaces.dart';

/// The colours a category, tag, account, goal or list can take (GitHub
/// #237). Plain ints — decorative, never a money-direction signal. The
/// first eight are the ones every picker had before, so a colour picked
/// then is still shown as picked.
const kSwatchColors = <int>[
  0xFF16A34A, // green
  0xFF2563EB, // blue
  0xFFDC2626, // red
  0xFFA855F7, // purple
  0xFFF97316, // orange
  0xFF0EA5E9, // sky
  0xFF78716C, // stone
  0xFFEC4899, // pink
  0xFF0D9488, // teal
  0xFF4F46E5, // indigo
  0xFF65A30D, // lime
  0xFFEAB308, // yellow
  0xFFE11D48, // rose
  0xFF92400E, // brown
  0xFF475569, // slate
  0xFF7C3AED, // violet
];

/// Colours of the person's own making already in use — on a category, tag,
/// tag group or account — so one made once can be picked again anywhere.
final customColorsInUseProvider = Provider<List<int>>((ref) {
  final seen = <int>{};
  void add(Iterable<int> colors) {
    for (final c in colors) {
      if (!kSwatchColors.contains(c)) seen.add(c);
    }
  }

  add(ref.watch(categoryMapProvider).values.map((c) => c.colorValue));
  add((ref.watch(tagsProvider).valueOrNull ?? const []).map((t) => t.colorValue));
  add(
    (ref.watch(tagGroupsProvider).valueOrNull ?? const []).map(
      (g) => g.colorValue,
    ),
  );
  add(ref.watch(allAccountMapProvider).values.map((a) => a.colorValue));
  return seen.toList();
});

/// The colour dots every editor shares: the presets, the person's own
/// colours, and ＋ at the end to make a new one ([showCustomColorSheet]).
/// One row that swipes sideways, so a sheet is no taller than with the old
/// eight; the picked colour is scrolled into view. A [selected] colour that
/// is none of these leads the row, so editing never silently swaps it.
class ColorSwatchPicker extends ConsumerStatefulWidget {
  const ColorSwatchPicker({
    required this.selected,
    required this.onChanged,
    this.size = 40,
    super.key,
  });

  final int selected;
  final ValueChanged<int> onChanged;
  final double size;

  @override
  ConsumerState<ColorSwatchPicker> createState() => _ColorSwatchPickerState();
}

class _ColorSwatchPickerState extends ConsumerState<ColorSwatchPicker> {
  final _selectedKey = GlobalKey();

  int get selected => widget.selected;
  ValueChanged<int> get onChanged => widget.onChanged;
  double get size => widget.size;

  @override
  void initState() {
    super.initState();
    _reveal(animate: false);
  }

  @override
  void didUpdateWidget(ColorSwatchPicker old) {
    super.didUpdateWidget(old);
    if (old.selected != widget.selected) _reveal();
  }

  /// The picked dot into view, after the frame lays it out.
  void _reveal({bool animate = true}) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final target = _selectedKey.currentContext;
      if (!mounted || target == null) return;
      final object = target.findRenderObject();
      final row = Scrollable.maybeOf(target);
      if (object == null || row == null) return;
      // Only the row scrolls: Scrollable.ensureVisible would also move
      // the sheet around it, out from under the user's finger.
      row.position.ensureVisible(
        object,
        alignment: 0.5,
        duration: animate ? const Duration(milliseconds: 250) : Duration.zero,
        curve: Curves.easeOutCubic,
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final own = ref.watch(customColorsInUseProvider);
    final colors = [
      if (!kSwatchColors.contains(selected) && !own.contains(selected))
        selected,
      ...own,
      ...kSwatchColors,
    ];
    return SizedBox(
      height: size + 8,
      child: SingleChildScrollView(
        key: const Key('color-row'),
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(
          children: [
            for (final c in colors) ...[
              c == selected
                  ? KeyedSubtree(key: _selectedKey, child: _dot(theme, c))
                  : _dot(theme, c),
              const SizedBox(width: 14),
            ],
            _custom(theme),
          ],
        ),
      ),
    );
  }

  Widget _custom(ThemeData theme) => Semantics(
    button: true,
    label: tr('Make your own colour'),
    child: Tooltip(
      message: tr('Make your own colour'),
      child: GestureDetector(
        key: const Key('color-custom'),
        onTap: () async {
          final picked = await showCustomColorSheet(context, initial: selected);
          if (picked != null) onChanged(picked);
        },
        child: Container(
          width: size,
          height: size,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            gradient: const SweepGradient(colors: _hueStops),
            border: Border.all(color: theme.colorScheme.outline),
          ),
          child: Container(
            width: size * 0.55,
            height: size * 0.55,
            decoration: BoxDecoration(
              color: theme.colorScheme.surface,
              shape: BoxShape.circle,
            ),
            child: AppIcon(
              Icons.add_rounded,
              size: size * 0.4,
              color: theme.colorScheme.onSurface,
            ),
          ),
        ),
      ),
    ),
  );

  Widget _dot(ThemeData theme, int value) {
    final isSelected = selected == value;
    return GestureDetector(
      key: Key('color-${value.toRadixString(16)}'),
      onTap: () => onChanged(value),
      child: Container(
        width: size,
        height: size,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: Color(value),
          shape: BoxShape.circle,
          border: isSelected
              ? Border.all(color: theme.colorScheme.onSurface, width: 2.5)
              : null,
        ),
        child: isSelected
            ? AppIcon(
                Icons.check_rounded,
                color: _onColor(Color(value)),
                size: size / 2,
              )
            : null,
      ),
    );
  }
}

/// White on a dark colour, black on a light one.
Color _onColor(Color c) =>
    c.computeLuminance() > 0.55 ? Colors.black87 : Colors.white;

const _hueStops = [
  Color(0xFFFF0000),
  Color(0xFFFFFF00),
  Color(0xFF00FF00),
  Color(0xFF00FFFF),
  Color(0xFF0000FF),
  Color(0xFFFF00FF),
  Color(0xFFFF0000),
];

/// A colour of the person's own making: hue, how strong and how bright, or
/// six hex digits. Resolves the colour picked, or null when dismissed.
Future<int?> showCustomColorSheet(BuildContext context, {required int initial}) {
  return showAppSheet<int>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
    ),
    builder: (_) => _CustomColorSheet(initial: initial),
  );
}

class _CustomColorSheet extends StatefulWidget {
  const _CustomColorSheet({required this.initial});

  final int initial;

  @override
  State<_CustomColorSheet> createState() => _CustomColorSheetState();
}

class _CustomColorSheetState extends State<_CustomColorSheet> {
  late HSVColor _hsv = HSVColor.fromColor(Color(widget.initial));
  late final _hex = TextEditingController(text: _hexOf(_color));

  Color get _color => _hsv.toColor();

  static String _hexOf(Color c) =>
      (c.toARGB32() & 0xFFFFFF).toRadixString(16).padLeft(6, '0').toUpperCase();

  @override
  void dispose() {
    _hex.dispose();
    super.dispose();
  }

  void _set(HSVColor hsv) {
    setState(() => _hsv = hsv);
    _hex.text = _hexOf(_color);
  }

  void _typedHex(String raw) {
    final clean = raw.trim().replaceFirst('#', '');
    final value = clean.length == 6 ? int.tryParse(clean, radix: 16) : null;
    if (value == null) return;
    setState(() => _hsv = HSVColor.fromColor(Color(0xFF000000 | value)));
  }

  Widget _slider({
    required String label,
    required double value,
    required double max,
    required List<Color> track,
    required ValueChanged<double> onChanged,
    Key? key,
  }) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: theme.textTheme.labelMedium?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 6),
        Stack(
          alignment: Alignment.center,
          children: [
            Container(
              height: 14,
              margin: const EdgeInsets.symmetric(horizontal: 12),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(7),
                gradient: LinearGradient(colors: track),
              ),
            ),
            SliderTheme(
              data: SliderTheme.of(context).copyWith(
                trackHeight: 0,
                activeTrackColor: Colors.transparent,
                inactiveTrackColor: Colors.transparent,
                thumbColor: Colors.white,
                overlayColor: Colors.black12,
              ),
              child: Slider(
                key: key,
                value: value,
                max: max,
                onChanged: onChanged,
              ),
            ),
          ],
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final hueOnly = HSVColor.fromAHSV(1, _hsv.hue, 1, 1);
    return Padding(
      padding: EdgeInsets.only(
        left: 20,
        right: 20,
        bottom:
            MediaQuery.of(context).padding.bottom +
            MediaQuery.of(context).viewInsets.bottom +
            20,
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Tr(
                    'Your own colour',
                    style: theme.textTheme.headlineSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                Container(
                  key: const Key('custom-color-preview'),
                  width: 48,
                  height: 48,
                  decoration: BoxDecoration(
                    color: _color,
                    shape: BoxShape.circle,
                    border: Border.all(color: theme.colorScheme.outline),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 20),
            _slider(
              key: const Key('custom-color-hue'),
              label: tr('Colour'),
              value: _hsv.hue,
              max: 360,
              track: _hueStops,
              onChanged: (v) => _set(_hsv.withHue(v)),
            ),
            _slider(
              key: const Key('custom-color-saturation'),
              label: tr('Strength'),
              value: _hsv.saturation,
              max: 1,
              track: [
                _hsv.withSaturation(0).toColor(),
                _hsv.withSaturation(1).toColor(),
              ],
              onChanged: (v) => _set(_hsv.withSaturation(v)),
            ),
            _slider(
              key: const Key('custom-color-brightness'),
              label: tr('Brightness'),
              value: _hsv.value,
              max: 1,
              track: [Colors.black, hueOnly.withSaturation(_hsv.saturation).toColor()],
              onChanged: (v) => _set(_hsv.withValue(v)),
            ),
            const SizedBox(height: 8),
            TextField(
              key: const Key('custom-color-hex'),
              controller: _hex,
              textCapitalization: TextCapitalization.characters,
              maxLength: 7,
              inputFormatters: [
                FilteringTextInputFormatter.allow(RegExp('[#0-9a-fA-F]')),
              ],
              decoration: InputDecoration(
                labelText: tr('Hex'),
                prefixText: '#',
                counterText: '',
              ),
              onChanged: _typedHex,
            ),
            const SizedBox(height: 20),
            FilledButton(
              key: const Key('custom-color-use'),
              onPressed: () =>
                  Navigator.of(context).pop<int>(_color.toARGB32() | 0xFF000000),
              child: const Tr('Use this colour'),
            ),
          ],
        ),
      ),
    );
  }
}
