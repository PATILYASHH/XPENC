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
}

/// What AI apps may do through CONECTR, as set on this phone.
@immutable
class AiAccess {
  const AiAccess({
    this.read = false,
    this.suggest = false,
    this.modules = const {},
  });

  /// The main switch: whether AI apps get a copy to read at all.
  final bool read;

  /// Whether their suggestions show up in the Review Inbox.
  final bool suggest;

  /// What the copy has in it, while [read] is on.
  final Set<AiModule> modules;
}

/// What this phone remembers about "Share with AI through CONECTR", in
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
      final hidden = m['hidden'];
      return AiAccess(
        read: m['on'] == true,
        suggest: m['suggest'] != false,
        modules: {
          for (final module in AiModule.values)
            if (hidden is! List || !hidden.contains(module.name)) module,
        },
      );
    } catch (_) {
      return const AiAccess();
    }
  }

  static Future<void> setSuggest(bool on) => _change((m) => m['suggest'] = on);

  static Future<void> setModule(AiModule module, bool on) => _change((m) {
    final hidden = m['hidden'];
    m['hidden'] = [
      if (hidden is List)
        for (final name in hidden)
          if (name != module.name) name,
      if (!on) module.name,
    ];
  });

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
  const AiAnswer(this.id, this.status, {this.result, this.delivered = false});

  final String id;
  final String status;
  final Map<String, Object?>? result;
  final bool delivered;

  AiAnswer get asDelivered =>
      AiAnswer(id, status, result: result, delivered: true);

  static AiAnswer? _read(Map<Object?, Object?> m) {
    final id = m['id'], status = m['status'], result = m['result'];
    if (id is! String || status is! String) return null;
    return AiAnswer(
      id,
      status,
      result: result is Map ? result.cast<String, Object?>() : null,
      delivered: m['delivered'] == true,
    );
  }

  Map<String, Object?> _toJson() => {
    'id': id,
    'status': status,
    if (result != null) 'result': result,
    'delivered': delivered,
  };
}
