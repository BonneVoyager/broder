#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"

TARGET="${TARGET:-release}"
if [ -n "${PROVISIONING_PROFILE:-}" ] && { [ -z "${SIGN_IDENTITY:-}" ] || [ "$SIGN_IDENTITY" = "-" ]; }; then
  printf 'Passkey builds require an explicit SIGN_IDENTITY authorized by the provisioning profile.\n' >&2
  exit 1
fi
if [ -z "${SIGN_IDENTITY+x}" ]; then
  SIGN_IDENTITY="-"
  if /usr/bin/security find-identity -v -p codesigning | /usr/bin/grep -q '"kbdcmd-dev"'; then
    SIGN_IDENTITY="kbdcmd-dev"
  fi
fi
BUNDLE_DIR=".build/Broder.app"
ENTITLEMENTS="Sources/App/Resources/Broder.entitlements"
PASSKEY_STATUS="unavailable (no approved provisioning profile)"
mkdir -p .build
SIGNING_TEMP="$(mktemp -d .build/broder-signing.XXXXXX)"
trap 'rm -rf "$SIGNING_TEMP"' EXIT

if [ -n "${PROVISIONING_PROFILE:-}" ]; then
  security cms -D -i "$PROVISIONING_PROFILE" -o "$SIGNING_TEMP/profile.plist"
  /usr/bin/python3 - "$SIGNING_TEMP/profile.plist" "$ENTITLEMENTS" "$SIGNING_TEMP/entitlements.plist" <<'PY'
import datetime
import plistlib
import sys

with open(sys.argv[1], "rb") as source:
    profile = plistlib.load(source)
with open(sys.argv[2], "rb") as source:
    entitlements = plistlib.load(source)

def require(condition, message):
    if not condition:
        sys.exit("Invalid passkey provisioning profile: " + message)

approved = profile.get("Entitlements", {})
key = "com.apple.developer.web-browser.public-key-credential"
require(approved.get(key) is True, "browser passkey entitlement is missing.")
require("OSX" in profile.get("Platform", []), "a macOS profile is required.")
expiry = profile.get("ExpirationDate")
require(isinstance(expiry, datetime.datetime) and expiry > datetime.datetime.utcnow(), "profile has expired or has no expiry.")
team = approved.get("com.apple.developer.team-identifier")
require(isinstance(team, str) and team in profile.get("TeamIdentifier", []), "team identifier is missing or inconsistent.")
app_key = "com.apple.application-identifier"
app_id = approved.get(app_key)
prefixes = profile.get("ApplicationIdentifierPrefix", [])
require(any(app_id == prefix + ".org.libred.broder" for prefix in prefixes), "profile must be for org.libred.broder.")
require(bool(profile.get("DeveloperCertificates")), "profile has no authorized signing certificates.")

entitlements.update({key: True, app_key: app_id, "com.apple.developer.team-identifier": team})
with open(sys.argv[3], "wb") as output:
    plistlib.dump(entitlements, output)
PY
  ENTITLEMENTS="$SIGNING_TEMP/entitlements.plist"
  PASSKEY_STATUS="provisioned (macOS consent required)"
fi

swift build -c "$TARGET" --product broder-app
BIN_DIR="$(swift build -c "$TARGET" --show-bin-path)"
mkdir -p "$BUNDLE_DIR/Contents/MacOS" "$BUNDLE_DIR/Contents/Resources"
cp "$BIN_DIR/broder-app" "$BUNDLE_DIR/Contents/MacOS/Broder"
cp Sources/App/Resources/Info.plist "$BUNDLE_DIR/Contents/Info.plist"
printf 'APPL????' > "$BUNDLE_DIR/Contents/PkgInfo"
if [ -n "${PROVISIONING_PROFILE:-}" ]; then
  cp "$PROVISIONING_PROFILE" "$BUNDLE_DIR/Contents/embedded.provisionprofile"
else
  # A local rebuild must not retain a profile from a previous provisioned build.
  rm -f "$BUNDLE_DIR/Contents/embedded.provisionprofile"
fi

codesign --force --sign "$SIGN_IDENTITY" --identifier org.libred.broder \
  --entitlements "$ENTITLEMENTS" \
  --options runtime --timestamp=none "$BUNDLE_DIR"
codesign --verify --strict "$BUNDLE_DIR"
if [ -n "${PROVISIONING_PROFILE:-}" ]; then
  codesign --display --extract-certificates "$SIGNING_TEMP/signer" "$BUNDLE_DIR" 2>/dev/null
  /usr/bin/python3 - "$SIGNING_TEMP/profile.plist" "$SIGNING_TEMP/signer0" <<'PY'
import plistlib
import sys

with open(sys.argv[1], "rb") as source:
    certificates = plistlib.load(source)["DeveloperCertificates"]
with open(sys.argv[2], "rb") as source:
    signer = source.read()
if signer not in certificates:
    sys.exit("SIGN_IDENTITY is not authorized by this provisioning profile.")
PY
fi
printf 'Built %s (signing identity: %s)\n' "$BUNDLE_DIR" "$SIGN_IDENTITY"
printf 'Passkeys: %s\n' "$PASSKEY_STATUS"
