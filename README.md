# Paja

Paja on Linear-tyylinen natiivi Mac-sovellus omien projektien hallintaan ja samalla Clauden
projektimuisti. Alueet (esim. SISU, YT) sisältävät projekteja ja issueita, projekteilla on brief
ja päätöshistoria, ja Claude lukee ja kirjoittaa samaa dataa MCP-työkalun kautta. Kaikki data
pysyy omalla koneella yhdessä SQLite-tiedostossa: ei pilveä, ei tiliä, ei taustapalvelinta.

Rakenne:

- `App/` – SwiftUI-sovellus (Paja.app), projektitiedosto generoidaan XcodeGenillä (`App/project.yml`)
- `PajaKit/` – Swift-paketti: `PajaCore` (tietokanta, mallit, kyselyt, vanhan datan tuonti) ja
  `paja-mcp` (MCP-palvelin stdio-yhteydellä)
- `scripts/build-native.sh` – rakentaa sovelluksen ja MCP-binäärin
- `legacy/` – vanha Node-versio (Line4r), ks. alla

## Rakenna itse

Pajaa ei jaeta valmiina sovelluksena: jokainen rakentaa sen itse lähdekoodista. Apple-tiliä ei
tarvita, koska sovellus allekirjoitetaan oletuksena ad hoc omalle koneelle.

Vaatimukset:

- macOS 26 tai uudempi (Apple silicon tai Intel)
- Xcode 26 tai uudempi (Swift 6.2), komentorivityökaluineen. Kerran: `sudo xcodebuild -license accept`
- XcodeGen: `brew install xcodegen`

Rakennus ja asennus:

```bash
git clone https://github.com/slemppa/line4r-mak8r.git
cd line4r-mak8r
bash scripts/build-native.sh               # rakenna ja asenna ~/Applications/Paja.app
bash scripts/build-native.sh --no-install  # vain rakenna (App/build/Build/Products/Release/Paja.app)
```

Skripti rakentaa `paja-mcp`:n release-tilassa, generoi Xcode-projektin (`App/project.yml` →
`App/Paja.xcodeproj`, ei versionhallinnassa), rakentaa sovelluksen, kopioi MCP-binäärin polkuun
`Paja.app/Contents/MacOS/paja-mcp` ja allekirjoittaa paketin. Jos `~/Applications/Paja.app` on jonkin
muun sovelluksen paketti, se siirretään talteen `.bak`-päätteellä eikä sitä poisteta.

Allekirjoitus:

- **Ad hoc (oletus).** Toimii vain koneella, jolla sovellus rakennettiin. Itse rakennettua sovellusta
  Gatekeeper ei estä.
- **Oma Apple Development -identiteetti** (ilmainen Apple-tili riittää: Xcode → Settings → Accounts →
  Manage Certificates → + → Apple Development). Allekirjoitus pysyy samana rakennuskerrasta toiseen:

  ```bash
  security find-identity -v -p codesigning   # katso identiteetin nimi
  PAJA_SIGN_IDENTITY="Apple Development: Nimi (TEAMID)" bash scripts/build-native.sh
  ```

Kehitys Xcodessa: `cd App && xcodegen generate && open Paja.xcodeproj`.

Testit:

```bash
cd PajaKit && swift test
```

Paikallinen DMG (esim. toiselle omalle koneelle): `bash scripts/release-dmg.sh` tekee tiedoston
`dist/Paja.dmg`. Ad hoc -allekirjoitettu DMG avautuu toisella koneella vasta, kun sovelluksen
karanteeni poistetaan (`xattr -dr com.apple.quarantine /Applications/Paja.app`), joten sitä ei ole
tarkoitettu jakeluun.

## Data

