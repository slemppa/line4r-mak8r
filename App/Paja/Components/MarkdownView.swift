import PajaCore
import SwiftUI

/// Markdown luettavana tekstinä: otsikot `#`–`###`, kappaleet, listat (myös `- [ ]`),
/// lainaukset ja koodilohkot. Inline-muotoilu tulee `AttributedString(markdown:)`-rakentajasta.
/// Lohkot jäsennetään kerran alustuksessa, ei jokaisella piirrolla.
struct MarkdownView: View {
    private let items: [Item]

    /// `emptySectionPlaceholder`: jos annettu, `##`-otsikon alle, jolla ei ole sisältöä,
    /// näytetään tämä himmeä teksti (briefin puuttuvat osiot).
    init(markdown: String, emptySectionPlaceholder: String? = nil) {
        let blocks = MarkdownBlock.parse(markdown)
        var items: [Item] = []
        for (index, block) in blocks.enumerated() {
            items.append(Item(id: items.count, block: block, isFirst: index == 0))
            if let placeholder = emptySectionPlaceholder, case .heading(2, _) = block {
                let next = index + 1 < blocks.count ? blocks[index + 1] : nil
                let empty: Bool
                if case .heading = next { empty = true } else { empty = next == nil }
                if empty { items.append(Item(id: items.count, block: nil, placeholder: placeholder)) }
            }
        }
        self.items = items
    }

    fileprivate struct Item: Identifiable {
        var id: Int
        var block: MarkdownBlock?
        var placeholder: String?
        var isFirst = false
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            ForEach(items) { item in
                if let block = item.block {
                    BlockView(block: block)
                        .padding(.top, item.isFirst ? 0 : topSpacing(block))
                } else if let placeholder = item.placeholder {
                    Text(placeholder)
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

private struct BlockView: View {
    var block: MarkdownBlock

    var body: some View {
        switch block {
        case .heading(let level, let text):
            Text(inline(text))
                .font(.system(size: level == 1 ? 20 : level == 2 ? 15 : 13, weight: .semibold))
                .tracking(level == 1 ? -0.3 : level == 2 ? -0.1 : 0)
                .lineSpacing(2)

        case .paragraph(let text):
            body(text)

        case .listItem(let marker, let text, let indent):
            HStack(alignment: .firstTextBaseline, spacing: 7) {
                markerView(marker)
                    .frame(minWidth: 12, alignment: .trailing)
                body(text)
                    .strikethrough(marker == .task(done: true), color: .secondary)
                    .foregroundStyle(marker == .task(done: true) ? .secondary : .primary)
            }
            .padding(.leading, CGFloat(indent) * 18 + 2)

        case .quote(let text):
            HStack(spacing: 10) {
                RoundedRectangle(cornerRadius: 1)
                    .fill(Color(nsColor: .tertiaryLabelColor))
                    .frame(width: 2.5)
                body(text).foregroundStyle(.secondary)
            }
            .fixedSize(horizontal: false, vertical: true)

        case .code(_, let text):
            ScrollView(.horizontal, showsIndicators: false) {
                Text(text)
                    .font(.system(size: 12, design: .monospaced))
                    .lineSpacing(2)
                    .fixedSize()
                    .padding(.horizontal, 12)
                    .padding(.vertical, 10)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.groupBackground, in: RoundedRectangle(cornerRadius: 7, style: .continuous))

        case .rule:
            Divider().padding(.vertical, 4)
        }
    }

    private func body(_ text: String) -> some View {
        Text(inline(text))
            .font(.system(size: 13))
            .lineSpacing(3.5)
            .fixedSize(horizontal: false, vertical: true)
    }

    @ViewBuilder private func markerView(_ marker: MarkdownBlock.Marker) -> some View {
        switch marker {
        case .bullet:
            Text("•").font(.system(size: 13, weight: .bold)).foregroundStyle(.secondary)
        case .number(let n):
            Text("\(n).").font(.system(size: 13).monospacedDigit()).foregroundStyle(.secondary)
        case .task(let done):
            Image(systemName: done ? "checkmark.square.fill" : "square")
                .font(.system(size: 12.5))
                .foregroundStyle(done ? AnyShapeStyle(Theme.accent) : AnyShapeStyle(.tertiary))
        }
    }

    private func inline(_ text: String) -> AttributedString {
        (try? AttributedString(markdown: text, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)))
            ?? AttributedString(text)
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
