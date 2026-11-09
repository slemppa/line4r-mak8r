import PajaCore
import SwiftUI

/// My issues: kaikkien alueiden issuet välilehden mukaan.
struct MyIssuesView: View {
    @Environment(AppModel.self) private var model
    @State private var tab: IssueTab = .active
    @State private var state = IssueLoadState()

    var body: some View {
        VStack(spacing: 0) {
            TabPills(tabs: IssueTab.pills, selection: $tab)
            IssueLoadContent(state: state, areas: model.areasById,
                             emptyTitle: tab == .backlog ? "Backlog on tyhjä" : "Ei issueita")
        }
        .task(id: IssueLoadKey(tab: tab, revision: model.revision)) {
            let store = model.store, tab = tab
            let loaded = await IssueLoadState.load(previous: state) { try store.myIssues(tab: tab) }
            // Välilehti tai revisio on ehtinyt vaihtua: vanhentunut tulos ei saa korvata uutta.
            guard !Task.isCancelled else { return }
            state = loaded
        }
    }
}

// MARK: - Yhteiset apuvälineet issuelistoille

extension IssueTab {
    /// Välilehtipillerit spekin nimillä.
    static let pills: [(IssueTab, String)] = [(.active, "Active"), (.backlog, "Backlog"), (.all, "All")]
}

extension AppModel {
    /// Alueet tunnuksen mukaan (aluechipit).
    var areasById: [String: Area] {
        Dictionary(areas.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
    }
}

struct IssueLoadKey: Hashable {
    var tab: IssueTab
    var revision: Int
    var scope: String = ""
}

/// Listan lataustila. Uuden latauksen ajan näytetään edellinen tulos, jotta välilehden vaihto
/// ei välähdä tyhjänä.
struct IssueLoadState {
    var groups: [IssueGroup]?
    var error: String?
    /// Mihin rajaukseen (esim. alue) `groups` kuuluu.
    var scope: String = ""

    /// Ajaa kyselyn taustasäikeessä.
    static func load(previous: IssueLoadState, scope: String = "",
                     _ query: @escaping @Sendable () throws -> [IssueGroup]) async -> IssueLoadState {
        let result = await Task.detached(priority: .userInitiated) { Result { try query() } }.value
        switch result {
        case .success(let groups): return IssueLoadState(groups: groups, error: nil, scope: scope)
        case .failure(let error): return IssueLoadState(groups: previous.groups, error: "\(error)", scope: scope)
        }
    }
}

/// Lataustilan mukainen sisältö: virhe, lista tai (ensimmäisen latauksen ajan) tyhjä.
struct IssueLoadContent: View {
    var state: IssueLoadState
    var areas: [String: Area] = [:]
    var emptyTitle = "Ei issueita"
    /// Jos annettu, näytetään vain, kun tila kuuluu tähän rajaukseen.
    var scope: String?

    var body: some View {
        if let error = state.error, state.groups == nil {
            EmptyListView(title: "Lataus epäonnistui: \(error)", systemImage: "exclamationmark.triangle")
        } else if let groups = state.groups, scope == nil || scope == state.scope {
            IssueListView(groups: groups, areas: areas, emptyTitle: emptyTitle)
        } else {
            Color.clear
        }
    }
}
