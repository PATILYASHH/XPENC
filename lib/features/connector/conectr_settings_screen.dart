import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/connector/ai/ai_memory.dart';
import '../../core/connector/ai/ai_snapshot.dart';
import '../../core/connector/dues/dues_feed.dart';
import '../../core/connector/friends/connector_friend.dart';
import '../../core/l10n/l10n.dart';
import '../../core/widgets/app_surfaces.dart';
import '../../data/providers.dart';
import '../persons/connector_friends.dart';
import 'ai_suggestion_card.dart';

/// Turned off, but Connector hasn't taken the "delete it" yet.
final _aiStopPendingProvider = FutureProvider.autoDispose<bool>(
  (ref) async => !await AiMemory.isOn() && await AiMemory.mayBeShared(),
);

/// Settings → CONECTR: everything XPENC passes on through the Connector app
/// on this phone — what AI apps may read, whether they may suggest entries,
/// and the dues PLANR gets. Android only.
class ConectrSettingsScreen extends ConsumerWidget {
  const ConectrSettingsScreen({super.key});

  static (IconData, String, String) _module(AiModule m) => switch (m) {
    AiModule.accounts => (
      Icons.account_balance_wallet_outlined,
      tr('Accounts'),
      tr('Names and balances. AI apps need them to suggest transactions.'),
    ),
    AiModule.transactions => (
      Icons.receipt_long_outlined,
      tr('Transactions'),
      tr('About the last 400 days, with payees, notes and tags'),
    ),
    AiModule.budgets => (
      Icons.pie_chart_outline_rounded,
      tr('Budgets'),
      tr("Limits and what's spent"),
    ),
    AiModule.autoRules => (
      Icons.autorenew_rounded,
      tr('Auto payments'),
      tr('Recurring bills, EMIs and income'),
    ),
    AiModule.loans => (
      Icons.request_quote_outlined,
      tr('Loans'),
      tr("What's left, EMI and interest rate"),
    ),
    AiModule.goals => (
      Icons.flag_outlined,
      tr('Goals'),
      tr('Saved so far, target and date'),
    ),
    AiModule.people => (
      Icons.people_outline_rounded,
      tr('People'),
      tr('Names, and who owes whom'),
    ),
    AiModule.dues => (
      Icons.event_outlined,
      tr('Upcoming dues'),
      tr("Reminders and bills, and when they're due"),
    ),
  };

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final muted = theme.textTheme.bodySmall?.copyWith(
      color: cs.onSurfaceVariant,
    );
    // The duress decoy (GitHub #245) changes nothing that's shared.
    final locked = ref.watch(decoyActiveProvider);
    final access = ref.watch(aiAccessProvider).valueOrNull ?? const AiAccess();
    final stopPending = ref.watch(_aiStopPendingProvider).valueOrNull ?? false;
    final waiting = ref.watch(aiSuggestionsProvider).valueOrNull?.length ?? 0;
    const pad = EdgeInsets.symmetric(horizontal: 16);
    const line = Divider(height: 1, indent: 60);

