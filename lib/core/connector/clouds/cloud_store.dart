import 'dart:typed_data';

import '../sync/backup_meta.dart';

/// Where XPENC web keeps its backups — the Connector app's own three
/// choices, with its own names for them
/// (`CONECTR/lib/core/backup/backup_destination.dart`).
enum Cloud {
  googleDrive('google_drive', 'Google Drive'),
  exoCloud('exocloud', 'ExoCloud'),
  github('github', 'GitHub');

  const Cloud(this.key, this.label);

  /// As stored, here and in the account's `backup_destination`.
  final String key;
  final String label;

  static Cloud? fromKey(String? key) {
    for (final c in values) {
      if (c.key == key) return c;
    }
    return null;
  }
}

/// A cloud said no, or something went wrong there.
class CloudException implements Exception {
  CloudException(this.statusCode, this.message);

  final int statusCode;
  final String message;

  /// Only signing in again fixes it.
  bool get needsLogin => statusCode == 401;

  @override
  String toString() => message;
}

/// The sign-in ran out, or was never there.
class CloudLoginNeeded extends CloudException {
  CloudLoginNeeded() : super(401, 'Sign in again.');
}

/// A write refused because another device uploaded since the backup it was
/// to replace. Nothing was overwritten.
abstract interface class CloudConflict implements Exception {}

class CloudReplaced implements CloudConflict {
  const CloudReplaced();
}

/// Moves backups in and out of one cloud. Every rule about when lives in
/// `ConnectorEngine`, the same for each.
abstract interface class CloudStore {
  /// The newest backup; null when there's none.
  Future<RemoteBackup?> latest();

  /// That exact backup's bytes; null if it's gone.
  Future<Uint8List?> download(RemoteBackup backup);

  /// The git blob sha of its content, without downloading it; null if
  /// unknown.
  Future<String?> contentSha(RemoteBackup backup);

  /// Makes [bytes] the newest backup in place of [replacing] (null: there
  /// was none). Throws a [CloudConflict] if that's no longer the newest.
  Future<RemoteBackup> upload(
    List<int> bytes,
    BackupMeta meta, {
    required RemoteBackup? replacing,
  });
}
