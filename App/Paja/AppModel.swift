import Foundation
import PajaCore
import Observation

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
        func count(_ nodes: [IssueNode]) -> Int { nodes.reduce(0) { $0 + 1 + count($1.children) } }
        return SidebarSnapshot(
            areas: try store.areas(),
            unreadInbox: try store.unreadInboxCount(),
            myIssuesCount: try store.myIssues(tab: .active).reduce(0) { $0 + count($1.issues) },
            shapingCount: try store.shapingRows().count,
            currentCycle: try store.currentCycle())
    }
}

/// Sovelluksen tila. Kaikki kyselyt ajetaan taustasäikeessä; näkymät lukevat vain valmiita arvoja.
@MainActor @Observable
final class AppModel {
    var selection: SidebarItem = .myIssues
    var areas: [Area] = []
    var unreadInbox = 0
    var myIssuesCount = 0
    var shapingCount = 0
    var currentCycle: Cycle?
    /// Sivupalkissa auki olevat alueet.
    var expandedAreas: Set<String> = []
    /// Uuden alueen sheet (toteutetaan Taskissa 11).
    var isCreatingArea = false
    /// Viimeisimmän latauksen virhe käyttäjälle näytettäväksi.
    var loadError: String?
    /// Kasvaa jokaisen onnistuneen latauksen jälkeen. Näkymät lataavat oman datansa
    /// uudelleen, kun arvo muuttuu (`.task(id:)`).
    var revision = 0

    let store: Store

    @ObservationIgnored private var observer: ChangeObserver?
    @ObservationIgnored private var reloadGeneration = 0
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

    /// Avaa tietokannan. Virhe näytetään käynnistysnäkymässä.
    static func open() throws -> AppModel {
        AppModel(store: try Store(path: databasePath()))
    }

    var selectedArea: Area? {
        selection.areaId.flatMap { id in areas.first { $0.id == id } }
    }

    /// Ajetaan kerran, kun ikkuna tulee näkyviin: vanhan datan tuonti, ensimmäinen lataus ja
    /// muutosten kuuntelu.
    func start() async {
        guard !started else { return }
        started = true
        let store = store
        let jsonPath = LegacyImport.defaultLegacyPath
        let importError: String? = await Task.detached(priority: .userInitiated) {
            guard FileManager.default.fileExists(atPath: jsonPath) else { return nil }
            do {
                _ = try LegacyImport.run(jsonPath: jsonPath, into: store)
                return nil
            } catch {
                return "Vanhan datan tuonti epäonnistui: \(error)"
            }
        }.value

        observer = ChangeObserver(store: store) { [weak self] in
            Task { @MainActor in await self?.reload() }
        }
        await reload()
        if let importError { loadError = importError }
    }

    /// Lataa näkymädatan taustasäikeessä ja vie tuloksen pääsäikeeseen. Jos uusi lataus
    /// alkaa ennen kuin edellinen valmistuu, vanhan tulos hylätään.
    func reload() async {
        reloadGeneration += 1
        let generation = reloadGeneration
        let store = store
        let result = await Task.detached(priority: .userInitiated) {
            Result { try SidebarSnapshot.load(store) }
        }.value
        guard generation == reloadGeneration else { return }
        switch result {
        case .success(let snapshot):
            areas = snapshot.areas
            unreadInbox = snapshot.unreadInbox
            myIssuesCount = snapshot.myIssuesCount
            shapingCount = snapshot.shapingCount
            currentCycle = snapshot.currentCycle
            loadError = nil
            revision += 1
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
