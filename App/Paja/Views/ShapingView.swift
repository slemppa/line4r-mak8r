import PajaCore
import SwiftUI

/// Shaping-kohde: lista ja siitä avattava projektinäkymä.
struct ShapingScreen: View {
    @State private var openProject: String?

    var body: some View {
        if let id = openProject {
            ProjectDetailView(projectId: id, backTitle: "Shaping") { openProject = nil }
        } else {
            ShapingView { openProject = $0 }
        }
    }
}

/// Shaping- ja Shaped-tilan projektit ryhmiteltyinä, ja jokaisella briefin valmius "4/7 osiota".
struct ShapingView: View {
    var onOpen: (String) -> Void

    @Environment(AppModel.self) private var model
    @State private var items: [ShapingItem]?
    @State private var error: String?

    var body: some View {
        VStack(spacing: 0) {
            PanelHeader(crumbs: ["Paja"], title: "Shaping")
            TitlebarClearance()
            content
        }
        .task(id: model.revision) {
            switch await model.store.loadInBackground({ try ShapingItem.load($0) }) {
            case .success(let value): items = value; error = nil
            case .failure(let failure): error = "\(failure)"
            }
        }
    }

    @ViewBuilder private var content: some View {
        if let items {
            if items.isEmpty {
                EmptyListView(title: "Ei shapattavia projekteja", systemImage: "sparkles")
            } else {
                let areas = model.areasById
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach([ProjectStatus.shaping, .shaped], id: \.self) { status in
                            let group = items.filter { $0.project.status == status }
                            if !group.isEmpty {
                                ShapingGroupHeader(status: status, count: group.count)
                                ForEach(group) { item in
                                    ShapingRowView(item: item, area: areas[item.project.areaId]) {
                                        onOpen(item.id)
                                    }
                                }
                            }
                        }
                    }
                    .padding(.horizontal, 8)
                    .padding(.bottom, 12)
                }
                .scrollContentBackground(.hidden)
            }
        } else if let error {
            EmptyListView(title: "Lataus epäonnistui: \(error)", systemImage: "exclamationmark.triangle")
        } else {
            Color.clear
        }
    }
}

/// Shaping-rivi valmiine tietoineen; briefin jäsennys tehdään latauksessa, ei piirrossa.
struct ShapingItem: Identifiable, Sendable {
    var project: Project
    var areaName: String
    /// Täytettyjen osioiden määrä per vakio-osio, briefin järjestyksessä.
    var filled: [Bool]

    var id: String { project.id }
    var filledCount: Int { filled.filter { $0 }.count }
    var missing: [String] { zip(Brief.sections, filled).filter { !$0.1 }.map(\.0) }

    static func load(_ store: Store) throws -> [ShapingItem] {
        try store.shapingRows().map { row in
            let parsed = Brief.parse(row.project.brief)
            return ShapingItem(project: row.project, areaName: row.areaName,
                               filled: Brief.sections.map { !(parsed[$0] ?? "").isEmpty })
        }
    }
}

private struct ShapingGroupHeader: View {
    var status: ProjectStatus
    var count: Int

    var body: some View {
        HStack(spacing: 8) {
            ProjectStatusIcon(status: status, size: 13)
            Text(status.title).font(.system(size: 13, weight: .medium))
            Text("\(count)").font(Theme.rowFont.monospacedDigit()).foregroundStyle(.secondary)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 12)
        .frame(height: 32)
        .background(Theme.groupHeaderBackground, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
        .padding(.top, 4)
        .padding(.bottom, 2)
    }
}

private struct ShapingRowView: View {
    var item: ShapingItem
    var area: Area?
    var open: () -> Void

    @State private var isHovered = false

    var body: some View {
        Button(action: open) {
            HStack(spacing: 10) {
                ProjectStatusIcon(status: item.project.status)
                Text(item.project.name)
                    .font(.system(size: 13, weight: .medium))
                    .lineLimit(1)
                    .truncationMode(.tail)
                Spacer(minLength: 12)
                Chip(text: item.areaName, systemImage: Theme.areaSymbol(area?.icon ?? ""),
                     tint: area.flatMap { Theme.color(hex: $0.color) })
                if let appetite = item.project.appetite, !appetite.isEmpty {
                    Chip(text: appetite, systemImage: "hourglass")
                }
                ReadinessMeter(filled: item.filled)
                Text("\(item.filledCount)/\(item.filled.count) osiota")
                    .font(Theme.smallFont.monospacedDigit())
                    .foregroundStyle(item.filledCount == item.filled.count ? .primary : .secondary)
                    .frame(width: 64, alignment: .trailing)
            }
            .padding(.horizontal, 12)
            .frame(height: 40)
            .background(isHovered ? Theme.hoverBackground : .clear,
                        in: RoundedRectangle(cornerRadius: 6, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .help(item.missing.isEmpty ? "Brief on valmis" : "Puuttuu: " + item.missing.joined(separator: ", "))
    }
}

/// Briefin valmius seitsemänä lohkona: täytetty osio aksenttivärillä.
struct ReadinessMeter: View {
    var filled: [Bool]

    var body: some View {
        HStack(spacing: 2) {
            ForEach(Array(filled.enumerated()), id: \.offset) { _, isFilled in
                RoundedRectangle(cornerRadius: 1.5, style: .continuous)
                    .fill(isFilled ? AnyShapeStyle(Theme.accent) : AnyShapeStyle(Color(nsColor: .quaternaryLabelColor)))
                    .frame(width: 6, height: 10)
            }
        }
        .accessibilityElement()
        .accessibilityLabel("\(filled.filter { $0 }.count)/\(filled.count) osiota täytetty")
    }
}
