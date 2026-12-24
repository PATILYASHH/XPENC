import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';

import '../sync/connector_state.dart';
import '../sync/github_backup_api.dart' show HttpReply, HttpTransport;

/// PKCE (RFC 7636) for Connector's sign-in: the page keeps a random
/// [verifier] and sends only its hash. The address the sign-in returns to
/// carries a one-time code, worthless without the verifier — never a token.
class Pkce {
  const Pkce(this.verifier);

  /// 64 characters from RFC 7636's unreserved set.
  factory Pkce.generate([Random? random]) {
    const chars =
        'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~';
    final r = random ?? Random.secure();
    return Pkce(
      String.fromCharCodes(
        List.generate(64, (_) => chars.codeUnitAt(r.nextInt(chars.length))),
      ),
    );
  }

  final String verifier;

  String get challenge => challengeFor(verifier);

  /// `BASE64URL(SHA256(verifier))`, unpadded — the S256 method.
  static String challengeFor(String verifier) => base64Url
      .encode(sha256.convert(ascii.encode(verifier)).bytes)
      .replaceAll('=', '');
}

class ConnectorAuthException implements Exception {
  ConnectorAuthException(this.message);
  final String message;

  @override
  String toString() => message;
}

/// Who vouches for the sign-in.
enum LoginProvider { github, google }

/// A finished sign-in.
class SignedIn {
  const SignedIn({required this.session, this.providerToken, this.login});

  final ConnectorSession session;

  /// GitHub's or Google's own token; none after an email code.
  final String? providerToken;

  /// The account's email address, or else its username there.
  final String? login;
}

/// Connector's sign-in, as XPENC web does it: Supabase Auth, the same
/// project the Connector app signs in with.
class SupabaseAuthApi {
  SupabaseAuthApi(this._http, {required this.authUrl, required this.anonKey});

  final HttpTransport _http;
  final String authUrl;

  /// Supabase's public anon key; it names the project and grants nothing.
  final String anonKey;

  /// Where the page sends the browser to sign in. Supabase sends it back to
  /// [redirectTo] with `?code=…`.
  ///
  /// [scopes] is the access asked for beyond who you are: `repo` for GitHub
  /// backups, `drive.file` for Drive's, none for ExoCloud. [prompt] and
  /// [loginHint] go on to Google.
  Uri authorizeUrl({
    required String redirectTo,
    required String challenge,
    LoginProvider provider = LoginProvider.github,
    String? scopes,
    String? prompt,
    String? loginHint,
  }) => Uri.parse('$authUrl/auth/v1/authorize').replace(
    queryParameters: {
      'provider': provider.name,
      'scopes': ?scopes,
      'prompt': ?prompt,
      'login_hint': ?loginHint,
      'redirect_to': redirectTo,
      'code_challenge': challenge,
      'code_challenge_method': 's256',
    },
  );

  /// Trades the returned [code] for the provider's token and the Connector
  /// session — in a request body, over HTTPS, never in an address.
  Future<SignedIn> exchange({
    required String code,
    required String verifier,
    required DateTime now,
  }) async {
    final reply = await _post('token?grant_type=pkce', {
      'auth_code': code,
      'code_verifier': verifier,
    });
    return _signedIn(_json(reply), now);
  }

  /// Emails a 6-digit code, for an account that signs in that way.
  Future<void> sendEmailCode(String email) async =>
      _json(await _post('otp', {'email': email, 'create_user': true}));

  Future<SignedIn> verifyEmailCode(
    String email,
    String code, {
    required DateTime now,
  }) async => _signedIn(
    _json(
      await _post('verify', {'type': 'email', 'email': email, 'token': code}),
    ),
    now,
  );

  Future<HttpReply> _post(String path, Map<String, Object> body) => _http.send(
    'POST',
    Uri.parse('$authUrl/auth/v1/$path'),
    headers: {
      'apikey': anonKey,
      'Authorization': 'Bearer $anonKey',
      'Content-Type': 'application/json',
      'Accept': 'application/json',
    },
    body: utf8.encode(jsonEncode(body)),
  );

  static SignedIn _signedIn(Map<String, dynamic> json, DateTime now) {
    final access = json['access_token'];
    final refresh = json['refresh_token'];
    final expiresIn = json['expires_in'];
    if (access is! String || refresh is! String || expiresIn is! num) {
      throw ConnectorAuthException('The sign-in came back incomplete.');
    }
    final user = json['user'] as Map<String, dynamic>?;
    final email = user?['email'] as String?;
    return SignedIn(
      providerToken: json['provider_token'] as String?,
      login: email != null && email.isNotEmpty
          ? email
          : (user?['user_metadata'] as Map?)?['user_name'] as String?,
      session: ConnectorSession(
        accessToken: access,
        refreshToken: refresh,
        expiresAt: now.add(Duration(seconds: expiresIn.toInt())),
      ),
    );
  }

  static Map<String, dynamic> _json(HttpReply reply) {
    Map<String, dynamic>? json;
    try {
      json = jsonDecode(reply.text) as Map<String, dynamic>;
    } catch (_) {}
    if (reply.status >= 200 && reply.status < 300 && json != null) return json;
    // A code already used, or left too long — the sign-in itself is done.
    if ('${json?['error_code']}'.startsWith('flow_state_')) {
      throw ConnectorAuthException('that sign-in expired. Try again.');
    }
    final message =
        json?['error_description'] ??
        json?['msg'] ??
        json?['message'] ??
        'sign-in failed (${reply.status})';
    throw ConnectorAuthException('$message');
  }
}
