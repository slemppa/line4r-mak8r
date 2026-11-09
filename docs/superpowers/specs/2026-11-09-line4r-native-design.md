# Paja native — suunnitteludokumentti

Päivämäärä: 2026-11-09
Tila: hyväksytty 2026-11-09

## Tarkoitus ja miksi

Paja on Samin henkilökohtainen, Linearin kaltainen työkalu omille projekteille (Ihmi, Arkimatka, Sisu the Hedgehog, YouTube ja myöhemmin muut). Sillä on kaksi yhtä tärkeää tehtävää:

1. **Näkymä Samille.** Mac-sovelluksesta näkee yhdellä silmäyksellä, mitä on todo-listalla, miten issuet etenevät projekteittain ja mitä on shapettu.
2. **Clauden pitkäaikainen muisti projekteista.** Shapeaminen ja speccaaminen tehdään Clauden kanssa keskustellen. Lopuksi brief tallennetaan Paja:ään. Kun asiaan palataan ("tsekkaa issue SISU-123 ja mitä se sisältää"), Claude hakee vain tarvittavan kontekstin, eikä kontekstiikkuna täyty turhalla.

Noin 90 % sisällöstä syntyy Clauden kautta MCP:n avulla. Mac-sovellus on ensisijaisesti katselu- ja kevyen muokkauksen väline.

Nykyinen Node.js-versio (server.js, web-UI, mcp-server.js) toimii, mutta Sami halusi natiivin sovelluksen Swiftillä tai Rustilla, jotta se näyttäisi Apple-tyyliseltä ja olisi nätti. Ulkoasun pitää näyttää "aika pitkälti Linearilta".

## Tavoitteet

- Natiivi macOS-sovellus, joka näyttää ja tuntuu Linearilta: läpikuultava sivupalkki, sisäkkäinen sisältöpaneeli, tiiviit rivit, prioriteetti- ja tilaikonit sekä tunnisteet muotoa SISU-12.
- Rakenne kahdella tasolla: **alue → projekti (pitch) → issuet**. Sami voi itse lisätä sekä uusia alueita että uusia projekteja.
- Shape Up -työnkulku: projektit kulkevat tilojen Shaping → Shaped → In Progress → Done (sekä Backlog/Canceled) kautta. Cyclet ovat Build A, Build B ja Cooldown.
- MCP-palvelin, joka toimii myös silloin, kun sovellus on kiinni, ja joka on kontekstin suhteen säästeliäs.
- Clauden tekemät muutokset näkyvät avoinna olevassa sovelluksessa heti ilman päivitystä.
- Nykyinen data siirtyy mukaan.

## Ei-tavoitteet

- Ei iPhone-sovellusta eikä iCloud-synkkaa (käytössä on ilmainen Personal Team). Puhelimella käyttö hoituu Clauden remote controlin kautta, joka ajaa MCP:tä Macilla.
- Ei Rascal-työprojekteja.
- Ei monikäyttäjyyttä, ei käyttäjiä tai assigneeta (kaikki on Samin).
- Ei raskasta rich text -editoria. Markdownia saa muokata yksinkertaisessa tekstikentässä.
- Ei web-käyttöliittymää eikä LAN-/puhelinkäyttöä selaimella (Node-version `/api/remote` ja kirjautuminen jäävät pois).
- Ei HTTP-rajapintaa (portti 4747). MCP lukee ja kirjoittaa tietokantaa suoraan. Mikään ei käytä nykyistä HTTP-rajapintaa; se voidaan lisätä myöhemmin, jos tarvetta tulee.
- Ei automaattista briefin pilkkomista issueiksi. Claude tekee sen vain pyynnöstä.

## Anti-tavoitteet (epäonnistuminen, vaikka toimisi)

- **Hidas.** Käynnistyksen, näkymän vaihdon ja listan vierityksen pitää tuntua välittömiltä. Sami ei saa koskaan odottaa sovellusta.
- **Ruma.** Jos se näyttää geneeriseltä SwiftUI-lomakkeelta tai ei näytä Linearilta, se on epäonnistunut.
- MCP, joka palauttaa ison kasan dataa ja täyttää Clauden kontekstin, rikkoo sovelluksen toisen tarkoituksen.

## Tietomalli

