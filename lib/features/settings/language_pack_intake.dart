import 'dart:convert';
import 'dart:io';

import '../../core/icon_packs/icon_pack.dart';
import '../../core/l10n/l10n.dart';
import '../../core/l10n/language_pack.dart';
import '../../core/theme/theme_pack.dart';
import '../../data/category_template_file.dart';

/// What a JSON file opened with XPENC turned out to be (GitHub #191): a
/// language pack from xpenc.in/languages, another kind of add-on, or something
/// else, with a pointer to where that does belong.
sealed class OpenedFile {
  const OpenedFile();
}

class OpenedLanguagePack extends OpenedFile {
  const OpenedLanguagePack(this.pack);
  final LanguagePack pack;
}

/// A logo pack from xpenc.in/icons (GitHub #244).
class OpenedIconPack extends OpenedFile {
  const OpenedIconPack(this.pack);
  final IconPack pack;
}

/// A theme from xpenc.in/themes (GitHub #258).
class OpenedThemePack extends OpenedFile {
  const OpenedThemePack(this.pack);
  final ThemePack pack;
}

/// A category template: ExoStore's budget templates, xpenc.in/templates, or
/// one someone shared.
class OpenedTemplate extends OpenedFile {
  const OpenedTemplate(this.file);
  final CategoryTemplateFile file;
}

class OpenedOtherFile extends OpenedFile {
  const OpenedOtherFile(this.message);

  /// Ready to show as is.
  final String message;
}

/// Far above any real pack (the whole app is ~250 KB of text), low enough
/// that opening a huge file can't stall the app.
const maxOpenedFileBytes = 4 * 1024 * 1024;

/// Reads the file at [path] — the opening app's file, copied into XPENC's
/// cache — and deletes that copy. Never throws.
Future<OpenedFile> readOpenedFile(String path) async {
  final file = File(path);
  try {
    final size = await file.length();
    if (size > maxOpenedFileBytes) {
      // Too big to be a pack — but a backup is often this big.
      final head = await file.openRead(0, 512).expand((b) => b).toList();
      return classifyOpenedFile(
        utf8.decode(head, allowMalformed: true),
        truncated: true,
      );
    }
    return classifyOpenedFile(
      utf8.decode(await file.readAsBytes(), allowMalformed: true),
    );
  } catch (_) {
    return OpenedOtherFile(tr("Couldn't read that file."));
  } finally {
    try {
      if (await file.exists()) await file.delete();
    } catch (_) {
      // A leftover cache file is harmless.
    }
  }
}

/// [text] is the file's contents — only its start when [truncated].
OpenedFile classifyOpenedFile(String text, {bool truncated = false}) {
  if (!truncated && IconPack.looksLikeOne(text)) {
    try {
      return OpenedIconPack(IconPack.decode(text));
    } on FormatException catch (e) {
      return OpenedOtherFile(e.message);
    }
  }
  if (!truncated && ThemePack.looksLikeOne(text)) {
    try {
      return OpenedThemePack(ThemePack.decode(text));
    } on FormatException catch (e) {
      return OpenedOtherFile(e.message);
    }
  }
  if (!truncated && CategoryTemplateFile.looksLikeOne(text)) {
    try {
      return OpenedTemplate(CategoryTemplateFile.decode(text));
    } on FormatException catch (e) {
      return OpenedOtherFile(e.message);
    }
  }
  if (!truncated) {
    try {
      return OpenedLanguagePack(LanguagePack.decode(text));
    } on FormatException catch (e) {
      final other = _elsewhere(text);
      if (other != null) return other;
      return OpenedOtherFile(e.message);
    }
  }
  return _elsewhere(text) ??
      OpenedOtherFile(tr("That isn't an XPENC language pack."));
}

/// A backup opened by mistake — XPENC's own file, imported from its own
/// screen.
OpenedOtherFile? _elsewhere(String text) {
  // A backup starts with these keys (AppDatabase.exportAll), so the
  // first bytes are enough even for one too big to read whole.
  final head = text.length > 512 ? text.substring(0, 512) : text;
  if (head.contains('"schemaVersion"') && head.contains('"exportedAt"')) {
    return OpenedOtherFile(
      tr(
        'That is an XPENC backup. To restore it, open Backup & Restore '
        'and tap Import from file.',
      ),
    );
  }
  return null;
}
