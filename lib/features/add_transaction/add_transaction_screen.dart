import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../core/app_icons.dart';
import '../../core/layout/desktop.dart';
import '../../core/platform/stored_images.dart';
import '../../core/security/nct.dart';
import '../../core/smart_tags.dart';
import '../../core/currency.dart';
import '../../core/money.dart';
import '../../core/theme/app_colors.dart';
import '../../core/widgets/amount_keypad_field.dart';
import 'amount_buffer.dart';
import '../../core/widgets/app_surfaces.dart';
import '../../core/widgets/custom_icon_badge.dart';
import '../../core/widgets/first_use_hint.dart';
import '../../core/widgets/icon_picker_sheet.dart';
import '../../core/widgets/money_text.dart';
import '../../data/currency_conversion.dart';
import '../../data/database.dart';
import '../../data/mode_providers.dart';
import '../../data/modes_db.dart';
import '../../data/providers.dart';
import '../../data/tables.dart';
import '../accounts/envelope_outflow.dart';
import '../categories/categories_screen.dart' show openCategoryEditor;
import '../payees/payee_picker_sheet.dart';
import '../persons/person_avatar.dart';
import '../settings/currency_picker_sheet.dart';
import '../tags/tag_picker_sheet.dart';
import '../transactions/recently_deleted_screen.dart';
import 'account_strip.dart';
import 'date_time_combine.dart';
import '../quick_entry/entry_sources.dart';
import 'note_suggestions.dart';
import 'receipt_storage.dart';
import 'when_sheet.dart';
import '../../core/widgets/nav_bar_inset.dart';
import '../../core/l10n/l10n.dart';

/// One editable row of a split expense: which category, and how much of the
/// total it takes. Holds its own [AmountKeypadController] so its buffer text
/// (and which row is the shared keypad's current target — see
/// [_AddTransactionScreenState._activeAmountCtrl]) keeps its identity across
/// rebuilds.
class _SplitEntry {
  _SplitEntry({this.categoryId, Money? amount})
    : amountCtrl = AmountKeypadController() {
    if (amount != null) amountCtrl.setAmount(amount);
  }

  int? categoryId;
  final AmountKeypadController amountCtrl;

  Money get amount => amountCtrl.amount;

  void dispose() => amountCtrl.dispose();
}

/// One leg of a hybrid/split payment: which account, and how much of the
/// total it covers. Same shape as [_SplitEntry], but an account instead of
/// a category — see GitHub #43.
class _PaymentLegEntry {
  _PaymentLegEntry() : amountCtrl = AmountKeypadController();

  int? accountId;
  final AmountKeypadController amountCtrl;

  Money get amount => amountCtrl.amount;

  void dispose() => amountCtrl.dispose();
}

/// The ➕ route. Expense / Income / Transfer.
///
/// A transfer is neither income nor expense: it never carries a category and
/// always moves money between two different accounts.
///
/// With a [transactionId] the screen edits that existing transaction instead
/// of creating a new one.
///
/// With a [duplicateFromId] instead, every field is prefilled from that
/// transaction — same as editing — but [transactionId] stays null, so Save
/// creates a brand-new row rather than touching the source (GitHub #92:
/// "publish another one" of an existing transaction). The date resets to
/// today rather than copying the source's — unless [duplicateKeepsDate]
/// asks for the source's own date and time (GitHub #230: several alike
/// entries on one past day). The receipt photo is never copied, since it's
/// evidence of the original purchase, not this new one.
///
/// With a [templateId] instead, fields are prefilled the same way from a
/// saved [TransactionTemplateRow] (GitHub #125) rather than a live
/// transaction — reached from the templates on Type it (a double-tap on
/// the ➕) or a PC's ➕ sheet. The date is always today, and there is no
/// receipt to carry over.
///
/// With an [editTemplateId], the same prefill edits the template itself
/// (GitHub #205): its name joins the form, everything a template doesn't
/// store (date, receipt, splits, foreign currency…) is hidden, and Save
/// rewrites the template instead of creating a transaction.
class AddTransactionScreen extends ConsumerStatefulWidget {
  const AddTransactionScreen({
    this.transactionId,
    this.duplicateFromId,
    this.duplicateKeepsDate = false,
    this.templateId,
    this.editTemplateId,
    this.initialType,
    this.initialPayee,
    this.initialNote,
    this.initialAmount,
    this.initialAccountId,
    this.initialToAccountId,
    this.plannedCostId,
    this.initialDate,
    this.initialCategoryId,
    super.key,
  });

  final int? transactionId;

  /// Paying one of a mode's planned costs (see `ModePlannedCosts`): its
  /// amount, category and name come filled in, and saving marks it paid.
  final int? plannedCostId;
  final int? duplicateFromId;

  /// The copy keeps [duplicateFromId]'s date and time instead of today's.
  final bool duplicateKeepsDate;
  final int? templateId;
  final int? editTemplateId;

  /// Preselects Expense or Income — used by the home-screen widget's "+
  /// Expense" / "+ Income" shortcuts to skip the type-picker step. Ignored
  /// when [transactionId], [duplicateFromId] or [templateId] is set, since
  /// all three load their own type.
  final TxType? initialType;

  /// Prefills the payee/note/amount fields — used by the "Pay without
  /// internet" (*99#) flow to hand off what it already collected instead of
  /// making the user retype it. Ignored (like [initialType]) once
  /// [transactionId], [duplicateFromId] or [templateId] is set, since all
  /// three load their own values. All three are freely editable afterward,
  /// same as any other field on this screen.
  final String? initialPayee;
  final String? initialNote;
  final Money? initialAmount;

  /// Prefills the account (a transfer's "From") and a transfer's "To" — an
  /// account page's Transfer out / Transfer in (GitHub #171). Ignored like
  /// the fields above once an existing transaction is loaded.
  final int? initialAccountId;
  final int? initialToAccountId;

  /// Prefills the day — the calendar's ➕ for the day picked there. The
  /// time stays the current time, editable as usual. Ignored like the
  /// fields above once an existing transaction is loaded.
  final DateTime? initialDate;

  /// Prefills the category — voice add's guess from what was said. Must be
  /// of [initialType]'s kind. Ignored like the fields above once an
  /// existing transaction is loaded.
  final int? initialCategoryId;

  @override
  ConsumerState<AddTransactionScreen> createState() =>
      _AddTransactionScreenState();
}

class _AddTransactionScreenState extends ConsumerState<AddTransactionScreen> {
  late TxType _type;

  /// The main amount's buffer — same [AmountKeypadController] used for every
  /// other money field on this screen, so a prefilled edit value ("15.44")
  /// is replaced wholesale by the first keypad tap instead of appended to
  /// (see GitHub #45; the `freshEntry` contract now lives on the controller).
  final _mainAmountCtrl = AmountKeypadController();

  /// Which money field the single shared keypad (see [_buildKeypad]) is
  /// currently editing — the main amount, a split row, a hybrid leg, or the
  /// foreign/change amount. Tapping any amount field's display box makes it
  /// the target; defaults to the main amount.
  late AmountKeypadController _activeAmountCtrl;

  int? _accountId; // expense/income: account. transfer: FROM account.
  int? _toAccountId; // transfer: TO account.
  int? _categoryId; // income/expense only.
  DateTime _date = DateTime.now();

  /// Whether [_date] was set — picked, handed in, or an edited entry's own.
  /// Until then the entry is simply *now*: the label under the amount
  /// follows the clock, and Save stamps the moment it's tapped, not the
  /// moment the screen opened.
  bool _dateChosen = false;

  /// [_date], or now while nobody has chosen one.
  DateTime get _when => _dateChosen ? _date : DateTime.now();

  final _noteController = TextEditingController();
  final _noteFocus = FocusNode();

  /// The category was filled in from what the Note says (GitHub #257), not
  /// picked. It follows the note while that stays true: a different note
  /// can pick again, and a note that no longer says anything clears it. A
  /// category picked by hand is never changed by the note.
  bool _categoryFromNote = false;
  String _noteSeen = '';

  /// Expense only — who got paid. Free text with autocomplete, never read for
  /// any other transaction type.
  final _payeeController = TextEditingController();

  /// Set when the payee is one of the user's people (picked in the payee
  /// sheet) — a label only, never owe/due. Cleared with the payee.
  int? _payeePersonId;

  /// Cuts across category/account — any transaction type can carry tags.
  Set<int> _tagIds = {};

  /// Expense only — one expense, several categories, instead of one.
  bool _isSplit = false;
  final List<_SplitEntry> _splitRows = [];

  /// Expense only — one expense, several *accounts*, instead of one (see
  /// GitHub #43). Mutually exclusive with [_isSplit] — combining both is a
  /// 2-D matrix this screen doesn't offer. Creation only: editing an
  /// existing hybrid payment's legs together isn't supported here, since
  /// each leg is its own transaction row, not sub-rows of one — see
  /// `AppDatabase.addHybridPaymentTransaction`.
  bool _isHybridPayment = false;
  final List<_PaymentLegEntry> _hybridLegs = [];

  /// Expense only, paid from a cash account — some of the change received
  /// lands in a different account instead of back in the paying one (e.g.
  /// coins into a separate "Coins" account) — see GitHub #55. Mutually
  /// exclusive with [_isSplit] / [_isHybridPayment], same reasoning as those.
  /// Creation only, same reasoning as [_isHybridPayment].
  bool _hasChange = false;
  int? _changeAccountId;
  final _changeAmountCtrl = AmountKeypadController();

  /// Income/expense only — "this was originally paid in another currency"
  /// (GitHub #85), purely informational: [_amount] stays what actually moved
  /// through the account. Unlike hybrid payment/change, this can be edited
  /// after the fact, so it isn't gated on `!_isEditing`. Mutually exclusive
  /// with hybrid payment and change (same toggle group); coexists with
  /// split, since a split doesn't touch the transaction's own amount/currency.
  bool _hasForeignCurrency = false;
  String? _foreignCurrencyCode;
  final _foreignAmountCtrl = AmountKeypadController();

  /// The receipt path that will be saved — an existing one loaded for
  /// editing, a freshly picked one, or null.
  String? _imagePath;

  /// Set only when [_imagePath] was picked *this session* and not yet saved —
  /// so `dispose()` can clean it up if the screen is left without saving,
  /// rather than leaking a copy nothing will ever reference.
  String? _unsavedPickedPath;

  /// A per-transaction visual marker independent of [_categoryId] — see the
  /// doc on `Transactions.customIcon` for its two encodings. Cuts across
  /// category/account/type, same as [_tagIds]; null means none picked.
  String? _customIcon;

  /// NCT — non-capturable (GitHub #143): frosted wherever it's listed,
  /// captures blocked while it's open. See `lib/core/security/nct.dart`.
  bool _isNct = false;

  /// The mode (a trip) this transaction is in, or would join — see
  /// `Transactions.modeId`. A new one joins whichever mode is ON; an edited
  /// one shows its own (or the ON one, to move it in). [_inMode] is the
  /// "Part of …" switch.
  ModeRow? _mode;
  bool _inMode = false;

  /// The foreign amount was opened by the mode's currency, not by hand —
  /// left empty, the transaction simply has none.
  bool _foreignFromMode = false;

  /// The mode the pickers limit themselves to.
  int? get _pickerModeId => _inMode ? _mode?.id : null;

  /// The mode's people this expense is split with — equal shares, you paid
  /// (see `_splitsWithPeople`). Empty = not split.
  Set<int> _splitWith = {};

  bool get _splitsWithPeople =>
      _splitWith.isNotEmpty &&
      _inMode &&
      _mode?.groupId != null &&
      _type == TxType.expense &&
      !_isEditing &&
      !_isSplitting &&
      !_isHybrid &&
      !_isChange;

  /// Split with one person outside a mode (GitHub #218): you paid the
  /// whole amount, [_theirShareCtrl] of it was [_splitPersonId]'s — your
  /// part posts as the expense, theirs goes to lending under their name.
  /// See [AppDatabase.addExpenseSplitWithPerson].
  bool _splitWithPerson = false;
  int? _splitPersonId;
  final _theirShareCtrl = AmountKeypadController();

  /// Whether "Split with someone" is offered: a new, plain expense out of a
  /// parent-currency account — nothing else already dividing it up (a trip's
  /// split, categories, accounts, change), and no foreign price, since the
  /// lending entry is in the parent currency.
  bool _offersSplitWithPerson(Map<int, AccountRow> accountMap) =>
      _type == TxType.expense &&
      !_isEditing &&
      !_isEditingTemplate &&
      !_inMode &&
      !_isSplitting &&
      !_isHybrid &&
      !_isChange &&
      !_isForeignCurrency &&
      _currencyForAccount(_accountId, accountMap) == null;

  bool _splitsWithPerson(Map<int, AccountRow> accountMap) =>
      _splitWithPerson && _offersSplitWithPerson(accountMap);

  /// True while an existing transaction is being fetched for editing.
  bool _loading = false;

  bool get _isEditing => widget.transactionId != null;

  /// Editing a saved template rather than any transaction (GitHub #205).
  bool get _isEditingTemplate => widget.editTemplateId != null;
  final _templateNameController = TextEditingController();

  /// Split only ever applies to an expense — [_isSplit] can be stale after a
  /// type switch (kept around so toggling back doesn't lose entered rows).
  bool get _isSplitting => _type == TxType.expense && _isSplit;

  /// Hybrid payment only ever applies to a brand-new expense — see the doc
  /// on [_isHybridPayment].
  bool get _isHybrid =>
      _type == TxType.expense && !_isEditing && _isHybridPayment;

  /// Change only ever applies to a brand-new cash expense — see the doc on
  /// [_hasChange]. Re-checks the account's type (not just [_hasChange])
  /// so switching "Paid via" away from a cash account hides the editor
  /// along with the toggle, instead of leaving it stranded on screen —
  /// [_hasChange] itself is left untouched, same reasoning as [_isSplitting]
  /// staying stale-but-harmless across a type switch.
  bool get _isChange =>
      _type == TxType.expense &&
      !_isEditing &&
      _hasChange &&
      ref.read(accountMapProvider)[_accountId]?.type == AccountType.cash;

  Money get _changeAmount => _changeAmountCtrl.amount;

  /// Foreign currency only ever applies to an income or expense — a transfer
  /// moves money between the user's own accounts, with nothing "paid" in
  /// another currency.
  bool get _isForeignCurrency =>
      (_type == TxType.income || _type == TxType.expense) &&
      _hasForeignCurrency;

  Money get _foreignAmount => _foreignAmountCtrl.amount;

  /// The custom keypad and the system keyboard must never both be up — they'd
  /// fight over the same strip of screen and hide whatever the user just
  /// typed. Every money field on this screen (main amount, split rows,
  /// hybrid legs, foreign, change) now shares the same in-app keypad instead
  /// of the OS keyboard (see GitHub #135), so the only real `TextField`s left
  /// here is Note (Payee is picked in its own sheet) — the keypad only hides
  /// while it has focus.
  bool get _textFieldFocused => _noteFocus.hasFocus;

  /// The user tucked the keypad away with its Done button to see more of the
  /// form. Tapping any amount (see [_activateAmountCtrl]) brings it back.
  bool _keypadHidden = false;

  /// Laid out for a PC (see [DesktopLayout]) as of the last build: the
  /// keyboard types the amount, and the on-screen keypad stays hidden.
  bool _desktop = false;

  /// A PC's keyboard does what the keypad does — digits and `.` into the
  /// amount being edited, Backspace — plus Enter to save and Esc to close.
  /// Not while Note has the keyboard, nor under a picker opened over this.
  bool _onHardwareKey(KeyEvent event) {
    if (!_desktop || !mounted || event is KeyUpEvent || _textFieldFocused) {
      return false;
    }
    if (ModalRoute.of(context)?.isCurrent != true) return false;
    final key = event.logicalKey;
    final char = event.character;
    if (char != null && RegExp(r'^[0-9.]$').hasMatch(char)) {
      _onKey(char);
      return true;
    }
    // Calculator keys (GitHub #257), as a PC keyboard types them.
    final op = switch (char) {
      '+' => AmountBuffer.plus,
      '-' => AmountBuffer.minus,
      '*' || 'x' || 'X' => AmountBuffer.times,
      '/' => AmountBuffer.divide,
      _ => null,
    };
    if (op != null) {
      _onKey(op);
      return true;
    }
    if (key == LogicalKeyboardKey.backspace) {
      _onBackspace();
      return true;
    }
    if (event is KeyRepeatEvent) return false;
    if (key == LogicalKeyboardKey.enter ||
        key == LogicalKeyboardKey.numpadEnter) {
      _save();
      return true;
    }
    if (key == LogicalKeyboardKey.escape) {
      Navigator.of(context).maybePop();
      return true;
    }
    return false;
  }