- **Alue** (Linearin "team"): nimi, tunnus (esim. SISU, 2–5 kirjainta), väri, ikoni (SF Symbol -nimi), järjestys, juokseva issuelaskuri. Alkuperäiset alueet ovat Ihmi (nykyinen tunnus IHM), Arkimatka, Sisu the Hedgehog ja YouTube. Sami voi lisätä uusia.
- **Projekti** (pitch): kuuluu alueeseen. Siihen kuuluvat nimi, tila (Backlog, Shaping, Shaped, In Progress, Done, Canceled), appetite (esim. "2 viikkoa", "6 viikkoa"), tavoitepäivä ja **brief**. Brief on markdown-dokumentti, jolla on vakio-osiot Ongelma, Appetite, Scope, Ei scopessa, Valmis kun, Riippuvuudet ja Avoimet kysymykset. Projektin eteneminen on valmiiden issuiden osuus.
- **Issue**: kuuluu alueeseen ja valinnaisesti projektiin ja cycleen. Siihen kuuluvat tunniste (ALUE-numero), otsikko, kuvaus (markdown), tila (Backlog, Todo, In Progress, In Review, Done, Canceled), prioriteetti (ei / urgent / high / medium / low), labelit, eräpäivä ja valinnainen yläissue (alaissuet).
- **Kommentti**: issueen tai projektiin liittyvä markdown-teksti, tekijä (Sami tai Claude) ja laji: `note` (tavallinen), `decision` (päätös) tai `progress` (session yhteenveto: mitä tehtiin). Claude tallentaa session päätteeksi `progress`-kommentin ja tehdyt päätökset erillisinä `decision`-kommentteina. *Minun valintani:* päätökset ovat kommentteja, joilla on laji, eivät oma taulunsa. Näin `get_area_overview` voi palauttaa viimeisimmät päätökset lyhyesti, eikä mukaan tule kohinaa.
- **Cycle**: nimi (Build A, Build B, Cooldown), alku- ja loppupäivä. Cyclet ovat yhteisiä kaikille alueille.
- **Label**: nimi ja väri, yhteiset kaikille alueille.
- **Dokumentti**: vapaamuotoinen markdown-sivu alueen tai projektin alla (nykyisen version docs).
- **Aktiviteetti**: historia kaikista muutoksista kaikille kohteille (alue, projekti, brief, issue, kommentti, dokumentti). Kirjataan tekijä (Sami tai Claude), kohteen tyyppi ja tunniste sekä muutoksen kuvaus. Jokainen kirjoituspolku, sekä sovelluksen että MCP:n, kirjaa aktiviteetin samassa transaktiossa.

## Näkymät (Mac-sovellus)

Mallikuva: `.superpowers/brainstorm/65267-1794208181/content/linear-tyyli.html`. Sami ei ole vielä kommentoinut sitä yksityiskohtaisesti, mutta hyväksyi siinä esitetyn rakenteen.

Sivupalkki: Paja ▾, Inbox (Clauden tekemät muutokset, uusin ensin, lukemattomien määrä merkkinä; avaaminen merkitsee luetuksi; näytetään 30 päivää — *minun valintani*), My issues, sitten Workspace-osio (Projects, Shaping, Cycles: Current ja Upcoming) ja alueiden lista, jossa jokaisen alueen alla ovat Issues, Projects ja Docs. Sivupalkin "+"-painikkeesta lisätään uusi alue.

- **My issues**: välilehdet Active, Backlog ja All. Lista on ryhmitelty tilan mukaan, ja alaissuet näkyvät puuna. Rivillä on prioriteetti, tunniste, tila, otsikko, chipit (cycle, projekti, labelit) ja päivämäärä.
- **Projects**: taulukko, jossa ovat nimi, alue, eteneminen, tila, appetite ja tavoitepäivä. Suodatin näyttää mm. Shaped-tilassa olevat projektit.
- **Shaping**: tiloissa Shaping ja Shaped olevat projektit, joista näkyy briefin valmius.
- **Cycles**: nykyinen ja tulevat cyclet sekä niiden issuet.
- **Issue-näkymä**: kuvaus muotoiltuna markdownina, alaissuet, kommentit ja aktiviteetti. Oikealla on ominaisuuspaneeli (tila, prioriteetti, projekti, cycle, labelit, eräpäivä).
- **Projektinäkymä**: brief muotoiltuna, eteneminen ja projektin issuet.

Kevyet muokkaukset sovelluksessa: tilan, prioriteetin, cyclen ja projektin vaihto (valikolla tai pikanäppäimellä), uuden issuen, projektin tai alueen luonti, tekstin pikakorjaus ja kommentin lisäys. Komentopaletti ⌘K ja pikanäppäimet Linearin tapaan (C = uusi issue, J/K = liiku, Enter = avaa).

Ulkoasu: ei emojeja missään; ikonikirjasto on SF Symbols (Sami). Järjestelmäfontti (SF Pro), vaalea ja tumma teema, läpikuultava sivupalkki, kriittisesti vaimennetut jouset (damping 1.0) siirtymissä ja reduced motion -tuki. Seurataan apple-design-skillin periaatteita.

