import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../../../data/database.dart';
import '../../../data/investments_db.dart';
import '../../../data/modes_db.dart';
import '../../../data/multi_budgets_db.dart';
import '../../../data/tables.dart';
import '../../budget_cycle.dart';
import '../../money.dart';
import '../../platform/platform_features.dart';
import '../dues/dues_feed.dart';
import 'ai_memory.dart';
import 'ai_requests.dart';

/// "Share with AI through CONECTR": what XPENC hands the Connector app for
/// AI apps — Claude, ChatGPT — to read, and the switch for it.
///
/// XPENC stays offline. Connector uploads this snapshot to the user's own
/// CONECTR account, where only AI apps the user approved can read it, and
/// brings their suggestions back (`ai_requests.dart`). Off by default.
///
/// The format, `xpenc-ai` v1, is CONECTR's
/// (`docs/superpowers/specs/2026-12-23-ai-mcp-design.md` there). Money is in
/// minor units, dates `YYYY-MM-DD`.
const aiSnapshotFormat = 'xpenc-ai';
const aiSnapshotVersion = 1;

/// How far back transactions go.
const aiSnapshotDays = 400;

/// The snapshot travels to Connector in one Binder call, which tops out
/// near 1 MB (UTF-16), so it stays under this many characters; the oldest
/// transactions are left out first.
const aiSnapshotMaxChars = 350000;

