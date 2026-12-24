import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../core/connector/ai/ai_snapshot.dart';
import '../../core/l10n/l10n.dart';
import '../../core/money.dart';
import '../../core/platform/stored_images.dart';
import '../../core/theme/app_colors.dart';
import '../../core/widgets/app_surfaces.dart';
import '../../core/widgets/custom_icon_badge.dart';
import '../../core/widgets/money_text.dart';
import '../../data/database.dart';
import '../../data/modes_db.dart';
import '../../data/providers.dart';
import '../../data/tables.dart';
import '../../core/widgets/nav_bar_inset.dart';
import '../add_transaction/date_time_combine.dart';
import '../add_transaction/when_sheet.dart';
import '../connector/ai_suggestion_card.dart';
import 'parser/message_date.dart';

/// Warning tint for the "possible duplicate" banner. Amber is neither money-in
/// nor money-out — it's a caution, so it deliberately sits outside the semantic
/// income/expense palette. Readable on both light and true-black surfaces.
const _amber = Color(0xFFB45309);

/// The review queue for auto-captured bank messages. Everything here was read
/// on-device; nothing posts to the ledger without a tap (except a card the user
/// already taught us to auto-fill, which is shown afterwards so it can be
/// checked and undone).
///
/// What AI apps suggest through CONECTR waits here too, on top — see
/// [AiSuggestionCard].
class ReviewInboxScreen extends ConsumerStatefulWidget {
  const ReviewInboxScreen({super.key, this.autoAccept});

  /// The AI suggestion accepted on Connector's notification (and confirmed
  /// with it): applied as soon as it's in the list.
  final String? autoAccept;

  @override
  ConsumerState<ReviewInboxScreen> createState() => _ReviewInboxScreenState();
}

class _ReviewInboxScreenState extends ConsumerState<ReviewInboxScreen> {
  @override
  void initState() {
    super.initState();
    // Connector fetches what AI apps suggested since; the list follows.
    if (!ref.read(decoyActiveProvider)) unawaited(_refresh());
  }

  /// The top bar's count keeps the list alive, so opening the inbox has to
  /// ask for it to be read again.
  Future<void> _refresh() async {
    await AiBridge.sync();
    if (mounted) ref.invalidate(aiSuggestionsProvider);
  }

  // The "Scan messages" action lived here until 1.1.0. With SMS capture
  // paused (no source ships in this build) a scan can never find anything, so
  // the button is gone rather than left to no-op.

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final pendingAsync = ref.watch(allPendingProvider);
    final waiting = ref.watch(aiSuggestionsProvider).valueOrNull ?? const [];
    // The one being accepted first, so it's sure to be built.
    final auto = widget.autoAccept;
    final suggestions = [
      for (final s in waiting)
        if (s.id == auto) s,
      for (final s in waiting)
        if (s.id != auto) s,
    ];

    return Scaffold(
      appBar: AppTopBar(title: const Text('Review Inbox')),
      body: pendingAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Text(
              "Couldn't load the inbox.\n$e",
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium
                  ?.copyWith(color: theme.colorScheme.error),
            ),
          ),
        ),
        data: (all) {
          final needsReview = all
              .where((p) =>
                  p.status == PendingStatus.pending ||
                  p.status == PendingStatus.duplicate)
              .toList();
          final autoFilled = all
              .where((p) => p.status == PendingStatus.autoFilled)
              .toList();

          if (suggestions.isEmpty &&
              needsReview.isEmpty &&
              autoFilled.isEmpty) {
            return const _EmptyInbox();
          }

          return CustomScrollView(
            slivers: [
              if (suggestions.isNotEmpty) ...[
                _sectionHeader(theme, tr('Suggested by AI')),
                SliverList.builder(
                  itemCount: suggestions.length,
                  itemBuilder: (context, i) => AiSuggestionCard(
                    key: ValueKey(suggestions[i].id),
                    suggestion: suggestions[i],
                    autoAccept: suggestions[i].id == auto,
                  ),
                ),
              ],
              if (needsReview.isNotEmpty) ...[
                _sectionHeader(theme, 'Needs review'),
                SliverList.builder(
                  itemCount: needsReview.length,
                  itemBuilder: (context, i) =>
                      PendingCard(pending: needsReview[i]),
                ),
              ],
              if (autoFilled.isNotEmpty) ...[
                _sectionHeader(theme, 'Recently auto-filled'),
                SliverList.builder(
                  itemCount: autoFilled.length,
                  itemBuilder: (context, i) =>
                      PendingCard(pending: autoFilled[i]),
                ),
              ],
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(28, 16, 28, 32),
                  child: Text(
                    needsReview.isEmpty && autoFilled.isEmpty
                        ? tr('Nothing is added until you accept it.')
                        : 'Low-confidence messages never post by themselves.',
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
              ),
            const NavBarInsetSliver(),],
          );
        },
      ),
    );
  }

  Widget _sectionHeader(ThemeData theme, String label) {
    return SliverToBoxAdapter(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(24, 16, 24, 4),
        child: Text(
          label,
          style: theme.textTheme.titleSmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      ),
    );
  }
}

