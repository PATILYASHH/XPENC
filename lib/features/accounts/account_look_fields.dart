import 'package:flutter/material.dart';

import '../../core/app_icons.dart';
import '../../core/widgets/app_surfaces.dart';
import '../../core/widgets/color_swatch_picker.dart';
import '../../core/widgets/icon_picker_sheet.dart';
import '../../core/l10n/l10n.dart';

/// Preset colours for an account — the shared ones (GitHub #237).
const accountPresetColors = kSwatchColors;

/// The colour dots shared by the Add and Edit account sheets (and a mode's
/// wallet): the shared [ColorSwatchPicker], with ＋ for a colour of one's
/// own.
class AccountColorPicker extends StatelessWidget {
  const AccountColorPicker({
    required this.selected,
    required this.onChanged,
    super.key,
  });

  final int selected;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) =>
      ColorSwatchPicker(selected: selected, onChanged: onChanged);
}

/// A single tile showing the chosen icon; tapping it opens the searchable
/// icon sheet instead of a fixed row limited to the account types.
class AccountIconField extends StatelessWidget {
  const AccountIconField({
    required this.iconKey,
    required this.colorValue,
    required this.onChanged,
    super.key,
  });

  final String iconKey;
  final int colorValue;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = Color(colorValue);
    return GestureDetector(
      onTap: () async {
        final picked = await showIconPickerSheet(
          context,
          selected: iconKey,
          accentColor: color,
        );
        if (picked != null) onChanged(picked);
      },
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: BoxDecoration(
          border: Border.all(color: theme.colorScheme.outline),
          borderRadius: BorderRadius.circular(16),
        ),
        child: Row(
          children: [
            Container(
              width: 44,
              height: 44,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: color.withValues(alpha: 0.15),
                shape: BoxShape.circle,
              ),
              child: AppIcon(AppIcons.resolve(iconKey), color: color),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Tr(
                'Tap to change',
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ),
            AppIcon(
              Icons.chevron_right_rounded,
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ],
        ),
      ),
    );
  }
}