  @override
  void initState() {
    super.initState();
    HardwareKeyboard.instance.addHandler(_onHardwareKey);
    _activeAmountCtrl = _mainAmountCtrl;
    // Only expense/income/transfer are ever meaningful here — anything else
    // (or nothing) falls back to the screen's own default.
    final initial = widget.initialType;
    _type =
        (!_isEditing &&
            (initial == TxType.expense ||
                initial == TxType.income ||
                initial == TxType.transfer))
        ? initial!
        : TxType.expense;
    _noteFocus.addListener(_onFieldFocusChanged);
    _noteController.addListener(_onNoteChanged);
    if (_isEditing) {
      _loading = true;
      WidgetsBinding.instance.addPostFrameCallback((_) => _loadForEdit());
    } else if (widget.duplicateFromId != null) {
      _loading = true;
      WidgetsBinding.instance.addPostFrameCallback((_) async {
        await _loadForDuplicate();
        await _seedMode();
      });
    } else if (_isEditingTemplate) {
      // The template keeps its own mode; nothing here joins one.
      _loading = true;
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => _loadForTemplate(widget.editTemplateId!),
      );
    } else if (widget.templateId != null) {
      _loading = true;
      WidgetsBinding.instance.addPostFrameCallback((_) async {
        await _loadForTemplate(widget.templateId!);
        await _seedMode();
      });
    } else {
      if (widget.initialPayee != null) {
        _payeeController.text = widget.initialPayee!;
      }
      if (widget.initialNote != null) {
        _noteController.text = widget.initialNote!;
      }
      if (widget.initialAmount != null) {
        _mainAmountCtrl.setAmount(widget.initialAmount!);
      }
      if (widget.initialDate != null) {
        _date = combineDateAndTime(widget.initialDate!, TimeOfDay.now());
        _dateChosen = true;
      }
      _accountId = widget.initialAccountId;
      if (_type != TxType.transfer) _categoryId = widget.initialCategoryId;
      if (_type == TxType.transfer) _toAccountId = widget.initialToAccountId;
      // Pre-select the default account (GitHub #226), else the last-used
      // one, on a brand-new transaction once the one-shot query resolves.
      // Still freely changeable via "Paid via", and the guard on
      // `_accountId` below means it never overwrites a selection the user
      // already made while this was loading.
      _seedAccount();
      _seedStartingTags();
      // Paying a planned cost joins that cost's mode, ON or not.
      if (widget.plannedCostId != null) {
        _loadPlannedCost();
      } else {
        _seedMode();
      }
    }
  }

  /// Fills in the planned cost being paid.
  Future<void> _loadPlannedCost() async {
    final db = ref.read(dbProvider);
    final cost = await (db.select(
      db.modePlannedCosts,
    )..where((c) => c.id.equals(widget.plannedCostId!))).getSingleOrNull();
    if (!mounted || cost == null) return;
    setState(() {
      _type = TxType.expense;
      _mainAmountCtrl.setAmount(cost.amount);
      _categoryId = cost.categoryId ?? _categoryId;
      if (_noteController.text.isEmpty) _noteController.text = cost.name;
    });
    await _seedMode(modeId: cost.modeId);
  }

  /// Over one of the mode's limits? Ask first — going over is the person's
  /// call, so this never refuses on its own.
  Future<bool> _withinModeLimits(Money amount) async {
    final mode = _mode;
    if (!_inMode ||
        mode == null ||
        _type != TxType.expense ||
        !amount.isPositive) {
      return true;
    }
    // A split counts only your own share as spent.
    final mine = _splitsWithPeople
        ? Money(amount.paise ~/ (_splitWith.length + 1))
        : amount;
    final warnings = await ref
        .read(dbProvider)
        .modeLimitWarnings(
          modeId: mode.id,
          amount: mine,
          categoryId: _isSplitting ? null : _categoryId,
          accountId: _isHybrid ? null : _accountId,
          date: _date,
          excludeTxId: widget.transactionId,
          plannedCostId: widget.plannedCostId,
        );
    if (warnings.isEmpty || !mounted) return true;
    final go = await showAppDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(tr('Over {0}’s limits', [mode.name])),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final w in warnings)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Text('• $w'),
              ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Tr('Change'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Tr('Save anyway'),
          ),
        ],
      ),
    );
    return go == true;
  }

  /// A new transaction joins the mode that's ON: its auto-tags come
  /// pre-picked, a limited mode starts on one of its accounts and, abroad,
  /// its currency opens the foreign amount.
  Future<void> _seedMode({int? modeId}) async {
    final db = ref.read(dbProvider);
    final id = modeId ?? await db.activeModeId();
    if (id == null) return;
    final mode = await db.modeById(id);
    final autoTags = await db.modeTagIds(id);
    final allowed = await db.modeAccountIds(id);
    if (!mounted || mode == null) return;
    setState(() {
      _mode = mode;
      _inMode = true;
      _tagIds = {..._tagIds, ...autoTags};
      // An account the person came from (an account page's Transfer out)
      // is their pick — the mode doesn't swap it.
      if (widget.initialAccountId == null &&
          allowed.isNotEmpty &&
          (_accountId == null || !allowed.contains(_accountId))) {
        _accountId = allowed.first;
      }
      final code = mode.currencyCode;
      if (code != null &&
          code != MoneyFormat.currency.code &&
          !_hasForeignCurrency) {
        _hasForeignCurrency = true;
        _foreignFromMode = true;
        _foreignCurrencyCode = code;
      }
    });
  }

  /// An edited transaction shows its own mode — or, when it's in none, the
  /// one that's ON, so it can be moved in.
  Future<void> _loadEditMode(int? modeId) async {
    final db = ref.read(dbProvider);
    final id = modeId ?? await db.activeModeId();
    if (id == null) return;
    final mode = await db.modeById(id);
    if (!mounted || mode == null) return;
    setState(() {
      _mode = mode;
      _inMode = modeId != null;
    });
  }

  /// "Add to new transactions" tags (GitHub #217) come pre-picked on a
  /// brand-new one — never on an edit, a copy or a template, which bring
  /// their own. Added to, so a mode's auto-tags landing first stay.
  Future<void> _seedStartingTags() async {
    final starting = await ref.read(dbProvider).startingTagIds();
    if (!mounted || starting.isEmpty) return;
    setState(() => _tagIds = {..._tagIds, ...starting});
  }

  Future<void> _seedAccount() async {
    final db = ref.read(dbProvider);
    var id = await db.defaultEntryAccountId();
    if (id == null) {
      final txs = await db.watchTransactions(limit: 1).first;
      if (txs.isNotEmpty) id = txs.first.accountId;
    }
    if (!mounted || _accountId != null || id == null) return;
    // A transfer can't leave from the account it's going to.
    if (id == _toAccountId) return;
    setState(() => _accountId = id);
  }

  void _onFieldFocusChanged() => setState(() {});

  static void _deleteQuietly(String path) {
    StoredImages.delete(path).ignore();
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_onHardwareKey);
    _noteController.dispose();
    _templateNameController.dispose();
    _noteFocus.dispose();
    _payeeController.dispose();
    for (final row in _splitRows) {
      row.dispose();
    }
    for (final leg in _hybridLegs) {
      leg.dispose();
    }
    _mainAmountCtrl.dispose();
    _changeAmountCtrl.dispose();
    _foreignAmountCtrl.dispose();
    _theirShareCtrl.dispose();
    // Best-effort: leaving without saving shouldn't leak the copy made on
    // pick. Fire-and-forget — nothing in this widget survives to await it.
    if (_unsavedPickedPath != null) _deleteQuietly(_unsavedPickedPath!);
    super.dispose();
  }

  /// Fetch the row being edited and prefill every field from it.
  Future<void> _loadForEdit() async {
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);

    final db = ref.read(dbProvider);
    final row = await db.transactionById(widget.transactionId!);
    final tagIds = await db.tagIdsForTransaction(widget.transactionId!);
    final splits = await db.splitsForTransaction(widget.transactionId!);
    if (!mounted) return;

    if (row == null) {
      navigator.pop();
      messenger.showSnackBar(
        const SnackBar(content: Tr('Transaction not found')),
      );
      return;
    }

    // This screen only offers Expense / Income / Transfer. A person movement
    // has no segment, and `SegmentedButton` asserts that its selected value is
    // one of its segments — assigning it here would crash the screen. A
    // repayment marked to count as income reads as ordinary `TxType.income`,
    // so it needs its own check — see `isPersonLinkedTransaction`.
    final isPersonLinked =
        row.type.isPersonMovement ||
        (row.type.isIncomeOrExpense &&
            await db.isPersonLinkedTransaction(row.id));
    if (!mounted) return;
    if (isPersonLinked) {
      navigator.pop();
      messenger.showSnackBar(
        const SnackBar(content: Tr('Edit this from the person\'s page.')),
      );
      return;
    }

    setState(() {
      _type = row.type;
      _mainAmountCtrl.setAmount(row.amount);
      _accountId = row.accountId;
      _toAccountId = row.toAccountId;
      _categoryId = row.categoryId;
      _categoryFromNote = false;
      _date = row.date;
      _dateChosen = true;
      _noteController.text = row.note ?? '';
      _payeeController.text = row.payee ?? '';
      _payeePersonId = row.type.isIncomeOrExpense ? row.personId : null;
      _tagIds = tagIds.toSet();
      _imagePath = row.imagePath;
      _customIcon = row.customIcon;
      _isNct = row.isNct;
      _isSplit = splits.isNotEmpty;
      for (final s in splits) {
        _splitRows.add(_SplitEntry(categoryId: s.categoryId, amount: s.amount));
      }
      _hasForeignCurrency = row.foreignAmount != null;
      _foreignCurrencyCode = row.foreignCurrencyCode;
      if (row.foreignAmount != null) {
        _foreignAmountCtrl.setAmount(row.foreignAmount!);
      }
      _loading = false;
    });
    await _loadEditMode(row.modeId);
  }

  /// Fetch the transaction being duplicated and prefill every field from it,
  /// same as [_loadForEdit] — except [_date] resets to today instead of
  /// copying the source's (unless [AddTransactionScreen.duplicateKeepsDate]),
  /// and the receipt (if any) is never carried over.
  /// [widget.transactionId] stays null throughout, so `_save` inserts a new
  /// row instead of updating the source.
  Future<void> _loadForDuplicate() async {
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);

    final db = ref.read(dbProvider);
    final sourceId = widget.duplicateFromId!;
    final row = await db.transactionById(sourceId);
    final tagIds = await db.tagIdsForTransaction(sourceId);
    final splits = await db.splitsForTransaction(sourceId);
    if (!mounted) return;

    if (row == null) {
      navigator.pop();
      messenger.showSnackBar(
        const SnackBar(content: Tr('Transaction not found')),
      );
      return;
    }

    // Same restriction as `_loadForEdit`: this screen has no shape for a
    // person movement (or a repayment counted as income), so there is
    // nothing sensible to prefill it into.
    final isPersonLinked =
        row.type.isPersonMovement ||
        (row.type.isIncomeOrExpense &&
            await db.isPersonLinkedTransaction(row.id));
    if (!mounted) return;
    if (isPersonLinked) {
      navigator.pop();
      messenger.showSnackBar(
        const SnackBar(content: Tr("This can't be duplicated from here.")),
      );
      return;
    }

    setState(() {
      _type = row.type;
      _mainAmountCtrl.setAmount(row.amount);
      _accountId = row.accountId;
      _toAccountId = row.toAccountId;
      _categoryId = row.categoryId;
      _categoryFromNote = false;
      _noteController.text = row.note ?? '';
      _payeeController.text = row.payee ?? '';
      _payeePersonId = row.type.isIncomeOrExpense ? row.personId : null;
      _tagIds = tagIds.toSet();
      _customIcon = row.customIcon;
      _isNct = row.isNct;
      _isSplit = splits.isNotEmpty;
      for (final s in splits) {
        _splitRows.add(_SplitEntry(categoryId: s.categoryId, amount: s.amount));
      }
      _hasForeignCurrency = row.foreignAmount != null;
      _foreignCurrencyCode = row.foreignCurrencyCode;
      if (row.foreignAmount != null) {
        _foreignAmountCtrl.setAmount(row.foreignAmount!);
      }
      if (widget.duplicateKeepsDate) {
        _date = row.date;
        _dateChosen = true;
      }
      _loading = false;
    });
  }

  /// Fetch the saved template and prefill every field it carries — same
  /// shape as [_loadForDuplicate], minus splits and foreign currency, which
  /// no [TransactionTemplateRow] stores (see its own doc comment).
  /// [widget.transactionId] stays null throughout, so `_save` inserts a new
  /// row rather than touching anything.
  Future<void> _loadForTemplate(int templateId) async {
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);

    final db = ref.read(dbProvider);
    final row = await db.transactionTemplateById(templateId);
    if (!mounted) return;

    if (row == null) {
      navigator.pop();
      messenger.showSnackBar(
        const SnackBar(content: Tr('Template not found')),
      );
      return;
    }

    final tagIds = await db.tagIdsForTemplate(templateId);
    if (!mounted) return;

    setState(() {
      _type = row.type;
      _mainAmountCtrl.setAmount(row.amount);
      _accountId = row.accountId;
      _toAccountId = row.toAccountId;
      _categoryId = row.categoryId;
      _categoryFromNote = false;
      _noteController.text = row.note ?? '';
      _payeeController.text = row.payee ?? '';
      _tagIds = tagIds.toSet();
      if (_isEditingTemplate) _templateNameController.text = row.name;
      _loading = false;
    });
  }

  /// Save for [_isEditingTemplate]: rewrites the template, no transaction.
  Future<void> _saveTemplate() async {
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    final accountId = _accountId;
    if (accountId == null) {
      messenger.showSnackBar(const SnackBar(content: Tr('Select an account')));
      return;
    }
    try {
      await ref
          .read(dbProvider)
          .updateTransactionTemplate(
            id: widget.editTemplateId!,
            name: _templateNameController.text,
            type: _type,
            amount: _amount,
            accountId: accountId,
            toAccountId: _toAccountId,
            categoryId: _categoryId,
            note: _noteController.text,
            payee: _payeeController.text,
            tagIds: _tagIds,
          );
    } on ArgumentError catch (e) {
      messenger.showSnackBar(
        SnackBar(
          content: Text(e.message?.toString() ?? tr("Couldn't save template")),
        ),
      );
      return;
    }
    if (!mounted) return;
    navigator.pop();
    messenger.showSnackBar(const SnackBar(content: Tr('Template updated')));
  }

  /// [_buildPickers] for [_isEditingTemplate]: only what a template stores.
  List<Widget> _templatePickers(
    Map<int, AccountRow> accountMap,
    Map<int, CategoryRow> categoryMap,
  ) {
    final theme = Theme.of(context);
    final cat = categoryMap[_categoryId];
    final parent = cat?.parentId == null ? null : categoryMap[cat!.parentId];
    return [
      AppCard(
        margin: EdgeInsets.zero,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: TextField(
            key: const Key('templateNameField'),
            controller: _templateNameController,
            maxLength: 60,
            textCapitalization: TextCapitalization.sentences,
            decoration: InputDecoration(
              labelText: tr('Template name'),
              border: InputBorder.none,
              counterText: '',
              icon: AppIcon(
                Icons.bookmark_outline_rounded,
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
        ),
      ),
      const SizedBox(height: 12),
      _pickerTile(
        icon: AppIcons.resolve(_type == TxType.transfer ? 'bank' : 'wallet'),
        label: switch (_type) {
          TxType.transfer => tr('From account'),
          TxType.income => tr('Deposit to'),
          _ => tr('Paid via'),
        },
        value: accountMap[_accountId]?.name ?? tr('Select account'),
        selected: _accountId != null,
        onTap: () => _pickAccount(isFrom: true),
      ),
      const SizedBox(height: 12),
      if (_type == TxType.transfer)
        _pickerTile(
          icon: AppIcons.resolve('transfer'),
          label: tr('To account'),
          value: accountMap[_toAccountId]?.name ?? tr('Select account'),
          selected: _toAccountId != null,
          onTap: () => _pickAccount(isFrom: false),
        )
      else ...[
        _pickerTile(
          icon: AppIcons.resolve(cat?.iconKey ?? 'other'),
          iconKey: cat?.iconKey,
          label: _categoryFromNote
              ? tr('Category · from your note')
              : tr('Category'),
          value: cat == null
              ? tr('Select category')
              : parent == null
              ? cat.name
              : '${parent.name} › ${cat.name}',
          selected: _categoryId != null,
          onTap: _pickCategory,
        ),
        const SizedBox(height: 12),
        _payeeCard(),
      ],
      const SizedBox(height: 12),
      _noteCard(),
    ];
  }

  /// The live main amount. Tolerates a trailing dot while the user is
  /// mid-type.
  Money get _amount => _mainAmountCtrl.amount;

  // ── Keypad ────────────────────────────────────────────────────────────────

  /// Makes [ctrl] the shared keypad's target and brings the keypad back if
  /// Note/Payee had stolen focus — every amount field's display box calls
  /// this on tap.
  void _activateAmountCtrl(AmountKeypadController ctrl) {
    FocusScope.of(context).unfocus();
    setState(() {
      _activeAmountCtrl = ctrl;
      _keypadHidden = false;
    });
  }

  void _onKey(String k) => setState(() {
    _activeAmountCtrl.applyKey(k);
    _afterAmountTyped();
  });

  void _onBackspace() => setState(() {
    _activeAmountCtrl.applyBackspace();
    _afterAmountTyped();
  });

  /// The sum being typed into whichever amount the keypad is on —
  /// `120 + 45 = 165` — beside the keypad (calculator keys, GitHub #257).
  /// Nothing while it's a single number.
  Widget _sumLine(ThemeData theme) {
    final ctrl = _activeAmountCtrl;
    if (!ctrl.isSum) return const SizedBox.shrink();
    final result = ctrl.text;
    return Padding(
      padding: const EdgeInsets.only(left: 4),
      child: Text(
        '${AmountBuffer.spaced(ctrl.expression)}  =  '
        '${result.isEmpty ? '—' : result}',
        key: const Key('keypadSum'),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: theme.textTheme.bodyMedium?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
          fontFeatures: kTabularFigures,
        ),
      ),
    );
  }

  void _afterAmountTyped() {
    if (identical(_activeAmountCtrl, _foreignAmountCtrl)) {
      _fillAmountFromForeign();
    } else if (identical(_activeAmountCtrl, _mainAmountCtrl)) {
      _amountFromRate = false;
    }
  }

  /// Whether the main amount was last written by [_fillAmountFromForeign]
  /// rather than typed — only then may clearing the foreign amount clear it.
  bool _amountFromRate = false;

  /// The latest Settings › Currencies rate for the picked foreign currency,
  /// or null when none has been saved (or rates haven't loaded yet).
  int? get _foreignRate {
    final code = _foreignCurrencyCode;
    if (code == null) return null;
    for (final r in ref.read(currencyRatesProvider).valueOrNull ?? const []) {
      if (r.currencyCode == code) return r.rateToBaseMicros;
    }
    return null;
  }

  /// With a saved rate, the foreign amount fills in the main amount, as it's
  /// typed and when its currency changes (GitHub #195 — the rate saved in
  /// Settings was never used here, so the amount kept whatever was typed).
  /// Typing the main amount afterwards still wins: what the card was really
  /// charged is the truth, and the line under the editor shows the rate
  /// that implies.
  void _fillAmountFromForeign() {
    if (!_isForeignCurrency) return;
    final rate = _foreignRate;
    if (rate == null) return;
    final foreign = _foreignAmount;
    if (foreign.isPositive) {
      _mainAmountCtrl.setAmount(convertUsingRate(foreign, rate));
      _amountFromRate = true;
    } else if (_amountFromRate) {
      _mainAmountCtrl.text = '';
    }
  }

  // ── Pickers ───────────────────────────────────────────────────────────────

  Future<void> _pickAccount({required bool isFrom}) async {
    final forTo = _type == TxType.transfer && !isFrom;
    final selected = await showAppSheet<int>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => _AccountPickerSheet(
        title: forTo
            ? tr('To account')
            : (_type == TxType.transfer ? tr('From account') : tr('Account')),
        excludeId: forTo ? _accountId : null,
        // A mode's account limit is about what it pays with — a transfer
        // can still land anywhere.
        modeId: forTo ? null : _pickerModeId,
        // A goal isn't a spendable account — it's only funded or drawn down
        // by a transfer — unless its "Show in Money in / out" is on (#173).
        excludeGoals: _type != TxType.transfer,
        moneyInOut: _type.isIncomeOrExpense,
      ),
    );
    if (selected == null || !mounted) return;
    _selectAccount(selected, forTo: forTo);
  }

  /// What picking an account does, from the strip or the sheet: a transfer
  /// can't land where it leaves from.
  void _selectAccount(int id, {required bool forTo}) {
    setState(() {
      if (forTo) {
        _toAccountId = id;
      } else {
        _accountId = id;
        if (_toAccountId == id) _toAccountId = null;
      }
    });
  }

  Future<void> _pickCategory() async {
    final kind = _type == TxType.income
        ? CategoryKind.income
        : CategoryKind.expense;
    final current = ref.read(categoryMapProvider)[_categoryId];
    final selected = await showAppSheet<int>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => _CategoryPickerSheet(
        kind: kind,
        envelopeAccountId: _envelopeAccountId,
        modeId: _pickerModeId,
        // Money in can be a refund to a spending category (GitHub #201).
        startAsRefund:
            kind == CategoryKind.income &&
            current?.kind == CategoryKind.expense,
      ),
    );
    if (selected == null || !mounted) return;
    setState(() {
      _categoryId = selected;
      _categoryFromNote = false;
    });
  }

  void _onNoteChanged() {
    final text = _noteController.text;
    if (text == _noteSeen) return; // only the cursor moved
    _noteSeen = text;
    _categoryFromWhatNoteSays();
  }

  /// Fills in the category from the Note on a new entry, while nobody has
  /// picked one — see [_categoryFromNote] and [categoryForNote].
  void _categoryFromWhatNoteSays() {
    if (_isEditing || _isSplitting || !mounted) return;
    if (_categoryId != null && !_categoryFromNote) return;
    final match = categoryForNote(
      _noteController.text,
      type: _type,
      keywords: ref.read(entryKeywordsProvider),
      history: ref.read(noteHistoryProvider),
      categories: ref.read(categoryMapProvider),
      modeId: _pickerModeId,
    );
    if (match == _categoryId) return;
    setState(() {
      _categoryId = match;
      _categoryFromNote = match != null;
    });
  }

  /// The currency [accountId] actually posts in — null for the parent
  /// currency, same "null means parent" convention as
  /// [AccountRow.currencyCode] itself. A debit/UPI instrument has no
  /// currency of its own (see `tables.dart`'s doc on `Accounts.currencyCode`)
  /// so this follows [AccountRow.linkedAccountId] once to the account that
  /// actually holds the money.
  Currency? _currencyForAccount(
    int? accountId,
    Map<int, AccountRow> accountMap,
  ) {
    final account = accountMap[accountId];
    if (account == null) return null;
    final code = account.linkedAccountId == null
        ? account.currencyCode
        : accountMap[account.linkedAccountId]?.currencyCode;
    return code == null ? null : currencyForCode(code);
  }

  /// An informational "≈ X received" line for a transfer between two
  /// accounts that don't share a currency — read-only, purely a preview of
  /// what `AppDatabase.addTransaction` will itself compute and store as
  /// `toAmount` at save time (see its `_resolveTxCurrency`/cross-currency
  /// logic), using whatever rate is current right now. `null` whenever
  /// there's nothing to preview: not a transfer, no destination picked yet,
  /// both legs share a currency, the amount is still zero, or a needed rate
  /// hasn't loaded/been entered yet — the save button itself is the one
  /// source of truth for whether posting will actually succeed.
  Widget? _crossCurrencyTransferPreview(Map<int, AccountRow> accountMap) {
    if (_type != TxType.transfer || _toAccountId == null) return null;
    final sourceCurrency = _currencyForAccount(_accountId, accountMap);
    final destCurrency = _currencyForAccount(_toAccountId, accountMap);
    if (sourceCurrency?.code == destCurrency?.code) return null;

    final amount = _amount;
    if (!amount.isPositive) return null;

    final rates = ref.watch(currencyRatesProvider).valueOrNull;
    if (rates == null) return null;
    final rateFor = {for (final r in rates) r.currencyCode: r.rateToBaseMicros};

    Money sourceBase;
    if (sourceCurrency == null) {
      sourceBase = amount;
    } else {
      final rate = rateFor[sourceCurrency.code];
      if (rate == null) return null;
      sourceBase = convertUsingRate(amount, rate);
    }

    Money destAmount;
    if (destCurrency == null) {
      destAmount = sourceBase;
    } else {
      final rate = rateFor[destCurrency.code];
      if (rate == null) return null;
      destAmount = Money((sourceBase.paise * currencyRateScale) ~/ rate);
    }

    final theme = Theme.of(context);
    final formatted = destCurrency == null
        ? MoneyFormat.symbol(destAmount)
        : MoneyFormat.symbolIn(destAmount, destCurrency);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: Text(
        tr('≈ {0} received, at today\'s rate', [formatted]),
        style: theme.textTheme.bodySmall?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
        ),
      ),
    );
  }

  /// A small note when this expense/transfer would take its source account
  /// below the floor set on [AccountRow.minimumBalance] — purely
  /// informational, never blocks Save (see the doc on that column). Creation
  /// only: an existing transaction's amount has already been applied to
  /// [AccountRow.currentBalance] once, so re-subtracting it here would
  /// double-count and could warn (or fail to warn) wrongly.
  Widget? _minimumBalanceWarning(Map<int, AccountRow> accountMap) {
    if (_isEditing) return null;
    if (_type != TxType.expense && _type != TxType.transfer) return null;
    final account = accountMap[_accountId];
    final minimumBalance = account?.minimumBalance;
    if (account == null || minimumBalance == null) return null;
    final amount = _amount;
    if (!amount.isPositive) return null;

    final projected = account.currentBalance - amount;
    if (!(projected < minimumBalance)) return null;

    final theme = Theme.of(context);
    final currency = _currencyForAccount(_accountId, accountMap);
    final formattedMin = currency == null
        ? MoneyFormat.symbol(minimumBalance)
        : MoneyFormat.symbolIn(minimumBalance, currency);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          AppIcon(
            Icons.warning_amber_rounded,
            size: 16,
            color: theme.colorScheme.error,
          ),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              tr('This takes {0} below your minimum balance of '
              '{1}.', [account.name, formattedMin]),
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.error,
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// "Locked until …" when a new entry takes money out of a goal that's
  /// still locked — a deposit before its maturity. Only a warning: it's the
  /// person's money.
  Widget? _lockedGoalWarning(Map<int, AccountRow> accountMap) {
    if (_isEditing) return null;
    if (_type != TxType.expense && _type != TxType.transfer) return null;
    final account = accountMap[_accountId];
    if (account == null || account.type != AccountType.goal) return null;
    final lock = ref.watch(goalDetailProvider(account.id)).valueOrNull?.lockUntil;
    if (lock == null || !lock.isAfter(DateTime.now())) return null;
    final theme = Theme.of(context);
    return Padding(
      key: const Key('lockedGoalWarning'),
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          AppIcon(
            Icons.lock_clock_outlined,
            size: 16,
            color: theme.colorScheme.error,
          ),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              tr('{0} is locked until {1} — taking money out early may cost '
                  'interest.', [
                account.name,
                DateFormat('d MMM yyyy').format(lock),
              ]),
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.error,
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// Non-null only for an expense on an Envelope Mode account — the signal
  /// [_CategoryPickerSheet] uses to show each category's remaining balance
  /// inline instead of just its name.
  int? get _envelopeAccountId {
    if (_type != TxType.expense || _accountId == null) return null;
    final account = ref.read(accountMapProvider)[_accountId];
    return (account?.envelopeMode ?? false) ? _accountId : null;
  }

  /// The date and the time together, in one sheet (GitHub #124: picking
  /// one never resets the other). "Now" hands the entry back to the clock.
  Future<void> _pickWhen() async {
    final picked = await showAppSheet<({DateTime at, bool now})>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (_) => WhenSheet(
        initial: _when,
        isNow: !_dateChosen,
        lastUsed: ref.read(lastEntryDayProvider),
      ),
    );
    if (picked == null || !mounted) return;
    setState(() {
      _dateChosen = !picked.now;
      _date = picked.at;
    });
  }

  // ── Custom icon / emoji ──────────────────────────────────────────────────

  /// AppBar shortcut, next to the tags button — filled with the picked
  /// icon/emoji once one is set. Tapping when empty opens the source choice
  /// sheet directly; tapping when set opens a small preview sheet with
  /// change/remove, same shape as [_receiptAction]/[_openReceiptSheet].
  Widget _customIconAction(ThemeData theme) {
    final value = _customIcon;
    return IconButton(
      icon: value == null
          ? AppIcon(
              Icons.emoji_emotions_outlined,
              color: theme.colorScheme.onSurfaceVariant,
            )
          : CustomIconBadge(value: value, size: 26),
      tooltip: value == null ? tr('Add an icon or emoji') : tr('Icon set'),
      onPressed: value == null ? _pickCustomIcon : _openCustomIconSheet,
    );
  }

  Future<void> _pickCustomIcon() async {
    final choice = await showAppSheet<_CustomIconSource>(
      context: context,
      showDragHandle: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      builder: (sheetContext) => SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            AppListTile(
              leading: const AppIcon(Icons.grid_view_rounded),
              title: const Tr('Exo icons'),
              subtitle: const Tr('Hundreds of icons, iOS-style ones and brand logos'),
              onTap: () =>
                  Navigator.of(sheetContext).pop(_CustomIconSource.library),
            ),
            AppListTile(
              leading: const AppIcon(Icons.emoji_emotions_outlined),
              title: const Tr('Emoji'),
              subtitle: const Tr('Type one with your keyboard\'s emoji key'),
              onTap: () =>
                  Navigator.of(sheetContext).pop(_CustomIconSource.emoji),
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
    if (choice == null || !mounted) return;
    if (choice == _CustomIconSource.library) {
      final key = await showIconPickerSheet(
        context,
        selected: _customIcon == null
            ? null
            : CustomIconBadge.iconKeyOf(_customIcon!),
        allowLogos: true,
      );
      if (key == null || !mounted) return;
      setState(() => _customIcon = CustomIconBadge.encodeIconKey(key));
    } else {
      final emoji = await _pickEmoji();
      if (emoji == null || emoji.isEmpty || !mounted) return;
      setState(() => _customIcon = emoji);
    }
  }

  Future<String?> _pickEmoji() {
    final current = _customIcon;
    return showEmojiInputSheet(
      context,
      initial: (current != null && !CustomIconBadge.isIconKey(current))
          ? current
          : '',
    );
  }

  Future<void> _openCustomIconSheet() async {
    final value = _customIcon;
    if (value == null) return;
    await showAppSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              CustomIconBadge(value: value, size: 64),
              const SizedBox(height: 16),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () {
                        Navigator.of(sheetContext).pop();
                        _pickCustomIcon();
                      },
                      icon: const AppIcon(Icons.swap_horiz_rounded),
                      label: const Tr('Change'),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: AppColors.expense,
                      ),
                      onPressed: () {
                        Navigator.of(sheetContext).pop();
                        setState(() => _customIcon = null);
                      },
                      icon: const AppIcon(Icons.delete_outline),
                      label: const Tr('Remove'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  // ── Receipt photo ────────────────────────────────────────────────────────

  /// Two ways onto [_pickReceipt]: the camera (needs the `CAMERA` permission,
  /// see PRIVACY.md) or the existing permission-free gallery/file picker.
  Future<void> _showAttachReceiptSheet() async {
    final source = await showAppSheet<_ReceiptSource>(
      context: context,
      showDragHandle: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      builder: (sheetContext) => SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            AppListTile(
              leading: const AppIcon(Icons.photo_camera_outlined),
              title: const Tr('Take photo'),
              onTap: () =>
                  Navigator.of(sheetContext).pop(_ReceiptSource.camera),
            ),
            AppListTile(
              leading: const AppIcon(Icons.photo_library_outlined),
              title: const Tr('Choose from gallery'),
              onTap: () =>
                  Navigator.of(sheetContext).pop(_ReceiptSource.gallery),
            ),
            // GitHub #233: where a receipt photo goes, and that a backup
            // leaves it out unless asked to.
            if (!ref.read(backupIncludesReceiptsProvider))
              Padding(
                padding: const EdgeInsets.fromLTRB(24, 8, 24, 0),
                child: Tr(
                  'Receipt photos are kept inside XPENC on this device. '
                  'Backups leave them out unless "Include receipt photos" '
                  'is on in Backup & Restore.',
                  style: Theme.of(sheetContext).textTheme.bodySmall?.copyWith(
                    color: Theme.of(sheetContext).colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
    if (source == null || !mounted) return;
    await _pickReceipt(source);
  }

  Future<void> _pickReceipt(_ReceiptSource source) async {
    final messenger = ScaffoldMessenger.of(context);
    String? path;
    try {
      path = source == _ReceiptSource.camera
          ? await ReceiptStorage.pickFromCamera()
          : await ReceiptStorage.pickAndStore();
    } catch (_) {
      if (!mounted) return;
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(
          const SnackBar(
            content: Tr(
              "Couldn't open the camera — check its permission in system "
              'settings.',
            ),
          ),
        );
      return;
    }
    if (path == null || !mounted) return;
    // Replacing an already-picked-this-session file before ever saving —
    // that earlier copy is now unreferenced.
    final previous = _unsavedPickedPath;
    setState(() {
      _imagePath = path;
      _unsavedPickedPath = path;
    });
    if (previous != null) _deleteQuietly(previous);
  }

  void _removeReceipt() {
    final previous = _unsavedPickedPath;
    setState(() {
      _imagePath = null;
      _unsavedPickedPath = null;
    });
    if (previous != null) _deleteQuietly(previous);
  }

  /// AppBar shortcut — filled once a receipt is attached. Tapping when empty
  /// opens the camera/gallery choice sheet; tapping when attached opens a
  /// small preview sheet with replace/remove, instead of a card buried in
  /// the field list.
  Widget _receiptAction(ThemeData theme) {
    final attached = _imagePath != null;
    return IconButton(
      icon: AppIcon(
        attached ? Icons.camera_alt_rounded : Icons.camera_alt_outlined,
        color: attached ? theme.colorScheme.primary : null,
      ),
      tooltip: attached ? tr('Receipt attached') : tr('Attach receipt'),
      onPressed: attached ? _openReceiptSheet : _showAttachReceiptSheet,
    );
  }

  Future<void> _openReceiptSheet() async {
    final path = _imagePath;
    if (path == null) return;
    final theme = Theme.of(context);
    await showAppSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(16),
                child: Image(
                  image: StoredImages.provider(path),
                  height: 220,
                  width: double.infinity,
                  fit: BoxFit.cover,
                  errorBuilder: (_, _, _) => Container(
                    height: 220,
                    color: theme.colorScheme.surfaceContainerHighest,
                    child: AppIcon(
                      Icons.broken_image_outlined,
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () {
                        Navigator.of(sheetContext).pop();
                        _showAttachReceiptSheet();
                      },
                      icon: const AppIcon(Icons.swap_horiz_rounded),
                      label: const Tr('Replace'),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: AppColors.expense,
                      ),
                      onPressed: () {
                        Navigator.of(sheetContext).pop();
                        _removeReceipt();
                      },
                      icon: const AppIcon(Icons.delete_outline),
                      label: const Tr('Remove'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  // ── Split expenses ────────────────────────────────────────────────────────

  Future<void> _pickSplitCategory(int index) async {
    final selected = await showAppSheet<int>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => _CategoryPickerSheet(
        kind: CategoryKind.expense,
        envelopeAccountId: _envelopeAccountId,
        modeId: _pickerModeId,
      ),
    );
    if (selected == null || !mounted) return;
    setState(() => _splitRows[index].categoryId = selected);
  }

  Widget _splitToggleTile() {
    final theme = Theme.of(context);
    return AppCard(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: AppSwitchListTile(
        value: _isSplit,
        onChanged: (v) => setState(() {
          _isSplit = v;
          // Splitting by category and by account at once is a 2-D matrix
          // this screen doesn't offer — turning one on turns the other off.
          if (v) {
            _isHybridPayment = false;
            _hasChange = false;
          }
          while (v && _splitRows.length < 2) {
            _splitRows.add(_SplitEntry());
          }
        }),
        secondary: AppIcon(
          Icons.call_split_rounded,
          color: theme.colorScheme.onSurfaceVariant,
        ),
        title: const Tr('Split into categories'),
        subtitle: _isSplit
            ? null
            : const Tr('One payment, more than one category'),
      ),
    );
  }

  // ── Hybrid payment ───────────────────────────────────────────────────────

  Future<void> _pickHybridLegAccount(int index) async {
    final excludeIds = {
      for (var i = 0; i < _hybridLegs.length; i++)
        if (i != index && _hybridLegs[i].accountId != null)
          _hybridLegs[i].accountId!,
    };
    final selected = await showAppSheet<int>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => _AccountPickerSheet(
        title: tr('Account'),
        excludeGoals: true,
        moneyInOut: true,
        excludeIds: excludeIds,
        modeId: _pickerModeId,
      ),
    );
    if (selected == null || !mounted) return;
    setState(() => _hybridLegs[index].accountId = selected);
  }

  /// Merges what used to be two separate toggle cards
  /// (`_splitToggleTile` / the old hybrid-payment switch) into one: tap
  /// either label and the knob between them slides to that side and turns
  /// it on; tap the active side again and it slides back to the neutral
  /// middle — the shared default, and the only state where neither
  /// [_isSplit] nor [_isHybridPayment] is set. Creation-only, same as
  /// [_isHybridPayment] itself — [_splitToggleTile] above is what an
  /// existing transaction being edited gets instead, since there's nothing
  /// to merge it with there.
  Widget _splitModeToggleTile() {
    final theme = Theme.of(context);
    final mode = _isSplit
        ? _SplitMode.categories
        : (_isHybridPayment ? _SplitMode.accounts : null);

    return AppCard(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 14),
        child: Column(
          children: [
            Row(
              children: [
                Expanded(
                  child: _splitModeLabel(
                    theme,
                    tr('Split into categories'),
                    active: mode == _SplitMode.categories,
                    onTap: () => _setSplitMode(_SplitMode.categories),
                  ),
                ),
                _SplitModeKnob(mode: mode),
                Expanded(
                  child: _splitModeLabel(
                    theme,
                    tr('Split into accounts'),
                    active: mode == _SplitMode.accounts,
                    onTap: () => _setSplitMode(_SplitMode.accounts),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              switch (mode) {
                null => tr('One payment — tap either side to split it up'),
                _SplitMode.categories => tr('One payment, more than one category'),
                _SplitMode.accounts =>
                  tr('One purchase, paid from more than one account'),
              },
              textAlign: TextAlign.center,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _splitModeLabel(
    ThemeData theme,
    String text, {
    required bool active,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 4),
        child: Text(
          text,
          textAlign: TextAlign.center,
          style: theme.textTheme.bodyMedium?.copyWith(
            fontWeight: active ? FontWeight.w700 : FontWeight.w500,
            color: active
                ? theme.colorScheme.primary
                : theme.colorScheme.onSurfaceVariant,
          ),
        ),
      ),
    );
  }

  /// Tapping the side that's already active turns it off (back to the
  /// neutral middle); tapping the other side — or the middle — turns that
  /// side on instead. The on-path for each side keeps exactly the side
  /// effects its old standalone switch had (see the removed
  /// `_hybridToggleTile` / [_splitToggleTile]'s own `onChanged`): split
  /// turns off hybrid and change; hybrid turns off split, change and
  /// foreign currency.
  void _setSplitMode(_SplitMode side) {
    setState(() {
      final currentlyOn = side == _SplitMode.categories
          ? _isSplit
          : _isHybridPayment;
      if (currentlyOn) {
        if (side == _SplitMode.categories) {
          _isSplit = false;
        } else {
          _isHybridPayment = false;
        }
        return;
      }
      if (side == _SplitMode.categories) {
        _isSplit = true;
        _isHybridPayment = false;
        _hasChange = false;
        while (_splitRows.length < 2) {
          _splitRows.add(_SplitEntry());
        }
      } else {
        _isHybridPayment = true;
        _isSplit = false;
        _hasChange = false;
        _hasForeignCurrency = false;
        while (_hybridLegs.length < 2) {
          _hybridLegs.add(_PaymentLegEntry());
        }
      }
    });
  }

  Widget _hybridEditorCard(Map<int, AccountRow> accountMap) {
    final theme = Theme.of(context);
    final sum = _hybridLegs.fold(const Money.zero(), (s, r) => s + r.amount);
    final remaining = _amount - sum;

    return AppCard(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (var i = 0; i < _hybridLegs.length; i++) ...[
              if (i > 0) const SizedBox(height: 10),
              _hybridLegTile(i, accountMap),
            ],
            const SizedBox(height: 6),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: () =>
                    setState(() => _hybridLegs.add(_PaymentLegEntry())),
                icon: const AppIcon(Icons.add_rounded, size: 18),
                label: const Tr('Add account'),
              ),
            ),
            const Divider(height: 20),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Tr(
                  'Remaining',
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
                MoneyText(
                  remaining,
                  signed: true,
                  color: remaining.isZero
                      ? AppColors.income
                      : AppColors.expense,
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _hybridLegTile(int index, Map<int, AccountRow> accountMap) {
    final theme = Theme.of(context);
    final row = _hybridLegs[index];
    final account = accountMap[row.accountId];

    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: () => _pickHybridLegAccount(index),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
            decoration: BoxDecoration(
              border: Border.all(color: theme.colorScheme.outline),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                KeyIcon(
                  account?.iconKey ?? 'cash',
                  size: 18,
                  color: account != null
                      ? Color(account.colorValue)
                      : theme.colorScheme.onSurfaceVariant,
                ),
                const SizedBox(width: 6),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 84),
                  child: Text(
                    account?.name ?? tr('Account'),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodyMedium,
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: AmountKeypadDisplayBox(
            text: row.amountCtrl.expression,
            active: identical(_activeAmountCtrl, row.amountCtrl),
            onTap: () => _activateAmountCtrl(row.amountCtrl),
            hintText: '0.00',
            isDense: true,
          ),
        ),
        IconButton(
          icon: const AppIcon(Icons.close_rounded, size: 18),
          tooltip: tr('Remove'),
          onPressed: _hybridLegs.length <= 1
              ? null
              : () => setState(() {
                  final removed = _hybridLegs.removeAt(index);
                  if (identical(_activeAmountCtrl, removed.amountCtrl)) {
                    _activeAmountCtrl = _mainAmountCtrl;
                  }
                  removed.dispose();
                }),
        ),
      ],
    );
  }

  // ── Change ────────────────────────────────────────────────────────────────

  Future<void> _pickChangeAccount() async {
    final selected = await showAppSheet<int>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => _AccountPickerSheet(
        title: tr('Change to account'),
        excludeId: _accountId,
        onlyTypes: const {AccountType.cash},
      ),
    );
    if (selected == null || !mounted) return;
    setState(() => _changeAccountId = selected);
  }

  Widget _changeToggleTile() {
    final theme = Theme.of(context);
    return AppCard(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: AppSwitchListTile(
        value: _hasChange,
        onChanged: (v) => setState(() {
          _hasChange = v;
          if (v) {
            _isSplit = false;
            _isHybridPayment = false;
            _hasForeignCurrency = false;
          }
        }),
        secondary: AppIcon(
          Icons.currency_exchange_rounded,
          color: theme.colorScheme.onSurfaceVariant,
        ),
        title: const Tr('Change went elsewhere'),
        subtitle: _hasChange
            ? null
            : const Tr('Part of the change lands in another account'),
      ),
    );
  }

  // ── Foreign currency ─────────────────────────────────────────────────────

  Future<void> _pickForeignCurrency() async {
    final picked = await CurrencyPickerSheet.pick(
      context,
      initialCode: _foreignCurrencyCode ?? MoneyFormat.currency.code,
    );
    if (picked == null || !mounted) return;
    setState(() {
      _foreignCurrencyCode = picked.code;
      // Only re-convert an amount the rate wrote — a typed one stays put.
      if (_amountFromRate || !_amount.isPositive) _fillAmountFromForeign();
    });
  }

  /// Whether the 🌐 beside the amount is offered: only to someone who has
  /// another currency to pay in — a rate or a custom currency in Settings ›
  /// Currency — and only for an income or expense out of an account in the
  /// parent currency (one in its own currency is natively foreign already,
  /// so a second annotation on top would be redundant and confusing).
  /// Once foreign currency is on — an edited entry that has one, a trip's
  /// currency — it stays, so there's always a way to turn it off.
  bool _offersForeignCurrency(Map<int, AccountRow> accountMap) {
    if (_isEditingTemplate) return false;
    if (_type != TxType.income && _type != TxType.expense) return false;
    if (_currencyForAccount(_accountId, accountMap) != null) return false;
    if (_hasForeignCurrency) return true;
    final parent = MoneyFormat.currency.code;
    final rates = ref.watch(currencyRatesProvider).valueOrNull ?? const [];
    final custom = ref.watch(customCurrenciesProvider).valueOrNull ?? const [];
    return rates.any((r) => r.currencyCode != parent) ||
        custom.any((c) => c.code != parent);
  }

  /// The 🌐 at the amount's side: turns foreign currency on — its editor
  /// opening just below the amount — and off again.
  Widget _foreignCurrencyButton() {
    final cs = Theme.of(context).colorScheme;
    final on = _hasForeignCurrency;
    return IconButton(
      key: const Key('foreignCurrencyButton'),
      tooltip: on ? tr('Remove foreign currency') : tr('Foreign currency'),
      isSelected: on,
      style: IconButton.styleFrom(
        backgroundColor: on ? cs.secondary.withValues(alpha: 0.14) : null,
      ),
      onPressed: () => setState(() {
        _hasForeignCurrency = !on;
        if (!on) {
          _isHybridPayment = false;
          _hasChange = false;
        }
      }),
      icon: AppIcon(
        Icons.public_rounded,
        size: 22,
        color: on ? cs.secondary : cs.onSurfaceVariant,
      ),
    );
  }

  Widget _foreignCurrencyEditorCard() {
    final theme = Theme.of(context);
    final currency = currencyForCode(_foreignCurrencyCode);
    final foreignAmount = _foreignAmount;
    // Watched so the rates are loaded (and current) by the time a key is
    // typed — [_foreignRate] only reads them.
    ref.watch(currencyRatesProvider);
    final parentCode = MoneyFormat.currency.code;
    final isOtherCurrency =
        _foreignCurrencyCode != null && _foreignCurrencyCode != parentCode;
    final savedRate = isOtherCurrency ? _foreignRate : null;

    // What the two amounts as entered say the rate is.
    final implied = foreignAmount.isPositive && _amount.isPositive
        ? '1 ${currency.code} ≈ '
              '${MoneyFormat.symbol(Money.fromRupees(_amount.rupees / foreignAmount.rupees))}'
        : null;
    final String? rateLine;
    if (savedRate != null) {
      final overridden =
          implied != null &&
          _amount != convertUsingRate(foreignAmount, savedRate);
      rateLine =
          tr('At your saved rate, 1 {0} = '
          '{1} {2}.'
          '{3}', [currency.code, (savedRate / currencyRateScale).toStringAsFixed(4), parentCode, overridden ? tr(' The amount you entered works out to {0}.', [implied]) : '']);
    } else if (isOtherCurrency) {
      rateLine =
          tr('{0}. '
          'Save a {1} rate in Settings › Currencies and the '
          'amount fills in for you.', [implied ?? tr('No {0} rate saved yet', [currency.code]), currency.code]);
    } else {
      rateLine = implied;
    }

    return AppCard(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                InkWell(
                  borderRadius: BorderRadius.circular(12),
                  onTap: _pickForeignCurrency,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 10,
                    ),
                    decoration: BoxDecoration(
                      border: Border.all(color: theme.colorScheme.outline),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          currency.symbol,
                          style: theme.textTheme.bodyMedium?.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(width: 6),
                        Text(currency.code, style: theme.textTheme.bodyMedium),
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: AmountKeypadDisplayBox(
                    text: _foreignAmountCtrl.expression,
                    active: identical(_activeAmountCtrl, _foreignAmountCtrl),
                    onTap: () => _activateAmountCtrl(_foreignAmountCtrl),
                    hintText: '0.00',
                    isDense: true,
                    showPrefix: false,
                  ),
                ),
              ],
            ),
            if (rateLine != null) ...[
              const SizedBox(height: 8),
              Text(
                rateLine,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _changeEditorCard(Map<int, AccountRow> accountMap) {
    final theme = Theme.of(context);
    final account = accountMap[_changeAccountId];

    return AppCard(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            InkWell(
              borderRadius: BorderRadius.circular(12),
              onTap: _pickChangeAccount,
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 10,
                ),
                decoration: BoxDecoration(
                  border: Border.all(color: theme.colorScheme.outline),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    KeyIcon(
                      account?.iconKey ?? 'cash',
                      size: 18,
                      color: account != null
                          ? Color(account.colorValue)
                          : theme.colorScheme.onSurfaceVariant,
                    ),
                    const SizedBox(width: 6),
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 100),
                      child: Text(
                        account?.name ?? tr('Account'),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodyMedium,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: AmountKeypadDisplayBox(
                text: _changeAmountCtrl.expression,
                active: identical(_activeAmountCtrl, _changeAmountCtrl),
                onTap: () => _activateAmountCtrl(_changeAmountCtrl),
                hintText: '0.00',
                isDense: true,
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// Editing an expense saved with "Change went elsewhere": the change is its
  /// own transfer row (see `AppDatabase.addExpenseWithChange`), so instead of
  /// the creation-only toggle, point at that leg — tap to edit it there.
  /// Without this the change just seemed to vanish (GitHub #179). Null for
  /// anything else, a loan payment's principal leg included.
  Widget? _linkedChangeCard(Map<int, AccountRow> accountMap) {
    if (!_isEditing || _type != TxType.expense) return null;
    final legs =
        ref
            .watch(paymentGroupLegsProvider(widget.transactionId!))
            .valueOrNull ??
        const <TransactionRow>[];
    TransactionRow? change;
    for (final l in legs) {
      if (l.id != widget.transactionId &&
          l.type == TxType.transfer &&
          accountMap[l.toAccountId]?.type != AccountType.loan) {
        change = l;
        break;
      }
    }
    if (change == null) return null;
    final theme = Theme.of(context);
    final leg = change;
    return AppCard(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: ListTile(
        onTap: () => context.push('/add?id=${leg.id}'),
        leading: AppIcon(
          Icons.currency_exchange_rounded,
          color: theme.colorScheme.onSurfaceVariant,
        ),
        title: Text(
          tr('Change {0} to '
          '{1}', [MoneyFormat.symbol(leg.amount), accountMap[leg.toAccountId]?.name ?? '—']),
        ),
        subtitle: const Tr('Saved as its own transfer · tap to edit'),
        trailing: AppIcon(
          Icons.chevron_right_rounded,
          color: theme.colorScheme.onSurfaceVariant,
        ),
      ),
    );
  }

  Widget _splitEditorCard(Map<int, CategoryRow> categoryMap) {
    final theme = Theme.of(context);
    final sum = _splitRows.fold(const Money.zero(), (s, r) => s + r.amount);
    final remaining = _amount - sum;

    return AppCard(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (var i = 0; i < _splitRows.length; i++) ...[
              if (i > 0) const SizedBox(height: 10),
              _splitRowTile(i, categoryMap),
            ],
            const SizedBox(height: 6),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: () => setState(() => _splitRows.add(_SplitEntry())),
                icon: const AppIcon(Icons.add_rounded, size: 18),
                label: const Tr('Add category'),
              ),
            ),
            const Divider(height: 20),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Tr(
                  'Remaining',
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
                MoneyText(
                  remaining,
                  signed: true,
                  color: remaining.isZero
                      ? AppColors.income
                      : AppColors.expense,
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _splitRowTile(int index, Map<int, CategoryRow> categoryMap) {
    final theme = Theme.of(context);
    final row = _splitRows[index];
    final cat = categoryMap[row.categoryId];

    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: () => _pickSplitCategory(index),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
            decoration: BoxDecoration(
              border: Border.all(color: theme.colorScheme.outline),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                KeyIcon(
                  cat?.iconKey ?? 'other',
                  size: 18,
                  color: cat != null
                      ? Color(cat.colorValue)
                      : theme.colorScheme.onSurfaceVariant,
                ),
                const SizedBox(width: 6),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 84),
                  child: Text(
                    cat?.name ?? tr('Category'),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodyMedium,
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: AmountKeypadDisplayBox(
            text: row.amountCtrl.expression,
            active: identical(_activeAmountCtrl, row.amountCtrl),
            onTap: () => _activateAmountCtrl(row.amountCtrl),
            hintText: '0.00',
            isDense: true,
          ),
        ),
        IconButton(
          icon: const AppIcon(Icons.close_rounded, size: 18),
          tooltip: tr('Remove'),
          onPressed: _splitRows.length <= 1
              ? null
              : () => setState(() {
                  final removed = _splitRows.removeAt(index);
                  if (identical(_activeAmountCtrl, removed.amountCtrl)) {
                    _activeAmountCtrl = _mainAmountCtrl;
                  }
                  removed.dispose();
                }),
        ),
      ],
    );
  }

  // ── Save ──────────────────────────────────────────────────────────────────

  Future<void> _save() async {
    if (_isEditingTemplate) return _saveTemplate();
    if (!_dateChosen) _date = DateTime.now();
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    final amount = _amount;

    // Zero is a legitimate income/expense (GitHub #87) — a free item, a
    // discount that fully covers the price, a promo month that costs
    // nothing. A transfer of ₹0 has no real meaning, so that stays
    // strictly positive.
    final amountValid =
        (_type == TxType.income || _type == TxType.expense) && !_isHybrid
        ? !amount.isNegative
        : amount.isPositive;
    if (!amountValid) {
      messenger.showSnackBar(
        const SnackBar(content: Tr('Enter a valid amount')),
      );
      return;
    }
    if (!await _withinModeLimits(amount) || !mounted) return;
    if (_isHybrid) {
      if (_hybridLegs.any((r) => r.accountId == null)) {
        messenger.showSnackBar(
          const SnackBar(content: Tr('Choose an account for every leg')),
        );
        return;
      }
      if (_hybridLegs.any((r) => !r.amount.isPositive)) {
        messenger.showSnackBar(
          const SnackBar(
            content: Tr('Every leg needs an amount greater than zero'),
          ),
        );
        return;
      }
      final sum = _hybridLegs.fold(const Money.zero(), (s, r) => s + r.amount);
      if (sum != amount) {
        messenger.showSnackBar(
          SnackBar(
            content: Text(
              sum < amount
                  ? tr('Accounts are short by {0}', [MoneyFormat.symbol(amount - sum)])
                  : tr('Accounts are over by {0}', [MoneyFormat.symbol(sum - amount)]),
            ),
          ),
        );
        return;
      }
      // No category requirement here — an uncategorised split payment is a
      // legitimate choice, same as an ordinary uncategorised expense below.
      try {
        final db = ref.read(dbProvider);
        final note = _noteController.text.trim();
        final payeeText = _payeeController.text.trim();
        final ids = await db.addHybridPaymentTransaction(
          legs: [
            for (final leg in _hybridLegs)
              (accountId: leg.accountId!, amount: leg.amount),
          ],
          categoryId: _categoryId,
          date: _date,
          note: note.isEmpty ? null : note,
          payee: payeeText.isEmpty ? null : payeeText,
          personId: payeeText.isEmpty ? null : _payeePersonId,
          imagePath: _imagePath,
          customIcon: _customIcon,
          isNct: _isNct,
          modeId: _pickerModeId,
        );
        // The receipt (if any) is now referenced by a saved row — no longer
        // an orphan `dispose()` needs to clean up. Tags apply to the anchor
        // leg only, same reasoning as the receipt.
        _unsavedPickedPath = null;
        await db.setTransactionTags(ids.first, _tagIds);
        if (widget.plannedCostId != null) {
          await db.setPlannedCostPaid(widget.plannedCostId!, ids.first);
        }
      } on ArgumentError catch (e) {
        messenger.showSnackBar(
          SnackBar(
            content: Text(
              e.message?.toString() ?? tr('Could not save transaction'),
            ),
          ),
        );
        return;
      }
      _rememberDay();
      navigator.pop();
      messenger.showSnackBar(const SnackBar(content: Tr('Saved')));
      return;
    }
    if (_accountId == null) {
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            _type == TxType.transfer
                ? tr('Choose the account to transfer from')
                : tr('Choose an account'),
          ),
        ),
      );
      return;
    }
    if (_isChange) {
      if (_changeAccountId == null) {
        messenger.showSnackBar(
          const SnackBar(content: Tr('Choose where the change goes')),
        );
        return;
      }
      if (!_changeAmount.isPositive) {
        messenger.showSnackBar(
          const SnackBar(content: Tr('Enter how much change goes there')),
        );
        return;
      }
      // No category requirement here either — see the same note on the
      // hybrid-payment path above.
      try {
        final db = ref.read(dbProvider);
        final note = _noteController.text.trim();
        final payeeText = _payeeController.text.trim();
        final ids = await db.addExpenseWithChange(
          amount: amount,
          accountId: _accountId!,
          categoryId: _categoryId,
          changeAccountId: _changeAccountId!,
          changeAmount: _changeAmount,
          date: _date,
          note: note.isEmpty ? null : note,
          payee: payeeText.isEmpty ? null : payeeText,
          personId: payeeText.isEmpty ? null : _payeePersonId,
          imagePath: _imagePath,
          customIcon: _customIcon,
          modeId: _pickerModeId,
        );
        _unsavedPickedPath = null;
        await db.setTransactionTags(ids.first, _tagIds);
      } on ArgumentError catch (e) {
        messenger.showSnackBar(
          SnackBar(
            content: Text(
              e.message?.toString() ?? tr('Could not save transaction'),
            ),
          ),
        );
        return;
      }
      _rememberDay();
      navigator.pop();
      messenger.showSnackBar(const SnackBar(content: Tr('Saved')));
      return;
    }
    int? envelopeShortfallCategoryId;
    var envelopeShortfall = const Money.zero();
    if (_type == TxType.transfer) {
      if (_toAccountId == null) {
        messenger.showSnackBar(
          const SnackBar(content: Tr('Choose the account to transfer to')),
        );
        return;
      }
      if (_toAccountId == _accountId) {
        messenger.showSnackBar(
          const SnackBar(
            content: Tr('Transfer must be between two different accounts'),
          ),
        );
        return;
      }
      // Only a brand-new transfer — editing one that already resolved its
      // own shortfall would otherwise record a second, duplicate allocation
      // on top of the first.
      if (!_isEditing) {
        envelopeShortfall = envelopeOutflowShortfall(
          ref,
          accountId: _accountId!,
          amount: amount,
        );
        if (envelopeShortfall.isPositive) {
          final picked = await pickEnvelopeShortfallCategory(
            context: context,
            accountId: _accountId!,
            shortfall: envelopeShortfall,
          );
          if (picked == null || !mounted) return;
          envelopeShortfallCategoryId = picked;
        }
      }
    } else if (_isSplitting) {
      if (_splitRows.any((r) => r.categoryId == null)) {
        messenger.showSnackBar(
          const SnackBar(content: Tr('Choose a category for every split')),
        );
        return;
      }
      if (_splitRows.any((r) => !r.amount.isPositive)) {
        messenger.showSnackBar(
          const SnackBar(
            content: Tr('Every split needs an amount greater than zero'),
          ),
        );
        return;
      }
      final sum = _splitRows.fold(const Money.zero(), (s, r) => s + r.amount);
      if (sum != amount) {
        messenger.showSnackBar(
          SnackBar(
            content: Text(
              sum < amount
                  ? tr('Splits are short by {0}', [MoneyFormat.symbol(amount - sum)])
                  : tr('Splits are over by {0}', [MoneyFormat.symbol(sum - amount)]),
            ),
          ),
        );
        return;
      }
    }
    final splitWithPerson = _splitsWithPerson(ref.read(accountMapProvider));
    if (splitWithPerson) {
      final theirs = _theirShareCtrl.amount;
      final problem = _splitPersonId == null
          ? tr('Choose who to split with')
          : !theirs.isPositive
          ? tr('Enter their share')
          : theirs.paise >= amount.paise
          ? tr('Their share must be less than the total')
          : _categoryId == null
          ? tr('Choose a category for your part')
          : null;
      if (problem != null) {
        messenger.showSnackBar(SnackBar(content: Text(problem)));
        return;
      }
    }
    // No `else if (_categoryId == null)` branch here — an ordinary income or
    // expense with no category picked is a legitimate, intentional choice:
    // it just posts uncategorised, same as any transaction whose category
    // was later deleted already renders (see `_categoryValue` on the
    // transaction detail screen).
    // A mode's currency opens the foreign amount ready (see `_seedMode`);
    // left empty, this one simply has none.
    final useForeign =
        _isForeignCurrency && !(_foreignFromMode && !_foreignAmount.isPositive);
    if (useForeign &&
        (_foreignCurrencyCode == null || !_foreignAmount.isPositive)) {
      messenger.showSnackBar(
        const SnackBar(content: Tr('Choose a currency and enter its amount')),
      );
      return;
    }

    final note = _noteController.text.trim();
    final payeeText = _payeeController.text.trim();
    final payee =
        (_type == TxType.expense || _type == TxType.income) &&
            payeeText.isNotEmpty
        ? payeeText
        : null;
    // A split expense has no single category of its own — see
    // AppDatabase.setTransactionSplits.
    final categoryId = (_type == TxType.transfer || _isSplitting)
        ? null
        : _categoryId;
    final foreignCurrencyCode = useForeign ? _foreignCurrencyCode : null;
    final foreignAmount = useForeign ? _foreignAmount : null;
    try {
      final db = ref.read(dbProvider);
      int id;
      if (_isEditing) {
        id = widget.transactionId!;
        await db.updateTransaction(
          id: id,
          type: _type,
          amount: amount,
          accountId: _accountId!,
          toAccountId: _type == TxType.transfer ? _toAccountId : null,
          categoryId: categoryId,
          date: _date,
          note: note.isEmpty ? null : note,
          payee: payee,
          personId: payee == null ? null : _payeePersonId,
          imagePath: _imagePath,
          foreignCurrencyCode: foreignCurrencyCode,
          foreignAmount: foreignAmount,
          customIcon: _customIcon,
          isNct: _isNct,
        );
        if (_mode != null) {
          await db.setTransactionMode(id, _pickerModeId);
        }
      } else if (splitWithPerson) {
        id = (await db.addExpenseSplitWithPerson(
          total: amount,
          theirShare: _theirShareCtrl.amount,
          personId: _splitPersonId!,
          accountId: _accountId!,
          categoryId: categoryId!,
          date: _date,
          note: note.isEmpty ? null : note,
          payee: payee,
          payeePersonId: _payeePersonId,
          imagePath: _imagePath,
          customIcon: _customIcon,
        )).expenseId;
      } else if (_splitsWithPeople) {
        // Split with the mode's people: a group expense in the mode's group
        // — you paid, equal shares — so each share becomes a trip due.
        final expenseId = await db.addGroupExpense(
          groupId: _mode!.groupId!,
          amount: amount,
          splitMethod: GroupSplitMethod.equal,
          date: _date,
          note: note.isEmpty ? (payee ?? tr('Split')) : note,
          accountId: _accountId!,
          categoryId: categoryId,
          participantIds: {null, ..._splitWith},
        );
        final mine = await db.myGroupShareTransactionId(expenseId);
        if (mine == null) throw ArgumentError(tr('Could not split this one.'));
        id = mine;
      } else {
        id = await db.addTransaction(
          type: _type,
          amount: amount,
          accountId: _accountId!,
          toAccountId: _type == TxType.transfer ? _toAccountId : null,
          categoryId: categoryId,
          date: _date,
          note: note.isEmpty ? null : note,
          payee: payee,
          personId: payee == null ? null : _payeePersonId,
          imagePath: _imagePath,
          foreignCurrencyCode: foreignCurrencyCode,
          foreignAmount: foreignAmount,
          customIcon: _customIcon,
          isNct: _isNct,
          modeId: _pickerModeId,
        );
      }
      // The receipt (if any) is now referenced by a saved row — no longer an
      // orphan `dispose()` needs to clean up.
      _unsavedPickedPath = null;
      await db.setTransactionTags(id, _tagIds);
      if (widget.plannedCostId != null) {
        await db.setPlannedCostPaid(widget.plannedCostId!, id);
      }
      await db.setTransactionSplits(
        id,
        _isSplitting
            ? [
                for (final r in _splitRows)
                  (categoryId: r.categoryId!, amount: r.amount),
              ]
            : const [],
      );
      // Written only after the transfer itself is safely saved — a failed
      // transfer must never leave a stray allocation behind with nothing to
      // account for.
      if (envelopeShortfallCategoryId != null) {
        await db.addAllocation(
          accountId: _accountId!,
          categoryId: envelopeShortfallCategoryId,
          amount: -envelopeShortfall,
          date: _date,
          note: tr('Drawn for a transfer out of this account'),
        );
      }
    } on ArgumentError catch (e) {
      messenger.showSnackBar(
        SnackBar(
          content: Text(e.message?.toString() ?? tr('Could not save transaction')),
        ),
      );
      return;
    }

    _rememberDay();
    navigator.pop();
    messenger.showSnackBar(
      SnackBar(content: Text(_isEditing ? tr('Updated') : tr('Saved'))),
    );
  }

  /// A new entry's day becomes the date sheet's "last used" pill (GitHub
  /// #231). An edit doesn't: fixing an old entry isn't adding to that day.
  void _rememberDay() {
    if (_isEditing || !mounted) return;
    ref.read(lastEntryDayProvider.notifier).state = DateUtils.dateOnly(_date);
  }

  // ── Delete ──────────────────────────────────────────────────────────────

  Future<void> _confirmDelete() async {
    final theme = Theme.of(context);
    // Capture before the first await — never touch `context` across the gap.
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);

    final confirmed = await showAppDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Tr('Delete this transaction?'),
        content: const Tr(
          'The amount will be added back to your balance. It stays in '
          'Recently deleted for 30 days.',
        ),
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
    if (confirmed != true || !mounted) return;

    final db = ref.read(dbProvider);
    final int? trashId;
    try {
      trashId = await db.deleteTransaction(widget.transactionId!);
    } on ArgumentError catch (e) {
      messenger.showSnackBar(
        SnackBar(content: Text(e.message?.toString() ?? tr('Could not delete'))),
      );
      return;
    }
    if (!mounted) return;

    navigator.pop();
    showDeletedSnackBar(messenger, db, trashId);
  }

  // ── Build ─────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final accountMap = ref.watch(accountMapProvider);
    final categoryMap = ref.watch(categoryMapProvider);
    // Kept warm from the moment this screen opens, not read for the first
    // time inside `_save`: `envelopeOutflowShortfall` needs a real value
    // already in hand the instant Save is tapped, and a provider nothing
    // else here watches only starts loading on its first read.
    ref.watch(allAllocationsProvider);
    final amount = _amount;
    // The amount always debits/credits _accountId — the source account for
    // every type, transfer included — so that's whose currency the hero
    // figure and its keypad are in. Null means the parent currency, which
    // is also what every existing screen already renders (no account
    // selected yet defaults to the same thing it always has).
    final txCurrency = _currencyForAccount(_accountId, accountMap);
    final offersForeign = _offersForeignCurrency(accountMap);
    // A mutually-exclusive toggle (split/hybrid/change/foreign) or a type
    // switch can hide the card `_activeAmountCtrl` was pointing into without
    // going through a single call site that could reset it — re-check on
    // every build instead, so the shared keypad never silently keeps editing
    // a field the user can no longer see.
    if (!_isSplitting &&
        _splitRows.any((r) => identical(_activeAmountCtrl, r.amountCtrl))) {
      _activeAmountCtrl = _mainAmountCtrl;
    }
    if (!_isHybrid &&
        _hybridLegs.any((r) => identical(_activeAmountCtrl, r.amountCtrl))) {
      _activeAmountCtrl = _mainAmountCtrl;
    }
    if (!_isChange && identical(_activeAmountCtrl, _changeAmountCtrl)) {
      _activeAmountCtrl = _mainAmountCtrl;
    }
    if (!_isForeignCurrency &&
        identical(_activeAmountCtrl, _foreignAmountCtrl)) {
      _activeAmountCtrl = _mainAmountCtrl;
    }

    _desktop = DesktopLayout.of(context);

    // An NCT transaction's details are on screen in full here — no frosting
    // a form — so captures stay blocked while the switch is on.
    return SecureWhile(
      active: _isNct,
      holdBack: false,
      child: Scaffold(
        appBar: AppTopBar(
          leading: IconButton(
            icon: const AppIcon(Icons.close_rounded),
            onPressed: () => Navigator.of(context).maybePop(),
          ),
          title: Text(
            _isEditingTemplate
                ? tr('Edit template')
                : (_isEditing ? tr('Edit') : tr('Add')),
          ),
          // Tags and receipt live here, not buried at the bottom of the
          // scrollable field list, so they stay reachable in one tap no matter
          // how far the user has scrolled or whether the keypad is covering
          // the rest of the screen.
          actions: _loading
              ? null
              : _isEditingTemplate
              ? [
                  _tagsAction(theme),
                  TextButton(onPressed: _save, child: const Tr('Save')),
                ]
              : [
                  _nctAction(theme),
                  _customIconAction(theme),
                  _tagsAction(theme),
                  _receiptAction(theme),
                  if (_isEditing)
                    IconButton(
                      icon: const AppIcon(Icons.delete_outline),
                      tooltip: tr('Delete'),
                      onPressed: _confirmDelete,
                    ),
                  TextButton(onPressed: _save, child: const Tr('Save')),
                ],
        ),
        body: _loading
            ? const Center(child: CircularProgressIndicator())
            : SafeArea(
                child: GestureDetector(
                  // Tapping anywhere that isn't Note/Payee drops their focus, so
                  // the system keyboard closes and the amount keypad returns —
                  // the two must never be on screen at once (see _textFieldFocused).
                  behavior: HitTestBehavior.opaque,
                  onTap: () => FocusScope.of(context).unfocus(),
                  child: Column(
                    children: [
                      Padding(
                        padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
                        child: SizedBox(
                          width: double.infinity,
                          child: SegmentedButton<TxType>(
                            segments: const [
                              ButtonSegment(
                                value: TxType.expense,
                                label: Tr('Money out'),
                              ),
                              ButtonSegment(
                                value: TxType.income,
                                label: Tr('Money in'),
                              ),
                              ButtonSegment(
                                value: TxType.transfer,
                                label: Tr('Transfer'),
                              ),
                            ],
                            selected: {_type},
                            showSelectedIcon: false,
                            onSelectionChanged: (s) => setState(() {
                              _type = s.first;
                              // category is meaningless on type change
                              _categoryId = null;
                              // …but the Note may name one of the new kind.
                              _categoryFromNote = false;
                              WidgetsBinding.instance.addPostFrameCallback(
                                (_) => _categoryFromWhatNoteSays(),
                              );
                              if (_type != TxType.transfer) _toAccountId = null;
                              // Split is expense-only.
                              if (_type != TxType.expense) {
                                _isSplit = false;
                              }
                            }),
                          ),
                        ),
                      ),
                      const SizedBox(height: 24),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 24),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            // An empty twin of the 🌐 on the left keeps the
                            // amount centred on the screen.
                            if (offersForeign) const SizedBox(width: 48),
                            Flexible(
                              child: GestureDetector(
                                onTap: () =>
                                    _activateAmountCtrl(_mainAmountCtrl),
                                child: FittedBox(
                                  fit: BoxFit.scaleDown,
                                  child: Text(
                                    key: const Key('amountDisplay'),
                                    txCurrency == null
                                        ? MoneyFormat.symbol(amount)
                                        : MoneyFormat.symbolIn(
                                            amount,
                                            txCurrency,
                                          ),
                                    style: theme.textTheme.displayMedium
                                        ?.copyWith(
                                          fontWeight: FontWeight.w700,
                                          color: colorForTxType(_type),
                                          fontFeatures: kTabularFigures,
                                        ),
                                  ),
                                ),
                              ),
                            ),
                            // Right against the figure's edge, never off
                            // in a corner — and only for someone with
                            // another currency to use.
                            if (offersForeign) _foreignCurrencyButton(),
                          ],
                        ),
                      ),
                      if (!_isEditingTemplate) _whenLabel(theme),
                      if (_desktop)
                        Padding(
                          padding: const EdgeInsets.only(top: 4),
                          child: Tr(
                            'Type the amount · Enter to save · Esc to close',
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                          ),
                        ),
                      _selectedTagsChips(),
                      const SizedBox(height: 20),
                      Expanded(
                        child: SingleChildScrollView(
                          padding: const EdgeInsets.fromLTRB(
                            20,
                            0,
                            20,
                            8,
                          ).plusNavBar(context),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: _buildPickers(accountMap, categoryMap),
                          ),
                        ),
                      ),
                      if (!_textFieldFocused && !_desktop)
                        AnimatedSize(
                          duration: const Duration(milliseconds: 200),
                          curve: Curves.easeOutCubic,
                          alignment: Alignment.topCenter,
                          child: _keypadHidden
                              ? const SizedBox(width: double.infinity)
                              : Padding(
                                  padding: const EdgeInsets.fromLTRB(
                                    12,
                                    0,
                                    12,
                                    8,
                                  ),
                                  child: Column(
                                    mainAxisSize: MainAxisSize.min,
                                    crossAxisAlignment: CrossAxisAlignment.end,
                                    children: [
                                      Row(
                                        children: [
                                          Expanded(child: _sumLine(theme)),
                                          TextButton.icon(
                                            key: const Key('keypadDone'),
                                            style: TextButton.styleFrom(
                                              visualDensity:
                                                  VisualDensity.compact,
                                            ),
                                            onPressed: () => setState(
                                              () => _keypadHidden = true,
                                            ),
                                            icon: const AppIcon(
                                              Icons
                                                  .keyboard_arrow_down_rounded,
                                            ),
                                            label: const Tr('Done'),
                                          ),
                                          KeypadBackspaceButton(
                                            onBackspace: _onBackspace,
                                          ),
                                        ],
                                      ),
                                      AmountKeypadGrid(onDigit: _onKey),
                                    ],
                                  ),
                                ),
                        ),
                    ],
                  ),
                ),
              ),
      ),
    );
  }

  List<Widget> _buildPickers(
    Map<int, AccountRow> accountMap,
    Map<int, CategoryRow> categoryMap,
  ) {
    if (_isEditingTemplate) return _templatePickers(accountMap, categoryMap);
    final tiles = <Widget>[
      if (!_isEditing)
        FirstUseHint(
          id: 'add',
          icon: Icons.add_circle_outline_rounded,
          title: tr('Add an entry'),
          body: tr(
            'Type the amount, pick a category and save. The keypad does '
            'sums too, like 120 + 45, and a note like “zomato” can pick the '
            'category for you.',
          ),
          padding: const EdgeInsets.only(bottom: 12),
        ),
    ];
    // Foreign currency's editor sits right under the amount it's about,
    // opened from the 🌐 beside it ([_foreignCurrencyButton]).
    if (_isForeignCurrency && _offersForeignCurrency(accountMap)) {
      tiles.add(_foreignCurrencyEditorCard());
      tiles.add(const SizedBox(height: 12));
    }

    // GitHub #218: amount, account and category up front; payee, note and
    // the ways to split a payment wait under "More options" — unless they
    // hold something already, or this is an edit.
    final showMore = _showsMoreFields;
    final more = <Widget>[];

    if (_mode != null) {
      tiles.add(_modeToggleTile(_mode!));
      tiles.add(const SizedBox(height: 12));
      // On a trip, splitting with its people is the point — it stays up
      // front rather than under "More options".
      final splitTile = _splitWithTile(_mode!);
      if (splitTile != null) {
        tiles.add(splitTile);
        tiles.add(const SizedBox(height: 12));
      }
    }

    if (_type == TxType.transfer) {
      tiles.add(
        AccountStrip(
          key: const Key('fromAccountStrip'),
          label: tr('From account'),
          selectedId: _accountId,
          onSelected: (id) => _selectAccount(id, forTo: false),
          onMore: () => _pickAccount(isFrom: true),
          modeId: _pickerModeId,
        ),
      );
      tiles.add(const SizedBox(height: 12));
      tiles.add(
        AccountStrip(
          key: const Key('toAccountStrip'),
          label: tr('To account'),
          selectedId: _toAccountId,
          onSelected: (id) => _selectAccount(id, forTo: true),
          onMore: () => _pickAccount(isFrom: false),
          excludeId: _accountId,
        ),
      );
      final preview = _crossCurrencyTransferPreview(accountMap);
      if (preview != null) {
        tiles.add(const SizedBox(height: 8));
        tiles.add(preview);
      }
      final warning = _minimumBalanceWarning(accountMap);
      if (warning != null) {
        tiles.add(const SizedBox(height: 8));
        tiles.add(warning);
      }
      final locked = _lockedGoalWarning(accountMap);
      if (locked != null) {
        tiles.add(const SizedBox(height: 8));
        tiles.add(locked);
      }
    } else {
      // A hybrid payment has no single "paid via" account of its own — its
      // editor below picks each leg's account instead.
      if (!_isHybrid) {
        tiles.add(
          AccountStrip(
            key: const Key('accountStrip:main'),
            label: _type == TxType.income ? tr('Deposit to') : tr('Paid via'),
            selectedId: _accountId,
            onSelected: (id) => _selectAccount(id, forTo: false),
            onMore: () => _pickAccount(isFrom: true),
            modeId: _pickerModeId,
            excludeGoals: true,
            moneyInOut: true,
          ),
        );
        tiles.add(const SizedBox(height: 12));
        final warning = _minimumBalanceWarning(accountMap);
        if (warning != null) {
          tiles.add(warning);
          tiles.add(const SizedBox(height: 12));
        }
        final locked = _lockedGoalWarning(accountMap);
        if (locked != null) {
          tiles.add(locked);
          tiles.add(const SizedBox(height: 12));
        }
      }
      if (_type == TxType.expense) {
        // Editing an existing hybrid payment's legs together isn't
        // supported here (see the doc on [_isHybridPayment]) — there's
        // nothing to merge the split toggle with while editing, so that
        // case keeps the plain single-purpose switch instead.
        more.add(_isEditing ? _splitToggleTile() : _splitModeToggleTile());
        more.add(const SizedBox(height: 12));
        if (!_isEditing) {
          // Change only ever makes sense out of a cash account, and only if
          // there's a second cash-type account (e.g. Coins) for it to land
          // in — otherwise the toggle leads nowhere. See GitHub #55.
          final cashAccounts = accountMap.values
              .where((a) => a.type == AccountType.cash)
              .length;
          if (accountMap[_accountId]?.type == AccountType.cash &&
              cashAccounts >= 2) {
            more.add(_changeToggleTile());
            more.add(const SizedBox(height: 12));
          }
        } else {
          final linkedChange = _linkedChangeCard(accountMap);
          if (linkedChange != null) {
            more.add(linkedChange);
            more.add(const SizedBox(height: 12));
          }
        }
      }
      if (_isHybrid) {
        tiles.add(_hybridEditorCard(accountMap));
        tiles.add(const SizedBox(height: 12));
      }
      if (_isChange) {
        tiles.add(_changeEditorCard(accountMap));
        tiles.add(const SizedBox(height: 12));
      }
      if (_offersSplitWithPerson(accountMap)) {
        more.add(_splitWithPersonCard());
        more.add(const SizedBox(height: 12));
      }
      if (_isSplitting) {
        tiles.add(_splitEditorCard(categoryMap));
      } else {
        // A hybrid payment still carries one shared category — see the doc
        // on [_isHybridPayment] — unlike a category split, which replaces
        // this picker with one category per row instead.
        final cat = categoryMap[_categoryId];
        final parent = cat?.parentId == null
            ? null
            : categoryMap[cat!.parentId];
        // Money in under a spending category is a refund (GitHub #201).
        final isRefund =
            _type == TxType.income && cat?.kind == CategoryKind.expense;
        tiles.add(
          _pickerTile(
            icon: AppIcons.resolve(cat?.iconKey ?? 'other'),
            iconKey: cat?.iconKey,
            label: isRefund
              ? tr('Refund to')
              : _categoryFromNote
              ? tr('Category · from your note')
              : tr('Category'),
            value: cat == null
                ? tr('Select category')
                : parent == null
                ? cat.name
                : '${parent.name} › ${cat.name}',
            selected: _categoryId != null,
            onTap: _pickCategory,
          ),
        );
      }
    }

    if (_type == TxType.expense || _type == TxType.income) {
      more.add(_payeeCard());
      more.add(const SizedBox(height: 12));
    }
    more.add(_noteCard());

    tiles.add(const SizedBox(height: 12));
    if (showMore) {
      // Open it stays while something under it is filled in — there'd be
      // no way to see what's being saved otherwise.
      if (!_isEditing && !_hasMoreFieldInput) {
        tiles.add(_moreOptionsToggle(open: true));
        tiles.add(const SizedBox(height: 8));
      }
      tiles.addAll(more);
    } else {
      tiles.add(_moreOptionsToggle(open: false));
    }
    return tiles;
  }

  /// The section's last open/closed state, once the person has flipped it
  /// on this screen; until then, the remembered one from settings.
  bool? _moreOpen;

  /// Something under "More options" holds a value — typed, carried over
  /// from a duplicate or template, or switched on — so it has to show.
  bool get _hasMoreFieldInput =>
      _payeeController.text.trim().isNotEmpty ||
      _noteController.text.trim().isNotEmpty ||
      _isSplitting ||
      _isHybridPayment ||
      _hasChange ||
      _splitWithPerson;

  bool get _showsMoreFields =>
      _isEditing ||
      _hasMoreFieldInput ||
      (_moreOpen ?? ref.watch(addShowsAllFieldsProvider) ?? false);

  /// "More options" — opens or closes payee, note and the split options,
  /// and remembers which for next time.
  Widget _moreOptionsToggle({required bool open}) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final hidden = [
      if (_type == TxType.expense || _type == TxType.income) tr('payee'),
      tr('note'),
      if (_type == TxType.expense) tr('split'),
    ].join(', ');
    return InkWell(
      key: const Key('moreOptionsToggle'),
      borderRadius: BorderRadius.circular(12),
      onTap: () {
        setState(() => _moreOpen = !open);
        ref.read(dbProvider).setAddShowsAllFields(!open);
      },
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 10),
        child: Row(
          children: [
            AppIcon(
              open ? Icons.expand_less_rounded : Icons.expand_more_rounded,
              color: cs.primary,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                open ? tr('Fewer options') : tr('More options · {0}', [hidden]),
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: cs.primary,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// "Split with" the mode's people — a new expense in a mode that has
  /// some, and nothing else splitting it already.
  Widget? _splitWithTile(ModeRow mode) {
    if (!_inMode ||
        mode.groupId == null ||
        _type != TxType.expense ||
        _isEditing ||
        _isSplitting ||
        _isHybrid ||
        _isChange) {
      return null;
    }
    final people = ref.watch(modePeopleProvider(mode.id));
    if (people.isEmpty) return null;
    final theme = Theme.of(context);
    final share = _splitWith.isEmpty
        ? null
        : Money(_amount.paise ~/ (_splitWith.length + 1));
    return AppCard(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              share == null
                  ? tr('Split with')
                  : tr('Split with · {0} each, you paid', [MoneyFormat.symbol(share)]),
              style: theme.textTheme.titleSmall,
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final p in people)
                  FilterChip(
                    avatar: PersonAvatar(
                      name: p.name,
                      photoPath: p.photoPath,
                      radius: 12,
                      glow: false,
                    ),
                    label: Text(p.name),
                    selected: _splitWith.contains(p.id),
                    onSelected: (v) => setState(() {
                      _splitWith = {..._splitWith};
                      v ? _splitWith.add(p.id) : _splitWith.remove(p.id);
                    }),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  // ── Split with someone (GitHub #218) ─────────────────────────────────────

  Future<void> _pickSplitPerson() async {
    FocusScope.of(context).unfocus();
    final picked = await showAppSheet<int>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => _SplitPersonPickerSheet(selectedId: _splitPersonId),
    );
    if (picked == null || !mounted) return;
    setState(() => _splitPersonId = picked);
  }

  /// "Split with someone": you paid for both, part of it was theirs. Their
  /// share is lent to them, so it lands in their owe/due — not in spending.
  Widget _splitWithPersonCard() {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final person = ref.watch(allPersonsByIdProvider)[_splitPersonId];
    final theirs = _theirShareCtrl.amount;
    final mine = _amount - theirs;
    final ready =
        person != null && theirs.isPositive && mine.isPositive;

    return AppCard(
      key: const Key('splitWithPersonCard'),
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AppSwitchListTile(
            value: _splitWithPerson,
            onChanged: (v) => setState(() {
              _splitWithPerson = v;
              if (!v && identical(_activeAmountCtrl, _theirShareCtrl)) {
                _activeAmountCtrl = _mainAmountCtrl;
              }
            }),
            secondary: AppIcon(
              Icons.people_alt_outlined,
              color: cs.onSurfaceVariant,
            ),
            title: const Tr('Split with someone'),
            subtitle: _splitWithPerson
                ? null
                : const Tr('You paid for both — their share goes to lending'),
          ),
          if (_splitWithPerson)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  InkWell(
                    key: const Key('splitPersonPicker'),
                    borderRadius: BorderRadius.circular(12),
                    onTap: _pickSplitPerson,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 10,
                      ),
                      decoration: BoxDecoration(
                        border: Border.all(color: cs.outline),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Row(
                        children: [
                          if (person != null)
                            PersonAvatar(
                              name: person.name,
                              photoPath: person.photoPath,
                              radius: 12,
                              glow: false,
                            )
                          else
                            AppIcon(
                              Icons.person_add_alt_1_outlined,
                              size: 20,
                              color: cs.onSurfaceVariant,
                            ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              person?.name ?? tr('Choose a person'),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.bodyLarge,
                            ),
                          ),
                          AppIcon(
                            Icons.chevron_right_rounded,
                            color: cs.onSurfaceVariant,
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Tr('Their share', style: theme.textTheme.bodyMedium),
                      const SizedBox(width: 12),
                      Expanded(
                        child: AmountKeypadDisplayBox(
                          key: const Key('theirShareBox'),
                          text: _theirShareCtrl.expression,
                          active: identical(_activeAmountCtrl, _theirShareCtrl),
                          onTap: () => _activateAmountCtrl(_theirShareCtrl),
                          hintText: '0.00',
                          isDense: true,
                        ),
                      ),
                      TextButton(
                        onPressed: _amount.isPositive
                            ? () => setState(
                                () => _theirShareCtrl.setAmount(
                                  Money(_amount.paise ~/ 2),
                                ),
                              )
                            : null,
                        child: const Tr('Half'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Text(
                    ready
                        ? tr('Your expense {0} · {1} owes you {2}', [
                            MoneyFormat.symbol(mine),
                            person.name,
                            MoneyFormat.symbol(theirs),
                          ])
                        : tr('Only your part counts as spending.'),
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: cs.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  /// "Part of 🧳 Goa trip" — on for a new transaction while a mode is ON;
  /// off keeps this one out of it.
  Widget _modeToggleTile(ModeRow mode) {
    return AppCard(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: AppSwitchListTile(
        value: _inMode,
        onChanged: (v) => setState(() => _inMode = v),
        secondary: _iconCircle(mode.iconKey, mode.colorValue, size: 32),
        title: Text(tr('Part of {0}', [mode.name])),
        subtitle: Text(
          _inMode ? tr('Counted in this mode') : tr('Kept out of this mode'),
        ),
      ),
    );
  }

  /// AppBar toggle, next to the icon/emoji button — "Hide from screenshots"
  /// (NCT). An open eye while the transaction is visible, a crossed-out,
  /// highlighted one once it's hidden; a snackbar says what the tap did.
  Widget _nctAction(ThemeData theme) {
    return IconButton(
      key: const Key('nctToggle'),
      isSelected: _isNct,
      icon: AppIcon(
        _isNct ? Icons.visibility_off_rounded : Icons.visibility_outlined,
        color: _isNct
            ? theme.colorScheme.primary
            : theme.colorScheme.onSurfaceVariant,
      ),
      tooltip: tr('Hide from screenshots'),
      onPressed: () {
        setState(() => _isNct = !_isNct);
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(
              duration: const Duration(seconds: 2),
              content: Text(
                _isNct
                    ? tr(
                        'NCT · hidden in lists until held, captures blocked when open',
                      )
                    : tr('NCT · keep it out of screenshots and recordings'),
              ),
            ),
          );
      },
    );
  }

  /// When the entry happened, small at the amount's bottom-left —
  /// `23 NOV 2:17 PM`, with the year only when it isn't this one. A tap
  /// opens the date and time together ([_pickWhen]).
  Widget _whenLabel(ThemeData theme) {
    final when = _when;
    final day = when.year == DateTime.now().year ? 'd MMM' : 'd MMM yyyy';
    final time = MediaQuery.alwaysUse24HourFormatOf(context)
        ? 'HH:mm'
        : 'h:mm a';
    final color = theme.colorScheme.onSurfaceVariant;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 2, 16, 0),
      child: Align(
        alignment: Alignment.centerLeft,
        child: TextButton.icon(
          key: const Key('whenLabel'),
          // The theme stretches buttons full width.
          style: TextButton.styleFrom(
            minimumSize: const Size(0, 32),
            padding: const EdgeInsets.symmetric(horizontal: 8),
            visualDensity: VisualDensity.compact,
            foregroundColor: color,
            textStyle: theme.textTheme.labelMedium?.copyWith(
              fontWeight: FontWeight.w600,
              letterSpacing: 0.6,
            ),
          ),
          onPressed: _pickWhen,
          icon: AppIcon(Icons.schedule_rounded, size: 14, color: color),
          label: Text(DateFormat('$day $time').format(when).toUpperCase()),
        ),
      ),
    );
  }

  /// [iconKey], when set, is drawn instead of [icon] — a category's, which
  /// may be the user's own emoji.
  Widget _pickerTile({
    required IconData icon,
    String? iconKey,
    required String label,
    required String value,
    required bool selected,
    required VoidCallback onTap,
  }) {
    final theme = Theme.of(context);
    return AppCard(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: AppListTile(
        onTap: onTap,
        leading: iconKey == null
            ? AppIcon(icon, color: theme.colorScheme.onSurfaceVariant)
            : KeyIcon(iconKey, color: theme.colorScheme.onSurfaceVariant),
        title: Text(
          label,
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
        subtitle: Text(
          value,
          style: theme.textTheme.titleMedium?.copyWith(
            color: selected
                ? theme.colorScheme.onSurface
                : theme.colorScheme.onSurfaceVariant,
          ),
        ),
        trailing: const AppIcon(Icons.chevron_right_rounded),
      ),
    );
  }

  /// The note, and under it past notes in one sideways row — this kind of
  /// entry's, this category's first — narrowed as it's typed.
  Widget _noteCard() {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AppCard(
          margin: EdgeInsets.zero,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: TextField(
              controller: _noteController,
              focusNode: _noteFocus,
              textCapitalization: TextCapitalization.sentences,
              decoration: InputDecoration(
                hintText: tr('Note (optional)'),
                border: InputBorder.none,
                icon: AppIcon(
                  Icons.notes_outlined,
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ),
          ),
        ),
        NoteSuggestionBar(
          controller: _noteController,
          type: _type,
          categoryId: _isSplit ? null : _categoryId,
        ),
      ],
    );
  }

  /// Expense or income only (GitHub #62 — a salary needs a payee too, same as
  /// a purchase). Tapping opens the payee sheet — people, past payees and
  /// contacts, sized above the keyboard — instead of an inline field whose
  /// suggestions ended up hidden behind it. Optional: blank is normal.
  Widget _payeeCard() {
    final theme = Theme.of(context);
    final name = _payeeController.text.trim();
    final person = _payeePersonId == null
        ? null
        : ref.watch(allPersonsByIdProvider)[_payeePersonId];
    return AppCard(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: _pickPayee,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 4, 12),
          child: Row(
            children: [
              if (person != null)
                PersonAvatar(
                  name: person.name,
                  photoPath: person.photoPath,
                  radius: 14,
                )
              else
                AppIcon(
                  Icons.storefront_outlined,
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              const SizedBox(width: 16),
              Expanded(
                child: name.isEmpty
                    ? Text(
                        _type == TxType.income
                            ? tr('Payee (optional) — who paid you?')
                            : tr('Payee (optional) — who did you pay?'),
                        style: theme.textTheme.bodyLarge?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      )
                    : Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            person?.name ?? name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.bodyLarge,
                          ),
                          if (person != null)
                            Tr(
                              'Person · not counted in owe/due',
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: theme.colorScheme.onSurfaceVariant,
                              ),
                            ),
                        ],
                      ),
              ),
              if (name.isNotEmpty)
                IconButton(
                  icon: const AppIcon(Icons.close_rounded),
                  tooltip: tr('Clear payee'),
                  visualDensity: VisualDensity.compact,
                  onPressed: () => setState(() {
                    _payeeController.clear();
                    _payeePersonId = null;
                  }),
                )
              else
                Padding(
                  padding: const EdgeInsets.only(right: 12),
                  child: AppIcon(
                    Icons.chevron_right_rounded,
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _pickPayee() async {
    FocusScope.of(context).unfocus();
    final current = _payeeController.text.trim();
    final choice = await showPayeePickerSheet(
      context,
      isIncome: _type == TxType.income,
      selectedName: current.isEmpty ? null : current,
      selectedPersonId: _payeePersonId,
    );
    if (choice == null || !mounted) return;
    setState(() {
      _payeeController.text = choice.name;
      _payeePersonId = choice.name.isEmpty ? null : choice.personId;
    });
    final notice = choice.notice;
    if (notice != null) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(notice)));
    }
  }

  /// AppBar shortcut — badged with the count once any tag is picked. Cuts
  /// across category/account and opens the same multi-select sheet as before.
  Widget _tagsAction(ThemeData theme) {
    final count = _tagIds.length;
    return IconButton(
      icon: Badge(
        isLabelVisible: count > 0,
        label: Text('$count'),
        child: AppIcon(count > 0 ? Icons.sell_rounded : Icons.sell_outlined),
      ),
      tooltip: tr('Tags'),
      onPressed: _pickTags,
    );
  }

  /// Picked tags shown as chips right under the amount — visible at a glance
  /// without opening the picker sheet again, and without eating space in the
  /// scrollable field list below.
  Widget _selectedTagsChips() {
    final tagMap = ref.watch(tagMapProvider);
    // A smart tag (GitHub #189) shows what it will save as on this date.
    final selected = [
      for (final id in _tagIds)
        if (tagMap[id] != null)
          (tag: tagMap[id]!, label: SmartTags.label(tagMap[id]!.name, _when)),
    ]..sort((a, b) => a.label.compareTo(b.label));
    if (selected.isEmpty) return const SizedBox.shrink();

    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
      child: Wrap(
        alignment: WrapAlignment.center,
        spacing: 8,
        runSpacing: 8,
        children: [
          for (final (:tag, :label) in selected)
            InkWell(
              onTap: _pickTags,
              borderRadius: BorderRadius.circular(20),
              child: Chip(
                avatar: SmartTags.isSmart(tag.name)
                    ? AppIcon(
                        Icons.auto_awesome_outlined,
                        size: 14,
                        color: Color(tag.colorValue),
                      )
                    : null,
                label: Text(label),
                backgroundColor: Color(tag.colorValue).withValues(alpha: 0.15),
                labelStyle: TextStyle(color: Color(tag.colorValue)),
                visualDensity: VisualDensity.compact,
                materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                side: BorderSide.none,
              ),
            ),
        ],
      ),
    );
  }

  Future<void> _pickTags() async {
    final result = await showAppSheet<Set<int>>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) =>
          TagPickerSheet(initiallySelected: _tagIds, modeId: _pickerModeId),
    );
    if (result == null || !mounted) return;
    setState(() => _tagIds = result);
  }
}

enum _ReceiptSource { camera, gallery }

enum _CustomIconSource { library, emoji }

enum _SplitMode { categories, accounts }

/// The knob in [_AddTransactionScreenState._splitModeToggleTile] — a small
/// pill track whose filled circle animates to the left, right, or neutral
/// middle as [mode] changes, so picking a side visibly "moves" the button
/// the way a physical slider would, without needing a raw drag gesture.
class _SplitModeKnob extends StatelessWidget {
  const _SplitModeKnob({required this.mode});

  final _SplitMode? mode;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final alignment = switch (mode) {
      _SplitMode.categories => Alignment.centerLeft,
      _SplitMode.accounts => Alignment.centerRight,
      null => Alignment.center,
    };
    final knobColor = mode == null
        ? theme.colorScheme.onSurfaceVariant
        : theme.colorScheme.primary;
    final knobIcon = switch (mode) {
      _SplitMode.categories => Icons.call_split_rounded,
      _SplitMode.accounts => Icons.account_balance_wallet_outlined,
      null => Icons.remove_rounded,
    };

    return Container(
      width: 64,
      height: 30,
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(999),
      ),
      child: AnimatedAlign(
        duration: const Duration(milliseconds: 200),
        curve: Curves.easeOut,
        alignment: alignment,
        child: Container(
          width: 24,
          height: 24,
          decoration: BoxDecoration(color: knobColor, shape: BoxShape.circle),
          child: AppIcon(knobIcon, size: 14, color: theme.colorScheme.surface),
        ),
      ),
    );
  }
}

/// A round badge showing an account/category icon on its own stored colour.
Widget _iconCircle(String iconKey, int colorValue, {double size = 40}) {
  return Container(
    width: size,
    height: size,
    decoration: BoxDecoration(color: Color(colorValue), shape: BoxShape.circle),
    child: KeyIcon(iconKey, color: Colors.white, size: size * 0.5),
  );
}

/// Bottom sheet: pick an account (or a debit-card instrument) to pay/receive
/// with. Debit cards are selectable but show the bank they draw from instead of
/// a balance.
class _AccountPickerSheet extends ConsumerWidget {
  const _AccountPickerSheet({
    required this.title,
    this.excludeId,
    this.excludeIds = const {},
    this.excludeGoals = false,
    this.moneyInOut = false,
    this.onlyTypes,
    this.modeId,
  });

  final String title;

  /// Offers only the accounts this mode allows (all, if it sets no limit).
  final int? modeId;
  final int? excludeId;

  /// Every other hybrid-payment leg's already-chosen account — see GitHub
  /// #43. Not a replacement for [excludeId]; both apply together.
  final Set<int> excludeIds;

  /// A goal is a savings store, not a spendable account — only a transfer
  /// may fund or draw it down. Set for expense/income pickers.
  final bool excludeGoals;

  /// A money in / out picker: [excludeGoals] still lets through the goals
  /// whose "Show in Money in / out" is on (GitHub #173).
  final bool moneyInOut;

  /// Restricts the list to these account types when set — e.g. change from
  /// a cash payment only ever lands in another cash-type account, never a
  /// card or bank one (see GitHub #55).
  final Set<AccountType>? onlyTypes;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final accountsAsync = ref.watch(accountsProvider);
    final accountMap = ref.watch(accountMapProvider);
    final allowed = modeId == null
        ? const <int>{}
        : ref.watch(modeConfigProvider(modeId!)).accountIds;
    final moneyInOutGoals = moneyInOut
        ? ref.watch(moneyInOutGoalIdsProvider)
        : const <int>{};

    return ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.of(context).size.height * 0.7,
      ),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
              child: Text(title, style: theme.textTheme.titleLarge),
            ),
            Flexible(
              child: accountsAsync.when(
                loading: () => const Padding(
                  padding: EdgeInsets.all(32),
                  child: Center(child: CircularProgressIndicator()),
                ),
                error: (e, _) => Padding(
                  padding: const EdgeInsets.all(32),
                  child: Text(
                    tr('Could not load accounts.\n{0}', [e]),
                    style: theme.textTheme.bodyMedium,
                  ),
                ),
                data: (accounts) {
                  final list = eligibleAccounts(
                    accounts,
                    excludeId: excludeId,
                    excludeIds: excludeIds,
                    excludeGoals: excludeGoals,
                    moneyInOutGoals: moneyInOutGoals,
                    onlyTypes: onlyTypes,
                    allowed: allowed,
                  );
                  if (list.isEmpty) {
                    return Padding(
                      padding: const EdgeInsets.all(32),
                      child: Tr(
                        'No accounts available',
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    );
                  }
                  return ListView.builder(
                    shrinkWrap: true,
                    padding: const EdgeInsets.only(bottom: 8),
                    itemCount: list.length,
                    itemBuilder: (context, i) {
                      final a = list[i];
                      final isDebitCard = a.linkedAccountId != null;
                      final linkedName = a.linkedAccountId == null
                          ? null
                          : accountMap[a.linkedAccountId]?.name;
                      return AppListTile(
                        leading: _iconCircle(a.iconKey, a.colorValue),
                        title: Text(a.name),
                        subtitle: isDebitCard
                            ? Text(tr('Draws from {0}', [linkedName ?? tr('linked bank')]))
                            : null,
                        trailing: isDebitCard
                            ? null
                            : BalanceText(a.currentBalance),
                        onTap: () => Navigator.of(context).pop(a.id),
                      );
                    },
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Bottom sheet: pick a category, as a grid of coloured chips. Only shown for
/// income/expense — a transfer has no category.
///
/// Two levels deep: the first grid is the top-level categories. Tapping one that
/// has subcategories drills into a second grid of its children (with a "Use
/// [parent]" chip to pick the parent directly); a childless one is picked on the
/// spot. Popping returns the chosen category id.
///
/// The grid ends in a ＋ New chip that makes a category (a subcategory when
/// drilled in) and picks it; holding a category edits it — no trip to
/// More → Categories mid-entry (GitHub #212).
class _CategoryPickerSheet extends ConsumerStatefulWidget {
  const _CategoryPickerSheet({
    required this.kind,
    this.envelopeAccountId,
    this.modeId,
    this.startAsRefund = false,
  });

  final CategoryKind kind;

  /// Money in only: open on the Refund side, listing spending categories.
  final bool startAsRefund;

  /// Offers what this mode allows, plus its own categories.
  final int? modeId;

  /// Set only for an expense on an Envelope Mode account — shows each
  /// category's remaining envelope balance under its name instead of just
  /// the name.
  final int? envelopeAccountId;

  @override
  ConsumerState<_CategoryPickerSheet> createState() =>
      _CategoryPickerSheetState();
}

class _CategoryPickerSheetState extends ConsumerState<_CategoryPickerSheet> {
  /// Non-null while drilled into a parent's subcategories.
  int? _drillParentId;

  /// Money in only: picking a spending category instead — a refund, which
  /// gives back to that category's budget (GitHub #201).
  late bool _refund = widget.startAsRefund;

  bool get _canRefund => widget.kind == CategoryKind.income;

  CategoryKind get _kind => _canRefund && _refund
      ? CategoryKind.expense
      : widget.kind;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final everyday = ref.watch(categoriesProvider(_kind));
    final catsAsync = widget.modeId == null
        ? everyday
        : everyday.whenData(
            (_) => ref.watch(pickerCategoriesProvider((_kind, widget.modeId))),
          );

    return ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.of(context).size.height * 0.7,
      ),
      child: SafeArea(
        top: false,
        child: catsAsync.when(
          loading: () => const Padding(
            padding: EdgeInsets.all(32),
            child: Center(child: CircularProgressIndicator()),
          ),
          error: (e, _) => Padding(
            padding: const EdgeInsets.all(32),
            child: Text(
              tr('Could not load categories.\n{0}', [e]),
              style: theme.textTheme.bodyMedium,
            ),
          ),
          data: (cats) => _content(theme, cats),
        ),
      ),
    );
  }

  /// Makes a category without leaving the entry and picks it (GitHub #212):
  /// top-level from the first grid, or under [parentId] when drilled in.
  Future<void> _newCategory({int? parentId}) async {
    final id = await openCategoryEditor(
      context,
      kind: _kind,
      initialParentId: parentId,
    );
    if (id == null || !mounted) return;
    Navigator.of(context).pop(id);
  }

  /// Hold a category to rename, recolour or move it, staying in the picker.
  /// A mode's own categories are edited in that mode, not here.
  VoidCallback? _editCategory(CategoryRow c) => c.modeId != null
      ? null
      : () => openCategoryEditor(context, kind: c.kind, existing: c);

  Widget _content(ThemeData theme, List<CategoryRow> cats) {
    final childrenByParent = <int, List<CategoryRow>>{};
    for (final c in cats) {
      if (c.parentId != null) {
        (childrenByParent[c.parentId!] ??= []).add(c);
      }
    }

    final drillParent = _drillParentId == null
        ? null
        : cats.where((c) => c.id == _drillParentId).firstOrNull;

    // The list of cells to render, and the header, depend on the level.
    final Widget header;
    final List<Widget> cells;
    // Top level only: the subcategories used most lately, one tap away
    // instead of two (GitHub #218). Only ones this picker offers.
    var frequent = const <CategoryRow>[];
    if (drillParent == null) {
      final byId = {for (final c in cats) c.id: c};
      frequent = [
        for (final id
            in ref.watch(frequentSubcategoryIdsProvider(_kind)).valueOrNull ??
                const <int>[])
          if (byId.containsKey(id)) byId[id]!,
      ];
    }
    if (drillParent == null) {
      header = Padding(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              _canRefund && _refund
                  ? tr('Refund to which spending category?')
                  : widget.kind == CategoryKind.income
                  ? tr('Money-in category')
                  : tr('Category'),
              style: theme.textTheme.titleLarge,
            ),
            if (_canRefund) ...[
              const SizedBox(height: 12),
              SegmentedButton<bool>(
                key: const Key('category-picker-refund'),
                segments: const [
                  ButtonSegment(value: false, label: Tr('Money in')),
                  ButtonSegment(value: true, label: Tr('Refund')),
                ],
                selected: {_refund},
                showSelectedIcon: false,
                onSelectionChanged: (s) => setState(() {
                  _refund = s.first;
                  _drillParentId = null;
                }),
              ),
              if (_refund) ...[
                const SizedBox(height: 8),
                Tr(
                  'Money back from a purchase. It gives back to that '
                  "category's budget. Link it to the purchase afterwards "
                  "to count it in the purchase's month.",
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ],
          ],
        ),
      );
      cells = [
        for (final c in cats.where((c) => c.parentId == null))
          _cell(
            theme,
            categoryId: c.id,
            iconKey: c.iconKey,
            colorValue: c.colorValue,
            label: c.name,
            hasChildren: (childrenByParent[c.id]?.isNotEmpty) ?? false,
            onTap: () {
              if ((childrenByParent[c.id]?.isNotEmpty) ?? false) {
                setState(() => _drillParentId = c.id);
              } else {
                Navigator.of(context).pop(c.id);
              }
            },
            onLongPress: _editCategory(c),
          ),
        _newCell(theme, onTap: _newCategory),
      ];
    } else {
      header = Padding(
        padding: const EdgeInsets.fromLTRB(4, 4, 20, 12),
        child: Row(
          children: [
            IconButton(
              icon: const AppIcon(Icons.arrow_back),
              tooltip: tr('All categories'),
              onPressed: () => setState(() => _drillParentId = null),
            ),
            Expanded(
              child: Text(
                drillParent.name,
                style: theme.textTheme.titleLarge,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ),
      );
      cells = [
        // Pick the parent itself, not one of its children.
        _cell(
          theme,
          categoryId: drillParent.id,
          iconKey: drillParent.iconKey,
          colorValue: drillParent.colorValue,
          label: tr('All {0}', [drillParent.name]),
          onTap: () => Navigator.of(context).pop(drillParent.id),
          onLongPress: _editCategory(drillParent),
        ),
        for (final c in childrenByParent[drillParent.id] ?? const [])
          _cell(
            theme,
            categoryId: c.id,
            iconKey: c.iconKey,
            colorValue: c.colorValue,
            label: c.name,
            onTap: () => Navigator.of(context).pop(c.id),
            onLongPress: _editCategory(c),
          ),
        // A mode's own category can't take everyday subcategories.
        if (drillParent.modeId == null)
          _newCell(
            theme,
            onTap: () => _newCategory(parentId: drillParent.id),
          ),
      ];
    }

    Widget grid(List<Widget> children) => GridView.count(
      shrinkWrap: true,
      primary: false,
      physics: const NeverScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      crossAxisCount: 4,
      mainAxisSpacing: 16,
      crossAxisSpacing: 12,
      // A little shorter when an envelope-balance line is also
      // rendered under the label, so it never clips.
      childAspectRatio: widget.envelopeAccountId == null ? 0.78 : 0.64,
      children: children,
    );
    Widget label(String text) => Padding(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 10),
      child: Text(
        text,
        style: theme.textTheme.labelSmall?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
          fontWeight: FontWeight.w700,
          letterSpacing: 1.1,
        ),
      ),
    );

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        header,
        Flexible(
          child: ListView(
            shrinkWrap: true,
            padding: EdgeInsets.zero,
            children: [
              if (frequent.isNotEmpty) ...[
                label(tr('FREQUENT')),
                KeyedSubtree(
                  key: const Key('category-picker-frequent'),
                  child: grid([
                    for (final c in frequent)
                      _cell(
                        theme,
                        categoryId: c.id,
                        iconKey: c.iconKey,
                        colorValue: c.colorValue,
                        label: c.name,
                        onTap: () => Navigator.of(context).pop(c.id),
                        onLongPress: _editCategory(c),
                      ),
                  ]),
                ),
                label(tr('ALL')),
              ],
              grid(cells),
            ],
          ),
        ),
      ],
    );
  }

  /// The last chip in the grid: an outlined ＋ that makes a new category
  /// (GitHub #212). Same footprint as a category chip so the grid stays even.
  Widget _newCell(ThemeData theme, {required VoidCallback onTap}) {
    final cs = theme.colorScheme;
    return InkWell(
      key: const Key('category-picker-new'),
      borderRadius: BorderRadius.circular(16),
      onTap: onTap,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 52,
            height: 52,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(color: cs.outline, width: 1.5),
            ),
            child: AppIcon(Icons.add_rounded, color: cs.primary, size: 26),
          ),
          const SizedBox(height: 6),
          Flexible(
            child: Tr(
              'New',
              textAlign: TextAlign.center,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodySmall?.copyWith(color: cs.primary),
            ),
          ),
        ],
      ),
    );
  }

  /// One tappable category chip. A small dot marks a parent that opens into
  /// subcategories rather than being picked directly. When [categoryId]
  /// names a category and the sheet was opened for an Envelope Mode account,
  /// a second line shows that category's remaining balance in this account.
  Widget _cell(
    ThemeData theme, {
    required int categoryId,
    required String iconKey,
    required int colorValue,
    required String label,
    required VoidCallback onTap,
    VoidCallback? onLongPress,
    bool hasChildren = false,
  }) {
    final envelopeAccountId = widget.envelopeAccountId;
    return InkWell(
      borderRadius: BorderRadius.circular(16),
      onTap: onTap,
      onLongPress: onLongPress,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Stack(
            clipBehavior: Clip.none,
            children: [
              _iconCircle(iconKey, colorValue, size: 52),
              if (hasChildren)
                Positioned(
                  right: -2,
                  bottom: -2,
                  child: Container(
                    padding: const EdgeInsets.all(2),
                    decoration: BoxDecoration(
                      color: theme.colorScheme.surface,
                      shape: BoxShape.circle,
                    ),
                    child: AppIcon(
                      Icons.more_horiz_rounded,
                      size: 16,
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 6),
          Flexible(
            child: Text(
              label,
              textAlign: TextAlign.center,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodySmall,
            ),
          ),
          if (envelopeAccountId != null)
            Consumer(
              builder: (context, ref, _) {
                final balance = ref.watch(categoryBalanceProvider(categoryId));
                return Text(
                  tr('{0} left', [MoneyFormat.symbol(balance)]),
                  textAlign: TextAlign.center,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.labelSmall?.copyWith(
                    fontSize: 9,
                    color: balance.isNegative
                        ? AppColors.expense
                        : theme.colorScheme.onSurfaceVariant,
                  ),
                );
              },
            ),
        ],
      ),
    );
  }
}

/// Who to split an expense with (GitHub #218): the person's people, or a
/// new one by name. Pops the chosen person's id.
class _SplitPersonPickerSheet extends ConsumerStatefulWidget {
  const _SplitPersonPickerSheet({this.selectedId});

  final int? selectedId;

  @override
  ConsumerState<_SplitPersonPickerSheet> createState() =>
      _SplitPersonPickerSheetState();
}

class _SplitPersonPickerSheetState
    extends ConsumerState<_SplitPersonPickerSheet> {
  final _nameController = TextEditingController();

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  Future<void> _addNew() async {
    final name = _nameController.text.trim();
    if (name.isEmpty) return;
    final navigator = Navigator.of(context);
    final id = await ref.read(dbProvider).addPerson(name);
    navigator.pop(id);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final query = _nameController.text.trim().toLowerCase();
    final people = (ref.watch(personsProvider).valueOrNull ?? const [])
        .where((p) => query.isEmpty || p.name.toLowerCase().contains(query))
        .toList();
    final exact = people.any((p) => p.name.toLowerCase() == query);

    return ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.of(context).size.height * 0.7,
      ),
      child: Padding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.of(context).viewInsets.bottom,
        ),
        child: SafeArea(
          top: false,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
                child: Tr('Split with', style: theme.textTheme.titleLarge),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
                child: TextField(
                  key: const Key('splitPersonSearch'),
                  controller: _nameController,
                  textCapitalization: TextCapitalization.words,
                  onChanged: (_) => setState(() {}),
                  onSubmitted: (_) => exact || query.isEmpty ? null : _addNew(),
                  decoration: InputDecoration(
                    hintText: tr('Search or add a name'),
                    prefixIcon: const AppIcon(Icons.search_rounded),
                  ),
                ),
              ),
              Flexible(
                child: ListView(
                  shrinkWrap: true,
                  children: [
                    if (query.isNotEmpty && !exact)
                      ListTile(
                        key: const Key('splitPersonAddNew'),
                        leading: const AppIcon(Icons.person_add_alt_1_outlined),
                        title: Text(
                          tr('Add "{0}"', [_nameController.text.trim()]),
                        ),
                        onTap: _addNew,
                      ),
                    for (final p in people)
                      ListTile(
                        leading: PersonAvatar(
                          name: p.name,
                          photoPath: p.photoPath,
                          radius: 16,
                          glow: false,
                        ),
                        title: Text(p.name),
                        trailing: p.id == widget.selectedId
                            ? AppIcon(
                                Icons.check_rounded,
                                color: theme.colorScheme.primary,
                              )
                            : null,
                        onTap: () => Navigator.of(context).pop(p.id),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
