import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/connector/dues/dues_feed.dart';
import '../../core/platform/platform_features.dart';
import '../../core/widgets/app_surfaces.dart';
import '../connector/ai_suggestions_screen.dart';
import '../../data/database.dart';
import '../../data/providers.dart';
import '../../core/l10n/l10n.dart';

/// Notifications — the master switch, the daily expense reminder, and quick
/// add straight from a notification's reply field.
class NotificationsSettingsScreen extends ConsumerWidget {
  const NotificationsSettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final trailingStyle = theme.textTheme.bodyMedium?.copyWith(
      color: cs.onSurfaceVariant,
    );

    final settingsAsync = ref.watch(settingsProvider);
    // Never crash while settings are still loading — fall back to a safe default.
    final notificationsEnabled =
        settingsAsync.valueOrNull?.notificationsEnabled ?? false;
    final expenseReminder = ref.watch(expenseReminderProvider);
    final notificationQuickAddEnabled = ref.watch(
      notificationQuickAddEnabledProvider,
    );

    return Scaffold(
      appBar: AppTopBar(title: const Tr('Notifications')),
      body: ListView(
        // Explicit padding drops ListView's nav-bar inset; re-add it (#137).
        padding: EdgeInsets.fromLTRB(
          20,
          4,
          20,
          32 + MediaQuery.of(context).padding.bottom,
        ),
        children: [
          AppCard(
            child: AppSwitchListTile(
              contentPadding: const EdgeInsets.symmetric(horizontal: 16),
              secondary: const AppIcon(Icons.notifications_outlined),
              title: const Tr('Notifications'),
              subtitle: Tr(
                'Budget alerts and payment reminders.',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: cs.onSurfaceVariant,
                ),
              ),
              value: notificationsEnabled,
              onChanged: (v) => _toggleNotifications(ref, v),
            ),
          ),
          const SizedBox(height: 12),
          AppCard(
            child: Column(
              children: [
                AppSwitchListTile(
                  contentPadding: const EdgeInsets.symmetric(horizontal: 16),
                  secondary: const AppIcon(Icons.edit_note_rounded),
                  title: const Tr('Daily logging reminder'),
                  subtitle: Text(
                    expenseReminder.enabled
                        ? tr("A daily nudge at {0} to log today's spending", [
                            _timeLabel(
                              expenseReminder.hour,
                              expenseReminder.minute,
                            ),
                          ])
                        : tr(
                            "Not tied to any bill — just a nudge to log today's spending",
                          ),
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: cs.onSurfaceVariant,
                    ),
                  ),
                  value: expenseReminder.enabled,
                  onChanged: (v) => _setExpenseReminder(
                    ref,
                    enabled: v,
                    hour: expenseReminder.hour,
                    minute: expenseReminder.minute,
                  ),
                ),
                if (expenseReminder.enabled) ...[
                  Divider(height: 1, indent: 60),
                  AppListTile(
                    contentPadding: const EdgeInsets.symmetric(horizontal: 16),
                    leading: const AppIcon(Icons.schedule_outlined),
                    title: const Tr('Time'),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          _timeLabel(
                            expenseReminder.hour,
                            expenseReminder.minute,
                          ),
                          style: trailingStyle,
                        ),
                        const SizedBox(width: 4),
                        AppIcon(
                          Icons.chevron_right_rounded,
                          color: cs.onSurfaceVariant,
                        ),
                      ],
                    ),
                    onTap: () =>
                        _pickExpenseReminderTime(context, ref, expenseReminder),
                  ),
                ],
              ],
            ),
          ),
          if (PlatformFeatures.quickAddNotification) ...[
            const SizedBox(height: 12),
            AppCard(
              child: Column(
                children: [
                  AppSwitchListTile(
                    contentPadding: const EdgeInsets.symmetric(horizontal: 16),
                    secondary: const AppIcon(Icons.flash_on_outlined),
                    title: const Tr('Quick add from notification'),
                    subtitle: Text(
                      notificationsEnabled
                          ? tr(
                              'Reply to the notification with an amount — it '
                              'posts straight away, uncategorised, with no '
                              'need to open the app.',
                            )
                          : tr('Turn on Notifications above first.'),
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: cs.onSurfaceVariant,
                      ),
                    ),
                    value: notificationQuickAddEnabled,
                    onChanged: notificationsEnabled
                        ? (v) => _toggleQuickAdd(ref, v)
                        : null,
                  ),
                  if (notificationQuickAddEnabled) ...[
                    Divider(height: 1, indent: 60),
                    _QuickAddAccountTile(trailingStyle: trailingStyle),
                    Divider(height: 1, indent: 60),
                    // GitHub #256: the notification as a progress card.
                    AppSwitchListTile(
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 16,
                      ),
                      secondary: const AppIcon(Icons.donut_large_rounded),
                      title: const Tr('Show spending'),
                      subtitle: Tr(
                        'This period\'s spending against your budgets, with '
                        'a bar, what\'s left and your top categories.',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: cs.onSurfaceVariant,
                        ),
                      ),
                      value: ref.watch(notificationSummaryEnabledProvider),
                      onChanged: (v) =>
                          ref.read(dbProvider).setNotificationSummaryEnabled(v),
                    ),
                  ],
                ],
              ),
            ),
          ],
          // PLANR is offline too; Connector carries the dues across.
          if (PlatformFeatures.connectorFriendsApp) ...[
            const SizedBox(height: 12),
            AppCard(
              child: AppSwitchListTile(
                contentPadding: const EdgeInsets.symmetric(horizontal: 16),
                secondary: const AppIcon(Icons.event_available_outlined),
                title: const Tr('Send dues to PLANR'),
                subtitle: Tr(
                  'Reminders, bills, card bills and money lent show up as '
                  'reminders in PLANR, passed on by the Connector app on '
                  'this phone. Only names, amounts and dates — never '
                  'balances.',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: cs.onSurfaceVariant,
                  ),
                ),
                value: ref.watch(shareDuesWithPlanrProvider),
                onChanged: (v) => _toggleShareDues(context, ref, v),
              ),
            ),
            const SizedBox(height: 12),
            const AiSharingCard(),
          ],
        ],
      ),
    );
  }

  Future<void> _toggleShareDues(
    BuildContext context,
    WidgetRef ref,
    bool value,
  ) async {
    final db = ref.read(dbProvider);
    await db.setShareDuesWithPlanr(value);
    if (!value) {
      // Connector drops them, and PLANR clears its XPENC reminders.
      await DuesBridge.send(null);
      return;
    }
    final sent = await publishDues(db);
    if (sent || !context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Tr(
          'Install or update the Connector app — it carries your dues to '
          'PLANR. XPENC sends them as soon as it can.',
        ),
      ),
    );
  }

  Future<void> _toggleNotifications(WidgetRef ref, bool value) async {
    await ref.read(dbProvider).setNotificationsEnabled(value);
    if (value) {
      await ref.read(notificationServiceProvider).requestPermission();
    }
    // Quick add rides on this master switch — reflect an "off" immediately
    // rather than leaving the shortcut up until the next resume.
    await ref.read(notificationServiceProvider).syncQuickAddNotification();
  }

  Future<void> _toggleQuickAdd(WidgetRef ref, bool value) async {
    await ref.read(dbProvider).setNotificationQuickAddEnabled(value);
    await ref.read(notificationServiceProvider).syncQuickAddNotification();
  }

  Future<void> _setExpenseReminder(
    WidgetRef ref, {
    required bool enabled,
    required int hour,
    required int minute,
  }) async {
    await ref
        .read(dbProvider)
        .setExpenseReminder(enabled: enabled, hour: hour, minute: minute);
    await ref.read(notificationServiceProvider).syncExpenseReminder();
  }

  Future<void> _pickExpenseReminderTime(
    BuildContext context,
    WidgetRef ref,
    ExpenseReminderSettings current,
  ) async {
    final picked = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: current.hour, minute: current.minute),
    );
    if (picked == null) return;
    await _setExpenseReminder(
      ref,
      enabled: true,
      hour: picked.hour,
      minute: picked.minute,
    );
  }

  String _timeLabel(int hour, int minute) {
    final period = hour < 12 ? 'AM' : 'PM';
    final h = hour % 12 == 0 ? 12 : hour % 12;
    return '$h:${minute.toString().padLeft(2, '0')} $period';
  }
}

