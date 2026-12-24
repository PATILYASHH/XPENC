import 'dart:convert';
import 'dart:typed_data';

import '../connector_handoff.dart' show gitBlobSha;
import '../sync/backup_meta.dart';
import '../sync/github_backup_api.dart' show HttpReply, HttpTransport;
import 'cloud_store.dart';

/// Google said no. Its 403s cover "you didn't tick the Drive box" too.
class DriveException extends CloudException {
  DriveException(super.statusCode, super.message, {this.reason});

  /// Google's own: `storageQuotaExceeded`, `insufficientPermissions`, …
  final String? reason;

  @override
  bool get needsLogin =>
      super.needsLogin ||
      reason == 'insufficientPermissions' ||
      reason == 'ACCESS_TOKEN_SCOPE_INSUFFICIENT';
}

/// Backups as files in the user's own Drive, laid out and tagged exactly as
/// the Connector app does (`CONECTR/lib/core/google/drive_backup_store.dart`):
/// `EXOBACKUPS/XPENC BACKUP`, a new file per upload, the newest by Drive's
/// own `createdTime`. Everything is found by tag (`appProperties.connector`),
/// never by folder.
///
/// The access is `drive.file`: files Connector made, on any device, and
/// nothing else in the Drive.
class DriveStore implements CloudStore {
  DriveStore(this._http, this._accessToken);

  final HttpTransport _http;
  final String? _accessToken;

  static const scope = 'https://www.googleapis.com/auth/drive.file';
  static const folder = 'EXOBACKUPS';
  static const _appFolder = 'XPENC BACKUP';
  static const _rootTag = 'exobackups';
  static const _folderTag = 'exobackups-xpenc';
  static const _backupTag = 'exobackup-xpenc';

  /// Files from before [folder]; read once, to carry the latest across.
  static const _legacyTag = 'backup';

  /// Newest kept; older ones go after each upload, as on the phones.
  static const keep = 30;

  static final _files = Uri.parse('https://www.googleapis.com/drive/v3/files');
  static final _uploads = Uri.parse(
    'https://www.googleapis.com/upload/drive/v3/files',
  );
  static const _fields = 'id,createdTime,appProperties';
  static const _folderMime = 'application/vnd.google-apps.folder';

  @override
  Future<RemoteBackup?> latest() async {
    final file =
        await _newest(_backupTag) ??
        await _carryOver(await _newest(_legacyTag));
    return file == null ? null : _backupOf(file);
  }

  @override
  Future<Uint8List?> download(RemoteBackup backup) =>
      _content(backup.commitSha);

  @override
  Future<String?> contentSha(RemoteBackup backup) async {
    final reply = await _send('GET', _file(backup.commitSha), {
      'fields': _fields,
    });
    if (reply.status == 404) return null;
    return _tags(_json(reply))['contentSha'] as String?;
  }

  /// Drive can't refuse a stale write, so it's checked right after: if
  /// anyone else's backup landed since [replacing], this one takes itself
  /// back out.
  @override
  Future<RemoteBackup> upload(
    List<int> bytes,
    BackupMeta meta, {
    required RemoteBackup? replacing,
  }) async {
    final created = await _create(bytes, _fileName(meta), {
      'connector': _backupTag,
      'deviceId': meta.deviceId,
      'deviceName': meta.deviceName,
      'backupModified': meta.backupModifiedAt.toUtc().toIso8601String(),
      'sourceFile': meta.sourceFileName,
      'contentSha': gitBlobSha(bytes),
    });
    final id = created['id'] as String;
    final since = await _list(_backupTag, after: replacing?.committedAt);
    if (since.any((f) => f['id'] != id)) {
      // This must work: left there it would quietly stand as the newest.
      await _delete(id);
      throw const CloudReplaced();
    }
    // The upload is done; a failed tidy-up waits for the next one.
    try {
      for (final old in (await _list(_backupTag)).skip(keep)) {
        if (old['id'] != id) await _delete(old['id'] as String);
      }
    } catch (_) {}
    return _backupOf(created);
  }

  Future<Map<String, dynamic>?> _carryOver(Map<String, dynamic>? old) async {
    if (old == null) return null;
    final bytes = await _content(old['id'] as String);
    if (bytes == null) return null;
    final meta = _backupOf(old).meta;
    return _create(
      bytes,
      meta == null ? 'XPENC backup.json' : _fileName(meta),
      {..._tags(old), 'connector': _backupTag, 'contentSha': gitBlobSha(bytes)},
    );
  }

  /// One resumable session: no size cap, and the file never exists without
  /// its tags.
  Future<Map<String, dynamic>> _create(
    List<int> bytes,
    String name,
    Map<String, Object?> tags,
  ) async {
    final root = await _folder(_rootTag, folder);
    final parent = await _folder(_folderTag, _appFolder, parent: root);
    final start = _ok(
      await _send(
        'POST',
        _uploads,
        {'uploadType': 'resumable', 'fields': _fields},
        json: {
          'name': name,
          'parents': [parent],
          'mimeType': 'application/json',
          'appProperties': tags,
        },
      ),
    );
    final session = start.location;
    if (session == null) {
      throw DriveException(start.status, 'no upload session.');
    }
    return _json(
      await _http.send(
        'PUT',
        Uri.parse(session),
        headers: {'Content-Type': 'application/json'},
        body: bytes,
      ),
    );
  }

