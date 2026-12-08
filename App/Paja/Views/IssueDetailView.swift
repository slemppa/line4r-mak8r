import PajaCore
import SwiftUI

/// Issuenäkymä: otsikko, kuvaus, alaissuet ja kommentit, oikealla ominaisuuspaneeli valikoineen.
struct IssueDetailView: View {
    var issueId: String
    var backTitle: String

    @Environment(AppModel.self) private var model
    @State private var detail: IssueDetail?
    /// Kuvaus ja kommentit esirenderöitynä (jäsennetään latauksessa taustasäikeessä).
    @State private var markdown = MarkdownCache()
    @State private var error: String?

    var body: some View {
        VStack(spacing: 0) {
            DetailHeader(crumbs: crumbs, title: detail?.node.issue.identifier ?? "",
                         backTitle: backTitle, onBack: model.back)
            TitlebarClearance()
            content
        }
        .task(id: ProjectLoadKey(scope: issueId, revision: model.revision)) { await load() }
        .onDisappear { if model.openIssue?.id == issueId { model.openIssue = nil } }
    }

    private var crumbs: [String] {
        guard let detail else { return ["Paja"] }
        return ["Paja", detail.area.name]
    }

    /// Issue optimistisine muokkauksineen.
    private var issue: Issue? {
        detail.map { $0.node.issue.applying(model.edits[$0.node.issue.id]) }
    }

    @ViewBuilder private var content: some View {
        if let detail, let issue {
            HStack(spacing: 0) {
                ScrollView {
                    IssueMainColumn(detail: detail, issue: issue)
                        .padding(.horizontal, 36)
                        .padding(.top, 20)
                        .padding(.bottom, 40)
                        .frame(maxWidth: 820)
                        .frame(maxWidth: .infinity)
                }
                .scrollContentBackground(.hidden)
                .environment(\.markdownCache, markdown)
                Divider()
                IssueProperties(detail: detail, issue: issue)
                    .frame(width: 252)
            }
        } else if let error {
            EmptyListView(title: error, systemImage: "exclamationmark.triangle")
        } else {
            Color.clear
        }
    }

    private func load() async {
        let id = issueId
        let result = await model.store.loadInBackground { store -> (IssueDetail, MarkdownCache) in
            let detail = try store.issueDetail(id: id)
            return (detail, MarkdownCache([detail.node.issue.description] + detail.comments.map(\.body)))
        }
        guard !Task.isCancelled else { return }
        switch result {
        case .success(let (value, rendered)):
            if value.node.issue.archivedAt != nil, detail != nil { model.back(); return }
            if detail != value { detail = value }
            if markdown != rendered { markdown = rendered }
            error = nil
            model.openIssue = value.node.issue.applying(model.edits[id])
        case .failure(let failure):
            // Issue on voitu arkistoida toisaalla: palataan.
            if case StoreError.notFound = failure, detail != nil { model.back(); return }
            error = "\(failure)"
        }
    }
}

// MARK: - Pääsarake

private struct IssueMainColumn: View {
    var detail: IssueDetail
    var issue: Issue

    @Environment(AppModel.self) private var model

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let parent = detail.parent {
                Button {
                    model.open(.issue(parent.id), backTitle: issue.identifier)
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "arrow.turn.left.up").font(.system(size: 10, weight: .semibold))
                        Text(parent.identifier).monospacedDigit()
                        Text(parent.title).lineLimit(1)
                    }
                    .font(Theme.smallFont)
                    .foregroundStyle(.secondary)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("Avaa yläissue")
                .padding(.bottom, 10)
            }
            TitleField(issue: issue)
                .padding(.bottom, 14)
            DescriptionSection(issue: issue)

            SubIssuesSection(detail: detail, issue: issue)
                .padding(.top, 30)

            CommentsSection(detail: detail, issue: issue)
                .padding(.top, 30)
        }
    }
}

/// Otsikko muokattavana kenttänä. Tallennetaan Enterillä tai kun kenttä menettää fokuksen.
private struct TitleField: View {
    var issue: Issue

    @Environment(AppModel.self) private var model
    @State private var text = ""
    @FocusState private var focused: Bool

    var body: some View {
        TextField("Otsikko", text: $text, axis: .vertical)
            .textFieldStyle(.plain)
            .font(Mak8rBrand.sans(22, weight: .semibold))
            .tracking(-0.3)
            .focused($focused)
            .onSubmit(commit)
            .onChange(of: focused) { _, isFocused in if !isFocused { commit() } }
            .onAppear { text = issue.title }
            .onChange(of: issue.title) { _, title in if !focused { text = title } }
            .accessibilityLabel("Otsikko")
    }

