import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/connector/auth/supabase_auth_api.dart';
import '../../core/connector/clouds/cloud_store.dart';
import '../../core/connector/clouds/exocloud_crypto.dart';
import '../../core/connector/clouds/exocloud_store.dart';
import '../../core/connector/connector_platform.dart';
import '../../core/connector/sync/backup_meta.dart';
import '../../core/connector/sync/connector_engine.dart';
import '../../core/connector/sync/connector_state.dart';
import '../../core/routing/app_router.dart';
import '../../data/providers.dart';
import '../../core/l10n/l10n.dart';
import '../data_export/backup_crypto.dart';

/// The sign-in's return when this page load is one — taken (and wiped from
/// the address) in `main`, before the router reads the address.
LoginReturn? connectorLoginReturn;

/// What the Connector page shows.
class ConnectorView {
  const ConnectorView({
    required this.available,
    required this.state,
    this.busy = false,
    this.waiting,
    this.waitingEmpty = false,
    this.exoAccount,
    this.message,
  });

  /// False everywhere but XPENC web — phones have the Connector app.
  final bool available;
  final ConnectorState state;
  final bool busy;

  /// A backup in the cloud this browser won't upload over by itself: another
  /// device's it hasn't taken in, or — [waitingEmpty] — any, while this
  /// browser's ledger is empty.
  final RemoteBackup? waiting;
  final bool waitingEmpty;

  /// While ExoCloud's key is being set up: the account's side of it. Null
  /// until it's been read.
  final ExoCloudAccount? exoAccount;

  /// The last thing that happened, said plainly.
  final String? message;

  ConnectorView copyWith({
    ConnectorState? state,
    bool? busy,
    RemoteBackup? waiting,
    bool clearWaiting = false,
    ExoCloudAccount? exoAccount,
    String? message,
  }) => ConnectorView(
    available: available,
    state: state ?? this.state,
    busy: busy ?? this.busy,
    waiting: clearWaiting ? null : waiting ?? this.waiting,
    waitingEmpty: clearWaiting ? false : waitingEmpty,
    exoAccount: exoAccount ?? this.exoAccount,
    message: message ?? this.message,
  );
}

/// XPENC web's built-in Connector: off until the user connects a cloud, then
/// syncing while the app is open — shortly after it starts, about 20 s after
/// changes settle (2 minutes at most, however busy), and every 10 minutes
/// for backups from other devices.
class ConnectorController extends Notifier<ConnectorView> {
  ConnectorEngine? _engine;
  Timer? _poll;
  Timer? _first;
  Timer? _settle;
  StreamSubscription<void>? _changes;

  /// The first change since the last sync — a steady stream of writes
  /// mustn't push the upload back forever.
  DateTime? _changedSince;

  static const _afterChange = Duration(seconds: 20);
  static const _atMost = Duration(minutes: 2);
  static const _every = Duration(minutes: 10);

  @override
  ConnectorView build() {
    ref.onDispose(_stop);
    final platform = connectorPlatform;
    if (platform == null) {
      return ConnectorView(available: false, state: ConnectorState());
    }
    _engine = ConnectorEngine(
      cloud: platform.cloud,
      store: platform.store,
      ledger: _AppLedger(ref),
      deviceName: platform.deviceName,
    );
    String? message;
    final login = connectorLoginReturn;
    connectorLoginReturn = null;
    switch (login) {
      case LoginCode():
        message = tr('Finishing sign-in…');
        Future.microtask(() => _finishReturn(platform, login));
      case LoginFailed(:final cloud, :final error):
        message = _couldNotConnect(cloud, error);
      case null:
        break;
    }
    final state = platform.store.load();
    if (state.connected) _start();
    if (state.awaitingKey && login is! LoginCode) {
      Future.microtask(loadExoAccount);
    }
    return ConnectorView(
      available: true,
      state: state,
      busy: login is LoginCode,
      message: message,
    );
  }

  /// Trades the sign-in's one-time code for the tokens, then connects.
  Future<void> _finishReturn(ConnectorPlatform platform, LoginCode code) async {
    try {
      await _finish(
        code.cloud,
        await platform.auth.exchange(
          code: code.code,
          verifier: code.verifier,
          now: DateTime.now(),
        ),
      );
    } catch (e) {
      state = state.copyWith(
        busy: false,
        message: _couldNotConnect(code.cloud, e),
      );
    }
  }

