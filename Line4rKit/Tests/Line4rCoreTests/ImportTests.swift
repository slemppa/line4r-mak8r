import Foundation
import Testing
@testable import Line4rCore

/// Polku fixtureen lähdepuussa (ei SPM-resurssi, jotta Package.swiftiin ei tarvitse koskea).
private func fixturePath(_ name: String = "legacy.json") -> String {
    URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        .appendingPathComponent("Fixtures").appendingPathComponent(name).path
}

/// Kirjoittaa JSONin väliaikaiseen tiedostoon ja palauttaa polun.
private func tempJSON(_ text: String) throws -> String {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("line4r-legacy-\(UUID().uuidString).json")
    try text.write(to: url, atomically: true, encoding: .utf8)
    return url.path
}

@Suite struct ImportTests {
    @Test func importsAllEntities() throws {
        let store = try Store(path: tempDBPath())
        let report = try LegacyImport.run(jsonPath: fixturePath(), into: store)
        #expect(!report.skipped)
        #expect(report.areas == 4)
        #expect(report.labels == 6)
        #expect(report.issues == 1)
        #expect(report.comments == 1)
        #expect(report.docs == 1)
        #expect(report.activity == 1)

        #expect(try store.areas().map(\.key) == ["IHM", "ARK", "SISU", "YT"])
        let ihm = try store.area(key: "IHM")
        #expect(ihm.id == "f76d12234cfc7450")
        #expect(ihm.icon == "brain.head.profile")
        #expect(ihm.color == "#8b5cf6")
        #expect(ihm.issueCounter == 1)

        let issue: Line4rCore.Issue = try store.issue(identifier: "IHM-1")
        #expect(issue.title == "Tervetuloa Line4riin 👋")
        #expect(issue.id == "0e032116953a3bc7")
        #expect(issue.areaId == ihm.id)
        #expect(issue.projectId == nil)
        #expect(issue.status == .todo)
        #expect(issue.priority == .medium)
        #expect(issue.labelIds == ["73781c3d85c46a23"])
        #expect(issue.createdAt == "2026-11-09T06:54:31.060Z")

        let labels: [Line4rCore.Label] = try store.labels()
        #expect(Set(labels.map(\.name)) == ["Bugi", "Ominaisuus", "Idea", "Sisältö", "Design", "Markkinointi"])

        let comments: [Line4rCore.Comment] = try store.comments(issueId: issue.id)
        #expect(comments.count == 1)
        #expect(comments.first?.author == .sami)
        #expect(comments.first?.kind == .note)
        #expect(comments.first?.body == "Ensimmäinen kommentti 🦔")

        let docs = try store.docs(areaId: ihm.id)
        #expect(docs.map(\.id) == ["d0c0000000000001"])
        #expect(docs.first?.projectId == nil)
        #expect(docs.first?.title == "Muistiinpanot")
    }

    @Test func emojiIconsAreMappedToSymbols() throws {
        let store = try Store(path: tempDBPath())
        _ = try LegacyImport.run(jsonPath: fixturePath(), into: store)
        let icons = Dictionary(uniqueKeysWithValues: try store.areas().map { ($0.key, $0.icon) })
        #expect(icons == ["IHM": "brain.head.profile", "ARK": "map", "SISU": "pawprint", "YT": "play.rectangle"])
    }

    @Test func symbolNameMapping() {
        #expect(LegacyImport.symbolName(forLegacyIcon: "map") == "map")
        #expect(LegacyImport.symbolName(forLegacyIcon: "folder.fill") == "folder.fill")
        #expect(LegacyImport.symbolName(forLegacyIcon: "") == "square.grid.2x2")
        #expect(LegacyImport.symbolName(forLegacyIcon: nil) == "square.grid.2x2")
        #expect(LegacyImport.symbolName(forLegacyIcon: "🚀") == "square.grid.2x2")
        #expect(LegacyImport.symbolName(forLegacyIcon: "▶") == "play.rectangle")
    }

    @Test func importIsRunOnce() throws {
        let store = try Store(path: tempDBPath())
        _ = try LegacyImport.run(jsonPath: fixturePath(), into: store)
        let second = try LegacyImport.run(jsonPath: fixturePath(), into: store)
        #expect(second.skipped)
        #expect(second.areas == 0 && second.issues == 0)
        #expect(try store.areas().count == 4)
        #expect(try store.issues().count == 1)
        #expect(try store.labels().count == 6)
        let issue: Line4rCore.Issue = try store.issue(identifier: "IHM-1")
        #expect(try store.comments(issueId: issue.id).count == 1)
    }

    @Test func issueCounterContinues() throws {
        let store = try Store(path: tempDBPath())
        _ = try LegacyImport.run(jsonPath: fixturePath(), into: store)
        let ihm = try store.area(key: "IHM")
        let next = try store.createIssue(areaId: ihm.id, title: "Seuraava", by: .sami)
        #expect(next.identifier == "IHM-2")
    }

    @Test func missingFieldsAndOldStatusesAreTolerated() throws {
        let path = try tempJSON("""
            {
              "projects": [{ "id": "p1", "key": "ab", "name": "Alue" }],
              "issues": [
                { "id": "i1", "projectId": "p1", "number": 3, "title": "Työn alla", "status": "in_progress",
                  "labelIds": ["puuttuva"] },
                { "id": "i2", "projectId": "p1", "number": 4, "title": "Alaissue", "status": "in_review",
                  "parentId": "i1", "priority": 9 }
              ],
              "comments": [{ "id": "c1", "issueId": "eiole", "body": "orpo" }]
            }
            """)
        let store = try Store(path: tempDBPath())
        let report = try LegacyImport.run(jsonPath: path, into: store)
        #expect(report.areas == 1 && report.issues == 2 && report.comments == 0)
        let area = try store.area(key: "AB")
        #expect(area.issueCounter == 4)
        let parent: Line4rCore.Issue = try store.issue(identifier: "AB-3")
        #expect(parent.status == .inProgress)
        #expect(parent.labelIds.isEmpty)
        let child: Line4rCore.Issue = try store.issue(identifier: "ab-4")
        #expect(child.status == .inReview)
        #expect(child.parentId == "i1")
        #expect(child.priority == .none)
        #expect(try store.createIssue(areaId: area.id, title: "Uusi", by: .sami).number == 5)
    }

    @Test func missingFileIsSkippedWithoutMarking() throws {
        let store = try Store(path: tempDBPath())
        let report = try LegacyImport.run(jsonPath: "/nonexistent/line4r/data.json", into: store)
        #expect(report.skipped)
        // Kun tiedosto ilmestyy myöhemmin, tuonti ajetaan.
        #expect(try !LegacyImport.run(jsonPath: fixturePath(), into: store).skipped)
    }
}
