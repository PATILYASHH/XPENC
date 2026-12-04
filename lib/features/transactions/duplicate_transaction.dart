import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../core/l10n/l10n.dart';
import '../../core/widgets/action_sheet.dart';
import '../../core/widgets/app_surfaces.dart';
import '../../data/database.dart';

/// Add, filled in from transaction [id] (GitHub #92): dated today, or with
/// [keepDate] on the source's own date and time (GitHub #230).
String duplicateRoute(int id, {bool keepDate = false}) =>
    '/add?duplicate=$id${keepDate ? '&keepDate=1' : ''}';

/// Only a transaction from another day has an "own date" to keep that
/// differs from today's.
bool offersKeepDate(TransactionRow tx) =>
    !DateUtils.isSameDay(tx.date, DateTime.now());

/// The detail screen's Duplicate: a copy for today straight away when [tx]
/// is today's; otherwise a choice of today or [tx]'s own date.
Future<void> duplicateTransaction(
  BuildContext context,
  TransactionRow tx,
) async {
  if (!offersKeepDate(tx)) {
    context.push(duplicateRoute(tx.id));
    return;
  }
  final keepDate = await showActionSheet<bool>(
    context: context,
    title: tr('Duplicate'),
    optionCount: 2,
    options: (sheetContext) => duplicateTiles(
      tx,
      onPick: (keep) => Navigator.of(sheetContext).pop(keep),
    ),
  );
  if (keepDate == null || !context.mounted) return;
  context.push(duplicateRoute(tx.id, keepDate: keepDate));
}

/// The Duplicate rows: a copy dated today, and — for a transaction from
/// another day — one on that day ([onPick] gets true for that one).
List<Widget> duplicateTiles(
  TransactionRow tx, {
  required ValueChanged<bool> onPick,
}) => [
  AppListTile(
    key: const Key('duplicate-today'),
    leading: const AppIcon(Icons.content_copy_outlined),
    title: const Tr('Duplicate'),
    subtitle: const Tr('A new one dated today, with these details'),
    onTap: () => onPick(false),
  ),
  if (offersKeepDate(tx))
    AppListTile(
      key: const Key('duplicate-keep-date'),
      leading: const AppIcon(Icons.event_repeat_rounded),
      title: Text(tr('Duplicate on {0}', [_day(tx.date)])),
      subtitle: const Tr('Same date, same details'),
      onTap: () => onPick(true),
    ),
];

/// `3 Dec`, or `3 Dec 2025` from another year.
String _day(DateTime date) => date.year == DateTime.now().year
    ? DateFormat('d MMM').format(date)
    : DateFormat('d MMM yyyy').format(date);
