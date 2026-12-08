import Foundation
import Testing
@testable import PajaCore

/// Näytön apurit: päivämäärät, esirenderöity Markdown ja sivupalkin lukumäärät.
@Suite struct DisplayTests {
    private var helsinki: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Helsinki")!
        return calendar
    }

    private func date(_ iso: String) -> Date { DisplayDate.date(iso)! }

    // MARK: - Päivämäärät

    @Test func parsesTimestampsWithAndWithoutFractions() {
        #expect(DisplayDate.date("2026-11-09T10:15:00.123Z") != nil)
        #expect(DisplayDate.date("2026-11-09T10:15:00Z") != nil)
        #expect(DisplayDate.date("ei päivä") == nil)
        // Toinen kutsu (välimuistista) antaa saman arvon.
        #expect(DisplayDate.date("2026-11-09T10:15:00Z") == DisplayDate.date("2026-11-09T10:15:00Z"))
    }

    @Test func localDayFromDate() {
        // 23.30 UTC on jo seuraava päivä Helsingissä.
        #expect(DisplayDate.day(date("2026-11-09T23:30:00Z"), calendar: helsinki) == "2026-11-10")
    }

    @Test func shortFormatOmitsCurrentYear() {
        let today = date("2026-11-09T12:00:00Z")
        #expect(DisplayDate.short("2026-11-29", today: today, calendar: helsinki) == "Nov 29")
        #expect(DisplayDate.short("2027-01-05", today: today, calendar: helsinki) == "Jan 5, 2027")
        #expect(DisplayDate.short(nil, today: today, calendar: helsinki) == nil)
        #expect(DisplayDate.short("", today: today, calendar: helsinki) == nil)
        #expect(DisplayDate.short("2026-xx-01", today: today, calendar: helsinki) == nil)
    }

    @Test func shortFormatConvertsTimestampToLocalDay() {
        let today = date("2026-11-09T12:00:00Z")
        #expect(DisplayDate.short("2026-11-09T23:30:00.000Z", today: today, calendar: helsinki) == "Nov 10")
        #expect(DisplayDate.short("2025-12-31T23:30:00Z", today: today, calendar: helsinki) == "Jan 1")
    }

    // MARK: - Markdown

    @Test func renderedMarkdownPreparsesInlineText() {
        let rendered = RenderedMarkdown(markdown: "## Otsikko\nTämä on **tärkeä** asia.")
        #expect(rendered.items.count == 2)
        #expect(rendered.items[0].isFirst)
        #expect(!rendered.items[1].isFirst)
        let paragraph = rendered.items[1].text!
        #expect(String(paragraph.characters) == "Tämä on tärkeä asia.")
        let strong = paragraph.runs.first { $0.inlinePresentationIntent == .stronglyEmphasized }
        #expect(strong.map { String(paragraph[$0.range].characters) } == "tärkeä")
    }

    @Test func renderedMarkdownMarksEmptySections() {
        let markdown = "## Ongelma\nSiili eksyy.\n## Appetite\n## Scope"
        let rendered = RenderedMarkdown(markdown: markdown, emptySectionPlaceholder: "Ei vielä kirjoitettu")
        let placeholders = rendered.items.filter(\.isPlaceholder)
        #expect(placeholders.count == 2)
        #expect(placeholders.allSatisfy { $0.text.map { String($0.characters) } == "Ei vielä kirjoitettu" })
        #expect(Set(rendered.items.map(\.id)).count == rendered.items.count)
        #expect(RenderedMarkdown(markdown: markdown).items.allSatisfy { !$0.isPlaceholder })
    }

    @Test func renderedMarkdownEqualityFollowsSource() {
        #expect(RenderedMarkdown(markdown: "a *b*") == RenderedMarkdown(markdown: "a *b*"))
        #expect(RenderedMarkdown(markdown: "a *b*") != RenderedMarkdown(markdown: "a *c*"))
        #expect(RenderedMarkdown(markdown: "```\nkoodi\n```").items.first?.text == nil)
    }

    // MARK: - Lukumäärät

    @Test func issueCountMatchesTreeSize() throws {
        let store = try Store(path: tempDBPath())
        let area = try store.createArea(name: "Sisu", key: "SISU", by: .sami)
        let other = try store.createArea(name: "Ihmi", key: "IHMI", by: .sami)
        let parent = try store.createIssue(areaId: area.id, title: "Ylä", status: .todo, by: .sami)
        _ = try store.createIssue(areaId: area.id, title: "Ali", status: .inProgress, parentId: parent.id, by: .sami)
        _ = try store.createIssue(areaId: other.id, title: "Muu", status: .inReview, by: .sami)
        _ = try store.createIssue(areaId: area.id, title: "Backlog", status: .backlog, by: .sami)
        let archived = try store.createIssue(areaId: area.id, title: "Arkistoitu", status: .todo, by: .sami)
        try store.archiveIssue(archived.id, by: .sami)

        func treeSize(_ groups: [IssueGroup]) -> Int {
            func count(_ nodes: [IssueNode]) -> Int { nodes.reduce(0) { $0 + 1 + count($1.children) } }
            return groups.reduce(0) { $0 + count($1.issues) }
        }
        #expect(try store.issueCount(tab: .active) == 3)
        #expect(try store.issueCount(tab: .active) == treeSize(store.myIssues(tab: .active)))
        #expect(try store.issueCount(areaId: area.id, tab: .active) == 2)
        #expect(try store.issueCount(tab: .backlog) == 1)
        #expect(try store.issueCount(tab: .all) == 4)
    }

    // MARK: - Vanhan datan tuonti

    @Test func legacyImportOnlyForDefaultDatabase() {
        let defaultPath = "/Users/x/Library/Application Support/Paja/paja.sqlite"
        #expect(LegacyImport.appliesTo(databasePath: defaultPath, defaultPath: defaultPath))
        #expect(LegacyImport.appliesTo(databasePath: "/Users/x/Library/Application Support/Paja/../Paja/paja.sqlite",
                                       defaultPath: defaultPath))
        #expect(!LegacyImport.appliesTo(databasePath: "/tmp/demo.sqlite", defaultPath: defaultPath))
    }
}
