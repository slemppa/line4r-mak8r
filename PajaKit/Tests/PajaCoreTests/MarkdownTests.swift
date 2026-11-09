import Testing
@testable import PajaCore

@Suite struct MarkdownTests {
    @Test func headingsUpToThreeLevels() {
        let blocks = MarkdownBlock.parse("# Yksi\n## Kaksi\n### Kolme\n#### Neljä")
        #expect(blocks == [
            .heading(level: 1, text: "Yksi"), .heading(level: 2, text: "Kaksi"), .heading(level: 3, text: "Kolme"),
            .paragraph("#### Neljä"),
        ])
    }

    @Test func paragraphLinesJoinUntilBlankLine() {
        let blocks = MarkdownBlock.parse("Eka rivi\ntoka rivi\n\nUusi kappale")
        #expect(blocks == [.paragraph("Eka rivi\ntoka rivi"), .paragraph("Uusi kappale")])
    }

    @Test func listsAndTasks() {
        let blocks = MarkdownBlock.parse("- yksi\n* kaksi\n- [ ] tekemättä\n- [x] tehty\n1. numero\n12) toinen")
        #expect(blocks == [
            .listItem(marker: .bullet, text: "yksi", indent: 0),
            .listItem(marker: .bullet, text: "kaksi", indent: 0),
            .listItem(marker: .task(done: false), text: "tekemättä", indent: 0),
            .listItem(marker: .task(done: true), text: "tehty", indent: 0),
            .listItem(marker: .number(1), text: "numero", indent: 0),
            .listItem(marker: .number(12), text: "toinen", indent: 0),
        ])
    }

    @Test func nestedListIndent() {
        let blocks = MarkdownBlock.parse("- ylä\n  - ala\n    - alin")
        #expect(blocks.map { if case .listItem(_, _, let indent) = $0 { indent } else { -1 } } == [0, 1, 2])
    }

    @Test func quoteLinesMerge() {
        #expect(MarkdownBlock.parse("> eka\n> toka") == [.quote("eka\ntoka")])
    }

    @Test func fencedCodeKeepsContentVerbatim() {
        let blocks = MarkdownBlock.parse("```swift\n# ei otsikko\n- ei lista\n\n```\nperään")
        #expect(blocks == [.code(language: "swift", text: "# ei otsikko\n- ei lista\n"), .paragraph("perään")])
    }

    @Test func unclosedFenceRunsToEnd() {
        #expect(MarkdownBlock.parse("```\nkoodi") == [.code(language: "", text: "koodi")])
    }

    @Test func emptyAndCRLF() {
        #expect(MarkdownBlock.parse("") == [])
        #expect(MarkdownBlock.parse("  \n\n") == [])
        #expect(MarkdownBlock.parse("## Ongelma\r\nTeksti\r\n") == [.heading(level: 2, text: "Ongelma"),
                                                                     .paragraph("Teksti")])
    }

    @Test func horizontalRule() {
        #expect(MarkdownBlock.parse("a\n\n---\n\nb") == [.paragraph("a"), .rule, .paragraph("b")])
    }
}
