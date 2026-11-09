import Foundation
import Testing
@testable import PajaCore

@Suite struct ProjectDetailTests {
    private func makeStore() throws -> (Store, Area, Project) {
        let store = try Store(path: tempDBPath())
        let area = try store.createArea(name: "Sisu", key: "SISU", icon: "pawprint", by: .sami)
        let project = try store.createProject(areaId: area.id, name: "Talviasu", status: .inProgress, by: .sami)
        return (store, area, project)
    }

    @Test func detailHasProjectAreaAndProgress() throws {
        let (store, area, project) = try makeStore()
        _ = try store.createIssue(areaId: area.id, title: "valmis", status: .done, projectId: project.id, by: .sami)
        _ = try store.createIssue(areaId: area.id, title: "kesken", status: .todo, projectId: project.id, by: .sami)
        _ = try store.createIssue(areaId: area.id, title: "peruttu", status: .canceled, projectId: project.id,
                                  by: .sami)
        let detail = try store.projectDetail(id: project.id)
        #expect(detail.project.id == project.id)
        #expect(detail.area.id == area.id)
        #expect(detail.done == 1)
        #expect(detail.total == 2)
    }

    @Test func issuesOnlyFromProjectGroupedByStatus() throws {
        let (store, area, project) = try makeStore()
        let other = try store.createProject(areaId: area.id, name: "Muu", by: .sami)
        _ = try store.createIssue(areaId: area.id, title: "todo", status: .todo, projectId: project.id, by: .sami)
        _ = try store.createIssue(areaId: area.id, title: "käynnissä", status: .inProgress, projectId: project.id,
                                  by: .sami)
        _ = try store.createIssue(areaId: area.id, title: "valmis", status: .done, projectId: project.id, by: .sami)
        _ = try store.createIssue(areaId: area.id, title: "muu projekti", status: .todo, projectId: other.id,
                                  by: .sami)
        _ = try store.createIssue(areaId: area.id, title: "ei projektia", status: .todo, by: .sami)
        let archived = try store.createIssue(areaId: area.id, title: "arkistoitu", status: .todo,
                                             projectId: project.id, by: .sami)
        try store.archiveIssue(archived.id, by: .sami)

        let groups = try store.projectDetail(id: project.id).issueGroups
        #expect(groups.map(\.status) == [.inProgress, .todo, .done])
        #expect(groups.flatMap { $0.issues.map(\.issue.title) } == ["käynnissä", "todo", "valmis"])
    }

    @Test func childrenNestUnderParentInProject() throws {
        let (store, area, project) = try makeStore()
        let parent = try store.createIssue(areaId: area.id, title: "yläissue", status: .todo,
                                           projectId: project.id, by: .sami)
        _ = try store.createIssue(areaId: area.id, title: "alaissue", status: .todo, projectId: project.id,
                                  parentId: parent.id, by: .sami)
        let groups = try store.projectDetail(id: project.id).issueGroups
        #expect(groups.count == 1)
        #expect(groups[0].issues.map(\.issue.title) == ["yläissue"])
        #expect(groups[0].issues[0].children.map(\.issue.title) == ["alaissue"])
    }

    @Test func decisionsNewestFirstAndDocs() throws {
        let (store, _, project) = try makeStore()
        try store.addComment(issueId: nil, projectId: project.id, body: "Eka päätös", kind: .decision, by: .sami)
        try store.addComment(issueId: nil, projectId: project.id, body: "Pelkkä huomio", kind: .note, by: .sami)
        try store.addComment(issueId: nil, projectId: project.id, body: "Toka päätös", kind: .decision, by: .claude)
        _ = try store.saveDoc(id: nil, areaId: nil, projectId: project.id, title: "Muistiinpanot", body: "# Hei",
                              by: .sami)
        let detail = try store.projectDetail(id: project.id)
        #expect(detail.decisions.map(\.body) == ["Toka päätös", "Eka päätös"])
        #expect(detail.docs.map(\.title) == ["Muistiinpanot"])
    }

    @Test func unknownProjectThrowsNotFound() throws {
        let (store, _, _) = try makeStore()
        #expect(throws: StoreError.self) { try store.projectDetail(id: "ei-ole") }
    }
}
