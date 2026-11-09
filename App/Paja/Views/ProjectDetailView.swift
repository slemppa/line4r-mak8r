import PajaCore
import SwiftUI

/// Projektinäkymä: brief, issuet, päätökset ja dokumentit, oikealla ominaisuuspaneeli.
struct ProjectDetailView: View {
    var projectId: String
    /// Edellisen näkymän nimi takaisin-painikkeen ohjeeseen.
    var backTitle: String

    @Environment(AppModel.self) private var model
    @State private var loaded: LoadedProject?
    @State private var error: String?

    var body: some View {
        VStack(spacing: 0) {
            DetailHeader(crumbs: crumbs, title: loaded?.detail.project.name ?? "",
                         backTitle: backTitle, onBack: model.back)
            TitlebarClearance()
            content
        }
        .task(id: ProjectLoadKey(scope: projectId, revision: model.revision)) { await load() }
    }

    private func openDoc(_ doc: Doc) {
        guard let loaded else { return }
        model.open(.doc(doc, crumbs: ["Paja", loaded.detail.area.name, loaded.detail.project.name]),
                   backTitle: loaded.detail.project.name)
    }

    private var crumbs: [String] {
        guard let loaded else { return ["Paja"] }
        return ["Paja", loaded.detail.area.name, backTitle]
    }

    @ViewBuilder private var content: some View {
        if let loaded {
            HStack(spacing: 0) {
                ScrollView {
                    ProjectMainColumn(loaded: loaded, areas: model.areasById) { openDoc($0) }
                        .padding(.horizontal, 36)
                        .padding(.top, 20)
                        .padding(.bottom, 40)
                        .frame(maxWidth: 820)
                        .frame(maxWidth: .infinity)
                }
                .scrollContentBackground(.hidden)
                Divider()
                ProjectProperties(loaded: loaded)
                    .frame(width: 252)
            }
        } else if let error {
            EmptyListView(title: error, systemImage: "exclamationmark.triangle")
        } else {
            Color.clear
        }
    }

    private func load() async {
        let id = projectId
        switch await model.store.loadInBackground({ try LoadedProject(detail: $0.projectDetail(id: id)) }) {
        case .success(let value):
            let first = loaded == nil
            loaded = value; error = nil
            model.openProjectAreaId = value.detail.area.id
            // Kehitys: `PAJA_OPEN_DOC=<otsikko>` avaa projektin dokumentin (kuvakaappaukset).
            if first, let title = ProcessInfo.processInfo.environment["PAJA_OPEN_DOC"],
               let doc = value.detail.docs.first(where: { $0.title == title }) {
                openDoc(doc)
            }
        case .failure(let failure):
            // Projekti on voitu arkistoida toisaalla: palataan listaan.
            if case StoreError.notFound = failure, loaded != nil { model.back(); return }
            error = "\(failure)"
        }
    }
}

/// Projektin data ja siitä lasketut arvot (briefin jäsennys tehdään taustasäikeessä).
struct LoadedProject: Sendable {
    var detail: ProjectDetail
    /// Täytetyt vakio-osiot briefin järjestyksessä.
    var filled: [Bool]
    var briefIsEmpty: Bool

    init(detail: ProjectDetail) {
        self.detail = detail
        let parsed = Brief.parse(detail.project.brief)
        filled = Brief.sections.map { !(parsed[$0] ?? "").isEmpty }
        briefIsEmpty = detail.project.brief.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
}

// MARK: - Otsikkopalkki

/// Otsikkopalkki takaisin-painikkeella. ⌘[ palaa; Esc käsitellään koko ikkunassa (RootView).
struct DetailHeader: View {
    var crumbs: [String]
    var title: String
    var backTitle: String
    var onBack: () -> Void