/// Shown when there is nothing to review. Doubles as a privacy reassurance —
/// the whole point of on-device capture is that nothing leaves the phone.
class _EmptyInbox extends ConsumerWidget {
  const _EmptyInbox();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final access = ref.watch(aiAccessProvider).valueOrNull;
    final ai = access != null && access.read && access.suggest;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: AppCard(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(28, 32, 28, 32),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                AppIcon(
                  Icons.inbox_outlined,
                  size: 48,
                  color: theme.colorScheme.onSurfaceVariant,
                ),
                const SizedBox(height: 16),
                Text(
                  'Nothing to review.',
                  style: theme.textTheme.titleMedium,
                ),
                const SizedBox(height: 8),
                Text(
                  ai
                      ? tr(
                          'Ask an AI app connected to CONECTR to add an '
                          'expense or a reminder, and it shows up here for '
                          'you to accept.',
                        )
                      : 'Bank-SMS auto-capture is coming soon — cards '
                            'detected by earlier versions appear here until '
                            'then.',
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// One detected transaction. Public and self-contained so the dashboard can
/// drop it straight into its own list.
///
/// Direction is the source of truth for colour and meaning: a `debit` is money
/// leaving (red, arrow out); a `credit` is money arriving (green, arrow in).
class PendingCard extends ConsumerWidget {
  const PendingCard({required this.pending, super.key});

  final PendingTxnRow pending;

  bool get _isOut => pending.parsedDirection == TxDirection.debit;

  Future<void> _undo(BuildContext context, WidgetRef ref) async {
    final messenger = ScaffoldMessenger.of(context);
    await ref.read(dbProvider).undoPending(pending.id);
    messenger.showSnackBar(
      const SnackBar(content: Text('Undone — transaction reversed')),
    );
  }

  void _dismiss(BuildContext context, WidgetRef ref) {
    final messenger = ScaffoldMessenger.of(context);
    final db = ref.read(dbProvider);
    db.setPendingStatus(pending.id, PendingStatus.dismissed);
    messenger.showSnackBar(
      SnackBar(
        content: const Text('Dismissed'),
        action: SnackBarAction(
          label: 'Undo',
          onPressed: () =>
              db.setPendingStatus(pending.id, PendingStatus.pending),
        ),
        persist: snackBarWithActionPersists,
      ),
    );
  }

  void _notDuplicate(WidgetRef ref) {
    ref.read(dbProvider).setPendingStatus(pending.id, PendingStatus.pending);
  }

  void _openApproveSheet(BuildContext context) {
    showAppSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => _ApproveSheet(pending: pending),
    );
  }

  /// The third subtitle line: which account this hit, or a hint to pick one.
  String _accountLine(Map<int, AccountRow> accountMap) {
    final matched = pending.matchedAccountId;
    if (matched != null) {
      final name = accountMap[matched]?.name;
      if (name != null) return name;
    }
    final hint = pending.parsedAccountHint;
    if (matched == null && hint != null) {
      return 'Account •••• $hint — tap to pick';
    }
    return 'Account not identified';
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final accountMap = ref.watch(accountMapProvider);

    final color = _isOut ? AppColors.expense : AppColors.income;
    final icon =
        _isOut ? Icons.north_east_rounded : Icons.south_west_rounded;
    final amount = pending.parsedAmount ?? const Money.zero();
    final merchant = pending.parsedMerchant;
    final mutedSmall =
        theme.textTheme.bodySmall?.copyWith(color: cs.onSurfaceVariant);

    return AppCard(
      margin: const EdgeInsets.fromLTRB(20, 6, 20, 6),
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 6),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _leadingVisual(color, icon),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      MoneyText(
                        amount,
                        color: color,
                        style: theme.textTheme.titleLarge?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        merchant ?? 'Unknown merchant',
                        style: theme.textTheme.bodyMedium,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      const SizedBox(height: 2),
                      Text(
                        DateFormat('d MMM, h:mm a')
                            .format(pending.receivedAt),
                        style: mutedSmall,
                      ),
                      const SizedBox(height: 1),
                      Text(
                        _accountLine(accountMap),
                        style: mutedSmall,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            _statusStrip(context, ref, theme),
            _MessageDisclosure(pending: pending),
          ],
        ),
      ),
    );
  }

