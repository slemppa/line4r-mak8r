import AppKit
import PajaCore
import SwiftUI

@main
struct PajaApp: App {
    @State private var launch: Launch = .loading

    init() {
        // Geist ja Geist Mono (Resources/Fonts) prosessin käyttöön ennen ensimmäistä näkymää.
        Mak8rBrand.registerFonts(bundle: .main)
    }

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
            case .loading:
                Theme.windowBackground
                    .frame(minWidth: 760, minHeight: 480)
                    .task { launch = await Launch.open() }
            }
        }
        .windowStyle(.hiddenTitleBar)
        .windowToolbarStyle(.unified(showsTitle: false))
        .defaultSize(width: 1180, height: 760)
        .commands { PajaCommands(model: launch.model) }

        Settings {
            SettingsView()
        }
    }
}

/// Valikkokomennot. Yksikirjaimiset pikanäppäimet (C, J, K, S, P) käsitellään RootViewissä,
/// koska valikon pikanäppäin ilman muokkausnäppäintä veisi kirjaimen myös tekstikentiltä.
private struct PajaCommands: Commands {
    var model: AppModel?

    var body: some Commands {
        CommandGroup(replacing: .newItem) {
            Button("Uusi issue") { model?.sheet = .newIssue(model?.newIssueContext ?? NewIssueContext()) }
                .keyboardShortcut("n", modifiers: .command)
            Button("Uusi projekti") { model?.sheet = .newProject(areaId: model?.selection.areaId) }
                .keyboardShortcut("n", modifiers: [.command, .shift])
            Button("Uusi alue") { model?.sheet = .newArea }
        }
        CommandGroup(after: .textEditing) {
            Button("Hae ja siirry…") {
                guard let model, model.sheet == nil else { return }
                model.picker = nil
                model.isPaletteOpen.toggle()
            }
            .keyboardShortcut("k", modifiers: .command)
        }
    }
}

/// Tietokannan avauksen tulos.
private enum Launch {
    case loading
    case ready(AppModel)
    case failed(String)

    var model: AppModel? {
        if case .ready(let model) = self { model } else { nil }
    }

    @MainActor static func open() async -> Launch {
        do {
            return .ready(try await AppModel.open())
        } catch {
            return .failed("Tietokantaa ei voitu avata (\(AppModel.databasePath())): \(error)")
        }
    }
}

