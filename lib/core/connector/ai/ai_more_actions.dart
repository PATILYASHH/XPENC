part of 'ai_requests.dart';

// What AI apps may write besides entries, reminders and budgets: one new
// account, loan, goal, person entry, Auto payment, trip or holding, a
// holding's price, a payee's name. Nothing here deletes.

/// The colour and icon each starts with; the user changes them in XPENC.
const _newColour = 0xFF2563EB;

String _name(Object? v, String field, int max) =>
    _optText(v, max) ?? (throw AiApplyException('$field is missing'));

double _number(Object? v, String field) {
  if (v is num && v.isFinite && v >= 0) return v.toDouble();
  throw AiApplyException('$field must be a number of zero or more');
}

/// Accounts an AI app can make: ones that need nothing linked or set up.
const _accountTypes = {
  'cash': AccountType.cash,
  'bank': AccountType.bank,
  'prepaidBalance': AccountType.prepaidBalance,
};

Future<Map<String, Object?>> _applyMore(AppDatabase db, AiSuggestion s) async {
  final p = s.payload;
  Money? optMoney(String field) =>
      p[field] == null ? null : _money(p[field], field);
  DateTime? optDay(String field) =>
      p[field] == null ? null : _day(p[field], field);
  Future<int> openAccount(Object? v) async {
    final id = _int(v, 'accountId');
    final a = await db.watchAccount(id).first;
    if (a == null || a.isArchived) {
      throw AiApplyException('That account isn\'t in XPENC any more');
    }
    return id;
  }

  switch (s.action) {
    case 'add_account':
      final type = _accountTypes[p['type']];
      if (type == null) throw AiApplyException('Unknown type ${p['type']}');
      return {
        'accountId': await db.addAccount(
          name: _name(p['name'], 'name', 40),
          type: type,
          colorValue: _newColour,
          iconKey: type == AccountType.bank ? 'bank' : 'cash',
          openingBalance: Money(_optInt(p['balance'], 'balance') ?? 0),
        ),
      };
    case 'add_loan':
      final rate = p['ratePct'];
      return {
        'accountId': await db.addLoan(
          name: _name(p['name'], 'name', 40),
          principal: _money(p['principal'], 'principal'),
          colorValue: _newColour,
          iconKey: 'loan',
          emiAmount: optMoney('emi'),
          interestRatePct: rate == null ? null : _number(rate, 'ratePct'),
          tenureMonths: _optInt(p['tenureMonths'], 'tenureMonths'),
          startDate: optDay('startDate'),
        ),
      };
    case 'add_goal':
      return {
        'accountId': await db.addGoal(
          name: _name(p['name'], 'name', 40),
          targetAmount: _money(p['target'], 'target'),
          targetDate: optDay('targetDate'),
          colorValue: _newColour,
          iconKey: 'savings',
        ),
      };
    case 'add_person_entry':
      final direction = PersonDirection.values.asNameMap()[p['direction']];
      if (direction == null) {
        throw AiApplyException('direction must be theyOwe or iOwe');
      }
      final amount = _money(p['amount'], 'amount');
      final date = _day(p['date'], 'date');
      final dueDate = optDay('dueDate');
      final accountId = p['accountId'] == null
          ? null
          : await openAccount(p['accountId']);
      final person = _personIn(p, await db.watchPersons().first);
      return db.transaction(() async {
        final personId =
            person?.id ?? await db.addPerson(_name(p['person'], 'person', 60));
        return {
          'personId': personId,
          'entryId': await db.addPersonEntry(
            personId: personId,
            direction: direction,
            amount: amount,
            date: date,
            dueDate: dueDate,
            accountId: accountId,
            note: _optText(p['note'], 300),
          ),
        };
      });
    case 'add_auto_rule':
      final kind = CategoryKind.values.asNameMap()[p['kind']];
      final every = RecurringFrequency.values.asNameMap()[p['frequency']];
      if (kind == null || every == null) {
        throw AiApplyException('kind or frequency isn\'t one XPENC knows');
      }
      final startsOn = _day(p['startsOn'], 'startsOn');
      final now = DateTime.now();
      // One from the past would post every entry since at once.
      if (startsOn.isBefore(DateTime(now.year, now.month, now.day))) {
        throw AiApplyException('startsOn must be today or later');
      }
      return {
        'ruleId': await db.addRecurringRule(
          name: _name(p['name'], 'name', 60),
          kind: kind,
          amount: _money(p['amount'], 'amount'),
          accountId: await openAccount(p['accountId']),
          categoryId: _int(p['categoryId'], 'categoryId'),
          frequency: every,
          startsOn: startsOn,
          payee: _optText(p['payee'], 80),
          note: _optText(p['note'], 300),
        ),
      };
    case 'add_trip':
      return {
        'tripId': await db.addMode(
          name: _name(p['name'], 'name', 40),
          iconKey: 'travel',
          colorValue: _newColour,
          startDate: optDay('startDate'),
          endDate: optDay('endDate'),
          budget: optMoney('budget'),
        ),
      };
    case 'add_holding':
      final group = _name(p['group'], 'group', 40);
      final name = _name(p['name'], 'name', 60);
      final quantity = _number(p['quantity'], 'quantity');
      final buyPrice = _number(p['buyPrice'], 'buyPrice');
      final price = p['currentPrice'];
      final currentPrice = price == null
          ? null
          : _number(price, 'currentPrice');
      final boughtAt = _day(p['boughtAt'], 'boughtAt');
      final groups = await db.watchInvestmentGroups().first;
      final existing = groups
          .where((g) => g.name.toLowerCase() == group.toLowerCase())
          .firstOrNull;
      return db.transaction(() async {
        final groupId =
            existing?.id ??
            await db.addInvestmentGroup(
              name: group,
              colorValue: _newColour,
              iconKey: 'stocks',
            );
        return {
          'holdingId': await db.addHolding(
            groupId: groupId,
            name: name,
            symbol: _optText(p['symbol'], 20),
            quantity: quantity,
            buyPrice: buyPrice,
            currentPrice: currentPrice,
            boughtAt: boughtAt,
            note: _optText(p['note'], 300),
          ),
        };
      });
    case 'update_holding_price':
      final id = _int(p['id'], 'id');
      final price = _number(p['price'], 'price');
      final held = (await db.watchHoldings().first).where(
        (h) => h.id == id && !h.isClosed,
      );
      if (held.isEmpty) {
        throw AiApplyException('That holding isn\'t in XPENC any more');
      }
      await db.updateHoldingPrice(id, price);
      return {'holdingId': id};
    case 'rename_payee':
      final from = p['from'];
      final to = _name(p['to'], 'to', 80);
      final used =
          from is String &&
          await (db.select(db.transactions)
                    ..where((t) => t.payee.equals(from))
                    ..limit(1))
                  .getSingleOrNull() !=
              null;
      if (!used) throw AiApplyException('No entry names that payee');
      await db.renamePayee(from: from, to: to);
      return {'payee': to};
    default:
      throw AiApplyException('XPENC can\'t do "${s.action}" yet');
  }
}

