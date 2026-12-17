import 'dart:convert';

import 'package:file_picker/file_picker.dart';

import '../l10n/l10n.dart';
import 'theme_pack.dart';
import 'theme_pack_store.dart';

/// What an import did: the theme it added, or why it didn't. Both null when
/// the person cancelled.
typedef ThemePackImport = ({ThemePack? pack, String? error});

/// Picks a theme file downloaded from xpenc.in/themes and installs it
/// (GitHub #258).
Future<ThemePackImport> importThemePackFile() async {
  final FilePickerResult? picked;
  try {
    // No extension filter: some Android file managers grey out `.json`
    // under one. Decoding is the real check.
    picked = await FilePicker.platform.pickFiles(withData: true);
  } catch (e) {
    return (pack: null, error: tr("Couldn't open a file: {0}", [e]));
  }
  if (picked == null) return (pack: null, error: null);
  final bytes = picked.files.singleOrNull?.bytes;
  if (bytes == null) {
    return (pack: null, error: tr("Couldn't read that file."));
  }
  try {
    return installThemePack(
      ThemePack.decode(utf8.decode(bytes, allowMalformed: true)),
    );
  } on FormatException catch (e) {
    return (pack: null, error: e.message);
  }
}

Future<ThemePackImport> installThemePack(ThemePack pack) async {
  try {
    await ThemePackStore.install(pack);
  } catch (e) {
    return (pack: null, error: tr("Couldn't save the theme: {0}", [e]));
  }
  return (pack: pack, error: null);
}
