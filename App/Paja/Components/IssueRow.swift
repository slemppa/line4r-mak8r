import PajaCore
import SwiftUI

// MARK: - Rivi

/// Issuerivi: prioriteetti, tunniste, tila, otsikko, chipit oikealla ja päivämäärä.
/// `depth > 0` on alaissue; puun viivat piirtää `IssueListView`.
struct IssueRow: View {
    var node: IssueNode
    var depth: Int = 0
    /// Alue chipiksi (My issues ja Cycles); alueen omassa listassa `nil`.
    var area: Area?
    /// Näytetäänkö cyclechip (Cycles-näkymässä cycle on jo otsikossa).
    var showsCycle = true
    /// Näytetäänkö projektichip (projektinäkymässä projekti on jo otsikossa).
    var showsProject = true

    @Environment(\.openIssueAction) private var openIssue
    @Environment(\.selectedIssueId) private var selectedIssueId
    @Environment(\.issueEdits) private var edits

    nonisolated static let height: CGFloat = 36
    nonisolated static let indent: CGFloat = 26
    nonisolated static let leadingPadding: CGFloat = 12

    @State private var isHovered = false

    /// Issue optimistisine muokkauksineen.
    private var issue: Issue { node.issue.applying(edits[node.issue.id]) }

    var body: some View {
        let issue = issue
        let isSelected = selectedIssueId == issue.id
        HStack(spacing: 10) {
            PriorityIcon(priority: issue.priority)
            Text(node.issue.identifier)
                .font(Theme.rowFont.monospacedDigit())
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .frame(width: 62, alignment: .leading)
            StatusIcon(status: issue.status)
            Text(node.issue.title)
                .font(Theme.rowFont)
                .foregroundStyle(issue.status == .canceled ? .secondary : .primary)
                .lineLimit(1)
                .truncationMode(.tail)
                // Otsikolle jää aina vähintään tämä; chipit saavat loput ja karsiutuvat ensin.
                .frame(minWidth: 120, alignment: .leading)
            Spacer(minLength: 0)
            ViewThatFits(in: .horizontal) {
                chipRow(limit: .max)
                chipRow(limit: 3)
                chipRow(limit: 2)
                chipRow(limit: 1)
                Color.clear.frame(width: 0, height: 0)
            }
            .layoutPriority(1)
            Text(IssueRow.shortDate(node.issue.createdAt))
                .font(Theme.smallFont.monospacedDigit())
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .frame(width: 44, alignment: .trailing)
        }
        .padding(.leading, IssueRow.leadingPadding + CGFloat(depth) * IssueRow.indent)
        .padding(.trailing, 12)
        .frame(height: IssueRow.height)
        .background {
            if isSelected {
                RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Theme.accent.opacity(0.12))
            } else if isHovered {
                RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Theme.hoverBackground)
            }
        }
        .contentShape(Rectangle())
        .onTapGesture { openIssue?(node.issue.id) }
        // Korostus heti, ilman animaatiota.
        .onHover { hovering in
            var transaction = Transaction()
            transaction.disablesAnimations = true
            withTransaction(transaction) { isHovered = hovering }
        }
        .help(node.issue.title)
    }

    @ViewBuilder
    private func chipRow(limit: Int) -> some View {
        let chips = chipModels()
        HStack(spacing: 6) {
            ForEach(chips.prefix(limit)) { chip in
                Chip(text: chip.text, systemImage: chip.systemImage, dot: chip.dot, tint: chip.tint)
            }
        }
        .fixedSize()
    }

    private struct ChipModel: Identifiable {
        var id: String
        var text: String
        var systemImage: String?
        var dot: Color?
        var tint: Color?
    }

    /// Chipit tärkeysjärjestyksessä: kapeassa tilassa näytetään vain alku.
    private func chipModels() -> [ChipModel] {
        var chips: [ChipModel] = []
        let children = node.children
        if !children.isEmpty {
            let done = children.filter { $0.issue.status == .done }.count
            chips.append(ChipModel(id: "sub", text: "\(done)/\(children.count)",
                                   systemImage: "list.bullet.indent"))
        }
        let shownLabels = node.labels.prefix(2)
        for label in shownLabels {
            chips.append(ChipModel(id: "label-\(label.id)", text: label.name,
                                   dot: Theme.color(hex: label.color) ?? Color(nsColor: .tertiaryLabelColor)))
        }
        if node.labels.count > shownLabels.count {
            chips.append(ChipModel(id: "labels-more", text: "+\(node.labels.count - shownLabels.count)"))
        }
        if showsProject, let project = node.projectName {
            chips.append(ChipModel(id: "project", text: project, systemImage: "cube"))
        } else if let area {
            chips.append(ChipModel(id: "area", text: area.name, systemImage: Theme.areaSymbol(area.icon),
                                   tint: Theme.color(hex: area.color)))
        }
        if showsCycle, let cycle = node.cycleName {
            chips.append(ChipModel(id: "cycle", text: cycle,
                                   systemImage: "arrow.trianglehead.2.clockwise.rotate.90"))
        }
        if let due = node.issue.dueDate, let text = IssueRow.dayText(due) {
            let overdue = due < IssueRow.today && node.issue.status != .done && node.issue.status != .canceled
            chips.append(ChipModel(id: "due", text: text, systemImage: "calendar",
                                   tint: overdue ? .red : nil))
        }
        return chips
    }

    // MARK: Päivämäärät

    /// ISO-aikaleima → "9.11." paikallisessa ajassa.
    nonisolated static func shortDate(_ iso: String) -> String {
        let parsed = (try? Date(iso, strategy: Date.ISO8601FormatStyle(includingFractionalSeconds: true)))
            ?? (try? Date(iso, strategy: .iso8601))
        guard let date = parsed else { return "" }
        let c = Calendar.current.dateComponents([.day, .month], from: date)
        return "\(c.day ?? 0).\(c.month ?? 0)."
    }

    /// `YYYY-MM-DD` → "14.11."
    nonisolated static func dayText(_ day: String) -> String? {
        let parts = day.split(separator: "-")
        guard parts.count == 3, let m = Int(parts[1]), let d = Int(parts[2]) else { return nil }
        return "\(d).\(m)."
    }

    nonisolated static var today: String {
        let c = Calendar.current.dateComponents([.year, .month, .day], from: Date())
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }
}

