import PajaCore
import SwiftUI

/// Markdown luettavana tekstinä: otsikot `#`–`###`, kappaleet, listat (myös `- [ ]`),
/// lainaukset ja koodilohkot. Jäsennys ja inline-muotoilu tehdään latauksessa taustasäikeessä
/// (`MarkdownCache`, `RenderedMarkdown`); piirto vain hakee valmiin tuloksen. Jos tekstiä ei ole
/// välimuistissa (esim. heti tallennuksen jälkeen ennen uutta latausta), se jäsennetään kerran tässä.
struct MarkdownView: View {
    var markdown: String
    /// Jos annettu, `##`-otsikon alle, jolla ei ole sisältöä, näytetään tämä himmeä teksti.
    var emptySectionPlaceholder: String?

    @Environment(\.markdownCache) private var cache

    init(markdown: String, emptySectionPlaceholder: String? = nil) {
        self.markdown = markdown
        self.emptySectionPlaceholder = emptySectionPlaceholder
    }

    var body: some View {
        let rendered = cache[markdown, emptySectionPlaceholder]
            ?? RenderedMarkdown(markdown: markdown, emptySectionPlaceholder: emptySectionPlaceholder)
        VStack(alignment: .leading, spacing: 7) {
            ForEach(rendered.items) { item in
                if let block = item.block {
                    BlockView(block: block, text: item.text ?? AttributedString())
                        .padding(.top, item.isFirst ? 0 : topSpacing(block))
                } else if let text = item.text {
                    Text(text)
                        .font(Theme.rowFont)
                        .foregroundStyle(.tertiary)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .textSelection(.enabled)
    }

    private func topSpacing(_ block: MarkdownBlock) -> CGFloat {
        switch block {
        case .heading(let level, _): level == 1 ? 14 : 10
        case .code, .quote, .rule: 4
        default: 0
        }
    }
}

/// Latauksessa esirenderöidyt Markdown-tekstit lähdetekstin (ja paikkamerkin) mukaan.
/// Näkymä välittää välimuistin ympäristössä alinäkymiensä `MarkdownView`ille.
struct MarkdownCache: Hashable, Sendable {
    private struct Key: Hashable, Sendable {
        var source: String
        var placeholder: String?
    }

    private var values: [Key: RenderedMarkdown] = [:]

    init() {}

    /// Rakentaa välimuistin; kutsutaan taustasäikeessä latauksen yhteydessä.
    init(_ sources: [String], emptySectionPlaceholder: String? = nil) {
        for source in sources { add(source, emptySectionPlaceholder: emptySectionPlaceholder) }
    }

    mutating func add(_ source: String, emptySectionPlaceholder: String? = nil) {
        let key = Key(source: source, placeholder: emptySectionPlaceholder)
        if values[key] == nil {
            values[key] = RenderedMarkdown(markdown: source, emptySectionPlaceholder: emptySectionPlaceholder)
        }
    }

    subscript(source: String, placeholder: String?) -> RenderedMarkdown? {
        values[Key(source: source, placeholder: placeholder)]
    }
}

extension EnvironmentValues {
    @Entry var markdownCache = MarkdownCache()
}

private struct BlockView: View {
    var block: MarkdownBlock
    /// Esirenderöity inline-teksti (otsikko, kappale, listan kohta, lainaus).
    var text: AttributedString

    var body: some View {
        switch block {
        case .heading(let level, _):
            Text(text)
                .font(Mak8rBrand.sans(level == 1 ? 20 : level == 2 ? 15 : 13, weight: .semibold))
                .tracking(level == 1 ? -0.3 : level == 2 ? -0.1 : 0)
                .lineSpacing(2)

        case .paragraph:
            paragraph(text)

        case .listItem(let marker, _, let indent):
            HStack(alignment: .firstTextBaseline, spacing: 7) {
                markerView(marker)
                    .frame(minWidth: 12, alignment: .trailing)
                paragraph(text)
                    .strikethrough(marker == .task(done: true), color: .secondary)
                    .foregroundStyle(marker == .task(done: true) ? .secondary : .primary)
            }
            .padding(.leading, CGFloat(indent) * 18 + 2)

        case .quote:
            HStack(spacing: 10) {
                RoundedRectangle(cornerRadius: 1)
                    .fill(Color(nsColor: .tertiaryLabelColor))
                    .frame(width: 2.5)
                paragraph(text).foregroundStyle(.secondary)
            }
            .fixedSize(horizontal: false, vertical: true)

        case .code(_, let code):
            ScrollView(.horizontal, showsIndicators: false) {
                Text(code)
                    .font(Mak8rBrand.mono(12))
                    .lineSpacing(2)
                    .fixedSize()
                    .padding(.horizontal, 12)
                    .padding(.vertical, 10)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.groupBackground, in: RoundedRectangle(cornerRadius: Mak8rBrand.Radius.sm, style: .continuous))

        case .rule:
            Divider().padding(.vertical, 4)
        }
    }

    private func paragraph(_ text: AttributedString) -> some View {
        Text(text)
            .font(Mak8rBrand.sans(13))
            .lineSpacing(3.5)
            .fixedSize(horizontal: false, vertical: true)
    }

    @ViewBuilder private func markerView(_ marker: MarkdownBlock.Marker) -> some View {
        switch marker {
        case .bullet:
            Text("•").font(Mak8rBrand.sans(13, weight: .bold)).foregroundStyle(.secondary)
        case .number(let n):
            Text("\(n).").font(Mak8rBrand.sans(13).monospacedDigit()).foregroundStyle(.secondary)
        case .task(let done):
            Image(systemName: done ? "checkmark.square.fill" : "square")
                .font(.system(size: 12.5))
                .foregroundStyle(done ? AnyShapeStyle(Theme.accent) : AnyShapeStyle(.tertiary))
        }
    }
}

#Preview {
    ScrollView {
        MarkdownView(markdown: """
            # Talviasu
            ## Ongelma
            Sisu tarvitsee **talviasun**, joka toimii myös `pienessä` koossa. [Linkki](https://example.com)
            ## Appetite
            ## Scope
            - Huivi kolmessa värissä
              - punainen ensin
            - [x] Luonnokset
            - [ ] Lumihiutaletausta
            1. Ensin
            2. Sitten
            > Pidetään yksinkertaisena.
            ```
            let size = 512
            ```
            """, emptySectionPlaceholder: "Ei vielä kirjoitettu")
        .padding(24)
    }
    .frame(width: 520, height: 600)
}
