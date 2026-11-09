import PajaCore
import SwiftUI

/// Yhden alueen issuet välilehden mukaan.
struct AreaIssuesView: View {
    var areaId: String
    @Environment(AppModel.self) private var model
    @State private var tab: IssueTab = .active
    @State private var state = IssueLoadState()

    var body: some View {
        VStack(spacing: 0) {
            TabPills(tabs: IssueTab.pills, selection: $tab)
            // Toisen alueen vanhaa listaa ei näytetä, kun alue vaihtuu.
            IssueLoadContent(state: state, emptyTitle: tab == .backlog ? "Backlog on tyhjä" : "Ei issueita",
                             scope: areaId)
        }
        .task(id: IssueLoadKey(tab: tab, revision: model.revision, scope: areaId)) {
            let store = model.store, tab = tab, areaId = areaId
            let loaded = await IssueLoadState.load(previous: state, scope: areaId) {
                try store.areaIssues(areaId: areaId, tab: tab)
            }
            guard !Task.isCancelled else { return }
            state = loaded
        }
    }
}
