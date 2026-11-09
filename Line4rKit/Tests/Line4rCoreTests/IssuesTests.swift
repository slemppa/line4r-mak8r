import Foundation
import Testing
@testable import Line4rCore

@Suite struct IssuesTests {
    let store: Store
    let sisu: Area

    init() throws {
        store = try Store(path: tempDBPath())
        sisu = try store.createArea(name: "Sisu", key: "SISU", color: "", icon: "", by: .sami)
    }

    @Test func issueNumbersIncrementPerArea() throws {
        let ark = try store.createArea(name: "Arkimatka", key: "ARK", color: "", icon: "", by: .sami)
        let a = try store.createIssue(areaId: sisu.id, title: "Yksi", by: .sami)
        let b = try store.createIssue(areaId: sisu.id, title: "Kaksi", by: .sami)
        let c = try store.createIssue(areaId: ark.id, title: "Kolme", by: .sami)
        #expect([a.identifier, b.identifier, c.identifier] == ["SISU-1", "SISU-2", "ARK-1"])
    }

    @Test func concurrentIssueCreationGivesUniqueNumbers() async throws {
        let other = try Store(path: store.path)
        let areaId = sisu.id
        func make(_ s: Store) -> Task<[Int], Error> {
            Task.detached {
                var numbers: [Int] = []
                for i in 0..<50 {
                    numbers.append(try s.createIssue(areaId: areaId, title: "Issue \(i)", by: .claude).number)
                }
                return numbers
            }
        }
        let ta = make(store), tb = make(other)
        let all = try await ta.value + tb.value
        #expect(all.sorted() == Array(1...100))
    }

    @Test func lookupIsCaseInsensitive() throws {
        let created = try store.createIssue(areaId: sisu.id, title: "Siili", by: .sami)
        let found = try store.issue(identifier: "sisu-1")
        #expect(found.id == created.id)
        #expect(found.identifier == "SISU-1")
    }

    @Test func unknownIdentifierThrowsReadableError() throws {
        do {
            _ = try store.issue(identifier: "SISU-999")
            Issue.record("piti heittää")
        } catch {
            #expect("\(error)" == "Issueta SISU-999 ei löydy")
        }
        do {
            _ = try store.issue(identifier: "sisu-999")
            Issue.record("piti heittää")
        } catch {
            #expect("\(error)" == "Issueta SISU-999 ei löydy")
        }
    }

    @Test func statusChangeLogsActivityWithActor() throws {
        let issue = try store.createIssue(areaId: sisu.id, title: "Tila", status: .todo, by: .sami)
        var patch = IssuePatch()
        patch.status = .inProgress
        let updated = try store.updateIssue(issue.id, patch: patch, by: .claude)
        #expect(updated.status == .inProgress)
        let rows = try store.read { db in
            try db.query("SELECT actor, summary FROM activity WHERE entityType = 'issue' AND entityId = ?",
                         [.text(issue.id)])
        }
        let change = try #require(rows.first { ($0["summary"] as String?)?.contains("Todo → In Progress") == true })
        #expect(change["actor"] as String? == Actor.claude.rawValue)
    }

    @Test func archivedIssueIsHiddenFromQueries() throws {
        let keep = try store.createIssue(areaId: sisu.id, title: "Pidä", by: .sami)
        let gone = try store.createIssue(areaId: sisu.id, title: "Pois", by: .sami)
        try store.archiveIssue(gone.id, by: .claude)
        #expect(try store.issues(areaId: sisu.id).map(\.id) == [keep.id])
        #expect(try store.issues().map(\.id) == [keep.id])
    }

    @Test func createIssueStoresRelationsAndLabels() throws {
        let project = try store.createProject(areaId: sisu.id, name: "Peli", by: .sami)
        try store.write { db in
            try db.execute("INSERT INTO labels (id, name, color, createdAt) VALUES ('l1', 'bug', '', ?)", [.text(Store.now())])
        }
        let parent = try store.createIssue(areaId: sisu.id, title: "Ylä", by: .sami)
        let child = try store.createIssue(areaId: sisu.id, title: "Ala", priority: .high, projectId: project.id,
                                          parentId: parent.id, labelIds: ["l1"], dueDate: "2026-12-01", by: .sami)
        let read = try store.issue(identifier: child.identifier)
        #expect(read.projectId == project.id)
        #expect(read.parentId == parent.id)
        #expect(read.labelIds == ["l1"])
        #expect(read.priority == .high)
        #expect(read.dueDate == "2026-12-01")
    }

