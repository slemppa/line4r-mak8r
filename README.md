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
npm test    # API-pikatesti väliaikaisella datalla
```

Rakenne: `server.js` (HTTP + JSON-tallennus + kirjautuminen), `public/` (käyttöliittymä, vanilla JS – ei build-vaihetta), `public/vendor/qrcode.js` ([qrcode-generator](https://github.com/kazuhikoarase/qrcode-generator), MIT).
