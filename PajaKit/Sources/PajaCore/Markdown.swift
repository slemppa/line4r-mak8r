import Foundation

/// Markdownin lohkotason jäsennys näyttöä varten. Tuetut: otsikot `#`–`###`, kappaleet, listat
/// (`-`, `*`, `1.`, `1)`, tehtävät `- [ ]` / `- [x]`), lainaukset, aidatut koodilohkot ja vaakaviiva.
/// Inline-muotoilu (lihavointi, kursiivi, koodi, linkit) jätetään tekstiin ja tulkitaan näytössä.
public enum MarkdownBlock: Hashable, Sendable {
    public enum Marker: Hashable, Sendable {
        case bullet
        case number(Int)
        case task(done: Bool)
    }

    case heading(level: Int, text: String)
    case paragraph(String)
    /// `indent` = sisennystaso (2 välilyöntiä tai sarkain per taso).
    case listItem(marker: Marker, text: String, indent: Int)
    case quote(String)
    case code(language: String, text: String)
    case rule

    public static func parse(_ markdown: String) -> [MarkdownBlock] {
        var blocks: [MarkdownBlock] = []
        var paragraph: [String] = []
        var quote: [String] = []
        var fence: (language: String, lines: [String])?

        func flush() {
            if !paragraph.isEmpty { blocks.append(.paragraph(paragraph.joined(separator: "\n"))); paragraph = [] }
            if !quote.isEmpty { blocks.append(.quote(quote.joined(separator: "\n"))); quote = [] }
        }

        // `\r\n` on yksi Character, joten jaetaan rivinvaihtomerkeillä eikä pelkällä "\n":llä.
        for raw in markdown.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline) {
            let line = String(raw)
            let trimmed = line.trimmingCharacters(in: .whitespaces)

            if var open = fence {
                if trimmed.hasPrefix("```") {
                    blocks.append(.code(language: open.language, text: open.lines.joined(separator: "\n")))
                    fence = nil
                } else {
                    open.lines.append(line)
                    fence = open
                }
                continue
            }
            if trimmed.hasPrefix("```") {
                flush()
                fence = (String(trimmed.dropFirst(3)).trimmingCharacters(in: .whitespaces), [])
                continue
            }
            if trimmed.isEmpty { flush(); continue }

            if let heading = heading(trimmed) {
                flush(); blocks.append(heading); continue
            }
            if trimmed == "---" || trimmed == "***" || trimmed == "___" {
                flush(); blocks.append(.rule); continue
            }
            if trimmed.hasPrefix(">") {
                if !paragraph.isEmpty { flush() }
                quote.append(String(trimmed.dropFirst()).trimmingCharacters(in: .whitespaces))
                continue
            }
            if let item = listItem(line) {
                flush(); blocks.append(item); continue
            }
            if !quote.isEmpty { flush() }
            paragraph.append(trimmed)
        }
        if let open = fence {
            blocks.append(.code(language: open.language, text: open.lines.joined(separator: "\n")))
        }
        flush()
        return blocks
    }

    private static func heading(_ line: String) -> MarkdownBlock? {
        let hashes = line.prefix { $0 == "#" }.count
        guard (1...3).contains(hashes) else { return nil }
        let rest = line.dropFirst(hashes)
        guard rest.first == " " else { return nil }
        return .heading(level: hashes, text: rest.trimmingCharacters(in: .whitespaces))
    }

    private static func listItem(_ line: String) -> MarkdownBlock? {
        var width = 0
        for char in line {
            if char == " " { width += 1 } else if char == "\t" { width += 2 } else { break }
        }
        let indent = width / 2
        let body = line.drop { $0 == " " || $0 == "\t" }

        if let first = body.first, first == "-" || first == "*" || first == "+", body.dropFirst().first == " " {
            let text = body.dropFirst(2)
            for (box, done) in [("[ ] ", false), ("[x] ", true), ("[X] ", true)] where text.hasPrefix(box) {
                return .listItem(marker: .task(done: done), text: String(text.dropFirst(4)), indent: indent)
            }
            if text == "[ ]" || text == "[x]" || text == "[X]" {
                return .listItem(marker: .task(done: text != "[ ]"), text: "", indent: indent)
            }
            return .listItem(marker: .bullet, text: String(text), indent: indent)
        }
        let digits = body.prefix { $0.isASCII && $0.isNumber }
        guard !digits.isEmpty, digits.count <= 9, let number = Int(digits) else { return nil }
        let rest = body.dropFirst(digits.count)
        guard let delimiter = rest.first, delimiter == "." || delimiter == ")", rest.dropFirst().first == " " else {
            return nil
        }
        return .listItem(marker: .number(number), text: String(rest.dropFirst(2)), indent: indent)
    }
}

/// Markdown valmiiksi jäsennettynä näyttöä varten: lohkot ja niiden inline-muotoilu
/// (`AttributedString`). Rakennetaan latauksessa taustasäikeessä, jotta piirto ei jäsennä mitään.
public struct RenderedMarkdown: Hashable, Sendable {
    public struct Item: Identifiable, Hashable, Sendable {
        public var id: Int
        /// `nil` = tyhjän osion paikkamerkki.
        public var block: MarkdownBlock?
        /// Inline-muotoiltu teksti (otsikko, kappale, listan kohta, lainaus, paikkamerkki).
        /// Koodilohkolla ja vaakaviivalla `nil`.
        public var text: AttributedString?
        public var isFirst: Bool

        public var isPlaceholder: Bool { block == nil }
    }

    public var source: String
    public var items: [Item]

    /// `emptySectionPlaceholder`: jos annettu, `##`-otsikon alle, jolla ei ole sisältöä,
    /// lisätään paikkamerkki tällä tekstillä (briefin puuttuvat osiot).
    public init(markdown: String, emptySectionPlaceholder: String? = nil) {
        source = markdown
        let blocks = MarkdownBlock.parse(markdown)
        var items: [Item] = []
        for (index, block) in blocks.enumerated() {
            items.append(Item(id: items.count, block: block, text: Self.text(of: block), isFirst: index == 0))
            if let placeholder = emptySectionPlaceholder, case .heading(2, _) = block {
                let next = index + 1 < blocks.count ? blocks[index + 1] : nil
                let empty: Bool
                if case .heading = next { empty = true } else { empty = next == nil }
                if empty {
                    items.append(Item(id: items.count, block: nil, text: AttributedString(placeholder), isFirst: false))
                }
            }
        }
        self.items = items
    }

    public var isEmpty: Bool { items.isEmpty }

    private static func text(of block: MarkdownBlock) -> AttributedString? {
        switch block {
        case .heading(_, let text), .paragraph(let text), .listItem(_, let text, _), .quote(let text):
            inline(text)
        case .code, .rule:
            nil
        }
    }

    /// Inline-muotoilu (lihavointi, kursiivi, koodi, linkit); virheellinen syntaksi näytetään tekstinä.
    public static func inline(_ text: String) -> AttributedString {
        (try? AttributedString(markdown: text, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)))
            ?? AttributedString(text)
    }
}
