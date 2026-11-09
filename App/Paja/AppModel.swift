import Foundation
import PajaCore
import Observation
import SwiftUI

/// Sivupalkin valinta.
enum SidebarItem: Hashable {
    case inbox, myIssues, projects, shaping, cycles
    case areaIssues(String)
    case areaProjects(String)
    case areaDocs(String)

    /// Alue, johon valinta kuuluu.
    var areaId: String? {
        switch self {
        case .areaIssues(let id), .areaProjects(let id), .areaDocs(let id): id
        default: nil
        }
    }
}

/// Sivupalkin data yhtenä tilannekuvana. Ladataan taustasäikeessä.
struct SidebarSnapshot: Sendable {
    var areas: [Area]
    var unreadInbox: Int
    var myIssuesCount: Int
    var shapingCount: Int
    var currentCycle: Cycle?

    static func load(_ store: Store) throws -> SidebarSnapshot {
        SidebarSnapshot(
            areas: try store.areas(),
            unreadInbox: try store.unreadInboxCount(),
            myIssuesCount: try store.issueCount(tab: .active),
            shapingCount: try store.shapingRows().count,
            currentCycle: try store.currentCycle())
    }
}

/// Sovelluksen tila. Kaikki kyselyt ajetaan taustasäikeessä; näkymät lukevat vain valmiita arvoja.
@MainActor @Observable
final class AppModel {
    /// Sivupalkin valinta. Vaihto tyhjentää navigointipinon ja listan valinnan.
    var selection: SidebarItem = .myIssues {
        didSet {
            guard selection != oldValue else { return }
            path = []
            listSelection = nil
        }
    }
    /// Avatut näkymät sivupalkin valinnan päällä (issue, projekti, dokumentti). Esc palaa.
    var path: [RouteEntry] = []
    /// Listan näppäimistövalinta (J/K, Enter).
    var listSelection: String?
    /// Näkyvän listan issuet järjestyksessä (J/K). Listanäkymät julkaisevat ne preferenssinä.
    var visibleIssues: [Issue] = []
    /// Auki oleva sheet.
    var sheet: ActiveSheet?
    /// ⌘K-paletti.
    var isPaletteOpen = false
    /// Tila- tai prioriteettivalikko (S / P).
    var picker: QuickPicker?
    /// Optimistiset muokkaukset issuen id:n mukaan, kunnes uusi data on ladattu.
    var edits: [String: OptimisticEdit] = [:]
    /// Viimeisimmän kirjoituksen virhe.
    var actionError: String?
    /// Avoimen issuenäkymän issue (S/P ja uuden issuen oletukset). Issuenäkymä asettaa.
    var openIssue: Issue?
    /// Avoimen projektinäkymän alue (uuden issuen oletus). Projektinäkymä asettaa.
    var openProjectAreaId: String?
    var areas: [Area] = []
    var unreadInbox = 0
    var myIssuesCount = 0
    var shapingCount = 0
    var currentCycle: Cycle?
    /// Sivupalkissa auki olevat alueet.
    var expandedAreas: Set<String> = []
    /// Uuden alueen sheet (sivupalkin plus-painike).
    var isCreatingArea: Bool {
        get { if case .newArea = sheet { true } else { false } }
        set { sheet = newValue ? .newArea : (isCreatingArea ? nil : sheet) }
    }
    /// Viimeisimmän latauksen virhe käyttäjälle näytettäväksi.
    var loadError: String?
    /// Kasvaa jokaisen onnistuneen latauksen jälkeen. Näkymät lataavat oman datansa
    /// uudelleen, kun arvo muuttuu (`.task(id:)`).
    var revision = 0

    let store: Store

    @ObservationIgnored private var observer: ChangeObserver?
    /// Käynnissä oleva sivupalkin lataus; uusi lataus peruu edellisen.
    @ObservationIgnored private var reloadTask: Task<Void, Never>?
    @ObservationIgnored private var started = false

    init(store: Store) {
        self.store = store
    }

