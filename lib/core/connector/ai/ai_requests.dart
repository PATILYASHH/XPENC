import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:intl/intl.dart';

import '../../../data/database.dart';
import '../../../data/tables.dart';
import '../../currency.dart';
import '../../l10n/l10n.dart';
import '../../money.dart';
import 'ai_memory.dart';
import 'ai_snapshot.dart';

/// A change an AI app suggested through CONECTR, waiting for the user.
/// Nothing happens until they accept it here.
class AiSuggestion {
  const AiSuggestion({
    required this.id,
    required this.action,
    required this.payload,
    required this.summary,
    this.createdAt,
  });

  final String id;

  /// `add_transaction` or `add_reminder`; anything else is offered as
  /// "can't do this here" and only rejected.
  final String action;
  final Map<String, dynamic> payload;

  /// One line, written by CONECTR's server: "Add expense ₹450 at Zomato…".
  final String summary;
  final DateTime? createdAt;

  bool get supported => applyActions.contains(action);

  static const applyActions = {'add_transaction', 'add_reminder'};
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
    default:
      throw AiApplyException('XPENC can\'t do "${s.action}" yet');
  }
}

/// What accepting [s] would save, as label and value, read from the very
/// fields [applySuggestion] uses — the summary is only words from the server,
/// and this is what the user is saying yes to.
List<(String, String)> suggestionDetails(
  AiSuggestion s, {
  required Map<int, AccountRow> accounts,
  required Map<int, CategoryRow> categories,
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
    default:
      return const [];
  }
}

/// [json]'s suggestions still waiting for an answer from this phone. None
/// while AI apps may not suggest entries; they're back once they may.
Future<List<AiSuggestion>> waitingSuggestions(String? json) async {
  final all = parseSuggestions(json);
  if (all.isEmpty) return all;
  if (!(await AiMemory.access()).suggest) return const [];
  final answered = await AiMemory.answered();
  return [
    for (final s in all)
      if (!answered.contains(s.id)) s,
  ];
}

/// Accepts [s]: applies it, then tells Connector (and through it the AI
/// app) how it went, and sends XPENC's new snapshot so the AI sees it.
/// Returns the error to show, or null when it went in.
///
/// Once per suggestion, whatever Connector still lists: the answer is
/// written down before the ledger is touched, so not even closing the app
/// halfway can lead to a second entry.
Future<String?> acceptSuggestion(AppDatabase db, AiSuggestion s) async {
  if (!_answering.add(s.id)) return tr('Already answered');
  try {
    if ((await AiMemory.answered()).contains(s.id)) {
      return tr('Already answered');
    }
    await AiMemory.remember(
      AiAnswer(
        s.id,
        'failed',
        result: const {'error': 'XPENC closed before it finished'},
      ),
    );
    AiAnswer answer;
    String? error;
    try {
      answer = AiAnswer(s.id, 'applied', result: await applySuggestion(db, s));
    } on AiApplyException catch (e) {
      error = e.message;
      answer = AiAnswer(s.id, 'failed', result: {'error': error});
    } on ArgumentError catch (e) {
      // XPENC's own validation (a category of the wrong kind, say).
      error = e.message?.toString() ?? 'XPENC refused it';
      answer = AiAnswer(s.id, 'failed', result: {'error': error});
    } catch (e) {
      debugPrint('applying an AI suggestion failed: $e');
      error = tr('Something went wrong');
      answer = AiAnswer(
        s.id,
        'failed',
        result: const {'error': 'XPENC could not save it'},
      );
    }
    await AiMemory.remember(answer);
    await deliverAnswers();
    if (error == null) await publishAiSnapshot(db);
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
