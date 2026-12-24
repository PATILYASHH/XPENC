import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:xpenc/core/connector/clouds/cloud_store.dart';
import 'package:xpenc/core/connector/clouds/drive_store.dart';
import 'package:xpenc/core/connector/clouds/exocloud_crypto.dart';
import 'package:xpenc/core/connector/clouds/exocloud_store.dart';
import 'package:xpenc/core/connector/connector_handoff.dart';
import 'package:xpenc/core/connector/sync/backup_meta.dart';
import 'package:xpenc/core/connector/sync/connector_engine.dart';
import 'package:xpenc/core/connector/sync/connector_state.dart';
import 'package:xpenc/core/connector/sync/github_backup_api.dart';
import 'package:xpenc/features/connector/cloud_connect.dart';
import 'package:xpenc/features/connector/connector_controller.dart';

/// XPENC web's Connector with ExoCloud and Google Drive: the formats the
/// Connector app uses, and the engine's rules over each.
void main() {
  final key = List.generate(32, (i) => i * 7 & 255);
  final now = DateTime.utc(2026, 12, 24, 10);

  group('ExoCloud encryption is the Connector app\'s', () {
    // All three made by CONECTR's own ExoCloudCrypto from [key].
    const recovery =
        '003G-W58W-4CN3-2E1Z-8S6N-8PV2-D5R7-EZM5-HJ9S-N8D8-NYVB-VH6B-TBCG';
    const check = 'FpYeoqf3loNb9uUK00BmelDKBxWyMfenoa9_77y4CLE';
    const sealed =
        'RVhDMdWdJIqAc+EPa3XLaxZTR0tE/7jN+76CiQAvUlEaLKOLGjdGiR14r0xkLwOZtLNU'
        'nO5j+QXPHOUAolO7PDsScA==';

    test('opens a backup the app sealed', () {
      expect(
        utf8.decode(ExoCloudCrypto.decrypt(base64Decode(sealed), key)),
        '{"formatVersion":1,"note":"₹500"}',
      );
    });

    test('same key check and recovery key, however it is typed', () {
      expect(ExoCloudCrypto.keyCheck(key), check);
      expect(ExoCloudCrypto.toRecoveryKey(key), recovery);
      expect(ExoCloudCrypto.fromRecoveryKey(recovery), key);
      expect(
        ExoCloudCrypto.fromRecoveryKey(
          recovery.toLowerCase().replaceAll('-', ' ').replaceAll('0', 'o'),
        ),
        key,
      );
      expect(
        () => ExoCloudCrypto.fromRecoveryKey('ABCD-EFGH'),
        throwsA(isA<BadRecoveryKey>()),
      );
    });

    test('round-trips; another key or a flipped bit is refused', () {
      final box = ExoCloudCrypto.encrypt([1, 2, 3], key);
      expect(ExoCloudCrypto.decrypt(box, key), [1, 2, 3]);
      expect(ExoCloudCrypto.encrypt([1, 2, 3], key), isNot(box));
      expect(
        () => ExoCloudCrypto.decrypt(box, ExoCloudCrypto.newKey()),
        throwsFormatException,
      );
      box[17] ^= 1;
      expect(() => ExoCloudCrypto.decrypt(box, key), throwsFormatException);
    });
  });

  late _MemoryStore store;
  late _Ledger ledger;

  BackupMeta phone() => BackupMeta(
    deviceId: 'phone-1',
    deviceName: 'Pixel 8',
    backupModifiedAt: now,
    sourceFileName: '241226XPENCEBACKUP.json',
  );
  final phoneBytes = utf8.encode(
    jsonEncode({
      'accounts': [
        {'id': 7, 'name': 'Bank'},
      ],
    }),
  );

  setUp(() {
    store = _MemoryStore();
    ledger = _Ledger({
      'accounts': [
        {'id': 1, 'name': 'Cash'},
      ],
      'transactions': [
        {'id': 1, 'amount': 5},
      ],
    });
  });

  ConnectorEngine engineOn(CloudStore Function(ConnectorState) cloud) =>
      ConnectorEngine(
        cloud: cloud,
        store: store,
        ledger: ledger,
        deviceName: 'XPENC web · Chrome',
        now: () => now,
      );

  group('ExoCloud', () {
    late _FakeExoCloud server;
    late ConnectorEngine engine;

    ExoCloudStore exo(List<int>? key) => ExoCloudStore(
      server,
      store,
      authUrl: 'https://proj.supabase.co',
      anonKey: 'anon',
      key: key,
      now: () => now,
    );

    setUp(() {
      server = _FakeExoCloud();
      engine =
          engineOn(
            (s) => exo(s.exoKey == null ? null : base64Decode(s.exoKey!)),
          )..connect(
            null,
            to: Cloud.exoCloud,
            login: 'me@example.com',
            session: ConnectorSession(
              accessToken: _FakeExoCloud.jwt,
              refreshToken: 'r1',
              expiresAt: now.add(const Duration(hours: 1)),
            ),
          );
    });

    test('connected only once its key is here', () async {
      expect(store.load().awaitingKey, isTrue);
      expect(store.load().connected, isFalse);
      await expectLater(engine.sync(), throwsStateError);
      expect(server.objects, isEmpty);

      engine.setExoCloudKey(key);
      expect(store.load().connected, isTrue);
      expect(store.load().awaitingKey, isFalse);
    });

    test('uploads ciphertext only, then has nothing more to do', () async {
      engine.setExoCloudKey(key);
      expect(await engine.sync(), isA<Uploaded>());
      final MapEntry(key: path, value: bytes) = server.objects.entries.single;
      expect(path, startsWith('user-1/xpenc/'));
      expect(utf8.decode(bytes, allowMalformed: true), isNot(contains('Cash')));
      expect(utf8.decode(ExoCloudCrypto.decrypt(bytes, key)), contains('Cash'));
      expect(await engine.sync(), isA<UpToDate>());
    });

    test("a phone's backup waits, then comes in and is built on", () async {
      engine.setExoCloudKey(key);
      await exo(key).upload(phoneBytes, phone(), replacing: null);

      final waiting = await engine.sync() as RemoteWaiting;
      expect(waiting.remote.deviceName, 'Pixel 8');
      await engine.importRemote(waiting.remote);
      expect((ledger.data['accounts'] as List).single['name'], 'Bank');
      expect(await engine.sync(), isA<UpToDate>());
      ledger.data['transactions'] = [
        {'id': 2, 'amount': 9},
      ];
      expect(await engine.sync(), isA<Uploaded>());
      expect(server.rows, hasLength(2));
    });

    test('losing the race overwrites nothing and leaves no orphan', () async {
      final first = await exo(key).upload([1], phone(), replacing: null);
      await exo(key).upload([2], phone(), replacing: first);
      await expectLater(
        exo(key).upload([3], phone(), replacing: first),
        throwsA(isA<CloudConflict>()),
      );
      expect(server.rows, hasLength(2));
      expect(server.objects, hasLength(2));
    });

    test(
      'an expired session renews itself; a dead one asks to sign in',
      () async {
        void expire() => store.saveSession(
          ConnectorSession(
            accessToken: 'old',
            refreshToken: 'r1',
            expiresAt: now,
          ),
        );
        expire();
        await exo(key).latest();
        expect(store.loadSession()!.refreshToken, 'r2');

        expire();
        server.refuseRefresh = true;
        await expectLater(
          exo(key).latest(),
          throwsA(
            isA<CloudException>().having((e) => e.needsLogin, 'login', isTrue),
          ),
        );
      },
    );

    test('the first device claims the key check; the next cannot', () async {
      expect((await exo(null).account()).keyCheck, isNull);
      expect(await exo(null).claimKeyCheck('a' * 43), isTrue);
      expect(await exo(null).claimKeyCheck('b' * 43), isFalse);
      final account = await exo(null).account();
      expect(account.keyCheck, 'a' * 43);
      expect(account.phonesUse, Cloud.exoCloud);
    });

    test('claiming leaves where the phones back up alone', () async {
      server.settings = {
        'backup_destination': 'github',
        'exocloud_key_check': null,
      };
      expect(await exo(null).claimKeyCheck('a' * 43), isTrue);
      expect((await exo(null).account()).phonesUse, Cloud.github);
    });
  });

  group('Google Drive', () {
    late _FakeDrive drive;
    late ConnectorEngine engine;
    setUp(() {
      drive = _FakeDrive();
      engine = engineOn((s) => DriveStore(drive, s.token))
        ..connect('ya29', to: Cloud.googleDrive, login: 'me@example.com');
    });

    test('files are laid out and tagged as the app does', () async {
      expect(await engine.sync(), isA<Uploaded>());
      final [root, folder, file] = drive.files;
      expect((root['name'], root['parents']), ('EXOBACKUPS', null));
      expect(folder['name'], 'XPENC BACKUP');
      expect(folder['parents'], [root['id']]);
      expect(file['parents'], [folder['id']]);
      final tags = file['appProperties'] as Map;
      expect(tags['connector'], 'exobackup-xpenc');
      expect(tags['deviceName'], 'XPENC web · Chrome');
      expect(tags['contentSha'], gitBlobSha(drive.bytes[file['id']]!));
      expect(await engine.sync(), isA<UpToDate>());
    });

    test("a phone's backup waits, then comes in", () async {
      await DriveStore(
        drive,
        'ya29',
      ).upload(phoneBytes, phone(), replacing: null);
      final waiting = await engine.sync() as RemoteWaiting;
      expect(waiting.remote.deviceName, 'Pixel 8');
      await engine.importRemote(waiting.remote);
      expect((ledger.data['accounts'] as List).single['name'], 'Bank');
      expect(await engine.sync(), isA<UpToDate>());
    });

    test('losing the race takes its own file back out', () async {
      final cloud = DriveStore(drive, 'ya29');
      final first = await cloud.upload([1], phone(), replacing: null);
      final second = await cloud.upload([2], phone(), replacing: first);
      await expectLater(
        cloud.upload([3], phone(), replacing: first),
        throwsA(isA<CloudConflict>()),
      );
      expect((await cloud.latest())!.commitSha, second.commitSha);
    });

    test('a pre-EXOBACKUPS backup is carried across', () async {
      drive.add({
        'name': 'old',
        'appProperties': {
          'connector': 'backup',
          'deviceId': 'phone-1',
          'deviceName': 'Pixel 8',
          'backupModified': now.toIso8601String(),
        },
      }, phoneBytes);
      final waiting = await engine.sync() as RemoteWaiting;
      expect(waiting.remote.deviceName, 'Pixel 8');
      expect(waiting.remote.commitSha, isNot(drive.files.first['id']));
    });

    test('keeps the newest 30', () async {
      final cloud = DriveStore(drive, 'ya29');
      RemoteBackup? last;
      for (var i = 0; i < 32; i++) {
        last = await cloud.upload([i], phone(), replacing: last);
      }
      expect(drive.bytes, hasLength(30));
    });

    test('an hour later, or without the Drive box ticked: sign in', () async {
      for (final (status, reason) in [
        (401, 'authError'),
        (403, 'insufficientPermissions'),
      ]) {
        drive.refuse = (status, reason);
        await expectLater(
          engine.sync(),
          throwsA(
            isA<CloudException>().having((e) => e.needsLogin, 'login', isTrue),
          ),
        );
      }
      drive.refuse = (403, 'storageQuotaExceeded');
      await expectLater(
        engine.sync(),
        throwsA(
          isA<CloudException>().having((e) => e.needsLogin, 'login', isFalse),
        ),
      );
    });

    test('moving to another cloud joins it as a new device', () async {
      await engine.sync();
      final before = store.load();
      engine
        ..disconnect()
        ..connect('gho', to: Cloud.github);
      final after = store.load();
      expect(after.cloud, Cloud.github);
      expect(after.deviceId, isNot(before.deviceId));
      expect(after.baseCommitSha, isNull);
      expect(after.baselineDataSha, isNull);
    });

    test('signing in again carries on where it was', () async {
      await engine.sync();
      final before = store.load();
      engine.connect('ya30', to: Cloud.googleDrive, login: 'me@example.com');
      expect(store.load().deviceId, before.deviceId);
      expect(store.load().baseCommitSha, before.baseCommitSha);
      expect(await engine.sync(), isA<UpToDate>());
    });
  });

  test('a browser connected before there was a choice stays on GitHub', () {
    final state = ConnectorState.fromJson({'token': 'gho', 'login': 'yash'});
    expect(state.cloud, Cloud.github);
    expect(state.connected, isTrue);
  });

  group('the page', () {
    Future<void> pump(WidgetTester tester, Widget child) => tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          home: Scaffold(body: SingleChildScrollView(child: child)),
        ),
      ),
    );
    ConnectorView keyStep(ExoCloudAccount account) => ConnectorView(
      available: true,
      state: ConnectorState()
        ..cloud = Cloud.exoCloud
        ..login = 'me@example.com',
      exoAccount: account,
    );

    testWidgets('offers all three, and ExoCloud asks how to sign in', (
      tester,
    ) async {
      await pump(tester, const CloudPicker(enabled: true));
      expect(find.text('Google Drive'), findsOneWidget);
      expect(find.text('GitHub'), findsOneWidget);
      await tester.tap(find.text('ExoCloud'));
      await tester.pumpAndSettle();
      expect(find.text('Continue with Google'), findsOneWidget);
      expect(find.text('Continue with GitHub'), findsOneWidget);
      expect(find.text('Email me a code'), findsOneWidget);
    });

    testWidgets('a new key must be saved before ExoCloud turns on', (
      tester,
    ) async {
      await pump(
        tester,
        ExoCloudKeySetup(view: keyStep(const ExoCloudAccount())),
      );
      FilledButton button() => tester.widget(find.byType(FilledButton));
      expect(button().onPressed, isNull);
      await tester.ensureVisible(find.byType(CheckboxListTile));
      await tester.tap(find.byType(CheckboxListTile));
      await tester.pump();
      expect(button().onPressed, isNotNull);
    });

    testWidgets('an account with a key asks for it, and says when the phones '
        'back up elsewhere', (tester) async {
      await pump(
        tester,
        ExoCloudKeySetup(
          view: keyStep(
            const ExoCloudAccount(keyCheck: 'x', phonesUse: Cloud.googleDrive),
          ),
        ),
      );
      expect(find.text('Enter your recovery key'), findsOneWidget);
      expect(
        find.textContaining('Your phones back up to Google Drive'),
        findsOneWidget,
      );
      await tester.enterText(
        find.byKey(const ValueKey('exo-recovery-key')),
        'nope',
      );
      await tester.tap(find.text('Unlock ExoCloud'));
      await tester.pump();
      expect(find.textContaining('52 letters and digits'), findsOneWidget);
    });
  });
}

