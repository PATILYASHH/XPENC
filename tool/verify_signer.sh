#!/usr/bin/env bash
# Fails unless every APK given is signed by XPENC's release certificate —
# the fingerprint published in README.md and every release's notes, which
# people check with apps like AppVerifier (GitHub #250). A release signed
# by any other key (a missing secret falling back to debug signing, say)
# would not update anyone's install, so it must never be published.
#
# Usage: bash tool/verify_signer.sh release/*.apk
set -euo pipefail

# SHA-256 of the signing certificate, as `apksigner verify --print-certs`
# prints it. GitHub APKs only — Google Play and F-Droid sign their own.
EXPECTED="d4b3388c8d1b283837d56a18e5c163bad2e446b834819f285f88be91bfb29758"

apksigner="$(ls -d "$ANDROID_HOME"/build-tools/*/ | sort -V | tail -1)apksigner"
fail=0
for apk in "$@"; do
  certs="$("$apksigner" verify --print-certs "$apk")"
  got="$(grep -m1 'certificate SHA-256 digest' <<<"$certs" | awk '{print $NF}')"
  if [ "$got" = "$EXPECTED" ]; then
    echo "OK    signer $got  $apk"
  else
    echo "::error::$apk is signed by ${got:-nothing}, not XPENC's release key"
    fail=1
  fi
done
exit $fail