/// Which account a quick-add reply posts to — "First account" (the default,
/// no explicit choice made) or a specific one, picked from the same list
/// [AppDatabase.resolveQuickAddAccountId] falls back to.
class _QuickAddAccountTile extends ConsumerWidget {
  const _QuickAddAccountTile({required this.trailingStyle});

  final TextStyle? trailingStyle;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cs = Theme.of(context).colorScheme;
    final accounts = ref.watch(balanceAccountsProvider).valueOrNull ?? const [];
    final chosenId = ref.watch(quickAddAccountIdProvider);
    final chosen = accounts.where((a) => a.id == chosenId).firstOrNull;

    return AppListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 16),
      leading: const AppIcon(Icons.account_balance_wallet_outlined),
      title: const Tr('Posts to'),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(chosen?.name ?? tr('First account'), style: trailingStyle),
          const SizedBox(width: 4),
          AppIcon(Icons.chevron_right_rounded, color: cs.onSurfaceVariant),
        ],
      ),
      onTap: () => _pick(context, ref, accounts, chosenId),
    );
  }

  Future<void> _pick(
    BuildContext context,
    WidgetRef ref,
    List<AccountRow> accounts,
    int? chosenId,
  ) async {
    // A record, not a bare `int?`: "First account" is a real pick whose
    // value is null, which a bare `int?` return can't tell apart from the
    // sheet being dismissed with no pick at all (also null) — that
    // ambiguity would silently reset an explicit choice back to "First
    // account" on every accidental dismiss.
    final result = await showAppSheet<({int? accountId})>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
              child: Tr(
                'Post to',
                style: Theme.of(sheetContext).textTheme.titleLarge,
              ),
            ),
            RadioListTile<int?>(
              title: const Tr('First account'),
              subtitle: const Tr('Whichever tops your Accounts list'),
              value: null,
              // ignore: deprecated_member_use
              groupValue: chosenId,
              // ignore: deprecated_member_use
              onChanged: (v) => Navigator.of(sheetContext).pop((accountId: v)),
            ),
            for (final a in accounts)
              RadioListTile<int?>(
                title: Text(a.name),
                value: a.id,
                // ignore: deprecated_member_use
                groupValue: chosenId,
                // ignore: deprecated_member_use
                onChanged: (v) =>
                    Navigator.of(sheetContext).pop((accountId: v)),
              ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
    if (!context.mounted || result == null) return;
    if (result.accountId != chosenId) {
      await ref.read(dbProvider).setQuickAddAccount(result.accountId);
    }
  }
}
