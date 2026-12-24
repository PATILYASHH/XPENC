import 'dart:convert';
import 'dart:js_interop';

import '../auth/supabase_auth_api.dart';
import '../clouds/cloud_store.dart';
import '../clouds/drive_store.dart';
import '../clouds/exocloud_store.dart';
import '../clouds/github_store.dart';
import '../connector_platform.dart';
import '../friends/supabase_friends_api.dart';
import '../sync/connector_state.dart';
import '../sync/github_backup_api.dart';
import 'fetch_transport.dart';
import 'local_storage_store.dart';

/// XPENC web's built-in Connector — only in a build given both its sign-in
/// address and anon key.
ConnectorPlatform? createConnectorPlatform(String authUrl, String anonKey) =>
    authUrl.isEmpty || anonKey.isEmpty
    ? null
    : _WebConnectorPlatform(authUrl, anonKey);

class _WebConnectorPlatform implements ConnectorPlatform {
  _WebConnectorPlatform(this._authUrl, this._anonKey);

  final String _authUrl;
  final String _anonKey;

  /// The PKCE verifier between leaving to sign in and coming back — in this
  /// tab's session storage, so it never leaves the browser.
  static const _verifierKey = 'xpenc.connector.pkce';

  /// Which cloud that sign-in was for.
  static const _cloudKey = 'xpenc.connector.cloud';

  /// Where the page lands back, connected.
  static const _connectorRoute = '#/more/settings/connector';

  @override
  SupabaseAuthApi get auth => SupabaseAuthApi(
    const FetchTransport(),
    authUrl: _authUrl,
    anonKey: _anonKey,
  );

  @override
  ConnectorStore get store => const LocalStorageStore();

  @override
  CloudStore cloud(ConnectorState state) => switch (state.cloud) {
    Cloud.github => GithubStore(GithubBackupApi(const FetchTransport()), state),
    Cloud.googleDrive => DriveStore(const FetchTransport(), state.token),
    Cloud.exoCloud => _exoCloud(state.exoKey),
  };

  @override
  ExoCloudStore get exoCloud => _exoCloud(null);

  ExoCloudStore _exoCloud(String? key) => ExoCloudStore(
    const FetchTransport(),
    store,
    authUrl: _authUrl,
    anonKey: _anonKey,
    key: key == null ? null : base64Decode(key),
  );

  @override
  SupabaseFriendsApi get friends => SupabaseFriendsApi(
    const FetchTransport(),
    authUrl: _authUrl,
    anonKey: _anonKey,
  );

  @override
  String get deviceName => 'XPENC web · ${_browserName(_navigator.userAgent)}';

  /// Off to GitHub or Google, through Connector's own sign-in (Supabase
  /// Auth), asking for what the Connector app does: `repo` for GitHub
  /// backups, `drive.file` for Drive's, nothing for ExoCloud. PKCE: the address it
  /// comes back to carries only a one-time code (see [takeLoginReturn]).
  @override
  void startLogin(Cloud cloud, LoginProvider provider, {String? again}) {
    final pkce = Pkce.generate();
    try {
      _sessionStorage
        ..setItem(_verifierKey, pkce.verifier)
        ..setItem(_cloudKey, cloud.key);
    } catch (_) {
      // Storage blocked: the return will say to try again.
    }
    final here = '${_location.origin}${_location.pathname}';
    _location.assign(
      auth
          .authorizeUrl(
            redirectTo: here,
            challenge: pkce.challenge,
            provider: provider,
            scopes: switch (cloud) {
              Cloud.github => 'repo',
              Cloud.googleDrive => DriveStore.scope,
              Cloud.exoCloud => null,
            },
            // Which Google account is the user's pick the first time.
            prompt: provider == LoginProvider.google && again == null
                ? 'select_account'
                : null,
            loginHint: provider == LoginProvider.google ? again : null,
          )
          .toString(),
    );
  }

  @override
  LoginReturn? takeLoginReturn() {
    final query = Uri.splitQueryString(_location.search.replaceFirst('?', ''));
    final hash = _location.hash;
    // The app's own routes live in the hash (`#/dashboard`); only a sign-in
    // return puts parameters there.
    final hashParams =
        hash.contains('access_token=') ||
            hash.contains('provider_token=') ||
            hash.startsWith('#error')
        ? Uri.splitQueryString(hash.substring(1))
        : const <String, String>{};
    final code = query['code'];
    final error =
        query['error_description'] ??
        query['error'] ??
        hashParams['error_description'] ??
        hashParams['error'];
    if (code == null && error == null && hashParams.isEmpty) return null;

    // Out of the address bar and its history entry at once, landing on the
    // Connector page.
    _history.replaceState(null, '', '${_location.pathname}$_connectorRoute');
    String? verifier;
    var cloud = Cloud.github;
    try {
      verifier = _sessionStorage.getItem(_verifierKey);
      cloud = Cloud.fromKey(_sessionStorage.getItem(_cloudKey)) ?? cloud;
      _sessionStorage
        ..removeItem(_verifierKey)
        ..removeItem(_cloudKey);
    } catch (_) {}

    if (code != null) {
      if (verifier == null) {
        return LoginFailed(
          cloud,
          'the sign-in started in another tab or was interrupted. Try again.',
        );
      }
      return LoginCode(cloud, code, verifier);
    }
    if (error != null) return LoginFailed(cloud, error);
    // Tokens in the address — an old-style return. Wiped above and not
    // used: an address isn't a safe place for them to have been.
    return LoginFailed(cloud, 'please try again.');
  }

  static String _browserName(String ua) {
    if (ua.contains('Edg/')) return 'Edge';
    if (ua.contains('OPR/')) return 'Opera';
    if (ua.contains('Firefox/')) return 'Firefox';
    if (ua.contains('Chrome/')) return 'Chrome';
    if (ua.contains('Safari/')) return 'Safari';
    return 'browser';
  }
}

@JS('navigator')
external _Navigator get _navigator;

extension type _Navigator._(JSObject _) implements JSObject {
  external String get userAgent;
}

@JS('location')
external _Location get _location;

extension type _Location._(JSObject _) implements JSObject {
  external String get origin;
  external String get hash;
  external String get search;
  external String get pathname;
  external void assign(String url);
}

@JS('history')
external _History get _history;

extension type _History._(JSObject _) implements JSObject {
  external void replaceState(JSAny? data, String title, String url);
}

@JS('sessionStorage')
external _Storage get _sessionStorage;

extension type _Storage._(JSObject _) implements JSObject {
  external String? getItem(String key);
  external void setItem(String key, String value);
  external void removeItem(String key);
}