  /// A thumbnail of the source screenshot for a [MessageSourceKind.screenshot]
  /// card — so it reads as "detected from this image" at a glance — falling
  /// back to the plain direction icon for every other source, or if the file
  /// is gone (best-effort, same tolerance the rest of receipt handling has).
  Widget _leadingVisual(Color color, IconData icon) {
    final imagePath = pending.sourceImagePath;
    if (imagePath != null) {
      return ClipRRect(
        borderRadius: BorderRadius.circular(10),
        child: Image(
          image: StoredImages.provider(imagePath),
          width: 44,
          height: 44,
          fit: BoxFit.cover,
          errorBuilder: (_, _, _) => _iconCircle44(color, icon),
        ),
      );
    }
    return _iconCircle44(color, icon);
  }

  Widget _iconCircle44(Color color, IconData icon) => Container(
        width: 44,
        height: 44,
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.14),
          shape: BoxShape.circle,
        ),
        child: IconWell(icon, color: color, size: 22),
      );

  Widget _statusStrip(
    BuildContext context,
    WidgetRef ref,
    ThemeData theme,
  ) {
    switch (pending.status) {
      case PendingStatus.autoFilled:
        return _Banner(
          color: AppColors.income,
          icon: Icons.check_circle_outline_rounded,
          text: 'Auto-filled — already added. Tap Undo if this is wrong.',
          action: TextButton(
            onPressed: () => _undo(context, ref),
            child: const Text('Undo'),
          ),
        );
      case PendingStatus.duplicate:
        return _Banner(
          color: _amber,
          icon: Icons.copy_rounded,
          text: 'Looks like a duplicate of another message',
          action: TextButton(
            onPressed: () => _notDuplicate(ref),
            child: const Text('Not a duplicate'),
          ),
        );
      case PendingStatus.pending:
        return Row(
          children: [
            Expanded(
              child: FilledButton(
                onPressed: () => _openApproveSheet(context),
                child: const Text('Categorise'),
              ),
            ),
            const SizedBox(width: 8),
            TextButton(
              onPressed: () => _dismiss(context, ref),
              child: const Text('Dismiss'),
            ),
          ],
        );
      case PendingStatus.approved:
      case PendingStatus.dismissed:
        return const SizedBox.shrink();
    }
  }
}

/// A rounded, tinted info strip with a trailing action button.
class _Banner extends StatelessWidget {
  const _Banner({
    required this.color,
    required this.icon,
    required this.text,
    required this.action,
  });

  final Color color;
  final IconData icon;
  final String text;
  final Widget action;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 4, 4, 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        children: [
          AppIcon(icon, size: 18, color: color),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              text,
              style: theme.textTheme.bodySmall?.copyWith(color: color),
            ),
          ),
          action,
        ],
      ),
    );
  }
}

/// A collapsible "Show message" row revealing the raw body + sender. Stateless
/// on purpose (ExpansionTile owns its open/closed state) so [PendingCard] can
/// stay a plain [ConsumerWidget].
class _MessageDisclosure extends StatelessWidget {
  const _MessageDisclosure({required this.pending});

  final PendingTxnRow pending;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final isScreenshot = pending.source == MessageSourceKind.screenshot;
    return ExpansionTile(
      tilePadding: EdgeInsets.zero,
      shape: const Border(),
      collapsedShape: const Border(),
      childrenPadding: const EdgeInsets.only(bottom: 8),
      expandedCrossAxisAlignment: CrossAxisAlignment.start,
      title: Text(
        isScreenshot ? 'Show recognised text' : 'Show message',
        style: theme.textTheme.labelLarge?.copyWith(
          color: cs.onSurfaceVariant,
        ),
      ),
      children: [
        Text(
          pending.rawBody,
          style: theme.textTheme.bodySmall?.copyWith(
            fontFamily: 'monospace',
            color: cs.onSurface,
            height: 1.35,
          ),
        ),
        const SizedBox(height: 8),
        Text(
          'From ${pending.sender}',
          style: theme.textTheme.labelSmall?.copyWith(
            color: cs.onSurfaceVariant,
          ),
        ),
      ],
    );
  }
}

