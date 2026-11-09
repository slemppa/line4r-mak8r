# Line4r native — toteutussuunnitelma

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Natiivi SwiftUI-sovellus macOS:lle, joka näyttää Linearilta, sekä Swift-pohjainen MCP-työkalu, joka käyttää samaa SQLite-tietokantaa ja korvaa nykyisen Node-version.

**Architecture:** Swift-paketti `Line4rKit` sisältää kolme osaa:
- kirjaston `Line4rCore`: mallit, SQLite-kerroksen, kyselyt, muutosilmoitukset ja JSON-tuonnin
- suoritettavan `line4r-mcp`-työkalun, joka on stdio JSON-RPC MCP -palvelin
- testit

Mac-sovellus `Line4r.app` generoidaan xcodegenillä, ja se riippuu `Line4rCore`:sta. Sovellus ja MCP avaavat saman tietokantatiedoston WAL-tilassa. Kirjoittaja ilmoittaa muutoksesta Darwin-notifikaatiolla, ja sovellus lataa näkymänsä uudelleen.

**Tech Stack:** Swift 6.4, SwiftUI (macOS 26), järjestelmän SQLite3 (`import SQLite3`, ei ulkoisia riippuvuuksia), Swift Testing, xcodegen 2.46, Xcode 27.2.

**Spec:** `docs/superpowers/specs/2026-11-09-line4r-native-design.md`

## Global Constraints

- macOS 26 minimi, Swift 6 language mode, strict concurrency.
- Ei kolmannen osapuolen riippuvuuksia (SPM-verkkohaku ei saa olla rakentamisen edellytys).
- Data: `~/Library/Application Support/Line4r/line4r.sqlite`. Testeissä polku annetaan parametrina, eikä oikeaan dataan kosketa koskaan.
- Vanha `~/Library/Application Support/Line4r/data.json` jätetään paikalleen varmuuskopioksi.
- Käyttöliittymän tekstit ovat suomeksi. Tilojen ja Shape Up -termien nimet ovat englanniksi niin kuin spekissä (Backlog, Todo, In Progress, In Review, Done, Canceled; Shaping, Shaped; Build A, Build B, Cooldown).
- Projektin tilat: `backlog, shaping, shaped, inProgress, done, canceled`. Issuen tilat: `backlog, todo, inProgress, inReview, done, canceled`. Prioriteetit: `0 = ei, 1 = urgent, 2 = high, 3 = medium, 4 = low`.
- Briefin vakio-osiot tässä järjestyksessä: Ongelma, Appetite, Scope, Ei scopessa, Valmis kun, Riippuvuudet, Avoimet kysymykset.
- Kommentin lajit: `note, decision, progress`. Tekijä: `sami | claude`.
- Poisto tarkoittaa arkistointia: rivin `archivedAt` asetetaan. Pysyvää poistoa ei ole.
- Darwin-notifikaation nimi: `com.line4r.db.changed`.
- Anti-tavoitteet: sovellus ei saa olla hidas eikä ruma. Mikään näkymä ei tee tietokantakyselyä renderöinnin aikana pääsäikeessä silmukassa.

## Review Focus

1. **Sovellus ja MCP kirjoittavat samaan aikaan.** Toinen kirjoittaja odottaa (`busy_timeout` 5000 ms), eikä kumpikaan saa virhettä `database is locked`. Testi kuuluu Taskiin 1.
2. **Kaksi issuea luodaan samaan alueeseen rinnakkain.** Tunnisteet ovat uniikit ja peräkkäiset. Laskuri kasvatetaan `BEGIN IMMEDIATE` -transaktiossa. Testi kuuluu Taskiin 2.
3. **Tuntematon tai väärässä kirjainkoossa annettu tunniste, esim. "sisu-123" tai "SISU-999".** Pienet kirjaimet hyväksytään. Tuntematon tunniste palauttaa selkeän virheen "Issueta SISU-999 ei löydy", ei kaatumista. Testi kuuluu Taskiin 2.
4. **Haku ääkkösillä ja emojeilla ("pääsiäinen", "🦔").** Haku ei välitä kirjainkoosta ja löytää osuman. Testi kuuluu Taskiin 4.
5. **MCP ajetaan ennen kuin tietokantaa on olemassa.** Tiedosto ja kansio luodaan, skeema ajetaan ja työkalut palauttavat tyhjät listat. Testi kuuluu Taskiin 7.