// MARK: - Lista

/// Ryhmitelty issuelista (tila → issuet, alaissuet puuna). Käytetään kaikissa issuelistoissa.
struct IssueListView: View {
    var groups: [IssueGroup]
    /// Alueet tunnuksen mukaan; annettuna rivit näyttävät aluechipin.
    var areas: [String: Area] = [:]
    var emptyTitle = "Ei issueita"
    var emptySystemImage = "checkmark.circle"

    @State private var collapsed: Set<String> = []
    @Environment(\.selectedIssueId) private var selectedIssueId

    var body: some View {
        if groups.isEmpty {
            EmptyListView(title: emptyTitle, systemImage: emptySystemImage)
        } else {
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(spacing: 0) {
                        IssueGroupRows(groups: groups, areas: areas, collapsed: $collapsed)
                    }
                    .padding(.horizontal, 8)
                    .padding(.bottom, 12)
                }
                .scrollContentBackground(.hidden)
                .onChange(of: selectedIssueId) { _, id in
                    if let id { proxy.scrollTo(id) }
                }
            }
            .preference(key: VisibleIssuesKey.self, value: IssueGroupRows.visibleIssues(groups, collapsed: collapsed))
        }
    }
}

/// Ryhmien otsikot ja rivit ilman omaa pinoa, jotta useamman lähteen ryhmät (esim. cyclet)
/// voivat olla samassa `LazyVStack`issa.
struct IssueGroupRows: View {
    var groups: [IssueGroup]
    var areas: [String: Area] = [:]
    @Binding var collapsed: Set<String>
    /// Avainten etuliite, kun samassa listassa on useita ryhmäjoukkoja.
    var keyPrefix = ""
    var showsCycle = true
    var showsProject = true

    var body: some View {
        // Tunnisteena etuliite + tila: samassa `LazyVStack`issa voi olla useita ryhmäjoukkoja
        // (esim. kaksi cycleä), joissa on samat tilat, ja päällekkäiset id:t rikkovat listan.
        ForEach(groups.map { (keyPrefix + $0.status.rawValue, $0) }, id: \.0) { key, group in
            let isCollapsed = collapsed.contains(key)
            IssueGroupHeader(status: group.status, count: IssueGroupRows.count(group.issues),
                             isCollapsed: isCollapsed) {
                if isCollapsed { collapsed.remove(key) } else { collapsed.insert(key) }
            }
            if !isCollapsed {
                ForEach(IssueGroupRows.flatten(group.issues)) { entry in
                    IssueRow(node: entry.node, depth: entry.depth, area: areas[entry.node.issue.areaId],
                             showsCycle: showsCycle, showsProject: showsProject)
                        .overlay(alignment: .leading) { TreeLines(entry: entry) }
                        .id(entry.node.id)
                }
            }
        }
    }

