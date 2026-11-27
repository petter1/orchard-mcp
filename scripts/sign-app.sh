#!/bin/bash
# Signs AppleBridge.app for local builds. TCC ties Full Disk Access and
# Contacts grants to the code signature: an ad-hoc signature changes with
# every build, so each rebuild drops the grants. A stable local identity
# (ORCHARD_SIGNING_IDENTITY, default "Orchard lokal") keeps them. Without
# that identity in the keychain the app is signed ad hoc as before.
set -e
APP_BUNDLE="$1"
IDENTITY="${ORCHARD_SIGNING_IDENTITY:-Orchard lokal}"
if security find-identity -v -p codesigning 2>/dev/null | grep -qF "\"$IDENTITY\""; then
  codesign --force --sign "$IDENTITY" "$APP_BUNDLE"
  echo "[sign-app] signed with \"$IDENTITY\""
else
  codesign --force --sign - "$APP_BUNDLE"
  echo "[sign-app] signed ad hoc (no \"$IDENTITY\" identity; grants reset on every rebuild)"
fi
