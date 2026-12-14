import 'dart:convert';

import 'package:file_picker/file_picker.dart';

import '../l10n/l10n.dart';
import 'icon_pack.dart';
import 'icon_pack_store.dart';

/// What [importIconPackFile] did: the pack it added, or why it didn't.
typedef IconPackImport = ({IconPack? pack, String? message});

/// Picks a logo pack file downloaded from xpenc.in/icons and installs it
/// (GitHub #244). A cancelled pick is `(pack: null, message: null)`.
Future<IconPackImport> importIconPackFile() async {
  final FilePickerResult? picked;
  try {
    // No extension filter: some Android file managers grey out `.json`
    // under one. Decoding is the real check.
    picked = await FilePicker.platform.pickFiles(withData: true);
  } catch (e) {
    return (pack: null, message: tr("Couldn't open a file: {0}", [e]));
  }
  if (picked == null) return (pack: null, message: null);
  final bytes = picked.files.singleOrNull?.bytes;
  if (bytes == null) {
    return (pack: null, message: tr("Couldn't read that file."));
  }
  final IconPack pack;
  try {
    pack = IconPack.decode(utf8.decode(bytes, allowMalformed: true));
  } on FormatException catch (e) {
    return (pack: null, message: e.message);
  }
  return installIconPack(pack);
}

/// Saves [pack] and says so.
Future<IconPackImport> installIconPack(IconPack pack) async {
  try {
    await IconPackStore.install(pack);
  } catch (e) {
    return (pack: null, message: tr("Couldn't save the logo pack: {0}", [e]));
  }
  return (pack: pack, message: iconPackAddedMessage(pack));
}

String iconPackAddedMessage(IconPack pack) => tr(
  '{0} logos added ({1}). Pick one from any account or category icon.',
  [pack.name, pack.logos.length],
);
