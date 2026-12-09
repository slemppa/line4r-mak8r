import Foundation
import Testing
@testable import PajaCore

@Suite struct IssueDetailTests {
    private func makeStore() throws -> (Store, Area, Project) {
        let store = try Store(path: tempDBPath())
        let area = try store.createArea(name: "Sisu", key: "SISU", icon: "pawprint", by: .sami)
        let project = try store.createProject(areaId: area.id, name: "Talviasu", status: .inProgress, by: .sami)
        return (store, area, project)
    }

    @Test func detailHasNamesLabelsAndArea() throws {
        let (store, area, project) = try makeStore()
        let cycle = try store.createCycle(name: "Build A", startsOn: "2026-11-02", endsOn: "2026-11-15")
        let label = try store.createLabel(name: "Design", color: "#ec4899")
        let issue = try store.createIssue(areaId: area.id, title: "Luonnokset", projectId: project.id,
                                          cycleId: cycle.id, labelIds: [label.id], by: .sami)
        let detail = try store.issueDetail(id: issue.id)
        #expect(detail.node.issue.id == issue.id)
        #expect(detail.node.projectName == "Talviasu")
        #expect(detail.node.cycleName == "Build A")
        #expect(detail.node.labels.map(\.name) == ["Design"])
        #expect(detail.area.id == area.id)
        #expect(detail.parent == nil)
    }

    @Test func detailHasParentChildrenAndComments() throws {
        let (store, area, _) = try makeStore()
        let parent = try store.createIssue(areaId: area.id, title: "Yläissue", by: .sami)
        let issue = try store.createIssue(areaId: area.id, title: "Issue", parentId: parent.id, by: .sami)
        _ = try store.createIssue(areaId: area.id, title: "Lapsi 1", status: .done, parentId: issue.id, by: .sami)
        _ = try store.createIssue(areaId: area.id, title: "Lapsi 2", status: .todo, priority: .urgent,
                                  parentId: issue.id, by: .sami)
        let archived = try store.createIssue(areaId: area.id, title: "Arkistoitu", parentId: issue.id, by: .sami)
        try store.archiveIssue(archived.id, by: .sami)
        try store.addComment(issueId: issue.id, projectId: nil, body: "eka", by: .sami)
        try store.addComment(issueId: issue.id, projectId: nil, body: "päätös", kind: .decision, by: .claude)

        let detail = try store.issueDetail(id: issue.id)
        #expect(detail.parent?.id == parent.id)
        #expect(Set(detail.children.map(\.issue.title)) == ["Lapsi 1", "Lapsi 2"])
        #expect(detail.children.first?.issue.title == "Lapsi 2") // urgent ensin
        #expect(detail.comments.map(\.body) == ["eka", "päätös"])
        #expect(detail.comments.last?.author == .claude)
    }

    @Test func choicesAreAreaProjectsCyclesAndLabels() throws {
        let (store, area, project) = try makeStore()
        let other = try store.createArea(name: "Muu", key: "MUU", by: .sami)
        _ = try store.createProject(areaId: other.id, name: "Toisen alueen", by: .sami)
        _ = try store.createCycle(name: "Build A", startsOn: "2026-11-02", endsOn: "2026-11-15")
        _ = try store.createLabel(name: "Design")
        let issue = try store.createIssue(areaId: area.id, title: "Issue", by: .sami)
        let detail = try store.issueDetail(id: issue.id)
        #expect(detail.projects.map(\.id) == [project.id])
        #expect(detail.cycles.map(\.name) == ["Build A"])
        #expect(detail.labels.map(\.name) == ["Design"])
    }

    @Test func unknownIssueThrowsNotFound() throws {
        let (store, _, _) = try makeStore()
        #expect(throws: StoreError.self) { try store.issueDetail(id: "puuttuu") }
    }

    @Test func activityTargetsResolveIssueProjectAndComment() throws {
        let (store, area, project) = try makeStore()
        let issue = try store.createIssue(areaId: area.id, title: "Issue", by: .claude)
        try store.addComment(issueId: issue.id, projectId: nil, body: "issuekommentti", by: .claude)
        try store.addComment(issueId: nil, projectId: project.id, body: "projektikommentti", by: .claude)
        _ = try store.updateProject(project.id, patch: { var p = ProjectPatch(); p.name = "Uusi"; return p }(),
                                    by: .claude)
        let items = try store.inbox(since: Date(timeIntervalSince1970: 0))
        func target(_ prefix: String) throws -> ActivityTarget? {
            let item = try #require(items.first { $0.summary.hasPrefix(prefix) })
            return try store.activityTarget(item)
        }
        #expect(try target("created issue") == .issue(issue.id))
        #expect(try target("commented on SISU") == .issue(issue.id))
        #expect(try target("commented on project") == .project(project.id))
        #expect(items.contains { (try? store.activityTarget($0)) == .project(project.id) && $0.entityType == "project" })
    }
}
