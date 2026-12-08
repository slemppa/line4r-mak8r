import PajaCore
import SwiftUI

/// Alueen Docs-kohde: dokumenttilista ja siitä avattava dokumentti.
struct AreaDocsScreen: View {
    var areaId: String

    @Environment(AppModel.self) private var model
    @State private var docs: [Doc]?
    @State private var error: String?

    private var areaName: String { model.areasById[areaId]?.name ?? "" }

    var body: some View {
        VStack(spacing: 0) {
            PanelHeader(crumbs: ["Paja", areaName], title: "Docs")
            TitlebarClearance()
            content
        }
        .task(id: ProjectLoadKey(scope: areaId, revision: model.revision)) {
            let areaId = areaId
            let result = await model.store.loadInBackground { try $0.docs(areaId: areaId) }
            guard !Task.isCancelled else { return }
            switch result {
            case .success(let value): docs = value; error = nil
            case .failure(let failure): error = "\(failure)"
            }
        }
    }

    private func openDoc(_ doc: Doc) {
        model.open(.doc(doc, crumbs: ["Paja", areaName, "Docs"]), backTitle: "Docs")
    }

    @ViewBuilder private var content: some View {
        if let docs {
            if docs.isEmpty {
                EmptyListView(title: "Ei dokumentteja", systemImage: "doc.text")
            } else {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(docs) { doc in DocRow(doc: doc) { openDoc(doc) } }
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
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

/// Dokumentti luettavana: otsikko, muokkauspäivä ja sisältö Markdownina kapeassa sarakkeessa.
/// Ladataan uudelleen, kun tietokanta muuttuu (esim. Claude päivittää dokumentin).
struct DocView: View {
    var docId: String
    var initial: Doc
    var crumbs: [String]
    var backTitle: String
    var onBack: () -> Void

    @Environment(AppModel.self) private var model
    @State private var doc: Doc?
    @State private var markdown = MarkdownCache()

    var body: some View {
        let doc = doc ?? initial
        VStack(spacing: 0) {
            DetailHeader(crumbs: crumbs, title: doc.title.isEmpty ? "(nimetön)" : doc.title,
                         backTitle: backTitle, onBack: onBack)
            TitlebarClearance()
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    Text(doc.title.isEmpty ? "(nimetön)" : doc.title)
                        .font(Mak8rBrand.sans(24, weight: .semibold))
                        .tracking(-0.4)
                        .textSelection(.enabled)
                        .padding(.bottom, 6)
                    if let updated = DisplayDate.short(doc.updatedAt) {
                        Text("Päivitetty \(updated)")
                            .font(Theme.smallFont.monospacedDigit())
                            .foregroundStyle(.tertiary)
                            .padding(.bottom, 22)
                    }
                    if doc.body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        Text("Tyhjä dokumentti.").font(Theme.rowFont).foregroundStyle(.tertiary)
                    } else {
                        MarkdownView(markdown: doc.body)
                    }
                }
                .padding(.horizontal, 36)
                .padding(.top, 20)
                .padding(.bottom, 48)
                .frame(maxWidth: 720, alignment: .leading)
                .frame(maxWidth: .infinity)
            }
            .scrollContentBackground(.hidden)
            .environment(\.markdownCache, markdown)
        }
        .task(id: model.revision) {
            let id = docId, current = doc, cached = markdown
            let result = await model.store.loadInBackground { store -> (Doc, MarkdownCache) in
                let doc = try store.doc(id: id)
                // Sama sisältö: ei jäsennetä uudelleen.
                if doc == current, cached[doc.body, nil] != nil { return (doc, cached) }
                return (doc, MarkdownCache([doc.body]))
            }
            guard !Task.isCancelled else { return }
            switch result {
            case .success(let (value, rendered)):
                if value.archivedAt != nil { onBack(); return }
                // Muuttumaton dokumentti ei aiheuta uutta piirtoa.
                if self.doc != value { self.doc = value }
                if markdown != rendered { markdown = rendered }
            case .failure(let failure):
                if case StoreError.notFound = failure { onBack() }
            }
        }
    }
}
