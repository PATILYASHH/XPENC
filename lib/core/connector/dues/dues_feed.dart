import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../../../data/database.dart';
import '../../../data/tables.dart';
import '../../money.dart';
import '../../platform/platform_features.dart';

/// XPENC's upcoming dues, for PLANR's reminders — "Send dues to PLANR" in
/// Settings → Notifications.
///
/// XPENC and PLANR are both offline; the Connector app sits between them.
/// XPENC hands this feed to Connector (`XpencProvider.call("dues")`), and
/// PLANR reads it back from Connector (`PlanrProvider`) and keeps one
/// reminder per due. Only what a reminder needs goes out — a name, an
/// amount, a date — never balances, accounts or the ledger.
///
/// ```json
/// {"format": "xpenc-dues", "version": 1, "updatedAt": 1764480000000,
///  "dues": [{"key": "bill:5", "kind": "bill", "title": "Netflix",
///            "amount": "₹649", "direction": "pay", "due": "2026-12-05",
///            "notifyDaysBefore": 3}]}
/// ```
///
/// `key` is stable per thing (`reminder:<id>`, `bill:<ruleId>`,
/// `card:<accountId>`, `emi:<loanId>`, `lent:<personId>`…), so PLANR updates a reminder
/// rather than adding another when a date moves.
///
/// An Auto rule paying into a loan or a goal also carries `"into": "loan"`
/// (its EMI) or `"goal"`, and `"account"`, that loan's or goal's name. A loan
/// with an EMI but no Auto rule goes out as `kind: "emi"`, due on its start
/// date's day each month. Kept in step with PLANR's
/// `connect/XpencDues.kt`.
const duesFeedFormat = 'xpenc-dues';
const duesFeedVersion = 1;

/// How far ahead dues go out. Overdue ones always do.
const duesHorizon = Duration(days: 62);

/// A card's bill, worked out from its statement and due days.
typedef CardDue = ({
  int accountId,
  String name,
  DateTime due,
  int notifyDaysBefore,
});

/// A loan's EMI with no Auto rule paying it: [due] is the next one.
typedef LoanDue = ({int accountId, String name, Money? emi, DateTime due});

/// What an Auto rule pays into, when it's a loan or a goal.
typedef RuleTarget = ({bool loan, String name});

/// A person's balance with a due date: `+` they owe you, `-` you owe them.
typedef PersonDue = ({int personId, String name, Money balance, DateTime? due});

/// Pure: the feed for these rows, as of [now]. [money] formats an amount
/// the way XPENC shows it.
Map<String, Object?> buildDuesFeed({
  required DateTime now,
  required List<ReminderRow> reminders,
  required List<RecurringRuleRow> rules,
  required List<CardDue> cards,
  required List<PersonDue> people,
  required String Function(Money) money,
  List<LoanDue> loans = const [],
  Map<int, RuleTarget> targets = const {},
}) {
  final today = DateTime(now.year, now.month, now.day);
  final until = today.add(duesHorizon);
  bool inRange(DateTime d) => !_day(d).isAfter(until);

  final dues = <Map<String, Object?>>[];
  void add(
    String key,
    String kind,
    String title,
    Money? amount,
    bool receive,
    DateTime due,
    int notify, {
    RuleTarget? into,
  }) {
    dues.add({
      'key': key,
      'kind': kind,
      'title': title,
      if (amount != null) 'amount': money(amount),
      'direction': receive ? 'receive' : 'pay',
      'due': _iso(due),
      'notifyDaysBefore': notify.clamp(0, 7),
      if (into != null) 'into': into.loan ? 'loan' : 'goal',
      if (into != null) 'account': into.name,
    });
  }

  for (final r in reminders) {
    final open =
        r.status == ReminderStatus.open || r.status == ReminderStatus.snoozed;
    if (!open) continue;
    if (!inRange(r.dueDate)) continue;
    add(
      'reminder:${r.id}',
      'reminder',
      r.title,
      r.amount,
      r.direction == ReminderDirection.receive,
      r.dueDate,
      r.notifyDaysBefore,
    );
  }
  for (final r in rules) {
    if (!r.isActive || !inRange(r.nextDueDate)) continue;
    final income = r.toAccountId == null && r.kind == CategoryKind.income;
    // A card-bill rule pays whatever the statement says: no fixed amount.
    final amount = r.payCardStatement ? null : (r.promoAmount ?? r.amount);
    add(
      'bill:${r.id}',
      income ? 'income' : 'bill',
      r.name,
      amount,
      income,
      r.nextDueDate,
      r.notifyDaysBefore,
      into: income ? null : targets[r.toAccountId],
    );
  }
  for (final l in loans) {
    if (!inRange(l.due)) continue;
    add('emi:${l.accountId}', 'emi', l.name, l.emi, false, l.due, 3);
  }
  for (final c in cards) {
    if (!inRange(c.due)) continue;
    add(
      'card:${c.accountId}',
      'card',
      c.name,
      null,
      false,
      c.due,
      c.notifyDaysBefore,
    );
  }
  for (final p in people) {
    final due = p.due;
    if (due == null || p.balance.isZero || !inRange(due)) continue;
    final theyOwe = !p.balance.isNegative;
    add(
      '${theyOwe ? 'lent' : 'borrowed'}:${p.personId}',
      theyOwe ? 'lent' : 'borrowed',
      p.name,
      theyOwe ? p.balance : -p.balance,
      theyOwe,
      due,
      1,
    );
  }
  dues.sort((a, b) => (a['due'] as String).compareTo(b['due'] as String));

  return {
    'format': duesFeedFormat,
    'version': duesFeedVersion,
    'updatedAt': now.millisecondsSinceEpoch,
    'dues': dues,
  };
}