    @Test func projectFromOtherAreaIsRejected() throws {
        let ark = try store.createArea(name: "Arkimatka", key: "ARK", color: "", icon: "", by: .sami)
        let project = try store.createProject(areaId: ark.id, name: "Matka", by: .sami)
        #expect(throws: StoreError.self) {
            _ = try store.createIssue(areaId: sisu.id, title: "Väärä", projectId: project.id, by: .sami)
        }
    }

    @Test func patchCanClearOptionalField() throws {
        let issue = try store.createIssue(areaId: sisu.id, title: "Eräpäivä", dueDate: "2026-12-01", by: .sami)
        var patch = IssuePatch()
        patch.dueDate = .some(nil)
        patch.status = .done
        let updated = try store.updateIssue(issue.id, patch: patch, by: .sami)
        #expect(updated.dueDate == nil)
        #expect(updated.completedAt != nil)
    }

    @Test func archivedIssueIsHiddenFromIdentifierLookupByDefault() throws {
        let issue = try store.createIssue(areaId: sisu.id, title: "Vanha", by: .sami)
        try store.archiveIssue(issue.id, by: .sami)
        #expect(throws: StoreError.notFound("Issueta SISU-1 ei löydy")) {
            _ = try store.issue(identifier: "SISU-1")
        }
        let found = try store.issue(identifier: "sisu-1", includeArchived: true)
        #expect(found.id == issue.id)
        #expect(found.archivedAt != nil)
    }

    @Test func archivedParentIsRejected() throws {
        let parent = try store.createIssue(areaId: sisu.id, title: "Ylä", by: .sami)
        try store.archiveIssue(parent.id, by: .sami)
        #expect(throws: StoreError.self) {
            _ = try store.createIssue(areaId: sisu.id, title: "Ala", parentId: parent.id, by: .sami)
        }
        let child = try store.createIssue(areaId: sisu.id, title: "Ala", by: .sami)
        var patch = IssuePatch()
        patch.parentId = .some(parent.id)
        #expect(throws: StoreError.self) {
            _ = try store.updateIssue(child.id, patch: patch, by: .sami)
        }
    }

    @Test func archivedProjectIsRejected() throws {
        let project = try store.createProject(areaId: sisu.id, name: "Vanha", by: .sami)
        try store.write { db in
            try db.execute("UPDATE projects SET archivedAt = ? WHERE id = ?", [.text(Store.now()), .text(project.id)])
        }
        #expect(throws: StoreError.self) {
            _ = try store.createIssue(areaId: sisu.id, title: "X", projectId: project.id, by: .sami)
        }
        let issue = try store.createIssue(areaId: sisu.id, title: "Y", by: .sami)
        var patch = IssuePatch()
        patch.projectId = .some(project.id)
        #expect(throws: StoreError.self) {
            _ = try store.updateIssue(issue.id, patch: patch, by: .sami)
        }
    }

    @Test func unchangedArchivedRelationDoesNotBlockOtherEdits() throws {
        let project = try store.createProject(areaId: sisu.id, name: "Vanha", by: .sami)
        let parent = try store.createIssue(areaId: sisu.id, title: "Ylä", by: .sami)
        let issue = try store.createIssue(areaId: sisu.id, title: "Ala", projectId: project.id,
                                          parentId: parent.id, by: .sami)
        try store.archiveIssue(parent.id, by: .sami)
        try store.write { db in
            try db.execute("UPDATE projects SET archivedAt = ? WHERE id = ?", [.text(Store.now()), .text(project.id)])
        }
        var patch = IssuePatch()
        patch.title = "Ala 2"
        patch.projectId = .some(project.id)
        patch.parentId = .some(parent.id)
        let updated = try store.updateIssue(issue.id, patch: patch, by: .sami)
        #expect(updated.title == "Ala 2")
    }
}