    /// Avointen ryhmien issuet näyttöjärjestyksessä (J/K-navigointi).
    nonisolated static func visibleIssues(_ groups: [IssueGroup], collapsed: Set<String>,
                                          keyPrefix: String = "") -> [Issue] {
        groups.filter { !collapsed.contains(keyPrefix + $0.status.rawValue) }
            .flatMap { flatten($0.issues).map(\.node.issue) }
    }

    /// Solmut ja alaissuet yhteensä.
    nonisolated static func count(_ nodes: [IssueNode]) -> Int {
        nodes.reduce(0) { $0 + 1 + count($1.children) }
    }

    /// Puu riveiksi syvyyksineen. `continues[l]` kertoo, jatkuuko tason `l + 1` pystyviiva
    /// tämän rivin ohi (eli onko sillä tasolla vielä sisaruksia tulossa).
    nonisolated static func flatten(_ nodes: [IssueNode]) -> [TreeEntry] {
        var result: [TreeEntry] = []
        func walk(_ nodes: [IssueNode], depth: Int, continues: [Bool]) {
            for (index, node) in nodes.enumerated() {
                let isLast = index == nodes.count - 1
                result.append(TreeEntry(node: node, depth: depth, continues: continues, isLast: isLast))
                walk(node.children, depth: depth + 1, continues: depth == 0 ? [] : continues + [!isLast])
            }
        }
        walk(nodes, depth: 0, continues: [])
        return result
    }
}

struct TreeEntry: Identifiable {
    var node: IssueNode
    var depth: Int
    /// Ylempien tasojen (1...depth-1) pystyviivat.
    var continues: [Bool]
    var isLast: Bool

    var id: String { node.id }
}

/// Alaissuepuun viivat: pystyviiva yläissuen kohdalta ja lyhyt vaakaviiva riviin.
private struct TreeLines: View {
    var entry: TreeEntry

    var body: some View {
        if entry.depth > 0 {
            Canvas { context, size in
                let line = GraphicsContext.Shading.color(Theme.treeLine)
                let mid = size.height / 2
                func x(_ level: Int) -> CGFloat { 20 + CGFloat(level - 1) * IssueRow.indent + 0.5 }
                for (offset, continues) in entry.continues.enumerated() where continues {
                    let lx = x(offset + 1)
                    context.fill(Path(CGRect(x: lx - 0.5, y: 0, width: 1, height: size.height)), with: line)
                }
                let lx = x(entry.depth)
                let bottom = entry.isLast ? mid : size.height
                context.fill(Path(CGRect(x: lx - 0.5, y: 0, width: 1, height: bottom)), with: line)
                context.fill(Path(CGRect(x: lx, y: mid - 0.5, width: 8, height: 1)), with: line)
            }
            .frame(width: 20 + CGFloat(entry.depth) * IssueRow.indent)
            .allowsHitTesting(false)
        }
    }
}

/// Ryhmän otsikko: nuoli, tilaikoni, nimi ja lukumäärä. Napautus avaa tai sulkee ryhmän.
struct IssueGroupHeader: View {
    var status: IssueStatus
    var count: Int
    var isCollapsed: Bool
    var toggle: () -> Void

    var body: some View {
        Button(action: toggle) {
            HStack(spacing: 8) {
                Image(systemName: "chevron.down")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(.tertiary)
                    .rotationEffect(.degrees(isCollapsed ? -90 : 0))
                    .frame(width: 10)
                StatusIcon(status: status)
                Text(status.title)
                    .font(.system(size: 13, weight: .medium))
                Text("\(count)")
                    .font(Theme.rowFont.monospacedDigit())
                    .foregroundStyle(.secondary)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 12)
            .frame(height: 32)
            .background(Theme.groupHeaderBackground, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.top, 4)
        .padding(.bottom, 2)
        .accessibilityLabel("\(status.title), \(count) issueta")
        .accessibilityHint(isCollapsed ? "Avaa ryhmä" : "Sulje ryhmä")
    }
}

/// Hiljainen tyhjä tila listan keskellä.
struct EmptyListView: View {
    var title: String
    var systemImage: String

    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: systemImage)
                .font(.system(size: 26, weight: .light))
                .foregroundStyle(.tertiary)
            Text(title)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// Välilehtipillerit (Active / Backlog / All) otsikkopalkin alla.
struct TabPills<Tab: Hashable>: View {
    var tabs: [(Tab, String)]
    @Binding var selection: Tab

