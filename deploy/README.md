# Paja omalla palvelimella

Kun Paja on omalla palvelimellasi, sama data on käytössä selaimessa, puhelimessa,
työpöytäsovelluksessa ja Claudessa, myös silloin kun oma koneesi on kiinni. Caddy hoitaa HTTPS:n ja
`paja-server` kaiken muun.

**Tarvitset**

- pienen Linux-palvelimen, jolla on julkinen IP-osoite. 1 ydin, 1 Gt muistia ja 25 Gt levyä riittää.
  Ohje on ajettu läpi UpCloudin palvelimella ja Ubuntu 26.04:llä, mutta mikä tahansa palveluntarjoaja
  käy.
- oman domainin tai alidomainin
- pääsyn palvelimelle SSH-avaimella

**Hyvä tietää ennen kuin aloitat**

- Yksi käyttäjä, yksi avain. Paja ei ole tiimityökalu: kaikki, joilla on avain, näkevät ja voivat
  muuttaa kaikkea.
- Palvelimen päivitykset ja varmuuskopiot ovat sinun vastuullasi.
- Selain, sovellus ja Claude tarvitsevat verkkoyhteyden. Data ei synkronoidu omalle koneelle.

Ohjeessa `paja.example.com` on oma osoitteesi ja `KÄYTTÄJÄ@PALVELIN` SSH-tunnuksesi. Komennot ajetaan
palvelimella, ellei toisin sanota.

## 1. Palvelin

1. **DNS:** tee osoitteelle A-tietue palvelimen IPv4-osoitteeseen. Tee AAAA-tietue vain, jos IPv6
   varmasti toimii palvelimella. Tietueen on näyttävä ennen kohtaa 4, muuten varmennetta ei saada:
   `dig +short paja.example.com`
2. **Docker** (Ubuntu):

   ```bash
   sudo apt-get update && sudo apt-get upgrade -y
   sudo apt-get install -y docker.io docker-compose-v2 git cron unattended-upgrades
   ```

   Muut jakelut: <https://docs.docker.com/engine/install/>
3. **Lisämuisti:** käännös tarvitsee noin 2 Gt muistia. Jos muistia on vähemmän, tee sivutustiedosto:

   ```bash
   sudo fallocate -l 3G /swap && sudo chmod 600 /swap && sudo mkswap /swap && sudo swapon /swap
   echo '/swap none swap sw 0 0' | sudo tee -a /etc/fstab
   ```
4. **Palomuuri:** Paja tarvitsee julkisesta verkosta vain portin TCP 443. Porttia 80 ei tarvita, koska
   varmennekin haetaan portista 443. Dockerin avaamat portit ohittavat Ubuntun `ufw`:n, joten rajaa
   portit palveluntarjoajan palomuurilla. Porttia 443 ei voi rajata omaan osoitteeseesi, jos käytät
   Claudea selaimessa tai puhelimessa: yhteys tulee Anthropicin palvelimilta.
5. **SSH:** salli kirjautuminen vain avaimella. Tarkista, että
   `sudo sshd -T | grep passwordauthentication` vastaa `no`. Jos haluat SSH:n kokonaan pois julkisesta
   verkosta, käytä esim. Tailscalea ja varmista, että yhteys toimii sen kautta, **ennen kuin** suljet
   portin 22.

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
sudo cp env.example .env && sudo nano .env          # oma osoite ja aikavyöhyke

