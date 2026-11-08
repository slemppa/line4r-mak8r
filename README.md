# Line4r

Paikallinen, Linear-tyylinen projektien ja issuiden hallinta Macille.
Kaikki data pysyy omalla koneella – ei pilveä, ei tiliä, ei riippuvuuksia (pelkkä Node.js).

Valmiina projektit: **Ihmi**, **Arkimatka**, **Sisu the Hedgehog** ja **YouTube** – lisää omia sivupalkin `+`-napista.

## Asennus Macille

```bash
# 1. Node.js (jos ei vielä ole)
brew install node

# 2. Hae koodi
git clone https://github.com/slemppa/line4r-mak8r.git ~/line4r
cd ~/line4r

# 3. Tee siitä Mac-sovellus (~/Applications/Line4r.app)
npm run install-app
#   tai: bash scripts/install-mac-app.sh --autostart   (palvelin käynnistyy kirjautuessa)
```

Avaa sen jälkeen **Line4r** Spotlightista (⌘-välilyönti) ja raahaa ikoni Dockiin.
Sovellus käynnistää palvelimen taustalle ja avaa Line4rin omaan ikkunaansa
(Chrome/Brave/Edge/Arc app-tilassa, muuten oletusselaimeen – Safarissa voi käyttää *Arkisto → Lisää Dockiin*).

Ilman asennusta: `npm start` ja avaa http://localhost:4747

Poisto: `bash scripts/install-mac-app.sh --uninstall` (data säilyy).

## Ominaisuudet

- **Issuet**: tila (Backlog → Tehtävä → Työn alla → Tarkistuksessa → Valmis / Peruttu), prioriteetti, tunnisteet, eräpäivä, arvio, alaissuet, kommentit ja muutoshistoria
- **Tunnisteet** muotoa `YT-12`, `SISU-3` projektin tunnuksen mukaan
- **Lista- ja taulunäkymä** – taulussa kortteja raahataan tilasta toiseen
- **Näkymät**: Kaikki issuet, Aktiiviset, Backlog ja projektikohtaiset
- **Projektit**: yleiskatsaus edistymispalkilla, kuvaus, tila ja tavoitepäivä
- **Dokumentit** projekteittain (markdown) – muistiinpanot, käsikirjoitukset, suunnitelmat
- **Komentopaletti** `⌘K`: hae issueita, dokumentteja ja projekteja, suorita toimintoja
- Suodatus tekstillä, prioriteetilla, tunnisteella ja projektilla; järjestys manuaalinen / prioriteetti / päivitetty / luotu / eräpäivä
- Markdown kuvauksissa ja kommenteissa, klikattavat tehtävälistat `- [ ]`
- Tumma ja vaalea teema

## Pikanäppäimet

| Näppäin | Toiminto |
|---|---|
| `C` | Uusi issue |
| `⌘K` | Komentopaletti |
| `/` | Suodata näkymää |
| `J` / `K` (tai nuolet) | Liiku listassa |
| `Enter` | Avaa issue |
| `S` / `P` / `L` | Tila / prioriteetti / tunnisteet |
| `1`–`6` | Aseta tila suoraan |
| `V` | Lista ↔ taulu |
| `G` sitten `A` / `I` / `B` / `P` | Kaikki / Aktiiviset / Backlog / Projektit |
| `⌫` | Poista issue |
| `⌘Enter` | Tallenna / lähetä (uusi issue, kommentti) |
| `Esc` | Sulje |

## Data ja varmuuskopiot

- Data: `~/Library/Application Support/Line4r/data.json`
- Automaattinen päivittäinen varmuuskopio: `…/Line4r/backups/` (30 viimeisintä)
- Vienti/tuonti JSON-tiedostona: **Asetukset** (sivupalkin alalaita)
- Loki: `~/Library/Logs/Line4r.log`

Ympäristömuuttujat: `LINE4R_PORT` (oletus 4747), `LINE4R_DATA_DIR`.

Palvelin kuuntelee vain osoitteessa `127.0.0.1`, joten se ei näy verkkoon.

## Kehitys

```bash
npm start   # palvelin
npm test    # API-pikatesti väliaikaisella datalla
```

Rakenne: `server.js` (HTTP + JSON-tallennus), `public/` (käyttöliittymä, vanilla JS – ei build-vaihetta).