    /// Tietokannan polku: `PAJA_DB`, jos asetettu (kehitys ja testit), muuten oletuspolku.
    nonisolated static func databasePath(environment: [String: String] = ProcessInfo.processInfo.environment) -> String {
        if let path = environment["PAJA_DB"]?.trimmingCharacters(in: .whitespaces), !path.isEmpty {
            return (path as NSString).expandingTildeInPath
        }
        return Store.defaultPath()
    }

    /// Avaa tietokannan taustasäikeessä (yhteys ja migraatiot eivät jumita käynnistystä).
    /// Virhe näytetään käynnistysnäkymässä.
    static func open() async throws -> AppModel {
        let path = databasePath()
        let store = try await Task.detached(priority: .userInitiated) { try Store(path: path) }.value
        return AppModel(store: store)
    }

    var selectedArea: Area? {
        selection.areaId.flatMap { id in areas.first { $0.id == id } }
    }

    /// Ajetaan kerran, kun ikkuna tulee näkyviin: vanhan datan tuonti, ensimmäinen lataus ja
    /// muutosten kuuntelu. Vanha data tuodaan vain oletuskantaan, ei `PAJA_DB`-kantoihin.
    func start() async {
        guard !started else { return }
        started = true
        let store = store
        let jsonPath = LegacyImport.defaultLegacyPath
        let importsLegacy = LegacyImport.appliesTo(databasePath: store.path)
        let importError: String? = await Task.detached(priority: .userInitiated) {
            guard importsLegacy, FileManager.default.fileExists(atPath: jsonPath) else { return nil }
            do {
                _ = try LegacyImport.run(jsonPath: jsonPath, into: store)
                return nil
            } catch {
                return "Vanhan datan tuonti epäonnistui: \(error)"
            }
        }.value

        // Kuuntelijan alustus lukee tietokantaa: tehdään taustasäikeessä.
        observer = await Task.detached(priority: .userInitiated) { [weak self] in
            ChangeObserver(store: store) { [weak self] in
                Task { @MainActor in await self?.reload() }
            }
        }.value
        await reload()
        if let importError { loadError = importError }
    }

    /// Muutoksen jälkeen: `revision` kasvaa heti, jolloin näkymät alkavat ladata omaa dataansa
    /// samaan aikaan kuin sivupalkki. Uusi lataus peruu edellisen, ja peruttu tulos hylätään.
    func reload() async {
        reloadTask?.cancel()
        revision += 1
        let task = Task { await loadSidebar() }
        reloadTask = task
        await task.value
    }

    private func loadSidebar() async {
        let store = store
        let result = await Task.detached(priority: .userInitiated) {
            Result { try SidebarSnapshot.load(store) }
        }.value
        guard !Task.isCancelled else { return }
        switch result {
        case .success(let snapshot):
            areas = snapshot.areas
            unreadInbox = snapshot.unreadInbox
            myIssuesCount = snapshot.myIssuesCount
            shapingCount = snapshot.shapingCount
            currentCycle = snapshot.currentCycle
            loadError = nil
            // Valittu alue on voitu arkistoida toisaalla.
            if let id = selection.areaId, !snapshot.areas.contains(where: { $0.id == id }) {
                selection = .myIssues
            }
        case .failure(let error):
            loadError = "\(error)"
        }
    }

    func toggleArea(_ id: String) {
        if expandedAreas.contains(id) { expandedAreas.remove(id) } else { expandedAreas.insert(id) }
    }
}

// MARK: - Navigointi

/// Navigointipinon kohde.
enum Route: Hashable {
    case issue(String)
    case project(String)
    case doc(Doc, crumbs: [String])
}

struct RouteEntry: Hashable {
    var route: Route
    /// Edellisen näkymän nimi takaisin-painikkeen ohjeeseen.
    var backTitle: String
}

/// Sheetit. Uuden issuen oletusarvot tulevat avausnäkymästä.
enum ActiveSheet: Identifiable, Hashable {
    case newIssue(NewIssueContext)
    case newProject(areaId: String?)
    case newArea

    var id: String {
        switch self {
        case .newIssue: "issue"
        case .newProject: "project"
        case .newArea: "area"
        }
    }
}

struct NewIssueContext: Hashable {
    var areaId: String?
    var projectId: String?
    var parentId: String?
    var status: IssueStatus = .todo
}

