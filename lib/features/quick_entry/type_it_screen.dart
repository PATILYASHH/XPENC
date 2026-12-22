import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/currency.dart';
import '../../core/l10n/l10n.dart';
import '../../core/money.dart';
import '../../core/smart_tags.dart';
import '../../core/voice/voice_parser.dart';
import '../../core/widgets/action_sheet.dart';
import '../../core/widgets/app_surfaces.dart';
import '../../core/widgets/custom_icon_badge.dart';
import '../../core/widgets/money_text.dart';
import '../../data/database.dart';
import '../../data/mode_providers.dart';
import '../../data/modes_db.dart';
import '../../data/providers.dart';
import '../../data/tables.dart';
import '../add_transaction/add_transaction_choice_sheet.dart'
    show confirmDeleteTemplate;
import '../voice_add/voice_add_controller.dart';
import '../voice_add/voice_problem.dart';
import 'entry_memory.dart';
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

  /// The account tapped in the slider — it beats one the words named.
  int? _pickedAccountId;

  /// Paying from more than one account: the accounts, in the order tapped,
  /// and what was typed for each but the last, which takes the rest.
  bool _split = false;
  final List<int> _splitIds = [];
  final Map<int, TextEditingController> _splitAmounts = {};

  /// A past entry the words matched that the person said not to use.
  String? _ignoredMatch;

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
    for (final c in _splitAmounts.values) {
      c.dispose();
    }
    super.dispose();
  }

  /// What the words name, for matching past entries: the words left once
  /// the parser took the amount and day out — or, when a keyword used them
  /// all up, the words typed without their figures.
  static String? _words(String typed, VoiceDraft draft) {
    final left = draft.note ?? draft.payee;
    if (left != null && left.trim().isNotEmpty) return left;
    final bare = typed.replaceAll(RegExp(r'[0-9][0-9.,]*'), ' ').trim();
    return bare.isEmpty ? null : bare;
  }

  /// The typed words read, with a past entry they name exactly filling in
  /// whatever they left out — the amount, category, account and payee.
  _Reading _read(String typed, {bool listen = true}) {
    final draft = parseTypedEntry(ref, typed, listen: listen);
    final memory = listen
        ? ref.watch(pastEntriesProvider)
        : ref.read(pastEntriesProvider);
    final match = matchPastEntries(_words(typed, draft), memory);
    final exact = match.exact?.key == _ignoredMatch ? null : match.exact;
    if (exact == null) {
      return _Reading(draft, null, match.suggestions);
    }
    final ownCategory = draft.categoryId != null;
    return _Reading(
      VoiceDraft(
        type: ownCategory ? draft.type : exact.type,
        amount: draft.amount ?? exact.amount,
        categoryId: draft.categoryId ?? exact.categoryId,
        accountId: draft.accountId ?? exact.accountId,
        payee: draft.payee ?? exact.payee,
        date: draft.date,
        note: draft.note,
      ),
      exact,
      match.suggestions,
    );
  }

  /// A suggestion tapped: its name in place of the words, the typed amount
  /// kept.
  void _useSuggestion(PastEntry e) {
    final figure = RegExp(r'[0-9][0-9.,]*').firstMatch(_text.text)?.group(0);
    final text = figure == null ? e.label : '$figure ${e.label}';
    setState(() => _ignoredMatch = null);
    _text.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
  }

  /// A word hint tapped: it finishes the word being typed, then a space for
  /// the next.
  void _useHint(WordHint h) {
    final partial = wordBeingTyped(_text.text) ?? '';
    final head = _text.text.substring(0, _text.text.length - partial.length);
    final text = '$head${h.word} ';
    _text.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
  }

  /// A card tapped: the account to pay with — or, splitting, one more (or
  /// one fewer) to pay from.
  void _tapAccount(int id) {
    setState(() {
      if (!_split) {
        _pickedAccountId = id;
        return;
      }
      if (_splitIds.remove(id)) {
        _splitAmounts.remove(id)?.dispose();
      } else {
        _splitIds.add(id);
      }
    });
  }

  void _toggleSplit(AccountRow? current) {
    setState(() {
      _split = !_split;
      for (final c in _splitAmounts.values) {
        c.dispose();
      }
      _splitAmounts.clear();
      _splitIds
        ..clear()
        ..addAll([if (_split && current != null) current.id]);
    });
  }

  TextEditingController _splitAmount(int id) =>
      _splitAmounts.putIfAbsent(id, () {
        final c = TextEditingController();
        c.addListener(() => setState(() {}));
        return c;
      });

  /// Each split account and what it pays — null until every account but
  /// the last has an amount, and those leave something for the last.
  List<({int accountId, Money amount})>? _legs(Money? total) {
    if (!_split || total == null || _splitIds.length < 2) return null;
    final typed = [
      for (final id in _splitIds)
        id == _splitIds.last
            ? null
            : Money.tryParseTyped(_splitAmount(id).text),
    ];
    final shares = shareOut(total, typed);
    if (shares == null) return null;
    return [
      for (var i = 0; i < _splitIds.length; i++)
        (accountId: _splitIds[i], amount: shares[i]),
    ];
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
    return byId(_pickedAccountId) ??
        byId(draft.accountId) ??
        byId(get(defaultAccountIdProvider)) ??
        byId(_lastAccountId) ??
        usable.where((a) => a.linkedAccountId == null).firstOrNull ??
        usable.firstOrNull;
  }

  /// The accounts the slider offers — what the mode that's ON allows.
  List<AccountRow> _usable(ModeRow? mode) {
    final allowed = {
      for (final a in ref.watch(pickerAccountsProvider(mode?.id))) a.id,
    };
    return [
      for (final a in ref.watch(entryAccountRowsProvider))
        if (allowed.contains(a.id)) a,
    ];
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
    final draft = _read(_text.text, listen: false).draft;
    final amount = draft.amount;
    final account = _account(draft, mode, listen: false);
    final splitting = _split && draft.type == TxType.expense;
    final legs = splitting ? _legs(amount) : null;
    if (amount == null ||
        !amount.isPositive ||
        account == null ||
        (splitting && legs == null)) {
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
      if (legs != null) {
        // One expense paid from several accounts (GitHub #238).
        final ids = await db.addHybridPaymentTransaction(
          legs: legs,
          categoryId: draft.categoryId,
          date: when,
          note: draft.note,
          payee: draft.payee,
          modeId: mode?.id,
        );
        for (final leg in ids) {
          await db.applyStartingTags(leg, mode?.id);
        }
        id = ids.first;
      } else {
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
      }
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
    final draft = _read(_text.text, listen: false).draft;
    final account = _account(
      draft,
      ref.read(activeModeProvider),
      listen: false,
    );
    GoRouter.of(context).pushReplacement(
      voiceAddRoute(
        VoiceDraft(
          type: draft.type,
          amount: draft.amount,
          categoryId: draft.categoryId,
          accountId: account?.id ?? draft.accountId,
          payee: draft.payee,
          date: draft.date,
          note: draft.note,
        ),
      ),
    );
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
    final reading = _read(typed);
    final draft = reading.draft;
    final account = _account(draft, mode);
    final amount = draft.amount;
    final abroad = _modeAbroad(mode);
    final splitting = _split && draft.type == TxType.expense;
    final legs = splitting ? _legs(amount) : null;
    final canSave =
        amount != null &&
        amount.isPositive &&
        account != null &&
        (!splitting || legs != null) &&
        !_saving;
    final usable = _usable(mode);
    // The word being typed, finished like a contacts search (GitHub #246).
    final categories = ref.watch(categoryMapProvider);
    final hints = wordHints(
      wordBeingTyped(_text.text),
      categories: ref.watch(entryCategoriesProvider),
      keywords: ref.watch(entryKeywordsProvider),
    );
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
      // The words and what they could be sit right on the keyboard, where
      // the thumbs are (GitHub #246); the rest grows up from them.
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: LayoutBuilder(
                builder: (context, box) => SingleChildScrollView(
                  key: const Key('type-it-body'),
                  // Starts at the bottom: Save and the accounts stay in
                  // reach when there's more than fits.
                  reverse: true,
                  padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
                  child: ConstrainedBox(
                    constraints: BoxConstraints(minHeight: box.maxHeight - 24),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.end,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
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
            // While there's nothing typed to preview.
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
                account: splitting ? null : account,
                splitCount: splitting ? _splitIds.length : 0,
                currency: account == null ? null : _currencyOf(account),
                when: _when(draft),
              ),
            if (typed.isNotEmpty &&
                startingTagsFor(ref, mode).isEmpty &&
                idleSmartTags(ref).isNotEmpty) ...[
              const SizedBox(height: 8),
              _Hint(
                key: const Key('type-it-smart-tag-hint'),
                icon: Icons.sell_outlined,
                text: tr('Want {0} on every new entry?', [
                  idleSmartTags(ref).first.name,
                ]),
                action: TextButton(
                  key: const Key('type-it-smart-tag-on'),
                  onPressed: () => _turnOnSmartTag(idleSmartTags(ref).first),
                  child: const Tr('Turn on'),
                ),
              ),
            ],
            if (typed.isNotEmpty && reading.exact != null) ...[
              const SizedBox(height: 8),
              _FilledFrom(
                entry: reading.exact!,
                onUndo: () =>
                    setState(() => _ignoredMatch = reading.exact!.key),
              ),
            ],
            if (typed.isNotEmpty && usable.isNotEmpty) ...[
              const SizedBox(height: 16),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      (splitting
                              ? tr('Pay from')
                              : draft.type == TxType.income
                              ? tr('Deposit to')
                              : tr('Paid via'))
                          .toUpperCase(),
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: cs.onSurfaceVariant,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 1.1,
                      ),
                    ),
                  ),
                  if (draft.type == TxType.expense && usable.length > 1)
                    FilterChip(
                      key: const Key('type-it-split'),
                      avatar: const AppIcon(Icons.call_split_rounded, size: 16),
                      label: const Tr('Split'),
                      selected: _split,
                      showCheckmark: false,
                      visualDensity: VisualDensity.compact,
                      onSelected: (_) => _toggleSplit(account),
                    ),
                ],
              ),
              const SizedBox(height: 8),
              _AccountSlider(
                accounts: usable,
                selected: splitting ? _splitIds.toSet() : {?account?.id},
                onTap: _tapAccount,
              ),
              if (splitting) ...[
                const SizedBox(height: 12),
                _SplitAmounts(
                  accounts: [
                    for (final id in _splitIds)
                      usable.where((a) => a.id == id).firstOrNull,
                  ].nonNulls.toList(),
                  controllerFor: _splitAmount,
                  total: amount,
                  legs: legs,
                ),
              ],
            ],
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
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
            if (typed.isNotEmpty &&
                (hints.isNotEmpty || reading.suggestions.isNotEmpty)) ...[
              SizedBox(
                height: 40,
                child: ListView.separated(
                  key: const Key('type-it-suggestions'),
                  scrollDirection: Axis.horizontal,
                  itemCount: hints.length + reading.suggestions.length,
                  separatorBuilder: (_, _) => const SizedBox(width: 8),
                  itemBuilder: (context, i) {
                    if (i < hints.length) {
                      final h = hints[i];
                      final category = categories[h.categoryId];
                      return ActionChip(
                        key: Key('type-it-hint-${h.word}'),
                        avatar: category == null
                            ? null
                            : IconWell.forKey(
                                category.iconKey,
                                color: Color(category.colorValue),
                                size: 16,
                              ),
                        label: Text(
                          category == null ||
                                  category.name.toLowerCase() == h.word
                              ? h.word
                              : '${h.word} · ${category.name}',
                        ),
                        onPressed: () => _useHint(h),
                      );
                    }
                    final e = reading.suggestions[i - hints.length];
                    return ActionChip(
                      avatar: AppIcon(
                        Icons.history_rounded,
                        size: 16,
                        color: cs.onSurfaceVariant,
                      ),
                      label: Text(e.label),
                      onPressed: () => _useSuggestion(e),
                    );
                  },
                ),
              ),
              const SizedBox(height: 8),
            ],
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
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// Switches [tag] to "Add to new transactions" from the hint (GitHub
  /// #247), so the entry being typed gets it too.
  Future<void> _turnOnSmartTag(TagRow tag) async {
    final messenger = ScaffoldMessenger.of(context);
    await ref
        .read(dbProvider)
        .updateTag(
          id: tag.id,
          name: tag.name,
          colorValue: tag.colorValue,
          addToNew: true,
        );
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(
            tr('{0} goes on every new entry now. Change it in Categories & '
                'Tags.', [tag.name]),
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
    this.splitCount = 0,
  });

  final VoiceDraft draft;
  final AccountRow? account;

  /// Paid from this many accounts at once; 0 when it isn't split.
  final int splitCount;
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
    final startingTags = startingTagsFor(ref, ref.watch(activeModeProvider));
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
                splitCount > 0
                    ? (splitCount < 2
                          ? tr('Pick the accounts to split it over')
                          : tr('Split over {0} accounts', ['$splitCount']))
                    : account?.name ?? tr('No account to post to'),
                style: account == null && splitCount < 2
                    ? muted
                    : theme.textTheme.bodyLarge,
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
            // The tags it starts with (GitHub #247) — shown, so whether a
            // "{month}" tag lands on it is never a guess.
            if (startingTags.isNotEmpty)
              row(
                AppIcon(Icons.sell_outlined, color: cs.onSurfaceVariant),
                Text(
                  startingTags
                      .map((t) => SmartTags.label(t.name, when))
                      .join(', '),
                  key: const Key('type-it-tags'),
                  style: theme.textTheme.bodyLarge,
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// The tags a new entry starts with: every everyday tag switched to "Add
/// to new transactions" (GitHub #217) and, in a mode, its auto-tags — the
/// same ones `AppDatabase.applyStartingTags` puts on it.
List<TagRow> startingTagsFor(WidgetRef ref, ModeRow? mode) {
  final tags = ref.watch(tagsProvider).valueOrNull ?? const <TagRow>[];
  final modeTags = mode == null
      ? const <int>{}
      : ref.watch(modeConfigProvider(mode.id)).tagIds;
  return [
    for (final t in tags)
      if ((t.addToNew && t.modeId == null) || modeTags.contains(t.id)) t,
  ];
}

/// Smart tags ("{month}", "{year}") none of which are switched on — the
/// reason one never shows up on a typed entry (GitHub #247).
List<TagRow> idleSmartTags(WidgetRef ref) => [
  for (final t in ref.watch(tagsProvider).valueOrNull ?? const <TagRow>[])
    if (t.modeId == null && SmartTags.isSmart(t.name) && !t.addToNew) t,
];

/// The words read, with a past entry they name exactly ([exact]) filling in
/// what they left out, and others they could be heading for.
class _Reading {
  const _Reading(this.draft, this.exact, this.suggestions);
  final VoiceDraft draft;
  final PastEntry? exact;
  final List<PastEntry> suggestions;
}

/// Says the rest came from a past entry — and lets that be undone.
class _FilledFrom extends StatelessWidget {
  const _FilledFrom({required this.entry, required this.onUndo});

  final PastEntry entry;
  final VoidCallback onUndo;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    return Row(
      key: const Key('type-it-filled-from'),
      children: [
        AppIcon(Icons.auto_awesome_rounded, size: 16, color: cs.secondary),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            tr('Filled in from your last "{0}" · {1}', [
              entry.label,
              MaterialLocalizations.of(context).formatMediumDate(entry.lastUsed),
            ]),
            style: theme.textTheme.bodySmall?.copyWith(color: cs.secondary),
          ),
        ),
        TextButton(
          key: const Key('type-it-filled-undo'),
          onPressed: onUndo,
          style: TextButton.styleFrom(visualDensity: VisualDensity.compact),
          child: const Tr('Undo'),
        ),
      ],
    );
  }
}