/// The "Categorise this transaction" sheet. Local state only — the account,
/// category and the "remember" choice — committed atomically by
/// `approvePending`.
class _ApproveSheet extends ConsumerStatefulWidget {
  const _ApproveSheet({required this.pending});

  final PendingTxnRow pending;

  @override
  ConsumerState<_ApproveSheet> createState() => _ApproveSheetState();
}

class _ApproveSheetState extends ConsumerState<_ApproveSheet> {
  int? _accountId;
  int? _categoryId;
  bool _remember = true;
  final _payeeController = TextEditingController();
  final _noteController = TextEditingController();

  /// When it happened (GitHub #259): when the message arrived, until changed.
  late DateTime _when = _p.receivedAt;

  /// The day the message's own text gives, when it isn't the day it reached
  /// XPENC — a shared message is stamped with the moment it was shared.
  late final DateTime? _messageDay = () {
    final day = dateInMessage(_p.rawBody, _p.receivedAt);
    return day == null || DateUtils.isSameDay(day, _p.receivedAt) ? null : day;
  }();

  /// [_categoryId] was preselected from a remembered payee, until the user
  /// picks one themself.
  bool _remembered = false;

  PendingTxnRow get _p => widget.pending;
  bool get _isOut => _p.parsedDirection == TxDirection.debit;

  /// The payee actually being posted — the user's edit if they made one,
  /// which is what "remember this merchant" should key off of too, not
  /// whatever was auto-extracted (a corrected OCR misread should be what
  /// gets learned, not the misread itself).
  String? get _merchant {
    final t = _payeeController.text.trim();
    return t.isEmpty ? null : t;
  }

  @override
  void initState() {
    super.initState();
    _accountId = _p.matchedAccountId;
    _payeeController.text = _p.parsedMerchant ?? '';
    _suggestCategory();
  }

  /// Preselects the category the user taught XPENC for this payee
  /// ("Remember this merchant"), if there is one. Only ever a starting
  /// point — tapping another replaces it, and nothing is added until
  /// "Add transaction".
  Future<void> _suggestCategory() async {
    final db = ref.read(dbProvider);
    final kind = _isOut ? CategoryKind.expense : CategoryKind.income;
    final rule = await db.suggestMerchantRule(_p.parsedMerchant);
    if (!mounted || _categoryId != null) return;
    if (rule != null) {
      final category = await db.categoryById(rule.categoryId);
      if (!mounted || _categoryId != null) return;
      if (category != null && category.kind == kind && !category.isArchived) {
        setState(() {
          _categoryId = category.id;
          _remembered = true;
          _accountId ??= rule.accountId;
        });
      }
    }
  }