/// Pikavalikko valitulle issuelle.
enum QuickPicker: Hashable, Identifiable {
    case status(Issue)
    case priority(Issue)

    var id: String {
        switch self {
        case .status(let issue): "status-" + issue.id
        case .priority(let issue): "priority-" + issue.id
        }
    }
}

/// Näkymään heti päivitetty arvo. Käytetään vain niin kauan kuin näkymän data on edelleen
/// muokkausta edeltävä (`updatedAt` sama), joten uuden datan tullessa se ohitetaan itsestään.
struct OptimisticEdit: Hashable, Sendable {
    var baseUpdatedAt: String
    var status: IssueStatus?
    var priority: Priority?
}

extension Issue {
    /// Issue optimistisella muokkauksella, jos muokkaus koskee tätä versiota.
    func applying(_ edit: OptimisticEdit?) -> Issue {
        guard let edit, edit.baseUpdatedAt == updatedAt else { return self }
        var issue = self
        if let status = edit.status { issue.status = status }
        if let priority = edit.priority { issue.priority = priority }
        return issue
    }
}

extension AppModel {
    func open(_ route: Route, backTitle: String) {
        if path.last?.route == route { return }
        path.append(RouteEntry(route: route, backTitle: backTitle))
    }

    func back() {
        if !path.isEmpty { path.removeLast() }
    }

    /// Sivupalkin kohteen otsikko (takaisin-painike, murupolut).
    var selectionTitle: String {
        switch selection {
        case .inbox: "Inbox"
        case .myIssues: "My issues"
        case .projects, .areaProjects: "Projects"
        case .shaping: "Shaping"
        case .cycles: "Cycles"
        case .areaIssues: "Issues"
        case .areaDocs: "Docs"
        }
    }

    /// J/K: siirtää listan valintaa. Ilman valintaa J valitsee ensimmäisen ja K viimeisen.
    func moveListSelection(by offset: Int) {
        let ids = visibleIssues.map(\.id)
        guard !ids.isEmpty else { return }
        if let current = listSelection, let index = ids.firstIndex(of: current) {
            listSelection = ids[min(max(index + offset, 0), ids.count - 1)]
        } else {
            listSelection = offset > 0 ? ids.first : ids.last
        }
    }

    /// Issue, johon S ja P kohdistuvat: avattu issue tai listan valinta.
    var targetIssue: Issue? {
        if let top = path.last {
            if case .issue(let id) = top.route { return openIssue?.id == id ? openIssue : nil }
            return listSelection.flatMap { id in visibleIssues.first { $0.id == id } }
        }
        return listSelection.flatMap { id in visibleIssues.first { $0.id == id } }
    }

    /// Uuden issuen oletukset avoimen näkymän mukaan.
    var newIssueContext: NewIssueContext {
        var context = NewIssueContext(areaId: selection.areaId)
        if let top = path.last {
            switch top.route {
            case .issue:
                if let issue = openIssue { context.areaId = issue.areaId; context.projectId = issue.projectId }
            case .project(let id):
                context.projectId = id
                context.areaId = openProjectAreaId ?? context.areaId
            case .doc: break
            }
        }
        return context
    }
}

// MARK: - Muokkaus

extension AppModel {
    func setStatus(_ status: IssueStatus, for issue: Issue) {
        guard status != issue.status else { return }
        var patch = IssuePatch()
        patch.status = status
        edit(issue, OptimisticEdit(baseUpdatedAt: issue.updatedAt, status: status), patch: patch)
    }

    func setPriority(_ priority: Priority, for issue: Issue) {
        guard priority != issue.priority else { return }
        var patch = IssuePatch()
        patch.priority = priority
        edit(issue, OptimisticEdit(baseUpdatedAt: issue.updatedAt, priority: priority), patch: patch)
    }

    func setProject(_ projectId: String?, for issue: Issue) {
        var patch = IssuePatch()
        patch.projectId = .some(projectId)
        update(issue.id, patch)
    }

    func setCycle(_ cycleId: String?, for issue: Issue) {
        var patch = IssuePatch()
        patch.cycleId = .some(cycleId)
        update(issue.id, patch)
    }

