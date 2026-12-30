import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

/// A part of XPENC the user lets AI apps read, or not — Settings → CONECTR.
enum AiModule {
  accounts,
  transactions,
  budgets,
  autoRules,
  loans,
  goals,
  people,
  dues,
  trips,
  investments,
  payees,
  stats;

  /// Came after sharing did: someone who shared before must turn these on.
  bool get optIn => index >= trips.index;

  /// Stats are worked out from the entries: there's nothing to write.
  bool get writable => this != stats;

  /// What an AI app must be able to read before it can write here — it goes
  /// by the ids in it. A new entry or reminder needs none.
  bool get writeNeedsRead => this != transactions && this != dues;
}

/// What happens to a change an AI app (or an NFC tag) sends.
enum AiWrite {
  /// It never shows, and CONECTR tells the AI app no.
  off,

  /// It waits in the Review Inbox for Accept.
  ask,

  /// It goes in by itself when XPENC is next open.
  auto,
}

/// How many changes go in by themselves in a day; any more wait to be asked
/// about, so an AI app gone wrong can't fill the ledger.
const aiAutoDailyLimit = 20;

/// What AI apps may do through CONECTR, as set on this phone.
@immutable
class AiAccess {
  const AiAccess({
    this.read = false,
    this.suggest = false,
    this.modules = const {},
    this.writes = const {},
    this.taps = AiWrite.off,
  });

  /// The main switch: whether AI apps get a copy to read at all.
  final bool read;

  /// Whether their suggestions show up in the Review Inbox.
  final bool suggest;

  /// What the copy has in it, while [read] is on.
  final Set<AiModule> modules;

  /// What was chosen for each module; see [writeFor] for what counts.
  final Map<AiModule, AiWrite> writes;

  /// The same for NFC tags tapped in ORBTR, which come the same way.
  final AiWrite taps;

  /// What AI apps may do in [m] right now.
  AiWrite writeFor(AiModule m) {
    if (!suggest || !m.writable) return AiWrite.off;
    if (m.writeNeedsRead && !modules.contains(m)) return AiWrite.off;
    final chosen = writes[m] ?? AiWrite.off;
    // Without sharing nothing new comes in; what still waits is asked about.
    return chosen == AiWrite.auto && !read ? AiWrite.ask : chosen;
  }

  /// Everything the copy tells CONECTR, to see whether it changed.
  String get signature => [
    read,
    suggest,
    taps.name,
    for (final m in AiModule.values) ...[modules.contains(m), writeFor(m).name],
  ].join(',');
}

/// What this phone remembers about sharing with AI apps, in
/// `ai_sharing.json` beside the database — never in a backup: sharing is a
/// choice per phone.
///
/// - whether the switch is on, which modules are left out, and whether AI
///   apps may suggest entries;
/// - whether Connector may still hold a copy, so turning the switch off is
///   tried again until Connector has taken it;
/// - every suggestion already answered, so one that comes back (Connector
///   missed the answer, or hasn't caught up) can't be added twice.
abstract final class AiMemory {
  /// Where the file goes instead, in tests.
  @visibleForTesting
  static Directory? debugDir;

  static Map<String, Object?>? _cached;
  static Future<void> _writing = Future.value();

  /// Answers kept once Connector has them. Far more than ever wait at once.
  static const _keep = 300;

  @visibleForTesting
  static void debugForget() {
    _cached = null;
    _writing = Future.value();
  }

  static Future<File> _file() async => File(
    '${(debugDir ?? await getApplicationSupportDirectory()).path}'
    '/ai_sharing.json',
  );

  static Future<Map<String, Object?>> _read() async {
    if (_cached case final cached?) return cached;
    Map<String, Object?> read;
    try {
      final f = await _file();
      read = await f.exists()
          ? (jsonDecode(await f.readAsString()) as Map).cast<String, Object?>()
          : {};
    } on FormatException {
      read = {};
    } on TypeError {
      read = {};
    }
    return _cached ??= read;
  }

  /// One change at a time, on disk before it counts.
  static Future<void> _change(void Function(Map<String, Object?> m) edit) {
    final next = _writing.then((_) async {
      final m = (jsonDecode(jsonEncode(await _read())) as Map)
          .cast<String, Object?>();
      edit(m);
      final f = await _file();
      final temp = File('${f.path}.tmp');
      await temp.writeAsString(jsonEncode(m), flush: true);
      await temp.rename(f.path);
      _cached = m;
    });
    _writing = next.catchError((Object _) {});
    return next;
  }

  static Future<bool> isOn() async {
    try {
      return (await _read())['on'] == true;
    } catch (_) {
      return false;
    }
  }

  static Future<void> setOn(bool on) => _change((m) => m['on'] = on);

  /// Everything Settings → CONECTR shows about AI apps, from one read.
  /// Modules and suggestions are on until turned off — also for a phone that
  /// shared before they could be. Nothing is allowed if it can't be read.
  static Future<AiAccess> access() async {
    try {
      final m = await _read();
      final hidden = m['hidden'], shown = m['shown'], write = m['write'];
      bool has(Object? list, AiModule module) =>
          list is List && list.contains(module.name);
      AiWrite? named(Object? name) => AiWrite.values.asNameMap()[name];
      return AiAccess(
        read: m['on'] == true,
        suggest: m['suggest'] != false,
        modules: {
          for (final module in AiModule.values)
            if (module.optIn ? has(shown, module) : !has(hidden, module))
              module,
        },
        writes: {
          for (final module in AiModule.values)
            module:
                (write is Map ? named(write[module.name]) : null) ??
                (_askedFromStart.contains(module) ? AiWrite.ask : AiWrite.off),
        },
        taps: named(m['taps']) ?? _tapsBefore(m),
      );
    } catch (_) {
      return const AiAccess();
    }
  }

