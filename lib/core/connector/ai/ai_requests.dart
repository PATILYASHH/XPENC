import 'dart:convert';

import 'package:drift/drift.dart' show Value;
import 'package:flutter/foundation.dart';
import 'package:intl/intl.dart';

import '../../../data/category_template_file.dart';
import '../../../data/database.dart';
import '../../../data/investments_db.dart';
import '../../../data/modes_db.dart';
import '../../../data/multi_budgets_db.dart';
import '../../../data/tables.dart';
import '../../currency.dart';
import '../../l10n/l10n.dart';
import '../../money.dart';
import 'ai_memory.dart';
import 'ai_snapshot.dart';

part 'ai_budget_design.dart';
part 'ai_more_actions.dart';

/// The blue a budget made by an AI app starts with, as in the editor.
const _budgetColour = 0xFF2563EB;

/// A change an AI app suggested through CONECTR, waiting for the user.
/// Nothing happens until they accept it here.
class AiSuggestion {
  const AiSuggestion({
    required this.id,
    required this.action,
    required this.payload,
    required this.summary,
    this.createdAt,
    this.fromAi,
  });

  final String id;

  /// One of [applyActions]; anything else is offered as "can't do this
  /// here" and only rejected.
  final String action;
  final Map<String, dynamic> payload;

  /// One line, written by CONECTR's server: "Add expense ₹450 at Zomato…".
  final String summary;
  final DateTime? createdAt;

  /// True from an AI app, false from an NFC tag tapped in ORBTR, null from
  /// a Connector too old to say. Connector's word, never the AI app's.
  final bool? fromAi;

  bool get supported => module != null;

  /// The part of XPENC it changes, or null for what this XPENC can't do.
  AiModule? get module => applyActions[action];

  static const applyActions = {
    'add_transaction': AiModule.transactions,
    'add_reminder': AiModule.dues,
    // The single-category budget: `categoryId`, `amount`.
    'set_category_budget': AiModule.budgets,
    // One of its own, such as "2027" — see [_BudgetDraft].
    'add_budget': AiModule.budgets,
    'update_budget': AiModule.budgets,
    // A whole one, with its categories — see `ai_budget_design.dart`.
    'design_budget': AiModule.budgets,
    'add_categories': AiModule.budgets,
    // The rest are in `ai_more_actions.dart`.
    'add_account': AiModule.accounts,
    'add_loan': AiModule.loans,
    'add_goal': AiModule.goals,
    'add_person_entry': AiModule.people,
    'add_auto_rule': AiModule.autoRules,
    'add_trip': AiModule.trips,
    'add_holding': AiModule.investments,
    'update_holding_price': AiModule.investments,
    'rename_payee': AiModule.payees,
  };

  /// Asked about even on Auto: it can make and move many categories at once.
  static const alwaysAsk = {'design_budget'};

  /// What the user's choices say happens to this one.
  AiWrite permission(AiAccess access) {
    if (fromAi == false) return access.taps;
    if (!access.suggest) return AiWrite.off;
    final m = module;
    if (m == null) return AiWrite.ask;
    final write = access.writeFor(m);
    // Only what's surely from an AI app goes in as one.
    return write == AiWrite.auto &&
            (fromAi != true || alwaysAsk.contains(action))
        ? AiWrite.ask
        : write;
  }
}

/// Pure: the suggestions in Connector's `requests.json`. Empty when it's
/// missing, signed out, or unreadable.
List<AiSuggestion> parseSuggestions(String? json) {
  if (json == null) return const [];
  try {
    final root = jsonDecode(json);
    if (root is! Map || root['signedIn'] != true) return const [];
    final list = root['requests'];
    if (list is! List) return const [];
    return [
      for (final r in list.whereType<Map>())
        if (r['id'] is String &&
            r['action'] is String &&
            r['payload'] is Map &&
            r['summary'] is String)
          AiSuggestion(
            id: r['id'] as String,
            action: r['action'] as String,
            payload: (r['payload'] as Map).cast<String, dynamic>(),
            summary: r['summary'] as String,
            createdAt: DateTime.tryParse(r['createdAt']?.toString() ?? ''),
            fromAi: r['fromAi'] is bool
                ? r['fromAi'] as bool
                : r['clientName'] is String
                ? true
                : null,
          ),
    ];
  } on FormatException {
    return const [];
  }
}

