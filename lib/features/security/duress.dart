import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/routing/app_router.dart';
import '../../data/duress_db.dart';
import '../../data/providers.dart';
import '../../data/tables.dart';
import '../data_export/backup_keys.dart';
import '../data_export/backup_service.dart';

/// What the lock screen does when the duress PIN is typed (GitHub #245) —
/// [DuressAction] says which. Returns once the app is ready to be shown;
/// the lock screen then opens as for any correct PIN, so nothing on screen
/// differs from an ordinary unlock.
Future<void> runDuress(WidgetRef ref, DuressAction action) async {
  switch (action) {
    case DuressAction.decoy:
      await openDecoy(ref);
    case DuressAction.wipe:
      await wipeEverything(ref);
    case DuressAction.backupWipe:
      // A backup that can't be made or checked doesn't stop the wipe: under
      // duress, the data staying readable is the worse outcome — and the
      // setup screen says so.
      await BackupService(realDb(ref)).backupAndVerify();
      await wipeEverything(ref);
  }
}

/// Switches the whole app over to the decoy ledger, getting it ready first.
Future<void> openDecoy(WidgetRef ref) async {
  final real = await realDb(ref).getSettings();
  await ref.read(decoyDbProvider).prepareAsDecoyOf(real);
  ref.read(decoyActiveProvider.notifier).state = true;
  // Whatever page was open belonged to the real ledger.
  appRouter.go('/');
}

/// Back from the decoy to the real ledger — the real PIN was typed.
void leaveDecoy(WidgetRef ref) {
  if (!ref.read(decoyActiveProvider)) return;
  ref.read(decoyActiveProvider.notifier).state = false;
  appRouter.go('/');
}

/// Erases XPENC on this phone: the real ledger and every setting (it opens
/// as a fresh install would), the decoy, and the backup encryption keys.
/// Backup files already in the backup folder are the user's, outside the
/// app, and stay — encrypted ones then open with their password only.
Future<void> wipeEverything(WidgetRef ref) async {
  final real = realDb(ref);
  await real.factoryReset();
  try {
    await BackupKeys.device.forgetAll();
  } catch (_) {
    // XPENC web keeps no keys.
  }
  try {
    await ref.read(decoyDbProvider).resetDecoy();
  } catch (_) {}
  ref.read(decoyActiveProvider.notifier).state = false;
  // Nothing left for a reminder to be about.
  try {
    final notifications = ref.read(notificationServiceProvider);
    await notifications.syncReminders();
    await notifications.syncRecurringNotifications();
    await notifications.syncCreditCardReminders();
    await notifications.syncExpenseReminder();
    await notifications.syncQuickAddNotification();
  } catch (_) {}
  appRouter.go('/onboarding');
}
