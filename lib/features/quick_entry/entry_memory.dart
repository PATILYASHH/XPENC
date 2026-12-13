import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/money.dart';
import '../../core/voice/voice_parser.dart';
import '../../data/database.dart';
import '../../data/providers.dart';
import '../../data/tables.dart';

/// What "Type it" remembers of past entries: every money in / money out,
/// grouped by what it was called (its note, else its payee) — so "netflix"
/// typed again can be filled in the way it was last time.
class PastEntry {
  const PastEntry({
    required this.label,
    required this.type,
    required this.amount,
    required this.accountId,
    required this.uses,
    required this.lastUsed,
    this.categoryId,
    this.payee,
  });

  /// As it was last written — "Netflix".
  final String label;
  final TxType type;

  /// The latest entry's figures: the amount, account, category and payee.
  final Money amount;
  final int accountId;
  final int? categoryId;
  final String? payee;

  /// How many entries share [label]: the most used come first.
  final int uses;
  final DateTime lastUsed;

  String get key => entryKey(label);
}

/// [text] as entries are compared: lower case, single spaces, no dots or
/// commas at the ends — "  Netflix. " and "netflix" are the same entry.
String entryKey(String text) => text
    .toLowerCase()
    .replaceAll(RegExp(r'\s+'), ' ')
    .replaceAll(RegExp(r'^[\s.,;:!-]+|[\s.,;:!-]+$'), '');

/// [txns], newest first or not, folded into one [PastEntry] per name.
/// Transfers, corrections and nameless entries are left out.
List<PastEntry> pastEntries(Iterable<TransactionRow> txns) {
  final byKey = <String, PastEntry>{};
  for (final t in txns) {
    if (!t.type.isIncomeOrExpense) continue;
    final label = (t.note?.trim().isNotEmpty ?? false)
        ? t.note!.trim()
        : t.payee?.trim();
    if (label == null || label.isEmpty) continue;
    final key = entryKey(label);
    if (key.isEmpty) continue;
    final seen = byKey[key];
    final newer = seen == null || t.date.isAfter(seen.lastUsed);
    final latest = newer
        ? PastEntry(
            label: label,
            type: t.type,
            amount: t.amount,
            accountId: t.accountId,
            categoryId: t.categoryId,
            payee: t.payee,
            uses: 0,
            lastUsed: t.date,
          )
        : seen;
    byKey[key] = PastEntry(
      label: latest.label,
      type: latest.type,
      amount: latest.amount,
      accountId: latest.accountId,
      categoryId: latest.categoryId,
      payee: latest.payee,
      uses: (seen?.uses ?? 0) + 1,
      lastUsed: latest.lastUsed,
    );
  }
  return byKey.values.toList()
    ..sort((a, b) {
      final byUses = b.uses.compareTo(a.uses);
      return byUses != 0 ? byUses : b.lastUsed.compareTo(a.lastUsed);
    });
}

/// What the words typed so far bring back: the entry they name exactly,
/// if any, and up to [limit] others they could be heading for — names that
/// start with the words first, then names that hold them.
({PastEntry? exact, List<PastEntry> suggestions}) matchPastEntries(
  String? words,
  List<PastEntry> memory, {
  int limit = 4,
}) {
  final key = words == null ? '' : entryKey(words);
  if (key.isEmpty) return (exact: null, suggestions: const []);
  PastEntry? exact;
  final starts = <PastEntry>[];
  final holds = <PastEntry>[];
  for (final e in memory) {
    final k = e.key;
    if (k == key) {
      exact ??= e;
    } else if (k.startsWith(key)) {
      starts.add(e);
    } else if (key.length >= 2 && k.contains(key)) {
      holds.add(e);
    }
  }
  return (exact: exact, suggestions: [...starts, ...holds].take(limit).toList());
}

/// Every past entry, kept live — see [pastEntries].
final pastEntriesProvider = Provider<List<PastEntry>>((ref) {
  final txns = ref.watch(allTransactionsProvider).valueOrNull ?? const [];
  return pastEntries(txns);
});

/// [total] shared out over [count] legs: each leg in [typed] keeps what was
/// typed for it (null = not typed), and the last leg takes what's left. Null
/// when the typed ones already reach or pass [total] (nothing left for the
/// last), or one typed isn't above zero.
List<Money>? shareOut(Money total, List<Money?> typed) {
  if (typed.length < 2) return null;
  final out = <Money>[];
  var used = const Money.zero();
  for (var i = 0; i < typed.length - 1; i++) {
    final m = typed[i];
    if (m == null || !m.isPositive) return null;
    out.add(m);
    used = used + m;
  }
  final rest = total - used;
  if (!rest.isPositive) return null;
  return out..add(rest);
}

/// A word "Type it" can finish (GitHub #246): a category keyword or a
/// category's own name, and the category it files under.
typedef WordHint = ({String word, int categoryId});

/// The word still being typed at the end of [text] — none once a space,
/// or a figure, ends it.
String? wordBeingTyped(String text) =>
    RegExp(r'([^\s\d.,]+)$').firstMatch(text)?.group(1);

/// What [partial] could be heading for, like a phone's contacts search:
/// keywords first, then category names, starting with it before holding
/// it; never [partial] itself once it's whole. Two letters at least.
List<WordHint> wordHints(
  String? partial, {
  required List<VoiceCategory> categories,
  required List<EntryKeyword> keywords,
  int limit = 4,
}) {
  final p = partial?.toLowerCase().trim() ?? '';
  if (p.length < 2) return const [];
  final candidates = <WordHint>[
    for (final k in keywords) (word: k.word.toLowerCase(), categoryId: k.categoryId),
    for (final c in categories) (word: c.name, categoryId: c.id),
  ];
  final seen = <String>{};
  final starts = <WordHint>[];
  final holds = <WordHint>[];
  for (final h in candidates) {
    final w = h.word.toLowerCase();
    if (w == p || !seen.add(w)) continue;
    if (w.startsWith(p)) {
      starts.add(h);
    } else if (p.length >= 3 && w.contains(p)) {
      holds.add(h);
    }
  }
  return [...starts, ...holds].take(limit).toList();
}