    private func commit() {
        if text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { text = issue.title; return }
        model.setTitle(text, for: issue)
    }
}

/// Kuvaus Markdownina; "Muokkaa" vaihtaa tekstieditoriin.
private struct DescriptionSection: View {
    var issue: Issue

    @Environment(AppModel.self) private var model
    @State private var isEditing = false
    @State private var draft = ""
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            SectionHeading(title: "Kuvaus") {
                if isEditing {
                    Button("Peru") { isEditing = false }
                        .keyboardShortcut(.cancelAction)
                    Button("Tallenna") { save() }
                        .keyboardShortcut(.return, modifiers: .command)
                        .buttonStyle(.primary)
                } else {
                    Button {
                        draft = issue.description
                        isEditing = true
                        focused = true
                    } label: {
                        Label("Muokkaa", systemImage: "pencil")
                    }
                    .help("Muokkaa kuvausta")
                }
            }
            if isEditing {
                TextEditor(text: $draft)
                    .font(Mak8rBrand.mono(13))
                    .scrollContentBackground(.hidden)
                    .padding(8)
                    .frame(minHeight: 180)
                    .background(Theme.groupBackground, in: RoundedRectangle(cornerRadius: Mak8rBrand.Radius.md, style: .continuous))
                    .focused($focused)
                    .onAppear { focused = true }
            } else if issue.description.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                Text("Ei kuvausta.")
                    .font(Theme.rowFont)
                    .foregroundStyle(.tertiary)
            } else {
                MarkdownView(markdown: issue.description)
            }
        }
        .onChange(of: issue.id) { _, _ in isEditing = false }
    }

    private func save() {
        model.setDescription(draft, for: issue)
        isEditing = false
    }
}

private struct SubIssuesSection: View {
    var detail: IssueDetail
    var issue: Issue

    @Environment(AppModel.self) private var model

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            SectionHeading(title: "Alaissuet", detail: detail.children.isEmpty ? nil : progressText) {
                Button {
                    model.sheet = .newIssue(NewIssueContext(areaId: issue.areaId, projectId: issue.projectId,
                                                            parentId: issue.id))
                } label: {
                    Label("Lisää", systemImage: "plus")
                }
                .help("Uusi alaissue")
            }
            if detail.children.isEmpty {
                Text("Ei alaissueita.")
                    .font(Theme.rowFont)
                    .foregroundStyle(.tertiary)
            } else {
                VStack(spacing: 0) {
                    ForEach(detail.children) { child in
                        IssueRow(node: child, showsProject: false)
                    }
                }
                .padding(.horizontal, -12)
            }
        }
    }

    private var progressText: String {
        "\(detail.children.filter { $0.issue.status == .done }.count)/\(detail.children.count)"
    }
}

// MARK: - Kommentit

private struct CommentsSection: View {
    var detail: IssueDetail
    var issue: Issue

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            SectionHeading(title: "Kommentit", detail: detail.comments.isEmpty ? nil : "\(detail.comments.count)") {
                EmptyView()
            }
            VStack(alignment: .leading, spacing: 10) {
                ForEach(detail.comments) { CommentView(comment: $0) }
            }
            CommentComposer(issueId: issue.id)
                .padding(.top, detail.comments.isEmpty ? 0 : 14)
        }
    }
}

/// Kommentti: tekijä (Claude merkitään), päivä ja laji. Päätöksellä aksenttiviiva, edistymisellä
/// oma taustansa.
struct CommentView: View {
    var comment: Comment

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            if comment.kind == .decision {
                RoundedRectangle(cornerRadius: 1)
                    .fill(Theme.accent.opacity(0.7))
                    .frame(width: 2.5)
            }
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    AuthorBadge(author: comment.author)
                        .fontWeight(.medium)
                    if comment.kind != .note {
                        KindTag(kind: comment.kind)
                    }
                    if let date = DisplayDate.short(comment.createdAt) {
                        Text(date).monospacedDigit().foregroundStyle(.tertiary)
                    }
                    Spacer(minLength: 0)
                }
                .font(Theme.smallFont)
                .foregroundStyle(.secondary)
                MarkdownView(markdown: comment.body)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(comment.kind == .decision ? EdgeInsets(top: 4, leading: 0, bottom: 4, trailing: 0)
                                           : EdgeInsets(top: 10, leading: 12, bottom: 10, trailing: 12))
        .background {
            switch comment.kind {
            case .note:
                RoundedRectangle(cornerRadius: Mak8rBrand.Radius.md, style: .continuous)
                    .strokeBorder(Theme.panelBorder, lineWidth: 0.5)
            case .progress:
                RoundedRectangle(cornerRadius: Mak8rBrand.Radius.md, style: .continuous)
                    .fill(Theme.groupBackground)
            case .decision:
                EmptyView()
            }
        }
    }
}

