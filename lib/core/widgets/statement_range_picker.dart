import 'package:flutter/material.dart';

import 'app_surfaces.dart';
import '../../core/l10n/l10n.dart';

/// This month / Last month / a custom range picked via the platform's
/// built-in range picker — the same choice sheet every statement download
/// (per-account, per-budget-category, and the combined all-accounts one)
/// offers, so picking a period always feels the same.
Future<DateTimeRange?> pickStatementRange(BuildContext context) async {
  final picked = await _pick(context, offerAllTime: false);
  return picked?.range;
}

/// [pickStatementRangeOrAllTime] resolved to dates: "All time" runs from
/// [firstEntry] (the first entry's date; today when there's none) to the
/// end of today. Null is a cancel. For statement PDFs (GitHub #260),
/// which print the range they cover.
Future<DateTimeRange?> pickStatementRangeAllTimeFrom(
  BuildContext context,
  Future<DateTime?> Function() firstEntry,
) async {
  final picked = await pickStatementRangeOrAllTime(context);
  if (picked == null) return null;
  final range = picked.range;
  if (range != null) return range;
  final now = DateTime.now();
  final first = await firstEntry() ?? now;
  return DateTimeRange(
    start: DateTime(first.year, first.month, first.day),
    end: DateTime(now.year, now.month, now.day, 23, 59, 59),
  );
}

/// [pickStatementRange] with an "All time" choice on top — for a ledger
/// shared with someone, where the whole history is the usual ask. A null
/// result is a cancel; a null `range` inside it is "All time".
Future<({DateTimeRange? range})?> pickStatementRangeOrAllTime(
  BuildContext context,
) => _pick(context, offerAllTime: true);

Future<({DateTimeRange? range})?> _pick(
  BuildContext context, {
  required bool offerAllTime,
}) async {
  final now = DateTime.now();
  final choice = await showAppSheet<String>(
    context: context,
    showDragHandle: true,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
    ),
    builder: (sheetContext) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 8),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Tr(
                'Statement period',
                style: Theme.of(
                  sheetContext,
                ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
              ),
            ),
          ),
          if (offerAllTime)
            AppListTile(
              leading: const AppIcon(Icons.all_inclusive_rounded),
              title: const Tr('All time'),
              subtitle: const Tr('Every entry, from the very first'),
              onTap: () => Navigator.of(sheetContext).pop('all'),
            ),
          AppListTile(
            leading: const AppIcon(Icons.calendar_today_outlined),
            title: const Tr('This month'),
            onTap: () => Navigator.of(sheetContext).pop('this'),
          ),
          AppListTile(
            leading: const AppIcon(Icons.calendar_view_month_outlined),
            title: const Tr('Last month'),
            onTap: () => Navigator.of(sheetContext).pop('last'),
          ),
          AppListTile(
            leading: const AppIcon(Icons.date_range_outlined),
            title: const Tr('Custom range'),
            onTap: () => Navigator.of(sheetContext).pop('custom'),
          ),
          const SizedBox(height: 8),
        ],
      ),
    ),
  );
  if (choice == null) return null;

  switch (choice) {
    case 'all':
      return (range: null);
    case 'this':
      return (
        range: DateTimeRange(
          start: DateTime(now.year, now.month),
          end: DateTime(
            now.year,
            now.month + 1,
          ).subtract(const Duration(days: 1)),
        ),
      );
    case 'last':
      return (
        range: DateTimeRange(
          start: DateTime(now.year, now.month - 1),
          end: DateTime(now.year, now.month).subtract(const Duration(days: 1)),
        ),
      );
    default:
      if (!context.mounted) return null;
      final custom = await showDateRangePicker(
        context: context,
        firstDate: DateTime(2000),
        lastDate: now,
        initialDateRange: DateTimeRange(
          start: DateTime(now.year, now.month),
          end: now,
        ),
      );
      return custom == null ? null : (range: custom);
  }
}
