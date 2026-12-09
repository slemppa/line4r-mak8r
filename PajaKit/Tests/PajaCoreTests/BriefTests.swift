import Foundation
import Testing
@testable import PajaCore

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
        #expect(parsed["Problem"] == "Siilit eksyvät.\nToinen rivi.")
        #expect(parsed["Done when"] == "Kartta toimii.")
        #expect(Brief.readiness(md) == (filled: 2, total: 7))
    }

    @Test func headingsMatchTrimmedAndCaseInsensitive() {
        let md = "##   ongelma  \nA\n## VALMIS KUN\nB"
        let parsed = Brief.parse(md)
        #expect(parsed["Problem"] == "A")
        #expect(parsed["Done when"] == "B")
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
        #expect(Set(parsed.keys) == ["Problem", "Scope"])
        #expect(parsed["Problem"] == "Ongelmateksti")
        #expect(parsed["Scope"] == "### Alaotsikko\nScope-teksti")
        #expect(parsed.values.allSatisfy { !$0.contains("Tämä ei kuulu") })
    }

    @Test func headingInsideCodeFenceIsContent() {
        let md = "## Scope\n```\n## Ongelma\n```\n"
        let parsed = Brief.parse(md)
        #expect(parsed["Problem"] == nil)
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
        #expect(summary.contains("Problem"))
        #expect(summary.contains("Done when"))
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
        #expect(summary.hasPrefix("Problem"))
    }

    @Test func finnishAndEnglishHeadingsAreTheSameSections() {
        let old = "## Ongelma\nA\n## Ei scopessa\nB\n## Valmis kun\nC\n## Riippuvuudet\nD\n## Avoimet kysymykset\nE\n## Appetite\nF\n## Scope\nG"
        let new = "## Problem\nA\n## Out of scope\nB\n## Done when\nC\n## Dependencies\nD\n## Open questions\nE\n## Appetite\nF\n## Scope\nG"
        #expect(Brief.parse(old) == Brief.parse(new))
        #expect(Brief.readiness(old) == (filled: 7, total: 7))
        #expect(Brief.parse("## Ongelma\nA\n## problem\nB")["Problem"] == "A\n\nB")
    }
}