    return Scaffold(
      appBar: AppTopBar(title: const Text('CONECTR')),
      body: ListView(
        // Explicit padding drops ListView's nav-bar inset; re-add it (#137).
        padding: EdgeInsets.fromLTRB(
          20,
          4,
          20,
          32 + MediaQuery.of(context).padding.bottom,
        ),
        children: [
          const _ConnectorStatus(),
          const SizedBox(height: 20),
          _sectionLabel(theme, tr('AI apps can read')),
          AppCard(
            child: Column(
              children: [
                AppSwitchListTile(
                  contentPadding: pad,
                  secondary: const AppIcon(Icons.auto_awesome_outlined),
                  title: const Tr('Share with AI through CONECTR'),
                  subtitle: Tr(
                    'AI apps you connect to CONECTR, like Claude and ChatGPT, '
                    'can read what you leave on below, and the names of your '
                    'categories.',
                    style: muted,
                  ),
                  value: access.read,
                  onChanged: locked ? null : (v) => _setRead(context, ref, v),
                ),
                if (stopPending)
                  ListTile(
                    contentPadding: pad,
                    leading: AppIcon(
                      Icons.sync_problem_rounded,
                      color: cs.error,
                    ),
                    title: const Tr('Not deleted from CONECTR yet'),
                    subtitle: const Tr(
                      "The Connector app didn't answer. XPENC asks again each "
                      'time you open it. Until then AI apps may still read '
                      'the last copy.',
                    ),
                    trailing: TextButton(
                      onPressed: () async {
                        await stopSharingWithAi();
                        if (!context.mounted) return;
                        ref.invalidate(_aiStopPendingProvider);
                      },
                      child: const Tr('Try again'),
                    ),
                  ),
                if (access.read)
                  for (final m in AiModule.values) ...[
                    line,
                    _moduleTile(context, ref, m, access, locked, muted),
                  ],
              ],
            ),
          ),
          const SizedBox(height: 20),
          _sectionLabel(theme, tr('AI apps can write')),
          AppCard(
            child: Column(
              children: [
                AppSwitchListTile(
                  contentPadding: pad,
                  secondary: const AppIcon(Icons.edit_note_rounded),
                  title: const Tr('Suggest entries'),
                  subtitle: Tr(
                    access.read
                        ? 'Transactions and reminders they suggest wait in '
                              'your Review Inbox. Nothing is added until you '
                              'accept it. While this is off, AI apps are '
                              'told no, and any still waiting stay hidden.'
                        : 'Turn on sharing above first. Without it, AI apps '
                              "can't suggest anything new.",
                    style: muted,
                  ),
                  value: access.suggest,
                  onChanged: locked
                      ? null
                      : (v) => _setSuggest(context, ref, v),
                ),
                if (access.suggest) ...[
                  line,
                  AppListTile(
                    contentPadding: pad,
                    leading: const AppIcon(Icons.inbox_outlined),
                    title: const Tr('Review Inbox'),
                    subtitle: Text(
                      waiting == 0
                          ? tr('Nothing waiting')
                          : tr('{0} waiting', [waiting]),
                      style: muted,
                    ),
                    trailing: AppIcon(
                      Icons.chevron_right_rounded,
                      color: cs.onSurfaceVariant,
                    ),
                    onTap: () => context.push('/inbox'),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 20),
          _sectionLabel(theme, 'PLANR'),
          // PLANR is offline too; Connector carries the dues across.
          AppCard(
            child: AppSwitchListTile(
              contentPadding: pad,
              secondary: const AppIcon(Icons.event_available_outlined),
              title: const Tr('Send dues to PLANR'),
              subtitle: Tr(
                'Reminders, bills, card bills and money lent show up as '
                'reminders in PLANR, passed on by the Connector app on '
                'this phone. Only names, amounts and dates — never '
                'balances.',
                style: muted,
              ),
              value: ref.watch(shareDuesWithPlanrProvider),
              onChanged: locked ? null : (v) => _setDues(context, ref, v),
            ),
          ),
        ],
      ),
    );
  }

  Widget _moduleTile(
    BuildContext context,
    WidgetRef ref,
    AiModule module,
    AiAccess access,
    bool locked,
    TextStyle? muted,
  ) {
    final (icon, title, subtitle) = _module(module);
    return AppSwitchListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 16),
      secondary: AppIcon(icon),
      title: Text(title),
      subtitle: Text(subtitle, style: muted),
      value: access.modules.contains(module),
      onChanged: locked ? null : (v) => _setModule(context, ref, module, v),
    );
  }

  Widget _sectionLabel(ThemeData theme, String text) => Padding(
    padding: const EdgeInsets.fromLTRB(4, 0, 4, 10),
    child: Text(
      text.toUpperCase(),
      style: theme.textTheme.labelSmall?.copyWith(
        color: theme.colorScheme.onSurfaceVariant,
        fontWeight: FontWeight.w700,
        letterSpacing: 1.1,
      ),
    ),
  );

  Future<void> _setRead(BuildContext context, WidgetRef ref, bool on) async {
    await AiMemory.setOn(on);
    // Connector deletes the copy AI apps could read. If it doesn't take
    // that, the page says so and XPENC keeps asking.
    if (!on) await stopSharingWithAi();
    if (!context.mounted) return;
    ref
      ..invalidate(aiAccessProvider)
      ..invalidate(_aiStopPendingProvider);
    if (!on || await _publish(ref) || !context.mounted) return;
    _say(
      context,
      tr(
        'Install or update the Connector app and sign in — it carries '
        'this to the AI apps you connect. XPENC sends it as soon as it '
        'can.',
      ),
    );
  }

  Future<void> _setModule(
    BuildContext context,
    WidgetRef ref,
    AiModule module,
    bool on,
  ) async {
    await AiMemory.setModule(module, on);
    if (!context.mounted) return;
    ref.invalidate(aiAccessProvider);
    // A new copy takes the old one's place, with or without the module.
    if (await _publish(ref) || !context.mounted) return;
    // Turned off altogether meanwhile: that deletes the copy itself.
    if (!await AiMemory.isOn() || !context.mounted) return;
    _say(
      context,
      tr(
        "The Connector app didn't answer. Until XPENC reaches it, AI apps "
        'may still read the last copy.',
      ),
    );
  }

  Future<bool> _publish(WidgetRef ref) async {
    final sent = await publishAiSnapshot(ref.read(dbProvider));
    if (sent) unawaited(AiBridge.sync());
    return sent;
  }

  Future<void> _setSuggest(BuildContext context, WidgetRef ref, bool on) async {
    // A new copy tells CONECTR's server too, and asks for a round.
    final told = await setAiSuggest(ref.read(dbProvider), on);
    if (!context.mounted) return;
    ref
      ..invalidate(aiAccessProvider)
      ..invalidate(aiSuggestionsProvider);
    if (told) return;
    _say(
      context,
      tr(
        "The Connector app didn't answer. AI apps hear about this once "
        'XPENC reaches it.',
      ),
    );
  }

  Future<void> _setDues(BuildContext context, WidgetRef ref, bool on) async {
    final db = ref.read(dbProvider);
    await db.setShareDuesWithPlanr(on);
    if (!on) {
      // Connector drops them, and PLANR clears its XPENC reminders.
      await DuesBridge.send(null);
      return;
    }
    final sent = await publishDues(db);
    if (sent || !context.mounted) return;
    _say(
      context,
      tr(
        'Install or update the Connector app — it carries your dues to '
        'PLANR. XPENC sends them as soon as it can.',
      ),
    );
  }

  void _say(BuildContext context, String message) =>
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(message)));
}

