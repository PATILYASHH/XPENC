import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:pointycastle/export.dart'
    show
        AEADParameters,
        AESEngine,
        GCMBlockCipher,
        InvalidCipherTextException,
        KeyParameter;

/// A recovery key that doesn't read as one. [message] is for people.
class BadRecoveryKey implements Exception {
  const BadRecoveryKey(this.message);
  final String message;

  @override
  String toString() => message;
}

/// ExoCloud's end-to-end encryption, byte for byte the Connector app's
/// (`CONECTR/lib/core/exocloud/exocloud_crypto.dart`): AES-256-GCM under the
/// account's ExoCloud key, 32 random bytes that live only on the user's
/// devices and in their recovery key. ExoSynk's server holds ciphertext it
/// can't read. `test/connector_clouds_test` opens a backup the app sealed.
///
/// File format: `EXC1` · 12-byte nonce · ciphertext · 16-byte tag.
abstract final class ExoCloudCrypto {
  static const keyLength = 32;
  static const _nonceLength = 12, _tagLength = 16;
  static final _magic = ascii.encode('EXC1');

  /// Crockford base32: no I, L, O or U, so nothing is easy to misread.
  static const _alphabet = '0123456789ABCDEFGHJKMNPQRSTVWXYZ';

  static Uint8List _random(int n) {
    final random = Random.secure();
    return Uint8List.fromList(List.generate(n, (_) => random.nextInt(256)));
  }

  static Uint8List newKey() => _random(keyLength);

  static GCMBlockCipher _gcm(
    List<int> key,
    Uint8List nonce, {
    required bool seal,
  }) => GCMBlockCipher(AESEngine())
    ..init(
      seal,
      AEADParameters(
        KeyParameter(Uint8List.fromList(key)),
        _tagLength * 8,
        nonce,
        Uint8List(0),
      ),
    );

  static Uint8List encrypt(List<int> plain, List<int> key) {
    final nonce = _random(_nonceLength);
    final sealed = _gcm(
      key,
      nonce,
      seal: true,
    ).process(Uint8List.fromList(plain));
    return Uint8List.fromList([..._magic, ...nonce, ...sealed]);
  }

  /// Throws [FormatException] with a different key, or damaged bytes.
  static Uint8List decrypt(Uint8List sealed, List<int> key) {
    const damaged = FormatException(
      "it doesn't open with this browser's ExoCloud key",
    );
    final start = _magic.length + _nonceLength;
    if (sealed.length < start + _tagLength) throw damaged;
    for (var i = 0; i < _magic.length; i++) {
      if (sealed[i] != _magic[i]) throw damaged;
    }
    try {
      return _gcm(
        key,
        sealed.sublist(_magic.length, start),
        seal: false,
      ).process(sealed.sublist(start));
    } on InvalidCipherTextException {
      throw damaged;
    }
  }

  /// What `account_settings.exocloud_key_check` holds: an HMAC of a fixed
  /// label under the key. It tells a typed recovery key from a wrong one,
  /// and says nothing about the key itself.
  static String keyCheck(List<int> key) => base64Url
      .encode(
        Hmac(
          sha256,
          key,
        ).convert(utf8.encode('conectr-exocloud-key-check-v1')).bytes,
      )
      .replaceAll('=', '');

  /// The key as the user writes it down: 52 characters in groups of four.
  static String toRecoveryKey(List<int> key) {
    final chars = StringBuffer();
    var buffer = 0, bits = 0;
    for (final byte in key) {
      buffer = (buffer << 8) | byte;
      bits += 8;
      while (bits >= 5) {
        bits -= 5;
        chars.write(_alphabet[(buffer >> bits) & 31]);
      }
      buffer &= (1 << bits) - 1;
    }
    if (bits > 0) chars.write(_alphabet[(buffer << (5 - bits)) & 31]);
    return RegExp(
      '.{1,4}',
    ).allMatches(chars.toString()).map((m) => m[0]).join('-');
  }

  /// Reads a typed recovery key: any case, spaces or dashes, and the
  /// letters people mistake for digits (O→0, I/L→1).
  static Uint8List fromRecoveryKey(String typed) {
    final cleaned = typed
        .toUpperCase()
        .replaceAll(RegExp(r'[\s-]'), '')
        .replaceAll('O', '0')
        .replaceAll(RegExp('[IL]'), '1');
    final expected = (keyLength * 8 / 5).ceil();
    if (cleaned.length != expected) {
      throw BadRecoveryKey(
        'A recovery key has $expected letters and digits; this has '
        '${cleaned.length}.',
      );
    }
    final out = <int>[];
    var buffer = 0, bits = 0;
    for (final char in cleaned.split('')) {
      final value = _alphabet.indexOf(char);
      if (value < 0) throw BadRecoveryKey('"$char" isn\'t in a recovery key.');
      buffer = (buffer << 5) | value;
      bits += 5;
      if (bits >= 8) {
        bits -= 8;
        out.add((buffer >> bits) & 0xFF);
      }
      buffer &= (1 << bits) - 1;
    }
    return Uint8List.fromList(out);
  }
}