/// The accounts as small cards in a row that swipes sideways: tap one to
/// pay with it — or, splitting, to add it or take it off.
class _AccountSlider extends StatelessWidget {
  const _AccountSlider({
    required this.accounts,
    required this.selected,
    required this.onTap,
  });

  final List<AccountRow> accounts;
  final Set<int> selected;
  final ValueChanged<int> onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final height = 52 + MediaQuery.textScalerOf(context).scale(22);
    return SizedBox(
      height: height,
      child: ListView.separated(
        key: const Key('type-it-accounts'),
        scrollDirection: Axis.horizontal,
        itemCount: accounts.length,
        separatorBuilder: (_, _) => const SizedBox(width: 8),
        itemBuilder: (context, i) {
          final a = accounts[i];
          final on = selected.contains(a.id);
          final color = Color(a.colorValue);
          return Semantics(
            selected: on,
            button: true,
            child: Material(
              color: on
                  ? color.withValues(alpha: 0.16)
                  : cs.surfaceContainerHighest.withValues(alpha: 0.5),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
                side: BorderSide(
                  color: on ? color : cs.outlineVariant,
                  width: on ? 1.6 : 1,
                ),
              ),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                key: Key('type-it-account-${a.id}'),
                onTap: () => onTap(a.id),
                child: SizedBox(
                  width: 112,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Row(
                          children: [
                            IconWell.forKey(a.iconKey, color: color, size: 16),
                            const Spacer(),
                            if (on)
                              AppIcon(
                                Icons.check_circle_rounded,
                                size: 16,
                                color: color,
                              ),
                          ],
                        ),
                        Text(
                          a.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.labelLarge?.copyWith(
                            fontWeight: on ? FontWeight.w700 : null,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

/// What each split account pays: typed for each but the last, which takes
/// whatever is left of the total.
class _SplitAmounts extends StatelessWidget {
  const _SplitAmounts({
    required this.accounts,
    required this.controllerFor,
    required this.total,
    required this.legs,
  });

  final List<AccountRow> accounts;
  final TextEditingController Function(int id) controllerFor;
  final Money? total;
  final List<({int accountId, Money amount})>? legs;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    if (accounts.length < 2) {
      return _Hint(
        text: tr('Tap another account to pay part of it from there.'),
      );
    }
    return AppCard(
      key: const Key('type-it-split-amounts'),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
        child: Column(
          children: [
            for (var i = 0; i < accounts.length; i++)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Row(
                  children: [
                    IconWell.forKey(
                      accounts[i].iconKey,
                      color: Color(accounts[i].colorValue),
                      size: 18,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        accounts[i].name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodyLarge,
                      ),
                    ),
                    const SizedBox(width: 12),
                    SizedBox(
                      width: 120,
                      child: i == accounts.length - 1
                          ? Align(
                              alignment: Alignment.centerRight,
                              child: legs == null
                                  ? Text(
                                      tr('the rest'),
                                      style: theme.textTheme.bodyMedium
                                          ?.copyWith(
                                            color: cs.onSurfaceVariant,
                                          ),
                                    )
                                  : MoneyText(
                                      legs!.last.amount,
                                      style: theme.textTheme.titleMedium,
                                    ),
                            )
                          : TextField(
                              key: Key('type-it-split-${accounts[i].id}'),
                              controller: controllerFor(accounts[i].id),
                              textAlign: TextAlign.end,
                              keyboardType:
                                  const TextInputType.numberWithOptions(
                                    decimal: true,
                                  ),
                              decoration: InputDecoration(
                                isDense: true,
                                hintText: tr('Amount'),
                              ),
                            ),
                    ),
                  ],
                ),
              ),
            if (total != null && legs == null) ...[
              const SizedBox(height: 10),
              _Hint(
                text: tr(
                  'Type what each account pays — the last one takes the '
                  'rest of {0}.',
                  [MoneyFormat.symbol(total!)],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _Hint extends StatelessWidget {
  const _Hint({
    required this.text,
    this.icon = Icons.info_outline_rounded,
    this.action,
    super.key,
  });

  final String text;
  final IconData icon;

  /// A button at the end, for a hint that can be acted on.
  final Widget? action;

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
        ?action,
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