---

## Tiedostorakenne

```
Line4rKit/
  Package.swift
  Sources/Line4rCore/
    SQLite.swift            — ohut wrapper: Connection, Statement, bind/step, transaktiot
    Schema.swift            — migraatiot (user_version)
    Models.swift            — Area, Project, Issue, Comment, Label, Cycle, Doc, Activity + enumit
    Store.swift             — Store-luokka: avaus, polut, notify
    Store+Areas.swift       — alueet
    Store+Projects.swift    — projektit + brief
    Store+Issues.swift      — issuet, tunnisteet, alaissuet, labelit
    Store+Misc.swift        — kommentit, labelit, cyclet, docit, aktiviteetti
    Queries.swift           — näkymien kyselyt (my issues, projects-taulukko, shaping, inbox, haku)
    Brief.swift             — briefin osioiden jäsennys ja valmius
    ChangeObserver.swift    — Darwin-notifikaatio + data_version-varapolku
    LegacyImport.swift      — data.json → SQLite
  Sources/line4r-mcp/
    main.swift              — stdio-silmukka
    JSONRPC.swift           — viestit, JSON-arvo
    Tools.swift             — työkalumääritykset ja ajo
  Tests/Line4rCoreTests/…   — yksi tiedosto per Store-osa + Queries, Brief, Observer, Import
  Tests/MCPTests/ToolsTests.swift
App/
  project.yml               — xcodegen
  Line4r/
    Line4rApp.swift
    AppModel.swift          — @Observable, lataa näkymädatan, kuuntelee muutoksia
    Theme.swift             — värit, fontit, välistykset
    Components/             — StatusIcon, PriorityIcon, Chip, IssueRow, ProgressRing, MarkdownView
    Sidebar/SidebarView.swift
    Views/                  — MyIssuesView, AreaIssuesView, ProjectsView, ShapingView, CyclesView,
                              InboxView, IssueDetailView, ProjectDetailView, DocView
    Sheets/                 — NewIssueSheet, NewProjectSheet, NewAreaSheet, CommandPalette
scripts/
  build-native.sh           — swift build + xcodebuild + asennus ~/Applications
```

---

### Task 1: Paketti, SQLite-wrapper ja skeema

**Files:**
- Create: `Line4rKit/Package.swift`, `Sources/Line4rCore/SQLite.swift`, `Schema.swift`, `Store.swift`
- Test: `Tests/Line4rCoreTests/SchemaTests.swift`

**Interfaces:**
- Produces: `final class Store: @unchecked Sendable { init(path: String) throws; static func defaultPath() -> String; func write<T>(_ body: (Connection) throws -> T) throws -> T /* BEGIN IMMEDIATE … COMMIT, postaa notifikaation */; func read<T>(_ body: (Connection) throws -> T) throws -> T }`
- `Connection`: `execute(_ sql: String, _ args: [SQLValue] = [])`, `query(_ sql: String, _ args: [SQLValue]) -> [Row]`, `lastInsertRowID`. `Row` subscript tukee tyyppejä `String?`, `Int?`, `Double?` ja `Bool`.
- Taulut: `areas, projects, issues, issue_labels, labels, comments, cycles, docs, activity, meta`. Id:t ovat `TEXT` (16 heksamerkkiä, kuten Node-versiossa). Ajat ovat ISO8601-tekstiä. `archivedAt TEXT NULL` on tauluissa areas, projects, issues, comments ja docs. `activity`-taulun sarakkeet: `actor, entityType, entityId, summary, createdAt, readAt`.
- Package: tuotteet `Line4rCore` (library) ja `line4r-mcp` (executable), platforms `.macOS(.v26)`.

