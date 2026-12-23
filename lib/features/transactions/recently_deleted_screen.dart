import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../core/app_icons.dart';
import '../../core/money.dart';
import '../../core/security/nct.dart';
import '../../core/theme/app_colors.dart';
import '../../core/widgets/app_surfaces.dart';
import '../../core/widgets/money_text.dart';
import '../../core/widgets/nav_bar_inset.dart';
import '../../core/l10n/l10n.dart';
import '../../data/database.dart';
import '../../data/providers.dart';
import '../../data/tables.dart';

/// Everything in Recently deleted, newest first.
final recentlyDeletedProvider = StreamProvider<List<DeletedTransactionRow>>(
  (ref) => ref.watch(dbProvider).watchRecentlyDeleted(),
);

/// What a Recently deleted row shows, read from its snapshot. Only what the
/// list needs — restoring reads the snapshot itself.
class DeletedTx {
  const DeletedTx({
    required this.trashId,
    required this.deletedAt,
    required this.type,
    required this.amount,
    required this.accountId,
    required this.date,
    required this.isNct,
    this.toAccountId,
    this.categoryId,
    this.note,
    this.payee,
  });

  /// Null when the snapshot can't be read — a row from a later version.
  static DeletedTx? from(DeletedTransactionRow row) {
    try {
      final payload = jsonDecode(row.payload) as Map<String, dynamic>;
      final tx = payload['tx'] as Map<String, dynamic>;
      return DeletedTx(
        trashId: row.id,
        deletedAt: row.deletedAt,
        type: TxType.values.byName(tx['type'] as String),
        amount: Money(tx['amount'] as int),
        accountId: tx['account_id'] as int,
        toAccountId: tx['to_account_id'] as int?,
        categoryId: tx['category_id'] as int?,
        date: DateTime.parse(tx['date'] as String),
        note: tx['note'] as String?,
        payee: tx['payee'] as String?,
        isNct: tx['is_nct'] == true || tx['is_nct'] == 1,
      );
    } catch (_) {
      return null;
    }
  }

  final int trashId;
  final DateTime deletedAt;
  final TxType type;
  final Money amount;
  final int accountId;
  final int? toAccountId;
  final int? categoryId;
  final DateTime date;
  final String? note;
  final String? payee;
  final bool isNct;

  /// Whole days left before it goes for good, at least 0.
  int daysLeft(DateTime now) {
    final goes = deletedAt.add(
      const Duration(days: AppDatabase.recentlyDeletedDays),
    );
    final left = goes.difference(now).inHours / 24;
    return left <= 0 ? 0 : left.ceil();
  }
}

/// Shows "Transaction deleted" with an Undo that puts it back — for every
/// place a transaction can be deleted from (GitHub #257). [trashId] is what
/// [AppDatabase.deleteTransaction] returned; null shows no Undo.
void showDeletedSnackBar(
  ScaffoldMessengerState messenger,
  AppDatabase db,
  int? trashId,
) {
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        content: const Tr('Transaction deleted'),
        persist: snackBarWithActionPersists,
        action: trashId == null
            ? null
            : SnackBarAction(
                label: tr('Undo'),
                onPressed: () async {
                  try {
                    await db.restoreDeletedTransaction(trashId);
                  } on ArgumentError catch (e) {
                    messenger.showSnackBar(
                      SnackBar(content: Text('${e.message}')),
                    );
                  }
                },
              ),
      ),
    );
}

/// More → Recently deleted: transactions deleted in the last 30 days, each
/// one tap from being put back as it was.
class RecentlyDeletedScreen extends ConsumerStatefulWidget {
  const RecentlyDeletedScreen({super.key});

  @override
  ConsumerState<RecentlyDeletedScreen> createState() =>
      _RecentlyDeletedScreenState();
}

class _RecentlyDeletedScreenState extends ConsumerState<RecentlyDeletedScreen> {
  @override
  void initState() {
    super.initState();
    // What's past 30 days goes before the list is shown.
    ref.read(dbProvider).purgeRecentlyDeleted();
  }

