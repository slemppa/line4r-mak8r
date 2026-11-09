#!/bin/bash
# Rakentaa Paja.app:n ja MCP-työkalun ja asentaa ne kansioon ~/Applications.
#
#   bash scripts/build-native.sh               # rakenna ja asenna ~/Applications/Paja.app
#   bash scripts/build-native.sh --no-install  # vain rakenna (App/build/…/Paja.app)
#
# MCP-binääri kopioidaan nimellä Paja.app/Contents/MacOS/paja-mcp.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
INSTALL=1
for arg in "$@"; do
    case "$arg" in
        --no-install) INSTALL=0 ;;
        *) echo "Tuntematon valitsin: $arg" >&2; exit 2 ;;
    esac
done

KIT="$ROOT/Line4rKit"
DERIVED="$ROOT/App/build"
APP="$DERIVED/Build/Products/Release/Paja.app"
LOG="$DERIVED/xcodebuild.log"
DEST="$HOME/Applications/Paja.app"

echo "==> swift build (MCP)"
MCP_BIN=""
if swift build -c release --package-path "$KIT"; then
    BIN_DIR="$(swift build -c release --package-path "$KIT" --show-bin-path)"
    # Paketin tuote on vielä line4r-mcp; uudelleennimeämisen jälkeen paja-mcp.
    for name in paja-mcp line4r-mcp; do
        if [[ -x "$BIN_DIR/$name" ]]; then MCP_BIN="$BIN_DIR/$name"; break; fi
    done
else
    echo "VAROITUS: Swift-paketin rakentaminen epäonnistui, sovellus rakennetaan ilman MCP-binääriä." >&2
fi

echo "==> xcodegen"
(cd "$ROOT/App" && xcodegen generate --quiet)

echo "==> xcodebuild"
mkdir -p "$DERIVED"
if ! xcodebuild -project "$ROOT/App/Paja.xcodeproj" -scheme Paja -configuration Release \
        -derivedDataPath "$DERIVED" build >"$LOG" 2>&1; then
    grep -E "error:|\*\* BUILD" "$LOG" || tail -40 "$LOG"
    echo "Koko loki: $LOG" >&2
    exit 1
fi
grep -E "\.swift:[0-9]+:[0-9]+: warning:" "$LOG" | sort -u || true
grep -E "\*\* BUILD" "$LOG"

if [[ -n "$MCP_BIN" ]]; then
    cp "$MCP_BIN" "$APP/Contents/MacOS/paja-mcp"
    echo "MCP kopioitu: $APP/Contents/MacOS/paja-mcp"
else
    echo "VAROITUS: MCP-binääriä ei löytynyt, kopiointi ohitetaan." >&2
fi
# Ad hoc -allekirjoitus uudelleen, koska paketin sisältö muuttui.
codesign --force --deep --sign - "$APP" >/dev/null 2>&1

if [[ "$INSTALL" == 0 ]]; then
    echo "Rakennettu: $APP"
    exit 0
fi

mkdir -p "$HOME/Applications"
if [[ -d "$DEST" ]]; then
    BUNDLE_ID="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$DEST/Contents/Info.plist" 2>/dev/null || true)"
    if [[ "$BUNDLE_ID" != "com.paja.app" ]]; then
        # Joku muu sovellus samalla nimellä: talteen, ei poisteta.
        BACKUP="$DEST.bak.$(date +%Y%m%d%H%M%S)"
        echo "Olemassa oleva $DEST ($BUNDLE_ID) siirretään: $BACKUP"
        mv "$DEST" "$BACKUP"
    else
        rm -rf "$DEST"
    fi
fi
ditto "$APP" "$DEST"
echo "Asennettu: $DEST"