- [ ] **Step 1: Kirjoita testit** `opensFreshDatabaseAndCreatesTables` (kaikki 10 taulua löytyvät `sqlite_master`-taulusta), `usesWALMode` (`PRAGMA journal_mode` == "wal", kun tietokanta on tiedostossa), `migrationIsIdempotent` (Store avataan kahdesti samaan polkuun, `user_version` == 1) ja `concurrentWritersWait` (kaksi Storea samaan tiedostoon, 2 × 100 kirjoitusta rinnakkain `Task.detached`-tehtävissä, kumpikaan ei heitä virhettä ja rivejä on 200).
- [ ] **Step 2:** `cd Line4rKit && swift test --filter SchemaTests`. Odotettu tulos: käännös epäonnistuu (tyyppejä ei vielä ole).
- [ ] **Step 3: Toteuta** SQLite.swift, Schema.swift ja Store.swift. Avauksessa ajetaan `PRAGMA journal_mode=WAL`, `PRAGMA foreign_keys=ON` ja `sqlite3_busy_timeout(db, 5000)`. Kansio luodaan tarvittaessa.
- [ ] **Step 4:** `swift test --filter SchemaTests`. Odotettu tulos: PASS.
- [ ] **Step 5:** `git add Line4rKit && git commit -m "Line4rCore: SQLite-kerros ja skeema"`

### Task 2: Alueet, projektit ja issuet

**Files:**
- Create: `Models.swift`, `Store+Areas.swift`, `Store+Projects.swift`, `Store+Issues.swift`
- Test: `AreasTests.swift`, `IssuesTests.swift`, `ProjectsTests.swift`

**Interfaces:**
- Consumes: `Store.write/read` (Task 1).
- Produces: malleja ovat `struct Area/Project/Issue: Identifiable, Hashable, Sendable` sekä enumit `ProjectStatus`, `IssueStatus`, `Priority` ja `Actor { sami, claude }`. `Issue.identifier` on laskettu arvo `"\(areaKey)-\(number)"`.
- `Store`:
  - `createArea(name:key:color:icon:by:) -> Area`, `updateArea(_ id:, name:key:color:icon:by:)`, `areas() -> [Area]`
  - `createProject(areaId:name:status:appetite:targetDate:by:) -> Project` (uuden projektin brief on pohja, jossa on seitsemän tyhjää `## Osio` -otsikkoa), `updateProject(...)`, `saveBrief(projectId:markdown:by:)`, `projects(areaId: String?) -> [Project]`
  - `createIssue(areaId:title:description:status:priority:projectId:cycleId:parentId:labelIds:dueDate:by:) -> Issue`, `updateIssue(_ id: String, patch: IssuePatch, by: Actor)`, `issue(identifier: String) throws -> Issue`, `archiveIssue(_ id:, by:)`
  - `enum StoreError: Error, CustomStringConvertible { case notFound(String) /* "Issueta SISU-999 ei löydy" */, invalid(String) }`
- Jokainen kirjoitus lisää samassa transaktiossa `activity`-rivin, esim. `"tila: Todo → In Progress"`.

- [ ] **Step 1: Kirjoita testit:**
  - `areaKeyIsUppercasedAndUnique`: avain `sisu` tallentuu muotoon SISU, ja toinen SISU heittää `.invalid`.
  - `issueNumbersIncrementPerArea`: SISU-1, SISU-2 ja ARK-1.
  - `concurrentIssueCreationGivesUniqueNumbers`: 2 Storea × 50 issueta samaan alueeseen, numerot ovat täsmälleen 1…100.
  - `lookupIsCaseInsensitive`: `issue(identifier: "sisu-1")` löytää SISU-1:n.
  - `unknownIdentifierThrowsReadableError`: `"\(error)" == "Issueta SISU-999 ei löydy"`.
  - `statusChangeLogsActivityWithActor`: aktiviteetin `actor == .claude` ja summary sisältää merkinnän "Todo → In Progress".
  - `archivedIssueIsHiddenFromQueries`.
  - `newProjectGetsBriefTemplate`: brief sisältää kaikki seitsemän otsikkoa oikeassa järjestyksessä.
- [ ] **Step 2:** `swift test --filter "AreasTests|IssuesTests|ProjectsTests"`. Odotettu tulos: FAIL.
- [ ] **Step 3: Toteuta** mallit ja Store-laajennukset. Issuen numero luetaan ja kasvatetaan `areas.issueCounter`-kentässä saman `BEGIN IMMEDIATE` -transaktion sisällä.
- [ ] **Step 4:** Aja samat testit. Odotettu tulos: PASS.
- [ ] **Step 5:** `git commit -m "Line4rCore: alueet, projektit ja issuet"`

### Task 3: Kommentit, labelit, cyclet, docit ja brief

**Files:**
- Create: `Store+Misc.swift`, `Brief.swift`
- Test: `MiscTests.swift`, `BriefTests.swift`

