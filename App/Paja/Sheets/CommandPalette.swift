import PajaCore
import SwiftUI

/// Paletin rivi.
struct PaletteItem: Identifiable {
    enum Icon {
        case symbol(String)
        case status(IssueStatus)
        case priority(Priority)
        case project(ProjectStatus)
    }

    var id: String
    var title: String
    var subtitle: String?
    var icon: Icon
    /// Oikean reunan vihje, esim. pikanäppäin.
    var hint: String?
    var isCurrent = false
    var run: @MainActor () -> Void
}

/// ⌘K: komennot, siirtyminen ja haku issueista ja projekteista.
struct CommandPalette: View {
    @Environment(AppModel.self) private var model
    // Kehitys: `PAJA_PALETTE=<haku>` täyttää hakukentän (kuvakaappaukset).
    @State private var query = ProcessInfo.processInfo.environment["PAJA_PALETTE"] ?? ""
    @State private var hits: [SearchHit] = []

    var body: some View {
        PalettePanel(query: $query, prompt: "Hae issueita ja projekteja tai kirjoita komento…",
                     items: items) { model.isPaletteOpen = false }
            .task(id: query) {
                let text = query
                guard !text.trimmingCharacters(in: .whitespaces).isEmpty else { hits = []; return }
                // Lyhyt viive, jotta jokainen näppäily ei käynnistä hakua.
                try? await Task.sleep(for: .milliseconds(90))
                guard !Task.isCancelled else { return }
                if case .success(let value) = await model.store.loadInBackground({ try $0.search(text, limit: 12) }),
                   text == query {
                    hits = value
                }
            }
    }

    private var items: [PaletteItem] {
        let commands = commandItems.filter { query.isEmpty || $0.title.localizedStandardContains(query) }
        let results = hits.map { hit in
            PaletteItem(id: "hit-\(hit.kind)-\(hit.id)", title: hit.title, subtitle: hit.subtitle,
                        icon: .symbol(hit.kind == .issue ? "circle.dashed" : "cube")) {
                model.open(hit.kind == .issue ? .issue(hit.id) : .project(hit.id), backTitle: model.selectionTitle)
            }
        }
        return query.isEmpty ? commands : results + commands
    }

    private var commandItems: [PaletteItem] {
        var items: [PaletteItem] = [
            PaletteItem(id: "new-issue", title: "Uusi issue", icon: .symbol("square.and.pencil"), hint: "C") {
                model.sheet = .newIssue(model.newIssueContext)
            },
            PaletteItem(id: "new-project", title: "Uusi projekti", icon: .symbol("cube"), hint: "⇧⌘N") {
                model.sheet = .newProject(areaId: model.selection.areaId)
            },
            PaletteItem(id: "new-area", title: "Uusi alue", icon: .symbol("square.grid.2x2")) {
                model.sheet = .newArea
            },
        ]
        let places: [(String, String, SidebarItem)] = [
            ("Inbox", "tray", .inbox), ("My issues", "scope", .myIssues), ("Projects", "cube", .projects),
            ("Shaping", "pencil.and.ruler", .shaping), ("Cycles", "arrow.trianglehead.2.clockwise.rotate.90", .cycles),
        ]
        for (title, symbol, item) in places {
            items.append(PaletteItem(id: "go-\(title)", title: "Siirry: \(title)", icon: .symbol(symbol)) {
                model.selection = item
            })
        }
        for area in model.areas {
            items.append(PaletteItem(id: "go-area-projects-\(area.id)", title: "Siirry: \(area.name) – Projects",
                                     icon: .symbol(Theme.areaSymbol(area.icon))) {
                model.selection = .areaProjects(area.id)
            })
            items.append(PaletteItem(id: "go-area-\(area.id)", title: "Siirry: \(area.name) – Issues",
                                     icon: .symbol(Theme.areaSymbol(area.icon))) {
                model.selection = .areaIssues(area.id)
            })
        }
        return items
    }
}

/// S / P: tila- tai prioriteettivalikko valitulle issuelle. Numerot valitsevat suoraan.
struct QuickPickerView: View {
    var picker: QuickPicker

    @Environment(AppModel.self) private var model
    @State private var query = ""

    var body: some View {
        PalettePanel(query: $query, prompt: prompt, items: items, numbered: true) { model.picker = nil }
    }

    private var prompt: String {
        switch picker {
        case .status(let issue): "Vaihda tila: \(issue.identifier)"
        case .priority(let issue): "Vaihda prioriteetti: \(issue.identifier)"
        }
    }

