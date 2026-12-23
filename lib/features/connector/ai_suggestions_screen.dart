import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/connector/ai/ai_requests.dart';
import '../../core/connector/ai/ai_snapshot.dart';
import '../../core/connector/shared/shared_bridge.dart';
import '../../core/l10n/l10n.dart';
import '../../core/platform/platform_features.dart';
import '../../core/widgets/app_surfaces.dart';
import '../../data/providers.dart';

/// Where the suggestions screen lives.
const aiSuggestionsRoute = '/more/settings/ai-suggestions';

/// The AI apps' suggestions Connector holds for XPENC, read again whenever
/// Connector says they changed. Never any in the duress decoy.
final aiSuggestionsProvider = StreamProvider.autoDispose<List<AiSuggestion>>((
  ref,
) async* {
  if (!PlatformFeatures.connectorFriendsApp || ref.watch(decoyActiveProvider)) {
    yield const [];
    return;
  }
  yield parseSuggestions(await AiBridge.requests());
  await for (final _ in const SharedBridge().changes) {
    yield parseSuggestions(await AiBridge.requests());
  }
});

/// Whether "Share with AI through CONECTR" is on, on this phone.
final aiSharingProvider = FutureProvider.autoDispose<bool>(
  (ref) => AiSharing.isOn(),
);

/// The switch in Settings → Notifications, and the way to the suggestions.
class AiSharingCard extends ConsumerWidget {
  const AiSharingCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final on = ref.watch(aiSharingProvider).valueOrNull ?? false;
    final waiting = ref.watch(aiSuggestionsProvider).valueOrNull?.length ?? 0;
    return AppCard(
      child: Column(
        children: [
          AppSwitchListTile(
            contentPadding: const EdgeInsets.symmetric(horizontal: 16),
            secondary: const AppIcon(Icons.auto_awesome_outlined),
            title: const Tr('Share with AI through CONECTR'),
            subtitle: Tr(
              'AI apps you connect to CONECTR — Claude, ChatGPT — can read '
              'your accounts, transactions, budgets and dues, and suggest '
              'entries. Nothing changes here until you accept it.',
              style: theme.textTheme.bodySmall?.copyWith(
                color: cs.onSurfaceVariant,
              ),
            ),
            value: on,
            onChanged: ref.watch(decoyActiveProvider)
                ? null
                : (v) => _toggle(context, ref, v),
          ),
          if (on || waiting > 0)
            ListTile(
              contentPadding: const EdgeInsets.symmetric(horizontal: 16),
              leading: const AppIcon(Icons.inbox_outlined),
              title: const Tr('AI suggestions'),
              subtitle: Text(
                waiting == 0
                    ? tr('Nothing waiting')
                    : tr('{0} waiting', [waiting]),
              ),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => context.push(aiSuggestionsRoute),
            ),
        ],
      ),
    );
  }

  Future<void> _toggle(BuildContext context, WidgetRef ref, bool on) async {
    await AiSharing.set(on);
    ref.invalidate(aiSharingProvider);
    if (!on) {
      // Connector deletes the copy AI apps could read.
      await AiBridge.sendSnapshot(null);
      return;
    }
    final sent = await publishAiSnapshot(ref.read(dbProvider));
    if (sent) {
      unawaited(AiBridge.sync());
      return;
    }
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Tr(
          'Install or update the Connector app and sign in — it carries '
          'this to the AI apps you connect. XPENC sends it as soon as it '
          'can.',
        ),
      ),
    );
  }
}

/// The suggestions AI apps made, each to accept or reject.
class AiSuggestionsScreen extends ConsumerStatefulWidget {
  const AiSuggestionsScreen({super.key});

  @override
  ConsumerState<AiSuggestionsScreen> createState() =>
      _AiSuggestionsScreenState();
}

class _AiSuggestionsScreenState extends ConsumerState<AiSuggestionsScreen> {
  /// Answered here; hidden until Connector's list catches up.
  final _done = <String>{};
  String? _busy;

  @override
  void initState() {
    super.initState();
    // A fresh round as the screen opens.
    unawaited(AiBridge.sync());
  }

  Future<void> _accept(AiSuggestion s) async {
    setState(() => _busy = s.id);
    final error = await acceptSuggestion(ref.read(dbProvider), s);
    if (!mounted) return;
    setState(() {
      _busy = null;
      _done.add(s.id);
    });
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          error == null ? tr('Added') : tr("Couldn't add it: {0}", [error]),
        ),
      ),
    );
  }

  Future<void> _reject(AiSuggestion s) async {
    setState(() => _busy = s.id);
    await rejectSuggestion(s);
    if (!mounted) return;
    setState(() {
      _busy = null;
      _done.add(s.id);
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final all = ref.watch(aiSuggestionsProvider).valueOrNull ?? const [];
    final list = [
      for (final s in all)
        if (!_done.contains(s.id)) s,
    ];
    return Scaffold(
      appBar: AppTopBar(title: const Tr('AI suggestions')),
      body: list.isEmpty
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(32),
                child: Tr(
                  'Nothing waiting. Ask Claude or another AI app connected '
                  'to CONECTR to add an expense or a reminder — it shows up '
                  'here for you to accept.',
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: cs.onSurfaceVariant,
                  ),
                ),
              ),
            )
          : ListView(
              padding: EdgeInsets.fromLTRB(
                20,
                4,
                20,
                32 + MediaQuery.of(context).padding.bottom,
              ),
              children: [
                for (final s in list) ...[
                  AppCard(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(s.summary, style: theme.textTheme.titleSmall),
                          if (!s.supported) ...[
                            const SizedBox(height: 4),
                            Tr(
                              "XPENC can't do this one yet.",
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: cs.error,
                              ),
                            ),
                          ],
                          const SizedBox(height: 4),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.end,
                            children: [
                              TextButton(
                                onPressed: _busy == null
                                    ? () => _reject(s)
                                    : null,
                                child: const Tr('Reject'),
                              ),
                              const SizedBox(width: 8),
                              FilledButton(
                                onPressed: _busy == null && s.supported
                                    ? () => _accept(s)
                                    : null,
                                child: const Tr('Accept'),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                ],
              ],
            ),
    );
  }
}