  Future<void> _finish(Cloud cloud, SignedIn signedIn) async {
    final token = signedIn.providerToken;
    final exo = cloud == Cloud.exoCloud;
    if (!exo && (token == null || token.isEmpty)) {
      throw ConnectorAuthException(
        tr("{0} didn't hand over access. Try again.", [cloud.label]),
      );
    }
    _stop();
    final engine = _engine!;
    // Signing in to ExoCloud again: the key here only stays if it's still
    // this account's, which [loadExoAccount] finds out.
    final before = engine.store.load();
    final keptKey = exo && before.cloud == cloud ? before.exoKey : null;
    engine
      ..setExoCloudKey(null)
      ..connect(
        exo ? null : token,
        to: cloud,
        login: switch (cloud) {
          // Asked of GitHub itself: the account's email isn't its username.
          Cloud.github => null,
          _ => signedIn.login ?? cloud.label,
        },
        session: signedIn.session,
      );
    if (exo) return loadExoAccount(keptKey: keptKey);
    _connected();
  }

  void _connected() {
    final saved = _engine!.store.load();
    state = ConnectorView(
      available: true,
      state: saved,
      message: tr('{0} connected.', [saved.cloud.label]),
    );
    _start();
  }

  /// Signed in to ExoCloud: reads whether the account has a key yet, so the
  /// page can ask for it or make one. With [keptKey] still the account's,
  /// there's nothing to ask.
  Future<void> loadExoAccount({String? keptKey}) async {
    final engine = _engine!;
    state = ConnectorView(
      available: true,
      state: engine.store.load(),
      busy: true,
    );
    try {
      final account = await connectorPlatform!.exoCloud.account();
      if (keptKey != null) {
        final key = base64Decode(keptKey);
        if (ExoCloudCrypto.keyCheck(key) == account.keyCheck) {
          engine.setExoCloudKey(key);
          return _connected();
        }
      }
      state = state.copyWith(busy: false, exoAccount: account);
    } on CloudException catch (e) {
      if (e.needsLogin) return disconnect(message: _loginNeeded(Cloud.exoCloud));
      state = state.copyWith(busy: false, message: _cloudError(e));
    } catch (_) {
      state = state.copyWith(busy: false, message: _unreachable());
    }
  }

  /// The account's first device: [key] is its ExoCloud key from now on.
  Future<void> useNewExoKey(List<int> key) async {
    if (state.busy) return;
    state = state.copyWith(busy: true);
    try {
      final mine = await connectorPlatform!.exoCloud.claimKeyCheck(
        ExoCloudCrypto.keyCheck(key),
      );
      if (mine) {
        _engine!.setExoCloudKey(key);
        return _connected();
      }
      await loadExoAccount();
      state = state.copyWith(
        message: tr(
          'Another device just set ExoCloud up. Enter the recovery key it '
          'showed; the one shown here isn\'t used.',
        ),
      );
    } on CloudException catch (e) {
      state = state.copyWith(busy: false, message: _cloudError(e));
    } catch (_) {
      state = state.copyWith(busy: false, message: _unreachable());
    }
  }

  /// A later device: takes the recovery key [typed]. Returns what's wrong
  /// with it, or null once it's in use.
  String? enterRecoveryKey(String typed) {
    try {
      final key = ExoCloudCrypto.fromRecoveryKey(typed);
      if (ExoCloudCrypto.keyCheck(key) != state.exoAccount?.keyCheck) {
        return tr("That isn't this account's recovery key.");
      }
      _engine!.setExoCloudKey(key);
      _connected();
      return null;
    } on BadRecoveryKey catch (e) {
      return e.message;
    }
  }

  /// Emails a sign-in code, for ExoCloud. Throws in words.
  Future<void> sendEmailCode(String email) =>
      connectorPlatform!.auth.sendEmailCode(email);