**Interfaces:**
- Produces:
  - `addComment(issueId: String?, projectId: String?, body: String, kind: CommentKind, by: Actor) -> Comment` (täsmälleen toinen id:istä on annettava, muuten `.invalid`), `comments(issueId:)`, `comments(projectId:)`
  - `createLabel(name:color:)`, `labels()`
  - `createCycle(name:startsOn:endsOn:)`, `cycles()`, `currentCycle(today: Date) -> Cycle?`
  - `saveDoc(id: String?, areaId:projectId:title:body:by:) -> Doc`, `docs(areaId:projectId:)`
  - `enum Brief { static let sections: [String]; static func parse(_ md: String) -> [String: String]; static func readiness(_ md: String) -> (filled: Int, total: Int); static func summary(_ md: String) -> String /* Ongelma + Valmis kun, enintään 600 merkkiä */ }`

- [ ] **Step 1: Kirjoita testit:**
  - `commentRequiresExactlyOneParent`
  - `decisionCommentsAreQueryableByKind`
  - `currentCycleMatchesDateRange`: Build A 1.11.–14.11., tänään 9.11. palauttaa Build A:n ja 20.11. palauttaa nil.
  - `readinessCountsNonEmptySections`: pohja antaa 0/7, ja kun Ongelma ja Scope on täytetty, tulos on 2/7. Pelkkä whitespace ei lasketa täytetyksi.
  - `summaryContainsProblemAndDone`
  - `summaryIsTruncatedAt600`
  - `parseIgnoresUnknownHeadings`
- [ ] **Step 2:** `swift test --filter "MiscTests|BriefTests"`. Odotettu tulos: FAIL.
- [ ] **Step 3: Toteuta.** Brief jäsennetään `## `-otsikoista. Otsikkovertailu tehdään trimmattuna, eikä kirjainkoolla ole väliä.
- [ ] **Step 4:** Aja samat testit. Odotettu tulos: PASS.
- [ ] **Step 5:** `git commit -m "Line4rCore: kommentit, labelit, cyclet, docit, brief"`

### Task 4: Näkymäkyselyt

**Files:**
- Create: `Queries.swift`
- Test: `QueriesTests.swift`

**Interfaces:**
- Produces:
  - `enum IssueTab { active, backlog, all }`
  - `myIssues(tab:) -> [IssueGroup]`, jossa `IssueGroup { status: IssueStatus; issues: [IssueNode] }` ja `IssueNode { issue: Issue; areaKey: String; projectName: String?; cycleName: String?; labels: [Label]; children: [IssueNode] }`. Active = todo, inProgress ja inReview. Ryhmät ovat järjestyksessä inProgress, inReview, todo. Ryhmän sisällä järjestetään prioriteetin mukaan (0 viimeisenä), sitten `updatedAt` laskevasti.
  - `areaIssues(areaId:tab:)` palauttaa saman rakenteen.
  - `projectRows(areaId: String?) -> [ProjectRow]`, jossa `ProjectRow { project; areaName; done: Int; total: Int }` (peruttuja ei lasketa totaliin).
  - `shapingRows() -> [ShapingRow]`, jossa `ShapingRow { project; areaName; readiness: (Int, Int) }` (tilat shaping ja shaped).
  - `inbox(since: Date) -> [ActivityItem]` palauttaa `actor == .claude`-rivit uusin ensin. Lisäksi `unreadInboxCount()` ja `markInboxRead()`.
  - `search(_ text: String, limit: Int = 20) -> [SearchHit]` hakee issueiden otsikoista ja kuvauksista sekä projektien nimistä ja briefeistä.
  - `areaOverview(areaId:) -> AreaOverview { activeProjects: [ProjectRow]; activeIssues: [IssueNode] (enintään 15); recentDecisions: [Comment] (enintään 5) }`

- [ ] **Step 1: Kirjoita testit:**
  - `activeTabGroupsAndOrders`
  - `childrenNestUnderParent`
  - `progressIgnoresCanceled`
  - `shapingListsOnlyShapingAndShaped`
  - `inboxShowsOnlyClaudeAndCountsUnread`: 3 Clauden riviä ja 2 Samin riviä antavat 3 riviä ja count 3. Kun `markInboxRead()` on ajettu, count on 0.
  - `searchIsCaseInsensitiveWithFinnishLetters`: otsikko "Pääsiäinen video" löytyy hauilla "pääsiäinen" ja "PÄÄSIÄINEN".
  - `searchFindsEmoji`: "🦔".
  - `overviewIsBounded`: 40 aktiivista issueta → 15.
