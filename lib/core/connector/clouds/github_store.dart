import 'dart:typed_data';

import '../connector_handoff.dart' show connectorPulledFileName;
import '../sync/backup_meta.dart';
import '../sync/connector_state.dart';
import '../sync/github_backup_api.dart';
import 'cloud_store.dart';

/// The repo and file every Connector device shares — the same names the
/// Connector app uses (`CONECTR/lib/core/config/app_config.dart`,
/// `SyncApp.xpenc`): one private `EXOBACKUPS` repo with a folder per app
/// (GitHub #240 — XPENC web still wrote the old `XPENC-BACKUP` repo, so it
/// and the phone never saw each other's backups).
const connectorRepo = 'EXOBACKUPS';
const connectorFile = 'XPENC BACKUP/$connectorPulledFileName';

/// Where XPENC's backups went before [connectorRepo]. Read once, to carry
/// the latest one across; never written again.
const legacyConnectorRepo = 'XPENC-BACKUP';
const legacyConnectorFile = connectorPulledFileName;

/// Backups as commits to one file in a private repo of the user's.
class GithubStore implements CloudStore {
  GithubStore(this._api, this._state);

  final GithubBackupApi _api;
  final ConnectorState _state;
  final _shas = <String, String?>{};

  String get _token => _state.token ?? (throw CloudLoginNeeded());

  Future<String> _owner() async => _state.login ??= await _api.login(_token);

  @override
  Future<RemoteBackup?> latest() async {
    final owner = await _owner();
    final commit =
        await _api.latestCommit(_token, owner, connectorRepo, connectorFile) ??
        await _carryOverLegacy(_token, owner);
    if (commit == null) return null;
    return RemoteBackup(
      commitSha: commit.sha,
      committedAt: commit.date,
      meta: BackupMeta.parse(commit.message),
    );
  }

  @override
  Future<Uint8List?> download(RemoteBackup backup) async => _api.fileBytes(
    _token,
    await _owner(),
    connectorRepo,
    connectorFile,
    ref: backup.commitSha,
  );

  @override
  Future<String?> contentSha(RemoteBackup backup) async =>
      _shas[backup.commitSha] ??= await _api.fileSha(
        _token,
        await _owner(),
        connectorRepo,
        connectorFile,
        ref: backup.commitSha,
      );

  @override
  Future<RemoteBackup> upload(
    List<int> bytes,
    BackupMeta meta, {
    required RemoteBackup? replacing,
  }) async {
    final owner = await _owner();
    if (!await _api.repoExists(_token, owner, connectorRepo)) {
      await _api.createPrivateRepo(_token, connectorRepo);
    }
    final commitSha = await _api.putFile(
      _token,
      owner,
      connectorRepo,
      connectorFile,
      bytes: bytes,
      message: meta.toCommitMessage(),
      // The file as of the commit just checked: if another device pushed
      // since, the write is refused instead of replacing what nobody saw.
      existingSha: replacing == null ? null : await contentSha(replacing),
    );
    return RemoteBackup(
      commitSha: commitSha,
      committedAt: meta.backupModifiedAt,
      meta: meta,
    );
  }

  /// The first time [connectorRepo] has no XPENC backup, the old
  /// [legacyConnectorRepo]'s latest is copied in — same bytes, same commit
  /// message — exactly as the Connector app does, so nothing is lost and
  /// devices that were in step stay in step. The old repo is left as it was.
  Future<RemoteCommit?> _carryOverLegacy(String token, String owner) async {
    final legacy = await _api.latestCommit(
      token,
      owner,
      legacyConnectorRepo,
      legacyConnectorFile,
    );
    if (legacy == null) return null;
    final bytes = await _api.fileBytes(
      token,
      owner,
      legacyConnectorRepo,
      legacyConnectorFile,
      ref: legacy.sha,
    );
    if (bytes == null) return null;
    if (!await _api.repoExists(token, owner, connectorRepo)) {
      await _api.createPrivateRepo(token, connectorRepo);
    }
    try {
      await _api.putFile(
        token,
        owner,
        connectorRepo,
        connectorFile,
        bytes: bytes,
        message: legacy.message,
      );
    } on GithubConflict {
      // Another device carried it over first: that copy is the one.
    }
    return _api.latestCommit(token, owner, connectorRepo, connectorFile);
  }
}
