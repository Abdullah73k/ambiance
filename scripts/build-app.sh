#!/usr/bin/env bash
# Build, verify, and codesign dist/Ambiance.app for macOS arm64.
#
# Usage:
#   scripts/build-app.sh [--bundle-tracks] [--skip-build] [--install] [--open]
#
# Environment variables:
#   AMBIANCE_VERSION        Override version (default: VERSION / package.blood)
#   AMBIANCE_SIGN_IDENTITY  Codesign identity (default: "-" ad-hoc)
#   AMBIANCE_SIGN_KEYCHAIN  Optional keychain path
#   AMBIANCE_MEDIA_DIR      Track library dir to bundle with --bundle-tracks
#   AMBIANCE_INSTALL_DIR    Install target dir (default: ~/Applications)
set -euo pipefail

ROOT="$(CDPATH='' cd -- "$(dirname -- "$0")/.." && pwd)"
APP_NAME="Ambiance"
EXEC_NAME="ambiance"
BUNDLE_ID="com.ambiance.app"

BUNDLE_TRACKS=0
SKIP_BUILD=0
DO_INSTALL=0
DO_OPEN=0

while [ $# -gt 0 ]; do
  case "$1" in
    --bundle-tracks) BUNDLE_TRACKS=1 ;;
    --skip-build)    SKIP_BUILD=1 ;;
    --install)       DO_INSTALL=1 ;;
    --open)          DO_OPEN=1 ;;
    -h|--help)
      sed -n '2,14p' "$0"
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
BUILD_NUMBER="$(git -C "$ROOT" rev-list --count HEAD 2>/dev/null || echo 1)"
IDENTITY="${AMBIANCE_SIGN_IDENTITY:--}"
SIGN_KEYCHAIN="${AMBIANCE_SIGN_KEYCHAIN:-}"

OUT_DIR="$ROOT/dist"
BUILT_BIN="$OUT_DIR/$EXEC_NAME"
BUNDLE="$OUT_DIR/${APP_NAME}.app"
mkdir -p "$OUT_DIR"

# 1. Compile release Blood binary
if [ "$SKIP_BUILD" = 0 ]; then
  command -v blood >/dev/null 2>&1 || { echo "error: blood toolchain not found in PATH" >&2; exit 1; }
  echo "==> Building release binary ($APP_NAME $VERSION #$BUILD_NUMBER)..."
  (cd "$ROOT" && blood build --release -o "$BUILT_BIN")
else
  [ -x "$BUILT_BIN" ] || { echo "error: $BUILT_BIN not found" >&2; exit 1; }
fi

# 2. Ensure icons exist
if [ ! -f "$ROOT/assets/AppIcon.icns" ] || [ ! -f "$ROOT/assets/menubar@2x.png" ]; then
  echo "==> Generating icons..."
  python3 "$ROOT/scripts/generate-icon.py"
fi

# 3. Assemble Ambiance.app bundle
echo "==> Assembling $BUNDLE..."
rm -rf "$BUNDLE"
mkdir -p \
  "$BUNDLE/Contents/MacOS" \
  "$BUNDLE/Contents/Resources/icons" \
  "$BUNDLE/Contents/Resources/tracks"

cp "$BUILT_BIN" "$BUNDLE/Contents/MacOS/$EXEC_NAME"
chmod 0755 "$BUNDLE/Contents/MacOS/$EXEC_NAME"
cp "$ROOT/assets/AppIcon.icns" "$BUNDLE/Contents/Resources/AppIcon.icns"
for icon in logo_128.png menubar@2x.png menubar-active@2x.png; do
  [ -f "$ROOT/assets/$icon" ] && cp "$ROOT/assets/$icon" "$BUNDLE/Contents/Resources/icons/$icon"
done
cp "$ROOT/tracks/catalog.json" "$BUNDLE/Contents/Resources/tracks/catalog.json"
[ -f "$ROOT/LICENSE" ] && cp "$ROOT/LICENSE" "$BUNDLE/Contents/Resources/LICENSE"

