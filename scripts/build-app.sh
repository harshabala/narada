#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
APP_DIR="${NARADA_APP_DIR:-$HOME/Applications/Narada.app}"
CONTENTS="$APP_DIR/Contents"
MACOS="$CONTENTS/MacOS"
RESOURCES="$CONTENTS/Resources"

echo "Building Narada (release)…"

# Collect candidate SDKs (explicit SDKROOT, default xcrun SDK, and system SDK installations)
CANDIDATES=()
if [[ -n "${SDKROOT:-}" ]]; then
  CANDIDATES+=("$SDKROOT")
fi

DEFAULT_SDK=$(xcrun --show-sdk-path 2>/dev/null || echo "")
if [[ -n "$DEFAULT_SDK" ]]; then
  CANDIDATES+=("$DEFAULT_SDK")
fi

for sdk_dir in /Library/Developer/CommandLineTools/SDKs/MacOSX*.sdk /Applications/Xcode*.app/Contents/Developer/Platforms/MacOSX.platform/Developer/SDKs/MacOSX*.sdk; do
  if [[ -d "$sdk_dir" ]]; then
    REAL_SDK=$(cd "$sdk_dir" && pwd -P)
    CANDIDATES+=("$REAL_SDK")
  fi
done

# Deduplicate
UNIQUE_CANDIDATES=()
for c in "${CANDIDATES[@]}"; do
  if [[ ! " ${UNIQUE_CANDIDATES[*]} " =~ " ${c} " ]]; then
    UNIQUE_CANDIDATES+=("$c")
  fi
done

CHOSEN_SDK=""
BUILD_OK=false

for sdk in "${UNIQUE_CANDIDATES[@]}"; do
  echo "Attempting build with SDK: $sdk"
  if swift build -c release --package-path "$ROOT/menubar" --sdk "$sdk" 2>/dev/null; then
    CHOSEN_SDK="$sdk"
    BUILD_OK=true
    echo "✓ Build succeeded using SDK: $CHOSEN_SDK"
    break
  else
    echo "  Notice: Build failed with $sdk; trying next candidate…"
  fi
done

if [[ "$BUILD_OK" != "true" ]]; then
  echo "error: All candidate SDKs failed to build menubar package." >&2
  # Re-run once without suppression to print full compiler diagnostic
  swift build -c release --package-path "$ROOT/menubar"
  exit 1
fi

BIN="$(swift build -c release --package-path "$ROOT/menubar" --sdk "$CHOSEN_SDK" --show-bin-path)/Narada"

if [[ ! -x "$BIN" ]]; then
  echo "error: expected binary at $BIN" >&2
  exit 1
fi

mkdir -p "$MACOS" "$RESOURCES"

if [[ -f "$ROOT/menubar/Resources/AppIcon.icns" ]]; then
  cp "$ROOT/menubar/Resources/AppIcon.icns" "$RESOURCES/AppIcon.icns"
fi

cat > "$CONTENTS/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleDevelopmentRegion</key>
  <string>en</string>
  <key>CFBundleExecutable</key>
  <string>Narada</string>
  <key>CFBundleIconFile</key>
  <string>AppIcon</string>
  <key>CFBundleIdentifier</key>
  <string>com.harshabalakrishnan.Narada</string>
  <key>CFBundleInfoDictionaryVersion</key>
  <string>6.0</string>
  <key>CFBundleName</key>
  <string>Narada</string>
  <key>CFBundleDisplayName</key>
  <string>Narada</string>
  <key>CFBundlePackageType</key>
  <string>APPL</string>
  <key>CFBundleShortVersionString</key>
  <string>1.1.0</string>
  <key>CFBundleVersion</key>
  <string>2</string>
  <key>LSMinimumSystemVersion</key>
  <string>14.0</string>
  <key>LSUIElement</key>
  <true/>
  <key>NSHighResolutionCapable</key>
  <true/>
  <key>NSSupportsAutomaticTermination</key>
  <false/>
  <key>NSUserNotificationUsageDescription</key>
  <string>Narada notifies you when a project is blocked or a handoff goes stale.</string>
  <key>NSUserNotificationsUsageDescription</key>
  <string>Narada notifies you when a project is blocked or a handoff goes stale.</string>
  <key>CFBundleURLTypes</key>
  <array>
    <dict>
      <key>CFBundleURLName</key>
      <string>com.harshabalakrishnan.Narada</string>
      <key>CFBundleURLSchemes</key>
      <array>
        <string>narada</string>
      </array>
    </dict>
  </array>
</dict>
</plist>
PLIST

printf 'APPL????' > "$CONTENTS/PkgInfo"
cp "$BIN" "$MACOS/Narada"
chmod +x "$MACOS/Narada"

if command -v codesign >/dev/null 2>&1; then
  codesign --force --deep --sign - "$APP_DIR" >/dev/null 2>&1 || true
fi

echo "Installed $APP_DIR"