- Tietokanta: `~/Library/Application Support/Paja/paja.sqlite`
- Ympäristömuuttuja `PAJA_DB` vaihtaa kannan polun (kehitys ja testit).
- Vanhan Node-version data (`~/Library/Application Support/Line4r/data.json`) tuodaan kerran,
  kun oletuskanta avataan ensimmäisen kerran. Tuonti merkitään kantaan (`meta.legacyImported`),
  joten sitä ei ajeta uudelleen. Alkuperäistä tiedostoa ei muuteta, eikä tuontia tehdä
  `PAJA_DB`:llä avattuihin kantoihin.

Sovellus ja MCP-palvelin käyttävät samaa kantaa. MCP:n tekemät muutokset näkyvät avoimessa
sovelluksessa heti.

## Claude (MCP)

```bash
claude mcp add paja --scope user -- ~/Applications/Paja.app/Contents/MacOS/paja-mcp
claude mcp list   # paja: Connected
```

Issueihin viitataan tunnisteilla (`SISU-12`), alueisiin avaimella ja projekteihin nimellä tai id:llä.
Listat ovat tiiviitä; yksityiskohdat haetaan `get_issue`- ja `get_project`-työkaluilla.

Työkalut:

| Työkalu | Mitä tekee |
|---|---|
| `list_areas`, `get_area_overview` | Alueet ja alueen tilannekuva (käynnissä olevat projektit, aktiiviset issuet, viimeisimmät päätökset) |
| `create_area`, `update_area` | Alueen luonti ja muokkaus |
| `list_projects`, `get_project` | Projektit tiiviisti; yhden projektin brief, issuet ja päätökset |
| `create_project`, `update_project`, `save_brief` | Projektin luonti, kenttien päivitys, briefin korvaus markdownilla |
| `list_issues`, `get_issue` | Issuet tiiviisti; yhden issuen kaikki tiedot |
| `create_issue`, `update_issue`, `archive_issue` | Issuen luonti, päivitys ja arkistointi (poisto on arkistointi) |
| `add_comment` | Kommentti issueen tai projektiin; laji `note`, `decision` tai `progress` |
| `list_labels`, `create_label` | Labelit |
| `list_cycles`, `create_cycle` | Cyclet (esim. Build A, Build B, Cooldown) |
| `search` | Tekstihaku issueista ja projekteista |

## Pikanäppäimet

| Näppäin | Toiminto |
|---|---|
| `⌘K` | Hae ja siirry (numerot `1`–`9` valitsevat rivin, kun hakukenttä on tyhjä) |
| `C` tai `⌘N` | Uusi issue |
| `⇧⌘N` | Uusi projekti |
| `J` / `K` | Liiku issuelistassa |
| `Enter` | Avaa valittu issue |
| `S` | Vaihda tila |
| `P` | Vaihda prioriteetti |
| `Esc` tai `⌘[` | Takaisin |
| `⌘Enter` | Tallenna tai lähetä (uusi issue, muokkaus, kommentti) |

Yksikirjaimiset näppäimet toimivat vain, kun tekstikenttä ei ole aktiivinen.

## legacy/

`legacy/` sisältää vanhan Node-version (Line4r): HTTP-palvelin (`server.js`), selainkäyttöliittymä
(`public/`), Node-pohjainen MCP-palvelin (`mcp-server.js`), Mac-käynnistimen asennusskripti
(`scripts/install-mac-app.sh`), pikatesti (`scripts/smoke-test.js`) ja HTTP-API:n kuvaus
(`docs/API.md`). Se on säilytetty viitteeksi ja tuonnin lähdemuodon dokumentaatioksi; sitä ei
enää käytetä eikä kehitetä. Tarvittaessa sen voi ajaa kansiossa `legacy/` komennolla `npm start`.

## Tuotesivu (site/)

`site/` on staattinen tuotesivu osoitteeseen paja.mak8r.fi (Cloudflare Pages, ks. `site/wrangler.toml`).
Tyylit tulevat Mak8r-brändipaketin `tokens.css`-kopiosta. Kuvakaappaukset (`site/public/img/`) on otettu
keksityllä demodatalla, ei oikeasta kannasta. Julkaisu: `cd site && npx wrangler pages deploy`.
