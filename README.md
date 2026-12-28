# Paja

Paja on Linear-tyylinen työpöytäsovellus omien projektien hallintaan ja samalla Clauden
projektimuisti. Alueet (esim. SISU, YT) sisältävät projekteja ja issueita. Projekteilla on brief
ja päätöshistoria. Claude lukee ja kirjoittaa samaa dataa MCP-työkalun kautta. Kaikki data
pysyy omalla koneella yhdessä SQLite-tiedostossa: ei pilveä, ei tiliä, ei taustapalvelinta.
Halutessasi voit siirtää Pajan [omalle palvelimellesi](#oma-palvelin), jolloin sama data on käytössä
myös selaimessa, puhelimessa ja Clauden puhelinsovelluksessa.

Paja toimii **Windowsissa, macOS:ssä ja Linuxissa**.

Rakenne:

- `crates/paja-core/` – Rust-ydin: tietokanta, mallit, kyselyt, vanhan datan tuonti, muutosvahti
- `crates/paja-mcp/` – MCP-palvelin (stdio), jonka kautta Claude käyttää Pajaa
- `crates/paja-api/` – sovelluksen komentorajapinta; myös `paja-devserver` selainkehitykseen
- `crates/paja-server/` – valinnainen palvelin: käyttöliittymä selaimeen, MCP ja sovelluksen rajapinta
- `crates/paja-remote/` – sovelluksen yhteys palvelimeen
- `deploy/` – palvelimen Docker-tiedostot, varmuuskopio ja käyttöönotto-ohje
- `desktop/` – Tauri 2 -sovellus: React, TypeScript, Tailwind, Radix, cmdk ja Motion
  (`desktop/src/`) sekä Rust-kuori (`desktop/src-tauri/`)
- `legacy/` – vanha Node-versio (Line4r), ks. alla

## Asennus

Valmiit asennuspaketit rakentuvat GitHub Actionsissa (`.github/workflows/ci.yml`) jokaisesta
`v*`-tagista luonnosjulkaisuksi:

- **Windows:** `Paja_x.y.z_x64-setup.exe` (asentuu käyttäjälle, ei vaadi ylläpitäjää) tai `.msi`
- **macOS:** `Paja_x.y.z_aarch64.dmg` (Apple silicon) tai `_x64.dmg` (Intel)
- **Linux:** `.deb` tai `.AppImage`

Paketteja ei vielä allekirjoiteta. Windows SmartScreen näyttää varoituksen (”Lisätietoja” →
”Suorita silti”). macOS vaatii ensimmäisellä kerralla oikean klikkauksen → Avaa, tai
`xattr -dr com.apple.quarantine /Applications/Paja.app`.

## Oma palvelin

Paja toimii sellaisenaan omalla koneella. Oma palvelin kannattaa, jos haluat käyttää samaa Pajaa
puhelimella, usealla koneella tai Claudessa silloinkin, kun oma koneesi on kiinni.

| | Oma kone | Oma palvelin |
|---|---|---|
| Data | SQLite-tiedosto koneellasi | SQLite-tiedosto palvelimellasi |
| Työpöytäsovellus | kyllä | kyllä |
| Selain ja puhelin | ei | kyllä |
| Claude Code | kyllä | kyllä |
| Claude selaimessa ja puhelimessa | ei | kyllä |
| Ilman verkkoyhteyttä | kyllä | ei |
| Kustannus | ilmainen | palvelimen hinta |

Tarvitset pienen Linux-palvelimen (1 ydin, 1 Gt muistia), oman osoitteen ja Dockerin. Lyhyesti:

```bash
sudo git clone https://github.com/slemppa/line4r-mak8r.git /opt/paja
cd /opt/paja/deploy
sudo cp env.example .env && sudo nano .env      # oma osoite ja aikavyöhyke
sudo mkdir -p secrets data backups
openssl rand -hex 32 | sudo tee secrets/paja_key >/dev/null
sudo chown -R 10001:10001 secrets data backups
sudo chmod 700 secrets data backups && sudo chmod 400 secrets/paja_key
sudo docker compose up -d --build
```

Seuraa ensimmäisellä kerralla koko ohjetta: **[deploy/README.md](deploy/README.md)**. Siinä ovat myös
DNS, palomuuri, nykyisen datan siirto, Clauden kytkentä, varmuuskopiot ja päivitys.

Palvelin on yhdelle käyttäjälle ja sinne pääsee yhdellä avaimella. Se ei ole tiimityökalu.

## Rakenna itse

Vaatimukset:

- Rust (stable, `rustup`), Node.js 22
- **Windows:** Visual Studio Build Tools (”Desktop development with C++”). WebView2 on Windows
  10/11:ssä valmiina.
- **macOS:** Xcode Command Line Tools (`xcode-select --install`)
- **Linux:** `libwebkit2gtk-4.1-dev librsvg2-dev libappindicator3-dev patchelf`

```bash
git clone https://github.com/slemppa/line4r-mak8r.git
cd line4r-mak8r/desktop
npm install
npm run tauri dev      # kehitysversio, kuuma uudelleenlataus
npm run tauri build    # asennuspaketit kansioon target/release/bundle/
```

Kumpikin komento kääntää ensin `paja-mcp`:n ja kopioi sen sovelluksen mukaan (sidecar, ks.
`desktop/scripts/prepare-sidecar.mjs`).

### Käyttöliittymän kehitys selaimessa

Käyttöliittymää voi kehittää tavallisessa selaimessa ilman Tauria. `paja-devserver` tarjoaa saman
rajapinnan HTTP:n yli (vain 127.0.0.1). Vite ohjaa `/api`-kutsut sille:

```bash
PAJA_DB=/tmp/paja-dev.sqlite cargo run -p paja-api --features devserver --bin paja-devserver
cd desktop && npm run dev               # http://localhost:1420
node scripts/seed.mjs                   # valinnainen: esimerkkidataa
```

### Testit

```bash
cargo test                 # ydin, MCP-palvelin, rajapinta ja palvelin
cd desktop && npm run build  # TypeScript-tarkistus ja tuotantobuild
```

## Data

| Alusta | Tietokanta |
|---|---|
| Windows | `%APPDATA%\Paja\paja.sqlite` |
| macOS | `~/Library/Application Support/Paja/paja.sqlite` |
| Linux | `~/.local/share/Paja/paja.sqlite` |

- Ympäristömuuttuja `PAJA_DB` vaihtaa kannan polun (kehitys ja testit).
- Kannan rakenne on sama kuin Swift-versiossa, joten vanha `paja.sqlite` aukeaa sellaisenaan.
- Vanhan Node-version data (`Line4r/data.json` samassa datahakemistossa) tuodaan kerran, kun
  oletuskanta avataan ensimmäisen kerran. Tuonti merkitään kantaan (`meta.legacyImported`), joten
  sitä ei ajeta uudelleen. Alkuperäistä tiedostoa ei muuteta, eikä tuontia tehdä `PAJA_DB`:llä
  avattuihin kantoihin.

Sovellus ja MCP-palvelin käyttävät samaa kantaa. MCP:n tekemät muutokset näkyvät avoimessa
sovelluksessa heti. Clauden muutokset kootaan Inboxiin.

## Claude (MCP)

Sovelluksen sivupalkin **Connect Claude** näyttää valmiit asetukset juuri tälle koneelle.
`paja-mcp` asentuu sovelluksen viereen:

| Alusta | `paja-mcp` |
|---|---|
| Windows | `%LOCALAPPDATA%\Paja\paja-mcp.exe` |
| macOS | `/Applications/Paja.app/Contents/MacOS/paja-mcp` |
| Linux (.deb) | `/usr/bin/paja-mcp` |

Jos Paja on omalla palvelimella, kytke Claude [palvelimen ohjeen](deploy/README.md#5-kytke-laitteet-ja-claude)
mukaan. Alla oleva koskee omalla koneella olevaa Pajaa.

Claude Code:

```bash
claude mcp add --scope user paja -- "<polku paja-mcp:hen>"
claude mcp list   # paja: Connected
```

Claude Desktop: lisää tiedostoon `claude_desktop_config.json` (Windows:
`%APPDATA%\Claude\`, macOS: `~/Library/Application Support/Claude/`) ja käynnistä Claude uudelleen:

```json
{ "mcpServers": { "paja": { "command": "<polku paja-mcp:hen>" } } }
```

Windowsissa kenoviivat kirjoitetaan JSONiin tuplana (`C:\\Users\\…`).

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

Windowsissa ja Linuxissa `⌘` on `Ctrl`.

| Näppäin | Toiminto |
|---|---|
| `⌘K` tai `/` | Komentopaletti: hae issueita ja projekteja, luo, siirry |
| `C` tai `⌘N` | Uusi issue |
| `⇧⌘N` | Uusi projekti |
| `J` / `K` tai nuolet | Liiku issuelistassa |
| `Enter` | Avaa valittu issue |
| `S` | Vaihda tila (numerot 1–6 valitsevat) |
| `P` | Vaihda prioriteetti (numerot 0–4) |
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
Sivu kertoo Windows-, macOS- ja Linux-asennuksesta ja ohjaa lataukset GitHubin julkaisusivulle. Tyylit tulevat Mak8r-brändipaketin `tokens.css`-kopiosta. Kuvakaappaukset (`site/public/img/`) on otettu
keksityllä demodatalla, ei oikeasta kannasta. Julkaisu: `cd site && npx wrangler pages deploy`.