    var body: some View {
        HStack(spacing: 6) {
            ForEach(tabs, id: \.0) { tab, title in
                let isOn = tab == selection
                Button { selection = tab } label: {
                    Text(title)
                        .font(.system(size: 12.5, weight: isOn ? .medium : .regular))
                        .foregroundStyle(isOn ? .primary : .secondary)
                        .padding(.horizontal, 10)
                        .frame(height: 22)
                        .background(isOn ? Theme.selectedPillBackground : Theme.chipBackground, in: Capsule())
                        .overlay(Capsule().strokeBorder(isOn ? Theme.selectedPillBackground : Theme.chipBorder,
                                                        lineWidth: 0.5))
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(isOn ? .isSelected : [])
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 10)
        .padding(.bottom, 8)
    }
}

// MARK: - Esikatselu

/// Esikatselun data. Mallien alustajat eivät ole julkisia, joten data luodaan väliaikaiseen
/// tietokantaan julkisella `Store`-rajapinnalla ja luetaan samalla kyselyllä kuin sovelluksessa.
@MainActor
enum IssuePreviewData {
    static let groups: [IssueGroup] = (try? make()) ?? []

    private static func make() throws -> [IssueGroup] {
        let path = FileManager.default.temporaryDirectory
            .appendingPathComponent("paja-preview-\(UUID().uuidString).sqlite").path
        let store = try Store(path: path, notificationName: "com.paja.preview")
        let area = try store.createArea(name: "Sisu the Hedgehog", key: "SISU", color: "#f59e0b",
                                        icon: "pawprint", by: .sami)
        let project = try store.createProject(areaId: area.id, name: "Talviasu", status: .inProgress, by: .sami)
        let cycle = try store.createCycle(name: "Build A", startsOn: "2026-11-02", endsOn: "2026-11-15")
        let labels = try [("Design", "#ec4899"), ("Sisältö", "#3b82f6"), ("Kiire", "#ef4444")].map {
            try store.createLabel(name: $0.0, color: $0.1)
        }
        try store.createIssue(areaId: area.id, title: "Siilivideon ensimmäinen leikkaus", status: .inReview,
                              priority: .high, cycleId: cycle.id, by: .sami)
        let parent = try store.createIssue(
            areaId: area.id, title: "Talviasun luonnokset, joissa on hyvin pitkä otsikko joka ei mahdu riville",
            status: .inProgress, priority: .urgent, projectId: project.id, cycleId: cycle.id,
            labelIds: labels.map(\.id), dueDate: "2026-11-14", by: .sami)
        try store.createIssue(areaId: area.id, title: "Värivaihtoehdot huiville", status: .inProgress,
                              priority: .high, cycleId: cycle.id, parentId: parent.id, by: .sami)
        try store.createIssue(areaId: area.id, title: "Lumihiutaletausta", status: .inProgress,
                              priority: .medium, parentId: parent.id, by: .sami)
        try store.createIssue(areaId: area.id, title: "Varaa majoitus Kilpisjärvelle", status: .todo,
                              dueDate: "2026-11-01", by: .sami)
        try store.createIssue(areaId: area.id, title: "Thumbnail-testit kolmella versiolla", status: .todo,
                              priority: .low, labelIds: [labels[1].id], by: .sami)
        return try store.myIssues(tab: .active)
    }
}

#Preview("Rivi") {
    VStack(spacing: 0) {
        ForEach(IssueGroupRows.flatten(IssuePreviewData.groups.flatMap(\.issues)).prefix(3)) { entry in
            IssueRow(node: entry.node, depth: entry.depth)
        }
    }
    .padding(8)
    .frame(width: 820)
    .background(Theme.panelBackground)
}

#Preview("Ryhmät") {
    IssueListView(groups: IssuePreviewData.groups)
        .frame(width: 900, height: 420)
        .background(Theme.panelBackground)
}
