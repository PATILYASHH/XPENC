import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../core/connector/ai/ai_memory.dart';
import '../../core/connector/ai/ai_snapshot.dart';
import '../../core/connector/dues/dues_feed.dart';
import '../../core/connector/friends/connector_friend.dart';
import '../../core/l10n/l10n.dart';
import '../../core/widgets/app_surfaces.dart';
import '../../data/providers.dart';
import '../investments/live_prices_ui.dart';
import '../persons/connector_friends.dart';
import 'ai_suggestion_card.dart';

/// Turned off, but Connector hasn't taken the "delete it" yet.
final _aiStopPendingProvider = FutureProvider.autoDispose<bool>(
  (ref) async => !await AiMemory.isOn() && await AiMemory.mayBeShared(),
);

/// What went in without asking, for "Added by AI".
final _autoLogProvider = FutureProvider.autoDispose<List<AiAnswer>>((ref) {
  // Read again when a suggestion is answered.
  ref.watch(aiSuggestionsProvider);
  return AiMemory.autoLog();
});

/// Settings → CONECTR: everything XPENC passes on through the Connector app
/// on this phone, in two parts — the CONECTR apps (PLANR, ORBTR), and AI
/// apps, with what they may read and write in each module. Android only.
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
      tr("Limits and what's spent. Write also covers categories."),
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
    AiModule.trips => (
      Icons.flight_takeoff_rounded,
      tr('Trips & events'),
      tr('Names, dates, budget and total spent'),
    ),
    AiModule.investments => (
      Icons.show_chart_rounded,
      tr('Investments'),
      tr('What you hold, what it cost and the last price'),
    ),
    AiModule.payees => (
      Icons.storefront_outlined,
      tr('Payees'),
      tr('Everyone you paid or who paid you, with totals'),
    ),
    AiModule.stats => (
      Icons.insights_outlined,
      tr('Stats'),
      tr('Money in, money out and categories, for 12 months'),
    ),
  };

  /// What an AI app can do in [m] once it may write there.
  static String _canWrite(AiModule m) => switch (m) {
    AiModule.accounts => tr('Add a cash, bank or prepaid account'),
    AiModule.transactions => tr('Add money out, money in and transfers'),
    AiModule.budgets => tr('Add budgets, and change limits and categories'),
    AiModule.autoRules => tr('Add an Auto payment that repeats'),
    AiModule.loans => tr('Add a loan'),
    AiModule.goals => tr('Add a savings goal'),
    AiModule.people => tr('Add who owes whom, and new people'),
    AiModule.dues => tr('Add payment reminders'),
    AiModule.trips => tr('Add a trip or event'),
    AiModule.investments => tr('Add a holding, and update prices'),
    AiModule.payees => tr('Rename a payee'),
    AiModule.stats => tr('Nothing: Stats are worked out from your entries'),
  };

  static String _writeName(AiWrite w) => switch (w) {
    AiWrite.off => tr('Off'),
    AiWrite.ask => tr('Ask me'),
    AiWrite.auto => tr('Auto'),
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
    final log = locked
        ? const <AiAnswer>[]
        : ref.watch(_autoLogProvider).valueOrNull ?? const <AiAnswer>[];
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
          _sectionHead(
            theme,
            tr('Share with CONECTR apps'),
            tr(
              'Your other apps on this phone. It goes from app to app '
              'through Connector.',
            ),
          ),
          AppCard(
            child: Column(
              children: [
                // PLANR is offline too; Connector carries the dues across.
                AppSwitchListTile(
                  contentPadding: pad,
                  secondary: const AppIcon(Icons.event_available_outlined),
                  title: const Text('PLANR'),
                  subtitle: Tr(
                    'Gets your reminders, bills, card bills and money lent, '
                    'to remind you on time. Only names, amounts and dates — '
                    'never balances.',
                    style: muted,
                  ),
                  value: ref.watch(shareDuesWithPlanrProvider),
                  onChanged: locked ? null : (v) => _setDues(context, ref, v),
                ),
                line,
                AppListTile(
                  key: const Key('conectrTaps'),
                  contentPadding: pad,
                  leading: const AppIcon(Icons.nfc_rounded),
                  title: const Text('ORBTR'),
                  subtitle: Tr(
                    access.read
                        ? 'Gets the names of your accounts and categories, '
                              'so an NFC tag you tap can add an entry.'
                        : 'NFC tags that add an entry. Turn on "Let AI apps '
                              'read" below to use it: ORBTR gets your account '
                              'names from the same copy.',
                    style: muted,
                  ),
                  trailing: _state(theme, _writeName(access.taps)),
                  onTap: locked || !access.read
                      ? null
                      : () => _openTaps(context, ref),
                ),
                line,
                AppListTile(
                  contentPadding: pad,
                  leading: const AppIcon(Icons.hub_outlined),
                  title: const Text('Connector'),
                  subtitle: Tr(
                    'Carries your backups, and entries you share with '
                    'friends you linked. You choose both in the Connector '
                    'app and in Persons.',
                    style: muted,
                  ),
                ),
                line,
                AppListTile(
                  key: const Key('conectrPrices'),
                  contentPadding: pad,
                  leading: const AppIcon(Icons.sync_rounded),
                  title: const Tr('Live prices'),
                  subtitle: Tr(
                    'Connector gets which funds and coins you matched, to '
                    'look up their prices. Never how much you hold.',
                    style: muted,
                  ),
                  trailing: _state(
                    theme,
                    ref.watch(livePricesProvider).valueOrNull?.on ?? false
                        ? tr('On')
                        : tr('Off'),
                  ),
                  onTap: () =>
                      context.push('/more/settings/advanced/live-prices'),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 8, 4, 0),
            child: Tr('FITNS and ExoMaps get nothing from XPENC.', style: muted),
          ),
          const SizedBox(height: 28),
          _sectionHead(
            theme,
            tr('Share with AI'),
            tr(
              'AI apps you connect to CONECTR, like Claude and ChatGPT. What '
              'they may read leaves this phone.',
            ),
          ),
          AppCard(
            child: Column(
              children: [
                AppSwitchListTile(
                  contentPadding: pad,
                  secondary: const AppIcon(Icons.auto_awesome_outlined),
                  title: const Tr('Let AI apps read'),
                  subtitle: Tr(
                    'They can read what you leave on below, and the names of '
                    'your categories.',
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
                line,
                AppSwitchListTile(
                  contentPadding: pad,
                  secondary: const AppIcon(Icons.edit_note_rounded),
                  title: const Tr('Let AI apps write'),
                  subtitle: Tr(
                    access.read
                        ? 'Set each module to ask you first or to add by '
                              'itself. Off here is off for all of them.'
                        : 'Turn on reading above first. Without it, AI apps '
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
                if (log.isNotEmpty) ...[
                  line,
                  AppListTile(
                    contentPadding: pad,
                    leading: const AppIcon(Icons.history_rounded),
                    title: const Tr('Added without asking'),
                    subtitle: Text(
                      log.first.summary ?? '',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: muted,
                    ),
                    trailing: AppIcon(
                      Icons.chevron_right_rounded,
                      color: cs.onSurfaceVariant,
                    ),
                    onTap: () => _openLog(context, log),
                  ),
                ],
              ],
            ),
          ),
          if (access.read) ...[
            const SizedBox(height: 20),
            _sectionLabel(theme, tr('What AI can do in each module')),
            AppCard(
              child: Column(
                children: [
                  for (final m in AiModule.values) ...[
                    if (m != AiModule.values.first) line,
                    _moduleTile(context, ref, m, access, locked),
                  ],
                ],
              ),
            ),
          ],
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
  ) {
    final (icon, title, _) = _module(module);
    final theme = Theme.of(context);
    final read = access.modules.contains(module);
    final write = access.writeFor(module);
    return AppListTile(
      key: ValueKey('aiModule-${module.name}'),
      contentPadding: const EdgeInsets.symmetric(horizontal: 16),
      leading: AppIcon(icon),
      title: Text(title),
      // What each one holds is in its sheet: here it has to fit a narrow
      // phone, twelve rows long.
      subtitle: Wrap(
        spacing: 12,
        children: [
          _state(theme, tr('Read: {0}', [read ? tr('On') : tr('Off')])),
          if (module.writable)
            _state(
              theme,
              tr('Write: {0}', [_writeName(write)]),
              strong: write == AiWrite.auto,
            ),
        ],
      ),
      trailing: AppIcon(
        Icons.chevron_right_rounded,
        color: theme.colorScheme.onSurfaceVariant,
      ),
      onTap: locked
          ? null
          : () => showAppSheet<void>(
              context: context,
              isScrollControlled: true,
              showDragHandle: true,
              builder: (_) => _ModuleSheet(
                module: module,
                onRead: (v) => _setModule(context, ref, module, v),
                onWrite: (w) => _setWrite(context, ref, module, w),
              ),
            ),
    );
  }

  Widget _state(ThemeData theme, String text, {bool strong = false}) => Text(
    text,
    style: theme.textTheme.labelMedium?.copyWith(
      color: strong
          ? theme.colorScheme.error
          : theme.colorScheme.onSurfaceVariant,
      fontWeight: strong ? FontWeight.w700 : null,
    ),
  );

  Widget _sectionHead(ThemeData theme, String title, String about) => Padding(
    padding: const EdgeInsets.fromLTRB(4, 0, 4, 12),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: theme.textTheme.titleMedium?.copyWith(
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          about,
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      ],
    ),
  );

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
    _writeChanged(context, ref, told);
  }

  /// False when the user thought better of Auto.
  Future<bool> _setWrite(
    BuildContext context,
    WidgetRef ref,
    AiModule module,
    AiWrite write,
  ) async {
    if (write == AiWrite.auto) {
      final (_, title, _) = _module(module);
      final sure = await _confirmAuto(
        context,
        title: tr('Let AI write in {0} without asking?', [title]),
        can: _canWrite(module),
        warning: switch (module) {
          AiModule.autoRules => tr(
            'An Auto payment goes on adding entries until you stop it.',
          ),
          AiModule.payees => tr(
            "A rename changes every past entry with that payee, and can't be "
            'undone.',
          ),
          AiModule.budgets => tr(
            'It can change the limits you have now, and which categories a '
            'budget of your own counts.',
          ),
          AiModule.people => tr(
            'A wrong entry changes what a person owes you, or you them.',
          ),
          _ => null,
        },
      );
      if (!sure || !context.mounted) return false;
    }
    final told = await setAiWrite(ref.read(dbProvider), [module], write);
    if (context.mounted) _writeChanged(context, ref, told);
    return true;
  }

  Future<void> _openTaps(BuildContext context, WidgetRef ref) =>
      showAppSheet<void>(
        context: context,
        isScrollControlled: true,
        showDragHandle: true,
        builder: (_) => _TapsSheet(
          onChanged: (w) async {
            if (w == AiWrite.auto &&
                !await _confirmAuto(
                  context,
                  title: tr('Add NFC tag taps without asking?'),
                  can: tr('Add the entry you set for that tag'),
                  warning: tr('A tag tapped twice adds it twice.'),
                  fromAi: false,
                )) {
              return;
            }
            final told = await setAiTaps(ref.read(dbProvider), w);
            if (context.mounted) _writeChanged(context, ref, told);
          },
        ),
      );

  /// Says what Auto means before it's on.
  Future<bool> _confirmAuto(
    BuildContext context, {
    required String title,
    required String can,
    String? warning,
    bool fromAi = true,
  }) async {
    final points = [
      can,
      tr(
        'It goes in the next time you open XPENC, with what already waits. '
        'You see it only afterwards.',
      ),
      if (fromAi) ...[
        tr(
          'AI makes mistakes. A wrong amount, a wrong account or the same '
          'entry twice changes your balances and stats.',
        ),
        tr(
          'Something an AI app reads elsewhere, like a web page or an '
          'email, can trick it into adding things.',
        ),
      ],
      ?warning,
      tr(
        'At most {0} a day go in like this. The rest wait in the Review '
        'Inbox.',
        [aiAutoDailyLimit],
      ),
      tr(
        "It can't delete entries or move real money, and what it adds is "
        'listed under "Added without asking".',
      ),
    ];
    return await showAppDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            title: Text(title),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (final point in points)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: Text('•  $point'),
                    ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(context).pop(false),
                child: const Tr('Cancel'),
              ),
              TextButton(
                key: const Key('allowAuto'),
                onPressed: () => Navigator.of(context).pop(true),
                child: const Tr('Allow Auto'),
              ),
            ],
          ),
        ) ??
        false;
  }

  void _writeChanged(BuildContext context, WidgetRef ref, bool told) {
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

  Future<void> _openLog(BuildContext context, List<AiAnswer> log) =>
      showAppSheet<void>(
        context: context,
        isScrollControlled: true,
        showDragHandle: true,
        builder: (context) => SafeArea(
          top: false,
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.sizeOf(context).height * 0.7,
            ),
            child: Material(
              type: MaterialType.transparency,
              child: ListView(
                shrinkWrap: true,
                children: [
                  for (final a in log)
                    AppListTile(
                      leading: AppIcon(
                        a.status == 'applied'
                            ? Icons.check_rounded
                            : Icons.error_outline_rounded,
                      ),
                      title: Text(a.summary ?? ''),
                      subtitle: Text(
                        [
                          if (a.at case final at?)
                            DateFormat('d MMM yyyy, h:mm a').format(at),
                          if (a.status != 'applied') tr('Not added'),
                        ].join(' · '),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      );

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

/// Off, Ask or Auto, with what each does.
class _WriteChoice extends StatelessWidget {
  const _WriteChoice({required this.value, required this.onChanged});

  final AiWrite value;

  /// Null while it can't be chosen.
  final ValueChanged<AiWrite>? onChanged;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Column(
      children: [
        for (final (write, title, about) in [
          (AiWrite.off, tr('Off'), tr('Nothing can be written here')),
          (
            AiWrite.ask,
            tr('Ask me'),
            tr('It waits in your Review Inbox until you accept it'),
          ),
          (
            AiWrite.auto,
            tr('Auto'),
            tr('It goes in without asking, the next time XPENC is open'),
          ),
        ])
          AppListTile(
            key: ValueKey('aiWrite-${write.name}'),
            enabled: onChanged != null,
            leading: AppIcon(
              write == value
                  ? Icons.radio_button_checked_rounded
                  : Icons.radio_button_off_rounded,
              color: write == value ? cs.primary : null,
            ),
            title: Text(title),
            subtitle: Text(about),
            onTap: onChanged == null || write == value
                ? null
                : () => onChanged!(write),
          ),
      ],
    );
  }
}

/// One module's Read and Write.
class _ModuleSheet extends ConsumerWidget {
  const _ModuleSheet({
    required this.module,
    required this.onRead,
    required this.onWrite,
  });

  final AiModule module;
  final ValueChanged<bool> onRead;
  final ValueChanged<AiWrite> onWrite;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final access = ref.watch(aiAccessProvider).valueOrNull ?? const AiAccess();
    final (_, title, about) = ConectrSettingsScreen._module(module);
    final read = access.modules.contains(module);
    final needsRead = module.writeNeedsRead && !read;
    return _ChoiceSheet(
      title: title,
      children: [
        AppSwitchListTile(
          key: const Key('aiRead'),
          title: const Tr('Read'),
          subtitle: Text(about),
          value: read,
          onChanged: onRead,
        ),
        AppListTile(
          title: const Tr('Write'),
          subtitle: Text(
            module.writable && !access.suggest
                ? tr('Turn on "Let AI apps write" first')
                : module.writable && needsRead
                ? tr('Turn on Read first')
                : ConectrSettingsScreen._canWrite(module),
          ),
        ),
        if (module.writable)
          _WriteChoice(
            value: access.writeFor(module),
            onChanged: needsRead || !access.suggest ? null : onWrite,
          ),
      ],
    );
  }
}

/// What a tapped NFC tag may do.
class _TapsSheet extends ConsumerWidget {
  const _TapsSheet({required this.onChanged});

  final ValueChanged<AiWrite> onChanged;

  @override
  Widget build(BuildContext context, WidgetRef ref) => _ChoiceSheet(
    title: tr('NFC tags from ORBTR'),
    children: [
      _WriteChoice(
        value: ref.watch(aiAccessProvider).valueOrNull?.taps ?? AiWrite.off,
        onChanged: onChanged,
      ),
    ],
  );
}

class _ChoiceSheet extends StatelessWidget {
  const _ChoiceSheet({required this.title, required this.children});

  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => SafeArea(
    top: false,
    child: SingleChildScrollView(
      padding: const EdgeInsets.only(bottom: 16),
      child: Material(
        type: MaterialType.transparency,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 8),
              child: Text(
                title,
                style: Theme.of(context).textTheme.titleLarge?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            ...children,
          ],
        ),
      ),
    ),
  );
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
