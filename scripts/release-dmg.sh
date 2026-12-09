#!/bin/bash
# Rakentaa Pajan julkaisuversion ja tekee siitä DMG:n suoraa latausta varten.
#
#   bash scripts/release-dmg.sh            # rakenna, allekirjoita, notarisoi (jos voi) ja tee dist/Paja.dmg
#   bash scripts/release-dmg.sh --no-notarize
#
# Allekirjoitus: käytetään Developer ID Application -identiteettiä, jos avainnipussa on sellainen
# (tai PAJA_SIGN_IDENTITY kertoo sen). Muuten DMG tehdään ad hoc -allekirjoituksella, joka käy vain
# omaan testiin: Gatekeeper estää sen avaamisen muilla koneilla.
#
# Notarisointi: vaatii Developer ID -allekirjoituksen ja notarytoolin keychain-profiilin
# (oletusnimi paja-notary, vaihdettavissa PAJA_NOTARY_PROFILE:lla). Skripti ei koskaan kysy eikä
# tallenna Apple-tunnuksia; profiili luodaan kerran käsin, ks. README "Julkaisu".
#
# Tulos: dist/Paja.dmg (vakionimi, jota sivun latauslinkki käyttää) ja dist/Paja-<versio>.dmg.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
NOTARIZE=1
for arg in "$@"; do
    case "$arg" in
        --no-notarize) NOTARIZE=0 ;;
        *) echo "Tuntematon valitsin: $arg" >&2; exit 2 ;;
    esac
done

PROFILE="${PAJA_NOTARY_PROFILE:-paja-notary}"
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
IDENTITY="${PAJA_SIGN_IDENTITY:-}"
if [[ -z "$IDENTITY" ]]; then
    IDENTITY="$(security find-identity -v -p codesigning 2>/dev/null |
        sed -n 's/.*"\(Developer ID Application: [^"]*\)".*/\1/p' | head -1)"
fi

if [[ -n "$IDENTITY" ]]; then
    echo "==> Allekirjoitus: $IDENTITY"
    # Sisäkkäinen binääri ensin, sitten bundle. Hardened runtime ja aikaleima vaaditaan notarisointiin.
    codesign --force --options runtime --timestamp --sign "$IDENTITY" "$APP/Contents/MacOS/paja-mcp"
    codesign --force --options runtime --timestamp --sign "$IDENTITY" "$APP"
    codesign --verify --strict --deep --verbose=2 "$APP"
else
    echo "==> Developer ID -identiteettiä ei löytynyt: ad hoc -allekirjoitus (vain omaan testiin)."
    codesign --force --deep --sign - "$APP"
fi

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
if [[ -n "$IDENTITY" ]]; then
    codesign --force --timestamp --sign "$IDENTITY" "$DMG"
fi

# --- Notarisointi ----------------------------------------------------------
NOTARIZED=0
if [[ "$NOTARIZE" == 1 && -n "$IDENTITY" ]]; then
    # Profiilin olemassaolo tarkistetaan avainnipusta; mitään ei lähetetä Applelle ilman sitä.
    if security find-generic-password -s "com.apple.gke.notary.tool" -a "com.apple.gke.notary.tool.saved-creds.$PROFILE" >/dev/null 2>&1; then
        echo "==> Notarisointi (profiili $PROFILE)"
        xcrun notarytool submit "$DMG" --keychain-profile "$PROFILE" --wait
        xcrun stapler staple "$DMG"
        xcrun stapler validate "$DMG"
        NOTARIZED=1
    else
        cat >&2 <<EOF
==> Notarisointi ohitettu: keychain-profiilia "$PROFILE" ei ole.
    Luo se kerran (tunnukset menevät vain avainnippuun, eivät tähän repoon):
      xcrun notarytool store-credentials "$PROFILE" --apple-id <Apple ID> --team-id <Team ID>
    notarytool kysyy app-specific passwordin (appleid.apple.com → Sign-In and Security).
EOF
    fi
elif [[ "$NOTARIZE" == 1 ]]; then
    echo "==> Notarisointi ohitettu: vaatii Developer ID -allekirjoituksen." >&2
fi

cp "$DMG" "$DIST/Paja.dmg"
SIZE="$(du -h "$DMG" | cut -f1)"
BYTES="$(stat -f %z "$DMG")"
echo
echo "Valmis: $DIST/Paja.dmg ($SIZE, $BYTES tavua)"
echo "  allekirjoitus: ${IDENTITY:-ad hoc}"
echo "  notarisoitu:   $([[ $NOTARIZED == 1 ]] && echo kyllä || echo ei)"
if (( BYTES > 25 * 1024 * 1024 )); then
    echo "VAROITUS: yli 25 MiB, Cloudflare Pages ei ota tiedostoa vastaan." >&2
fi
if [[ -z "$IDENTITY" || $NOTARIZED == 0 ]]; then
    echo "Tätä DMG:tä ei pidä julkaista: Gatekeeper estää sen muilla koneilla." >&2
fi