- [ ] **Step 2:** `swift test --filter QueriesTests`. Odotettu tulos: FAIL.
- [ ] **Step 3: Toteuta.** Haku tehdään Swiftissä `localizedStandardContains`-metodilla kandidaattiriveille. SQLiten `LIKE` ei käsittele ääkkösten kirjainkokoa, joten sitä ei käytetä.
- [ ] **Step 4:** Aja sama testi. Odotettu tulos: PASS.
- [ ] **Step 5:** `git commit -m "Line4rCore: näkymäkyselyt ja haku"`

### Task 5: Muutosilmoitukset

**Files:**
- Create: `ChangeObserver.swift`
- Test: `ObserverTests.swift`

**Interfaces:**
- Produces: `final class ChangeObserver { init(store: Store, onChange: @escaping @Sendable () -> Void); func stop() }`. Observer rekisteröi `notify_register_dispatch("com.line4r.db.changed")` ja pollaa lisäksi `PRAGMA data_version` -arvoa kahden sekunnin välein, jos notifikaatio on jäänyt tulematta. Ilmoitukset kootaan 100 ms:n jaksoissa yhdeksi kutsuksi. `Store.write` postaa notifikaation commitin jälkeen (Task 1).

- [ ] **Step 1: Kirjoita testi** `writeFromOtherConnectionTriggersOnChange`: Store A tarkkailee ja Store B luo alueen. `onChange` kutsutaan alle sekunnissa (`confirmation`/odotus).
- [ ] **Step 2:** `swift test --filter ObserverTests`. Odotettu tulos: FAIL.
- [ ] **Step 3:** Toteuta.
- [ ] **Step 4:** Aja sama testi. Odotettu tulos: PASS.
- [ ] **Step 5:** `git commit -m "Line4rCore: muutosilmoitukset"`

### Task 6: Vanhan datan tuonti

**Files:**
- Create: `LegacyImport.swift`, `Tests/Line4rCoreTests/Fixtures/legacy.json` (kopio nykyisestä data.json-rakenteesta: 4 projektia, 6 labelia, 1 issue, 1 aktiviteetti, sekä lisätty 1 kommentti ja 1 doc)
- Test: `ImportTests.swift`

**Interfaces:**
- Produces: `enum LegacyImport { static func run(jsonPath: String, into: Store) throws -> ImportReport /* areas, issues, labels, comments, docs */ }`. Vanha `project` tuodaan alueeksi (key, name, icon, color, issueCounter). Issueiden `projectId` muutetaan `areaId`:ksi. Docit liitetään alueeseen. Kommentit tuodaan tekijällä `sami` ja lajilla `note`. Id:t säilyvät. Tuonti ajetaan vain, jos `meta.legacyImported` puuttuu.
- [ ] **Step 1: Kirjoita testit:**
  - `importsAllEntities`: raportin luvut vastaavat fixturea, ja IHM-1 löytyy otsikolla "Tervetuloa Line4riin 👋".
  - `importIsRunOnce`: toinen ajo ei luo duplikaatteja.
  - `issueCounterContinues`: tuonnin jälkeen uusi IHM-issue saa numeron 2.
- [ ] **Step 2:** `swift test --filter ImportTests`. Odotettu tulos: FAIL.
- [ ] **Step 3:** Toteuta. Käytä `JSONSerialization`-luokkaa ja lue kentät väljästi, koska kenttiä voi puuttua.
- [ ] **Step 4:** Aja sama testi. Odotettu tulos: PASS.
- [ ] **Step 5:** `git commit -m "Line4rCore: data.json-tuonti"`

### Task 7: MCP-palvelin

**Files:**
- Create: `Sources/line4r-mcp/main.swift`, `JSONRPC.swift`, `Tools.swift`
- Test: `Tests/MCPTests/ToolsTests.swift`

