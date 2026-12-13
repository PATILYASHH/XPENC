import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../core/currency.dart';
import '../../core/money.dart';
import '../../core/platform/stored_images.dart';
import '../../core/security/nct.dart';
import '../../core/theme/bar_page_transition.dart';
import '../../core/widgets/app_surfaces.dart';
import '../../core/widgets/custom_icon_badge.dart';
import '../../core/widgets/error_view.dart';
import '../../core/widgets/money_text.dart';
import '../../data/database.dart';
import '../../data/mode_providers.dart';
import '../../data/modes_db.dart';
import '../../data/providers.dart';
import '../../data/tables.dart';
import '../auto/recurring_rule_sheet.dart';
import '../modes/mode_widgets.dart';
import '../share/share_flows.dart';
import '../tags/tag_picker_sheet.dart';
import 'duplicate_transaction.dart';
import 'transaction_link_picker_sheet.dart';
import '../../core/l10n/l10n.dart';

/// Read-only view of a single transaction, with edit + delete in the app bar.
///
/// A transfer is neither income nor expense — it never has a category and its
/// amount renders plain (no `+`/`-`), only income and expenses are signed.
class TransactionDetailScreen extends ConsumerWidget {
  const TransactionDetailScreen({required this.transactionId, super.key});

  final int transactionId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final txAsync = ref.watch(transactionByIdProvider(transactionId));
    final t = txAsync.valueOrNull;
    // Only an income or expense has a category/account shape a recurring
    // rule can reuse, and one already posted by a rule doesn't need another.
    final canMakeRecurring =
        t != null && t.type.isIncomeOrExpense && t.recurringRuleId == null;

    return Scaffold(
      appBar: AppTopBar(
        title: const Tr('Transaction'),
        actions: [
          if (t != null)
            IconButton(
              icon: const AppIcon(Icons.ios_share_rounded),
              tooltip: tr('Share'),
              onPressed: () => shareTransaction(context, t),
            ),
          if (canMakeRecurring)
            IconButton(
              icon: const AppIcon(Icons.autorenew_rounded),
              tooltip: tr('Make recurring'),
              onPressed: () => showRecurringRuleSheet(context, prefillFrom: t),
            ),
          // A correction is the difference between two balances on one
          // day — duplicating or re-typing it makes no sense. Delete undoes
          // it; a new correction from the account fixes it.
          if (t == null || !t.type.isCorrection) ...[
            IconButton(
              icon: const AppIcon(Icons.content_copy_outlined),
              tooltip: tr('Duplicate'),
              // Today's copy, or — for one from another day — a choice of
              // today or that day (GitHub #230).
              onPressed: () => t == null
                  ? context.push(duplicateRoute(transactionId))
                  : duplicateTransaction(context, t),
            ),
            IconButton(
              icon: const AppIcon(Icons.edit_outlined),
              tooltip: tr('Edit'),
              onPressed: () => context.push('/add?id=$transactionId'),
            ),
          ],
          IconButton(
            icon: const AppIcon(Icons.delete_outline),
            tooltip: tr('Delete'),
            onPressed: () => _confirmDelete(context, ref),
          ),
        ],
      ),
      body: txAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => ErrorView(
          title: tr('Something went wrong'),
          message: tr("Couldn't load this transaction."),
          detail: '$e',
          onRetry: () => ref.invalidate(transactionByIdProvider(transactionId)),
        ),
        data: (t) {
          if (t == null) {
            return ErrorView(
              title: tr('Transaction not found'),
              message: tr('It may have been deleted.'),
            );
          }
          // Shown in full here, so an NCT transaction keeps captures
          // blocked while it's open (GitHub #143).
          return SecureWhile(
            active: t.isNct,
            child: _TransactionView(transaction: t),
          );
        },
      ),
    );
  }

  Future<void> _confirmDelete(BuildContext context, WidgetRef ref) async {
    final theme = Theme.of(context);
    // Capture before the first await — never touch `context` across the gap.
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);

    final confirmed = await showAppDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Tr('Delete this transaction?'),
        content: const Tr('The amount will be added back to your balance.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Tr('Cancel'),
          ),
          TextButton(
            style: TextButton.styleFrom(
              foregroundColor: theme.colorScheme.error,
            ),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Tr('Delete'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;

    try {
      await ref.read(dbProvider).deleteTransaction(transactionId);
      navigator.pop();
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(const SnackBar(content: Tr('Transaction deleted')));
    } catch (e) {
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(tr('Could not delete: {0}', [e]))));
    }
  }
}

