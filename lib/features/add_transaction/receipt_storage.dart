import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart' show compute, visibleForTesting;
import 'package:image/image.dart' as img;
import 'package:image_picker/image_picker.dart';

import '../../core/platform/platform_features.dart';
import '../../core/platform/stored_images.dart';

/// Picks and stores receipt photos entirely on-device.
///
/// Gallery/file attach uses `file_picker` (same picker as backup import),
/// needing no camera or storage permission — matching this app's existing
/// "pick any file, need zero extra permissions" pattern (see
/// `BackupService`). Camera capture is the one exception: it needs
/// `image_picker` and the `CAMERA` runtime permission (see
/// AndroidManifest.xml and PRIVACY.md). Either way, a picked file is copied
/// into the app's own documents directory immediately on pick; the caller
/// only writes the returned path into the database once the transaction is
/// actually saved.
class ReceiptStorage {
  const ReceiptStorage._();

  /// Opens the system file picker filtered to images. Returns the path the
  /// receipt now lives at (inside the app's own storage), or null if the
  /// user cancelled.
  static Future<String?> pickAndStore() async {
    // The browser hands back bytes, never a path.
    final result = await FilePicker.platform.pickFiles(
      type: FileType.image,
      withData: PlatformFeatures.isWeb,
    );
    final picked = result?.files.single;
    if (picked == null) return null;
    if (PlatformFeatures.isWeb) {
      final bytes = picked.bytes;
      if (bytes == null) return null;
      return _storeShrunk(bytes, StoredImages.extensionOf(picked.name));
    }
    final pickedPath = picked.path;
    if (pickedPath == null) return null;
    return _copyIntoAppStorage(File(pickedPath));
  }

  /// Opens the device camera. Returns the path the receipt now lives at, or
  /// null if the user cancelled or backed out without taking a photo. Lets
  /// a permission denial propagate as a [PlatformException] — the caller
  /// shows the user why nothing happened rather than this silently
  /// swallowing it.
  static Future<String?> pickFromCamera() async {
    // The camera's own encoder does the shrinking here (GitHub #233) —
    // the same size cap as [shrinkReceipt], without a second JPEG pass.
    final picked = await ImagePicker().pickImage(
      source: ImageSource.camera,
      maxWidth: maxReceiptSide.toDouble(),
      maxHeight: maxReceiptSide.toDouble(),
      imageQuality: receiptJpegQuality,
    );
    if (picked == null) return null;
    return StoredImages.store(
      _folder,
      await picked.readAsBytes(),
      extension: StoredImages.extensionOf(picked.name),
    );
  }

  /// Same copy-into-app-storage step as [pickAndStore], for a file that
  /// arrived some other way than the file picker — namely a screenshot
  /// handed to XPENC through the Android Share sheet (see
  /// `message_capture/share_intake.dart`), which the sharing plugin only
  /// ever hands back a path into a *temp* cache folder for.
  static Future<String> storeExternalFile(File source) =>
      _copyIntoAppStorage(source);

  static const _folder = 'receipts';

  /// The longest side a stored receipt keeps, in pixels (GitHub #233) —
  /// small print still reads, and the file is a few hundred KB.
  static const maxReceiptSide = 1600;
  static const receiptJpegQuality = 80;

  static Future<String> _copyIntoAppStorage(File source) async => _storeShrunk(
    await source.readAsBytes(),
    StoredImages.extensionOf(source.path),
  );

  static Future<String> _storeShrunk(Uint8List bytes, String extension) async {
    final shrunk = await compute(shrinkReceipt, bytes);
    return StoredImages.store(
      _folder,
      shrunk ?? bytes,
      extension: shrunk == null ? extension : '.jpg',
    );
  }

  /// [bytes] as a JPEG at most [maxReceiptSide] px on its long side, the
  /// right way up (a phone photo's EXIF rotation baked in) — or null when
  /// that wouldn't help: it isn't an image `package:image` reads, or the
  /// original is already smaller. Runs in an isolate (see [_storeShrunk]).
  @visibleForTesting
  static Uint8List? shrinkReceipt(Uint8List bytes) {
    try {
      final decoded = img.decodeImage(bytes);
      if (decoded == null) return null;
      var image = img.bakeOrientation(decoded);
      final longest = image.width > image.height ? image.width : image.height;
      if (longest > maxReceiptSide) {
        image = image.width >= image.height
            ? img.copyResize(image, width: maxReceiptSide)
            : img.copyResize(image, height: maxReceiptSide);
      }
      final jpeg = img.encodeJpg(image, quality: receiptJpegQuality);
      return jpeg.length < bytes.length ? jpeg : null;
    } catch (_) {
      return null;
    }
  }
}