/// Why a suggestion can't be applied as it stands.
class AiApplyException implements Exception {
  AiApplyException(this.message);
  final String message;

  @override
  String toString() => message;
}

DateTime _day(Object? v, String field) {
  final s = v?.toString() ?? '';
  final d = DateTime.tryParse(s);
  if (d == null || !RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(s)) {
    throw AiApplyException('$field must be a date like 2026-12-20');
  }
  return DateTime(d.year, d.month, d.day);
}

int _int(Object? v, String field) {
  if (v is int) return v;
  if (v is num && v == v.roundToDouble()) return v.toInt();
  throw AiApplyException('$field must be a whole number');
}

int? _optInt(Object? v, String field) => v == null ? null : _int(v, field);

String? _optText(Object? v, int max) {
  final s = v?.toString().trim();
  if (s == null || s.isEmpty) return null;
  return s.length > max ? s.substring(0, max) : s;
}

Money _money(Object? v, String field) {
  final minor = _int(v, field);
  if (minor <= 0) throw AiApplyException('$field must be above zero');
  return Money(minor);
}

List<int>? _levels(Object? v) {
  if (v == null) return null;
  if (v is! List) throw AiApplyException('alertLevels must be a list');
  final out = [for (final l in v) _int(l, 'alertLevels')];
  if (out.any((l) => l < 1 || l > 100)) {
    throw AiApplyException('alertLevels must be from 1 to 100');
  }
  return out..sort();
}

/// What a budget would be once `add_budget` or `update_budget` is accepted:
/// the payload laid over the budget as it is now, so whatever the AI app
/// doesn't name stays. [applySuggestion] saves this, and [suggestionDetails]
/// shows this.
///
/// `name`, `amount` (the total; without it, the limits' sum), `categories`
/// (`{categoryId, limit?}`: added, or given that limit), `removeCategoryIds`,
/// `startDate` and `endDate` or `everyMonth`, `renewsMonthly`,
/// `alertLevels`, `note`. [all] are the user's categories.
class _BudgetDraft {
  _BudgetDraft(
    Map<String, dynamic> p,
    this.before,
    Iterable<CategoryRow> all,
  ) {
    final old = before?.budget;
    name = _optText(p['name'], 60) ?? old?.name ?? '';
    limits = {...?before?.limits};
    categoryIds = {...?before?.categoryIds};
    final remove = p['removeCategoryIds'] ?? const <Object?>[];
    final change = p['categories'] ?? const <Object?>[];
    if (remove is! List || change is! List) {
      throw AiApplyException('categories must be a list');
    }
    for (final v in remove) {
      final id = _int(v, 'removeCategoryIds');
      categoryIds.remove(id);
      limits.remove(id);
    }
    for (final c in change) {
      if (c is! Map) throw AiApplyException('categories must be objects');
      final id = _int(c['categoryId'], 'categoryId');
      categoryIds.add(id);
      if (c['limit'] != null) limits[id] = _money(c['limit'], 'limit');
    }
    counted = countedInMain(categoryIds, all);
    categoryIds.removeAll(counted.keys);
    counted.keys.forEach(limits.remove);
    // A total that was only the sum goes on being the sum.
    amount = p['amount'] != null
        ? _money(p['amount'], 'amount')
        : before == null || before!.totalIsSum
        ? null
        : old!.amount;
    if (p['everyMonth'] == true) {
      startDate = endDate = null;
    } else if (p['startDate'] != null || p['endDate'] != null) {
      startDate = _day(p['startDate'], 'startDate');
      endDate = _day(p['endDate'], 'endDate');
    } else {
      startDate = old?.startDate;
      endDate = old?.endDate;
    }
    final renews = p['renewsMonthly'];
    renewsMonthly =
        startDate != null &&
        (renews is bool ? renews : old?.renewsMonthly ?? false);
    levels = _levels(p['alertLevels']) ?? old?.alertLevelsPct ?? const [];
    note = p.containsKey('note') ? _optText(p['note'], 200) : old?.note;
  }

