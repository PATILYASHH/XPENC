import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart' show compute;

import '../../core/platform/outgoing_file.dart';
import '../../core/platform/platform_features.dart';
import '../../core/security/key_file.dart';
import '../../data/database.dart';

/// Picking, saving and checking key files (GitHub #242) — the parts that
/// touch the device. Through the system's own picker, so no storage
/// permission is ever needed.
abstract final class KeyFileIo {
  /// A file the user picks, as its exact bytes. Null when they backed out;
  /// empty when it can't be read or is too big to be a key file.
  static Future<Uint8List?> pick() async {
    final result = await FilePicker.platform.pickFiles(withData: true);
    final picked = result?.files.single;
    if (picked == null) return null;
    if (picked.size > KeyFile.maxBytes) return Uint8List(0);
    final bytes =
        picked.bytes ??
        (picked.path == null ? null : await File(picked.path!).readAsBytes());
    return bytes ?? Uint8List(0);
  }

  /// Saves a generated key file wherever the user picks, as
  /// [KeyFile.suggestedName]. False when they backed out.
  static Future<bool> save(Uint8List bytes) async {
    if (PlatformFeatures.isWeb) {
      await OutgoingFile(
        name: KeyFile.suggestedName,
        bytes: bytes,
        mimeType: 'application/octet-stream',
      ).deliver(subject: KeyFile.suggestedName);
      return true;
    }
    final path = await FilePicker.platform.saveFile(
      fileName: KeyFile.suggestedName,
      bytes: bytes,
    );
    if (path == null) return false;
    // A desktop's save dialog only names the file; writing it is ours. On
    // a phone the picker has already written it.
    if (!Platform.isAndroid && !Platform.isIOS) {
      await File(path).writeAsBytes(bytes, flush: true);
    }
    return true;
  }

  /// [bytes] against the key file [settings] hold — slow (see
  /// [KeyFile.rounds]), so off the UI thread. [KeyFileCheck.wrong] when no
  /// key file is set up.
  static Future<KeyFileCheck> check(SettingRow settings, Uint8List bytes) {
    final stored = settings.keyFileHash;
    final salt = settings.keyFileSalt;
    if (stored == null || salt == null) {
      return Future.value(KeyFileCheck.wrong);
    }
    return compute(_check, (bytes, salt, stored));
  }

  static KeyFileCheck _check((Uint8List, String, String) a) =>
      KeyFile.check(a.$1, a.$2, a.$3);

  /// A new verifier for [bytes] — slow, so off the UI thread.
  static Future<({String verifier, String salt})> enroll(
    Uint8List bytes,
  ) async {
    final salt = KeyFile.newSalt();
    final verifier = await compute(_verifier, (bytes, salt));
    return (verifier: verifier, salt: salt);
  }

  static String _verifier((Uint8List, String) a) =>
      KeyFile.verifier(a.$1, a.$2);
}
