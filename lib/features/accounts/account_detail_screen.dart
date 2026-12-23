import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/currency.dart';
import '../../core/money.dart';
import '../../core/theme/app_colors.dart';
import '../../core/widgets/amount_keypad_field.dart';
import '../../core/widgets/app_surfaces.dart';
import '../../core/widgets/error_view.dart';
import '../../core/widgets/money_text.dart';
import '../../core/widgets/statement_range_picker.dart';
import '../../core/widgets/transaction_history.dart';
import '../../data/database.dart';
import '../../data/providers.dart';
import '../../data/tables.dart';
import 'credit_card_statement_section.dart';
import 'edit_account_sheet.dart';
import 'envelope_section.dart';
import '../../core/widgets/nav_bar_inset.dart';
import '../../core/l10n/l10n.dart';

/// [account]'s own currency — null for the parent currency, matching
/// [AccountRow.currencyCode]'s own convention. A debit/UPI instrument
/// carries no currency of its own, so this follows [AccountRow.linkedAccountId]
/// once to the account that actually holds the money.
Currency? _accountCurrency(
  AccountRow account,
  Map<int, AccountRow> accountMap,
) {
  final code = account.linkedAccountId == null
      ? account.currencyCode
      : accountMap[account.linkedAccountId]?.currencyCode;
  return code == null ? null : currencyForCode(code);
}

/// One account's balance, context and full history.
///
/// The subtle part is *direction*: a transfer is money out when this account
/// (or a debit card that draws on it) is the source, and money in when this
/// account is the destination. History is grouped day-wise like the main
/// transactions list.
class AccountDetailScreen extends ConsumerWidget {
  const AccountDetailScreen({required this.accountId, super.key});

  final int accountId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final accountAsync = ref.watch(accountByIdProvider(accountId));

    return accountAsync.when(
      loading: () => Scaffold(
        appBar: AppTopBar(),
        body: const Center(child: CircularProgressIndicator()),
      ),
      error: (error, _) => Scaffold(
        appBar: AppTopBar(),
        body: ErrorView(
          title: tr('Account not found'),
          message: tr("We couldn't open this account."),
          detail: error.toString(),
          onRetry: () => ref.invalidate(accountByIdProvider(accountId)),
        ),
      ),
      data: (account) {
        if (account == null) {
          return Scaffold(
            appBar: AppTopBar(),
            body: ErrorView(
              title: tr('Account not found'),
              message: tr('This account may have been archived or removed.'),
            ),
          );
        }
        return _AccountDetailView(account: account);
      },
    );
  }
}

/// The resolved account. Splits out so the header and history can watch the
/// transaction + lookup providers with a guaranteed non-null [account].
class _AccountDetailView extends ConsumerWidget {
  const _AccountDetailView({required this.account});

  final AccountRow account;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final accountMap = ref.watch(allAccountMapProvider);
    final categoryMap = ref.watch(categoryMapProvider);
    final txAsync = ref.watch(accountTransactionsProvider(account.id));

    final isDebitCard = account.linkedAccountId != null;
    final linkedBank = isDebitCard ? accountMap[account.linkedAccountId] : null;

    // Instruments that spend on *this* account: the account itself, plus any
    // debit card that draws from it. Money leaving any of these is money out.
    final ownIds = <int>{account.id};
    for (final a in accountMap.values) {
      if (a.linkedAccountId == account.id) ownIds.add(a.id);
    }
    // A debit card holds no balance of its own — nothing to run.
    final showRunningBalance =
        !isDebitCard &&
        (ref.watch(settingsProvider).valueOrNull?.showRunningBalance ?? false);