**Interfaces:**
- Consumes: Store-API:t Taskeista 2–4.
- Produces: `struct ToolRegistry { init(store: Store); var definitions: [ToolDefinition]; func call(_ name: String, _ args: JSONValue) throws -> String /* tiivis JSON-teksti */ }`. `main.swift` lukee stdin-rivejä ja vastaa protokollan versiolla `2025-06-18` metodeihin `initialize`, `tools/list` ja `tools/call`. Ilmoitukset (ilman id:tä) ohitetaan. Kun stdin sulkeutuu, ohjelma vastaa kesken olevat pyynnöt ennen poistumista. Kaikki kirjoitukset tehdään tekijällä `.claude`.
- Työkalut ja niiden palautukset:
  - `list_areas`: `[{key,name,icon,openIssues,activeProjects}]`
  - `get_area_overview(area)`
  - `create_area(name,key,icon?,color?)`
  - `update_area(area,…)`
  - `list_projects(area?,status?)`: `[{id,name,area,status,appetite,progress:"3/8"}]`
  - `get_project(project)`: koko brief, issueiden lista tiiviinä ja viimeisimmät 5 päätöstä
  - `create_project(area,name,status?,appetite?,targetDate?,brief?)`
  - `update_project(project,…)`
  - `save_brief(project,markdown)`
  - `list_issues(area?,project?,status?,cycle?,limit=50)`: `[{id:"SISU-3",title,status,priority}]`
  - `get_issue(id)`: kuvaus, alaissuet, kommentit ja `Brief.summary`
  - `create_issue(area,title,description?,status?,priority?,project?,cycle?,parent?,labels?,dueDate?)`
  - `update_issue(id,…)`
  - `archive_issue(id)`
  - `add_comment(issue?|project?,body,kind=note)`
  - `list_labels`, `create_label(name,color?)`
  - `list_cycles`, `create_cycle(name,startsOn,endsOn)`
  - `search(query)`
  - Projektiin voi viitata id:llä tai nimellä alueen sisällä. Alueeseen voi viitata avaimella tai nimellä.
- Virheet palautetaan muodossa `isError: true`, ja virheviestinä on `StoreError.description`.
- [ ] **Step 1: Kirjoita testit:**
  - `listsAllToolsWithSchemas`: 20 nimeä.
  - `getIssueReturnsBriefSummaryNotFullBrief`: brief on 3000 merkkiä, ja vastaus on alle 2000 merkkiä mutta sisältää Ongelma-osion tekstin.
  - `listIssuesIsCompact`: rivillä on vain 4 avainta.
  - `writesAreAttributedToClaude`
  - `unknownIssueReturnsIsError`
  - `addDecisionAppearsInOverview`
  - `freshPathCreatesDatabase`: polku olemattomassa kansiossa tmp:n alla, `list_areas` palauttaa `[]`.
  - `stdioRoundTrip`: käynnistä rakennettu binääri `Process`-luokalla, lähetä `initialize` + `tools/list` ja sulje stdin. Molempiin tulee vastaus.
- [ ] **Step 2:** `swift test --filter MCPTests`. Odotettu tulos: FAIL.
- [ ] **Step 3:** Toteuta. Binääri ottaa polun ympäristömuuttujasta `LINE4R_DB` tai käyttää oletusta `Store.defaultPath()`.
- [ ] **Step 4:** `swift test`. Odotettu tulos: kaikki PASS.
- [ ] **Step 5:** `git commit -m "line4r-mcp: Swift MCP-palvelin"`

### Task 8: Sovelluksen runko ja sivupalkki

**Files:**
- Create: `App/project.yml`, `Line4rApp.swift`, `AppModel.swift`, `Theme.swift`, `Sidebar/SidebarView.swift`
- Create: `scripts/build-native.sh`