    func setLabels(_ labelIds: [String], for issue: Issue) {
        var patch = IssuePatch()
        patch.labelIds = labelIds
        update(issue.id, patch)
    }

    func setTitle(_ title: String, for issue: Issue) {
        let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty, title != issue.title else { return }
        var patch = IssuePatch()
        patch.title = title
        update(issue.id, patch)
    }

    func setDescription(_ description: String, for issue: Issue) {
        guard description != issue.description else { return }
        var patch = IssuePatch()
        patch.description = description
        update(issue.id, patch)
    }

    @discardableResult
    func createIssue(areaId: String, title: String, description: String, status: IssueStatus, priority: Priority,
                     projectId: String?, parentId: String?) async -> Issue? {
        await perform { store in
            try store.createIssue(areaId: areaId, title: title, description: description, status: status,
                                  priority: priority, projectId: projectId, parentId: parentId, by: .sami)
        }
    }

    @discardableResult
    func createProject(areaId: String, name: String, status: ProjectStatus, appetite: String?,
                       targetDate: String?) async -> Project? {
        await perform { store in
            try store.createProject(areaId: areaId, name: name, status: status, appetite: appetite,
                                    targetDate: targetDate, by: .sami)
        }
    }

    @discardableResult
    func createArea(name: String, key: String, color: String, icon: String) async -> Area? {
        await perform { store in try store.createArea(name: name, key: key, color: color, icon: icon, by: .sami) }
    }

    @discardableResult
    func comment(on issueId: String, body: String, kind: CommentKind) async -> Comment? {
        await perform { store in try store.addComment(issueId: issueId, projectId: nil, body: body, kind: kind, by: .sami) }
    }

    /// Inboxin avaus: kaikki Clauden muutokset luetuiksi. Merkki nollautuu heti.
    func markInboxRead() {
        unreadInbox = 0
        Task { await perform { try $0.markInboxRead() } }
    }

    /// Optimistinen muokkaus: näkymä päivittyy heti, kirjoitus taustasäikeessä ja vahvistus reloadilla.
    private func edit(_ issue: Issue, _ optimistic: OptimisticEdit, patch: IssuePatch) {
        var merged = optimistic
        if let previous = edits[issue.id], previous.baseUpdatedAt == issue.updatedAt {
            merged.status = optimistic.status ?? previous.status
            merged.priority = optimistic.priority ?? previous.priority
        }
        edits[issue.id] = merged
        if openIssue?.id == issue.id { openIssue = openIssue?.applying(merged) }
        let id = issue.id
        Task {
            let result = await perform { try $0.updateIssue(id, patch: patch, by: .sami) }
            if result == nil { edits[id] = nil; return }
            // Näkymät lataavat datansa revision muuttuessa; vanha muokkaus siivotaan sen jälkeen.
            try? await Task.sleep(for: .seconds(2))
            if edits[id] == merged { edits[id] = nil }
        }
    }

    private func update(_ id: String, _ patch: IssuePatch) {
        Task { await perform { try $0.updateIssue(id, patch: patch, by: .sami) } }
    }

    /// Ajaa kirjoituksen taustasäikeessä ja lataa näkymät uudelleen. Virhe näytetään bannerissa.
    private func perform<T: Sendable>(_ body: @escaping @Sendable (Store) throws -> T) async -> T? {
        let result = await store.loadInBackground(body)
        await reload()
        switch result {
        case .success(let value):
            actionError = nil
            return value
        case .failure(let error):
            actionError = "\(error)"
            return nil
        }
    }
}

// MARK: - Ympäristö

/// Rivin napautus avaa issuen.
struct OpenIssueAction: Sendable {
    var run: @MainActor @Sendable (String) -> Void
    @MainActor func callAsFunction(_ id: String) { run(id) }
}

extension EnvironmentValues {
    @Entry var openIssueAction: OpenIssueAction?
    @Entry var selectedIssueId: String?
    @Entry var issueEdits: [String: OptimisticEdit] = [:]
}

/// Näkyvän listan issuet järjestyksessä (J/K).
struct VisibleIssuesKey: PreferenceKey {
    static let defaultValue: [Issue] = []
    static func reduce(value: inout [Issue], nextValue: () -> [Issue]) { value += nextValue() }
}