  /// The oldest folder tagged [tag], else a new one.
  Future<String> _folder(String tag, String name, {String? parent}) async {
    final found =
        _json(
              await _send('GET', _files, {
                'q':
                    "${_tagged(tag)} and mimeType='$_folderMime' and trashed = false",
                'orderBy': 'createdTime',
                'pageSize': '1',
                'fields': 'files(id)',
              }),
            )['files']
            as List<dynamic>;
    if (found.isNotEmpty) return (found.first as Map)['id'] as String;
    return _json(
          await _send(
            'POST',
            _files,
            {'fields': 'id'},
            json: {
              'name': name,
              'mimeType': _folderMime,
              'appProperties': {'connector': tag},
              if (parent != null) 'parents': [parent],
            },
          ),
        )['id']
        as String;
  }

  Future<Map<String, dynamic>?> _newest(String tag) async =>
      (await _list(tag, only: 1)).firstOrNull;

  /// Files tagged [tag], newest first; just the first [only] if given.
  Future<List<Map<String, dynamic>>> _list(
    String tag, {
    DateTime? after,
    int? only,
  }) async {
    final all = <Map<String, dynamic>>[];
    String? next;
    do {
      final page = _json(
        await _send('GET', _files, {
          'q': [
            _tagged(tag),
            'trashed = false',
            if (after != null)
              "createdTime > '${after.toUtc().toIso8601String()}'",
          ].join(' and '),
          'orderBy': 'createdTime desc',
          'pageSize': '${only ?? 100}',
          'fields': 'nextPageToken,files($_fields)',
          'pageToken': ?next,
        }),
      );
      all.addAll((page['files'] as List).cast<Map<String, dynamic>>());
      next = page['nextPageToken'] as String?;
    } while (next != null && only == null);
    return all;
  }

  Future<Uint8List?> _content(String id) async {
    final reply = await _send('GET', _file(id), {'alt': 'media'});
    return reply.status == 404 ? null : _ok(reply).body;
  }

  /// For good — the trash would still count against the user's quota.
  Future<void> _delete(String id) async {
    final reply = await _send('DELETE', _file(id), const {});
    if (reply.status != 404) _ok(reply);
  }

  Uri _file(String id) => _files.replace(path: '${_files.path}/$id');

  static String _tagged(String tag) =>
      "appProperties has { key='connector' and value='$tag' }";

  static Map<String, dynamic> _tags(Map<String, dynamic> file) =>
      file['appProperties'] as Map<String, dynamic>? ?? const {};

  /// `XPENC 2026-12-24 09.40 — XPENC web · Chrome.json`, for people.
  static String _fileName(BackupMeta meta) {
    final t = meta.backupModifiedAt.toLocal();
    String two(int n) => n.toString().padLeft(2, '0');
    return 'XPENC ${t.year}-${two(t.month)}-${two(t.day)} '
        '${two(t.hour)}.${two(t.minute)} — ${meta.deviceName}.json';
  }

  static RemoteBackup _backupOf(Map<String, dynamic> file) {
    final tags = _tags(file);
    final deviceId = tags['deviceId'];
    final deviceName = tags['deviceName'];
    final modified = DateTime.tryParse(tags['backupModified'] as String? ?? '');
    return RemoteBackup(
      commitSha: file['id'] as String,
      committedAt: DateTime.parse(file['createdTime'] as String).toUtc(),
      meta: deviceId is String && deviceName is String && modified != null
          ? BackupMeta(
              deviceId: deviceId,
              deviceName: deviceName,
              backupModifiedAt: modified.toUtc(),
              sourceFileName: tags['sourceFile'] as String? ?? '',
            )
          : null,
    );
  }

  Future<HttpReply> _send(
    String method,
    Uri url,
    Map<String, String> query, {
    Map<String, Object?>? json,
  }) async => _http.send(
    method,
    query.isEmpty ? url : url.replace(queryParameters: query),
    headers: {
      'Authorization': 'Bearer ${_accessToken ?? (throw CloudLoginNeeded())}',
      'Accept': 'application/json',
      if (json != null) 'Content-Type': 'application/json; charset=UTF-8',
    },
    body: json == null ? null : utf8.encode(jsonEncode(json)),
  );

  static Map<String, dynamic> _json(HttpReply reply) =>
      jsonDecode(_ok(reply).text) as Map<String, dynamic>;

  static HttpReply _ok(HttpReply reply) {
    if (reply.status >= 200 && reply.status < 300) return reply;
    var message = reply.text;
    String? reason;
    try {
      final error = (jsonDecode(message) as Map)['error'] as Map;
      message = error['message'] as String? ?? message;
      final errors = error['errors'] as List?;
      reason = (errors?.firstOrNull as Map?)?['reason'] as String?;
    } catch (_) {}
    throw DriveException(reply.status, message, reason: reason);
  }
}