  Future<void> signInWithEmailCode(String email, String code) async {
    final signedIn = await connectorPlatform!.auth.verifyEmailCode(
      email,
      code,
      now: DateTime.now(),
    );
    // A sync under way would save the old sign-in back over this one.
    while (state.busy) {
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
    await _finish(Cloud.exoCloud, signedIn);
  }

  void _start() {
    _stop();
    final db = ref.read(dbProvider);
    _changes = db.tableUpdates().listen((_) {
      final now = DateTime.now();
      final due = (_changedSince ??= now).add(_atMost);
      final settled = now.add(_afterChange);
      _settle?.cancel();
      _settle = Timer(
        settled.isAfter(due) ? due.difference(now) : _afterChange,
        () => syncNow(quiet: true),
      );
    });
    _poll = Timer.periodic(_every, (_) => syncNow(quiet: true));
    // Once the app has settled in — its own start-up writes don't move this.
    _first = Timer(const Duration(seconds: 3), () => syncNow(quiet: true));
  }

  void _stop() {
    _poll?.cancel();
    _first?.cancel();
    _settle?.cancel();
    _changes?.cancel();
    _poll = _first = _settle = null;
    _changes = null;
    _changedSince = null;
  }

  /// Leaves for [provider]'s sign-in; the page reloads connected to [cloud].
  void connect(Cloud cloud, LoginProvider provider) {
    final now = state.state;
    connectorPlatform?.startLogin(
      cloud,
      provider,
      again: now.connected && now.cloud == cloud ? now.login : null,
    );
  }

  void disconnect({String? message}) {
    _stop();
    _engine?.disconnect();
    state = ConnectorView(
      available: true,
      state: _engine?.store.load() ?? ConnectorState(),
      message: message ?? tr('Disconnected. Nothing leaves this browser now.'),
    );
  }

  /// One round of sync. [quiet] is the automatic kind: no message unless a
  /// backup from another device is waiting.
  Future<void> syncNow({bool quiet = false}) async {
    // The duress decoy (GitHub #245) must never reach the cloud: its made-up
    // ledger would replace the real one there.
    if (ref.read(decoyActiveProvider)) return;
    final engine = _engine;
    if (engine == null || state.busy || !engine.store.load().connected) {
      return;
    }
    state = state.copyWith(busy: true);
    final cloud = state.state.cloud;
    // What this round sees covers every change made so far.
    _changedSince = null;
    String? message;
    RemoteBackup? waiting;
    var waitingEmpty = false;
    try {
      switch (await engine.sync()) {
        case Uploaded():
          message = tr('Backed up to {0}.', [cloud.label]);
        case UpToDate():
          message = quiet ? null : tr('Everything is up to date.');
        case RemoteWaiting(
          :final remote,
          :final alreadyDismissed,
          :final emptyHere,
        ):
          waiting = remote;
          waitingEmpty = emptyHere;
          if (quiet && !alreadyDismissed) _announce(remote, emptyHere);
      }
    } on CloudConflict {
      message = tr('Another device uploaded at the same moment. Trying again.');
      _settle?.cancel();
      _settle = Timer(_afterChange, () => syncNow(quiet: true));
    } on CloudException catch (e) {
      message = e.needsLogin ? _loginNeeded(cloud) : _cloudError(e);
      _recordProblem(engine, message, needsLogin: e.needsLogin);
    } on FormatException catch (e) {
      message = tr('That didn\'t work: {0}', [_plain(e)]);
    } catch (_) {
      // Offline, mostly: tried again on the next change or check.
      message = quiet ? null : _unreachable();
    } finally {
      state = ConnectorView(
        available: true,
        state: engine.store.load(),
        waiting: waiting,
        waitingEmpty: waitingEmpty,
        message: message ?? state.message,
      );
    }
  }

  /// The first half of "Use it": [remote]'s backup, downloaded and opened
  /// (asking for its password if it's locked) so the page can show what's
  /// in it before anything is replaced. Null, with the reason said, if it
  /// couldn't be.
  Future<FetchedBackup?> fetchRemote(RemoteBackup remote) async {
    if (state.busy) return null;
    state = state.copyWith(busy: true);
    try {
      final fetched = await _engine!.fetch(remote);
      state = state.copyWith(busy: false);
      return fetched;
    } catch (e) {
      state = state.copyWith(
        busy: false,
        message: tr('That didn\'t work: {0}', [_plain(e)]),
      );
      return null;
    }
  }

  /// "Use it": this browser takes [backup] in and carries on from it.
  Future<void> useFetched(FetchedBackup backup) => _act(
    () => _engine!.importFetched(backup),
    done: tr('This browser now has the backup from {0}.', [
      _from(backup.remote),
    ]),
  );

  /// Clear all data wiped this browser's ledger: see
  /// [ConnectorEngine.startOver]. The wipe's own writes set off the next
  /// check, which offers the cloud's backup.
  void ledgerCleared() {
    final engine = _engine;
    if (engine == null) return;
    engine.startOver();
    state = state.copyWith(state: engine.store.load(), clearWaiting: true);
  }

  /// "Keep this browser's": uploads over [remote] — the user's call.
  Future<void> keepThisBrowser(RemoteBackup remote) => _act(() async {
    try {
      await _engine!.overwriteRemote(remote);
    } on ArgumentError {
      // Its password wasn't given: nothing was uploaded.
      throw ArgumentError(
        tr(
          "The backup in {0} is locked. This browser's goes up locked the "
          "same way, and that needs the backup's password.",
          [state.state.cloud.label],
        ),
      );
    }
  }, done: tr("Backed up this browser's data over the one from {0}.", [_from(remote)]));

  void notNow(RemoteBackup remote) {
    _engine?.dismiss(remote);
    state = state.copyWith(
      state: _engine?.store.load(),
      message: tr('Uploads from this browser wait until you choose.'),
    );
  }

  Future<void> _act(
    Future<void> Function() action, {
    required String done,
  }) async {
    if (state.busy) return;
    state = state.copyWith(busy: true);
    try {
      await action();
      state = state.copyWith(
        busy: false,
        state: _engine!.store.load(),
        clearWaiting: true,
        message: done,
      );
    } catch (e) {
      state = state.copyWith(
        busy: false,
        state: _engine!.store.load(),
        message: e is CloudConflict
            ? tr('Another device uploaded meanwhile — nothing was overwritten. '
                  'Sync again to see it.')
            : tr('That didn\'t work: {0}', [_plain(e)]),
      );
    }
  }

  void _recordProblem(
    ConnectorEngine engine,
    String problem, {
    required bool needsLogin,
  }) => engine.store.save(
    engine.store.load()
      ..problem = problem
      ..needsLogin = needsLogin,
  );

  static String _couldNotConnect(Cloud cloud, Object error) =>
      tr("Couldn't connect {0}: {1}", [cloud.label, error]);

  /// Google's access lasts an hour in a browser, so there this is routine.
  static String _loginNeeded(Cloud cloud) => cloud == Cloud.googleDrive
      ? tr('Google Drive needs you to sign in again to carry on syncing.')
      : tr('{0} access was revoked or has expired. Sign in again.', [
          cloud.label,
        ]);

  String _cloudError(CloudException e) =>
      tr('{0} error: {1}', [state.state.cloud.label, e.message]);

  String _unreachable() => tr("Couldn't reach {0}. Check your connection.", [
    state.state.cloud.label,
  ]);

  /// Says what's in the cloud, never that it's "newer": which data is newer
  /// is exactly what sync can't tell, and the page shows the counts.
  void _announce(RemoteBackup remote, bool emptyHere) => showAppSnackBar(
    emptyHere
        ? tr('This browser is empty. The backup from {0} is in {1}.', [
            _from(remote),
            state.state.cloud.label,
          ])
        : tr(
            "A backup from {0} is in {1} that this browser hasn't taken in.",
            [_from(remote), state.state.cloud.label],
          ),
    action: SnackBarAction(
      label: tr('Review'),
      onPressed: () => appRouter.push('/more/settings/connector'),
    ),
  );

  static String _from(RemoteBackup remote) =>
      remote.deviceName ?? 'another device';

  /// These messages are already written for people.
  static Object _plain(Object e) => switch (e) {
    ArgumentError() => e.message,
    FormatException() => e.message,
    StateError() => e.message,
    _ => e,
  };
}

final connectorProvider = NotifierProvider<ConnectorController, ConnectorView>(
  ConnectorController.new,
);

/// The ledger as Connector sees it: XPENC's own backup dump, and its own
/// import — the same validation and all-or-nothing replace as Import from
/// file. A lock is a [BackupKey]'s JSON: the key an encrypted backup
/// opened with, which XPENC web keeps nowhere but [ConnectorState.lock].
class _AppLedger implements ConnectorLedger {
  _AppLedger(this._ref);