private struct KindTag: View {
    var kind: CommentKind

    var body: some View {
        Label(kind.title, systemImage: kind == .decision ? "checkmark.seal" : "chart.line.uptrend.xyaxis")
            .labelStyle(.titleAndIcon)
            .font(Mak8rBrand.sans(10.5, weight: .medium))
            .foregroundStyle(kind == .decision ? AnyShapeStyle(Theme.accent) : AnyShapeStyle(.secondary))
            .padding(.horizontal, 6)
            .frame(height: 18)
            .background(kind == .decision ? Theme.accentTint : Theme.chipBackground, in: Capsule())
    }
}

/// Uusi kommentti: tekstikenttä, laji ja lähetys ⌘↩:lla.
private struct CommentComposer: View {
    var issueId: String

    @Environment(AppModel.self) private var model
    @State private var text = ""
    @State private var kind: CommentKind = .note
    @State private var isSending = false

    private var canSend: Bool { !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !isSending }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            TextField("Kirjoita kommentti…", text: $text, axis: .vertical)
                .textFieldStyle(.plain)
                .font(Theme.rowFont)
                .lineLimit(2...10)
                .padding(10)
                .background(RoundedRectangle(cornerRadius: Mak8rBrand.Radius.md, style: .continuous)
                    .strokeBorder(Theme.panelBorder, lineWidth: 0.5))
                .accessibilityLabel("Kommentti")
            HStack(spacing: 8) {
                Picker("Laji", selection: $kind) {
                    ForEach(CommentKind.allCases, id: \.self) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .fixedSize()
                Spacer(minLength: 0)
                Button("Kommentoi") { send() }
                    .keyboardShortcut(.return, modifiers: .command)
                    .disabled(!canSend)
            }
            .controlSize(.small)
        }
    }

    private func send() {
        guard canSend else { return }
        let body = text, kind = kind
        isSending = true
        Task {
            if await model.comment(on: issueId, body: body, kind: kind) != nil {
                text = ""
                self.kind = .note
            }
            isSending = false
        }
    }
}

// MARK: - Ominaisuuspaneeli

private struct IssueProperties: View {
    var detail: IssueDetail
    var issue: Issue

    @Environment(AppModel.self) private var model

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                PropertyMenu(title: "Tila", help: "Vaihda tila (S)") {
                    ForEach(IssueStatus.allCases, id: \.self) { status in
                        Button { model.setStatus(status, for: issue) } label: {
                            MenuCheck(title: status.title, isOn: status == issue.status)
                        }
                    }
                } label: {
                    StatusIcon(status: issue.status)
                    Text(issue.status.title)
                }
                PropertyMenu(title: "Prioriteetti", help: "Vaihda prioriteetti (P)") {
                    ForEach(Priority.displayOrder, id: \.self) { priority in
                        Button { model.setPriority(priority, for: issue) } label: {
                            MenuCheck(title: priority.title, isOn: priority == issue.priority)
                        }
                    }
                } label: {
                    PriorityIcon(priority: issue.priority)
                    Text(issue.priority.title)
                        .foregroundStyle(issue.priority == .none ? .secondary : .primary)
                }
                PropertyMenu(title: "Projekti", help: "Vaihda projekti") {
                    Button("Ei projektia") { model.setProject(nil, for: issue) }
                    if !detail.projects.isEmpty { Divider() }
                    ForEach(detail.projects) { project in
                        Button { model.setProject(project.id, for: issue) } label: {
                            MenuCheck(title: project.name, isOn: project.id == issue.projectId)
                        }
                    }
                } label: {
                    Image(systemName: "cube").foregroundStyle(.secondary)
                    Text(detail.node.projectName ?? "Ei projektia")
                        .foregroundStyle(detail.node.projectName == nil ? .secondary : .primary)
                }
                PropertyMenu(title: "Cycle", help: "Vaihda cycle") {
                    Button("Ei cycleä") { model.setCycle(nil, for: issue) }
                    if !detail.cycles.isEmpty { Divider() }
                    ForEach(detail.cycles) { cycle in
                        Button { model.setCycle(cycle.id, for: issue) } label: {
                            MenuCheck(title: cycle.name, isOn: cycle.id == issue.cycleId)
                        }
                    }
                } label: {
                    Image(systemName: "arrow.trianglehead.2.clockwise.rotate.90").foregroundStyle(.secondary)
                    Text(detail.node.cycleName ?? "Ei cycleä")
                        .foregroundStyle(detail.node.cycleName == nil ? .secondary : .primary)
                }
                PropertyMenu(title: "Labelit", help: "Valitse labelit") {
                    if detail.labels.isEmpty { Text("Ei labeleita") }
                    ForEach(detail.labels) { label in
                        Toggle(label.name, isOn: Binding(
                            get: { issue.labelIds.contains(label.id) },
                            set: { on in
                                var ids = issue.labelIds.filter { $0 != label.id }
                                if on { ids.append(label.id) }
                                model.setLabels(ids, for: issue)
                            }))
                    }
                } label: {
                    if detail.node.labels.isEmpty {
                        Image(systemName: "tag").foregroundStyle(.secondary)
                        Text("Ei labeleita").foregroundStyle(.secondary)
                    } else {
                        ForEach(detail.node.labels.prefix(2)) { label in
                            Chip(text: label.name,
                                 dot: Theme.color(hex: label.color) ?? Color(nsColor: .tertiaryLabelColor))
                        }
                        if detail.node.labels.count > 2 { Chip(text: "+\(detail.node.labels.count - 2)") }
                    }
                }
                StaticProperty(title: "Alue") {
                    AreaIcon(area: detail.area)
                    Text(detail.area.name)
                }
                if let due = issue.dueDate {
                    StaticProperty(title: "Eräpäivä") {
                        Image(systemName: "calendar").foregroundStyle(.secondary)
                        Text(DisplayDate.short(due) ?? due).monospacedDigit()
                    }
                }