if [ "$BUNDLE_TRACKS" = 1 ]; then
  MEDIA_DIR="${AMBIANCE_MEDIA_DIR:-${XDG_DATA_HOME:-$HOME/.local/share}/ambiance/tracks}"
  if [ -d "$MEDIA_DIR" ]; then
    echo "==> Bundling downloaded audio loops & moving GIFs from $MEDIA_DIR..."
    cp -f "$MEDIA_DIR"/*.m4a "$BUNDLE/Contents/Resources/tracks/" 2>/dev/null || true
    cp -f "$MEDIA_DIR"/*.gif "$BUNDLE/Contents/Resources/tracks/" 2>/dev/null || true
  else
    echo "warn: media dir $MEDIA_DIR not found; bundle contains catalog.json only" >&2
  fi
fi

# 4. Write Info.plist (LSUIElement=true for calm menu-bar background operation)
cat > "$BUNDLE/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleDevelopmentRegion</key><string>en</string>
  <key>CFBundleDisplayName</key><string>${APP_NAME}</string>
  <key>CFBundleExecutable</key><string>${EXEC_NAME}</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundleIconName</key><string>AppIcon</string>
  <key>CFBundleIdentifier</key><string>${BUNDLE_ID}</string>
  <key>CFBundleInfoDictionaryVersion</key><string>6.0</string>
  <key>CFBundleName</key><string>${APP_NAME}</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>${VERSION}</string>
  <key>CFBundleVersion</key><string>${BUILD_NUMBER}</string>
  <key>LSApplicationCategoryType</key><string>public.app-category.productivity</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>LSUIElement</key><true/>
  <key>NSHighResolutionCapable</key><true/>
  <key>NSSupportsAutomaticGraphicsSwitching</key><true/>
</dict>
</plist>
PLIST

# 5. Enforce zero third-party Homebrew/usr-local dylib dependencies
if otool -L "$BUNDLE/Contents/MacOS/$EXEC_NAME" | tail -n +2 | grep -Eq '(/opt/homebrew|/usr/local)'; then
  echo "error: unexpected non-system dylib dependency in $EXEC_NAME:" >&2
  otool -L "$BUNDLE/Contents/MacOS/$EXEC_NAME" >&2
  exit 1
fi

# 6. Inside-out codesign
echo "==> Signing $APP_NAME.app (identity: $IDENTITY)..."
if [ "$IDENTITY" = "-" ]; then
  codesign --force --sign - --identifier "$BUNDLE_ID" "$BUNDLE/Contents/MacOS/$EXEC_NAME"
  codesign --force --sign - --identifier "$BUNDLE_ID" "$BUNDLE"
else
  kc_args=()
  [ -n "$SIGN_KEYCHAIN" ] && kc_args=(--keychain "$SIGN_KEYCHAIN")
  codesign --force --timestamp=none ${kc_args[@]+"${kc_args[@]}"} --sign "$IDENTITY" --identifier "$BUNDLE_ID" "$BUNDLE/Contents/MacOS/$EXEC_NAME"
  codesign --force --timestamp=none ${kc_args[@]+"${kc_args[@]}"} --sign "$IDENTITY" --identifier "$BUNDLE_ID" "$BUNDLE"
fi
codesign --verify --deep --strict --verbose=2 "$BUNDLE"

BIN_SIZE="$(du -sh "$BUNDLE/Contents/MacOS/$EXEC_NAME" | awk '{print $1}')"
BUNDLE_SIZE="$(du -sh "$BUNDLE" | awk '{print $1}')"
echo "==> Built: $BUNDLE (bundle: $BUNDLE_SIZE, binary: $BIN_SIZE)"

# 7. Optional rollback-safe install to ~/Applications + ~/.local/bin/ambiance symlink
if [ "$DO_INSTALL" = 1 ]; then
  INSTALL_DIR="${AMBIANCE_INSTALL_DIR:-$HOME/Applications}"
  mkdir -p "$INSTALL_DIR"
  INSTALLED="$INSTALL_DIR/$APP_NAME.app"
  STAGED="$INSTALL_DIR/.$APP_NAME.app.installing"
  BACKUP="$INSTALL_DIR/.$APP_NAME.app.previous"

  echo "==> Installing to $INSTALLED..."
  pkill -TERM -f "/$APP_NAME.app/Contents/MacOS/$EXEC_NAME" 2>/dev/null || true
  sleep 0.3

  rm -rf "$STAGED" "$BACKUP"
  ditto "$BUNDLE" "$STAGED"
  codesign --verify --deep --strict "$STAGED" >/dev/null

  if [ -e "$INSTALLED" ]; then
    mv "$INSTALLED" "$BACKUP"
  fi
  if ! mv "$STAGED" "$INSTALLED"; then
    [ -e "$BACKUP" ] && mv "$BACKUP" "$INSTALLED"
    echo "error: failed swapping $STAGED into $INSTALLED (rolled back)" >&2
    exit 1
  fi
  rm -rf "$BACKUP"

  mkdir -p "$HOME/.local/bin"
  ln -sfn "$INSTALLED/Contents/MacOS/$EXEC_NAME" "$HOME/.local/bin/$EXEC_NAME"
  echo "==> CLI symlink: $HOME/.local/bin/$EXEC_NAME -> $INSTALLED/Contents/MacOS/$EXEC_NAME"
  echo "==> Installed: $INSTALLED"
fi

if [ "$DO_OPEN" = 1 ]; then
  TARGET="${INSTALLED:-$BUNDLE}"
  echo "==> Launching $TARGET..."
  open "$TARGET"
fi
