import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/group_split_math.dart';
import '../../core/money.dart';
import '../../core/platform/outgoing_file.dart';
import '../../data/database.dart';
import '../../data/mode_providers.dart';
import '../../data/modes_db.dart';
import '../../data/providers.dart';
import '../share/share_files.dart';
import '../../core/l10n/l10n.dart';

/// Sends a trip as a .csv to open in a spreadsheet or pass to the group
/// (GitHub #251). See [modeCsv].
Future<void> exportModeCsv(
  BuildContext context,
  WidgetRef ref,
  ModeRow mode,
) async {
  final messenger = ScaffoldMessenger.of(context);
  try {
    final db = ref.read(dbProvider);
    final groupId = mode.groupId;
    final csv = modeCsv(
      mode: mode,
      transactions: await db.watchModeTransactions(mode.id).first,
      expenses: groupId == null
          ? const []
          : await db.watchGroupExpenses(groupId).first,
      shares: groupId == null
          ? const []
          : await db.watchGroupExpenseShares(groupId).first,
      members: ref.read(modeGroupViewProvider(mode.id)).members,
      balances: ref.read(modeSettleProvider(mode.id)).net,
      accounts: {
        for (final a in ref.read(accountMapProvider).values) a.id: a.name,
      },
      categories: {
        for (final c in ref.read(categoryMapProvider).values) c.id: c.name,
      },
      persons: {
        for (final p in ref.read(allPersonsByIdProvider).values) p.id: p.name,
      },
    );
    await OutgoingFile(
      name: '${shareFileStem(mode.name)}.csv',
      bytes: utf8.encode(csv),
      mimeType: 'text/csv',
    ).deliver(subject: tr('{0} · every transaction', [mode.name]));
  } catch (e) {
    messenger.showSnackBar(
      SnackBar(content: Text(tr('Could not export: {0}', [e]))),
    );
  }
}

/// A trip as CSV, in three blocks a spreadsheet opens as-is: every
/// transaction in it; every split bill with who paid and each person's
/// part, a column each; and each person's paid, part and balance.
/// Amounts are plain numbers in the app's currency, dates `yyyy-mm-dd`.
String modeCsv({
  required ModeRow mode,
  required List<TransactionRow> transactions,
  required List<GroupExpenseRow> expenses,
  required List<GroupExpenseShareRow> shares,
  required Map<int?, TripMemberStat> members,
  required Map<int?, Money> balances,
  required Map<int, String> accounts,
  required Map<int, String> categories,
  required Map<int, String> persons,
}) {
  String esc(Object? s) {
    final v = '${s ?? ''}';
    return v.contains(RegExp('[",\n]')) ? '"${v.replaceAll('"', '""')}"' : v;
  }

  String day(DateTime d) =>
      '${d.year}-${d.month.toString().padLeft(2, '0')}-'
      '${d.day.toString().padLeft(2, '0')}';
  String amt(Money m) => (m.paise / 100).toStringAsFixed(2);
  String who(int? id) => id == null ? 'You' : persons[id] ?? 'Someone';
  void row(StringBuffer b, List<Object?> cells) =>
      b.writeln(cells.map(esc).join(','));

  final b = StringBuffer();
  row(b, [mode.name, 'Currency', MoneyFormat.currency.code]);
  b.writeln();

  row(b, ['Transactions']);
  row(b, [
    'Date',
    'Type',
    'Amount',
    'Account',
    'Category',
    'Person',
    'Payee',
    'Note',
  ]);
  final txs = [...transactions]..sort((a, c) => a.date.compareTo(c.date));
  for (final t in txs) {
    row(b, [
      day(t.date),
      t.type.name,
      amt(t.amount),
      accounts[t.accountId],
      t.categoryId == null ? '' : categories[t.categoryId],
      t.personId == null ? '' : persons[t.personId],
      t.payee,
      t.note,
    ]);
  }

  if (expenses.isNotEmpty) {
    final people = <int?>{
      null,
      for (final s in shares)
        if (s.personId != null) s.personId,
    }.toList();
    final byExpense = <int, Map<int?, Money>>{};
    for (final s in shares) {
      (byExpense[s.groupExpenseId] ??= {})[s.personId] = s.amount;
    }
    b.writeln();
    row(b, ['Split bills']);
    row(b, [
      'Date',
      'Note',
      'Paid by',
      'Amount',
      for (final id in people) '${who(id)} part',
    ]);
    final sorted = [...expenses]..sort((a, c) => a.date.compareTo(c.date));
    for (final e in sorted) {
      final parts = byExpense[e.id] ?? const {};
      row(b, [
        day(e.date),
        e.note,
        who(e.payerId),
        amt(e.amount),
        for (final id in people) parts[id] == null ? '' : amt(parts[id]!),
      ]);
    }
  }

  if (members.length > 1 || balances.isNotEmpty) {
    b.writeln();
    row(b, ['People']);
    row(b, ['Name', 'Paid', 'Part', 'Gets back (+) / owes (-)']);
    for (final id in {...members.keys, ...balances.keys}) {
      final s = members[id];
      row(b, [
        who(id),
        amt(s?.paid ?? const Money.zero()),
        amt(s?.share ?? const Money.zero()),
        amt(balances[id] ?? const Money.zero()),
      ]);
    }
  }
  return b.toString();
}