    var body: some View {
        HStack(spacing: 0) {
            Button(action: onBack) {
                Image(systemName: "chevron.left")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .frame(width: 26, height: 26)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.borderless)
            .keyboardShortcut("[", modifiers: .command)
            .help("Takaisin: \(backTitle)")
            .padding(.leading, 8)
            PanelHeader(crumbs: crumbs, title: title)
                .padding(.leading, -8)
        }
    }
}

// MARK: - Pääsarake

private struct ProjectMainColumn: View {
    var loaded: LoadedProject
    var areas: [String: Area]
    var openDoc: (Doc) -> Void

    @State private var collapsed: Set<String> = []

    private var detail: ProjectDetail { loaded.detail }

    var body: some View {
        LazyVStack(alignment: .leading, spacing: 0) {
            column
        }
        .preference(key: VisibleIssuesKey.self, value: IssueGroupRows.visibleIssues(detail.issueGroups,
                                                                                     collapsed: collapsed))
    }

    @ViewBuilder private var column: some View {
        Group {
            HStack(spacing: 10) {
                AreaIcon(area: detail.area, size: 16)
                Text(detail.area.name)
                    .font(Theme.rowFont)
                    .foregroundStyle(.secondary)
            }
            .padding(.bottom, 8)
            Text(detail.project.name)
                .font(.system(size: 24, weight: .semibold))
                .tracking(-0.4)
                .textSelection(.enabled)
                .padding(.bottom, 22)

            SectionTitle(title: "Brief", detail: "\(loaded.filled.filter { $0 }.count)/\(loaded.filled.count) osiota")
            if loaded.briefIsEmpty {
                Text("Briefiä ei ole vielä kirjoitettu.")
                    .font(Theme.rowFont)
                    .foregroundStyle(.tertiary)
            } else {
                MarkdownView(markdown: detail.project.brief, emptySectionPlaceholder: "Ei vielä kirjoitettu")
            }

            SectionTitle(title: "Issuet", detail: "\(IssueGroupRows.count(detail.issueGroups.flatMap(\.issues)))")
                .padding(.top, 30)
            if detail.issueGroups.isEmpty {
                Text("Projektissa ei ole issueita.")
                    .font(Theme.rowFont)
                    .foregroundStyle(.tertiary)
            } else {
                IssueGroupRows(groups: detail.issueGroups, collapsed: $collapsed, showsProject: false)
                    .padding(.horizontal, -12)
            }

            if !detail.decisions.isEmpty {
                SectionTitle(title: "Päätökset", detail: "\(detail.decisions.count)")
                    .padding(.top, 30)
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(detail.decisions) { DecisionRow(comment: $0) }
                }
            }

            if !detail.docs.isEmpty {
                SectionTitle(title: "Dokumentit", detail: "\(detail.docs.count)")
                    .padding(.top, 30)
                VStack(spacing: 0) {
                    ForEach(detail.docs) { doc in DocRow(doc: doc) { openDoc(doc) } }
                }
                .padding(.horizontal, -12)
            }
        }
    }
}

private struct SectionTitle: View {
    var title: String
    var detail: String?

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(title).font(.system(size: 13, weight: .semibold))
            if let detail {
                Text(detail).font(Theme.smallFont.monospacedDigit()).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
        .padding(.bottom, 10)
    }
}

/// Päätös: aksenttiviiva vasemmalla, teksti, tekijä ja päivä.
private struct DecisionRow: View {
    var comment: Comment

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            RoundedRectangle(cornerRadius: 1)
                .fill(Theme.accent.opacity(0.7))
                .frame(width: 2.5)
            VStack(alignment: .leading, spacing: 5) {
                MarkdownView(markdown: comment.body)
                HStack(spacing: 6) {
                    AuthorBadge(author: comment.author)
                    if let date = ShortDate.format(comment.createdAt) {
                        Text(date).monospacedDigit()
                    }
                }
                .font(Theme.smallFont)
                .foregroundStyle(.secondary)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(.vertical, 8)
    }
}

/// Tekijä: Clauden kirjoittamat merkitään erikseen.
struct AuthorBadge: View {
    var author: PajaCore.Actor

