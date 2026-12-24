import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import '../connector_handoff.dart' show gitBlobSha;
import '../friends/supabase_friends_api.dart';
import '../sync/backup_meta.dart';
import '../sync/connector_state.dart';
import '../sync/github_backup_api.dart' show HttpReply, HttpTransport;
import 'cloud_store.dart';
import 'exocloud_crypto.dart';

/// The Connector account's own settings, shared with the phones.
class ExoCloudAccount {
  const ExoCloudAccount({this.phonesUse, this.keyCheck});

  /// Where the account's phones back up; null if never chosen.
  final Cloud? phonesUse;

  /// Set once the account has an ExoCloud key; [ExoCloudCrypto.keyCheck].
  final String? keyCheck;
}

/// ExoCloud over Supabase's REST and Storage APIs, as the Connector app does
/// it (`CONECTR/lib/core/exocloud/`): encrypted here, uploaded to the
/// account's own folder, then committed as XPENC's newest — which the server
/// refuses if another device got there first. Row-level security keeps every
/// call inside the signed-in account.
class ExoCloudStore implements CloudStore {
  ExoCloudStore(
    this._http,
    this._store, {
    required this.authUrl,
    required this.anonKey,
    this.key,
    DateTime Function()? now,
  }) : _now = now ?? DateTime.now;

  final HttpTransport _http;
  final ConnectorStore _store;
  final String authUrl;
  final String anonKey;

  /// The account's ExoCloud key; null while it's still being set up.
  final List<int>? key;
  final DateTime Function() _now;

  static const _app = 'xpenc';
  static const _bucket = 'exocloud';

  /// The bucket's own limit.
  static const maxBytes = 10 * 1024 * 1024;

  Future<ExoCloudAccount> account() async {
    final token = await _token();
    final rows =
        _json(
              await _rest(token, 'GET', 'account_settings', {
                'select': 'backup_destination,exocloud_key_check',
                'user_id': 'eq.${SupabaseFriendsApi.userIdOf(token)}',
              }),
            )
            as List<dynamic>;
    if (rows.isEmpty) return const ExoCloudAccount();
    final row = rows.first as Map<String, dynamic>;
    return ExoCloudAccount(
      phonesUse: Cloud.fromKey(row['backup_destination'] as String?),
      keyCheck: row['exocloud_key_check'] as String?,
    );
  }

  /// Records [check] as the account's, for the next device to test a typed
  /// recovery key against. False if the account already has a key: that one
  /// stands. Never moves the phones' backups — only an account that hasn't
  /// chosen a place gets ExoCloud as its choice.
  Future<bool> claimKeyCheck(String check) async {
    final token = await _token();
    final userId = SupabaseFriendsApi.userIdOf(token);
    final body = {
      'exocloud_key_check': check,
      'updated_at': _now().toUtc().toIso8601String(),
    };
    final updated =
        _json(
              await _rest(
                token,
                'PATCH',
                'account_settings',
                {'user_id': 'eq.$userId', 'exocloud_key_check': 'is.null'},
                body: body,
                headers: {'Prefer': 'return=representation'},
              ),
            )
            as List<dynamic>;
    if (updated.isNotEmpty) return true;
    final reply = await _rest(
      token,
      'POST',
      'account_settings',
      const {},
      body: {
        'user_id': userId,
        'backup_destination': Cloud.exoCloud.key,
        ...body,
      },
    );
    // The row is there after all, so it has a key.
    if (reply.status == 409) return false;
    _ok(reply);
    return true;
  }

  @override
  Future<RemoteBackup?> latest() async {
    final row = await _row();
    return row == null ? null : _backupOf(row);
  }

  @override
  Future<String?> contentSha(RemoteBackup backup) async =>
      (await _row(id: backup.commitSha))?['content_sha'] as String?;

  @override
  Future<Uint8List?> download(RemoteBackup backup) async {
    final row = await _row(id: backup.commitSha);
    if (row == null) return null;
    final reply = await _storage(
      'GET',
      'object/authenticated/$_bucket/${row['object_path']}',
    );
    // Storage answers some misses with 400 and a 404 inside.
    if (reply.status == 404 ||
        (reply.status == 400 &&
            (reply.text.contains('"404"') ||
                reply.text.contains('not_found')))) {
      return null;
    }
    return ExoCloudCrypto.decrypt(_ok(reply).body, _key);
  }