    return Scaffold(
      appBar: AppTopBar(
        title: Text(account.name),
        actions: [
          IconButton(
            icon: const AppIcon(Icons.edit_outlined),
            tooltip: tr('Edit account'),
            onPressed: () => showEditAccountSheet(context, account),
          ),
          IconButton(
            icon: const AppIcon(Icons.picture_as_pdf_outlined),
            tooltip: tr('Download statement'),
            onPressed: () => _downloadStatement(context, ref, account),
          ),
        ],
      ),
      body: CustomScrollView(
        slivers: [
          SliverToBoxAdapter(
            child: _HeaderCard(
              account: account,
              linkedBank: linkedBank,
              currency: _accountCurrency(account, accountMap),
            ),
          ),
          // Move money between your own accounts in one tap (GitHub #171) —
          // cash at home into the wallet, a bank to cash, a card's bill.
          // Either button can be turned off in Edit account (GitHub #199).
          if (hasTransferShortcuts(account) &&
              (account.showTransferIn || account.showTransferOut))
            SliverToBoxAdapter(
              child: _TransferButtons(
                accountId: account.id,
                showIn: account.showTransferIn,
                showOut: account.showTransferOut,
              ),
            ),
          // A linked instrument (debit card / UPI) holds no balance of its
          // own — there is no money on it to give a job to.
          if (account.linkedAccountId == null)
            SliverToBoxAdapter(child: EnvelopeSection(account: account)),
          if (account.type == AccountType.card &&
              account.cardKind == CardKind.credit)
            SliverToBoxAdapter(
              child: CreditCardStatementSection(account: account),
            ),
          ..._historySlivers(
            context: context,
            txAsync: txAsync,
            accountMap: accountMap,
            categoryMap: categoryMap,
            ownIds: ownIds,
            currency: _accountCurrency(account, accountMap),
            openingBalance: showRunningBalance ? account.openingBalance : null,
            showBalanceChip: !isDebitCard,
          ),
          const SliverToBoxAdapter(child: SizedBox(height: 32)),
          const NavBarInsetSliver(),
        ],
      ),
    );
  }

  List<Widget> _historySlivers({
    required BuildContext context,
    required AsyncValue<List<TransactionRow>> txAsync,
    required Map<int, AccountRow> accountMap,
    required Map<int, CategoryRow> categoryMap,
    required Set<int> ownIds,
    required Currency? currency,
    required Money? openingBalance,
    required bool showBalanceChip,
  }) {
    final theme = Theme.of(context);

    return txAsync.when(
      loading: () => const [
        SliverToBoxAdapter(
          child: Padding(
            padding: EdgeInsets.all(40),
            child: Center(child: CircularProgressIndicator()),
          ),
        ),
      ],
      error: (_, _) => [
        SliverToBoxAdapter(
          child: Padding(
            padding: EdgeInsets.symmetric(vertical: 24),
            child: InlineErrorView(message: tr("Couldn't load history")),
          ),
        ),
      ],
      data: (txns) {
        if (txns.isEmpty) {
          return [
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(24, 48, 24, 24),
                child: Center(
                  child: Tr(
                    'No transactions on this account yet.',
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
              ),
            ),
          ];
        }

        return [
          if (showBalanceChip)
            const SliverToBoxAdapter(
              child: Padding(
                padding: EdgeInsets.fromLTRB(20, 16, 20, 0),
                child: Align(
                  alignment: Alignment.centerRight,
                  child: RunningBalanceChip(),
                ),
              ),
            ),
          SliverList.list(
            children: historyChildren(
              txns: txns,
              accountMap: accountMap,
              categoryMap: categoryMap,
              ownIds: ownIds,
              currency: currency,
              openingBalance: openingBalance,
            ),
          ),
        ];
      },
    );
  }
}

/// Transfer in / Transfer out — opens Add Transaction as a transfer with
/// this account already on the right side (GitHub #171). Either one can be
/// hidden (GitHub #199); the other then takes the full width.
class _TransferButtons extends StatelessWidget {
  const _TransferButtons({
    required this.accountId,
    required this.showIn,
    required this.showOut,
  });

  final int accountId;
  final bool showIn;
  final bool showOut;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 4),
      child: Row(
        children: [
          if (showIn)
            Expanded(
              child: FilledButton.tonalIcon(
                onPressed: () =>
                    context.push('/add?type=transfer&to=$accountId'),
                icon: const AppIcon(Icons.south_west_rounded),
                label: const Tr('Transfer in'),
              ),
            ),
          if (showIn && showOut) const SizedBox(width: 12),
          if (showOut)
            Expanded(
              child: OutlinedButton.icon(
                onPressed: () =>
                    context.push('/add?type=transfer&from=$accountId'),
                icon: const AppIcon(Icons.north_east_rounded),
                label: const Tr('Transfer out'),
              ),
            ),
        ],
      ),
    );
  }
}

// ── Header ──────────────────────────────────────────────────────────────────

/// Balance + a one-line story about this account, plus type / bank chips.
class _HeaderCard extends ConsumerWidget {
  const _HeaderCard({
    required this.account,
    required this.linkedBank,
    required this.currency,
  });

  final AccountRow account;
  final AccountRow? linkedBank;
  final Currency? currency;