sudo mkdir -p secrets data backups
openssl rand -hex 32 | sudo tee secrets/paja_key >/dev/null
sudo chown -R 10001:10001 secrets data backups      # kontin käyttäjä
sudo chmod 700 secrets data backups && sudo chmod 400 secrets/paja_key
```

`PAJA_TZ` ratkaisee, milloin päivä vaihtuu esimerkiksi määräpäivissä. Oletus on `Europe/Helsinki`,
muut nimet näyttää `timedatectl list-timezones`. Asetuksen voi vaihtaa myöhemmin: muokkaa `.env`:iä
ja aja `sudo docker compose up -d`.

Tallenna avain salasanojen hallintaan. Kuka tahansa, jolla on avain, voi lukea ja muuttaa kaikkea
Pajassa. Omalta koneelta avaimen saa leikepöydälle niin, ettei se näy ruudulla:

```bash
ssh KÄYTTÄJÄ@PALVELIN 'sudo cat /opt/paja/deploy/secrets/paja_key' | tr -d '\n' | pbcopy   # macOS
```

Linuxissa `pbcopy`n tilalla on `wl-copy` tai `xclip -selection clipboard`. Jos `sudo` kysyy salasanan,
aja `sudo cat /opt/paja/deploy/secrets/paja_key` palvelimella ja kopioi avain ruudulta.

## 3. Nykyisen datan siirto (valinnainen)

Ohita tämä, jos aloitat tyhjästä tai haluat kokeilla palvelinta ensin. Siirron voi tehdä myös myöhemmin,
mutta se **korvaa** kaiken, mitä palvelimella on. Data ei synkronoidu siirron jälkeen.

**Omalla koneella**, Paja suljettuna. Myös avoimet Claude-keskustelut voivat kirjoittaa Pajaan, joten
sulje nekin. Käytä `.backup`-komentoa: pelkkä tiedoston kopiointi voi jättää viimeisimmät muutokset
pois. `sqlite3` on macOS:ssä valmiina, muualla se pitää asentaa. Polku on macOS:n, muiden alustojen polut ovat [pääohjeessa](../README.md#data).

```bash
sqlite3 "$HOME/Library/Application Support/Paja/paja.sqlite" ".backup '$HOME/paja-siirto.sqlite'"
sqlite3 ~/paja-siirto.sqlite "PRAGMA journal_mode=DELETE; PRAGMA integrity_check;"   # delete, ok
chmod 600 ~/paja-siirto.sqlite
scp -p ~/paja-siirto.sqlite KÄYTTÄJÄ@PALVELIN:
```

**Palvelimella**, kun Paja ei ole vielä käynnistynyt kertaakaan:

```bash
cd /opt/paja/deploy
sudo install -o 10001 -g 10001 -m 600 ~/paja-siirto.sqlite data/paja.sqlite
rm ~/paja-siirto.sqlite
```

**Jos Paja on jo käynnissä palvelimella**, pysäytä se ja siirrä vanha kanta ensin talteen:

```bash
cd /opt/paja/deploy
sudo docker compose stop paja
T=talteen/$(date +%Y%m%d-%H%M%S)
sudo install -d -m 700 talteen $T
sudo sh -c "mv data/paja.sqlite* $T/"              # myös -wal ja -shm
sudo install -o 10001 -g 10001 -m 600 ~/paja-siirto.sqlite data/paja.sqlite
sudo docker compose start paja
rm ~/paja-siirto.sqlite
```

Palvelimen vanha kanta jää kansioon `talteen`. Poista se, kun et enää tarvitse sitä.

Poista kopio omalta koneelta, kun olet tarkistanut, että data näkyy palvelimella.

## 4. Käynnistys

```bash
cd /opt/paja/deploy
sudo docker compose up -d --build                                         # kestää muutaman minuutin
curl https://paja.example.com/health                                      # {"ok":true}
curl -s -o /dev/null -w '%{http_code}\n' https://paja.example.com/api/revision   # 401
curl -s -o /dev/null -w '%{http_code}\n' https://paja.example.com/               # 200
```

Paja käynnistyy itsestään myös palvelimen uudelleenkäynnistyksen jälkeen.

**Jos jokin ei toimi**

| Oire | Syy ja korjaus |
|---|---|
| Käännös katkeaa, lokissa `Killed` tai `signal: 9` | Muisti loppui. Lisää sivutustiedosto (kohta 1) ja aja komento uudelleen. |
| Selain varoittaa varmenteesta tai yhteys katkeaa heti | Varmennetta ei saatu. Tarkista DNS ja portti 443, sitten `sudo docker compose logs caddy`. |
| `http://`-osoite ei vastaa | Portti 80 on tarkoituksella kiinni. Kirjoita osoite `https://`-alkuisena. |
| Vastaus 502 tai `sudo docker compose ps` näyttää `Restarting` | Paja ei käynnisty. Syy näkyy komennolla `sudo docker compose logs paja`: esimerkiksi väärin kirjoitettu `PAJA_TZ` tai avain, jota kontin käyttäjä ei saa lukea (aja kohdan 2 `chown`). |
| Vastaus 429 | Liian monta väärää avainta. Odota minuutti. |

Muuten: `sudo docker compose logs paja caddy`.

## 5. Kytke laitteet ja Claude

- **Selain:** avaa `https://paja.example.com` ja liitä avain. Anna salasanojen hallinnan tallentaa se.
  Kirjautuminen kestää 30 päivää ja **Sign out** on sivupalkin alareunassa. Kirjoita osoite
  ensimmäisellä kerralla `https://`-alkuisena.
- **Puhelimen kotinäyttö:** avaa sama osoite. iPhonella Safarissa **Jaa → Lisää Koti-valikkoon**,
  Androidilla Chromessa **⋮ → Lisää aloitusnäytölle**. iPhonella kotinäytön Paja ei jaa
  kirjautumista Safarin kanssa, joten siihen kirjaudutaan kerran erikseen.