  Future<void> _pickWhen() async {
    final picked = await showAppSheet<({DateTime at, bool now})>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      // Never follows the clock, so there's no "Now" to go back to.
      builder: (_) => WhenSheet(initial: _when, isNow: true),
    );
    if (picked != null && mounted) setState(() => _when = picked.at);
  }

  @override
  void dispose() {
    _payeeController.dispose();
    _noteController.dispose();
    super.dispose();
  }

  Future<void> _add() async {
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    final accountId = _accountId;
    final categoryId = _categoryId;

    if (accountId == null) {
      messenger.showSnackBar(
        const SnackBar(content: Text('Choose an account')),
      );
      return;
    }
    if (categoryId == null) {
      messenger.showSnackBar(
        const SnackBar(content: Text('Choose a category')),
      );
      return;
    }

    try {
      final db = ref.read(dbProvider);
      final modeId = await db.activeModeId();
      final txId = await db.approvePending(
        _p.id,
        categoryId: categoryId,
        accountId: accountId,
        learnMerchantRule: _remember && _merchant != null,
        payee: _merchant,
        note: _noteController.text,
        date: _when,
        modeId: modeId,
      );
      await db.applyStartingTags(txId, modeId);
    } on ArgumentError catch (e) {
      messenger.showSnackBar(
        SnackBar(
          content: Text(e.message?.toString() ?? 'Could not add transaction'),
        ),
      );
      return;
    }

    navigator.pop();
    messenger.showSnackBar(const SnackBar(content: Text('Added')));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final color = _isOut ? AppColors.expense : AppColors.income;
    final amount = _p.parsedAmount ?? const Money.zero();
    final kind =
        _isOut ? CategoryKind.expense : CategoryKind.income;

    return SafeArea(
      top: false,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.of(context).size.height * 0.9,
        ),
        child: SingleChildScrollView(
          // Clear of the keyboard, for the payee and the note.
          padding: EdgeInsets.fromLTRB(
            20,
            4,
            20,
            16 + MediaQuery.viewInsetsOf(context).bottom,
          ).plusNavBar(context),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Categorise this transaction',
                style: theme.textTheme.titleLarge,
              ),
              const SizedBox(height: 16),
              // Coloured amount + direction header.
              Column(
                children: [
                  MoneyText(
                    amount,
                    color: color,
                    style: theme.textTheme.headlineMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    _isOut ? 'Money Out' : 'Money In',
                    style: theme.textTheme.labelLarge?.copyWith(color: color),
                  ),
                ],
              ),
              const SizedBox(height: 20),
              Text(
                'Payee',
                style: theme.textTheme.titleSmall
                    ?.copyWith(color: cs.onSurfaceVariant),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _payeeController,
                textCapitalization: TextCapitalization.words,
                decoration: const InputDecoration(hintText: 'Who was this with?'),
                // Keeps the "remember this merchant" tile below in sync with
                // what's actually about to be posted as it's typed.
                onChanged: (_) => setState(() {}),
              ),
              const SizedBox(height: 20),
              Tr(
                'Note',
                style: theme.textTheme.titleSmall
                    ?.copyWith(color: cs.onSurfaceVariant),
              ),
              const SizedBox(height: 8),
              TextField(
                key: const Key('reviewNote'),
                controller: _noteController,
                textCapitalization: TextCapitalization.sentences,
                minLines: 1,
                maxLines: 3,
                decoration: InputDecoration(hintText: tr('Note (optional)')),
              ),
              const SizedBox(height: 20),
              Tr(
                'Date & time',
                style: theme.textTheme.titleSmall
                    ?.copyWith(color: cs.onSurfaceVariant),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  ActionChip(
                    key: const Key('reviewWhen'),
                    avatar: const AppIcon(Icons.event_outlined, size: 18),
                    label: Text(
                      DateFormat('d MMM yyyy, h:mm a').format(_when),
                    ),
                    onPressed: _pickWhen,
                  ),
                  if (_messageDay case final day?
                      when !DateUtils.isSameDay(day, _when))
                    ActionChip(
                      key: const Key('reviewMessageDay'),
                      avatar: const AppIcon(Icons.sms_outlined, size: 18),
                      label: Text(
                        tr('{0}, from the message', [
                          DateFormat('d MMM yyyy').format(day),
                        ]),
                      ),
                      onPressed: () => setState(
                        () => _when = combineDateAndTime(
                          day,
                          TimeOfDay.fromDateTime(_when),
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 20),
              Text(
                'Account',
                style: theme.textTheme.titleSmall
                    ?.copyWith(color: cs.onSurfaceVariant),
              ),
              const SizedBox(height: 8),
              _accountPicker(theme),
              const SizedBox(height: 20),
              Text(
                'Category',
                style: theme.textTheme.titleSmall
                    ?.copyWith(color: cs.onSurfaceVariant),
              ),
              if (_remembered) ...[
                const SizedBox(height: 6),
                Row(
                  children: [
                    AppIcon(
                      Icons.history_rounded,
                      size: 16,
                      color: cs.primary,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        tr('Remembered for this payee — tap another to change'),
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: cs.onSurfaceVariant,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
              const SizedBox(height: 8),
              _categoryGrid(theme, kind),
              if (_merchant != null) ...[
                const SizedBox(height: 12),
                _rememberTile(theme),
              ],
              const SizedBox(height: 20),
              FilledButton(
                onPressed: _add,
                style: FilledButton.styleFrom(
                  minimumSize: const Size.fromHeight(52),
                ),
                child: const Text('Add transaction'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _accountPicker(ThemeData theme) {
    final accountsAsync = ref.watch(accountsProvider);
    final accountMap = ref.watch(accountMapProvider);

    return accountsAsync.when(
      loading: () => const Padding(
        padding: EdgeInsets.all(16),
        child: Center(child: CircularProgressIndicator()),
      ),
      error: (e, _) => Text(
        'Could not load accounts.\n$e',
        style: theme.textTheme.bodyMedium,
      ),
      data: (allAccounts) {
        // A captured message always posts as income or expense, never a
        // transfer — a goal isn't a spendable account, so keep it out
        // unless its "Show in Money in / out" is on (#173).
        final moneyInOutGoals = ref.watch(moneyInOutGoalIdsProvider);
        final accounts = allAccounts
            .where(
              (a) =>
                  a.type != AccountType.goal || moneyInOutGoals.contains(a.id),
            )
            .toList();
        if (accounts.isEmpty) {
          return Text(
            'No accounts yet — add one first.',
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          );
        }
        return AppCard(
          margin: EdgeInsets.zero,
          clipBehavior: Clip.antiAlias,
          child: Column(
            children: [
              for (var i = 0; i < accounts.length; i++) ...[
                if (i > 0)
                  Divider(
                    height: 1,
                    indent: 64,
                  ),
                _accountTile(theme, accounts[i], accountMap),
              ],
            ],
          ),
        );
      },
    );
  }

  Widget _accountTile(
    ThemeData theme,
    AccountRow account,
    Map<int, AccountRow> accountMap,
  ) {
    final selected = _accountId == account.id;
    final isDebitCard = account.linkedAccountId != null;
    final linkedName = account.linkedAccountId == null
        ? null
        : accountMap[account.linkedAccountId]?.name;

    return AppListTile(
      leading: _iconCircle(account.iconKey, account.colorValue),
      title: Text(account.name),
      subtitle: isDebitCard
          ? Text('Draws from ${linkedName ?? account.bankName ?? 'linked bank'}')
          : null,
      trailing: selected
          ? AppIcon(Icons.check_circle_rounded, color: theme.colorScheme.primary)
          : const AppIcon(Icons.circle_outlined),
      onTap: () => setState(() => _accountId = account.id),
    );
  }

  Widget _categoryGrid(ThemeData theme, CategoryKind kind) {
    final catsAsync = ref.watch(categoriesProvider(kind));
    return catsAsync.when(
      loading: () => const Padding(
        padding: EdgeInsets.all(16),
        child: Center(child: CircularProgressIndicator()),
      ),
      error: (e, _) => Text(
        'Could not load categories.\n$e',
        style: theme.textTheme.bodyMedium,
      ),
      data: (cats) {
        if (cats.isEmpty) {
          return Text(
            'No categories yet.',
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          );
        }
        return GridView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: 4,
            mainAxisSpacing: 12,
            crossAxisSpacing: 12,
            childAspectRatio: 0.78,
          ),
          itemCount: cats.length,
          itemBuilder: (context, i) {
            final c = cats[i];
            final selected = _categoryId == c.id;
            return InkWell(
              borderRadius: BorderRadius.circular(16),
              onTap: () => setState(() {
                _categoryId = c.id;
                _remembered = false;
              }),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: selected
                            ? theme.colorScheme.primary
                            : Colors.transparent,
                        width: 2,
                      ),
                    ),
                    padding: const EdgeInsets.all(2),
                    child: _iconCircle(c.iconKey, c.colorValue, size: 48),
                  ),
                  const SizedBox(height: 6),
                  Flexible(
                    child: Text(
                      c.name,
                      textAlign: TextAlign.center,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: selected
                            ? theme.colorScheme.onSurface
                            : theme.colorScheme.onSurfaceVariant,
                        fontWeight:
                            selected ? FontWeight.w600 : FontWeight.w400,
                      ),
                    ),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  Widget _rememberTile(ThemeData theme) {
    return AppCard(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: CheckboxListTile(
        value: _remember,
        onChanged: (v) => setState(() => _remember = v ?? false),
        controlAffinity: ListTileControlAffinity.leading,
        title: Text('Remember: always categorise "$_merchant" as this'),
        subtitle: Text(
          'Next time this is auto-filled for you. The card still appears so '
          'you can check it.',
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      ),
    );
  }
}

/// A round badge showing an account/category icon on its own stored colour.
Widget _iconCircle(String iconKey, int colorValue, {double size = 44}) {
  return Container(
    width: size,
    height: size,
    decoration: BoxDecoration(
      color: Color(colorValue),
      shape: BoxShape.circle,
    ),
    child: KeyIcon(iconKey, color: Colors.white, size: size * 0.5),
  );
}