  bool get _isDebitCard => account.linkedAccountId != null;
  bool get _isCreditCard =>
      account.type == AccountType.card && account.cardKind == CardKind.credit;
  bool get _isPayLater => account.type == AccountType.payLater;
  bool get _owesLikeCredit => _isCreditCard || _isPayLater;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;

    // A debit card holds no balance of its own — show the bank it draws on.
    final Money shownBalance = _isDebitCard
        ? (linkedBank?.currentBalance ?? const Money.zero())
        : account.currentBalance;

    final String contextLine;
    final Color contextColor;
    if (_isDebitCard) {
      contextLine =
          tr('This card has no balance of its own. It spends from '
          '{0}.', [linkedBank?.name ?? tr('its linked bank')]);
      contextColor = cs.onSurfaceVariant;
    } else if (_owesLikeCredit) {
      if (account.currentBalance.isNegative) {
        contextLine = tr('Outstanding — you owe this');
        contextColor = AppColors.expense;
      } else {
        contextLine = tr('Paid off');
        contextColor = AppColors.income;
      }
    } else {
      final openingBalanceText = currency == null
          ? MoneyFormat.symbol(account.openingBalance)
          : MoneyFormat.symbolIn(account.openingBalance, currency!);
      contextLine = tr('Opening balance {0}', [openingBalanceText]);
      contextColor = cs.onSurfaceVariant;
    }

    final chips = <Widget>[_InfoChip(label: _typeLabel(account.type))];
    final bankLine = _bankLine(account);
    if (bankLine != null) chips.add(_InfoChip(label: bankLine));