HttpReply _json(int status, Object? body, {String? location}) => HttpReply(
  status,
  Uint8List.fromList(utf8.encode(jsonEncode(body))),
  location: location,
);

/// ExoCloud's tables, bucket and commit function, as its migrations have
/// them.
class _FakeExoCloud implements HttpTransport {
  static final jwt =
      'h.${base64Url.encode(utf8.encode('{"sub":"user-1"}')).replaceAll('=', '')}.s';

  final rows = <Map<String, dynamic>>[];
  final objects = <String, Uint8List>{};
  Map<String, dynamic>? settings;
  bool refuseRefresh = false;

  @override
  Future<HttpReply> send(
    String method,
    Uri url, {
    Map<String, String> headers = const {},
    List<int>? body,
  }) async {
    expect(url.host, 'proj.supabase.co');
    final q = url.queryParameters;
    Map<String, dynamic> json() =>
        jsonDecode(utf8.decode(body!)) as Map<String, dynamic>;
    if (url.path == '/auth/v1/token') {
      return refuseRefresh
          ? _json(400, {'error': 'invalid_grant'})
          : _json(200, {
              'access_token': jwt,
              'refresh_token': 'r2',
              'expires_in': 3600,
            });
    }
    expect(headers['Authorization'], 'Bearer $jwt');
    const storage = '/storage/v1/object/';
    switch ((method, url.path)) {
      case ('GET', '/rest/v1/account_settings'):
        expect(q['user_id'], 'eq.user-1');
        return _json(200, [?settings]);
      case ('PATCH', '/rest/v1/account_settings'):
        expect(q['exocloud_key_check'], 'is.null');
        final row = settings;
        if (row == null || row['exocloud_key_check'] != null) {
          return _json(200, []);
        }
        return _json(200, [row..addAll(json())]);
      case ('POST', '/rest/v1/account_settings'):
        if (settings != null) return _json(409, {'code': '23505'});
        settings = json();
        return HttpReply(201, Uint8List(0));
      case ('GET', '/rest/v1/exocloud_backups'):
        expect(q['app'], 'eq.xpenc');
        final id = q['id'];
        return _json(
          200,
          rows.reversed
              .where((r) => id == null || id == 'eq.${r['id']}')
              .take(1)
              .toList(),
        );
      case ('POST', '/rest/v1/rpc/exocloud_commit_app'):
        final a = json();
        expect(objects, contains(a['p_object_path']));
        if (a['p_replacing'] != rows.lastOrNull?['id']) {
          return _json(400, {'message': 'exocloud_conflict'});
        }
        final row = {
          'id': 'row-${rows.length + 1}',
          'object_path': a['p_object_path'],
          'created_at': '2026-12-24T10:00:00Z',
          'device_id': a['p_device_id'],
          'device_name': a['p_device_name'],
          'backup_modified_at': a['p_backup_modified_at'],
          'source_file': a['p_source_file'],
          'content_sha': a['p_content_sha'],
        };
        rows.add(row);
        return _json(200, {'backup': row, 'removed': <String>[]});
      case ('DELETE', '${storage}exocloud'):
        for (final p in json()['prefixes'] as List) {
          objects.remove(p);
        }
        return _json(200, []);
      case ('POST', final p) when p.startsWith('${storage}exocloud/'):
        objects[p.substring('${storage}exocloud/'.length)] = Uint8List.fromList(
          body!,
        );
        return _json(200, {});
      case ('GET', final p)
          when p.startsWith('${storage}authenticated/exocloud/'):
        final bytes =
            objects[p.substring('${storage}authenticated/exocloud/'.length)];
        return bytes == null
            ? _json(400, {'statusCode': '404', 'error': 'not_found'})
            : HttpReply(200, bytes);
    }
    fail('Unexpected $method $url');
  }
}