/// The person an entry is for: by id, or the one with that very name. Null
/// for someone new.
PersonRow? _personIn(Map<String, dynamic> p, Iterable<PersonRow> people) {
  if (p['personId'] != null) {
    final id = _int(p['personId'], 'personId');
    return people.where((x) => x.id == id).firstOrNull ??
        (throw AiApplyException('That person isn\'t in XPENC any more'));
  }
  final name = _name(p['person'], 'person', 60).toLowerCase();
  final same = people.where((x) => x.name.trim().toLowerCase() == name);
  if (same.length > 1) {
    throw AiApplyException('More than one person has that name');
  }
  return same.firstOrNull;
}

List<(String, String)> _moreDetails(
  AiSuggestion s, {
  required Map<int, AccountRow> accounts,
  required Map<int, CategoryRow> categories,
  required Map<int, PersonRow> people,
  required List<HoldingRow> holdings,
  required String Function(Object? raw, [String? code]) amount,
  required String Function(Object? raw) day,
}) {
  final p = s.payload;
  String text(String field) => _optText(p[field], 300) ?? '—';
  (String, String)? when(String field, String label) =>
      p[field] == null ? null : (label, day(p[field]));
  (String, String)? sum(String field, String label) =>
      p[field] == null ? null : (label, amount(p[field]));
  (String, String)? words(String field, String label) =>
      _optText(p[field], 300) == null ? null : (label, text(field));
  switch (s.action) {
    case 'add_account':
      return [
        (tr('New account'), text('name')),
        (
          tr('Type'),
          switch (p['type']) {
            'cash' => tr('Cash'),
            'bank' => tr('Bank'),
            'prepaidBalance' => tr('Prepaid balance'),
            final other => '$other',
          },
        ),
        (tr('Balance'), amount(p['balance'] ?? 0)),
      ];
    case 'add_loan':
      return [
        (tr('New loan'), text('name')),
        (tr('Amount'), amount(p['principal'])),
        ?sum('emi', tr('EMI')),
        if (p['ratePct'] != null) (tr('Interest'), '${p['ratePct']}%'),
        if (p['tenureMonths'] != null)
          (tr('Months'), '${p['tenureMonths']}'),
        ?when('startDate', tr('Start date')),
      ];
    case 'add_goal':
      return [
        (tr('New goal'), text('name')),
        (tr('Target'), amount(p['target'])),
        ?when('targetDate', tr('Target date')),
      ];
    case 'add_person_entry':
      String person;
      try {
        person =
            _personIn(p, people.values)?.name ??
            tr('{0} (new)', [text('person')]);
      } on AiApplyException catch (e) {
        person = e.message;
      }
      return [
        (tr('Person'), person),
        (
          tr('Type'),
          switch (p['direction']) {
            'theyOwe' => tr('They owe you'),
            'iOwe' => tr('You owe them'),
            final other => '$other',
          },
        ),
        (tr('Amount'), amount(p['amount'])),
        (tr('Date'), day(p['date'])),
        ?when('dueDate', tr('Due date')),
        (
          tr('Account'),
          p['accountId'] == null
              ? tr('None')
              : accounts[p['accountId']]?.name ?? tr('Not in XPENC'),
        ),
        ?words('note', tr('Note')),
      ];
    case 'add_auto_rule':
      return [
        (tr('New Auto payment'), text('name')),
        (
          tr('Type'),
          p['kind'] == 'income' ? tr('Income') : tr('Expense'),
        ),
        (
          tr('Amount'),
          amount(p['amount'], accounts[p['accountId']]?.currencyCode),
        ),
        (
          tr('Repeats'),
          switch (p['frequency']) {
            'daily' => tr('Every day'),
            'weekly' => tr('Every week'),
            'biweekly' => tr('Every 2 weeks'),
            'monthly' => tr('Every month'),
            'yearly' => tr('Every year'),
            final other => '$other',
          },
        ),
        (tr('Starts'), day(p['startsOn'])),
        (
          tr('Account'),
          accounts[p['accountId']]?.name ?? tr('Not in XPENC'),
        ),
        (
          tr('Category'),
          categories[p['categoryId']]?.name ?? tr('Not in XPENC'),
        ),
        ?words('payee', tr('Payee')),
        ?words('note', tr('Note')),
      ];
    case 'add_trip':
      return [
        (tr('New trip'), text('name')),
        ?when('startDate', tr('First day')),
        ?when('endDate', tr('Last day')),
        ?sum('budget', tr('Budget')),
      ];
    case 'add_holding':
      return [
        (tr('New holding'), text('name')),
        (tr('Group'), text('group')),
        ?words('symbol', tr('Symbol')),
        (tr('Quantity'), '${p['quantity'] ?? '—'}'),
        (tr('Bought at'), '${p['buyPrice'] ?? '—'}'),
        if (p['currentPrice'] != null)
          (tr('Price now'), '${p['currentPrice']}'),
        (tr('Date'), day(p['boughtAt'])),
        ?words('note', tr('Note')),
      ];
    case 'update_holding_price':
      final held = holdings.where((h) => h.id == p['id']).firstOrNull;
      return [
        (tr('Holding'), held?.name ?? tr('Not in XPENC')),
        (
          tr('Price'),
          _change(
            held == null ? null : '${held.currentPrice}',
            '${p['price'] is num ? (p['price'] as num).toDouble() : p['price']}',
          ),
        ),
      ];
    case 'rename_payee':
      return [
        (tr('Payee'), '${text('from')} → ${text('to')}'),
        (tr('Changes'), tr('Every past entry with this payee')),
      ];
    default:
      return const [];
  }
}
