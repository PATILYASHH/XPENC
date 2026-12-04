import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/currency.dart';
import '../../core/l10n/l10n.dart';
import '../../core/money.dart';
import '../../core/voice/voice_parser.dart';
import '../../core/widgets/action_sheet.dart';
import '../../core/widgets/app_surfaces.dart';
import '../../core/widgets/custom_icon_badge.dart';
import '../../core/widgets/money_text.dart';
import '../../data/database.dart';
import '../../data/mode_providers.dart';
import '../../data/modes_db.dart';
import '../../data/providers.dart';
import '../add_transaction/add_transaction_choice_sheet.dart'
    show confirmDeleteTemplate;
import '../voice_add/voice_add_controller.dart';
import '../voice_add/voice_problem.dart';
import 'entry_sources.dart';

/// "Type it" (GitHub #213): an amount and a word or two — "34 supermarket"
/// — and Save files it, no form. The category comes from the keywords the
/// person gave their categories (or a category's own name), money in or out
/// from that category, the account from the words or the last one used.
/// What will be saved is shown as it's typed; "Edit first" opens Add
/// Transaction filled in instead.
///
/// A double-tap on the ➕ opens it [listen]ing (GitHub #219): the keyboard
/// and, where voice add works, the mic — both ready at once. Speak and the
/// words fill the field as they're heard; press a key and the mic stops,
/// the keys win. Save files whatever the field says. While the field is
/// empty, saved templates sit under it: a tap opens Add filled in from one.
class TypeItScreen extends ConsumerStatefulWidget {
  const TypeItScreen({super.key, this.listen = false});

  /// Start the mic as the page opens, where voice add works.
  final bool listen;

  @override
  ConsumerState<TypeItScreen> createState() => _TypeItScreenState();
}

class _TypeItScreenState extends ConsumerState<TypeItScreen> {
  final _text = TextEditingController();

  /// The account the newest transaction used — the default, as on Add.
  int? _lastAccountId;
  bool _saving = false;

  /// What was in the field when the mic started: the words heard go after
  /// it ("250" typed, then "taxi" said, reads "250 taxi").
  String _voiceBase = '';

  /// A key was pressed while the mic was on: what it heard no longer
  /// fills the field.
  bool _typedOverVoice = false;

