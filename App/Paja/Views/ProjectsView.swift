import PajaCore
import SwiftUI

/// Projects-kohde: lista ja siitä avattava projektinäkymä. `areaId == nil` = kaikki alueet.
struct ProjectsScreen: View {
    var areaId: String?
    @State private var openProject: String?

    var body: some View {
        if let id = openProject {
            ProjectDetailView(projectId: id, backTitle: "Projects") { openProject = nil }
        } else {
            ProjectsView(areaId: areaId) { openProject = $0 }
        }
    }
}

/// Projektitaulukko: Nimi, Eteneminen, Tila, Appetite ja Target.
struct ProjectsView: View {
    var areaId: String?
    var onOpen: (String) -> Void

    @Environment(AppModel.self) private var model
    @State private var filter: ProjectFilter = .all
    @State private var rows: [ProjectRow]?
    @State private var error: String?
    @State private var selection: String?

    var body: some View {
        VStack(spacing: 0) {
            PanelHeader(crumbs: crumbs, title: "Projects")
            TabPills(tabs: ProjectFilter.pills, selection: $filter)
            content
        }
        .task(id: ProjectLoadKey(scope: areaId ?? "", revision: model.revision)) {
            let areaId = areaId
            switch await model.store.loadInBackground({ try $0.projectRows(areaId: areaId) }) {
            case .success(let value):
                rows = value; error = nil
                // Kehitys: `PAJA_OPEN_PROJECT=<nimi>` avaa projektin (kuvakaappaukset).
                if let name = ProcessInfo.processInfo.environment["PAJA_OPEN_PROJECT"],
                   let row = value.first(where: { $0.project.name == name }) {
                    onOpen(row.id)
                }
            case .failure(let failure): error = "\(failure)"
            }
        }
    }

    private var crumbs: [String] {
        if let areaId, let area = model.areasById[areaId] { return ["Paja", area.name] }
        return ["Paja"]
    }

    @ViewBuilder private var content: some View {
        if let rows {
            let visible = rows.filter { filter.includes($0.project.status) }
            if visible.isEmpty {
                EmptyListView(title: filter == .all ? "Ei projekteja" : "Ei projekteja tässä tilassa",
                              systemImage: "cube")
            } else {
                table(visible)
            }
        } else if let error {
            EmptyListView(title: "Lataus epäonnistui: \(error)", systemImage: "exclamationmark.triangle")
        } else {
            Color.clear
        }
    }

    private func table(_ rows: [ProjectRow]) -> some View {
        let areas = model.areasById
        return Table(rows, selection: $selection) {
            TableColumn("Nimi") { row in
                ProjectNameCell(row: row, area: areas[row.project.areaId], showsArea: areaId == nil)
            }
            .width(min: 200, ideal: 340)
            TableColumn("Eteneminen") { row in
                ProgressCell(done: row.done, total: row.total)
            }
            .width(min: 96, ideal: 130, max: 180)
            TableColumn("Tila") { row in
                HStack(spacing: 7) {
                    ProjectStatusIcon(status: row.project.status)
                    Text(row.project.status.title)
                }
                .font(Theme.rowFont)
                .foregroundStyle(.secondary)
            }
            .width(min: 96, ideal: 120, max: 150)
            TableColumn("Appetite") { row in
                if let appetite = row.project.appetite, !appetite.isEmpty {
                    Chip(text: appetite, systemImage: "hourglass")
                } else {
                    Dash()
                }
            }
            .width(min: 80, ideal: 110, max: 160)
            TableColumn("Target") { row in
                if let date = ShortDate.format(row.project.targetDate) {
                    Text(date)
                        .font(Theme.rowFont.monospacedDigit())
                        .foregroundStyle(targetIsLate(row) ? AnyShapeStyle(.red) : AnyShapeStyle(.secondary))
                } else {
                    Dash()
                }
            }
            .width(min: 64, ideal: 84, max: 110)
        }
        .tableStyle(.inset(alternatesRowBackgrounds: false))
        .scrollContentBackground(.hidden)
        .environment(\.defaultMinListRowHeight, 40)
        .onChange(of: selection) { _, id in
            guard let id else { return }
            selection = nil
            onOpen(id)
        }
    }

    private func targetIsLate(_ row: ProjectRow) -> Bool {
        guard let target = row.project.targetDate, row.project.status != .done,
              row.project.status != .canceled else { return false }
        return target.prefix(10) < IssueRow.today
    }
}

struct ProjectLoadKey: Hashable {
    var scope: String
    var revision: Int
}

/// Projects-näkymän välilehdet.
enum ProjectFilter: Hashable {
    case all, active, shaped, backlog

    static let pills: [(ProjectFilter, String)] = [
        (.all, "All"), (.active, "Active"), (.shaped, "Shaped"), (.backlog, "Backlog"),
    ]

    func includes(_ status: ProjectStatus) -> Bool {
        switch self {
        case .all: true
        case .active: status == .inProgress
        case .shaped: status == .shaped || status == .shaping
        case .backlog: status == .backlog
        }
    }
}

/// Alueen ikoni ja projektin nimi; kaikkien alueiden listassa myös alueen nimi.
struct ProjectNameCell: View {
    var row: ProjectRow
    var area: Area?
    var showsArea: Bool

    var body: some View {
        HStack(spacing: 8) {
            AreaIcon(area: area)
            Text(row.project.name)
                .font(.system(size: 13, weight: .medium))
                .lineLimit(1)
                .truncationMode(.tail)
            if showsArea {
                Text(row.areaName)
                    .font(Theme.smallFont)
                    .foregroundStyle(.tertiary)
                    .lineLimit(1)
                    .layoutPriority(-1)
            }
        }
    }
}

/// Alueen SF Symbol alueen värillä (tai toissijaisena, jos väriä ei ole).
struct AreaIcon: View {
    var area: Area?
    var size: CGFloat = 12

    var body: some View {
        Image(systemName: Theme.areaSymbol(area?.icon ?? ""))
            .font(.system(size: size, weight: .medium))
            .foregroundStyle(area.flatMap { Theme.color(hex: $0.color) }.map(AnyShapeStyle.init)
                             ?? AnyShapeStyle(.secondary))
            .frame(width: size + 4)
    }
}

/// Rengas ja "3/8".
struct ProgressCell: View {
    var done: Int
    var total: Int

    var body: some View {
        HStack(spacing: 7) {
            ProgressRing(done: done, total: total)
            Text(total == 0 ? "–" : "\(done)/\(total)")
                .font(Theme.rowFont.monospacedDigit())
                .foregroundStyle(.secondary)
        }
    }
}

private struct Dash: View {
    var body: some View {
        Text("–").font(Theme.rowFont).foregroundStyle(.tertiary)
    }
}
