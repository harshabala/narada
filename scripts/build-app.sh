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

bash "$ROOT/scripts/make-app-icon.sh"
cp "$ROOT/menubar/Resources/AppIcon.icns" "$RESOURCES/AppIcon.icns"
if [[ -f "$ROOT/menubar/Resources/NaradaKartalIconDark.png" ]]; then
  sips -z 512 512 "$ROOT/menubar/Resources/NaradaKartalIconDark.png" --out "$RESOURCES/NaradaKartalIconDark.png" >/dev/null
elif [[ -f "$ROOT/menubar/Resources/NaradaKartalIconDark-512.png" ]]; then
  cp "$ROOT/menubar/Resources/NaradaKartalIconDark-512.png" "$RESOURCES/NaradaKartalIconDark.png"
fi
if [[ -f "$ROOT/menubar/Resources/NaradaKartalIconLight.png" ]]; then
  sips -z 512 512 "$ROOT/menubar/Resources/NaradaKartalIconLight.png" --out "$RESOURCES/NaradaKartalIconLight.png" >/dev/null
elif [[ -f "$ROOT/menubar/Resources/NaradaKartalIconLight-512.png" ]]; then
  cp "$ROOT/menubar/Resources/NaradaKartalIconLight-512.png" "$RESOURCES/NaradaKartalIconLight.png"
fi
if [[ -f "$ROOT/menubar/Resources/NaradaKartalIcon.png" ]]; then
  sips -z 512 512 "$ROOT/menubar/Resources/NaradaKartalIcon.png" --out "$RESOURCES/NaradaKartalIcon.png" >/dev/null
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
  <key>CFBundleIconName</key>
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
  <string>4</string>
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

# Finder/Dock cache the icon by bundle version + path. Touch and re-register.
touch "$APP_DIR"
if [[ -d /Applications/Narada.app && "$APP_DIR" != "/Applications/Narada.app" ]]; then
  rm -rf /Applications/Narada.app
  ditto "$APP_DIR" /Applications/Narada.app
  touch /Applications/Narada.app
fi
LSREGISTER="/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister"
if [[ -x "$LSREGISTER" ]]; then
  "$LSREGISTER" -f "$APP_DIR" >/dev/null 2>&1 || true
  [[ -d /Applications/Narada.app ]] && "$LSREGISTER" -f /Applications/Narada.app >/dev/null 2>&1 || true
fi

echo "Installed $APP_DIR"
