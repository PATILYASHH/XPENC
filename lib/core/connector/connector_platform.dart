import 'auth/supabase_auth_api.dart';
import 'clouds/cloud_store.dart';
import 'clouds/exocloud_store.dart';
import 'connector_platform_stub.dart'
    if (dart.library.js_interop) 'web/connector_platform_web.dart'
    as impl;
import 'friends/supabase_friends_api.dart';
import 'sync/connector_state.dart';

/// Connector's sign-in (Supabase Auth, the same project the Connector app
/// signs in with) and its public anon key. Given at build time —
/// `tool/build_web.sh` reads them from `tool/web/connector.local.json` — and
/// empty in every phone build.
const _authUrl = String.fromEnvironment('CONNECTOR_AUTH_URL');
const _anonKey = String.fromEnvironment('CONNECTOR_ANON_KEY');

/// Built-in Connector, where there is one — XPENC web, built with both
/// values. Null on phones: there, the separate Connector app syncs, and
/// XPENC itself stays offline.
final ConnectorPlatform? connectorPlatform = impl.createConnectorPlatform(
  _authUrl,
  _anonKey,
);

/// What the platform gives Connector: somewhere to keep its state, a way to
/// reach the clouds and Connector's own account, and the sign-in.
abstract interface class ConnectorPlatform {
  ConnectorStore get store;
  SupabaseAuthApi get auth;

  /// The cloud [state] is signed in to.
  CloudStore cloud(ConnectorState state);

  /// ExoCloud, before there's a key: the account's side of setting it up.
  ExoCloudStore get exoCloud;

  /// Connector friends, read with the account's session.
  SupabaseFriendsApi get friends;

  /// How this browser names itself in commits — "XPENC web · Chrome".
  String get deviceName;

  /// Leaves for [provider]'s sign-in, to connect [cloud]; the app reloads on
  /// return. [again]: the account it was, when only renewing.
  void startLogin(Cloud cloud, LoginProvider provider, {String? again});

  /// This page load's return from the sign-in, if it is one — taken, and
  /// wiped from the address, at once.
  LoginReturn? takeLoginReturn();
}

/// What the sign-in left in the address on its way back.
sealed class LoginReturn {
  const LoginReturn(this.cloud);

  /// What the sign-in was for.
  final Cloud cloud;
}

/// A one-time code, and the verifier kept for it when the sign-in started.
final class LoginCode extends LoginReturn {
  const LoginCode(super.cloud, this.code, this.verifier);
  final String code;
  final String verifier;
}

final class LoginFailed extends LoginReturn {
  const LoginFailed(super.cloud, this.error);
  final String error;
}
