import Foundation
import Testing
@testable import PajaCore

@Suite struct ActivitySummaryTests {
    private func en(_ s: String, _ type: String) -> String { ActivitySummary.english(s, entityType: type) }

    @Test func translatesOldFinnishRows() {
        #expect(en("loi issuen SISU-12: Leikkaa traileri", "issue") == "created issue SISU-12: Leikkaa traileri")
        #expect(en("arkistoi issuen SISU-12", "issue") == "archived issue SISU-12")
        #expect(en("SISU-12: tila: Todo → Done, labelit muutettu, järjestys", "issue")
                == "SISU-12: status: Todo → Done, labels changed, order")
        #expect(en("SISU-12: prioriteetti: Ei prioriteettia → High, eräpäivä: – → 2026-12-01", "issue")
                == "SISU-12: priority: No priority → High, due date: – → 2026-12-01")
        #expect(en("SISU-12: otsikko: Uusi, ja pilkku, kuvaus muutettu", "issue")
                == "SISU-12: title: Uusi, ja pilkku, description changed")
        #expect(en("loi projektin Talvi: osa 2 alueeseen SISU", "project") == "created project Talvi: osa 2 in area SISU")
        #expect(en("nimi: A → B, tila: Shaping → Shaped, tavoitepäivä: 2026-12-24", "project")
                == "name: A → B, status: Shaping → Shaped, target date: 2026-12-24")
        #expect(en("päivitti projektin Talvi briefin", "brief") == "updated the brief of project Talvi")
        #expect(en("loi alueen SISU: Sisu", "area") == "created area SISU: Sisu")
        #expect(en("tunnus: SIS → SISU, väri, ikoni: map", "area") == "key: SIS → SISU, color, icon: map")
        #expect(en("kommentoi SISU-3: Hyvä", "comment") == "commented on SISU-3: Hyvä")
        #expect(en("kommentoi projektia Talvi (päätös): Tehdään", "comment") == "commented on project Talvi (decision): Tehdään")
        #expect(en("kommentoi SISU-3 (edistyminen): Valmis", "comment") == "commented on SISU-3 (progress): Valmis")
        #expect(en("loi labelin Design", "label") == "created label Design")
        #expect(en("loi cyclen Build A (2026-12-07 – 2026-12-20)", "cycle") == "created cycle Build A (2026-12-07 – 2026-12-20)")
        #expect(en("päivitti dokumentin (nimetön)", "doc") == "updated document (untitled)")
        #expect(en("loi dokumentin Muistiinpanot", "doc") == "created document Muistiinpanot")
    }

    @Test func translatesLegacyImportedRows() {
        #expect(en("muutti tilan: Tehtävä → Työn alla", "issue") == "changed status: Todo → In Progress")
        #expect(en("muutti prioriteetin: Kiireellinen", "issue") == "changed priority: Urgent")
        #expect(en("siirsi projektiin Talvi", "issue") == "moved to project Talvi")
        #expect(en("muutos", "issue") == "change")
    }

    @Test func leavesEnglishAndUnknownRowsUntouched() {
        for (s, type) in [("created issue SISU-1: Loi issuen", "issue"), ("SISU-1: status: Todo → Done", "issue"),
                          ("commented on project Talvi (decision): kommentoi", "comment"), ("jotain muuta", "issue"),
                          ("loi issuen X", "unknown"), ("name: tila: x", "project")] {
            #expect(en(s, type) == s)
        }
    }

    @Test func newRowsAreWrittenInEnglish() throws {
        let store = try Store(path: tempDBPath())
        let area = try store.createArea(name: "Sisu", key: "SISU", color: "", icon: "", by: .claude)
        let issue = try store.createIssue(areaId: area.id, title: "Eka", by: .claude)
        _ = try store.updateIssue(issue.id, patch: { var p = IssuePatch(); p.status = .done; return p }(), by: .claude)
        let rows = try store.inbox(since: Date(timeIntervalSince1970: 0)).map(\.summary)
        #expect(rows.contains("created area SISU: Sisu"))
        #expect(rows.contains("created issue SISU-1: Eka"))
        #expect(rows.contains("SISU-1: status: Backlog → Done"))
    }
}