    final minimumBalance = account.minimumBalance;
    final minimumBalanceText = minimumBalance == null
        ? null
        : (currency == null
              ? MoneyFormat.symbol(minimumBalance)
              : MoneyFormat.symbolIn(minimumBalance, currency!));
    if (minimumBalanceText != null) {
      chips.add(_InfoChip(label: tr('Min {0}', [minimumBalanceText])));
    }
    // A debit card shows its linked bank's own balance above — that
    // account's own detail page is where its minimum-balance floor (if any)
    // is actually meaningful.
    final belowMinimumBalance =
        !_isDebitCard &&
        minimumBalance != null &&
        account.currentBalance < minimumBalance;

    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 8),
      child: AppCard(
        margin: EdgeInsets.zero,
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Text(
                    _isDebitCard ? tr('Available balance') : tr('Balance'),
                    style: theme.textTheme.labelMedium?.copyWith(
                      color: cs.onSurfaceVariant,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const Spacer(),
                  const AmountVisibilityToggle(),
                  if (!_isDebitCard)
                    IconButton(
                      icon: const AppIcon(Icons.edit_outlined, size: 20),
                      tooltip: tr('Correct balance'),
                      visualDensity: VisualDensity.compact,
                      onPressed: () => _correctBalance(context, ref),
                    ),
                ],
              ),
              const SizedBox(height: 6),
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: BalanceText(
                  shownBalance,
                  currency: currency,
                  style: theme.textTheme.headlineMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              const SizedBox(height: 6),
              Text(
                contextLine,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: contextColor,
                ),
              ),
              if (belowMinimumBalance) ...[
                const SizedBox(height: 4),
                Text(
                  tr('Below your minimum balance of {0}', [minimumBalanceText]),
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: cs.error,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
              const SizedBox(height: 16),
              Wrap(spacing: 8, runSpacing: 8, children: chips),
            ],
          ),
        ),
      ),
    );
  }

  /// Cards, pay-later and loans hold what's *owed* as a negative balance;
  /// the user types that as a plain positive "outstanding" amount.
  bool get _entersAsOwed => _owesLikeCredit || account.type == AccountType.loan;

  String _fmt(Money m) => currency == null
      ? MoneyFormat.symbol(m)
      : MoneyFormat.symbolIn(m, currency!);

  /// Whether the starting balance can be changed here (GitHub #261). A
  /// loan's is its principal, set on the loan itself; a goal has its own.
  bool get _canChangeStart =>
      account.type != AccountType.loan && account.type != AccountType.goal;

  /// "My cash is really ₹75, the app says ₹100": the user types what the
  /// account actually holds and the difference is posted as one
  /// "Correction" transaction dated today (see
  /// [AppDatabase.correctAccountBalance]) — no fake spend, history left
  /// alone, and it counts against the XPENC Score's Tracking habit.
  ///
  /// Or, when the balance was wrong from the start — say it already held
  /// money a person owed, later entered on Persons too (GitHub #261) — the
  /// starting balance itself changes, and every balance since moves with
  /// it ([AppDatabase.correctAccountOpeningBalance]). Nothing is added.
  Future<void> _correctBalance(BuildContext context, WidgetRef ref) async {
    var fixStart = false;
    String label() => fixStart
        ? (_entersAsOwed ? tr('Starting outstanding') : tr('Starting balance'))
        : (_entersAsOwed ? tr('Actual outstanding') : tr('Actual balance'));
    final shown = _entersAsOwed
        ? account.currentBalance.abs
        : account.currentBalance;
    final shownStart = _entersAsOwed
        ? account.openingBalance.abs
        : account.openingBalance;
    // Starts empty: pre-filling the shown balance would propose a
    // correction before the user typed anything (and the keypad has no
    // minus sign, so a negative balance would flip).
    final controller = AmountKeypadController();
    final noteController = TextEditingController();
    final messenger = ScaffoldMessenger.of(context);

    Money? target() {
      final parsed = Money.tryParse(controller.text);
      if (parsed == null) return null;
      return _entersAsOwed ? -parsed.abs : parsed;
    }

    final confirmed = await showAppDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setDialog) {
        final theme = Theme.of(dialogContext);
        return AlertDialog(
          title: const Tr('Correct balance'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (_canChangeStart) ...[
                  SegmentedButton<bool>(
                    key: const Key('correctBalanceMode'),
                    showSelectedIcon: false,
                    segments: [
                      ButtonSegment(value: false, label: Tr('Correction today')),
                      ButtonSegment(
                        value: true,
                        label: Tr('Starting balance'),
                      ),
                    ],
                    selected: {fixStart},
                    onSelectionChanged: (s) => setDialog(() {
                      fixStart = s.single;
                      // A figure typed for one means nothing for the other.
                      controller.text = '';
                    }),
                  ),
                  const SizedBox(height: 16),
                ],
                Text(
                  fixStart
                      ? tr('It started at {0}{1}. Enter what it really '
                            'started with: every balance since moves by the '
                            'difference, and no transaction is added. Use '
                            'this when the starting figure was wrong.', [
                          _fmt(shownStart),
                          _entersAsOwed ? tr(' owed') : '',
                        ])
                      : tr('XPENC shows {0}{1}. '
                  'Enter what {2} '
                  'and the difference is recorded as a Correction.', [_fmt(shown), _entersAsOwed ? tr(' owed') : '', _entersAsOwed ? tr('you really owe') : tr('you really have')]),
                ),
                const SizedBox(height: 16),
                AmountKeypadField(
                  key: ValueKey(fixStart),
                  controller: controller,
                  label: label(),
                  autofocus: true,
                  yieldTo: const [],
                ),
                const SizedBox(height: 8),
                ListenableBuilder(
                  listenable: controller,
                  builder: (context, _) {
                    final t = target();
                    final diff = t == null
                        ? null
                        : t -
                              (fixStart
                                  ? account.openingBalance
                                  : account.currentBalance);
                    final String text;
                    final Color color;
                    if (diff == null) {
                      text = tr('Enter an amount.');
                      color = theme.colorScheme.onSurfaceVariant;
                    } else if (diff.isZero) {
                      text = tr('Matches — nothing to correct.');
                      color = theme.colorScheme.onSurfaceVariant;
                    } else if (fixStart) {
                      final now = account.currentBalance + diff;
                      text = tr('The balance becomes {0}.', [
                        _fmt(_entersAsOwed ? now.abs : now),
                      ]);
                      color = theme.colorScheme.onSurface;
                    } else {
                      text =
                          tr('Correction of {0}'
                          '{1} will be added today.', [diff.isNegative ? '-' : '+', _fmt(diff.abs)]);
                      color = AppColors.correction;
                    }
                    return Text(
                      text,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: color,
                        fontWeight: FontWeight.w600,
                      ),
                    );
                  },
                ),
                if (!fixStart) ...[
                const SizedBox(height: 12),
                TextField(
                  controller: noteController,
                  textCapitalization: TextCapitalization.sentences,
                  decoration: InputDecoration(
                    labelText: tr('Note (optional)'),
                    hintText: tr('e.g. forgot to log small cash spends'),
                  ),
                ),
                const SizedBox(height: 8),
                Tr(
                  'Corrections are never counted as money in or out, but '
                  'they lower your XPENC Score\'s Tracking habit — logging as '
                  'you go keeps the balance right on its own.',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                    height: 1.35,
                  ),
                ),
                ],
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Tr('Cancel'),
            ),
            FilledButton(
              onPressed: () {
                if (target() == null) {
                  messenger
                    ..hideCurrentSnackBar()
                    ..showSnackBar(
                      const SnackBar(content: Tr('Enter a valid amount.')),
                    );
                  return;
                }
                Navigator.of(dialogContext).pop(true);
              },
              child: const Tr('Save'),
            ),
          ],
        );
      },
      ),
    );
    // Deliberately not disposed — see the same note in
    // persons_screen.dart's _createGroup: the dialog's widget tree is still
    // mounted during the pop exit-transition, and a stray tap on the keypad
    // in that window would call notifyListeners() on an already-disposed
    // AmountKeypadController (an assertion failure).
    final actual = target();
    if (confirmed != true || actual == null) return;
    final note = noteController.text.trim();

    if (fixStart) {
      try {
        await ref
            .read(dbProvider)
            .correctAccountOpeningBalance(
              accountId: account.id,
              openingBalance: actual,
            );
      } catch (e) {
        if (!context.mounted) return;
        messenger
          ..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(content: Text(tr("Couldn't save: {0}", [e]))),
          );
        return;
      }
      if (!context.mounted) return;
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(
              tr('Starting balance changed to {0}', [
                _fmt(_entersAsOwed ? actual.abs : actual),
              ]),
            ),
          ),
        );
      return;
    }

    final int? id;
    try {
      id = await ref
          .read(dbProvider)
          .correctAccountBalance(
            accountId: account.id,
            actualBalance: actual,
            note: note.isEmpty ? null : note,
          );
    } catch (e) {
      if (!context.mounted) return;
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(tr("Couldn't save: {0}", [e]))));
      return;
    }
    if (!context.mounted) return;
    final diff = actual - account.currentBalance;
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(
            id == null
                ? tr('Balance already matches')
                : tr('Balance corrected · {0}'
                      '{1} recorded as a Correction', [diff.isNegative ? '-' : '+', _fmt(diff.abs)]),
          ),
        ),
      );
  }

  /// "HDFC •••• 1234" — whichever parts are present.
  String? _bankLine(AccountRow a) {
    final parts = <String>[];
    if (a.bankName != null && a.bankName!.isNotEmpty) parts.add(a.bankName!);
    if (a.last4 != null && a.last4!.isNotEmpty) parts.add('•••• ${a.last4}');
    return parts.isEmpty ? null : parts.join(' ');
  }
}