                Divider().padding(.vertical, 12)

                VStack(alignment: .leading, spacing: 4) {
                    if let created = DisplayDate.short(issue.createdAt) { Text("Luotu \(created)") }
                    if let updated = DisplayDate.short(issue.updatedAt) { Text("Päivitetty \(updated)") }
                    if let completed = DisplayDate.short(issue.completedAt) { Text("Valmis \(completed)") }
                }
                .font(Theme.smallFont.monospacedDigit())
                .foregroundStyle(.tertiary)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 16)
        }
        .scrollContentBackground(.hidden)
    }
}

extension Priority {
    /// Valikkojärjestys: Urgent ensin, "ei prioriteettia" viimeisenä.
    static let displayOrder: [Priority] = [.urgent, .high, .medium, .low, .none]
}

/// Ominaisuusrivi, jonka arvo on valikko.
private struct PropertyMenu<Items: View, Value: View>: View {
    var title: String
    var help: String
    @ViewBuilder var items: Items
    @ViewBuilder var label: Value

    var body: some View {
        HStack(spacing: 0) {
            Text(title)
                .foregroundStyle(.secondary)
                .frame(width: 84, alignment: .leading)
            Menu {
                items
            } label: {
                HStack(spacing: 7) { label }
                    .lineLimit(1)
                    .padding(.horizontal, 6)
                    .frame(height: 26)
                    .hoverRow()
                    .contentShape(Rectangle())
            }
            .menuStyle(.button)
            .buttonStyle(.plain)
            .menuIndicator(.hidden)
            .fixedSize()
            .padding(.leading, -6)
            .help(help)
            Spacer(minLength: 0)
        }
        .font(Theme.rowFont)
        .frame(height: 30)
    }
}

private struct StaticProperty<Value: View>: View {
    var title: String
    @ViewBuilder var value: Value

    var body: some View {
        HStack(spacing: 0) {
            Text(title)
                .foregroundStyle(.secondary)
                .frame(width: 84, alignment: .leading)
            HStack(spacing: 7) { value }
                .lineLimit(1)
            Spacer(minLength: 0)
        }
        .font(Theme.rowFont)
        .frame(height: 30)
    }
}

/// Osion otsikko, valinnainen lukumäärä ja oikealla toiminnot.
struct SectionHeading<Actions: View>: View {
    var title: String
    var detail: String?
    @ViewBuilder var actions: Actions

    var body: some View {
        HStack(alignment: .center, spacing: 8) {
            Text(title).font(Theme.sectionFont)
            if let detail {
                Text(detail).font(Theme.smallFont.monospacedDigit()).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
            actions
                .buttonStyle(.borderless)
                .controlSize(.small)
                .font(Theme.smallFont)
        }
        .frame(height: 22)
        .padding(.bottom, 8)
    }
}

/// Valikon rivi, jossa nykyinen valinta on merkitty.
private struct MenuCheck: View {
    var title: String
    var isOn: Bool

    var body: some View {
        if isOn { Label(title, systemImage: "checkmark") } else { Text(title) }
    }
}
