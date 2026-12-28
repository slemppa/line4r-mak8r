# Pajan palvelin

Yksi yhteinen Paja omalla palvelimella: selain, puhelin, työpöytäsovellus ja Claude käyttävät samaa
dataa. Caddy hoitaa HTTPS:n ja `paja-server` kaiken muun. Yksi käyttäjä, yksi avain.

Ohjeessa `paja.example.com` on oma osoitteesi. Komennot ajetaan palvelimella, ellei toisin sanota.

## 1. Palvelin

- UpCloudissa pieni Ubuntu 24.04 -palvelin. Käännös (palvelin ja käyttöliittymä) vaatii noin 2 Gt muistia. Jos muistia on
  1 Gt, lisää sivutustiedosto ennen kohtaa 4:
  `sudo fallocate -l 3G /swap && sudo chmod 600 /swap && sudo mkswap /swap && sudo swapon /swap`
- SSH kulkee Tailscalen kautta: asenna Tailscale palvelimelle ja varmista, että
  `ssh KÄYTTÄJÄ@TAILSCALE-NIMI` toimii, **ennen kuin** suljet julkisen portin 22.
- UpCloudin palomuuri: sisään sallitaan julkisesta verkosta vain TCP 443, ulospäin kaikki.
  Dockerin avaamat portit ohittavat Ubuntun `ufw`:n, joten käytä UpCloudin palomuuria. Claude
  tulee Anthropicin osoitteista, joten porttia 443 ei voi rajata vain omaan osoitteeseen.
  Caddy hakee varmenteen portista 443, eikä porttia 80 tarvita.
- DNS: osoitteelle A-tietue (ja AAAA, jos palvelimella on IPv6) palvelimen IP-osoitteeseen.
- Docker: <https://docs.docker.com/engine/install/ubuntu/>

### Muut käyttäjät samalla palvelimella

Paja pyörii kontissa omalla käyttäjällään (uid 10001). Tietokanta, avain ja varmuuskopiot ovat
kansioissa, jotka vain tämä käyttäjä ja root voivat avata. Jos palvelimelle tulee muita palveluja
(esim. Claude Code), anna niille oma käyttäjä, joka

- **ei kuulu ryhmään `docker`** (Docker-oikeus vastaa root-oikeutta) eikä `sudo`-ryhmään
- ei ole uid 10001: `getent passwd 10001` ei saa palauttaa mitään.

Tällainen käyttäjä pääsee Pajaan vain osoitteen `https://paja.example.com/mcp` kautta. Kohta 6
näyttää, miten eron voi tarkistaa.

Huomaa: MCP-yhteys tarvitsee avaimen, joten Claude Coden käyttäjällä on se omissa asetuksissaan.
Avaimia on yksi, joten se avaa myös sovelluksen rajapinnan (`/api`). Tiedostoihin sillä ei pääse.

## 2. Koodi ja asetukset

```bash
sudo git clone https://github.com/slemppa/line4r-mak8r.git /opt/paja
cd /opt/paja/deploy
sudo cp env.example .env && sudo nano .env          # oma osoite

sudo mkdir -p secrets data backups
openssl rand -hex 32 | sudo tee secrets/paja_key >/dev/null
sudo chown -R 10001:10001 secrets data backups      # kontin käyttäjä
sudo chmod 700 secrets data backups && sudo chmod 400 secrets/paja_key
```

Avaimen saa näkyviin komennolla `sudo cat secrets/paja_key`. Tallenna se salasanojen
hallintaan. Kuka tahansa, jolla on avain, voi lukea ja muuttaa kaikkea Pajassa.

## 3. Nykyisen datan siirto (ennen ensimmäistä käynnistystä)

Ohita tämä, jos aloitat tyhjästä. Siirto on kertaluonteinen: data ei synkronoidu myöhemmin.

**Omalla Macilla**, Paja suljettuna. Käytä `.backup`-komentoa: pelkkä tiedoston kopiointi voi
jättää viimeisimmät muutokset pois.