  final Ref _ref;

  @override
  Future<Map<String, dynamic>> export() => _ref.read(dbProvider).exportAll();

  @override
  Future<OpenedBackup> open(
    String fileText, {
    Map<String, dynamic>? knownLock,
  }) async {
    final opened = await _ref
        .read(backupServiceProvider)
        .openBackup(fileText, alsoTry: BackupKey.fromJson(knownLock));
    return OpenedBackup(opened.dump, lock: opened.key?.toJson());
  }

  @override
  Future<Map<String, dynamic>?> lockOf(
    String fileText, {
    Map<String, dynamic>? knownLock,
  }) async => (await _ref
      .read(backupServiceProvider)
      .lockOf(fileText, alsoTry: BackupKey.fromJson(knownLock)))
      ?.toJson();

  @override
  Future<void> import(Map<String, dynamic> dump) =>
      _ref.read(dbProvider).importAll(dump);

  @override
  Future<String> fileText(
    Map<String, dynamic> dump, {
    Map<String, dynamic>? lock,
  }) async {
    if (lock == null) return const JsonEncoder.withIndent('  ').convert(dump);
    final key = BackupKey.fromJson(lock);
    // Never plain text in its place: an upload waits rather than leak.
    if (key == null) {
      throw StateError(
        "This browser's backup key can't be read. Use the cloud's backup "
        'again to fix it.',
      );
    }
    return BackupCrypto.seal(jsonEncode(dump), key);
  }
}
