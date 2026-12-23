import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/voice/voice_parser.dart';
import '../../data/database.dart';
import '../../data/providers.dart';
import '../../data/tables.dart';

/// One note as it's been used: its text (as last typed), how many times on
/// each kind of entry and in each category, and when it was last used.
class NoteUse {
  NoteUse(this.text, this.last);

  String text;
  DateTime last;
  final byType = <TxType, int>{};
  final byCategory = <int, int>{};
}

/// A note longer than this is a one-off description, not one to reuse.
const _maxNoteLength = 60;

/// Every note on a past transaction, grouped by its text with case and
/// spacing aside — what the Note field suggests from. Built from
/// transactions already being watched. A hide-from-screenshots (NCT)
/// transaction's note stays out: suggesting it would show it on screen.
final noteHistoryProvider = Provider<List<NoteUse>>((ref) {
  final txs = ref.watch(allTransactionsProvider).valueOrNull ?? const [];
  final byKey = <String, NoteUse>{};
  for (final t in txs) {
    final note = t.note?.trim() ?? '';
    if (note.isEmpty || note.length > _maxNoteLength || t.isNct) continue;
    final use = byKey.putIfAbsent(_key(note), () => NoteUse(note, t.date));
    if (t.date.isAfter(use.last)) {
      use
        ..last = t.date
        ..text = note;
    }
    use.byType.update(t.type, (n) => n + 1, ifAbsent: () => 1);
    final category = t.categoryId;
    if (category != null) {
      use.byCategory.update(category, (n) => n + 1, ifAbsent: () => 1);
    }
  }
  return byKey.values.toList();
});

String _key(String note) =>
    note.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');

/// The notes to offer a [type] entry in [categoryId], best first, at most
/// [limit]: ones used in that category first, then the most used on that
/// kind of entry, the latest breaking a tie. With [typed] text, only notes
/// containing it — those starting with it first — and never the one
/// already typed in full.
List<String> suggestNotes(
  List<NoteUse> history, {
  required TxType type,
  int? categoryId,
  String typed = '',
  int limit = 12,
}) {
  final query = _key(typed);
  final picked = [
    for (final u in history)
      if ((u.byType[type] ?? 0) > 0 &&
          (query.isEmpty ||
              (_key(u.text).contains(query) && _key(u.text) != query)))
        u,
  ];
  int score(NoteUse u) =>
      categoryId == null ? 0 : u.byCategory[categoryId] ?? 0;
  bool starts(NoteUse u) => query.isNotEmpty && _key(u.text).startsWith(query);
  picked.sort((a, b) {
    if (starts(a) != starts(b)) return starts(a) ? -1 : 1;
    final byCategory = score(b).compareTo(score(a));
    if (byCategory != 0) return byCategory;
    final byUse = b.byType[type]!.compareTo(a.byType[type]!);
    if (byUse != 0) return byUse;
    return b.last.compareTo(a.last);
  });
  return [for (final u in picked.take(limit)) u.text];
}

/// The category a [note] points at, for an entry of [type] (GitHub #257):
/// first a category keyword found in it as a whole word, longest keyword
/// first — the ones people set themselves under Categories; else the
/// category this same note was last filed under most often. Null when
/// neither says anything, or [type] is a transfer.
///
/// Only a live category of the entry's kind counts, and only an everyday
/// one or [modeId]'s own — the same ones the category picker offers.
int? categoryForNote(
  String note, {
  required TxType type,
  required List<EntryKeyword> keywords,
  required List<NoteUse> history,
  required Map<int, CategoryRow> categories,
  int? modeId,
}) {
  if (type != TxType.expense && type != TxType.income) return null;
  final kind = type == TxType.income ? CategoryKind.income : CategoryKind.expense;
  bool usable(int id) {
    final c = categories[id];
    return c != null &&
        !c.isArchived &&
        c.kind == kind &&
        (c.modeId == null || c.modeId == modeId);
  }

  final words = _words(note);
  if (words.isEmpty) return null;
  final sentence = ' ${words.join(' ')} ';
  final byLength = [...keywords]
    ..sort((a, b) => b.word.length.compareTo(a.word.length));
  for (final k in byLength) {
    if (!usable(k.categoryId)) continue;
    final word = _words(k.word).join(' ');
    if (word.isEmpty) continue;
    if (sentence.contains(' $word ') || sentence.contains(' ${word}s ')) {
      return k.categoryId;
    }
  }

  final key = _key(note);
  for (final u in history) {
    if (_key(u.text) != key) continue;
    int? best;
    var most = 0;
    u.byCategory.forEach((id, n) {
      if (n > most && usable(id)) {
        best = id;
        most = n;
      }
    });
    return best;
  }
  return null;
}

List<String> _words(String text) => [
  for (final w in text.toLowerCase().split(RegExp(r'[^\p{L}\p{N}]+', unicode: true)))
    if (w.isNotEmpty) w,
];

/// Past notes in one row under the Note field, scrolled sideways: a tap puts
/// one in the field. Narrowed to what's typed, as it's typed. Nothing to
/// offer, no row.
class NoteSuggestionBar extends ConsumerWidget {
  const NoteSuggestionBar({
    super.key,
    required this.controller,
    required this.type,
    this.categoryId,
  });

  final TextEditingController controller;
  final TxType type;
  final int? categoryId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final history = ref.watch(noteHistoryProvider);
    return ValueListenableBuilder<TextEditingValue>(
      valueListenable: controller,
      builder: (context, value, _) {
        final notes = suggestNotes(
          history,
          type: type,
          categoryId: categoryId,
          typed: value.text,
        );
        if (notes.isEmpty) return const SizedBox.shrink();
        return Padding(
          padding: const EdgeInsets.only(top: 8),
          child: SizedBox(
            height: 40,
            child: ListView.separated(
              key: const Key('note-suggestions'),
              scrollDirection: Axis.horizontal,
              itemCount: notes.length,
              separatorBuilder: (_, _) => const SizedBox(width: 8),
              itemBuilder: (context, i) => ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 220),
                child: ActionChip(
                  label: Text(
                    notes[i],
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  onPressed: () => controller.value = TextEditingValue(
                    text: notes[i],
                    selection: TextSelection.collapsed(offset: notes[i].length),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