/// The loaded body: hero amount + a card of labelled detail rows.
class _TransactionView extends ConsumerWidget {
  const _TransactionView({required this.transaction});

  final TransactionRow transaction;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final categoryMap = ref.watch(categoryMapProvider);
    final accountMap = ref.watch(allAccountMapProvider);
    final recurringRuleMap = ref.watch(recurringRuleMapProvider);
    final tags =
        ref.watch(transactionTagsByTxProvider)[transaction.id] ?? const [];
    final splits =
        ref.watch(transactionSplitsByTxProvider)[transaction.id] ?? const [];
    final t = transaction;

    final note = t.note?.trim();
    final noteText = (note == null || note.isEmpty) ? '—' : note;
    final rule = t.recurringRuleId == null
        ? null
        : recurringRuleMap[t.recurringRuleId];

    return ListView(
      // Explicit padding drops ListView's nav-bar inset; re-add it (#137).
      padding: EdgeInsets.fromLTRB(
        20,
        12,
        20,
        32 + MediaQuery.of(context).padding.bottom,
      ),
      children: [
        _Hero(transaction: t),
        if (t.paymentGroupId != null) ...[
          const SizedBox(height: 16),
          _PaymentGroupBanner(transaction: t),
        ],
        const SizedBox(height: 16),
        _LinkedTransactionsCard(transaction: t),
        const SizedBox(height: 24),
        AppCard(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 6),
            child: Column(
              children: [
                _detailRow(
                  context,
                  tr('Date'),
                  _valueText(
                    context,
                    DateFormat('EEEE, d MMM yyyy').format(t.date),
                  ),
                ),
                _divider(theme),
                _detailRow(
                  context,
                  splits.isEmpty ? tr('Category') : tr('Split into'),
                  splits.isEmpty
                      ? _categoryValue(context, t, categoryMap)
                      : _splitCategoryValue(context, splits, categoryMap),
                ),
                _divider(theme),
                _detailRow(
                  context,
                  tr('Account'),
                  _accountValue(context, t, accountMap),
                ),
                if (t.foreignCurrencyCode != null &&
                    t.foreignAmount != null) ...[
                  _divider(theme),
                  _detailRow(
                    context,
                    tr('Original amount'),
                    _valueText(context, _foreignAmountValue(t)),
                  ),
                ],
                // Income takes a payee too (#62) — a refund's shop, a salary's
                // employer — so show it for both, not only money out (#224).
                if (t.type.isIncomeOrExpense) ...[
                  _divider(theme),
                  _detailRow(
                    context,
                    tr('Payee'),
                    _valueText(
                      context,
                      t.payee?.trim().isNotEmpty == true
                          ? t.payee!.trim()
                          : '—',
                    ),
                  ),
                ],
                if (rule != null) ...[
                  _divider(theme),
                  _detailRow(
                    context,
                    tr('Auto'),
                    _valueText(context, tr('Posted by "{0}"', [rule.name])),
                  ),
                ],
                _divider(theme),
                _TagsRow(transaction: t, tags: tags),
                _divider(theme),
                _ModeRow(transaction: t),
                _divider(theme),
                _detailRow(context, tr('Note'), _valueText(context, noteText)),
                _divider(theme),
                _NctRow(transaction: t),
              ],
            ),
          ),
        ),
        if (t.imagePath != null) ...[
          const SizedBox(height: 20),
          _ReceiptCard(path: t.imagePath!),
        ],
      ],
    );
  }
}

/// Thumbnail of the attached receipt; tapping opens it full-screen, pinch to
/// zoom. A file that's vanished from disk (moved, a restored backup pointing
/// at a path this device never had) degrades to a plain message instead of
/// crashing the screen.
class _ReceiptCard extends StatelessWidget {
  const _ReceiptCard({required this.path});