    private var items: [PaletteItem] {
        let all: [PaletteItem]
        switch picker {
        case .status(let issue):
            all = IssueStatus.allCases.map { status in
                PaletteItem(id: status.rawValue, title: status.title, icon: .status(status),
                            isCurrent: status == issue.status) { model.setStatus(status, for: issue) }
            }
        case .priority(let issue):
            all = Priority.displayOrder.map { priority in
                PaletteItem(id: "\(priority.rawValue)", title: priority.title, icon: .priority(priority),
                            isCurrent: priority == issue.priority) { model.setPriority(priority, for: issue) }
            }
        }
        return query.isEmpty ? all : all.filter { $0.title.localizedStandardContains(query) }
    }
}

/// Paletin paneeli: hakukenttä ja tulokset. Nuolet liikkuvat, Enter valitsee, Esc sulkee.
struct PalettePanel: View {
    @Binding var query: String
    var prompt: String
    var items: [PaletteItem]
    /// Rivit numeroidaan, ja numeronäppäin valitsee suoraan (kun hakukenttä on tyhjä).
    var numbered = false
    var close: () -> Void

    @State private var highlighted = 0
    @FocusState private var fieldFocused: Bool

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 14))
                    .foregroundStyle(.secondary)
                TextField(prompt, text: $query)
                    .textFieldStyle(.plain)
                    .font(Mak8rBrand.sans(15))
                    .focused($fieldFocused)
                    .onSubmit { choose(highlighted) }
                    .onKeyPress(.downArrow) { move(1); return .handled }
                    .onKeyPress(.upArrow) { move(-1); return .handled }
                    .onKeyPress(.escape) { close(); return .handled }
                    .onKeyPress(characters: .decimalDigits, phases: .down) { press in
                        guard numbered, query.isEmpty, let n = Int(press.characters), n >= 1, n <= items.count
                        else { return .ignored }
                        choose(n - 1)
                        return .handled
                    }
            }
            .padding(.horizontal, 16)
            .frame(height: 48)
            Divider()
            if items.isEmpty {
                Text(query.isEmpty ? "" : "Ei tuloksia")
                    .font(Theme.rowFont)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, minHeight: 44)
            } else {
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(spacing: 0) {
                            ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                                PaletteRow(item: item, number: numbered ? index + 1 : nil,
                                           isHighlighted: index == highlighted)
                                    .id(item.id)
                                    .onTapGesture { choose(index) }
                                    .onHover { if $0 { highlighted = index } }
                            }
                        }
                        .padding(6)
                    }
                    .frame(maxHeight: 340)
                    .fixedSize(horizontal: false, vertical: true)
                    .onChange(of: highlighted) { _, index in
                        if items.indices.contains(index) { proxy.scrollTo(items[index].id) }
                    }
                }
            }
        }
        .frame(width: 580)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: Mak8rBrand.Radius.lg, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: Mak8rBrand.Radius.lg, style: .continuous).strokeBorder(Theme.panelBorder, lineWidth: 0.5))
        .shadow(color: .black.opacity(0.18), radius: 25, y: 18) // shadow.pop
        .onAppear {
            fieldFocused = true
            highlighted = items.firstIndex(where: \.isCurrent) ?? 0
        }
        .onChange(of: query) { _, _ in highlighted = 0 }
    }

    private func move(_ offset: Int) {
        guard !items.isEmpty else { return }
        highlighted = (highlighted + offset + items.count) % items.count
    }

    private func choose(_ index: Int) {
        guard items.indices.contains(index) else { return }
        let item = items[index]
        close()
        item.run()
    }
}

private struct PaletteRow: View {
    var item: PaletteItem
    var number: Int?
    var isHighlighted: Bool

    var body: some View {
        HStack(spacing: 10) {
            icon.frame(width: 18)
            Text(item.title)
                .font(Theme.rowFont)
                .lineLimit(1)
            if let subtitle = item.subtitle {
                Text(subtitle)
                    .font(Theme.smallFont.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 8)
            if item.isCurrent {
                Image(systemName: "checkmark")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Theme.accent)
            }
            if let hint = item.hint ?? number.map(String.init) {
                Text(hint)
                    .font(Theme.smallFont.monospacedDigit())
                    .foregroundStyle(.tertiary)
            }
        }
        .padding(.horizontal, 10)
        .frame(height: 34)
        .background(isHighlighted ? Theme.selectedPillBackground : .clear,
                    in: RoundedRectangle(cornerRadius: Mak8rBrand.Radius.sm, style: .continuous))
        .contentShape(Rectangle())
    }

    @ViewBuilder private var icon: some View {
        switch item.icon {
        case .symbol(let name):
            Image(systemName: name).font(.system(size: 12)).foregroundStyle(.secondary)
        case .status(let status): StatusIcon(status: status)
        case .priority(let priority): PriorityIcon(priority: priority)
        case .project(let status): ProjectStatusIcon(status: status)
        }
    }
}
