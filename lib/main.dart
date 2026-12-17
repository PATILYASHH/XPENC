import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'app.dart';
import 'core/connector/connector_platform.dart';
import 'core/icon_packs/icon_pack_store.dart';
import 'core/l10n/pack_store.dart';
import 'core/theme/glass.dart';
import 'core/theme/theme_pack_store.dart';
import 'features/connector/connector_controller.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // Inter ships under the SIL OFL, which asks for its licence to travel
  // with the font — it shows in About → Licences.
  LicenseRegistry.addLicense(() async* {
    yield LicenseEntryWithLineBreaks(
      const ['Inter'],
      await rootBundle.loadString('assets/fonts/Inter-OFL.txt'),
    );
  });
  // The Glass theme's lens shader. A few milliseconds, and only where the
  // renderer can run it; capped so a slow device never holds up launch —
  // Glass then simply draws without the lens.
  await LiquidGlassShader.load().timeout(
    const Duration(milliseconds: 600),
    onTimeout: () {},
  );
  // XPENC web, back from Connector's GitHub sign-in with a one-time code in
  // the address: taken (and wiped from it) before the router reads it.
  connectorLoginReturn = connectorPlatform?.takeLoginReturn();
  // Imported language packs, so a pack's language can be the one the app
  // opens in (GitHub #191).
  await LanguagePackStore.loadAll().timeout(
    const Duration(seconds: 2),
    onTimeout: () {},
  );
  // Imported logo packs, so an account's bank logo is there on the first
  // frame (GitHub #244).
  await IconPackStore.loadAll().timeout(
    const Duration(seconds: 2),
    onTimeout: () {},
  );
  // Imported themes, so the app opens already wearing the one in use
  // (GitHub #258).
  await ThemePackStore.loadAll().timeout(
    const Duration(seconds: 2),
    onTimeout: () {},
  );
  runApp(const ProviderScope(child: XpencApp()));
}