```bash
sqlite3 "$HOME/Library/Application Support/Paja/paja.sqlite" ".backup '$HOME/paja-siirto.sqlite'"
sqlite3 ~/paja-siirto.sqlite "PRAGMA journal_mode=DELETE; PRAGMA integrity_check;"   # delete, ok
chmod 600 ~/paja-siirto.sqlite
scp -p ~/paja-siirto.sqlite KÄYTTÄJÄ@TAILSCALE-NIMI:
rm ~/paja-siirto.sqlite
```

**Palvelimella:**

```bash
cd /opt/paja/deploy
sudo install -o 10001 -g 10001 -m 600 ~/paja-siirto.sqlite data/paja.sqlite
rm ~/paja-siirto.sqlite
```

## 4. Käynnistys

```bash
cd /opt/paja/deploy
sudo docker compose up -d --build
curl https://paja.example.com/health                                      # {"ok":true}
curl -s -o /dev/null -w '%{http_code}\n' https://paja.example.com/api/revision   # 401
curl -s -o /dev/null -w '%{http_code}\n' https://paja.example.com/               # 200
```

Jos jokin ei toimi: `sudo docker compose logs paja caddy`.

## 5. Kytke käyttäjät

- **Selain:** avaa `https://paja.example.com` ja liitä avain. Anna salasanojen hallinnan tallentaa se,
  niin seuraava kirjautuminen käy yhdellä painalluksella. Kirjautuminen kestää 30 päivää ja
  **Sign out** on sivupalkin alareunassa. Kirjoita osoite ensimmäisellä kerralla `https://`-alkuisena:
  portti 80 on kiinni, joten `http://` ei vastaa.
- **Puhelimen kotinäyttö:** avaa sama osoite. iPhonella Safarissa **Jaa → Lisää Koti-valikkoon**,
  Androidilla Chromessa **⋮ → Lisää aloitusnäytölle**. iPhonella kotinäytön Paja ei jaa
  kirjautumista Safarin kanssa, joten siihen kirjaudutaan kerran erikseen. Verkkoyhteys tarvitaan aina.
- **Mac-sovellus:** sivupalkin **Server**, osoite `https://paja.example.com` ja avain. Avain menee
  Macin avainnippuun. Samasta ikkunasta pääsee takaisin tämän koneen omaan dataan.
- **Claude Code:** poista ensin vanha paikallinen Paja. Muuten Claude kirjoittaa Macin vanhaan
  kantaan, jota sovellus ei enää näytä.

  ```bash
  claude mcp remove --scope user paja
  claude mcp add --scope user --transport http paja https://paja.example.com/mcp \
    --header "Authorization: Bearer AVAIN"
  ```

  Claude Code tallentaa avaimen selkotekstinä tiedostoon `~/.claude.json`.
- **Claude selaimessa ja puhelimessa:** lisää asetuksissa oma connector osoitteella
  `https://paja.example.com/mcp`. Sign-in method: **API key**, Send as: **Authorization: Bearer**.
  Sama connector näkyy puhelimessa.
- **Claude Desktop:** käytä samaa connectoria ja poista `paja` tiedostosta
  `claude_desktop_config.json`.

## 6. Yöllinen varmuuskopio

```bash
sudo install -m 644 /opt/paja/deploy/paja-backup.cron /etc/cron.d/paja-backup
cd /opt/paja/deploy
sudo docker compose exec -T paja paja-server backup /backups     # kokeile heti
sudo ls -l backups
```

Tarkista samalla, ettei toinen käyttäjä pääse tiedostoihin (vaihda `MUU` oikeaksi nimeksi).
Jokaisen komennon pitää päättyä virheeseen `permission denied`:

```bash
for f in data/paja.sqlite secrets/paja_key backups; do sudo -u MUU ls /opt/paja/deploy/$f; done
sudo -u MUU docker ps
```

