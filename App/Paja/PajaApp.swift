import PajaCore
import SwiftUI

@main
struct PajaApp: App {
    @State private var launch = Launch.open()

    var body: some Scene {
        Window("Paja", id: "main") {
            switch launch {
            case .ready(let model):
                RootView()
                    .environment(model)
                    .task {
                        DebugSnapshot.scheduleIfRequested(model: model)
                        await model.start()
                    }
            case .failed(let message):
                LaunchErrorView(message: message)
            }
        }
        .windowStyle(.hiddenTitleBar)
        .windowToolbarStyle(.unified(showsTitle: false))
        .defaultSize(width: 1180, height: 760)
    }
}

/// Tietokannan avauksen tulos.
private enum Launch {
    case ready(AppModel)
    case failed(String)

    @MainActor static func open() -> Launch {
        do {
            return .ready(try AppModel.open())
        } catch {
            return .failed("Tietokantaa ei voitu avata (\(AppModel.databasePath())): \(error)")
        }
    }
}

/// Sivupalkki ja sisältöpaneeli.
struct RootView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        NavigationSplitView {
            SidebarView()
        } detail: {
            ContentPanel {
                DetailView(item: model.selection)
            }
            .background(Theme.windowBackground)
            .ignoresSafeArea(.container, edges: .top)
        }
        .tint(Theme.accent)
        .frame(minWidth: 760, minHeight: 480)
    }
}

/// Valitun kohteen sisältö. Varsinaiset näkymät tulevat Taskeissa 9–11; siihen asti
/// jokaisella kohteella on otsikkopalkki ja tyhjä tila.
struct DetailView: View {
    @Environment(AppModel.self) private var model
    var item: SidebarItem

    var body: some View {
        switch item {
        // Projektinäkymillä on oma otsikkopalkki (takaisin-painike avatussa projektissa).
        case .projects, .areaProjects, .shaping, .areaDocs:
            VStack(spacing: 0) {
                switch item {
                case .areaProjects(let id): ProjectsScreen(areaId: id)
                case .shaping: ShapingScreen()
                case .areaDocs(let id): AreaDocsScreen(areaId: id)
                default: ProjectsScreen(areaId: nil)
                }
                if let error = model.loadError {
                    ErrorBanner(message: error)
                }
            }
            .id(item)
        default:
            listContent
        }
    }

    private var listContent: some View {
        VStack(spacing: 0) {
            PanelHeader(crumbs: crumbs, title: title)
            if let error = model.loadError {
                ErrorBanner(message: error)
            }
            switch item {
            case .myIssues: MyIssuesView()
            case .areaIssues(let id): AreaIssuesView(areaId: id)
            case .cycles: CyclesView()
            default: PlaceholderContent(systemImage: systemImage, title: title)
            }
        }
    }

    private var crumbs: [String] {
        if let area = model.selectedArea { return ["Paja", area.name] }
        return ["Paja"]
    }

    private var title: String {
        switch item {
        case .inbox: "Inbox"
        case .myIssues: "My issues"
        case .projects, .areaProjects: "Projects"
        case .shaping: "Shaping"
        case .cycles: "Cycles"
        case .areaIssues: "Issues"
        case .areaDocs: "Docs"
        }
    }

    private var systemImage: String {
        switch item {
        case .inbox: "tray"
        case .myIssues: "scope"
        case .projects, .areaProjects: "cube"
        case .shaping: "sparkles"
        case .cycles: "arrow.trianglehead.2.clockwise.rotate.90"
        case .areaIssues: "circle.dashed"
        case .areaDocs: "doc.text"
        }
    }
}

private struct PlaceholderContent: View {
    var systemImage: String
    var title: String

    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: systemImage)
                .font(.system(size: 28, weight: .light))
                .foregroundStyle(.tertiary)
            Text(title)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

private struct ErrorBanner: View {
    var message: String

    var body: some View {
        Label(message, systemImage: "exclamationmark.triangle.fill")
            .font(Theme.smallFont)
            .foregroundStyle(.secondary)
            .symbolRenderingMode(.multicolor)
            .lineLimit(2)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, Theme.horizontalPadding)
            .padding(.vertical, 8)
            .background(Color.orange.opacity(0.08))
    }
}

private struct LaunchErrorView: View {
    var message: String

    var body: some View {
        ContentUnavailableView {
            Label("Paja ei käynnistynyt", systemImage: "externaldrive.badge.exclamationmark")
        } description: {
            Text(message).textSelection(.enabled)
        }
        .frame(minWidth: 520, minHeight: 320)
    }
}