  @override
  Future<RemoteBackup> upload(
    List<int> bytes,
    BackupMeta meta, {
    required RemoteBackup? replacing,
  }) async {
    final sealed = ExoCloudCrypto.encrypt(bytes, _key);
    if (sealed.length > maxBytes) {
      throw CloudException(413, 'this backup is over the 10 MB limit.');
    }
    final token = await _token();
    final path =
        '${SupabaseFriendsApi.userIdOf(token)}/$_app/${_randomName()}.exc';
    _ok(
      await _storage(
        'POST',
        'object/$_bucket/$path',
        body: sealed,
        headers: {
          'Content-Type': 'application/octet-stream',
          'x-upsert': 'false',
        },
      ),
    );
    final Map<String, dynamic> committed;
    try {
      final reply = await _rest(
        token,
        'POST',
        'rpc/exocloud_commit_app',
        const {},
        body: {
          'p_app': _app,
          'p_object_path': path,
          'p_replacing': replacing?.commitSha,
          'p_size_bytes': sealed.length,
          'p_device_id': meta.deviceId,
          'p_device_name': meta.deviceName,
          'p_backup_modified_at': meta.backupModifiedAt
              .toUtc()
              .toIso8601String(),
          'p_source_file': meta.sourceFileName,
          'p_content_sha': gitBlobSha(bytes),
        },
      );
      if (reply.status >= 400 && reply.text.contains('exocloud_conflict')) {
        throw const CloudReplaced();
      }
      committed = _json(reply) as Map<String, dynamic>;
    } on CloudReplaced {
      await _delete([path]);
      rethrow;
    } on CloudException {
      // Refused, so never committed: don't leave it as an orphan. (A lost
      // connection is different: the commit may have gone through.)
      await _delete([path]);
      rethrow;
    }
    // What fell out of the ten kept.
    await _delete([for (final p in committed['removed'] as List) p as String]);
    return _backupOf(committed['backup'] as Map<String, dynamic>);
  }

  List<int> get _key => key ?? (throw StateError('ExoCloud has no key yet.'));

  /// XPENC's newest backup, or the one with [id].
  Future<Map<String, dynamic>?> _row({String? id}) async {
    final rows =
        _json(
              await _rest(await _token(), 'GET', 'exocloud_backups', {
                'select': '*',
                'app': 'eq.$_app',
                if (id != null) 'id': 'eq.$id',
                'order': 'created_at.desc',
                'limit': '1',
              }),
            )
            as List<dynamic>;
    return rows.isEmpty ? null : rows.first as Map<String, dynamic>;
  }

  static RemoteBackup _backupOf(Map<String, dynamic> row) => RemoteBackup(
    commitSha: row['id'] as String,
    committedAt: DateTime.parse(row['created_at'] as String).toUtc(),
    meta: BackupMeta(
      deviceId: row['device_id'] as String,
      deviceName: row['device_name'] as String,
      backupModifiedAt: DateTime.parse(
        row['backup_modified_at'] as String,
      ).toUtc(),
      sourceFileName: row['source_file'] as String,
    ),
  );

  /// Tidying up; a failure only leaves it for next time.
  Future<void> _delete(List<String> paths) async {
    if (paths.isEmpty) return;
    try {
      await _storage(
        'DELETE',
        'object/$_bucket',
        body: utf8.encode(jsonEncode({'prefixes': paths})),
        headers: {'Content-Type': 'application/json'},
      );
    } catch (_) {}
  }

  Future<HttpReply> _storage(
    String method,
    String path, {
    List<int>? body,
    Map<String, String> headers = const {},
  }) async => _http.send(
    method,
    Uri.parse('$authUrl/storage/v1/$path'),
    headers: {..._headers(await _token()), ...headers},
    body: body,
  );

  Future<HttpReply> _rest(
    String token,
    String method,
    String path,
    Map<String, String> query, {
    Map<String, Object?>? body,
    Map<String, String> headers = const {},
  }) {
    final url = Uri.parse('$authUrl/rest/v1/$path');
    return _http.send(
      method,
      query.isEmpty ? url : url.replace(queryParameters: query),
      headers: {
        ..._headers(token),
        if (body != null) 'Content-Type': 'application/json',
        ...headers,
      },
      body: body == null ? null : utf8.encode(jsonEncode(body)),
    );
  }

  Map<String, String> _headers(String token) => {
    'apikey': anonKey,
    'Authorization': 'Bearer $token',
    'Accept': 'application/json',
  };

  /// The session's access token, renewed when it's run out (hourly).
  Future<String> _token() async {
    final session = _store.loadSession();
    if (session == null) throw CloudLoginNeeded();
    if (!session.expiredAt(_now())) return session.accessToken;
    try {
      final fresh = await SupabaseFriendsApi(
        _http,
        authUrl: authUrl,
        anonKey: anonKey,
      ).refresh(session, now: _now());
      _store.saveSession(fresh);
      return fresh.accessToken;
    } on ConnectorAuthExpired {
      throw CloudLoginNeeded();
    }
  }

  static HttpReply _ok(HttpReply reply) {
    if (reply.status >= 200 && reply.status < 300) return reply;
    var message = reply.text;
    try {
      final json = jsonDecode(message) as Map<String, dynamic>;
      message = '${json['message'] ?? json['error'] ?? message}';
    } catch (_) {}
    throw CloudException(reply.status, message);
  }

  static Object? _json(HttpReply reply) => jsonDecode(_ok(reply).text);

  static String _randomName() {
    final random = Random.secure();
    return List.generate(
      16,
      (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'),
    ).join();
  }
}