  final MultiBudget? before;
  late final String name;
  late final Set<int> categoryIds;
  late final Map<int, Money> limits;

  /// Left out, as [MultiBudgetsDb.saveMultiBudget] does: each counts in the
  /// main category it's given with.
  late final Map<int, int> counted;
  late final Money? amount;
  late final DateTime? startDate, endDate;
  late final bool renewsMonthly;
  late final List<int> levels;
  late final String? note;

  Money get total => amount ?? sumOfLimits(limits.values);
}

/// Applies an accepted suggestion with XPENC's own checks, and says what it
/// made for the AI app to see.
Future<Map<String, Object?>> applySuggestion(
  AppDatabase db,
  AiSuggestion s,
) async {
  final p = s.payload;
  switch (s.action) {
    case 'add_transaction':
      final type = TxType.values.asNameMap()[p['type']];
      if (type == null) throw AiApplyException('Unknown type ${p['type']}');
      final amount = _int(p['amount'], 'amount');
      if (amount <= 0) throw AiApplyException('The amount must be above zero');
      final accountId = _int(p['accountId'], 'accountId');
      final account = await db.watchAccount(accountId).first;
      if (account == null || account.isArchived) {
        throw AiApplyException('That account isn\'t in XPENC any more');
      }
      int? toAccountId;
      int? categoryId;
      if (type == TxType.transfer) {
        toAccountId = _optInt(p['toAccountId'], 'toAccountId');
        if (toAccountId == null || toAccountId == accountId) {
          throw AiApplyException('A transfer needs two different accounts');
        }
        final to = await db.watchAccount(toAccountId).first;
        if (to == null || to.isArchived) {
          throw AiApplyException('The account to transfer to isn\'t in XPENC');
        }
      } else {
        categoryId = _optInt(p['categoryId'], 'categoryId');
        if (categoryId != null) {
          final kind = type == TxType.income
              ? CategoryKind.income
              : CategoryKind.expense;
          final match = (await db.watchAllCategories().first).where(
            (c) => c.id == categoryId && !c.isArchived && c.kind == kind,
          );
          if (match.isEmpty) {
            throw AiApplyException(
              'That category isn\'t an ${kind.name} category in XPENC',
            );
          }
        }
      }
      final id = await db.addTransaction(
        type: type,
        amount: Money(amount),
        accountId: accountId,
        toAccountId: toAccountId,
        categoryId: categoryId,
        date: _day(p['date'], 'date'),
        payee: _optText(p['payee'], 80),
        note: _optText(p['note'], 300),
      );
      return {'transactionId': id};
    case 'add_reminder':
      final direction = ReminderDirection.values.asNameMap()[p['direction']];
      if (direction == null) {
        throw AiApplyException('direction must be pay or receive');
      }
      final title = _optText(p['title'], 60);
      if (title == null) throw AiApplyException('The reminder needs a title');
      final amount = _optInt(p['amount'], 'amount');
      final id = await db.addReminder(
        title: title,
        amount: amount == null ? null : Money(amount),
        direction: direction,
        dueDate: _day(p['dueDate'], 'dueDate'),
        notifyDaysBefore:
            (_optInt(p['notifyDaysBefore'], 'notifyDaysBefore') ?? 1).clamp(
              0,
              7,
            ),
      );
      return {'reminderId': id};
    case 'set_category_budget':
      final categoryId = _int(p['categoryId'], 'categoryId');
      await _checkBudgetCategories(db, {categoryId});
      final old = (await db.watchBudgets().first)
          .where((b) => b.categoryId == categoryId)
          .firstOrNull;
      final levels = _levels(p['alertLevels']);
      await db.upsertBudget(
        categoryId: categoryId,
        amount: _money(p['amount'], 'amount'),
        period: old?.period ?? BudgetPeriod.monthly,
        alertThresholdPct: old?.alertThresholdPct ?? 80,
        alertLevels: levels,
        note: p.containsKey('note') ? _optText(p['note'], 200) : old?.note,
      );
      return {'categoryId': categoryId};
    case 'add_budget' || 'update_budget':
      MultiBudget? before;
      if (s.action == 'update_budget') {
        final id = _int(p['id'], 'id');
        before = (await db.watchMultiBudgets().first)
            .where((b) => b.budget.id == id)
            .firstOrNull;
        if (before == null) {
          throw AiApplyException('That budget isn\'t in XPENC any more');
        }
      }
      final draft = _BudgetDraft(
        p,
        before,
        await db.watchAllCategories().first,
      );
      await _checkBudgetCategories(
        db,
        draft.categoryIds.difference(before?.categoryIds ?? const {}),
      );
      final id = await db.saveMultiBudget(
        id: before?.budget.id,
        name: draft.name,
        amount: draft.amount,
        categoryIds: draft.categoryIds,
        limits: draft.limits,
        iconKey: before?.budget.iconKey ?? 'other',
        colorValue: before?.budget.colorValue ?? _budgetColour,
        startDate: draft.startDate,
        endDate: draft.endDate,
        renewsMonthly: draft.renewsMonthly,
        alertLevels: draft.levels,
        note: draft.note,
      );
      return {'budgetId': id};
    case 'design_budget':
      return _applyDesign(db, p);
    case 'add_categories':
      return _applyCategories(db, p);
    default:
      return _applyMore(db, s);
  }
}