    var body: some View {
        switch author {
        case .claude:
            HStack(spacing: 4) {
                Image(systemName: "sparkle").font(.system(size: 9, weight: .semibold))
                Text("Claude")
            }
            .foregroundStyle(Theme.accent)
        case .sami:
            Text("Sami")
        }
    }
}

/// Dokumenttirivi: ikoni, otsikko, ensimmäinen rivi ja muokkauspäivä.
struct DocRow: View {
    var doc: Doc
    var open: () -> Void

    @State private var isHovered = false

    var body: some View {
        Button(action: open) {
            HStack(spacing: 10) {
                Image(systemName: "doc.text")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .frame(width: 16)
                Text(doc.title.isEmpty ? "(nimetön)" : doc.title)
                    .font(.system(size: 13, weight: .medium))
                    .lineLimit(1)
                Text(DocRow.firstLine(doc.body))
                    .font(Theme.rowFont)
                    .foregroundStyle(.tertiary)
                    .lineLimit(1)
                    .truncationMode(.tail)
                Spacer(minLength: 8)
                if let date = ShortDate.format(doc.updatedAt) {
                    Text(date)
                        .font(Theme.smallFont.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 12)
            .frame(height: 36)
            .background(isHovered ? Theme.hoverBackground : .clear,
                        in: RoundedRectangle(cornerRadius: 6, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
    }

    /// Ensimmäinen ei-tyhjä rivi ilman otsikkomerkkejä.
    static func firstLine(_ body: String) -> String {
        let line = body.split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .first { !$0.isEmpty } ?? ""
        return String(line.drop { $0 == "#" || $0 == " " || $0 == ">" || $0 == "-" })
    }
}

// MARK: - Ominaisuuspaneeli

private struct ProjectProperties: View {
    var loaded: LoadedProject

    private var project: Project { loaded.detail.project }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                PropertyRow(title: "Tila") {
                    ProjectStatusIcon(status: project.status)
                    Text(project.status.title)
                }
                PropertyRow(title: "Alue") {
                    AreaIcon(area: loaded.detail.area)
                    Text(loaded.detail.area.name)
                }
                PropertyRow(title: "Eteneminen") {
                    ProgressRing(done: loaded.detail.done, total: loaded.detail.total)
                    Text(loaded.detail.total == 0 ? "Ei issueita" : "\(loaded.detail.done)/\(loaded.detail.total) valmiina")
                        .monospacedDigit()
                }
                PropertyRow(title: "Appetite") {
                    Image(systemName: "hourglass").foregroundStyle(.secondary)
                    Text(project.appetite.flatMap { $0.isEmpty ? nil : $0 } ?? "–")
                }
                PropertyRow(title: "Target") {
                    Image(systemName: "calendar").foregroundStyle(.secondary)
                    Text(ShortDate.format(project.targetDate) ?? "–").monospacedDigit()
                }

                Divider().padding(.vertical, 12)

                Text("Brief")
                    .font(Theme.smallFont.weight(.medium))
                    .foregroundStyle(.secondary)
                    .padding(.bottom, 8)
                ForEach(Array(zip(Brief.sections, loaded.filled)), id: \.0) { section, isFilled in
                    HStack(spacing: 8) {
                        Image(systemName: isFilled ? "checkmark.circle.fill" : "circle")
                            .font(.system(size: 12))
                            .foregroundStyle(isFilled ? AnyShapeStyle(Theme.accent) : AnyShapeStyle(.tertiary))
                        Text(section)
                            .foregroundStyle(isFilled ? .primary : .secondary)
                    }
                    .font(Theme.rowFont)
                    .frame(height: 24)
                }

                Divider().padding(.vertical, 12)

                VStack(alignment: .leading, spacing: 4) {
                    if let created = ShortDate.format(project.createdAt) { Text("Luotu \(created)") }
                    if let updated = ShortDate.format(project.updatedAt) { Text("Päivitetty \(updated)") }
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

private struct PropertyRow<Value: View>: View {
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