/// Pure: when a person's balance is due — the earliest due date among the
/// entries on the side they're owed on. Null when none has one.
DateTime? personDueDate(Money balance, List<PersonEntryRow> entries) {
  if (balance.isZero) return null;
  final side = balance.isNegative
      ? PersonDirection.iOwe
      : PersonDirection.theyOwe;
  DateTime? earliest;
  for (final e in entries) {
    final d = e.dueDate;
    if (e.direction != side || d == null) continue;
    if (earliest == null || d.isBefore(earliest)) earliest = d;
  }
  return earliest;
}

/// Pure: a loan's next EMI on or after [today] — on its [start] date's day
/// each month, snapped to a shorter month's last day. The first one is
/// [start] itself while that's still ahead.
DateTime nextEmiDate(DateTime start, DateTime today) {
  final from = _day(today);
  final first = _day(start);
  if (!first.isBefore(from)) return first;
  DateTime on(int year, int month) {
    final last = DateTime(year, month + 1, 0).day;
    return DateTime(year, month, start.day > last ? last : start.day);
  }

  final thisMonth = on(from.year, from.month);
  return thisMonth.isBefore(from) ? on(from.year, from.month + 1) : thisMonth;
}

DateTime _day(DateTime d) => DateTime(d.year, d.month, d.day);

String _iso(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

/// Reads what's due from [db] and hands it to Connector, if the user turned
/// "Send dues to PLANR" on. Quiet everywhere else (no Connector, web, iOS).
/// Run on launch, on resume, and when XPENC goes to the background, so
/// PLANR sees a reminder added a moment ago. True when Connector took them.
Future<bool> publishDues(AppDatabase db) async {
  if (!PlatformFeatures.connectorFriendsApp) return false;
  try {
    final settings = await db.getSettings();
    if (!settings.shareDuesWithPlanr) return false;
    final now = DateTime.now();

    final rules = await db.watchRecurringRules().first;
    final paysItself = {
      for (final r in rules)
        if (r.payCardStatement && r.isActive) r.toAccountId,
    };
    final cards = <CardDue>[];
    for (final d in await db.allCreditCardDetails()) {
      if (paysItself.contains(d.accountId)) continue;
      final account = await db.watchAccount(d.accountId).first;
      cards.add((
        accountId: d.accountId,
        name: account?.name ?? 'Credit card',
        due: AppDatabase.creditCardNextDueDate(
          today: now,
          statementDay: d.statementDay,
          dueDay: d.dueDay,
        ),
        notifyDaysBefore: d.notifyDaysBefore,
      ));
    }

    // Loans and goals an Auto rule pays into, and loans no rule pays: those
    // send their EMI on their own.
    final accounts = {for (final a in await db.watchAccounts().first) a.id: a};
    final targets = <int, RuleTarget>{
      for (final a in accounts.values)
        if (a.type == AccountType.loan || a.type == AccountType.goal)
          a.id: (loan: a.type == AccountType.loan, name: a.name),
    };
    final paidByRule = {
      for (final r in rules)
        if (r.isActive && r.toAccountId != null) r.toAccountId,
    };
    final loans = <LoanDue>[
      for (final d in await db.watchLoanDetails().first)
        if (accounts[d.accountId] case final a?
            when a.currentBalance.isNegative &&
                !paidByRule.contains(a.id) &&
                (d.emiAmount != null || d.startDate != null))
          (
            accountId: a.id,
            name: a.name,
            emi: d.emiAmount,
            due: nextEmiDate(d.startDate ?? a.createdAt, now),
          ),
    ];

    final balances = await db.watchAllPersonBalances().first;
    final entries = await db.watchAllPersonEntries().first;
    final people = <PersonDue>[
      for (final p in await db.watchPersons().first)
        if (balances[p.id] case final balance? when !balance.isZero)
          (
            personId: p.id,
            name: p.name,
            balance: balance,
            due: personDueDate(balance, [
              for (final e in entries)
                if (e.personId == p.id) e,
            ]),
          ),
    ];

    final feed = buildDuesFeed(
      now: now,
      reminders: await db.watchReminders().first,
      rules: rules,
      cards: cards,
      people: people,
      money: MoneyFormat.symbol,
      loans: loans,
      targets: targets,
    );
    return await DuesBridge.send(jsonEncode(feed));
  } catch (e) {
    debugPrint('publishing dues failed: $e');
    return false;
  }
}

/// `xpenc/connector`'s `publishDues` — see `ConnectorChannel.kt`.
abstract final class DuesBridge {
  static const _channel = MethodChannel('xpenc/connector');

  /// Hands [json] to Connector; null tells it XPENC stopped sharing, so
  /// PLANR clears its XPENC reminders. False without a Connector that knows
  /// about dues.
  static Future<bool> send(String? json) async {
    if (!PlatformFeatures.connectorFriendsApp) return false;
    try {
      return await _channel.invokeMethod<bool>('publishDues', json) ?? false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }
}