  @override
  void initState() {
    super.initState();
    _text.addListener(() => setState(() {}));
    ref.read(dbProvider).watchTransactions(limit: 1).first.then((txs) {
      if (mounted && txs.isNotEmpty) {
        setState(() => _lastAccountId = txs.first.accountId);
      }
    });
    if (widget.listen) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && ref.read(voiceAddAvailableProvider)) _startMic();
      });
    }
  }

  bool get _listening =>
      ref.read(voiceAddAvailableProvider) &&
      ref.read(voiceAddProvider)?.phase == VoicePhase.listening;

  void _startMic() {
    _voiceBase = _text.text.trim();
    _typedOverVoice = false;
    ref.read(voiceAddProvider.notifier).open();
  }

  /// [heard] after whatever was typed before the mic started.
  String _withBase(String heard) =>
      [_voiceBase, heard.trim()].where((s) => s.isNotEmpty).join(' ');

  /// The words, as they're heard, fill the field — until a key is pressed.
  void _onHeard(VoiceAddState? previous, VoiceAddState? next) {
    if (next == null || _typedOverVoice || next.text == previous?.text) return;
    final text = _withBase(next.text);
    _text.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
  }

  /// A key pressed while the mic is on: the keys win, the mic stops.
  void _onTyped(String _) {
    if (!_listening) return;
    _typedOverVoice = true;
    ref.read(voiceAddProvider.notifier).close();
  }

  /// The mic's last words in, before Save or Edit first reads the field.
  Future<void> _settleVoice() async {
    if (!_listening) return;
    final heard = await ref.read(voiceAddProvider.notifier).stop();
    if (!mounted || _typedOverVoice || heard.trim().isEmpty) return;
    _text.text = _withBase(heard);
  }

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  /// The account it goes to: one the words named, else the default (GitHub
  /// #226), else the last used, else the first — always one the mode that's
  /// ON allows.
  AccountRow? _account(VoiceDraft draft, ModeRow? mode, {bool listen = true}) {
    T get<T>(ProviderListenable<T> p) => listen ? ref.watch(p) : ref.read(p);
    final allowed = {
      for (final a in get(pickerAccountsProvider(mode?.id))) a.id,
    };
    final usable = [
      for (final a in get(entryAccountRowsProvider))
        if (allowed.contains(a.id)) a,
    ];
    AccountRow? byId(int? id) => usable.where((a) => a.id == id).firstOrNull;
    return byId(draft.accountId) ??
        byId(get(defaultAccountIdProvider)) ??
        byId(_lastAccountId) ??
        usable.where((a) => a.linkedAccountId == null).firstOrNull ??
        usable.firstOrNull;
  }

  /// The currency [account] posts in — a debit card follows its bank.
  Currency _currencyOf(AccountRow account, {bool listen = true}) {
    final map = listen
        ? ref.watch(accountMapProvider)
        : ref.read(accountMapProvider);
    final code = account.linkedAccountId == null
        ? account.currencyCode
        : map[account.linkedAccountId]?.currencyCode;
    return code == null ? MoneyFormat.currency : currencyForCode(code);
  }

  /// A trip abroad keeps its own currency — the typed figure can't say which
  /// it means, so that one goes through Add, where both are on screen.
  bool _modeAbroad(ModeRow? mode) =>
      mode?.currencyCode != null &&
      mode!.currencyCode != MoneyFormat.currency.code;

  DateTime _when(VoiceDraft draft) {
    final now = DateTime.now();
    final day = draft.date;
    return day == null
        ? now
        : DateTime(day.year, day.month, day.day, now.hour, now.minute);
  }

  Future<void> _save() async {
    if (_saving) return;
    setState(() => _saving = true);
    await _settleVoice();
    if (!mounted) return;
    final mode = ref.read(activeModeProvider);
    final draft = parseTypedEntry(ref, _text.text, listen: false);
    final amount = draft.amount;
    final account = _account(draft, mode, listen: false);
    if (amount == null || !amount.isPositive || account == null) {
      setState(() => _saving = false);
      return;
    }
    if (_modeAbroad(mode)) return _editFirst();

    final router = GoRouter.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    final category = ref.read(categoryMapProvider)[draft.categoryId];
    final shown = MoneyFormat.symbolIn(
      amount,
      _currencyOf(account, listen: false),
    );
    final db = ref.read(dbProvider);
    final when = _when(draft);
    final int id;
    try {
      id = await db.addTransaction(
        type: draft.type,
        amount: amount,
        accountId: account.id,
        categoryId: draft.categoryId,
        date: when,
        note: draft.note,
        payee: draft.payee,
        modeId: mode?.id,
      );
      await db.applyStartingTags(id, mode?.id);
    } on ArgumentError catch (e) {
      if (mounted) setState(() => _saving = false);
      messenger.showSnackBar(
        SnackBar(
          content: Text(e.message?.toString() ?? tr('Could not save transaction')),
        ),
      );
      return;
    }
    // The date sheet's "last used" pill (GitHub #231).
    if (mounted) {
      ref.read(lastEntryDayProvider.notifier).state = DateUtils.dateOnly(when);
    }
    navigator.pop();
    messenger.showSnackBar(
      SnackBar(
        content: Text(
          tr('Saved {0} · {1}', [shown, category?.name ?? tr('No category')]),
        ),
        // Not right? Fix it where everything can be changed.
        action: SnackBarAction(
          label: tr('Edit'),
          onPressed: () => router.push('/add?id=$id'),
        ),
        persist: snackBarWithActionPersists,
      ),
    );
  }

  /// Add Transaction with what was typed filled in, in place of this page.
  Future<void> _editFirst() async {
    await _settleVoice();
    if (!mounted) return;
    final draft = parseTypedEntry(ref, _text.text, listen: false);
    GoRouter.of(context).pushReplacement(voiceAddRoute(draft));
  }

  /// Add, filled in from template [t] — or editing it — in place of this
  /// page.
  void _openTemplate(TransactionTemplateRow t, {bool edit = false}) {
    GoRouter.of(context).pushReplacement(
      edit ? '/add?editTemplate=${t.id}' : '/add?template=${t.id}',
    );
  }

  /// Holding a template: edit it, or delete it.
  Future<void> _templateActions(TransactionTemplateRow t) async {
    final edit = await showActionSheet<bool>(
      context: context,
      title: t.name,
      optionCount: 2,
      options: (sheetContext) => [
        AppListTile(
          leading: const AppIcon(Icons.edit_outlined),
          title: const Tr('Edit template'),
          onTap: () => Navigator.of(sheetContext).pop(true),
        ),
        AppListTile(
          leading: const AppIcon(Icons.delete_outline_rounded),
          title: const Tr('Delete template'),
          onTap: () => Navigator.of(sheetContext).pop(false),
        ),
      ],
    );
    if (edit == null || !mounted) return;
    if (edit) return _openTemplate(t, edit: true);
    await confirmDeleteTemplate(context, ref, t);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final mode = ref.watch(activeModeProvider);
    final typed = _text.text.trim();
    final draft = parseTypedEntry(ref, typed);
    final account = _account(draft, mode);
    final amount = draft.amount;
    final abroad = _modeAbroad(mode);
    final canSave =
        amount != null && amount.isPositive && account != null && !_saving;
    final noKeywords = ref.watch(entryKeywordsProvider).isEmpty;
    // Inside a mode (a trip) only its own templates; outside, never them.
    final templates = ref.watch(shownTemplatesProvider);

    // The mic, where voice add works (Android, a country it understands).
    final voiceOn = ref.watch(voiceAddAvailableProvider);
    final voice = voiceOn ? ref.watch(voiceAddProvider) : null;
    if (voiceOn) ref.listen<VoiceAddState?>(voiceAddProvider, _onHeard);
    final listening = voice?.phase == VoicePhase.listening;
    final problem = voice?.phase == VoicePhase.error ? voice?.error : null;

    return Scaffold(
      appBar: AppTopBar(
        leading: IconButton(
          icon: const AppIcon(Icons.close_rounded),
          tooltip: tr('Close'),
          onPressed: () => Navigator.of(context).maybePop(),
        ),
        title: Text(voiceOn ? tr('Type or say it') : tr('Type it')),
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
          children: [
            TextField(
              key: const Key('type-it-field'),
              controller: _text,
              autofocus: true,
              textInputAction: TextInputAction.done,
              style: theme.textTheme.titleLarge,
              decoration: InputDecoration(
                hintText: tr('34 supermarket'),
                prefixIcon: const AppIcon(Icons.keyboard_alt_outlined),
                suffixIcon: voiceOn
                    ? _MicButton(
                        listening: listening,
                        level: voice?.level ?? 0,
                        onTap: listening
                            ? () => ref.read(voiceAddProvider.notifier).stop()
                            : _startMic,
                      )
                    : null,
              ),
              onChanged: voiceOn ? _onTyped : null,
              onSubmitted: (_) => abroad
                  ? (canSave ? _editFirst() : null)
                  : (canSave ? _save() : null),
            ),
            const SizedBox(height: 8),
            if (problem != null)
              VoiceProblem(code: problem)
            else if (listening && typed.isEmpty)
              Tr(
                'Listening… e.g. "Taxi 250 rupees"',
                key: const Key('type-it-listening'),
                style: theme.textTheme.bodySmall?.copyWith(color: cs.secondary),
              )
            else
              Tr(
                'An amount and a word or two. Where it goes comes from the '
                "keywords you give your categories — or a category's name.",
                style: theme.textTheme.bodySmall?.copyWith(
                  color: cs.onSurfaceVariant,
                ),
              ),
            // Above the keyboard, while there's nothing typed to preview.
            if (typed.isEmpty && templates.isNotEmpty) ...[
              const SizedBox(height: 20),
              Text(
                tr('Templates').toUpperCase(),
                style: theme.textTheme.labelSmall?.copyWith(
                  color: cs.onSurfaceVariant,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 1.1,
                ),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final t in templates)
                    _TemplateChip(
                      template: t,
                      onTap: () => _openTemplate(t),
                      onHold: () => _templateActions(t),
                    ),
                ],
              ),
            ],
            const SizedBox(height: 20),
            if (typed.isNotEmpty)
              _Preview(
                draft: draft,
                account: account,
                currency: account == null ? null : _currencyOf(account),
                when: _when(draft),
              ),
            if (typed.isNotEmpty && amount == null) ...[
              const SizedBox(height: 12),
              _Hint(text: tr('Add an amount — like "34 supermarket".')),
            ] else if (typed.isNotEmpty && draft.categoryId == null) ...[
              const SizedBox(height: 12),
              _Hint(
                text: tr(
                  'No category matched. It saves without one — or give a '
                  'category this word as a keyword, and next time it goes '
                  'there by itself.',
                ),
              ),
            ],
            if (abroad) ...[
              const SizedBox(height: 12),
              _Hint(
                text: tr(
                  '{0} keeps its own currency, so this opens in Add to say '
                  'which one the amount is in.',
                  [mode!.name],
                ),
              ),
            ],
            const SizedBox(height: 20),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    key: const Key('type-it-edit-first'),
                    onPressed: typed.isEmpty ? null : _editFirst,
                    child: const Tr('Edit first'),
                  ),
                ),
                if (!abroad) ...[
                  const SizedBox(width: 12),
                  Expanded(
                    child: FilledButton(
                      key: const Key('type-it-save'),
                      onPressed: canSave ? _save : null,
                      child: const Tr('Save'),
                    ),
                  ),
                ],
              ],
            ),
            if (noKeywords) ...[
              const SizedBox(height: 28),
              _Hint(
                icon: Icons.lightbulb_outline_rounded,
                text: tr(
                  'Give a category keywords — open it in Categories & Tags, '
                  'or hold it in the category picker — and "34 supermarket" '
                  'files itself.',
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// What Save will file, read live from the words.
class _Preview extends ConsumerWidget {
  const _Preview({
    required this.draft,
    required this.account,
    required this.currency,
    required this.when,
  });

  final VoiceDraft draft;
  final AccountRow? account;
  final Currency? currency;
  final DateTime when;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final category = ref.watch(categoryMapProvider)[draft.categoryId];
    final parent = ref.watch(categoryMapProvider)[category?.parentId];
    final amount = draft.amount;
    final today = DateUtils.dateOnly(DateTime.now());
    final day = DateUtils.dateOnly(when);
    final muted = theme.textTheme.bodyMedium?.copyWith(
      color: cs.onSurfaceVariant,
    );

    Widget row(Widget leading, Widget label) => Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Row(
        children: [
          SizedBox(width: 32, child: Center(child: leading)),
          const SizedBox(width: 12),
          Expanded(child: label),
        ],
      ),
    );

    return AppCard(
      key: const Key('type-it-preview'),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                AppIcon(
                  iconForTxType(draft.type),
                  color: colorForTxType(draft.type),
                ),
                const SizedBox(width: 8),
                Flexible(
                  child: Text(
                    labelForTxType(draft.type),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.labelLarge?.copyWith(
                      color: colorForTxType(draft.type),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                // A long figure shrinks rather than pushing off the card.
                Expanded(
                  flex: 2,
                  child: Align(
                    alignment: Alignment.centerRight,
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        amount == null
                            ? '—'
                            : currency == null
                            ? MoneyFormat.symbol(amount)
                            : MoneyFormat.symbolIn(amount, currency!),
                        style: theme.textTheme.headlineSmall?.copyWith(
                          fontWeight: FontWeight.w700,
                          color: colorForTxType(draft.type),
                          fontFeatures: kTabularFigures,
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
            row(
              category == null
                  ? AppIcon(Icons.help_outline_rounded, color: cs.onSurfaceVariant)
                  : IconWell.forKey(
                      category.iconKey,
                      color: Color(category.colorValue),
                      size: 20,
                    ),
              Text(
                category == null
                    ? tr('No category')
                    : parent == null
                    ? category.name
                    : '${parent.name} › ${category.name}',
                style: category == null ? muted : theme.textTheme.bodyLarge,
              ),
            ),
            row(
              AppIcon(
                Icons.account_balance_wallet_outlined,
                color: cs.onSurfaceVariant,
              ),
              Text(
                account?.name ?? tr('No account to post to'),
                style: account == null ? muted : theme.textTheme.bodyLarge,
              ),
            ),
            if (draft.payee != null)
              row(
                AppIcon(Icons.person_outline_rounded, color: cs.onSurfaceVariant),
                Text(draft.payee!, style: theme.textTheme.bodyLarge),
              ),
            if (draft.note != null)
              row(
                AppIcon(Icons.notes_rounded, color: cs.onSurfaceVariant),
                Text(draft.note!, style: theme.textTheme.bodyLarge),
              ),
            if (day != today)
              row(
                AppIcon(Icons.event_outlined, color: cs.onSurfaceVariant),
                Text(
                  MaterialLocalizations.of(context).formatMediumDate(day),
                  style: theme.textTheme.bodyLarge,
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _Hint extends StatelessWidget {
  const _Hint({required this.text, this.icon = Icons.info_outline_rounded});

  final String text;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        AppIcon(icon, size: 18, color: cs.onSurfaceVariant),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            text,
            style: theme.textTheme.bodySmall?.copyWith(
              color: cs.onSurfaceVariant,
            ),
          ),
        ),
      ],
    );
  }
}

/// The mic at the field's end: on, it pulses with the voice and a tap
/// stops it; off, a tap starts it (GitHub #219).
class _MicButton extends StatelessWidget {
  const _MicButton({
    required this.listening,
    required this.level,
    required this.onTap,
  });

  final bool listening;

  /// The mic's loudness, 0–1.
  final double level;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final label = listening ? tr('Listening') : tr('Say it');
    return Semantics(
      button: true,
      label: label,
      child: Tooltip(
        message: label,
        child: InkResponse(
          key: const Key('type-it-mic'),
          onTap: onTap,
          radius: 24,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 90),
              width: 36,
              height: 36,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: listening
                    ? cs.secondary.withValues(alpha: 0.18 + 0.5 * level)
                    : cs.surfaceContainerHighest,
              ),
              child: AppIcon(
                listening ? Icons.mic_rounded : Icons.mic_none_rounded,
                size: 20,
                color: listening ? cs.secondary : cs.onSurfaceVariant,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A saved template, one tap from Add filled in from it; held, it can be
/// edited or deleted.
class _TemplateChip extends StatelessWidget {
  const _TemplateChip({
    required this.template,
    required this.onTap,
    required this.onHold,
  });

  final TransactionTemplateRow template;
  final VoidCallback onTap;
  final VoidCallback onHold;

  @override
  Widget build(BuildContext context) {
    final t = template;
    return GestureDetector(
      onLongPress: onHold,
      child: ActionChip(
        avatar: AppIcon(
          iconForTxType(t.type),
          color: colorForTxType(t.type),
          size: 18,
        ),
        label: Text('${t.name} · ${MoneyFormat.symbol(t.amount)}'),
        onPressed: onTap,
      ),
    );
  }
}