**Interfaces:**
- Consumes: `Store`, `ChangeObserver` ja kyselyt.
- Produces: `@MainActor @Observable final class AppModel { var selection: SidebarItem; var areas: [Area]; var unreadInbox: Int; func reload() async /* kyselyt taustasäikeessä, tulos pääsäikeeseen */; let store: Store }` ja `enum SidebarItem: Hashable { inbox, myIssues, projects, shaping, cycles, areaIssues(String), areaProjects(String), areaDocs(String) }`. Käynnistyksessä ajetaan `LegacyImport.run`, jos data.json on olemassa.
- project.yml: target Line4r (macOS 26, bundle id `com.line4r.app`), riippuvuus local package `../Line4rKit` (tuote Line4rCore), ad hoc -allekirjoitus.
- Ulkoasu: `NavigationSplitView`, jonka sivupalkissa on `.listStyle(.sidebar)` (järjestelmän läpikuultava materiaali). Sisältö on pyöristetyssä paneelissa (säde 10, ohut reunus, varjo) ikkunan taustaa vasten, kuten mallikuvassa `linear-tyyli.html`. Teemassa on 13 pt:n rivifontti ja 32 pt:n rivikorkeus, ja vaalea ja tumma tila tulevat järjestelmän semanttisista väreistä.
- `build-native.sh`: `swift build -c release --package-path Line4rKit`, `xcodegen` ja `xcodebuild -scheme Line4r -configuration Release`. Lopuksi kopio menee `~/Applications/Line4r.app`-kansioon ja `line4r-mcp` kansioon `~/Applications/Line4r.app/Contents/MacOS/line4r-mcp`.
- [ ] **Step 1:** Kirjoita tiedostot.
- [ ] **Step 2:** `bash scripts/build-native.sh --no-install`. Odotettu tulos: `** BUILD SUCCEEDED **`.
- [ ] **Step 3:** Käynnistä sovellus väliaikaisella `LINE4R_DB`-polulla ja ota kuvakaappaus (`screencapture -l`). Sivupalkissa näkyvät Inbox, My issues, Workspace-osio ja alueet.
- [ ] **Step 4:** `git commit -m "Line4r.app: runko ja sivupalkki"`

### Task 9: Issue-listat (My issues, alueen issuet, Cycles)

**Files:**
- Create: `Components/StatusIcon.swift`, `PriorityIcon.swift`, `Chip.swift`, `IssueRow.swift`, `Views/MyIssuesView.swift`, `AreaIssuesView.swift`, `CyclesView.swift`

**Interfaces:**
- Consumes: `myIssues`, `areaIssues`, `cycles` ja `IssueNode` (Task 4).
- Produces: `IssueRow(node: IssueNode, depth: Int)`, `IssueListView(groups: [IssueGroup])` (käytetään uudelleen kaikissa issue-listoissa).
- Ulkoasu mallikuvan mukaan: välilehdet Active, Backlog ja All ovat pillereitä otsikkopalkissa, ryhmän otsikossa näkyvät tilaikoni, nimi ja lukumäärä, ja rivillä ovat järjestyksessä prioriteetti, tunniste (harmaa, tasalevyiset numerot), tilaikoni, otsikko, chipit oikealla ja päivämäärä. StatusIcon piirretään Canvasilla: todo on tyhjä ympyrä, inProgress puolikas, inReview kolme neljännestä, done täytetty ympyrä ja ✓, canceled ympyrä ja ✕. Hover-korostus tehdään ilman animaatioviivettä. Lista on `LazyVStack`-pohjainen.
- [ ] **Step 1:** Toteuta komponentit ja näkymät.
- [ ] **Step 2:** Lisää `#Preview` IssueRow-komponentille ja ryhmälle. Esimerkkidata: pitkä otsikko, 3 labelia ja alaissue.
- [ ] **Step 3:** Rakenna, ja käynnistä sovellus testikannalla, jossa on 3 aluetta ja 30 issueta (pieni seed-skripti `swift run` -työkalun tai MCP-työkalun kautta). Ota kuvakaappaus vaaleassa ja tummassa tilassa. Vertaa mallikuvaan: rivit eivät katkea, chipit eivät mene päällekkäin ja vieritys on sulava.
- [ ] **Step 4:** `git commit -m "Line4r.app: issue-listat"`

### Task 10: Projects, Shaping ja projektinäkymä

**Files:**
- Create: `Components/ProgressRing.swift`, `MarkdownView.swift`, `Views/ProjectsView.swift`, `ShapingView.swift`, `ProjectDetailView.swift`, `DocView.swift`

**Interfaces:**
- Consumes: `projectRows`, `shapingRows`, `comments(projectId:)` ja `docs`.
- Produces: `MarkdownView(markdown: String)`. Tuetut elementit ovat otsikot `#`–`###`, kappaleet, listat (myös `- [ ]`), lainaukset, koodilohkot ja inline-muotoilut `AttributedString(markdown:)`-rakentajan kautta.
- ProjectsView on `Table`, jonka sarakkeet ovat Nimi (ikoni ja alue), Eteneminen (rengas ja "3/8"), Tila, Appetite ja Target. ShapingView näyttää valmiuden muodossa "4/7 osiota". ProjectDetailView sisältää briefin MarkdownView-näkymänä, issuelistan (IssueListView), päätökset ja ominaisuuspaneelin.
- [ ] **Step 1:** Toteuta.
- [ ] **Step 2:** Rakenna ja ota kuvakaappaukset testikannalla (projekti, jossa on täysi brief, ja projekti, jonka brief on puolivalmis).
- [ ] **Step 3:** `git commit -m "Line4r.app: projektit ja shaping"`

