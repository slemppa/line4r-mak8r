# Line4r API

Line4r-palvelin tarjoaa yksinkertaisen JSON-API:n osoitteessa **http://localhost:4747**.
Sitä voi käyttää skripteistä, Shortcuts-appista tai suoraan Claudella.

## Perussäännöt

- **Osoite:** `http://localhost:4747` (portti vaihdettavissa: `LINE4R_PORT`)
- **Muoto:** pyynnöt ja vastaukset ovat JSONia. Kaikissa muissa kuin `GET`-pyynnöissä on oltava otsake
  `Content-Type: application/json`.
- **Kirjautuminen:** Macilta itseltään ei tarvita. Muilta laitteilta tarvitaan istuntoeväste (ks. [Kirjautuminen](#kirjautuminen)).
- **Virheet:** vastauksena tulee HTTP-virhekoodi ja `{ "error": "selitys" }`.
  - `400` virheellinen syöte · `401` kirjautuminen puuttuu · `404` ei löytynyt · `415` väärä Content-Type
- **Tunnisteet:** kaikilla olioilla on `id` (16 merkkiä). Issueilla on lisäksi ihmisluettava tunnus
  `<projektin key>-<number>`, esim. `YT-12`. API käyttää `id`:tä; tunnuksen saa muodostettua
  hakemalla tilan (`GET /api/state`).

### Arvot

| Kenttä | Sallitut arvot |
|---|---|
| issuen `status` | `backlog`, `todo`, `in_progress`, `in_review`, `done`, `canceled` |
| issuen `priority` | `0` ei prioriteettia, `1` kiireellinen, `2` korkea, `3` keskitaso, `4` matala |
| projektin `status` | `planned`, `active`, `paused`, `completed` |
| päivämäärät (`dueDate`, `targetDate`) | `"YYYY-MM-DD"` tai `null` |
| aikaleimat (`createdAt` ym.) | ISO 8601, esim. `"2026-11-09T06:52:52.207Z"` |

---

## Tila

### `GET /api/state`
Palauttaa kaiken datan kerralla.

```json
{
  "projects": [ Project ],
  "issues":   [ Issue ],
  "labels":   [ Label ],
  "comments": [ Comment ],
  "activity": [ { "id", "issueId", "text", "createdAt" } ],
  "docs":     [ Doc ],
  "dataFile": "/Users/.../Line4r/data.json"
}
```

### `GET /api/health`
`{ "ok": true, "app": "line4r" }`, joten tällä voi tarkistaa, onko palvelin käynnissä.

---

## Projektit

**Project**
```json
{ "id": "a1b2…", "key": "YT", "name": "YouTube", "icon": "▶️", "color": "#ef4444",
  "description": "", "status": "active", "targetDate": null, "order": 3,
  "issueCounter": 12, "createdAt": "…", "updatedAt": "…" }
```

| Pyyntö | Runko | Vastaus |
|---|---|---|
| `POST /api/projects` | `{ "name": "Podcast", "key"?: "POD", "icon"?, "color"?, "description"?, "status"?, "targetDate"? }` | Project |
| `PATCH /api/projects/:id` | mitä tahansa yllä olevista kentistä | Project |
| `DELETE /api/projects/:id` | – | `{ "ok": true }` (**poistaa myös projektin issuet ja dokumentit**) |

`key` muutetaan isoiksi kirjaimiksi (A–Z, 0–9, enintään 6 merkkiä). Jos sitä ei anneta, se
muodostetaan nimen kolmesta ensimmäisestä kirjaimesta. Saman tunnuksen kaksi projektia → `400`.

---

## Issuet

**Issue**
```json
{ "id": "c3d4…", "projectId": "a1b2…", "number": 12, "title": "Siili-video",
  "description": "markdownia", "status": "todo", "priority": 2,
  "labelIds": ["…"], "dueDate": "2026-11-20", "estimate": 3, "parentId": null,
  "order": 0, "createdAt": "…", "updatedAt": "…", "completedAt": null }
```

| Pyyntö | Runko | Vastaus |
|---|---|---|
| `POST /api/issues` | `{ "projectId", "title", "description"?, "status"?, "priority"?, "labelIds"?, "dueDate"?, "estimate"?, "parentId"? }` | Issue |
| `PATCH /api/issues/:id` | mitä tahansa yllä olevista kentistä | Issue |
| `DELETE /api/issues/:id` | – | `{ "ok": true }` (**poistaa myös alaissuet ja kommentit**) |

- Oletukset: `status` = `backlog`, `priority` = `0`.
- `projectId`:n vaihtaminen siirtää issuen toiseen projektiin ja antaa sille uuden numeron.
- `labelIds` korvaa aina koko listan.
- Tilan ja prioriteetin muutokset kirjautuvat automaattisesti historiaan (`activity`).
- `completedAt` asetetaan automaattisesti, kun tila on `done`.

### Kommentit

| Pyyntö | Runko | Vastaus |
|---|---|---|
| `POST /api/issues/:id/comments` | `{ "body": "markdownia" }` | `{ "id", "issueId", "body", "createdAt" }` |
| `DELETE /api/comments/:id` | – | `{ "ok": true }` |

---

## Tunnisteet

**Label** `{ "id", "name": "Sisältö", "color": "#3b82f6" }`

| Pyyntö | Runko | Vastaus |
|---|---|---|
| `POST /api/labels` | `{ "name", "color"? }` | Label |
| `PATCH /api/labels/:id` | `{ "name"?, "color"? }` | Label |
| `DELETE /api/labels/:id` | – | `{ "ok": true }` (poistuu myös issueilta) |

---

## Dokumentit

**Doc** `{ "id", "projectId", "title", "body": "markdownia", "createdAt", "updatedAt" }`

| Pyyntö | Runko | Vastaus |
|---|---|---|
| `POST /api/docs` | `{ "projectId", "title"?, "body"? }` | Doc |
| `PATCH /api/docs/:id` | `{ "title"?, "body"? }` | Doc |
| `DELETE /api/docs/:id` | – | `{ "ok": true }` |

---

## Vienti ja tuonti

| Pyyntö | Kuvaus |
|---|---|
| `GET /api/export` | Koko data (sama muoto kuin `data.json`) |
| `POST /api/import` | Korvaa kaiken datan annetulla viennillä. Vanha data varmuuskopioidaan ensin. |

---

## Kirjautuminen

*Vain muita laitteita varten, kun etäkäyttö on sallittu asetuksista.*

| Pyyntö | Kuvaus |
|---|---|
| `POST /api/login` `{ "code": "ABCDE-FGHJK" }` | Asettaa evästeen `line4r_session`. Väärä koodi → `401`. 10 väärää 15 min sisällä → `429`. |
| `GET /api/remote` | *(vain Mac)* etäkäytön tila, koodi ja osoitteet |
| `POST /api/remote` `{ "enabled": true }` | *(vain Mac)* salli tai estä muut laitteet |
| `POST /api/remote/reset` | *(vain Mac)* uusi koodi, kaikki laitteet kirjataan ulos |

---

## Esimerkit (curl)

```bash
L=http://localhost:4747
J='Content-Type: application/json'

# Kaikki projektit: tunnus ja id
curl -s $L/api/state | jq '.projects[] | {key, name, id}'

# Avoimet YouTube-issuet
curl -s $L/api/state | jq '(.projects[] | select(.key=="YT") | .id) as $p
  | .issues[] | select(.projectId==$p and .status!="done" and .status!="canceled")
  | {key: "YT-\(.number)", title, status, priority}'

# Uusi issue
PID=$(curl -s $L/api/state | jq -r '.projects[] | select(.key=="YT") | .id')
curl -s -X POST $L/api/issues -H "$J" \
  -d "{\"projectId\":\"$PID\",\"title\":\"Leikkaa siilivideo\",\"status\":\"todo\",\"priority\":2}"

# Issue YT-1 valmiiksi
ID=$(curl -s $L/api/state | jq -r --arg p "$PID" '.issues[] | select(.projectId==$p and .number==1) | .id')
curl -s -X PATCH $L/api/issues/$ID -H "$J" -d '{"status":"done"}'

# Kommentti
curl -s -X POST $L/api/issues/$ID/comments -H "$J" -d '{"body":"Julkaistu!"}'
```