  final String path;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return AppCard(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => _openFullScreen(context),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
              child: Row(
                children: [
                  AppIcon(
                    Icons.receipt_long_outlined,
                    size: 18,
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                  const SizedBox(width: 8),
                  Tr(
                    'Receipt',
                    style: theme.textTheme.labelLarge?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 220),
              child: Image(
                image: StoredImages.provider(path),
                width: double.infinity,
                fit: BoxFit.cover,
                errorBuilder: (_, _, _) => Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                  child: Tr(
                    "This receipt's file is missing from the device.",
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _openFullScreen(BuildContext context) {
    Navigator.of(context).push(
      PageRouteBuilder<void>(
        opaque: false,
        barrierColor: Colors.black,
        pageBuilder: (context, _, _) => Scaffold(
          backgroundColor: Colors.black,
          appBar: AppTopBar(
            backgroundColor: Colors.black,
            iconTheme: const IconThemeData(color: Colors.white),
          ),
          body: Center(
            child: InteractiveViewer(
              child: Image(
                image: StoredImages.provider(path),
                errorBuilder: (_, _, _) => const AppIcon(
                  Icons.broken_image_outlined,
                  color: Colors.white54,
                  size: 64,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Big signed amount (plain for transfers) with a coloured type chip beneath.
class _Hero extends StatelessWidget {
  const _Hero({required this.transaction});

  final TransactionRow transaction;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final t = transaction;
    final color = colorForTxType(t.type);
    final isTransfer = t.type == TxType.transfer;

    // Money that left the account reads negative so its sign matches its
    // colour; transfers render without a sign at all.
    final displayAmount =
        t.type.takesFromAccount
        ? -t.amount
        : t.amount;
    // The row's own snapshotted currency — authoritative regardless of
    // whether the account it was posted from could somehow have a
    // different currency today (it can't, once posted, but the
    // transaction is self-describing either way).
    final currency = t.currencyCode == null
        ? null
        : currencyForCode(t.currencyCode!);

    final (String label, IconData icon) = switch (t.type) {
      TxType.income => (tr('Money in'), Icons.arrow_downward_rounded),
      TxType.expense => (tr('Money out'), Icons.arrow_upward_rounded),
      TxType.transfer => ('Transfer', Icons.swap_horiz_rounded),
      TxType.personOut => (tr('Gave to person'), Icons.call_made_rounded),
      TxType.personIn => (tr('Received from person'), Icons.call_received_rounded),
      TxType.correctionIn => (tr('Correction · added'), Icons.tune_rounded),
      TxType.correctionOut => (tr('Correction · removed'), Icons.tune_rounded),
    };

    return Column(
      children: [
        const SizedBox(height: 8),
        if (t.customIcon != null) ...[
          Container(
            width: 52,
            height: 52,
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.12),
              shape: BoxShape.circle,
            ),
            alignment: Alignment.center,
            child: CustomIconBadge(
              value: t.customIcon!,
              size: 52,
              color: color,
            ),
          ),
          const SizedBox(height: 10),
        ],
        FittedBox(
          fit: BoxFit.scaleDown,
          child: MoneyText(
            displayAmount,
            signed: !isTransfer,
            color: color,
            currency: currency,
            style: theme.textTheme.displaySmall?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
        const SizedBox(height: 14),
        Chip(
          avatar: AppIcon(icon, size: 18, color: color),
          label: Text(label),
          labelStyle: theme.textTheme.labelLarge?.copyWith(
            color: color,
            fontWeight: FontWeight.w600,
          ),
          backgroundColor: color.withValues(alpha: 0.12),
          side: BorderSide.none,
        ),
      ],
    );
  }
}

/// A banner for any `paymentGroupId` group — a hybrid/split payment (one
/// purchase, several accounts, see GitHub #43), a cash expense with change
/// routed to another account (see GitHub #55), or a loan payment split into
/// interest and principal (see `AppDatabase._postLoanPaymentLegs`). The
/// first and third read as a meaningful "total paid" when summed; a change
/// group mixes an expense with a transfer that isn't part of the purchase
/// price, so summing it would mislabel the change amount. Lists every other
/// leg so the full picture is one tap away.
class _PaymentGroupBanner extends ConsumerWidget {
  const _PaymentGroupBanner({required this.transaction});

  final TransactionRow transaction;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final legsAsync = ref.watch(paymentGroupLegsProvider(transaction.id));
    final accountMap = ref.watch(allAccountMapProvider);

    return legsAsync.when(
      loading: () => const SizedBox.shrink(),
      error: (_, _) => const SizedBox.shrink(),
      data: (legs) {
        // The group might already be down to one leg (siblings deleted) —
        // nothing left worth calling "split".
        if (legs.length < 2) return const SizedBox.shrink();

        TransactionRow? transferLeg;
        for (final l in legs) {
          if (l.type == TxType.transfer) {
            transferLeg = l;
            break;
          }
        }
        final isLoanGroup =
            transferLeg != null &&
            accountMap[transferLeg.toAccountId]?.type == AccountType.loan;
        final isChangeGroup = !isLoanGroup && transferLeg != null;
        final others = legs.where((l) => l.id != transaction.id).toList();
        final total = legs.fold(const Money.zero(), (s, l) => s + l.amount);
        final headline = isLoanGroup
            ? tr('Loan payment · total {0}', [MoneyFormat.symbol(total)])
            : isChangeGroup
            ? tr('Change also went elsewhere')
            : tr('Split payment · total {0}', [MoneyFormat.symbol(total)]);

        return AppCard(
          color: theme.colorScheme.secondaryContainer.withValues(alpha: 0.4),
          margin: EdgeInsets.zero,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    AppIcon(
                      isLoanGroup
                          ? Icons.account_balance_rounded
                          : isChangeGroup
                          ? Icons.currency_exchange_rounded
                          : Icons.call_split_rounded,
                      size: 18,
                      color: theme.colorScheme.onSecondaryContainer,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        headline,
                        style: theme.textTheme.labelLarge?.copyWith(
                          color: theme.colorScheme.onSecondaryContainer,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ],
                ),
                for (final leg in others) ...[
                  const SizedBox(height: 8),
                  InkWell(
                    onTap: () => pushZoom(context, '/transaction/${leg.id}'),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            // A leg's own type tells its own story — the
                            // transfer leg is "the change", whichever side
                            // of the group this banner happens to render on.
                            // A loan payment's legs are principal + interest,
                            // not change or a second paying account.
                            isLoanGroup
                                ? (leg.type == TxType.transfer
                                      ? tr('Principal to '
                                            '{0}', [accountMap[leg.toAccountId]?.name ?? '—'])
                                      : tr('Interest'))
                                : leg.type == TxType.transfer
                                ? tr('Change to '
                                      '{0}', [accountMap[leg.toAccountId]?.name ?? '—'])
                                : tr('Also {0}', [accountMap[leg.accountId]?.name ?? '—']),
                            style: theme.textTheme.bodyMedium?.copyWith(
                              color: theme.colorScheme.onSecondaryContainer,
                            ),
                          ),
                        ),
                        Text(
                          MoneyFormat.symbol(leg.amount),
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: theme.colorScheme.onSecondaryContainer,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        AppIcon(
                          Icons.chevron_right_rounded,
                          size: 18,
                          color: theme.colorScheme.onSecondaryContainer,
                        ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
        );
      },
    );
  }
}

/// Manual, bidirectional links to other transactions — e.g. an old charge
/// and its refund — so each carries a button straight to the other, the way
/// GitHub links two issues (see GitHub #64). Unlike [_PaymentGroupBanner]
/// this always renders, even with zero links, so the link button stays
/// discoverable.
class _LinkedTransactionsCard extends ConsumerWidget {
  const _LinkedTransactionsCard({required this.transaction});

  final TransactionRow transaction;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final linksAsync = ref.watch(linkedTransactionsProvider(transaction.id));

    return AppCard(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 8, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                AppIcon(
                  Icons.link_rounded,
                  size: 18,
                  color: theme.colorScheme.onSurfaceVariant,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Tr(
                    'Linked transactions',
                    style: theme.textTheme.labelLarge?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                IconButton(
                  icon: const AppIcon(Icons.add_link_rounded),
                  tooltip: tr('Link to another transaction'),
                  visualDensity: VisualDensity.compact,
                  onPressed: () => _pickAndLink(
                    context,
                    ref,
                    linksAsync.valueOrNull ?? const [],
                  ),
                ),
              ],
            ),
            linksAsync.when(
              loading: () => const SizedBox.shrink(),
              error: (_, _) => const SizedBox.shrink(),
              data: (links) {
                if (links.isEmpty) {
                  return Padding(
                    padding: const EdgeInsets.fromLTRB(26, 0, 8, 0),
                    child: Tr(
                      'No linked transactions yet.',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  );
                }
                return Column(
                  children: [
                    for (final linked in links)
                      _LinkedTxRow(
                        linked: linked,
                        onUnlink: () => _unlink(context, ref, linked.id),
                      ),
                  ],
                );
              },
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _pickAndLink(
    BuildContext context,
    WidgetRef ref,
    List<TransactionRow> existing,
  ) async {
    final messenger = ScaffoldMessenger.of(context);
    final picked = await showAppSheet<int>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => TransactionLinkPickerSheet(
        excludeIds: {transaction.id, ...existing.map((t) => t.id)},
      ),
    );
    if (picked == null) return;
    try {
      await ref.read(dbProvider).addTransactionLink(transaction.id, picked);
    } catch (e) {
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(tr('Could not link: {0}', [e]))));
    }
  }

  Future<void> _unlink(BuildContext context, WidgetRef ref, int otherId) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      await ref.read(dbProvider).removeTransactionLink(transaction.id, otherId);
    } catch (e) {
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(tr('Could not remove link: {0}', [e]))));
    }
  }
}

/// One linked transaction: tapping the row navigates to it, same as a
/// [_PaymentGroupBanner] leg; the trailing button removes just this link.
class _LinkedTxRow extends StatelessWidget {
  const _LinkedTxRow({required this.linked, required this.onUnlink});

  final TransactionRow linked;
  final VoidCallback onUnlink;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isTransfer = linked.type == TxType.transfer;
    final note = linked.note?.trim();
    final payee = linked.payee?.trim();
    final title = (note != null && note.isNotEmpty)
        ? note
        : (payee != null && payee.isNotEmpty)
        ? payee
        : _typeLabel(linked.type);
    final displayAmount =
        linked.type.takesFromAccount
        ? -linked.amount
        : linked.amount;
    final currency = linked.currencyCode == null
        ? null
        : currencyForCode(linked.currencyCode!);

    return Row(
      children: [
        Expanded(
          child: NctVeil(
            active: linked.isNct,
            child: InkWell(
              onTap: () => pushZoom(context, '/transaction/${linked.id}'),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodyMedium,
                      ),
                    ),
                    const SizedBox(width: 8),
                    MoneyText(
                      displayAmount,
                      signed: !isTransfer,
                      color: colorForTxType(linked.type),
                      currency: currency,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    AppIcon(
                      Icons.chevron_right_rounded,
                      size: 18,
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
        IconButton(
          icon: const AppIcon(Icons.link_off_rounded, size: 18),
          tooltip: tr('Remove link'),
          visualDensity: VisualDensity.compact,
          onPressed: onUnlink,
        ),
      ],
    );
  }
}

/// The NCT switch (GitHub #143), saved the moment it's flipped — the same
/// "act straight from detail" shape as [_TagsRow].
class _NctRow extends ConsumerWidget {
  const _NctRow({required this.transaction});

  final TransactionRow transaction;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    return AppSwitchListTile(
      contentPadding: EdgeInsets.zero,
      value: transaction.isNct,
      onChanged: (v) =>
          ref.read(dbProvider).setTransactionNct(transaction.id, v),
      title: Tr(
        'Hide from screenshots',
        style: theme.textTheme.bodyMedium,
      ),
      subtitle: Text(
        transaction.isNct
            ? tr('NCT · hidden in lists until held. Captures are blocked here.')
            : tr('NCT · keep it out of screenshots and recordings'),
        style: theme.textTheme.bodySmall?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
        ),
      ),
    );
  }
}

/// Always visible, for every transaction type — unlike [_PaymentGroupBanner]
/// or the old tags row, which used to vanish entirely once empty. That made
/// a transfer with no tags look like tags weren't an option at all (see
/// GitHub #83). Tapping opens the same [TagPickerSheet] the add/edit screen
/// uses and saves immediately, the same "act straight from detail" shape as
/// [_LinkedTransactionsCard].
class _TagsRow extends ConsumerWidget {
  const _TagsRow({required this.transaction, required this.tags});

  final TransactionRow transaction;
  final List<TagRow> tags;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return InkWell(
      onTap: () => _pickTags(context, ref),
      child: _detailRow(
        context,
        tr('Tags'),
        tags.isEmpty ? _valueText(context, '—') : _tagsValue(context, tags),
      ),
    );
  }

  Future<void> _pickTags(BuildContext context, WidgetRef ref) async {
    final result = await showAppSheet<Set<int>>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => TagPickerSheet(
        initiallySelected: tags.map((t) => t.id).toSet(),
        modeId: transaction.modeId,
      ),
    );
    if (result == null) return;
    await ref.read(dbProvider).setTransactionTags(transaction.id, result);
  }
}

/// Which mode (a trip) this is in. Tap to open it or move this out — or,
/// when it's in none, to add it to one.
class _ModeRow extends ConsumerWidget {
  const _ModeRow({required this.transaction});

  final TransactionRow transaction;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final modeId = transaction.modeId;
    final mode = modeId == null ? null : ref.watch(modeMapProvider)[modeId];
    return InkWell(
      onTap: () => mode == null
          ? pickModeForTransaction(context, ref, transaction.id)
          : _inMode(context, ref, mode),
      child: _detailRow(
        context,
        tr('Mode'),
        mode == null ? _valueText(context, '—') : ModeChip(mode.id),
      ),
    );
  }

  Future<void> _inMode(
    BuildContext context,
    WidgetRef ref,
    ModeRow mode,
  ) async {
    final choice = await showAppSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            AppListTile(
              leading: ModeBadge(mode, size: 36),
              title: Text(tr('Open {0}', [mode.name])),
              onTap: () => Navigator.of(context).pop('open'),
            ),
            AppListTile(
              leading: const AppIcon(Icons.logout_rounded),
              title: Text(tr('Move out of {0}', [mode.name])),
              subtitle: const Tr('It stays in your everyday transactions'),
              onTap: () => Navigator.of(context).pop('out'),
            ),
            const SizedBox(height: 12),
          ],
        ),
      ),
    );
    if (!context.mounted) return;
    if (choice == 'open') {
      await context.push('/mode/${mode.id}');
    } else if (choice == 'out') {
      await ref.read(dbProvider).setTransactionMode(transaction.id, null);
    }
  }
}

String _typeLabel(TxType type) => switch (type) {
  TxType.income => tr('Money in'),
  TxType.expense => tr('Money out'),
  TxType.transfer => tr('Transfer'),
  TxType.personOut => tr('Gave to person'),
  TxType.personIn => tr('Received from person'),
  TxType.correctionIn || TxType.correctionOut => tr('Correction'),
};

// ── Row helpers ───────────────────────────────────────────────────────────────

Widget _detailRow(BuildContext context, String label, Widget value) {
  final theme = Theme.of(context);
  return Padding(
    padding: const EdgeInsets.symmetric(vertical: 14),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 84,
          child: Text(
            label,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Align(alignment: Alignment.centerRight, child: value),
        ),
      ],
    ),
  );
}

Widget _divider(ThemeData theme) =>
    Divider(height: 1);

Widget _valueText(BuildContext context, String text) {
  final theme = Theme.of(context);
  return Text(
    text,
    textAlign: TextAlign.right,
    style: theme.textTheme.bodyLarge?.copyWith(fontWeight: FontWeight.w500),
  );
}

/// One row per split line: category name, icon, and its own slice of the
/// total — right-aligned like every other detail value.
Widget _splitCategoryValue(
  BuildContext context,
  List<TransactionSplitRow> splits,
  Map<int, CategoryRow> categoryMap,
) {
  final theme = Theme.of(context);
  return Column(
    crossAxisAlignment: CrossAxisAlignment.end,
    children: [
      for (var i = 0; i < splits.length; i++) ...[
        if (i > 0) const SizedBox(height: 6),
        Builder(
          builder: (context) {
            final category = categoryMap[splits[i].categoryId];
            final color = category != null
                ? Color(category.colorValue)
                : theme.colorScheme.onSurfaceVariant;
            return Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  MoneyFormat.symbol(splits[i].amount),
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(width: 8),
                KeyIcon(category?.iconKey ?? 'other', size: 16, color: color),
                const SizedBox(width: 6),
                // Flexible so a long category name wraps inside the card
                // instead of overflowing past its edge (#137).
                Flexible(
                  child: Text(
                    category?.name ?? tr('Uncategorised'),
                    textAlign: TextAlign.right,
                    style: theme.textTheme.bodyLarge?.copyWith(
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ],
    ],
  );
}

/// Category name + coloured icon. Transfers show "—" and a muted note, because
/// a transfer never has a category.
Widget _categoryValue(
  BuildContext context,
  TransactionRow t,
  Map<int, CategoryRow> categoryMap,
) {
  final theme = Theme.of(context);

  if (t.type == TxType.transfer || t.type.isCorrection) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        _valueText(context, '—'),
        const SizedBox(height: 2),
        Text(
          t.type.isCorrection
              ? tr('Not money in or out — never counted in stats')
              : tr('Transfers have no category'),
          textAlign: TextAlign.right,
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      ],
    );
  }

  final category = t.categoryId == null ? null : categoryMap[t.categoryId];
  final name = category?.name ?? tr('Uncategorised');
  final color = category != null
      ? Color(category.colorValue)
      : theme.colorScheme.onSurfaceVariant;

  return Row(
    mainAxisSize: MainAxisSize.min,
    mainAxisAlignment: MainAxisAlignment.end,
    children: [
      KeyIcon(category?.iconKey ?? 'other', size: 18, color: color),
      const SizedBox(width: 8),
      Flexible(
        child: Text(
          name,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          textAlign: TextAlign.right,
          style: theme.textTheme.bodyLarge?.copyWith(
            fontWeight: FontWeight.w500,
          ),
        ),
      ),
    ],
  );
}

/// Right-aligned wrap of coloured tag chips.
Widget _tagsValue(BuildContext context, List<TagRow> tags) {
  final theme = Theme.of(context);
  return Wrap(
    alignment: WrapAlignment.end,
    spacing: 6,
    runSpacing: 6,
    children: [
      for (final tag in tags)
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
          decoration: BoxDecoration(
            color: Color(tag.colorValue).withValues(alpha: 0.14),
            borderRadius: BorderRadius.circular(999),
          ),
          child: Text(
            tag.name,
            style: theme.textTheme.labelMedium?.copyWith(
              color: Color(tag.colorValue),
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
    ],
  );
}

/// Where the money went, phrased by direction. A debit card adds a muted line
/// naming the bank the money actually left.
Widget _accountValue(
  BuildContext context,
  TransactionRow t,
  Map<int, AccountRow> accountMap,
) {
  final theme = Theme.of(context);
  final account = accountMap[t.accountId];
  final acctName = account?.name ?? '—';

  final text = switch (t.type) {
    TxType.income => tr('Deposited to {0}', [acctName]),
    TxType.expense => tr('Paid via {0}', [acctName]),
    TxType.transfer => '$acctName → ${accountMap[t.toAccountId]?.name ?? '—'}',
    TxType.personOut => tr('Given from {0}', [acctName]),
    TxType.personIn => tr('Received into {0}', [acctName]),
    TxType.correctionIn => tr('Added to {0}', [acctName]),
    TxType.correctionOut => tr('Removed from {0}', [acctName]),
  };

  final linkedId = account?.linkedAccountId;
  final linked = linkedId == null ? null : accountMap[linkedId];

  return Column(
    crossAxisAlignment: CrossAxisAlignment.end,
    children: [
      _valueText(context, text),
      if (linked != null) ...[
        const SizedBox(height: 4),
        Text(
          tr('Money came from {0}.', [linked.name]),
          textAlign: TextAlign.right,
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      ],
    ],
  );
}

/// "9.99 USD (1 USD ≈ ₹83.08)" — [t.foreignAmount]/[t.foreignCurrencyCode]
/// must both be non-null; the implied rate is recomputed from [t.amount],
/// never stored (GitHub #85).
String _foreignAmountValue(TransactionRow t) {
  final currency = currencyForCode(t.foreignCurrencyCode);
  final foreignAmount = t.foreignAmount!;
  final formatted = MoneyFormat.forCurrency(foreignAmount, currency);
  if (!foreignAmount.isPositive) return formatted;
  final rate = Money.fromRupees(t.amount.rupees / foreignAmount.rupees);
  return '$formatted (1 ${currency.code} ≈ ${MoneyFormat.symbol(rate)})';
}
