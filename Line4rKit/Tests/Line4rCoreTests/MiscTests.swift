import Foundation
import Testing
@testable import Line4rCore

@Suite struct MiscTests {
    private func makeStore() throws -> (Store, Area, Line4rCore.Issue, Project) {
        let store = try Store(path: tempDBPath())
        let area = try store.createArea(name: "Sisu", key: "SISU", by: .sami)
        let issue = try store.createIssue(areaId: area.id, title: "Siili", by: .sami)
        let project = try store.createProject(areaId: area.id, name: "Peli", by: .sami)
        return (store, area, issue, project)
    }

    private func activitySummaries(_ store: Store, entityType: String) throws -> [(actor: String, summary: String)] {
        try store.read { db in
            try db.query("SELECT actor, summary FROM activity WHERE entityType = ? ORDER BY createdAt, rowid",
                         [.text(entityType)])
                .map { (($0["actor"] as String?) ?? "", ($0["summary"] as String?) ?? "") }
        }
    }

    // MARK: - Kommentit

    @Test func commentRequiresExactlyOneParent() throws {
        let (store, _, issue, project) = try makeStore()
        #expect(throws: StoreError.self) {
            try store.addComment(issueId: nil, projectId: nil, body: "x", kind: .note, by: .sami)
        }
        #expect(throws: StoreError.self) {
            try store.addComment(issueId: issue.id, projectId: project.id, body: "x", kind: .note, by: .sami)
        }
        let onIssue = try store.addComment(issueId: issue.id, projectId: nil, body: "Issuelle", kind: .note, by: .sami)
        let onProject = try store.addComment(issueId: nil, projectId: project.id, body: "Projektille", kind: .note,
                                             by: .claude)
        #expect(onIssue.issueId == issue.id && onIssue.projectId == nil)
        #expect(onProject.projectId == project.id && onProject.author == .claude)
        #expect(try store.comments(issueId: issue.id).map(\.body) == ["Issuelle"])
        #expect(try store.comments(projectId: project.id).map(\.body) == ["Projektille"])
    }

    @Test func commentOnUnknownParentThrowsNotFound() throws {
        let (store, _, _, _) = try makeStore()
        #expect(throws: StoreError.notFound("Issueta nope ei löydy")) {
            try store.addComment(issueId: "nope", projectId: nil, body: "x", kind: .note, by: .sami)
        }
    }

    @Test func commentOnArchivedIssueIsRejected() throws {
        let (store, _, issue, _) = try makeStore()
        try store.archiveIssue(issue.id, by: .sami)
        #expect(throws: StoreError.self) {
            try store.addComment(issueId: issue.id, projectId: nil, body: "x", kind: .note, by: .sami)
        }
        #expect(try store.comments(issueId: issue.id).isEmpty)
    }

    @Test func emptyCommentIsInvalid() throws {
        let (store, _, issue, _) = try makeStore()
        #expect(throws: StoreError.self) {
            try store.addComment(issueId: issue.id, projectId: nil, body: "  \n", kind: .note, by: .sami)
        }
    }

    @Test func decisionCommentsAreQueryableByKind() throws {
        let (store, _, issue, project) = try makeStore()
        try store.addComment(issueId: issue.id, projectId: nil, body: "Huomio", kind: .note, by: .sami)
        try store.addComment(issueId: issue.id, projectId: nil, body: "Päätös A", kind: .decision, by: .claude)
        try store.addComment(issueId: issue.id, projectId: nil, body: "Sessio", kind: .progress, by: .claude)
        try store.addComment(issueId: nil, projectId: project.id, body: "Päätös B", kind: .decision, by: .claude)

        #expect(try store.comments(issueId: issue.id).map(\.body) == ["Huomio", "Päätös A", "Sessio"])
        #expect(try store.comments(issueId: issue.id, kind: .decision).map(\.body) == ["Päätös A"])
        #expect(try store.comments(projectId: project.id, kind: .decision).map(\.body) == ["Päätös B"])
        #expect(try store.comments(projectId: project.id, kind: .progress).isEmpty)
        let decision = try #require(try store.comments(issueId: issue.id, kind: .decision).first)
        #expect(decision.kind == .decision)
    }

    @Test func commentLogsActivity() throws {
        let (store, _, issue, _) = try makeStore()
        try store.addComment(issueId: issue.id, projectId: nil, body: "Päätös", kind: .decision, by: .claude)
        let rows = try activitySummaries(store, entityType: "comment")
        #expect(rows.count == 1)
        #expect(rows.first?.actor == "claude")
        #expect(rows.first?.summary.contains("SISU-1") == true)
    }

    // MARK: - Labelit

    @Test func labelsAreUniqueCaseInsensitive() throws {
        let store = try Store(path: tempDBPath())
        let bug = try store.createLabel(name: "Bug", color: "#f00")
        try store.createLabel(name: "Idea", color: "#0f0")
        #expect(throws: StoreError.self) { try store.createLabel(name: "bug", color: "") }
        #expect(try store.labels().map(\.name) == ["Bug", "Idea"])
        #expect(bug.color == "#f00")
        #expect(try activitySummaries(store, entityType: "label").count == 2)
    }

    // MARK: - Cyclet

    private func date(_ s: String) -> Date {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = .current
        let parts = s.split(separator: "-").compactMap { Int($0) }
        return cal.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2], hour: 12))!
    }

    @Test func currentCycleMatchesDateRange() throws {
        let store = try Store(path: tempDBPath())
        try store.createCycle(name: "Build A", startsOn: "2026-11-01", endsOn: "2026-11-14")
        try store.createCycle(name: "Cooldown", startsOn: "2026-11-23", endsOn: "2026-11-29")
        #expect(try store.currentCycle(today: date("2026-11-09"))?.name == "Build A")
        #expect(try store.currentCycle(today: date("2026-11-01"))?.name == "Build A")
        #expect(try store.currentCycle(today: date("2026-11-14"))?.name == "Build A")
        #expect(try store.currentCycle(today: date("2026-11-20")) == nil)
        #expect(try store.cycles().map(\.name) == ["Build A", "Cooldown"])
    }

    @Test func cycleRejectsBadDates() throws {
        let store = try Store(path: tempDBPath())
        #expect(throws: StoreError.self) {
            try store.createCycle(name: "Build A", startsOn: "2026-11-14", endsOn: "2026-11-01")
        }
        #expect(throws: StoreError.self) {
            try store.createCycle(name: "Build A", startsOn: "1.11.2026", endsOn: "2026-11-14")
        }
    }

    // MARK: - Docit

    @Test func saveDocCreatesAndUpdates() throws {
        let (store, area, _, project) = try makeStore()
        let doc = try store.saveDoc(id: nil, areaId: area.id, projectId: nil, title: "Muistio", body: "a", by: .sami)
        let projectDoc = try store.saveDoc(id: nil, areaId: nil, projectId: project.id, title: "Pitch", body: "b",
                                           by: .claude)
        #expect(projectDoc.areaId == area.id)

        let updated = try store.saveDoc(id: doc.id, areaId: area.id, projectId: nil, title: "Muistio 2", body: "c",
                                        by: .claude)
        #expect(updated.id == doc.id)
        #expect(updated.title == "Muistio 2" && updated.body == "c")
        #expect(updated.createdAt == doc.createdAt)

        #expect(Set(try store.docs(areaId: area.id, projectId: nil).map(\.title)) == ["Muistio 2", "Pitch"])
        #expect(try store.docs(areaId: nil, projectId: project.id).map(\.title) == ["Pitch"])
        #expect(try activitySummaries(store, entityType: "doc").count == 3)
    }

    @Test func docNeedsParentAndKnownId() throws {
        let (store, area, _, _) = try makeStore()
        #expect(throws: StoreError.self) {
            try store.saveDoc(id: nil, areaId: nil, projectId: nil, title: "x", body: "", by: .sami)
        }
        #expect(throws: StoreError.notFound("Dokumenttia nope ei löydy")) {
            try store.saveDoc(id: "nope", areaId: area.id, projectId: nil, title: "x", body: "", by: .sami)
        }
    }

    @Test func updatingDocWithSameAreaKeepsProject() throws {
        let (store, area, _, project) = try makeStore()
        let doc = try store.saveDoc(id: nil, areaId: nil, projectId: project.id, title: "Pitch", body: "a", by: .sami)
        let updated = try store.saveDoc(id: doc.id, areaId: area.id, projectId: nil, title: "Pitch 2", body: "b",
                                        by: .sami)
        #expect(updated.projectId == project.id)
        #expect(try store.doc(id: doc.id).projectId == project.id)
    }

    @Test func movingDocToOtherAreaClearsProject() throws {
        let (store, _, _, project) = try makeStore()
        let other = try store.createArea(name: "Arkimatka", key: "ARK", by: .sami)
        let doc = try store.saveDoc(id: nil, areaId: nil, projectId: project.id, title: "Pitch", body: "a", by: .sami)
        let moved = try store.saveDoc(id: doc.id, areaId: other.id, projectId: nil, title: "Pitch", body: "a",
                                      by: .sami)
        #expect(moved.areaId == other.id)
        #expect(moved.projectId == nil)
    }
}
