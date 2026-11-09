#!/usr/bin/env bash
# Rakentaa ~/Applications/Line4r.app -sovelluksen, joka käynnistää paikallisen
# palvelimen taustalle ja avaa Line4rin omaan ikkunaansa.
#
#   bash scripts/install-mac-app.sh            # asenna sovellus
#   bash scripts/install-mac-app.sh --autostart # + käynnistä palvelin kirjautuessa
#   bash scripts/install-mac-app.sh --uninstall
set -euo pipefail

REPO="$(cd "$(dirname "$0")/.." && pwd)"
APP_DIR="$HOME/Applications/Line4r.app"
AGENT="$HOME/Library/LaunchAgents/com.line4r.server.plist"
PORT="${LINE4R_PORT:-4747}"

if [[ "$(uname)" != "Darwin" ]]; then
  echo "Tämä skripti on tarkoitettu macOS:lle." >&2
  exit 1
fi

if [[ "${1:-}" == "--uninstall" ]]; then
  launchctl unload "$AGENT" 2>/dev/null || true
  rm -f "$AGENT"
  rm -rf "$APP_DIR"
  echo "Line4r.app poistettu. Data säilyy: ~/Library/Application Support/Line4r"
  exit 0
fi

NODE="$(command -v node || true)"
for c in /opt/homebrew/bin/node /usr/local/bin/node; do
  [[ -z "$NODE" && -x "$c" ]] && NODE="$c"
done
if [[ -z "$NODE" ]]; then
  echo "Node.js puuttuu. Asenna se: brew install node  (tai https://nodejs.org)" >&2
  exit 1
fi
echo "Node: $NODE ($("$NODE" --version))"

mkdir -p "$APP_DIR/Contents/MacOS" "$APP_DIR/Contents/Resources"

cat > "$APP_DIR/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleName</key><string>Line4r</string>
  <key>CFBundleDisplayName</key><string>Line4r</string>
  <key>CFBundleIdentifier</key><string>com.line4r.app</string>
  <key>CFBundleVersion</key><string>1.0.0</string>
  <key>CFBundleShortVersionString</key><string>1.0.0</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleExecutable</key><string>Line4r</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>LSMinimumSystemVersion</key><string>11.0</string>
  <key>LSUIElement</key><false/>
</dict>
</plist>
PLIST

cat > "$APP_DIR/Contents/MacOS/Line4r" <<LAUNCHER
#!/bin/bash
# Line4r-käynnistin (generoitu: scripts/install-mac-app.sh)
REPO="$REPO"
NODE="$NODE"
PORT="$PORT"
URL="http://localhost:\$PORT"
LOG="\$HOME/Library/Logs/Line4r.log"

if ! curl -fs "\$URL/api/health" >/dev/null 2>&1; then
  LINE4R_PORT="\$PORT" nohup "\$NODE" "\$REPO/server.js" >>"\$LOG" 2>&1 &
  for _ in \$(seq 1 50); do
    curl -fs "\$URL/api/health" >/dev/null 2>&1 && break
    sleep 0.1
  done
fi

# Avaa omaan ikkunaansa Chromium-pohjaisella selaimella, jos sellainen löytyy
for B in "Google Chrome" "Brave Browser" "Microsoft Edge" "Arc" "Chromium"; do
  if [ -d "/Applications/\$B.app" ]; then
    open -na "\$B" --args --app="\$URL"
    exit 0
  fi
done
open "\$URL"
LAUNCHER
chmod +x "$APP_DIR/Contents/MacOS/Line4r"

# Ikoni: PNG -> .icns (sips + iconutil kuuluvat macOS:ään)
ICONSET="$(mktemp -d)/AppIcon.iconset"
mkdir -p "$ICONSET"
SRC="$REPO/public/icon-1024.png"
for s in 16 32 128 256 512; do
  sips -z $s $s "$SRC" --out "$ICONSET/icon_${s}x${s}.png" >/dev/null
  sips -z $((s*2)) $((s*2)) "$SRC" --out "$ICONSET/icon_${s}x${s}@2x.png" >/dev/null
done
iconutil -c icns "$ICONSET" -o "$APP_DIR/Contents/Resources/AppIcon.icns"
touch "$APP_DIR"

if [[ "${1:-}" == "--autostart" ]]; then
  mkdir -p "$(dirname "$AGENT")"
  cat > "$AGENT" <<AG
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>Label</key><string>com.line4r.server</string>
  <key>ProgramArguments</key><array><string>$NODE</string><string>$REPO/server.js</string></array>
  <key>EnvironmentVariables</key><dict><key>LINE4R_PORT</key><string>$PORT</string></dict>
  <key>RunAtLoad</key><true/>
  <key>KeepAlive</key><true/>
  <key>StandardOutPath</key><string>$HOME/Library/Logs/Line4r.log</string>
  <key>StandardErrorPath</key><string>$HOME/Library/Logs/Line4r.log</string>
</dict>
</plist>
AG
  launchctl unload "$AGENT" 2>/dev/null || true
  launchctl load "$AGENT"
  echo "Palvelin käynnistyy nyt automaattisesti kirjautuessa."
fi

echo
echo "✅ Asennettu: $APP_DIR"
echo "   Avaa Spotlightilla (⌘-välilyönti → Line4r) ja raahaa Dockiin."
echo "   Data: ~/Library/Application Support/Line4r/data.json"
