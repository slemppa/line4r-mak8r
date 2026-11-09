import AppKit
import PajaCore
import SwiftUI

/// Sivupalkki: työtila, Inbox, My issues, Workspace-osio ja alueet.
struct SidebarView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let active = model.highlightedSidebarItem
        List {
            Section {
                row("Inbox", "tray", .inbox, active, count: model.unreadInbox, highlighted: true)
                row("My issues", "scope", .myIssues, active, count: model.myIssuesCount)
            }

            Section("Workspace") {
                row("Projects", "cube", .projects, active)
                row("Shaping", "sparkles", .shaping, active, count: model.shapingCount)
                row("Cycles", "arrow.trianglehead.2.clockwise.rotate.90", .cycles, active,
                    detail: model.currentCycle?.name)
            }

            Section {
                ForEach(model.areas) { area in
                    DisclosureGroup(isExpanded: expanded(area.id)) {
                        row("Issues", "circle.dashed", .areaIssues(area.id), active)
                        row("Projects", "cube", .areaProjects(area.id), active)
                        row("Docs", "doc.text", .areaDocs(area.id), active)
                    } label: {
                        AreaRow(area: area, isActive: active.areaId == area.id)
                            .contentShape(Rectangle())
                            .onTapGesture { model.toggleArea(area.id) }
                    }
                }
                if model.areas.isEmpty {
                    Text("Ei alueita vielä")
                        .font(Theme.rowFont)
                        .foregroundStyle(.tertiary)
                        .selectionDisabled()
                }
            } header: {
                HStack {
                    Text("Alueet")
                    Spacer()
                    Button {
                        model.isCreatingArea = true
                    } label: {
                        Image(systemName: "plus")
                            .font(.system(size: 11, weight: .semibold))
                            .frame(width: 18, height: 18)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.borderless)
                    .help("Uusi alue")
                }
            }
        }
        .listStyle(.sidebar)
        .safeAreaInset(edge: .top, spacing: 0) { WorkspaceHeader() }
        .navigationSplitViewColumnWidth(min: 200, ideal: 224, max: 300)
        .onChange(of: active) { _, item in
            // Alueen alakohde (myös avattu projekti tai issue) pitää alueen auki sivupalkissa.
            if let id = item.areaId { model.expandedAreas.insert(id) }
        }
        .onAppear { if let id = active.areaId { model.expandedAreas.insert(id) } }
    }

    /// Rivi on painike eikä Listin valinta: korostus näkyy samanlaisena, vaikka fokus on
    /// sisältöpaneelissa (Listin oma valinta haalistuu harmaaksi, kun lista ei ole fokuksessa).
    private func row(_ title: String, _ systemImage: String, _ item: SidebarItem, _ active: SidebarItem,
                     count: Int = 0, detail: String? = nil, highlighted: Bool = false) -> some View {
        SidebarRow(title: title, systemImage: systemImage, count: count, detail: detail,
                   highlighted: highlighted, isActive: item == active) {
            if model.selection == item { model.path = [] } else { model.selection = item }
        }
    }

    private func expanded(_ id: String) -> Binding<Bool> {
        Binding(get: { model.expandedAreas.contains(id) },
                set: { if $0 { model.expandedAreas.insert(id) } else { model.expandedAreas.remove(id) } })
    }
}

extension AppModel {
    /// Korostettava sivupalkin kohde. Avattu projekti tai issue korostaa alueensa alakohteen.
    var highlightedSidebarItem: SidebarItem {
        guard let top = path.last else { return selection }
        switch top.route {
        case .project:
            if let areaId = openProjectAreaId { return .areaProjects(areaId) }
        case .issue(let id):
            if let issue = openIssue, issue.id == id { return .areaIssues(issue.areaId) }
        case .doc(let doc, _):
            if let areaId = doc.areaId { return .areaDocs(areaId) }
        }
        return selection
    }
}

/// "Paja" sivupalkin yläreunassa.
private struct WorkspaceHeader: View {
    var body: some View {
        HStack(spacing: 8) {
            // Sovelluksen oma ikoni (Assets.xcassets/AppIcon).
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .interpolation(.high)
                .frame(width: 20, height: 20)
                .accessibilityHidden(true)
            Text("Paja")
                .font(.system(size: 13, weight: .semibold))
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 18)
        .padding(.top, 6)
        .padding(.bottom, 4)
    }
}

/// Sivupalkin rivi: ikoni, nimi ja oikealla lukumäärä tai lisätieto. Aktiivinen rivi saa
/// korostustaustan, täyden tekstivärin ja aksenttivärisen ikonin.
private struct SidebarRow: View {
    var title: String
    var systemImage: String
    var count: Int = 0
    var detail: String?
    /// Lukumäärä korostetaan (lukemattomat).
    var highlighted = false
    var isActive = false
    var action: () -> Void

    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: systemImage)
                    .symbolRenderingMode(.hierarchical)
                    .font(.system(size: 13, weight: isActive ? .semibold : .regular))
                    .foregroundStyle(isActive ? AnyShapeStyle(Theme.accent) : AnyShapeStyle(.secondary))
                    .frame(width: 18)
                Text(title)
                    .fontWeight(isActive ? .semibold : .regular)
                    .foregroundStyle(.primary)
                Spacer(minLength: 6)
                if count > 0 {
                    Text("\(count)")
                        .font(Theme.smallFont.monospacedDigit())
                        .foregroundStyle(highlighted ? AnyShapeStyle(Theme.accent) : AnyShapeStyle(.secondary))
                        .fontWeight(highlighted ? .semibold : .regular)
                } else if let detail {
                    Text(detail)
                        .font(Theme.smallFont)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            .font(Theme.rowFont)
            .padding(.horizontal, 8)
            .frame(height: 28)
            .background {
                if isActive {
                    RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Theme.sidebarSelection)
                } else if isHovered {
                    RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Theme.sidebarHover)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .listRowInsets(EdgeInsets(top: 0, leading: 2, bottom: 0, trailing: 2))
        .onHover { hovering in
            var transaction = Transaction()
            transaction.disablesAnimations = true
            withTransaction(transaction) { isHovered = hovering }
        }
        .accessibilityAddTraits(isActive ? .isSelected : [])
    }
}

extension Theme {
    /// Sivupalkin aktiivinen rivi (näkyy lasimateriaalin päällä kummassakin tilassa).
    static let sidebarSelection = adaptive(light: 0xE3E3E8, dark: 0x3A3A40)
    static let sidebarHover = adaptive(light: 0xECECEF, dark: 0x2E2E33)
}

/// Alueen rivi: SF Symbol -ikoni (alueen värillä, jos asetettu) ja nimi.
private struct AreaRow: View {
    var area: Area
    var isActive = false

    var body: some View {
        Label {
            Text(area.name)
                .lineLimit(1)
                .foregroundStyle(.primary)
                .fontWeight(isActive ? .medium : .regular)
        } icon: {
            Image(systemName: Theme.areaSymbol(area.icon))
                .symbolRenderingMode(.hierarchical)
                .foregroundStyle(Theme.color(hex: area.color) ?? Color.secondary)
        }
        .font(Theme.rowFont)
    }
}
