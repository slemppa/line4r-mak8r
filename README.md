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

## Clauden kanssa (MCP)

Line4rin mukana tulee MCP-palvelin (`mcp-server.js`), jonka kautta Claude voi lukea ja muokata
projekteja, issueita ja dokumentteja. Se käynnistää Line4r-palvelimen tarvittaessa itse.

**Claude Desktop** – avaa *Settings → Developer → Edit Config* (tiedosto
`~/Library/Application Support/Claude/claude_desktop_config.json`) ja lisää:

```json
{
  "mcpServers": {
    "line4r": {
      "command": "/opt/homebrew/bin/node",
      "args": ["/Users/SINUN-KÄYTTÄJÄ/line4r/mcp-server.js"]
    }
  }
}
```

Korvaa polut omillasi: `which node` kertoo Noden polun ja `pwd` Line4r-kansiossa koodin polun.
Käynnistä Claude Desktop uudelleen. Työkaluvalikossa pitäisi nyt näkyä *line4r*.

**Claude Code** – Line4r-kansiossa:

```bash
claude mcp add line4r --scope user -- node "$(pwd)/mcp-server.js"
```

Sitten voit pyytää esimerkiksi: *"Mitä YouTube-projektissa on työn alla?"*, *"Lisää Sisulle issue:
piirrä talviasu, korkea prioriteetti"* tai *"Merkitse YT-3 valmiiksi ja kommentoi linkki videoon"*.

Työkalut: `list_projects`, `list_issues`, `get_issue`, `create_issue`, `update_issue`, `add_comment`,
`delete_issue`, `create_project`, `update_project`, `list_labels`, `create_label`, `list_docs`,
`get_doc`, `save_doc`. Issueihin viitataan tunnuksilla (`YT-12`), ja projekteihin tunnuksella tai nimellä.

Oman koodin tai skriptien käyttöön on suora HTTP-API: katso **[docs/API.md](docs/API.md)**.

## Puhelimella ja muilla laitteilla

1. Macilla: **Asetukset → Puhelin ja muut laitteet → Salli yhteydet muista laitteista**.
2. Skannaa QR-koodi puhelimen kameralla (tai avaa näytetty osoite ja syötä koodi). Kirjautuminen tarvitaan vain kerran laitetta kohden.
3. iPhonella: Safari → **Jaa → Lisää Koti-valikkoon**, niin Line4r aukeaa kuin oma sovellus.

- Kotiverkossa toimii suoraan (sama Wi-Fi). Kodin ulkopuolelta: asenna [Tailscale](https://tailscale.com) Maciin ja puhelimeen – osoite näkyy asetuksissa automaattisesti.
- Data pysyy Macilla; puhelin on vain ikkuna siihen. **Macin pitää olla päällä ja hereillä** (Järjestelmäasetukset → Akku / Energia → estä automaattinen nukkuminen) ja palvelimen käynnissä – suositus: `bash scripts/install-mac-app.sh --autostart`.
- Ensimmäisellä kerralla macOS voi kysyä, sallitaanko Node.js:lle saapuvat yhteydet – valitse *Salli*.
- Mac itse ei tarvitse koodia. Muut laitteet tarvitsevat; kirjautumisyrityksiä rajoitetaan. *Vaihda koodi ja kirjaa kaikki ulos* -linkki mitätöi kaikki laitteet.
- Yhteys on salaamaton HTTP – kotiverkossa ja Tailscalessa (joka salaa liikenteen itse) tämä on ok, mutta älä avaa porttia julkiseen internetiin.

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

Oletuksena palvelin kuuntelee vain osoitteessa `127.0.0.1` eikä näy verkkoon; muut laitteet sallitaan asetuksista (tallentuu tiedostoon `config.json`).

## Kehitys

```bash
npm start   # palvelin
npm run mcp # MCP-palvelin (stdio)
npm test    # API-pikatesti väliaikaisella datalla
```

Rakenne: `server.js` (HTTP + JSON-tallennus + kirjautuminen), `public/` (käyttöliittymä, vanilla JS – ei build-vaihetta), `public/vendor/qrcode.js` ([qrcode-generator](https://github.com/kazuhikoarase/qrcode-generator), MIT).