class _InfoChip extends StatelessWidget {
  const _InfoChip({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: theme.colorScheme.outline),
      ),
      child: Text(
        label,
        style: theme.textTheme.labelMedium?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}

// ── Direction ─────────────────────────────────────────────────────────────

String _typeLabel(AccountType type) => switch (type) {
  AccountType.cash => tr('Cash'),
  AccountType.bank => tr('Bank'),
  AccountType.card => tr('Card'),
  AccountType.payLater => tr('Pay later'),
  AccountType.prepaidBalance => tr('Prepaid Balance'),
  AccountType.goal => tr('Goal'),
  AccountType.loan => tr('Loan'),
};

// ── Statement download ───────────────────────────────────────────────────────

Future<void> _downloadStatement(
  BuildContext context,
  WidgetRef ref,
  AccountRow account,
) async {
  // "All time" too (GitHub #260): from this account's first entry.
  final range = await pickStatementRangeAllTimeFrom(
    context,
    () => ref.read(dbProvider).firstTransactionDate(accountId: account.id),
  );
  if (range == null || !context.mounted) return;

  final messenger = ScaffoldMessenger.of(context);
  final service = ref.read(backupServiceProvider);
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(const SnackBar(content: Tr('Generating statement...')));
  try {
    final file = await service.writeAccountStatementPdf(
      account: account,
      start: range.start,
      end: range.end,
    );
    await service.share(file, subject: tr('{0} statement', [account.name]));
    if (!context.mounted) return;
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(tr('Exported {0}', [file.name]))));
  } catch (e) {
    if (!context.mounted) return;
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(content: Text(tr("Couldn't generate statement: {0}", [e]))),
      );
  }
}