/// Drive v3, as far as `drive.file` and Connector's queries go.
class _FakeDrive implements HttpTransport {
  final files = <Map<String, dynamic>>[];
  final bytes = <String, Uint8List>{};
  (int, String)? refuse;
  Map<String, dynamic>? _pending;
  var _next = 0;

  Map<String, dynamic> add(Map<String, dynamic> file, [List<int>? content]) {
    final n = ++_next;
    final made = {
      ...file,
      'id': 'f$n',
      'createdTime': DateTime.utc(2026, 12, 24, 9, 0, n).toIso8601String(),
    };
    files.add(made);
    if (content != null) bytes['f$n'] = Uint8List.fromList(content);
    return made;
  }

  @override
  Future<HttpReply> send(
    String method,
    Uri url, {
    Map<String, String> headers = const {},
    List<int>? body,
  }) async {
    expect(url.host, 'www.googleapis.com');
    if (method == 'PUT') return _json(200, add(_pending!, body));
    expect(headers['Authorization'], startsWith('Bearer ya'));
    if (refuse case (final status, final reason)?) {
      return _json(status, {
        'error': {
          'message': reason,
          'errors': [
            {'reason': reason},
          ],
        },
      });
    }
    const path = '/drive/v3/files';
    if (method == 'POST') {
      final json = jsonDecode(utf8.decode(body!)) as Map<String, dynamic>;
      if (url.path == path) return _json(200, add(json));
      expect(url.path, '/upload$path');
      _pending = json;
      return _json(200, null, location: 'https://www.googleapis.com/session');
    }
    if (method == 'GET' && url.path == path) {
      final q = url.queryParameters['q']!;
      final tag = RegExp("value='([^']+)'").firstMatch(q)![1];
      final after = RegExp("createdTime > '([^']+)'").firstMatch(q)?[1];
      var found = files.where(
        (f) =>
            (f['appProperties'] as Map)['connector'] == tag &&
            (after == null ||
                DateTime.parse(
                  f['createdTime'] as String,
                ).isAfter(DateTime.parse(after))),
      );
      if (url.queryParameters['orderBy'] == 'createdTime desc') {
        found = found.toList().reversed;
      }
      return _json(200, {
        'files': found
            .take(int.parse(url.queryParameters['pageSize']!))
            .toList(),
      });
    }
    final id = url.pathSegments.last;
    final file = files.where((f) => f['id'] == id).firstOrNull;
    if (file == null) return _json(404, {});
    if (method == 'DELETE') {
      files.remove(file);
      bytes.remove(id);
      return HttpReply(204, Uint8List(0));
    }
    return url.queryParameters['alt'] == 'media'
        ? HttpReply(200, bytes[id]!)
        : _json(200, file);
  }
}

