import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../core/l10n/l10n.dart';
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

/// The transaction page's Duplicate (GitHub #241): no dialog. A copy for
/// today straight away when [tx] is today's (or not loaded yet); otherwise
/// a menu of the same two items the list's hold menu has — today, or the
/// original date — each one tap.
class DuplicateButton extends StatelessWidget {
  const DuplicateButton({required this.transactionId, this.tx, super.key});

  final int transactionId;
  final TransactionRow? tx;

  @override
  Widget build(BuildContext context) {
    final row = tx;
    if (row == null || !offersKeepDate(row)) {
      return IconButton(
        key: const Key('duplicate-button'),
        icon: const AppIcon(Icons.content_copy_outlined),
        tooltip: tr('Duplicate'),
        onPressed: () => context.push(duplicateRoute(transactionId)),
      );
    }
    return PopupMenuButton<bool>(
      key: const Key('duplicate-button'),
      icon: const AppIcon(Icons.content_copy_outlined),
      tooltip: tr('Duplicate'),
      onSelected: (keepDate) =>
          context.push(duplicateRoute(transactionId, keepDate: keepDate)),
      itemBuilder: (_) => [
        PopupMenuItem(
          key: const Key('duplicate-today'),
          value: false,
          child: ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const AppIcon(Icons.content_copy_outlined),
            title: const Tr('Duplicate'),
            subtitle: const Tr('Dated today'),
          ),
        ),
        PopupMenuItem(
          key: const Key('duplicate-keep-date'),
          value: true,
          child: ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const AppIcon(Icons.event_repeat_rounded),
            title: const Tr('Duplicate on original date'),
            subtitle: Text(_day(row.date)),
          ),
        ),
      ],
    );
  }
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
      title: const Tr('Duplicate on original date'),
      subtitle: Text(tr('{0} · same details', [_day(tx.date)])),
      onTap: () => onPick(true),
    ),
];

/// `3 Dec`, or `3 Dec 2025` from another year.
String _day(DateTime date) => date.year == DateTime.now().year
    ? DateFormat('d MMM').format(date)
    : DateFormat('d MMM yyyy').format(date);
