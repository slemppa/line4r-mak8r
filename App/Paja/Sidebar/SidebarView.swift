import Line4rCore
import SwiftUI

/// Sivupalkki: työtila, Inbox, My issues, Workspace-osio ja alueet.
struct SidebarView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        List(selection: selection) {
            Section {
                SidebarRow(title: "Inbox", systemImage: "tray", count: model.unreadInbox, highlighted: true)
                    .tag(SidebarItem.inbox)
                SidebarRow(title: "My issues", systemImage: "scope", count: model.myIssuesCount)
                    .tag(SidebarItem.myIssues)
            }

            Section("Workspace") {
                SidebarRow(title: "Projects", systemImage: "cube")
                    .tag(SidebarItem.projects)
                SidebarRow(title: "Shaping", systemImage: "sparkles", count: model.shapingCount)
                    .tag(SidebarItem.shaping)
                SidebarRow(title: "Cycles", systemImage: "arrow.trianglehead.2.clockwise.rotate.90",
                           detail: model.currentCycle?.name)
                    .tag(SidebarItem.cycles)
            }

            Section {
                ForEach(model.areas) { area in
                    DisclosureGroup(isExpanded: expanded(area.id)) {
                        SidebarRow(title: "Issues", systemImage: "circle.dashed")
                            .tag(SidebarItem.areaIssues(area.id))
                        SidebarRow(title: "Projects", systemImage: "cube")
                            .tag(SidebarItem.areaProjects(area.id))
                        SidebarRow(title: "Docs", systemImage: "doc.text")
                            .tag(SidebarItem.areaDocs(area.id))
                    } label: {
                        AreaRow(area: area)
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
        .onChange(of: model.selection) { _, item in
            // Alueen alakohteen valinta (esim. ⌘K:lla) avaa alueen sivupalkissa.
            if let id = item.areaId { model.expandedAreas.insert(id) }
        }
    }

    private var selection: Binding<SidebarItem?> {
        Binding(get: { model.selection }, set: { if let item = $0 { model.selection = item } })
    }

    private func expanded(_ id: String) -> Binding<Bool> {
        Binding(get: { model.expandedAreas.contains(id) },
                set: { if $0 { model.expandedAreas.insert(id) } else { model.expandedAreas.remove(id) } })
    }
}

/// "Paja" sivupalkin yläreunassa.
private struct WorkspaceHeader: View {
    var body: some View {
        HStack(spacing: 8) {
            Text("P")
                .font(.system(size: 10, weight: .bold))
                .foregroundStyle(.white)
                .frame(width: 20, height: 20)
                .background(
                    LinearGradient(colors: [Theme.accent, Color(red: 0x8B / 255, green: 0x5C / 255, blue: 0xF6 / 255)],
                                   startPoint: .topLeading, endPoint: .bottomTrailing),
                    in: RoundedRectangle(cornerRadius: 5, style: .continuous))
            Text("Paja")
                .font(.system(size: 13, weight: .semibold))
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 18)
        .padding(.top, 6)
        .padding(.bottom, 4)
    }
}

/// Tavallinen sivupalkin rivi: ikoni, nimi ja oikealla lukumäärä tai lisätieto.
private struct SidebarRow: View {
    var title: String
    var systemImage: String
    var count: Int = 0
    var detail: String?
    /// Lukumäärä korostetaan (lukemattomat).
    var highlighted = false

    var body: some View {
        HStack(spacing: 0) {
            Label {
                Text(title)
            } icon: {
                Image(systemName: systemImage)
                    .symbolRenderingMode(.hierarchical)
            }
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
    }
}

/// Alueen rivi: SF Symbol -ikoni (alueen värillä, jos asetettu) ja nimi.
private struct AreaRow: View {
    var area: Area

    var body: some View {
        Label {
            Text(area.name).lineLimit(1)
        } icon: {
            Image(systemName: Theme.areaSymbol(area.icon))
                .symbolRenderingMode(.hierarchical)
                .foregroundStyle(Theme.color(hex: area.color) ?? Color.secondary)
        }
        .font(Theme.rowFont)
    }
}
