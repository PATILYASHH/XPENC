import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/country_features.dart';
import '../../core/voice/speech_input.dart';
import '../../core/voice/voice_parser.dart';
import '../../data/providers.dart';
import '../../data/tables.dart';

/// Where voice add is: hearing, done hearing (text ready to continue
/// with), or stopped by a problem ([VoiceAddState.error]).
enum VoicePhase { listening, heard, error }

/// The mic on Type it while it's in use (GitHub #219).
class VoiceAddState {
  const VoiceAddState({
    required this.phase,
    this.text = '',
    this.level = 0,
    this.error,
  });

  final VoicePhase phase;

  /// Everything heard so far.
  final String text;

  /// The mic's loudness, 0–1, while listening.
  final double level;

  /// Why it stopped: `unsupported` (no on-device recognizer), `language`
  /// (the offline model isn't downloaded), `permission`, `no-match`,
  /// `busy` or `other`.
  final String? error;

  VoiceAddState copyWith({
    VoicePhase? phase,
    String? text,
    double? level,
    String? Function()? error,
  }) => VoiceAddState(
    phase: phase ?? this.phase,
    text: text ?? this.text,
    level: level ?? this.level,
    error: error == null ? this.error : error(),
  );
}

/// Voice add — the mic on Type it, which a double-tap on the ➕ opens
/// listening (GitHub #219). Null while the mic is unused. It lives as long
/// as the page does: leaving it stops the mic.
final voiceAddProvider =
    NotifierProvider.autoDispose<VoiceAddController, VoiceAddState?>(
      VoiceAddController.new,
    );

class VoiceAddController extends AutoDisposeNotifier<VoiceAddState?> {
  late SpeechEngine _engine;
  StreamSubscription<SpeechEvent>? _events;
  Completer<void>? _finished;
  var _disposed = false;

  @override
  VoiceAddState? build() {
    final engine = _engine = ref.watch(speechEngineProvider);
    ref.onDispose(() {
      _disposed = true;
      // Only a mic that was ever started has anything to stop.
      if (_events == null) return;
      _events!.cancel();
      unawaited(engine.cancel());
    });
    return null;
  }

  String get _locale =>
      voiceLocaleFor(ref.read(homeCountryProvider)) ?? 'en-IN';

  /// Starts listening afresh.
  Future<void> open() => listen(fresh: true);

  /// Listens (again) — after a pause, a miss or a fixed problem. [fresh]
  /// drops what was heard before.
  Future<void> listen({bool fresh = false}) async {
    _events ??= _engine.events.listen(_onEvent);
    state = VoiceAddState(
      phase: VoicePhase.listening,
      text: fresh ? '' : (state?.text ?? ''),
    );
    final result = await _engine.start(_locale);
    if (_disposed) return;
    if (state == null) {
      // Closed while the mic was starting.
      await _engine.cancel();
      return;
    }
    final error = switch (result) {
      SpeechStart.ok => null,
      SpeechStart.noPermission => 'permission',
      SpeechStart.unsupported => 'unsupported',
      SpeechStart.failed => 'other',
    };
    if (error != null) {
      state = state!.copyWith(phase: VoicePhase.error, error: () => error);
    }
  }

  void _onEvent(SpeechEvent e) {
    final s = state;
    if (_disposed || s == null) return;
    switch (e) {
      case SpeechPartial(:final text):
        state = s.copyWith(text: text);
      case SpeechLevel(:final value):
        if (s.phase == VoicePhase.listening) state = s.copyWith(level: value);
      case SpeechFinal(:final text):
        state = s.copyWith(
          phase: VoicePhase.heard,
          text: text.trim().isEmpty ? s.text : text,
          level: 0,
        );
        _settled();
      case SpeechError(:final code):
        // A pause after something was heard isn't a problem — it's done.
        state = code == 'no-match' && s.text.trim().isNotEmpty
            ? s.copyWith(phase: VoicePhase.heard, level: 0)
            : s.copyWith(phase: VoicePhase.error, level: 0, error: () => code);
        _settled();
    }
  }

  /// The recognizer can end with a final result *and* an error: only the
  /// first may complete [_finished].
  void _settled() {
    final done = _finished;
    if (done != null && !done.isCompleted) done.complete();
  }

  /// Stops listening, waiting a moment for the last words to settle, and
  /// hands back everything heard. The words stay; the mic is off.
  Future<String> stop() async {
    if (state?.phase == VoicePhase.listening) {
      final done = _finished = Completer<void>();
      await _engine.stop();
      await done.future.timeout(
        const Duration(milliseconds: 1500),
        onTimeout: () {},
      );
      if (_disposed) return '';
      final s = state;
      if (s != null && s.phase == VoicePhase.listening) {
        state = s.copyWith(phase: VoicePhase.heard, level: 0);
      }
    }
    return state?.text ?? '';
  }

  /// Puts the mic away, dropping what was heard.
  Future<void> close() async {
    _finished = null;
    state = null;
    await _engine.cancel();
  }

  /// Asks the phone to download the offline speech model for this
  /// country's language. False where Android can't be asked (before 13).
  Future<bool> downloadLanguage() => _engine.downloadLanguage(_locale);
}

/// Add Transaction, filled in from [draft] — typed or spoken.
String voiceAddRoute(VoiceDraft draft) {
  String two(int n) => n.toString().padLeft(2, '0');
  final amount = draft.amount;
  final date = draft.date;
  return Uri(
    path: '/add',
    queryParameters: {
      'type': draft.type == TxType.income ? 'income' : 'expense',
      if (amount != null) 'amount': (amount.paise / 100).toString(),
      if (draft.categoryId != null) 'category': '${draft.categoryId}',
      if (draft.accountId != null) 'from': '${draft.accountId}',
      if (draft.note != null) 'note': draft.note!,
      if (draft.payee != null) 'payee': draft.payee!,
      if (date != null)
        'date': '${date.year}-${two(date.month)}-${two(date.day)}',
    },
  ).toString();
}