String _iso(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

/// A budget with what's been spent in its current period.
typedef AiBudget = ({BudgetRow budget, int spent});

/// A budget of its own, such as "2027", with what's been spent in its current
/// period — in all, and in each of its categories.
typedef AiOwnBudget = ({MultiBudget budget, int spent, Map<int, int> spentIn});

/// Pure: the snapshot as of [now]. [transactions] newest first.
///
/// Only what's in [modules] goes in. The rest is left empty rather than out:
/// CONECTR's server needs the lists there. Only `ownBudgets` is left out: with
/// it there, the server knows this XPENC shares budgets and takes changes to
/// them. Category names always go, since
/// budgets, transactions and suggestions mean nothing without them.
Map<String, Object?> buildAiSnapshot({
  required DateTime now,
  required String currency,
  required List<AccountRow> accounts,
  required List<CategoryRow> categories,
  required List<TransactionRow> transactions,
  Map<int, List<String>> tags = const {},
  List<AiBudget> budgets = const [],
  List<AiOwnBudget> ownBudgets = const [],
  List<RecurringRuleRow> rules = const [],
  Map<int, LoanDetailRow> loans = const {},
  Map<int, GoalDetailRow> goals = const {},
  List<({PersonRow person, Money balance, DateTime? due})> people = const [],
  List<Object?> dues = const [],
  Set<AiModule> modules = const {...AiModule.values},
  bool canSuggest = true,
  Map<String, Object?> more = const {},
}) {
  bool may(AiModule m) => modules.contains(m);
  final open = accounts.where((a) => !a.isArchived).toList();
  Map<String, Object?> tx(TransactionRow t) => {
    'id': t.id,
    'date': _iso(t.date),
    'type': t.type.name,
    'amount': t.amount.paise,
    'accountId': t.accountId,
    if (t.toAccountId != null) 'toAccountId': t.toAccountId,
    if (t.categoryId != null) 'categoryId': t.categoryId,
    if (t.payee != null) 'payee': t.payee,
    if (t.note != null && t.note!.trim().isNotEmpty) 'note': t.note,
    if (tags[t.id]?.isNotEmpty ?? false) 'tags': tags[t.id],
    if (t.currencyCode != null) 'currency': t.currencyCode,
  };

  final base = <String, Object?>{
    'format': aiSnapshotFormat,
    'version': aiSnapshotVersion,
    'updatedAt': now.millisecondsSinceEpoch,
    'currency': currency,
    // CONECTR's server refuses AI apps' suggestions while this is false,
    // rather than queueing ones XPENC wouldn't show.
    'canSuggest': canSuggest,
    ...more,
    'accounts': [
      // A loan's or goal's balance is its own module's to show.
      for (final a in open)
        if (may(AiModule.accounts) &&
            (a.type != AccountType.loan || may(AiModule.loans)) &&
            (a.type != AccountType.goal || may(AiModule.goals)))
          {
            'id': a.id,
            'name': a.name,
            'type': a.type.name,
            'balance': a.currentBalance.paise,
            if (a.currencyCode != null) 'currency': a.currencyCode,
          },
    ],
    'categories': [
      for (final c in categories)
        if (!c.isArchived)
          {
            'id': c.id,
            'name': c.name,
            'kind': c.kind.name,
            if (c.parentId != null) 'parent': c.parentId,
          },
    ],
    'budgets': [
      for (final b in budgets)
        if (may(AiModule.budgets) && b.budget.isActive)
          {
            'categoryId': b.budget.categoryId,
            'amount': b.budget.amount.paise,
            'period': b.budget.period.name,
            'spent': b.spent,
          },
    ],
    if (may(AiModule.budgets))
      'ownBudgets': [
        for (final (:budget, :spent, :spentIn) in ownBudgets)
          {
            'id': budget.budget.id,
            'name': budget.budget.name,
            'amount': budget.budget.amount.paise,
            'spent': spent,
            if (budget.budget.hasDates) ...{
              'startDate': _iso(budget.budget.startDate!),
              'endDate': _iso(budget.budget.endDate!),
            },
            'renewsMonthly':
                !budget.budget.hasDates || budget.budget.renewsMonthly,
            'alertLevels': budget.budget.alertLevelsPct,
            if (budget.budget.note != null) 'note': budget.budget.note,
            'categories': [
              for (final id in budget.categoryIds)
                {
                  'categoryId': id,
                  if (budget.limits[id] != null)
                    'limit': budget.limits[id]!.paise,
                  'spent': spentIn[id] ?? 0,
                },
            ],
          },
      ],
    'autoRules': [
      for (final r in rules)
        if (may(AiModule.autoRules))
          {
            'id': r.id,
            'name': r.name,
            'kind': r.kind.name,
            'amount': (r.promoAmount ?? r.amount).paise,
            'frequency': r.frequency.name,
            'nextDue': _iso(r.nextDueDate),
            'accountId': r.accountId,
            if (r.toAccountId != null) 'toAccountId': r.toAccountId,
            'active': r.isActive,
          },
    ],
    'loans': [
      for (final a in open)
        if (may(AiModule.loans) && a.type == AccountType.loan)
          {
            'accountId': a.id,
            'name': a.name,
            'outstanding': -a.currentBalance.paise,
            if (loans[a.id]?.emiAmount != null)
              'emi': loans[a.id]!.emiAmount!.paise,
            if (loans[a.id]?.interestRatePct != null)
              'ratePct': loans[a.id]!.interestRatePct,
            if (loans[a.id]?.tenureMonths != null)
              'tenureMonths': loans[a.id]!.tenureMonths,
            if (loans[a.id]?.startDate != null)
              'startDate': _iso(loans[a.id]!.startDate!),
          },
    ],
    'goals': [
      for (final a in open)
        if (may(AiModule.goals) &&
            a.type == AccountType.goal &&
            goals[a.id] != null)
          {
            'accountId': a.id,
            'name': a.name,
            'saved': a.currentBalance.paise,
            'target': goals[a.id]!.targetAmount.paise,
            if (goals[a.id]!.targetDate != null)
              'targetDate': _iso(goals[a.id]!.targetDate!),
          },
    ],
    'people': [
      for (final p in people)
        if (may(AiModule.people))
          {
            'id': p.person.id,
            'name': p.person.name,
            'balance': p.balance.paise,
            if (p.due != null) 'due': _iso(p.due!),
          },
    ],
    'dues': may(AiModule.dues) ? dues : const <Object?>[],
  };

  // Newest first, as many as fit.
  final since = DateTime(
    now.year,
    now.month,
    now.day,
  ).subtract(const Duration(days: aiSnapshotDays));
  final recent = [
    for (final t in transactions)
      if (may(AiModule.transactions) && !t.date.isBefore(since)) tx(t),
  ];
  final room = aiSnapshotMaxChars - jsonEncode(base).length - 32;
  var used = 0;
  var keep = 0;
  for (final t in recent) {
    final size = jsonEncode(t).length + 1;
    if (used + size > room) break;
    used += size;
    keep++;
  }
  return {...base, 'transactions': recent.sublist(0, keep)};
}

/// Pure: [period]'s current window containing [now]. A month is XPENC's own
/// budget month, from [startDay] (`Settings.budgetStartDay`); weeks start on
/// Monday, years on their first day.
({DateTime start, DateTime end}) budgetWindow(
  BudgetPeriod period,
  DateTime now,
  int startDay,
) {
  const tick = Duration(milliseconds: 1);
  final monday = DateTime(now.year, now.month, now.day - (now.weekday - 1));
  return switch (period) {
    BudgetPeriod.weekly => (
      start: monday,
      end: DateTime(monday.year, monday.month, monday.day + 7).subtract(tick),
    ),
    BudgetPeriod.monthly => budgetPeriodFor(
      budgetPeriodAnchorFor(now, startDay),
      startDay,
    ),
    BudgetPeriod.yearly => (
      start: DateTime(now.year),
      end: DateTime(now.year + 1).subtract(tick),
    ),
  };
}

/// What each budget's category and its sub-categories have had spent in the
/// current window — by the count Budgets itself uses, so split bills are in
/// it, refunds come off, and trips stay out.
Future<List<AiBudget>> budgetsWithSpend(AppDatabase db, DateTime now) async {
  final startDay = (await db.getSettings()).budgetStartDay;
  final categories = await db.watchAllCategories().first;
  final spends = <BudgetPeriod, Map<int, Money>>{};
  final out = <AiBudget>[];
  for (final b in await db.watchBudgets().first) {
    final window = budgetWindow(b.period, now, startDay);
    final spend = spends[b.period] ??= await db
        .watchSpendByCategory(window.start, window.end)
        .first;
    var spent = spend[b.categoryId]?.paise ?? 0;
    for (final c in categories) {
      if (c.parentId == b.categoryId && !c.isArchived) {
        spent += spend[c.id]?.paise ?? 0;
      }
    }
    out.add((budget: b, spent: spent));
  }
  return out;
}

/// The same for the budgets of their own, as Budgets counts them today.
Future<List<AiOwnBudget>> ownBudgetsWithSpend(
  AppDatabase db,
  DateTime now,
) async {
  final budgets = await db.watchMultiBudgets().first;
  if (budgets.isEmpty) return const [];
  final startDay = (await db.getSettings()).budgetStartDay;
  final all = await db.select(db.categories).get();
  final month = budgetPeriodAnchorFor(now, startDay);
  final out = <AiOwnBudget>[];
  for (final b in budgets) {
    final window = b.budget.windowFor(month, startDay);
    final spend = await db.watchSpendByCategory(window.start, window.end).first;
    int spentIn(Set<int> picked) => [
      for (final id in multiBudgetCoverage(picked, all)) spend[id]?.paise ?? 0,
    ].fold(0, (a, v) => a + v);
    out.add((
      budget: b,
      spent: spentIn(b.categoryIds),
      spentIn: {for (final id in b.categoryIds) id: spentIn({id})},
    ));
  }
  return out;
}

/// What each choice in Settings → CONECTR says to CONECTR: `writes`, the
/// modules AI apps may change and how (the server refuses the others);
/// `without`, the actions XPENC does without asking, which Connector then
/// doesn't announce; `taps`, the same for ORBTR's NFC tags.
Map<String, Object?> aiPermissions(AiAccess access) => {
  'writes': {
    for (final m in AiModule.values)
      if (access.writeFor(m) != AiWrite.off) m.name: access.writeFor(m).name,
  },
  'without': [
    for (final MapEntry(key: action, value: module)
        in AiSuggestion.applyActions.entries)
      if (access.writeFor(module) == AiWrite.auto &&
          !AiSuggestion.alwaysAsk.contains(action))
        action,
  ],
  // This XPENC takes `design_budget` and `add_categories`; older ones can
  // only refuse them.
  'canDesign': true,
  'canAddCategories': true,
  'taps': access.taps.name,
};

/// Trips, investments, payees and stats, as far as they're in [modules]. A
/// module that isn't has no key at all.
Future<Map<String, Object?>> aiExtras(
  AppDatabase db,
  DateTime now,
  Set<AiModule> modules,
) async {
  final out = <String, Object?>{};
  if (modules.contains(AiModule.trips)) {
    final spent = <int, int>{};
    final inTrips = await (db.select(
      db.transactions,
    )..where((t) => t.modeId.isNotNull())).get();
    for (final t in inTrips) {
      if (t.type != TxType.expense) continue;
      spent[t.modeId!] = (spent[t.modeId!] ?? 0) + t.amount.paise;
    }
    out['trips'] = [
      for (final m in await db.watchModes().first)
        {
          'id': m.id,
          'name': m.name,
          'status': m.status.name,
          if (m.startDate != null) 'startDate': _iso(m.startDate!),
          if (m.endDate != null) 'endDate': _iso(m.endDate!),
          if (m.budget != null) 'budget': m.budget!.paise,
          'spent': spent[m.id] ?? 0,
        },
    ];
  }
  if (modules.contains(AiModule.investments)) {
    final groups = {
      for (final g in await db.watchInvestmentGroups().first) g.id: g.name,
    };
    out['investments'] = [
      for (final h in await db.watchHoldings().first)
        {
          'id': h.id,
          'group': groups[h.groupId],
          'name': h.name,
          if (h.symbol != null) 'symbol': h.symbol,
          'quantity': h.quantity,
          'buyPrice': h.buyPrice,
          'currentPrice': h.currentPrice,
          'priceUpdatedAt': _iso(h.priceUpdatedAt),
          'realizedPnl': h.realizedPnl.paise,
          'closed': h.isClosed,
        },
    ];
  }
  if (modules.contains(AiModule.payees)) {
    final by = <String, ({int out, int into, int count, DateTime last})>{};
    final named = await (db.select(
      db.transactions,
    )..where((t) => t.payee.isNotNull())).get();
    for (final t in named) {
      if (!t.type.isIncomeOrExpense || t.payee!.isEmpty) continue;
      final was = by[t.payee!];
      final expense = t.type == TxType.expense;
      by[t.payee!] = (
        out: (was?.out ?? 0) + (expense ? t.amount.paise : 0),
        into: (was?.into ?? 0) + (expense ? 0 : t.amount.paise),
        count: (was?.count ?? 0) + 1,
        last: was == null || t.date.isAfter(was.last) ? t.date : was.last,
      );
    }
    final top = by.entries.toList()
      ..sort((a, b) => b.value.last.compareTo(a.value.last));
    out['payees'] = [
      for (final MapEntry(key: name, value: v) in top.take(300))
        {
          'name': name,
          'paid': v.out,
          'received': v.into,
          'count': v.count,
          'last': _iso(v.last),
        },
    ];
  }
  if (modules.contains(AiModule.stats)) {
    final startDay = (await db.getSettings()).budgetStartDay;
    final month = budgetPeriodAnchorFor(now, startDay);
    out['stats'] = [
      for (var i = 0; i < 12; i++)
        await () async {
          final p = budgetPeriodFor(
            DateTime(month.year, month.month - i),
            startDay,
          );
          final t = await db.reportTotals(p.start, p.end);
          return {
            'from': _iso(p.start),
            'to': _iso(p.end),
            'income': t.income.paise,
            'expense': t.expense.paise,
            'byCategory': [
              for (final e in t.expenseByCategory.entries)
                {'categoryId': e.key, 'spent': e.value.paise},
            ],
          };
        }(),
    ];
  }
  return out;
}

/// Keeps Connector in step with the switch — on launch, on resume and going
/// to the background. On: the snapshot. Off: the "delete it" Connector may
/// have missed when the switch was turned. Never for the duress decoy (the
/// caller checks). True when a snapshot was taken.
Future<bool> syncAiSharing(AppDatabase db) async {
  if (!PlatformFeatures.connectorFriendsApp) return false;
  if (await AiMemory.isOn()) return publishAiSnapshot(db);
  await stopSharingWithAi();
  return false;
}

/// Tells Connector to delete what AI apps could read. True once it has taken
/// that, or when it never had anything; otherwise [syncAiSharing] asks again.
Future<bool> stopSharingWithAi() async {
  if (!await AiMemory.mayBeShared()) return true;
  if (!await AiBridge.sendSnapshot(null)) return false;
  // Turned on again meanwhile: there is a copy after all.
  if (!await AiMemory.isOn()) await AiMemory.setShared(false);
  return true;
}

/// Reads what AI apps may see from [db] and hands it to Connector, if the
/// switch is on. Run on launch, resume and going to the background, like
/// the dues. Never for the duress decoy (the caller checks). True when
/// Connector took it.
Future<bool> publishAiSnapshot(AppDatabase db) async {
  if (!PlatformFeatures.connectorFriendsApp) return false;
  try {
    final access = await AiMemory.access();
    if (!access.read) return false;
    final now = DateTime.now();
    final settings = await db.getSettings();
    final accounts = await db.watchAccounts().first;
    final categories = await db.watchAllCategories().first;
    final since = DateTime(
      now.year,
      now.month,
      now.day,
    ).subtract(const Duration(days: aiSnapshotDays));
    final transactions = await db
        .watchTransactionsBetween(since, now.add(const Duration(days: 366)))
        .first;

    final tagNames = {for (final t in await db.watchTags().first) t.id: t.name};
    final tags = <int, List<String>>{};
    for (final tt in await db.watchAllTransactionTags().first) {
      final name = tagNames[tt.tagId];
      if (name != null) tags.putIfAbsent(tt.transactionId, () => []).add(name);
    }

    final budgets = await budgetsWithSpend(db, now);
    final ownBudgets = await ownBudgetsWithSpend(db, now);

    final balances = await db.watchAllPersonBalances().first;
    final entries = await db.watchAllPersonEntries().first;
    final people = [
      for (final p in await db.watchPersons().first)
        if (balances[p.id] case final balance? when !balance.isZero)
          (
            person: p,
            balance: balance,
            due: personDueDate(balance, [
              for (final e in entries)
                if (e.personId == p.id) e,
            ]),
          ),
    ];

    final rules = await db.watchRecurringRules().first;
    final feed = buildDuesFeed(
      now: now,
      reminders: await db.watchReminders().first,
      // A bill from an Auto payment is that module's to show, too.
      rules: access.modules.contains(AiModule.autoRules) ? rules : const [],
      cards: const [],
      people: const [],
      money: MoneyFormat.symbol,
    );

    final snapshot = buildAiSnapshot(
      now: now,
      currency: settings.currencyCode,
      accounts: accounts,
      categories: categories,
      transactions: transactions,
      tags: tags,
      budgets: budgets,
      ownBudgets: ownBudgets,
      rules: rules,
      loans: {
        for (final l in await db.watchLoanDetails().first) l.accountId: l,
      },
      goals: {
        for (final g in await db.watchGoalDetails().first) g.accountId: g,
      },
      people: people,
      dues: feed['dues'] as List<Object?>,
      modules: access.modules,
      canSuggest: access.suggest,
      more: {
        ...aiPermissions(access),
        ...await aiExtras(db, now, access.modules),
      },
    );
    if (!await AiMemory.isOn()) return false;
    await AiMemory.setShared(true);
    // Turned off while this was being read: don't put the copy back. A
    // module turned off meanwhile: start over without it.
    final latest = await AiMemory.access();
    if (!latest.read) return false;
    if (latest.signature != access.signature) {
      return await publishAiSnapshot(db);
    }
    return await AiBridge.sendSnapshot(jsonEncode(snapshot));
  } catch (e) {
    debugPrint('publishing the AI snapshot failed: $e');
    return false;
  }
}

/// "Let AI apps write" on or off. The copy says so too, so CONECTR's server
/// stops (or starts) taking AI apps' suggestions for XPENC, instead of
/// queueing ones the Review Inbox wouldn't show. True when Connector took
/// the new copy, or when nothing is shared.
Future<bool> setAiSuggest(AppDatabase db, bool on) =>
    _changeAiWrite(db, () => AiMemory.setSuggest(on));

/// What AI apps may do in [modules]; told on in the same way.
Future<bool> setAiWrite(
  AppDatabase db,
  Iterable<AiModule> modules,
  AiWrite write,
) => _changeAiWrite(db, () => AiMemory.setWrite(modules, write));

/// What an NFC tag tapped in ORBTR may do; told on in the same way.
Future<bool> setAiTaps(AppDatabase db, AiWrite write) =>
    _changeAiWrite(db, () => AiMemory.setTaps(write));

Future<bool> _changeAiWrite(
  AppDatabase db,
  Future<void> Function() change,
) async {
  await change();
  if (!await AiMemory.isOn()) return true;
  final sent = await publishAiSnapshot(db);
  if (sent) unawaited(AiBridge.sync());
  return sent;
}

/// `xpenc/connector`'s AI methods — see `ConnectorChannel.kt`.
abstract final class AiBridge {
  static const _channel = MethodChannel('xpenc/connector');

  /// Hands [json] to Connector; null tells it XPENC stopped sharing, so the
  /// server's copy is deleted. False without a Connector that knows AI.
  static Future<bool> sendSnapshot(String? json) =>
      _bool('publishAiSnapshot', json);

  /// Whether there's a platform side to ask at all, Connector or not.
  static Future<bool> present() async {
    if (!PlatformFeatures.connectorFriendsApp) return false;
    try {
      await _channel.invokeMethod<String>('aiRequests');
      return true;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return true;
    }
  }

  /// The suggestions waiting, as Connector last read them (`requests.json`).
  static Future<String?> requests() async {
    if (!PlatformFeatures.connectorFriendsApp) return null;
    try {
      return await _channel.invokeMethod<String>('aiRequests');
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
  }

  /// What the user did with suggestion [id]: `applied`, `rejected` or
  /// `failed`, with an optional [result] for the AI app to read.
  static Future<bool> answer(
    String id,
    String status, [
    Map<String, Object?>? result,
  ]) => _bool('aiAnswer', {
    'id': id,
    'status': status,
    'result': result == null ? null : jsonEncode(result),
  });

  /// Asks Connector for a fresh round — XPENC opening, say.
  static Future<bool> sync() => _bool('aiSync', null);

  /// Connector opened XPENC from an AI suggestion's notification: the
  /// suggestion the user tapped Accept on (with Connector's one-time token),
  /// or `accept: null` for the list. Null otherwise; taken once.
  static Future<({String? accept, String? token})?> takeLaunch() async {
    if (!PlatformFeatures.connectorFriendsApp) return null;
    try {
      final m = await _channel.invokeMapMethod<String, Object?>('aiLaunch');
      if (m == null) return null;
      return (accept: m['accept'] as String?, token: m['token'] as String?);
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
  }

  /// True when Connector issued [token] for accepting [id] (once, and only
  /// for a few minutes): the Accept really was tapped on its notification.
  static Future<bool> confirmAccept(String id, String token) =>
      _bool('aiConfirmAccept', {'id': id, 'token': token});

  static Future<bool> _bool(String method, Object? args) async {
    if (!PlatformFeatures.connectorFriendsApp) return false;
    try {
      return await _channel.invokeMethod<bool>(method, args) ?? false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }
}
