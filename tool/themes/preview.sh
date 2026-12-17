#!/usr/bin/env bash
# Opens XPENC web on this computer wearing a theme from website/themes/packs,
# with a demo ledger. Saving the theme's file changes the open app within a
# second. The preview keeps its data apart from xpenc.in/web.
#
# Usage: bash tool/themes/preview.sh [id]     then open http://localhost:8090
set -euo pipefail
cd "$(dirname "$0")/../.."
id="${1:-xmas26}"
[ -f "website/themes/packs/xpenc-theme-$id.json" ] ||
  { echo "No website/themes/packs/xpenc-theme-$id.json" >&2; exit 1; }

python3 tool/themes/serve.py 8091 &
trap 'kill $!' EXIT
flutter run -d web-server --web-hostname localhost --web-port 8090 \
  -t tool/theme_preview.dart --pid-file build/theme_preview.pid \
  --dart-define=XPENC_DIST=github \
  --dart-define="THEME_URL=http://localhost:8091/packs/xpenc-theme-$id.json"