/// Only a money-out category the user still has can get a budget.
Future<void> _checkBudgetCategories(AppDatabase db, Set<int> ids) async {
  final open = {
    for (final c in await db.watchAllCategories().first)
      if (!c.isArchived && c.kind == CategoryKind.expense) c.id,
  };
  if (!open.containsAll(ids)) {
    throw AiApplyException('A budget needs money-out categories in XPENC');
  }
}

/// What accepting [s] would save, as label and value, read from the very
/// fields [applySuggestion] uses — the summary is only words from the server,
/// and this is what the user is saying yes to.
List<(String, String)> suggestionDetails(
  AiSuggestion s, {
  required Map<int, AccountRow> accounts,
  required Map<int, CategoryRow> categories,
  List<BudgetRow> categoryBudgets = const [],
  List<MultiBudget> budgets = const [],
  Map<int, PersonRow> people = const {},
  List<HoldingRow> holdings = const [],
}) {
  final p = s.payload;
  String account(Object? id) => accounts[id]?.name ?? tr('Not in XPENC');
  String amount(Object? raw, [String? code]) {
    if (raw is! num) return '${raw ?? '—'}';
    final money = Money(raw.toInt());
    return code == null
        ? MoneyFormat.symbol(money)
        : MoneyFormat.symbolIn(money, currencyForCode(code));
  }

  String day(Object? raw) {
    final d = DateTime.tryParse('$raw');
    return d == null ? '${raw ?? '—'}' : DateFormat('d MMM yyyy').format(d);
  }

  switch (s.action) {
    case 'add_transaction':
      final transfer = p['type'] == 'transfer';
      return [
        (
          tr('Type'),
          switch (p['type']) {
            'expense' => tr('Expense'),
            'income' => tr('Income'),
            'transfer' => tr('Transfer'),
            final other => '$other',
          },
        ),
        (
          tr('Amount'),
          amount(p['amount'], accounts[p['accountId']]?.currencyCode),
        ),
        (transfer ? tr('From') : tr('Account'), account(p['accountId'])),
        if (transfer)
          (tr('To'), account(p['toAccountId']))
        else
          (
            tr('Category'),
            p['categoryId'] == null
                ? tr('None')
                : categories[p['categoryId']]?.name ?? tr('Not in XPENC'),
          ),
        (tr('Date'), day(p['date'])),
        if (_optText(p['payee'], 80) case final payee?) (tr('Payee'), payee),
        if (_optText(p['note'], 300) case final note?) (tr('Note'), note),
      ];
    case 'add_reminder':
      return [
        (tr('Reminder'), _optText(p['title'], 60) ?? '—'),
        (
          tr('Type'),
          switch (p['direction']) {
            'pay' => tr('To pay'),
            'receive' => tr('To receive'),
            final other => '$other',
          },
        ),
        if (p['amount'] != null) (tr('Amount'), amount(p['amount'])),
        (tr('Due date'), day(p['dueDate'])),
      ];
    case 'set_category_budget':
      final old = categoryBudgets
          .where((b) => b.categoryId == p['categoryId'])
          .firstOrNull;
      return [
        (
          tr('Category'),
          categories[p['categoryId']]?.name ?? tr('Not in XPENC'),
        ),
        (
          tr('Budget'),
          _change(
            old == null ? null : amount(old.amount.paise),
            amount(p['amount']),
          ),
        ),
        if (p['alertLevels'] is List)
          (tr('Alert me at'), _percents(p['alertLevels'] as List)),
        if (p.containsKey('note'))
          (tr('Note'), _optText(p['note'], 200) ?? tr('None')),
      ];
    case 'add_budget' || 'update_budget':
      final before = s.action == 'add_budget'
          ? null
          : budgets.where((b) => b.budget.id == p['id']).firstOrNull;
      if (s.action == 'update_budget' && before == null) {
        return [(tr('Budget'), tr('Not in XPENC'))];
      }
      final _BudgetDraft d;
      try {
        d = _BudgetDraft(p, before, categories.values);
      } on AiApplyException catch (e) {
        return [(tr('Budget'), e.message)];
      }
      String name(int id) => categories[id]?.name ?? tr('Not in XPENC');
      String limit(Money? m) => m == null ? tr('None') : amount(m.paise);
      String period(DateTime? from, DateTime? to, bool renews) {
        if (from == null || to == null) return tr('Every month');
        final dates = '${day(from)} – ${day(to)}';
        return renews ? '${tr('Every month')}, $dates' : dates;
      }

      final old = before?.budget;
      return [
        (tr('Budget'), _change(old?.name, d.name)),
        // Only what changes, for one that's there already.
        for (final id in d.categoryIds)
          if (before == null ||
              !before.categoryIds.contains(id) ||
              before.limits[id] != d.limits[id])
            (
              name(id),
              _change(
                before != null && before.categoryIds.contains(id)
                    ? limit(before.limits[id])
                    : null,
                limit(d.limits[id]),
              ),
            ),
        for (final MapEntry(key: id, value: main) in d.counted.entries)
          (name(id), tr('Counted in {0}', [name(main)])),
        for (final id in before?.categoryIds ?? const <int>{})
          if (!d.categoryIds.contains(id) && !d.counted.containsKey(id))
            (name(id), tr('Removed')),
        (
          tr('Total limit'),
          _change(
            old == null ? null : amount(old.amount.paise),
            amount(d.total.paise),
          ),
        ),
        (
          tr('Time period'),
          _change(
            old == null
                ? null
                : period(old.startDate, old.endDate, old.renewsMonthly),
            period(d.startDate, d.endDate, d.renewsMonthly),
          ),
        ),
        if (p['alertLevels'] != null) (tr('Alert me at'), _percents(d.levels)),
        if (p.containsKey('note')) (tr('Note'), d.note ?? tr('None')),
      ];
    case 'design_budget':
      return _designDetails(p, categories.values, amount, day);
    case 'add_categories':
      return _categoryDetails(p, categories.values, budgets, amount);
    default:
      return _moreDetails(
        s,
        accounts: accounts,
        categories: categories,
        people: people,
        holdings: holdings,
        amount: amount,
        day: day,
      );
  }
}