/// Whether the Connector app is here and signed in, and the way into it —
/// where the account and the connected AI apps themselves are managed.
class _ConnectorStatus extends ConsumerWidget {
  const _ConnectorStatus();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final lookup = ref.watch(connectorFriendsProvider);
    final installed = connectorFriendsShown(ref);
    return AppCard(
      child: AppListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
        leading: const AppIcon(Icons.hub_outlined),
        title: const Tr('Connector app'),
        subtitle: Text(
          switch (lookup) {
            AsyncData(value: FriendsHidden()) => tr(
              "Not installed. XPENC is offline, so nothing here is sent "
              'without it.',
            ),
            AsyncData(value: FriendsLoaded(:final myUsername)) => tr(
              'Signed in as {0}. Connect AI apps there.',
              [myUsername],
            ),
            AsyncData(value: FriendsNotReady(:final message)) => tr(message),
            AsyncError() => tr("Couldn't reach the Connector app."),
            _ => tr('Checking…'),
          },
          style: theme.textTheme.bodySmall?.copyWith(
            color: cs.onSurfaceVariant,
          ),
        ),
        trailing: installed
            ? AppIcon(
                Icons.open_in_new_rounded,
                size: 18,
                color: cs.onSurfaceVariant,
              )
            : null,
        onTap: installed ? () => openConnectorForFriends(context) : null,
      ),
    );
  }
}
