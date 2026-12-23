import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

import 'pbkdf2.dart';

/// What checking a file against the stored key file says (GitHub #242).
enum KeyFileCheck {
  /// This is the key file.
  valid,

  /// The right key, but the file was changed around it — a text editor
  /// added a byte-order mark, a trailing newline or spaces. It does not
  /// unlock as it is: XPENC reads a key file's exact bytes.
  formattingDrift,

  /// Some other file.
  wrong,

  /// Empty, or too big to be a key file.
  unusable,
}

/// Unlocking XPENC with a key file (GitHub #242): a file chosen from the
/// device instead of anything typed, so a keylogger has nothing to see.
///
/// Any file can be the key — XPENC reads its exact bytes, with no trimming
/// or normalising — or XPENC makes one: 64 random bytes as 86 base64url
/// characters, UTF-8 with no BOM, no newline and no spaces, so the text
/// can be kept in a password manager and the file made again from it,
/// byte for byte.
///
/// Only a verifier is stored: a salted, slow hash of the file's SHA-256,
/// tagged with how it was made so it can be strengthened later without
/// losing anyone's file. Never the file, never its digest alone.
abstract final class KeyFile {
  /// What XPENC calls a file it makes. No extension on purpose: scanners
  /// look for `*.key`, `*.kdbx`, `*.wallet` and the like.
  static const suggestedName = 'xpenc';

  /// Bigger than any sensible key file; refused rather than hashed.
  static const maxBytes = 64 * 1024 * 1024;

  /// PBKDF2 rounds for a new verifier — OWASP's figure for
  /// PBKDF2-HMAC-SHA256. A guess costs this many rounds; the file's own
  /// entropy is what really protects a generated one.
  static const rounds = 210000;

  static const _scheme = 'pbkdf2-sha256';
  static final _random = Random.secure();

  /// A new key file's content: 86 base64url characters, 512 random bits.
  static Uint8List generate() {
    final bytes = List<int>.generate(64, (_) => _random.nextInt(256));
    final text = base64Url.encode(bytes).replaceAll('=', '');
    return Uint8List.fromList(utf8.encode(text));
  }

  static String newSalt() =>
      base64Encode(List<int>.generate(16, (_) => _random.nextInt(256)));

  /// The verifier stored for a key file of [bytes] with [salt]:
  /// `pbkdf2-sha256$<rounds>$<base64 hash>`. Slow by design — run it off
  /// the UI thread.
  static String verifier(Uint8List bytes, String salt, {int rounds = rounds}) {
    final digest = sha256.convert(bytes).bytes;
    final hash = pbkdf2HmacSha256(digest, base64Decode(salt), rounds);
    return '$_scheme\$$rounds\$${base64Encode(hash)}';
  }

  /// Whether [bytes] is the key file [stored] (a [verifier]) was made from.
  static bool matches(Uint8List bytes, String salt, String stored) {
    final parts = stored.split(r'$');
    if (parts.length != 3 || parts[0] != _scheme) return false;
    final r = int.tryParse(parts[1]);
    if (r == null || r < 1) return false;
    return _sameText(verifier(bytes, salt, rounds: r), stored);
  }

  /// [bytes] checked against the stored key file — see [KeyFileCheck].
  static KeyFileCheck check(Uint8List bytes, String salt, String stored) {
    if (bytes.isEmpty || bytes.length > maxBytes) return KeyFileCheck.unusable;
    if (matches(bytes, salt, stored)) return KeyFileCheck.valid;
    final cleaned = _withoutEditorChanges(bytes);
    if (cleaned != null && matches(cleaned, salt, stored)) {
      return KeyFileCheck.formattingDrift;
    }
    return KeyFileCheck.wrong;
  }

  /// [bytes] without what a text editor tends to add — a UTF-8 BOM, and
  /// whitespace or newlines at either end — or null when there's none.
  static Uint8List? _withoutEditorChanges(Uint8List bytes) {
    var start = 0, end = bytes.length;
    if (end >= 3 && bytes[0] == 0xEF && bytes[1] == 0xBB && bytes[2] == 0xBF) {
      start = 3;
    }
    bool space(int b) => b == 0x20 || b == 0x09 || b == 0x0A || b == 0x0D;
    while (start < end && space(bytes[start])) {
      start++;
    }
    while (end > start && space(bytes[end - 1])) {
      end--;
    }
    if (start == 0 && end == bytes.length) return null;
    if (start >= end) return null;
    return Uint8List.sublistView(bytes, start, end);
  }

  /// Compares without stopping at the first difference.
  static bool _sameText(String a, String b) {
    if (a.length != b.length) return false;
    var diff = 0;
    for (var i = 0; i < a.length; i++) {
      diff |= a.codeUnitAt(i) ^ b.codeUnitAt(i);
    }
    return diff == 0;
  }
}