- **Työpöytäsovellus:** sivupalkin **Server**, osoite `https://paja.example.com` ja avain. Avain menee
  käyttöjärjestelmän avainsäilöön. Samasta ikkunasta pääsee takaisin tämän koneen omaan dataan.
  Server-riviä ei ole julkaisussa 3.0.0. Jos uudempaa ei ole vielä
  [julkaistu](https://github.com/slemppa/line4r-mak8r/releases), [rakenna sovellus itse](../README.md#rakenna-itse)
  tai käytä selainta. Yhteys on kokeiltu macOS:ssä, ei vielä Windowsissa.
- **Claude selaimessa ja puhelimessa:** avaa selaimessa <https://claude.ai/customize/connectors> ja
  valitse **Add → Add custom connector**. Osoite on `https://paja.example.com/mcp`, **Sign-in method:
  API key** ja **Send as: Authorization: Bearer**. Lisäys tehdään kerran ja sama connector toimii myös
  Clauden puhelinsovelluksessa ja Claude Desktopissa.
- **Claude Code:** poista ensin vanha paikallinen Paja. Muuten Claude kirjoittaa oman koneesi vanhaan
  kantaan, jota sovellus ei enää näytä.

  ```bash
  claude mcp remove --scope user paja
  claude mcp add --scope user --transport http paja https://paja.example.com/mcp \
    --header "Authorization: Bearer AVAIN"
  ```

  Käynnistä avoimet keskustelut uudelleen, koska ne käyttävät vanhaa yhteyttä loppuun asti. Claude Code
  tallentaa avaimen selkotekstinä tiedostoon `~/.claude.json`.
- **Claude Desktop:** poista vanha `paja` tiedostosta `claude_desktop_config.json`, kun connector on
  lisätty.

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
tarkistetaan ja 30 uusinta säilyy. Ajo on klo 3.15 palvelimen omassa ajassa (yleensä UTC), tiedoston
nimessä oleva aika on `PAJA_TZ`:n mukainen. Tuloksen näkee komennolla `sudo journalctl -t paja-backup`.

Kopiot ovat samalla palvelimella kuin data. Hae ne säännöllisesti myös muualle, esimerkiksi
palveluntarjoajan varmuuskopioinnilla tai omalle koneelle:
`mkdir -p ~/paja-kopiot && ssh KÄYTTÄJÄ@PALVELIN 'sudo tar -C /opt/paja/deploy -c backups' | tar -x -C ~/paja-kopiot`
(vaatii sudon ilman salasanaa; muuten pakkaa ensin palvelimella ja hae `scp`:llä)

## 7. Palautus

```bash
cd /opt/paja/deploy
sudo ls backups                                   # valitse kopio
sudo docker compose stop paja
T=talteen/$(date +%Y%m%d-%H%M%S)
sudo install -d -m 700 talteen $T
sudo sh -c "mv data/paja.sqlite* $T/"              # myös -wal ja -shm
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

Avaimen vaihto:

```bash
cd /opt/paja/deploy
openssl rand -hex 32 | sudo tee secrets/paja_key >/dev/null
sudo docker compose up -d --force-recreate paja
```

Vanha avain lakkaa toimimasta heti ja kaikki selaimet kirjautuvat ulos. Tee näin myös, jos puhelin
katoaa. Vaihda avain sitten selaimiin, sovellukseen, Claude Codeen ja connectoriin.

## Asetukset

Tiedostossa `.env` asetetaan `PAJA_DOMAIN` ja `PAJA_TZ`. Muut ovat valmiina kuvassa ja `compose.yaml`:ssa.
Jos haluat muuttaa niitä, lisää ne `compose.yaml`:n kohtaan `environment`.

| Muuttuja | Merkitys |
|---|---|
| `PAJA_DB` | Tietokannan polku. Pakollinen. |
| `PAJA_KEY_FILE` tai `PAJA_KEY` | Avain, vähintään 32 merkkiä. Pakollinen. |
| `PAJA_TZ` | Aikavyöhyke, oletus `Europe/Helsinki`. Ratkaisee, milloin päivä vaihtuu. Myös `UTC` kelpaa. Tuntemattomalla nimellä palvelin ei käynnisty. |
| `PAJA_LISTEN` | Osoite ja portti, oletus `127.0.0.1:8421`. |
| `PAJA_TRUST_PROXY` | `1`, kun edessä on oma välityspalvelin. Asiakkaan osoite luetaan silloin `X-Forwarded-For`-otsikosta. |
| `PAJA_ALLOWED_ORIGINS` | Selaimen sallitut alkuperät pilkulla erotettuna. Oletuksena ei yhtään. Claude, sovellus ja Pajan oma sivu eivät tarvitse tätä. |
| `PAJA_WEB` | Käyttöliittymän kansio (`desktop/dist`). Kuvassa valmiina. Ilman tätä selainkäyttöä ja kirjautumissivua ei ole. |
| `PAJA_BACKUP_KEEP` | Säilytettävien kopioiden määrä, oletus 30. |

Väärää avainta voi kokeilla 10 kertaa minuutissa osoitetta kohti, sen jälkeen vastaus on 429. Oikea avain toimii silti.

Selaimen kirjautumiset ovat tiedostossa `data/paja.sessions`. Siinä on vain tunnusten tiivisteet eikä
se kuulu varmuuskopioon. Jos tiedoston poistaa ja palvelimen käynnistää uudelleen, kaikki selaimet
kirjautuvat ulos.
