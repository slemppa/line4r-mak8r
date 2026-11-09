import PajaCore
import SwiftUI

/// Cycles: nykyinen ja tulevat cyclet sekä niiden issuet tilan mukaan ryhmiteltynä.
struct CyclesView: View {
    @Environment(AppModel.self) private var model
    @State private var sections: [CycleSection]?
    @State private var error: String?
    /// Done- ja Canceled-ryhmät ovat oletuksena kiinni.
    @State private var collapsed: Set<String> = []
    @State private var collapsedDefaultsApplied: Set<String> = []

    var body: some View {
        Group {
            if let error, sections == nil {
                EmptyListView(title: "Lataus epäonnistui: \(error)", systemImage: "exclamationmark.triangle")
            } else if let sections {
                if sections.isEmpty {
                    EmptyListView(title: "Ei nykyistä eikä tulevia cyclejä",
                                  systemImage: "arrow.trianglehead.2.clockwise.rotate.90")
                } else {
                    list(sections)
                }
            } else {
                Color.clear
            }
        }
        .task(id: model.revision) {
            let store = model.store
            let result = await Task.detached(priority: .userInitiated) {
                Result { try CycleSection.load(store) }
            }.value
            guard !Task.isCancelled else { return }
            switch result {
            case .success(let loaded):
                for section in loaded where !collapsedDefaultsApplied.contains(section.id) {
                    collapsedDefaultsApplied.insert(section.id)
                    collapsed.insert(section.keyPrefix + IssueStatus.done.rawValue)
                    collapsed.insert(section.keyPrefix + IssueStatus.canceled.rawValue)
                }
                sections = loaded
                error = nil
            case .failure(let failure):
                error = "\(failure)"
            }
        }
    }

    private func list(_ sections: [CycleSection]) -> some View {
        ScrollView {
            LazyVStack(spacing: 0) {
                ForEach(sections) { section in
                    CycleHeader(section: section)
                    if section.groups.isEmpty {
                        Text("Ei issueita tässä cyclessä")
                            .font(Theme.rowFont)
                            .foregroundStyle(.tertiary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 12)
                            .frame(height: Theme.rowHeight)
                    } else {
                        IssueGroupRows(groups: section.groups, areas: model.areasById, collapsed: $collapsed,
                                       keyPrefix: section.keyPrefix, showsCycle: false)
                    }
                }
            }
            .padding(.horizontal, 8)
            .padding(.bottom, 12)
        }
        .preference(key: VisibleIssuesKey.self, value: sections.flatMap {
            IssueGroupRows.visibleIssues($0.groups, collapsed: collapsed, keyPrefix: $0.keyPrefix)
        })
    }
}

/// Cyclen otsikko: nimi, nykyinen/tuleva, aikaväli ja eteneminen.
private struct CycleHeader: View {
    var section: CycleSection

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "arrow.trianglehead.2.clockwise.rotate.90")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(section.isCurrent ? AnyShapeStyle(Theme.accent) : AnyShapeStyle(.secondary))
            Text(section.cycle.name)
                .font(.system(size: 14, weight: .semibold))
            Text(section.isCurrent ? "Nykyinen" : "Tuleva")
                .font(Theme.smallFont.weight(.medium))
                .foregroundStyle(section.isCurrent ? AnyShapeStyle(Theme.accent) : AnyShapeStyle(.secondary))
                .padding(.horizontal, 7)
                .frame(height: 18)
                .background(section.isCurrent ? Theme.accent.opacity(0.12) : Theme.selectedPillBackground,
                            in: Capsule())
            Text(section.dateRange)
                .font(Theme.smallFont.monospacedDigit())
                .foregroundStyle(.secondary)
            Spacer(minLength: 8)
            if section.total > 0 {
                ProgressBar(fraction: Double(section.done) / Double(section.total))
                    .frame(width: 80, height: 5)
                Text("\(section.done)/\(section.total)")
                    .font(Theme.smallFont.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
        }
        .lineLimit(1)
        .padding(.horizontal, 12)
        .padding(.top, 16)
        .padding(.bottom, 6)
        .accessibilityElement(children: .combine)
    }
}

/// Ohut etenemispalkki (malli: Projects-taulukon palkki).
private struct ProgressBar: View {
    var fraction: Double

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule().fill(Theme.selectedPillBackground)
                Capsule().fill(Theme.accent)
                    .frame(width: proxy.size.width * min(max(fraction, 0), 1))
            }
        }
    }
}

/// Yhden cyclen data näyttöä varten.
struct CycleSection: Identifiable, Sendable {
    var cycle: Cycle
    var isCurrent: Bool
    var groups: [IssueGroup]
    /// Valmiit / kaikki ilman peruttuja.
    var done: Int
    var total: Int

    var id: String { cycle.id }
    var keyPrefix: String { cycle.id + "/" }

    var dateRange: String {
        "\(DisplayDate.short(cycle.startsOn) ?? cycle.startsOn) – \(DisplayDate.short(cycle.endsOn) ?? cycle.endsOn)"
    }

    /// Nykyinen ja tulevat cyclet; issuet haetaan kerran ja jaetaan cyclen mukaan.
    static func load(_ store: Store) throws -> [CycleSection] {
        let today = DisplayDate.today()
        let current = try store.currentCycle()
        let cycles = try store.cycles().filter { $0.endsOn >= today }
        guard !cycles.isEmpty else { return [] }
        let all = try store.myIssues(tab: .all)
        return cycles.map { cycle in
            let groups = regroup(all, cycleId: cycle.id)
            let nodes = groups.flatMap { IssueGroupRows.flatten($0.issues) }.map(\.node)
            return CycleSection(cycle: cycle, isCurrent: cycle.id == current?.id, groups: groups,
                                done: nodes.filter { $0.issue.status == .done }.count,
                                total: nodes.filter { $0.issue.status != .canceled }.count)
        }
    }

    /// Poimii cyclen issuet koko puusta ja rakentaa puun uudelleen niiden kesken: alaissue,
    /// jonka yläissue ei ole samassa cyclessä, näkyy ylimmällä tasolla.
    static func regroup(_ groups: [IssueGroup], cycleId: String) -> [IssueGroup] {
        let picked = groups.flatMap { IssueGroupRows.flatten($0.issues) }.map(\.node)
            .filter { $0.issue.cycleId == cycleId }
            .map { node -> IssueNode in var node = node; node.children = []; return node }
        let present = Set(picked.map(\.id))
        var childrenOf: [String: [IssueNode]] = [:]
        var roots: [IssueNode] = []
        for node in picked {
            if let parent = node.issue.parentId, present.contains(parent) {
                childrenOf[parent, default: []].append(node)
            } else {
                roots.append(node)
            }
        }
        func attach(_ node: IssueNode, depth: Int) -> IssueNode {
            var node = node
            if depth < 32 { node.children = (childrenOf[node.id] ?? []).map { attach($0, depth: depth + 1) } }
            return node
        }
        let tree = roots.map { attach($0, depth: 0) }
        // `IssueGroup`illa ei ole julkista alustajaa: käytetään lähteen ryhmiä pohjana. Jokainen
        // cyclen issue on jossakin lähteen ryhmässä, joten tila löytyy aina.
        return groups.compactMap { group in
            var group = group
            group.issues = tree.filter { $0.issue.status == group.status }
            return group.issues.isEmpty ? nil : group
        }
    }
}