/// "₹500 → ₹800", or just the new one when nothing was there or it's the same.
String _change(String? before, String after) =>
    before == null || before == after ? after : '$before → $after';

String _percents(List<Object?> levels) =>
    levels.isEmpty ? tr('None') : levels.map((l) => '$l%').join(', ');

/// [json]'s suggestions still waiting for an answer from this phone. None
/// about what AI apps may not write; they're back once they may.
Future<List<AiSuggestion>> waitingSuggestions(String? json) async {
  final all = parseSuggestions(json);
  if (all.isEmpty) return all;
  final access = await AiMemory.access();
  final answered = await AiMemory.answered();
  return [
    for (final s in all)
      if (!answered.contains(s.id) && s.permission(access) != AiWrite.off) s,
  ];
}

/// Puts in what the user allowed beforehand out of [waiting], one at a time,
/// and says how many went in and how many XPENC refused. The choices are read
/// again before each, so turning Auto off stops the rest; past
/// [aiAutoDailyLimit] in a day they wait to be asked about.
Future<({int added, int failed})> autoAcceptSuggestions(
  AppDatabase db,
  List<AiSuggestion> waiting,
) async {
  var added = 0, failed = 0;
  for (final s in waiting) {
    if (s.permission(await AiMemory.access()) != AiWrite.auto) continue;
    if (await AiMemory.autoCount(DateTime.now()) >= aiAutoDailyLimit) break;
    // Being accepted by hand this moment, or by another round.
    if (_answering.contains(s.id)) continue;
    if ((await AiMemory.answered()).contains(s.id)) continue;
    final error = await acceptSuggestion(db, s, auto: true);
    error == null ? added++ : failed++;
  }
  if (added > 0) await publishAiSnapshot(db);
  return (added: added, failed: failed);
}

