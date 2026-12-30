import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/connector/ai/ai_memory.dart';
import '../../core/connector/ai/ai_requests.dart';
import '../../core/connector/ai/ai_snapshot.dart';
import '../../core/connector/shared/shared_bridge.dart';
import '../../core/l10n/l10n.dart';
import '../../core/platform/platform_features.dart';
import '../../core/widgets/app_surfaces.dart';
import '../../data/providers.dart';
import '../investments/investment_sheets.dart' show holdingsProvider;

/// The AI apps' suggestions Connector holds for XPENC, read again whenever
/// Connector says they changed. Never any in the duress decoy.
final aiSuggestionsProvider = StreamProvider.autoDispose<List<AiSuggestion>>((
  ref,
) {
  if (!PlatformFeatures.connectorFriendsApp || ref.watch(decoyActiveProvider)) {
    return Stream.value(const []);
  }
  final changed = StreamController<void>();
  StreamSubscription<void>? listening;
  var disposed = false;
  ref.onDispose(() {
    disposed = true;
    listening?.cancel();
    changed.close();
  });

  Stream<List<AiSuggestion>> read() async* {
    // No platform side at all (tests, an odd build): nothing to follow — an
    // event channel without one reports it as an app error.
    if (!await AiBridge.present()) {
      yield const [];
      return;
    }
    if (disposed) return;
    // Listening before the first read, so one that arrives during it isn't
    // missed.
    listening = const SharedBridge().changes.listen(
      changed.add,
      onError: (Object _) {},
    );
    yield await waitingSuggestions(await AiBridge.requests());
    await for (final _ in changed.stream) {
      yield await waitingSuggestions(await AiBridge.requests());
    }
  }

  return read();
});

/// How many of them wait: the count on the top bar's inbox button.
final aiSuggestionCountProvider = Provider.autoDispose<int>(
  (ref) => ref.watch(aiSuggestionsProvider).valueOrNull?.length ?? 0,
);

/// What AI apps may read and suggest, on this phone.
final aiAccessProvider = FutureProvider.autoDispose<AiAccess>(
  (ref) => AiMemory.access(),
);

/// One suggestion from an AI app, in the Review Inbox: what it would save,
/// to accept or reject.
class AiSuggestionCard extends ConsumerStatefulWidget {
  const AiSuggestionCard({
    required this.suggestion,
    this.autoAccept = false,
    super.key,
  });

  final AiSuggestion suggestion;

  /// Already accepted on Connector's notification: applied right away.
  final bool autoAccept;

  @override
  ConsumerState<AiSuggestionCard> createState() => _AiSuggestionCardState();
}

class _AiSuggestionCardState extends ConsumerState<AiSuggestionCard> {
  /// Stays set once answered: the card goes when the list is read again.
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    if (!widget.autoAccept || !widget.suggestion.supported) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && !_busy) _accept();
    });
  }

  Future<void> _answer(Future<(bool, String)> Function() answer) async {
    // Both outlive the card, which may scroll away meanwhile.
    final container = ProviderScope.containerOf(context, listen: false);
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _busy = true);
    final (answered, message) = await answer();
    if (answered) {
      container.invalidate(aiSuggestionsProvider);
    } else if (mounted) {
      setState(() => _busy = false);
    }
    if (messenger.mounted) {
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(message)));
    }
  }

  Future<void> _accept() => _answer(() async {
    final error = await acceptSuggestion(
      ref.read(dbProvider),
      widget.suggestion,
    );
    if (error == null) return (true, tr('Saved'));
    // One that couldn't be applied is answered too; only one that couldn't
    // even be written down stays.
    final answered = await _isAnswered();
    return (answered, tr("Couldn't add it: {0}", [error]));
  });

  Future<void> _reject() => _answer(() async {
    final kept = await rejectSuggestion(widget.suggestion);
    return (kept, kept ? tr('Rejected') : tr('Something went wrong'));
  });

  Future<bool> _isAnswered() async {
    try {
      return (await AiMemory.answered()).contains(widget.suggestion.id);
    } catch (_) {
      return false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final s = widget.suggestion;
    final muted = theme.textTheme.bodySmall?.copyWith(
      color: cs.onSurfaceVariant,
    );
    return AppCard(
      margin: const EdgeInsets.fromLTRB(20, 6, 20, 6),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                AppIcon(
                  Icons.auto_awesome_outlined,
                  size: 20,
                  color: cs.onSurfaceVariant,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(s.summary, style: theme.textTheme.titleSmall),
                ),
              ],
            ),
            if (!s.supported) ...[
              const SizedBox(height: 4),
              Tr(
                "XPENC can't do this one yet.",
                style: theme.textTheme.bodySmall?.copyWith(color: cs.error),
              ),
            ],
            const SizedBox(height: 8),
            for (final (label, value) in suggestionDetails(
              s,
              accounts: ref.watch(accountMapProvider),
              categories: {
                ...ref.watch(categoryMapProvider),
                // A budget can still have one that's archived.
                if (s.module == AiModule.budgets)
                  for (final c
                      in ref.watch(archivedCategoriesProvider).valueOrNull ??
                          const [])
                    c.id: c,
              },
              categoryBudgets: s.module == AiModule.budgets
                  ? ref.watch(budgetsProvider).valueOrNull ?? const []
                  : const [],
              budgets: s.module == AiModule.budgets
                  ? ref.watch(multiBudgetsProvider).valueOrNull ?? const []
                  : const [],
              people: s.module == AiModule.people
                  ? ref.watch(allPersonsByIdProvider)
                  : const {},
              holdings: s.module == AiModule.investments
                  ? ref.watch(holdingsProvider).valueOrNull ??
                        const []
                  : const [],
            ))
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(width: 96, child: Text(label, style: muted)),
                    Expanded(
                      child: Text(value, style: theme.textTheme.bodyMedium),
                    ),
                  ],
                ),
              ),
            const SizedBox(height: 4),
            // The theme's filled button is as wide as it can be: never bare
            // in a Row.
            Row(
              children: [
                Expanded(
                  child: FilledButton(
                    onPressed: _busy || !s.supported ? null : _accept,
                    child: const Tr('Accept'),
                  ),
                ),
                const SizedBox(width: 8),
                TextButton(
                  onPressed: _busy ? null : _reject,
                  child: const Tr('Reject'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