  static Future<void> setSuggest(bool on) => _change((m) {
    // From here on NFC tags have their own say.
    m['taps'] ??= _tapsBefore(m).name;
    m['suggest'] = on;
  });

  /// Until it's chosen, what "Suggest entries" said for tags too.
  static AiWrite _tapsBefore(Map<String, Object?> m) =>
      m['suggest'] == false ? AiWrite.off : AiWrite.ask;

  /// What "Suggest entries" already covered before each module had its own
  /// choice; the rest start off.
  static const _askedFromStart = {
    AiModule.transactions,
    AiModule.dues,
    AiModule.budgets,
  };

  static Future<void> setModule(AiModule module, bool on) => _change((m) {
    final key = module.optIn ? 'shown' : 'hidden';
    final list = m[key];
    m[key] = [
      if (list is List)
        for (final name in list)
          if (name != module.name) name,
      if (on == module.optIn) module.name,
    ];
  });

  static Future<void> setWrite(Iterable<AiModule> modules, AiWrite write) =>
      _change((m) {
        final old = m['write'];
        m['write'] = {
          if (old is Map) ...old.cast<String, Object?>(),
          for (final module in modules)
            if (module.writable) module.name: write.name,
        };
      });

  static Future<void> setTaps(AiWrite write) =>
      _change((m) => m['taps'] = write.name);

  /// What went in, or tried to, without asking — newest first.
  static Future<List<AiAnswer>> autoLog() async => [
    for (final a in (await _answers()).reversed)
      if (a.auto) a,
  ];

  /// How many did on [day].
  static Future<int> autoCount(DateTime day) async => (await autoLog())
      .where(
        (a) =>
            a.at != null &&
            a.at!.year == day.year &&
            a.at!.month == day.month &&
            a.at!.day == day.day,
      )
      .length;

  /// Whether Connector may hold a snapshot from this phone.
  static Future<bool> mayBeShared() async {
    try {
      return (await _read())['shared'] == true;
    } catch (_) {
      return false;
    }
  }

  static Future<void> setShared(bool shared) =>
      _change((m) => m['shared'] = shared);

  static List<Object?> _answersIn(Map<String, Object?> m) =>
      m['answers'] is List ? m['answers']! as List : const [];

  static Future<List<AiAnswer>> _answers() async => [
    for (final a in _answersIn(await _read()))
      if (a is Map) ?AiAnswer._read(a),
  ];

  /// The suggestions already answered on this phone.
  static Future<Set<String>> answered() async => {
    for (final a in await _answers()) a.id,
  };

  /// The answers Connector hasn't taken yet, oldest first.
  static Future<List<AiAnswer>> undelivered() async => [
    for (final a in await _answers())
      if (!a.delivered) a,
  ];

  /// Remembers [answer], in place of an earlier one to the same suggestion.
  static Future<void> remember(AiAnswer answer) => _change((m) {
    final list = [
      for (final a in _answersIn(m))
        if (a is Map && a['id'] != answer.id) a,
      answer._toJson(),
    ];
    // Only delivered ones are let go of, the oldest first.
    for (var i = 0; list.length > _keep && i < list.length;) {
      list[i]['delivered'] == true ? list.removeAt(i) : i++;
    }
    m['answers'] = list;
  });
}

/// What the user did with a suggestion: `applied`, `rejected` or `failed`.
@immutable
class AiAnswer {
  const AiAnswer(
    this.id,
    this.status, {
    this.result,
    this.delivered = false,
    this.auto = false,
    this.summary,
    this.at,
  });

  final String id;
  final String status;
  final Map<String, Object?>? result;
  final bool delivered;

  /// XPENC answered by itself, as the user allowed; [summary] and [at] say
  /// what and when. Only kept on this phone.
  final bool auto;
  final String? summary;
  final DateTime? at;

  AiAnswer get asDelivered => AiAnswer(
    id,
    status,
    result: result,
    delivered: true,
    auto: auto,
    summary: summary,
    at: at,
  );

  static AiAnswer? _read(Map<Object?, Object?> m) {
    final id = m['id'], status = m['status'], result = m['result'];
    if (id is! String || status is! String) return null;
    return AiAnswer(
      id,
      status,
      result: result is Map ? result.cast<String, Object?>() : null,
      delivered: m['delivered'] == true,
      auto: m['auto'] == true,
      summary: m['summary'] is String ? m['summary']! as String : null,
      at: DateTime.tryParse('${m['at']}'),
    );
  }

  Map<String, Object?> _toJson() => {
    'id': id,
    'status': status,
    if (result != null) 'result': result,
    'delivered': delivered,
    if (auto) 'auto': true,
    if (summary != null) 'summary': summary,
    if (at != null) 'at': at!.toIso8601String(),
  };
}
