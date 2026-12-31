#!/usr/bin/env bash
# Package Ambiance.app into notarizable macOS arm64 .zip, .dmg, and SHA256SUMS.txt.
#
# Usage:
#   scripts/release-macos.sh [--notarize] [--bundle-tracks] [--skip-build] [--out-dir DIR]
set -euo pipefail

ROOT="$(CDPATH='' cd -- "$(dirname -- "$0")/.." && pwd)"
APP_NAME="Ambiance"
BUNDLE_ID="com.ambiance.app"
EXEC_NAME="ambiance"
ENTITLEMENTS="$ROOT/packaging/ambiance.entitlements"

DO_NOTARIZE=0
BUNDLE_TRACKS=0
SKIP_BUILD=0
OUT_DIR="$ROOT/dist/release"

while [ $# -gt 0 ]; do
  case "$1" in
    --notarize)      DO_NOTARIZE=1 ;;
    --bundle-tracks) BUNDLE_TRACKS=1 ;;
    --skip-build)    SKIP_BUILD=1 ;;
    --out-dir)
      shift
      [ $# -gt 0 ] || { echo "error: --out-dir requires a path" >&2; exit 2; }
      OUT_DIR="$1"
      ;;
    -h|--help)
      sed -n '2,6p' "$0"
      exit 0
      ;;
    *)
      echo "error: unknown option: $1" >&2
      exit 2
      ;;
  esac
  shift
done

if ! command -v blood >/dev/null 2>&1 && [ -x "$HOME/.blood/bin/blood" ]; then
  export PATH="$HOME/.blood/bin:$PATH"
fi

VERSION="${AMBIANCE_VERSION:-$(tr -d ' \t\r\n' < "$ROOT/VERSION")}"
SIGN_IDENTITY="${AMBIANCE_SIGN_IDENTITY:-}"
SIGN_KEYCHAIN="${AMBIANCE_SIGN_KEYCHAIN:-}"

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

mkdir -p "$OUT_DIR"
OUT_DIR="$(CDPATH='' cd -- "$OUT_DIR" && pwd)"

BUILD_ARGS=()
[ "$BUNDLE_TRACKS" = 1 ] && BUILD_ARGS+=(--bundle-tracks)
[ "$SKIP_BUILD" = 1 ] && BUILD_ARGS+=(--skip-build)

AMBIANCE_VERSION="$VERSION" "$ROOT/scripts/build-app.sh" ${BUILD_ARGS[@]+"${BUILD_ARGS[@]}"}

APP="$WORK/${APP_NAME}.app"
ditto "$ROOT/dist/${APP_NAME}.app" "$APP"

if [ -n "$SIGN_IDENTITY" ] && [ "$SIGN_IDENTITY" != "-" ]; then
  kc_args=()
  [ -n "$SIGN_KEYCHAIN" ] && kc_args=(--keychain "$SIGN_KEYCHAIN")
  codesign --force --timestamp --options runtime ${kc_args[@]+"${kc_args[@]}"} \
    --sign "$SIGN_IDENTITY" --entitlements "$ENTITLEMENTS" --identifier "$BUNDLE_ID" \
    "$APP/Contents/MacOS/$EXEC_NAME"
  codesign --force --timestamp --options runtime ${kc_args[@]+"${kc_args[@]}"} \
    --sign "$SIGN_IDENTITY" --entitlements "$ENTITLEMENTS" --identifier "$BUNDLE_ID" \
    "$APP"
  codesign --verify --deep --strict "$APP"
fi

ZIP_NAME="${APP_NAME}-${VERSION}-macos-arm64.zip"
DMG_NAME="${APP_NAME}-${VERSION}-macos-arm64.dmg"

echo "==> Creating $ZIP_NAME..."
ditto -c -k --sequesterRsrc --keepParent "$APP" "$OUT_DIR/$ZIP_NAME"

echo "==> Creating $DMG_NAME..."
DMG_STAGE="$WORK/dmg-stage"
mkdir -p "$DMG_STAGE"
ditto "$APP" "$DMG_STAGE/${APP_NAME}.app"
ln -s /Applications "$DMG_STAGE/Applications"
DMG_OK=0
for attempt in 1 2 3; do
  rm -f "$OUT_DIR/$DMG_NAME"
  if hdiutil create -volname "$APP_NAME $VERSION" -srcfolder "$DMG_STAGE" \
    -fs HFS+ -ov -format UDZO "$OUT_DIR/$DMG_NAME" >/dev/null 2>&1; then
    DMG_OK=1
    break
  fi
  echo "    hdiutil busy (attempt $attempt/3), retrying..." >&2
  sleep 2
done
[ "$DMG_OK" = 1 ] || { echo "error: failed creating $DMG_NAME after 3 attempts" >&2; exit 1; }

if [ "$DO_NOTARIZE" = 1 ] && [ -n "${AMBIANCE_NOTARY_PROFILE:-}" ]; then
  echo "==> Submitting to Apple Notary..."
  xcrun notarytool submit "$OUT_DIR/$DMG_NAME" --keychain-profile "$AMBIANCE_NOTARY_PROFILE" --wait --timeout 45m
  xcrun stapler staple "$OUT_DIR/$DMG_NAME"
fi

(
  cd "$OUT_DIR"
  shasum -a 256 "$ZIP_NAME" "$DMG_NAME" > SHA256SUMS.txt
)

echo "==> Release artifacts ready in $OUT_DIR:"
ls -lh "$OUT_DIR/$ZIP_NAME" "$OUT_DIR/$DMG_NAME" "$OUT_DIR/SHA256SUMS.txt"