### Task 11: Issue-näkymä, muokkaus, Inbox, ⌘K ja pikanäppäimet

**Files:**
- Create: `Views/IssueDetailView.swift`, `InboxView.swift`, `Sheets/NewIssueSheet.swift`, `NewProjectSheet.swift`, `NewAreaSheet.swift`, `CommandPalette.swift`
- Modify: `AppModel.swift` (muokkaustoiminnot)

**Interfaces:**
- Consumes: `updateIssue`, `createIssue`, `createProject`, `createArea`, `addComment`, `inbox`, `markInboxRead` ja `search`.
- Produces: `AppModel`-metodit `setStatus(_:for:)`, `setPriority`, `setProject`, `setCycle`, `createIssue(...)`, `createProject(...)`, `createArea(...)` ja `comment(...)`. Kaikki kirjoitukset tehdään tekijällä `.sami`. Muokkaukset päivittyvät näkymään optimistisesti ja vahvistetaan reloadilla.
- Issue-näkymä: otsikko ja kuvaus (MarkdownView, jonka "Muokkaa" vaihtaa TextEditoriksi), alaissuet, kommentit (Clauden kommenteissa on merkki, ja decision- ja progress-kommenteilla on omat tyylinsä) sekä oikealla ominaisuuspaneeli valikoineen.
- Pikanäppäimet: C = uusi issue, ⌘K = paletti (haku ja siirtyminen), J/K = liiku listassa, Enter = avaa, S = tilavalikko, P = prioriteettivalikko, Esc = takaisin. Sheetit avautuvat ja sulkeutuvat järjestelmän animaatiolla, ja reduced motion -asetusta kunnioitetaan.
- Inboxin avaaminen kutsuu `markInboxRead()`, ja sivupalkin merkki nollautuu.
- [ ] **Step 1:** Toteuta.
- [ ] **Step 2:** Rakenna ja testaa käsin testikannalla: luo issue C:llä, vaihda tilaa S:llä, lisää kommentti ja hae ⌘K:lla "pääsiäinen". Aja samalla `line4r-mcp`:llä `create_issue` ja varmista, että uusi issue ilmestyy avoimeen sovellukseen alle sekunnissa ja Inboxin merkki kasvaa.
- [ ] **Step 3:** `git commit -m "Line4r.app: issue-näkymä, muokkaus, Inbox ja ⌘K"`

### Task 12: Käyttöönotto ja Node-version poisto

**Files:**
- Modify: `README.md` (natiivi versio, rakentaminen ja MCP), `scripts/build-native.sh`
- Move: `server.js`, `mcp-server.js`, `public/`, `package.json`, `scripts/install-mac-app.sh`, `scripts/smoke-test.js` ja `docs/API.md` kansioon `legacy/`

- [ ] **Step 1:** `bash scripts/build-native.sh`. Asennus menee `~/Applications/Line4r.app`-kansioon ja korvaa Node-käynnistimen. Ota vanha talteen tiedostoon `~/Applications/Line4r-node.app.bak`.
- [ ] **Step 2:** Pysäytä ja poista LaunchAgent: `launchctl bootout gui/$(id -u)/com.line4r.server` ja poista `~/Library/LaunchAgents/com.line4r.server.plist`.
- [ ] **Step 3:** Käynnistä sovellus oikealla datalla. Tarkista, että tuonti on tehty: Ihmi, Arkimatka, Sisu ja YouTube sekä IHM-1 näkyvät.
- [ ] **Step 4:** Vaihda MCP: `claude mcp remove line4r --scope user && claude mcp add line4r --scope user -- ~/Applications/Line4r.app/Contents/MacOS/line4r-mcp`. Tarkista `claude mcp list` → line4r: Connected.
- [ ] **Step 5:** Siirrä Node-tiedostot `legacy/`-kansioon ja päivitä README.
- [ ] **Step 6:** `git commit -m "Natiivi Line4r käyttöön, Node-versio legacy/-kansioon"`