/// Sivupalkki ja sisältöpaneeli.
struct RootView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @FocusState private var panelFocused: Bool

    var body: some View {
        @Bindable var model = model
        NavigationSplitView {
            SidebarView()
        } detail: {
            ContentPanel {
                DetailView(item: model.selection)
                    .environment(\.openIssueAction, OpenIssueAction { [model] id in
                        model.listSelection = id
                        model.open(.issue(id), backTitle: model.path.last.map { RootView.title($0, model) }
                                   ?? model.selectionTitle)
                    })
                    .environment(\.selectedIssueId, model.listSelection)
                    .environment(\.issueEdits, model.edits)
                    .onPreferenceChange(VisibleIssuesKey.self) { [model] issues in
                        MainActor.assumeIsolated {
                            if model.visibleIssues != issues { model.visibleIssues = issues }
                        }
                    }
            }
            .background(Theme.windowBackground)
            .ignoresSafeArea(.container, edges: .top)
            .focusable()
            .focusEffectDisabled()
            .focused($panelFocused)
        }
        .tint(Theme.accent)
        .font(Theme.rowFont)
        .frame(minWidth: 760, minHeight: 480)
        .overlay { overlay }
        .onKeyPress(phases: .down, action: handleKey)
        .sheet(item: $model.sheet) { sheet in
            Group {
                switch sheet {
                case .newIssue(let context): NewIssueSheet(context: context)
                case .newProject(let areaId): NewProjectSheet(areaId: areaId)
                case .newArea: NewAreaSheet()
                }
            }
            .tint(Theme.accent)
            .font(Theme.rowFont)
        }
        .onAppear { panelFocused = true }
        // Sivupalkin napsautus vie fokuksen listalle; palautetaan se paneeliin, jotta pikanäppäimet toimivat.
        .onChange(of: model.selection) { _, _ in panelFocused = true }
        .onChange(of: model.path) { _, _ in panelFocused = true }
        .onChange(of: model.sheet) { _, sheet in if sheet == nil { panelFocused = true } }
        // Paletin tai valikon kenttä poistuu sulkeutuessa: fokus takaisin paneeliin.
        .onChange(of: model.picker) { _, picker in if picker == nil { panelFocused = true } }
        .onChange(of: model.isPaletteOpen) { _, isOpen in if !isOpen { panelFocused = true } }
    }

    /// ⌘K-paletti ja S/P-valikot ikkunan päällä.
    @ViewBuilder private var overlay: some View {
        let isOpen = model.isPaletteOpen || model.picker != nil
        ZStack(alignment: .top) {
            if isOpen {
                Color.black.opacity(0.12)
                    .ignoresSafeArea()
                    .onTapGesture { closeOverlay() }
                    .transition(.opacity)
                Group {
                    if let picker = model.picker {
                        QuickPickerView(picker: picker).id(picker)
                    } else {
                        CommandPalette()
                    }
                }
                .padding(.top, 90)
                .transition(reduceMotion ? .opacity : .opacity.combined(with: .scale(scale: 0.98, anchor: .top)))
            }
        }
        .animation(reduceMotion ? .easeOut(duration: 0.14) : Mak8rBrand.Motion.spring, value: isOpen)
    }

    private func closeOverlay() {
        model.isPaletteOpen = false
        model.picker = nil
        panelFocused = true
    }

    /// C = uusi issue, J/K = liiku listassa, Enter = avaa, S = tila, P = prioriteetti, Esc = takaisin.
    /// Ei koskaan, kun tekstikenttä on aktiivinen tai paletti/sheet on auki.
    private func handleKey(_ press: KeyPress) -> KeyPress.Result {
        guard model.sheet == nil, !model.isPaletteOpen, model.picker == nil else { return .ignored }
        if NSApp.keyWindow?.firstResponder is NSText { return .ignored }
        let modifiers = press.modifiers.subtracting([.capsLock, .numericPad])
        guard modifiers.isEmpty else { return .ignored }
        if press.key == .escape {
            guard !model.path.isEmpty else { return .ignored }
            model.back()
            return .handled
        }
        if press.key == .return {
            guard let id = model.listSelection, model.visibleIssues.contains(where: { $0.id == id }) else {
                return .ignored
            }
            model.open(.issue(id), backTitle: model.path.last.map { RootView.title($0, model) } ?? model.selectionTitle)
            return .handled
        }
        switch press.characters.lowercased() {
        case "c":
            model.sheet = .newIssue(model.newIssueContext)
        case "j":
            model.moveListSelection(by: 1)
        case "k":
            model.moveListSelection(by: -1)
        case "s":
            guard let issue = model.targetIssue else { return .ignored }
            model.picker = .status(issue.applying(model.edits[issue.id]))
        case "p":
            guard let issue = model.targetIssue else { return .ignored }
            model.picker = .priority(issue.applying(model.edits[issue.id]))
        default:
            return .ignored
        }
        return .handled
    }

    /// Avatun näkymän nimi seuraavan näkymän takaisin-painikkeeseen.
    static func title(_ entry: RouteEntry, _ model: AppModel) -> String {
        switch entry.route {
        case .issue: model.openIssue?.identifier ?? "Issue"
        case .project: "Projekti"
        case .doc(let doc, _): doc.title.isEmpty ? "Dokumentti" : doc.title
        }
    }
}

/// Valitun kohteen sisältö. Varsinaiset näkymät tulevat Taskeissa 9–11; siihen asti
/// jokaisella kohteella on otsikkopalkki ja tyhjä tila.
struct DetailView: View {
    @Environment(AppModel.self) private var model
    var item: SidebarItem

    var body: some View {
        if let entry = model.path.last {
            VStack(spacing: 0) {
                switch entry.route {
                case .issue(let id): IssueDetailView(issueId: id, backTitle: entry.backTitle)
                case .project(let id): ProjectDetailView(projectId: id, backTitle: entry.backTitle)
                case .doc(let doc, let crumbs):
                    DocView(docId: doc.id, initial: doc, crumbs: crumbs, backTitle: entry.backTitle,
                            onBack: model.back)
                }
                banner
            }
            .id(entry)
        } else {
            base
        }
    }

    @ViewBuilder private var banner: some View {
        if let error = model.actionError ?? model.loadError {
            ErrorBanner(message: error)
        }
    }

    @ViewBuilder private var base: some View {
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
                banner
            }
            .id(item)
        default:
            listContent
        }
    }

    private var listContent: some View {
        VStack(spacing: 0) {
            PanelHeader(crumbs: crumbs, title: title)
            banner
            switch item {
            case .inbox: InboxView()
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
        case .shaping: "pencil.and.ruler"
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
                .font(Theme.headerFont)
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
            .background(Mak8rBrand.warning.opacity(0.08))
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