/// Accepts [s]: applies it, then tells Connector (and through it the AI
/// app) how it went, and sends XPENC's new snapshot so the AI sees it.
/// Returns the error to show, or null when it went in.
///
/// Once per suggestion, whatever Connector still lists: the answer is
/// written down before the ledger is touched, so not even closing the app
/// halfway can lead to a second entry.
///
/// [auto] when the user allowed it beforehand: it's kept in the log.
Future<String?> acceptSuggestion(
  AppDatabase db,
  AiSuggestion s, {
  bool auto = false,
}) async {
  AiAnswer say(String status, Map<String, Object?> result) => AiAnswer(
    s.id,
    status,
    result: result,
    auto: auto,
    summary: auto ? s.summary : null,
    at: auto ? DateTime.now() : null,
  );
  if (!_answering.add(s.id)) return tr('Already answered');
  try {
    if ((await AiMemory.answered()).contains(s.id)) {
      return tr('Already answered');
    }
    await AiMemory.remember(
      say('failed', const {'error': 'XPENC closed before it finished'}),
    );
    AiAnswer answer;
    String? error;
    try {
      answer = say('applied', await applySuggestion(db, s));
    } on AiApplyException catch (e) {
      error = e.message;
      answer = say('failed', {'error': error});
    } on ArgumentError catch (e) {
      // XPENC's own validation (a category of the wrong kind, say).
      error = e.message?.toString() ?? 'XPENC refused it';
      answer = say('failed', {'error': error});
    } catch (e) {
      debugPrint('applying an AI suggestion failed: $e');
      error = tr('Something went wrong');
      answer = say('failed', const {'error': 'XPENC could not save it'});
    }
    await AiMemory.remember(answer);
    await deliverAnswers();
    if (error == null && !auto) await publishAiSnapshot(db);
    return error;
  } catch (e) {
    debugPrint('remembering an AI answer failed: $e');
    return tr('Something went wrong');
  } finally {
    _answering.remove(s.id);
  }
}

/// Being answered right now — a double tap, or two screens.
final _answering = <String>{};

/// False when it couldn't be written down; the suggestion then stays.
Future<bool> rejectSuggestion(AiSuggestion s) async {
  if (!_answering.add(s.id)) return true;
  try {
    if (!(await AiMemory.answered()).contains(s.id)) {
      await AiMemory.remember(AiAnswer(s.id, 'rejected'));
    }
    await deliverAnswers();
    return true;
  } catch (e) {
    debugPrint('remembering an AI answer failed: $e');
    return false;
  } finally {
    _answering.remove(s.id);
  }
}

/// Hands Connector every answer it hasn't taken yet; what it doesn't take
/// now goes on the next launch or resume.
Future<void> deliverAnswers() async {
  try {
    for (final a in await AiMemory.undelivered()) {
      // Still being applied: its real answer follows.
      if (_answering.contains(a.id) &&
          a.result?['error'] == 'XPENC closed before it finished') {
        continue;
      }
      if (await AiBridge.answer(a.id, a.status, a.result)) {
        await AiMemory.remember(a.asDelivered);
      }
    }
  } catch (e) {
    debugPrint('delivering AI answers failed: $e');
  }
}