class _MemoryStore implements ConnectorStore {
  String? _state;
  ConnectorSession? _session;

  @override
  ConnectorState load() => _state == null
      ? ConnectorState()
      : ConnectorState.fromJson(jsonDecode(_state!) as Map<String, dynamic>);
  @override
  void save(ConnectorState state) => _state = jsonEncode(state.toJson());
  @override
  ConnectorSession? loadSession() => _session;
  @override
  void saveSession(ConnectorSession? session) => _session = session;
  @override
  void clear() {
    _state = null;
    _session = null;
  }
}

class _Ledger implements ConnectorLedger {
  _Ledger(this.data);
  Map<String, dynamic> data;

  @override
  Future<Map<String, dynamic>> export() async => Map.of(data);
  @override
  Future<void> import(Map<String, dynamic> dump) async => data = Map.of(dump);
  @override
  Future<OpenedBackup> open(
    String fileText, {
    Map<String, dynamic>? knownLock,
  }) async => OpenedBackup(jsonDecode(fileText) as Map<String, dynamic>);
  @override
  Future<Map<String, dynamic>?> lockOf(
    String fileText, {
    Map<String, dynamic>? knownLock,
  }) async => null;
  @override
  Future<String> fileText(
    Map<String, dynamic> dump, {
    Map<String, dynamic>? lock,
  }) async => jsonEncode(dump);
}
