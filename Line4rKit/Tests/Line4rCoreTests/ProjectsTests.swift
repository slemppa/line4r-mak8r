import Foundation
import Testing
@testable import Line4rCore

@Suite struct ProjectsTests {
    @Test func newProjectGetsBriefTemplate() throws {
        let store = try Store(path: tempDBPath())
        let area = try store.createArea(name: "Sisu", key: "SISU", color: "", icon: "", by: .sami)
        let project = try store.createProject(areaId: area.id, name: "Peli", status: .shaping, by: .claude)
        let headings = project.brief.split(separator: "\n").filter { $0.hasPrefix("## ") }.map { String($0.dropFirst(3)) }
        #expect(headings == ["Ongelma", "Appetite", "Scope", "Ei scopessa", "Valmis kun", "Riippuvuudet", "Avoimet kysymykset"])
        #expect(project.status == .shaping)
    }

    @Test func saveBriefAndUpdateProject() throws {
        let store = try Store(path: tempDBPath())
        let area = try store.createArea(name: "Sisu", key: "SISU", color: "", icon: "", by: .sami)
        let project = try store.createProject(areaId: area.id, name: "Peli", by: .sami)
        try store.saveBrief(projectId: project.id, markdown: "## Ongelma\nSiili", by: .claude)
        var patch = ProjectPatch()
        patch.status = .shaped
        patch.appetite = .some("2 viikkoa")
        try store.updateProject(project.id, patch: patch, by: .claude)
        let read = try #require(try store.projects(areaId: area.id).first)
        #expect(read.brief == "## Ongelma\nSiili")
        #expect(read.status == .shaped)
        #expect(read.appetite == "2 viikkoa")
        #expect(try store.projects(areaId: nil).count == 1)
    }

    @Test func unknownProjectThrowsNotFound() throws {
        let store = try Store(path: tempDBPath())
        #expect(throws: StoreError.self) {
            try store.saveBrief(projectId: "nope", markdown: "", by: .sami)
        }
    }
}
