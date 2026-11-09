import Foundation
import Testing
@testable import Line4rCore

@Suite struct BriefTests {
    @Test func sectionsMatchProjectTemplate() {
        #expect(Brief.sections == Project.briefSections)
        #expect(Brief.sections.count == 7)
    }

    @Test func readinessCountsNonEmptySections() {
        #expect(Brief.readiness(Project.briefTemplate) == (filled: 0, total: 7))

        let md = """
            ## Ongelma
            Siilit eksyvät.

            ## Appetite
               \t

            ## Scope
            - kartta
            - kompassi

            ## Ei scopessa

            ## Valmis kun
            ## Riippuvuudet
            ## Avoimet kysymykset
            """
        #expect(Brief.readiness(md) == (filled: 2, total: 7))
    }

    @Test func crlfBriefIsParsed() {
        let md = "## Ongelma\r\nSiilit eksyvät.\r\nToinen rivi.\r\n\r\n## Valmis kun\r\nKartta toimii.\r\n"
        let parsed = Brief.parse(md)
        #expect(parsed["Ongelma"] == "Siilit eksyvät.\nToinen rivi.")
        #expect(parsed["Valmis kun"] == "Kartta toimii.")
        #expect(Brief.readiness(md) == (filled: 2, total: 7))
    }

    @Test func headingsMatchTrimmedAndCaseInsensitive() {
        let md = "##   ongelma  \nA\n## VALMIS KUN\nB"
        let parsed = Brief.parse(md)
        #expect(parsed["Ongelma"] == "A")
        #expect(parsed["Valmis kun"] == "B")
    }

    @Test func parseIgnoresUnknownHeadings() {
        let md = """
            Johdanto ennen otsikoita.
            ## Ongelma
            Ongelmateksti
            ## Muistiinpanot
            Tämä ei kuulu mihinkään osioon.
            ## Scope
            ### Alaotsikko
            Scope-teksti
            """
        let parsed = Brief.parse(md)
        #expect(Set(parsed.keys) == ["Ongelma", "Scope"])
        #expect(parsed["Ongelma"] == "Ongelmateksti")
        #expect(parsed["Scope"] == "### Alaotsikko\nScope-teksti")
        #expect(parsed.values.allSatisfy { !$0.contains("Tämä ei kuulu") })
    }

    @Test func headingInsideCodeFenceIsContent() {
        let md = "## Scope\n```\n## Ongelma\n```\n"
        let parsed = Brief.parse(md)
        #expect(parsed["Ongelma"] == nil)
        #expect(parsed["Scope"] == "```\n## Ongelma\n```")
    }

    @Test func summaryContainsProblemAndDone() {
        let md = """
            ## Ongelma
            Siilit eksyvät metsässä.
            ## Scope
            Kartta ja kompassi.
            ## Valmis kun
            Siili löytää kotiin.
            """
        let summary = Brief.summary(md)
        #expect(summary.contains("Siilit eksyvät metsässä."))
        #expect(summary.contains("Siili löytää kotiin."))
        #expect(summary.contains("Ongelma"))
        #expect(summary.contains("Valmis kun"))
        #expect(!summary.contains("Kartta"))
    }

    @Test func summaryOfEmptyBriefIsEmpty() {
        #expect(Brief.summary(Project.briefTemplate) == "")
    }

    @Test func summaryIsTruncatedAt600() {
        let long = String(repeating: "pääsiäinen 🦔 ", count: 200)
        let summary = Brief.summary("## Ongelma\n\(long)\n## Valmis kun\nloppu")
        #expect(summary.count <= 600)
        #expect(summary.hasSuffix("…"))
        #expect(summary.hasPrefix("Ongelma"))
    }
}