## MCP (Clauden rajapinta)

MCP-palvelin on erillinen komentorivityökalu, joka lukee ja kirjoittaa samaa tietokantaa kuin sovellus. Se toimii myös silloin, kun sovellus ei ole auki. Rekisteröinti Claude Codeen korvaa nykyisen `line4r`-merkinnän (user scope).

Periaatteet:
- **Oletuksena tiivis.** Listat palauttavat vain olennaiset kentät (tunniste, otsikko, tila, prioriteetti). Pitkät tekstit haetaan vain erikseen pyydettäessä.
- **Yksi kutsu jatkamiseen.** `get_issue` palauttaa issuen kuvauksen, alaissuet, kommentit ja lyhyen tiivistelmän projektin briefistä (Ongelma ja Valmis kun -osiot) yhdellä kutsulla. Koko briefiä tai koko aluetta ei palauteta.
- **Tilannekuva alueesta.** `get_area_overview` palauttaa käynnissä olevat projektit, aktiiviset issuet ja viimeisimmät päätökset lyhyesti.
- **Kirjoittaminen**: alueen, projektin, briefin, issuen ja kommentin luonti ja päivitys sekä yksinkertainen haku tekstillä. Poistaminen on sallittua, mutta se on arkistointi (palautettavissa sovelluksesta), ei pysyvä poisto.
- **Uusi, puhdas työkalusarja.** Vanhan Node-version työkalunimiä ei tarvitse säilyttää: niitä ei käytä mikään skill, CLAUDE.md tai muisti (tarkistettu). Uudessa mallissa "alue" ja "projekti" ovat eri asioita, ja nimet kertovat sen (`list_areas`, `create_project` jne.).
- Työkalujen nimet ja kuvaukset ovat selkeitä ja johdonmukaisia (Sami: "api riittää, kuhan se on selkeä").

Clauden tekemät kommentit merkitään tekijällä "Claude", jotta ne erottuvat sovelluksessa.

## Rajoitteet

- macOS 26, Swift 6 ja SwiftUI. Xcode 27.2 ja xcodegen ovat saatavilla. Allekirjoitus Personal Teamilla tai paikallisesti ilman notarisointia.
- Kaikki data pysyy paikallisesti Samin Macilla kansiossa `~/Library/Application Support/Paja/`. Node-version vanha `~/Library/Application Support/Line4r/data.json` luetaan sieltä kertaluonteisessa tuonnissa ja jätetään paikalleen.
- Yksi käyttäjä ja yksi kone.

## Rakentajan päätettäväksi jätetyt asiat (minun valintani, ei Samin)

- **Tallennus**: SQLite WAL-tilassa, yhteinen tiedosto sovellukselle ja MCP-työkalulle. Kirjastoksi valitaan GRDB tai pelkkä SQLite3 C-rajapinta; molemmat käyvät.
- **Live-päivitys**: kun MCP kirjoittaa, sovellus huomaa muutoksen (esimerkiksi Darwin-notifikaatio `notify_post` sekä varalla tietokannan muutoslaskurin seuranta) ja päivittää näkymän ilman käyttäjän toimia.
- **Migraatio**: kertaluonteinen tuonti nykyisestä `data.json`-tiedostosta (projects → alueet, issues, labels, comments, docs, activity). Nykyisessä datassa on 4 aluetta, 6 labelia ja 1 issue, joten migraation ei tarvitse olla järeä, mutta mitään ei saa kadota. Alkuperäinen `data.json` jätetään paikalleen varmuuskopioksi.
- **Node-version poisto**: kun natiivi versio toimii, LaunchAgent `com.line4r.server` ja `~/Applications/Line4r.app` (Node-käynnistin) poistetaan ja Claude Coden MCP-merkintä vaihdetaan osoittamaan uuteen työkaluun. Node-koodi voidaan poistaa repositoriosta tai siirtää `legacy/`-kansioon.
- **Markdownin renderöinti** SwiftUI:ssa (AttributedString tai kevyt oma renderöijä otsikoille, listoille ja koodille).
- **Briefin valmius** Shaping-näkymässä lasketaan siitä, kuinka moni seitsemästä vakio-osiosta on täytetty. Osioiden otsikot ovat siis kiinteät ja jäsennettäviä, ja samaa jäsennystä käytetään `get_issue`-kutsun briefitiivistelmässä.
- Cyclejen päivämäärät ja vaihtuminen: luodaan käsin, ei automaattista kalenterilogiikkaa.
- Testaus: tietokanta- ja MCP-kerrokselle yksikkötestit Swift Testingillä, UI:lle silmämääräinen tarkastus.