Kopio tehdään SQLiten omalla backup-toiminnolla, joten palvelinta ei tarvitse pysäyttää. Kopio
tarkistetaan ja 30 uusinta säilyy (`PAJA_BACKUP_KEEP` muuttaa määrää).

Kopiot ovat samalla palvelimella kuin data. Hae ne säännöllisesti myös muualle, esimerkiksi
UpCloudin palvelinvarmistuksella tai Macilla:
`ssh KÄYTTÄJÄ@TAILSCALE-NIMI 'sudo tar -C /opt/paja/deploy -c backups' | tar -x -C ~/paja-kopiot`
(vaatii sudon ilman salasanaa; muuten pakkaa ensin palvelimella ja hae `scp`:llä)

## 7. Palautus

```bash
cd /opt/paja/deploy
sudo ls backups                                   # valitse kopio
sudo docker compose stop paja
sudo install -d -m 700 talteen
sudo sh -c 'mv data/paja.sqlite* talteen/'         # myös -wal ja -shm
sudo install -o 10001 -g 10001 -m 600 backups/paja-VVVVKKPP-HHMMSS.sqlite data/paja.sqlite
sudo docker compose start paja
```

Vanhat `-wal`- ja `-shm`-tiedostot on siirrettävä pois ennen palautusta, sillä väärään kantaan
kuuluva `-wal` voi rikkoa palautetun kannan. Tarkista data sovelluksesta ja poista sitten
kansio `talteen`.

Kokeile palautusta kerran ennen kuin luotat kopioihin.

## Päivitys ja avaimen vaihto

```bash
cd /opt/paja && sudo docker compose -f deploy/compose.yaml exec -T paja paja-server backup /backups
sudo git pull && sudo docker compose -f deploy/compose.yaml up -d --build
```

Avain vaihtuu kirjoittamalla uusi avain tiedostoon `secrets/paja_key` (kohdan 2 komennot, myös
`chown` ja `chmod`) ja komennolla `sudo docker compose up -d --force-recreate paja`. Vanha avain
lakkaa toimimasta heti ja kaikki selaimet kirjautuvat ulos. Tee näin myös, jos puhelin katoaa. Vaihda avain sitten selaimiin,
sovellukseen, Claude Codeen ja connectoriin.

## Asetukset

| Muuttuja | Merkitys |
|---|---|
| `PAJA_DB` | Tietokannan polku. Pakollinen. |
| `PAJA_KEY_FILE` tai `PAJA_KEY` | Avain, vähintään 32 merkkiä. Pakollinen. |
| `PAJA_LISTEN` | Osoite ja portti, oletus `127.0.0.1:8421`. |
| `PAJA_TRUST_PROXY` | `1`, kun edessä on oma välityspalvelin. Asiakkaan osoite luetaan silloin `X-Forwarded-For`-otsikosta. |
| `PAJA_ALLOWED_ORIGINS` | Selaimen sallitut alkuperät pilkulla erotettuna. Oletuksena ei yhtään. Claude, sovellus ja Pajan oma sivu eivät tarvitse tätä. |
| `PAJA_WEB` | Käyttöliittymän kansio (`desktop/dist`). Kuvassa valmiina. Ilman tätä selainkäyttöä ja kirjautumissivua ei ole. |
| `PAJA_BACKUP_KEEP` | Säilytettävien kopioiden määrä, oletus 30. |

Aikavyöhyke on aina Europe/Helsinki. Väärää avainta voi kokeilla 10 kertaa minuutissa
osoitetta kohti, sen jälkeen vastaus on 429. Oikea avain toimii silti.

Selaimen kirjautumiset ovat tiedostossa `data/paja.sessions`. Siinä on vain tunnusten tiivisteet eikä
se kuulu varmuuskopioon. Jos tiedoston poistaa ja palvelimen käynnistää uudelleen, kaikki selaimet
kirjautuvat ulos.