  Future<void> _restore(DeletedTx t) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      await ref.read(dbProvider).restoreDeletedTransaction(t.trashId);
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(const SnackBar(content: Tr('Put back')));
    } on ArgumentError catch (e) {
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text('${e.message}')));
    }
  }

  Future<bool> _confirm(String title, String body, String action) async =>
      await showAppDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          icon: const AppIcon(Icons.delete_forever_outlined),
          title: Text(title),
          content: Text(body),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Tr('Cancel'),
            ),
            FilledButton(
              style: FilledButton.styleFrom(
                minimumSize: const Size(0, 44),
                backgroundColor: AppColors.expense,
                foregroundColor: Colors.white,
              ),
              onPressed: () => Navigator.pop(context, true),
              child: Text(action),
            ),
          ],
        ),
      ) ??
      false;

  Future<void> _deleteForever(DeletedTx t) async {
    if (!await _confirm(
      tr('Delete for good?'),
      tr("It can't be put back after this."),
      tr('Delete'),
    )) {
      return;
    }
    await ref.read(dbProvider).deleteForever([t.trashId]);
  }

  Future<void> _empty(int count) async {
    if (!await _confirm(
      tr('Empty Recently deleted?'),
      count == 1
          ? tr("1 transaction goes for good. It can't be put back after this.")
          : tr(
              "{0} transactions go for good. They can't be put back after "
              'this.',
              ['$count'],
            ),
      tr('Empty'),
    )) {
      return;
    }
    await ref.read(dbProvider).emptyRecentlyDeleted();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final rows = ref.watch(recentlyDeletedProvider).valueOrNull;
    final items = [
      for (final r in rows ?? const <DeletedTransactionRow>[])
        ?DeletedTx.from(r),
    ];

    return Scaffold(
      appBar: AppTopBar(
        title: const Tr('Recently deleted'),
        actions: [
          if (items.isNotEmpty)
            TextButton(
              key: const Key('emptyRecentlyDeleted'),
              onPressed: () => _empty(items.length),
              child: const Tr('Empty'),
            ),
        ],
      ),
      body: rows == null
          ? const Center(child: CircularProgressIndicator())
          : items.isEmpty
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(32),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    AppIcon(
                      Icons.delete_outline_rounded,
                      size: 48,
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                    const SizedBox(height: 12),
                    Tr(
                      'Nothing deleted lately. A deleted transaction stays '
                      'here for 30 days, so it can be put back.',
                      textAlign: TextAlign.center,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
            )
          : ListView(
              padding: const EdgeInsets.fromLTRB(
                16,
                8,
                16,
                24,
              ).plusNavBar(context),
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(4, 0, 4, 12),
                  child: Tr(
                    'Deleted transactions stay here for 30 days. Putting one '
                    'back puts its balance back too.',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
                for (final t in items)
                  _DeletedTile(
                    item: t,
                    onRestore: () => _restore(t),
                    onDeleteForever: () => _deleteForever(t),
                  ),
              ],
            ),
    );
  }
}

class _DeletedTile extends ConsumerWidget {
  const _DeletedTile({
    required this.item,
    required this.onRestore,
    required this.onDeleteForever,
  });

  final DeletedTx item;
  final VoidCallback onRestore;
  final VoidCallback onDeleteForever;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    final accounts = ref.watch(allAccountMapProvider);
    final category = ref.watch(categoryMapProvider)[item.categoryId];
    final account = accounts[item.accountId]?.name ?? tr('Deleted account');
    final title = item.type == TxType.transfer
        ? tr('{0} → {1}', [
            account,
            accounts[item.toAccountId]?.name ?? tr('Deleted account'),
          ])
        : (item.note?.trim().isNotEmpty ?? false)
        ? item.note!.trim()
        : (item.payee?.trim().isNotEmpty ?? false)
        ? item.payee!.trim()
        : category?.name ?? tr('Uncategorized');
    final days = item.daysLeft(DateTime.now());
    final when = DateFormat.yMMMd().format(item.date);

    // A hide-from-screenshots entry stays frosted here too (GitHub #143):
    // the row itself under NctVeil, the buttons below it in the clear.
    final row = Row(
      children: [
        CircleAvatar(
          radius: 18,
          backgroundColor: theme.colorScheme.surfaceContainerHighest,
          child: AppIcon(
            item.type == TxType.transfer
                ? Icons.swap_horiz_rounded
                : AppIcons.resolve(category?.iconKey ?? 'other'),
            size: 18,
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.titleSmall,
              ),
              const SizedBox(height: 2),
              Text(
                item.type == TxType.transfer
                    ? when
                    : tr('{0} · {1}', [account, when]),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodySmall?.copyWith(color: muted),
              ),
            ],
          ),
        ),
        const SizedBox(width: 8),
        MoneyText(
          item.amount,
          color: colorForTxType(item.type),
          style: theme.textTheme.titleSmall?.copyWith(
            fontWeight: FontWeight.w700,
          ),
        ),
      ],
    );

    return AppCard(
      margin: const EdgeInsets.only(bottom: 10),
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 8, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            NctVeil(active: item.isNct, child: row),
            const SizedBox(height: 4),
            Row(
              children: [
                const SizedBox(width: 48),
                Expanded(
                  child: Text(
                    days <= 1
                        ? tr('Goes for good within a day')
                        : tr('Goes for good in {0} days', ['$days']),
                    style: theme.textTheme.bodySmall?.copyWith(color: muted),
                  ),
                ),
                IconButton(
                  tooltip: tr('Delete for good'),
                  onPressed: onDeleteForever,
                  icon: const AppIcon(Icons.delete_forever_outlined, size: 20),
                ),
                TextButton.icon(
                  key: Key('restore-${item.trashId}'),
                  onPressed: onRestore,
                  icon: const AppIcon(Icons.restore_rounded, size: 18),
                  label: const Tr('Put back'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
