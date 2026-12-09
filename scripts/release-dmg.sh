#!/bin/bash
# Rakentaa Pajan release-version ja pakkaa sen DMG:ksi paikalliseen käyttöön (esim. toiselle omalle
# koneelle). Pajaa ei jaeta valmiina sovelluksena, joten DMG:tä ei allekirjoiteta Developer ID:llä
# eikä notarisoida.
#
#   bash scripts/release-dmg.sh
#
# Allekirjoitus: ad hoc, tai PAJA_SIGN_IDENTITY (esim. oma Apple Development -identiteetti).
# Tulos: dist/Paja.dmg ja dist/Paja-<versio>.dmg (dist/ ei ole versionhallinnassa).
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
for arg in "$@"; do
    echo "Tuntematon valitsin: $arg" >&2; exit 2
done

DIST="$ROOT/dist"
APP_SRC="$ROOT/App/build/Build/Products/Release/Paja.app"

bash "$ROOT/scripts/build-native.sh" --no-install

VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$APP_SRC/Contents/Info.plist")"
BUILD="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' "$APP_SRC/Contents/Info.plist")"
echo "==> Paja $VERSION ($BUILD)"

STAGE="$(mktemp -d)"
trap 'rm -rf "$STAGE"' EXIT
ditto "$APP_SRC" "$STAGE/Paja.app"
APP="$STAGE/Paja.app"

# Sovellus on universal (arm64 + x86_64), mutta build-native.sh kääntää MCP:n vain koneen
# arkkitehtuurille. Julkaisuun MCP:kin universaalina, jotta se toimii myös Intel-Maceilla.
echo "==> swift build (MCP, universal)"
swift build -c release --package-path "$ROOT/PajaKit" --arch arm64 --arch x86_64 --product paja-mcp
MCP_UNIVERSAL="$(swift build -c release --package-path "$ROOT/PajaKit" --arch arm64 --arch x86_64 --show-bin-path)/paja-mcp"
cp "$MCP_UNIVERSAL" "$APP/Contents/MacOS/paja-mcp"
lipo -archs "$APP/Contents/MacOS/Paja" "$APP/Contents/MacOS/paja-mcp" 2>/dev/null ||
    for f in Paja paja-mcp; do echo "  $f: $(lipo -archs "$APP/Contents/MacOS/$f")"; done

# --- Allekirjoitus ---------------------------------------------------------
IDENTITY="${PAJA_SIGN_IDENTITY:--}"
echo "==> Allekirjoitus: $([[ $IDENTITY == - ]] && echo 'ad hoc' || echo "$IDENTITY")"
codesign --force --sign "$IDENTITY" "$APP/Contents/MacOS/paja-mcp"
codesign --force --sign "$IDENTITY" "$APP"
codesign --verify --strict --deep "$APP"

# --- DMG -------------------------------------------------------------------
mkdir -p "$DIST"
DMG="$DIST/Paja-$VERSION.dmg"
SRC="$STAGE/dmg"
mkdir "$SRC"
mv "$APP" "$SRC/Paja.app"
ln -s /Applications "$SRC/Applications"
rm -f "$DMG"
echo "==> DMG"
# APFS säilyttää tiedostonimien Unicode-muodon (HFS+ muuttaa esim. LÄHDE.txt:n NFD:ksi ja rikkoo sinetin).
hdiutil create -quiet -volname "Paja" -srcfolder "$SRC" -fs APFS -format UDZO -ov "$DMG"

cp "$DMG" "$DIST/Paja.dmg"
SIZE="$(du -h "$DMG" | cut -f1)"
BYTES="$(stat -f %z "$DMG")"
echo
echo "Valmis: $DIST/Paja.dmg ($SIZE, $BYTES tavua)"
echo "  allekirjoitus: $([[ $IDENTITY == - ]] && echo 'ad hoc' || echo "$IDENTITY")"
echo "Toisella koneella: kopioi Paja.app kansioon Applications ja aja"
echo "  xattr -dr com.apple.quarantine /Applications/Paja.app"
