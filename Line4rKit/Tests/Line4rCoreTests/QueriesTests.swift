import Foundation
import Testing
@testable import Line4rCore

@Suite struct QueriesTests {
    private func makeStore() throws -> (Store, Area) {
        let store = try Store(path: tempDBPath())
        let area = try store.createArea(name: "Sisu", key: "SISU", by: .sami)
        return (store, area)
    }

    /// Asettaa issuen `updatedAt`-arvon suoraan, jotta järjestys on deterministinen.
    private func setUpdatedAt(_ store: Store, _ issue: Line4rCore.Issue, _ value: String) throws {
        try store.write { db in
            try db.execute("UPDATE issues SET updatedAt = ? WHERE id = ?", [.text(value), .text(issue.id)])
        }
    }

    // MARK: - Issue-listat

    @Test func activeTabGroupsAndOrders() throws {
        let (store, area) = try makeStore()
        let todoNone = try store.createIssue(areaId: area.id, title: "todo ei prio", status: .todo, by: .sami)
        let todoLowOld = try store.createIssue(areaId: area.id, title: "todo low vanha", status: .todo,
                                               priority: .low, by: .sami)
        let todoLowNew = try store.createIssue(areaId: area.id, title: "todo low uusi", status: .todo,
                                               priority: .low, by: .sami)
        let todoUrgent = try store.createIssue(areaId: area.id, title: "todo urgent", status: .todo,
                                               priority: .urgent, by: .sami)
        let progress = try store.createIssue(areaId: area.id, title: "käynnissä", status: .inProgress, by: .sami)
        let review = try store.createIssue(areaId: area.id, title: "katselmointi", status: .inReview, by: .sami)
        _ = try store.createIssue(areaId: area.id, title: "backlog", status: .backlog, by: .sami)
        _ = try store.createIssue(areaId: area.id, title: "valmis", status: .done, by: .sami)
        let archived = try store.createIssue(areaId: area.id, title: "arkistoitu", status: .todo, by: .sami)
        try store.archiveIssue(archived.id, by: .sami)
        try setUpdatedAt(store, todoLowOld, "2026-01-01T00:00:00.000Z")
        try setUpdatedAt(store, todoLowNew, "2026-02-01T00:00:00.000Z")

        let groups = try store.myIssues(tab: .active)
        #expect(groups.map(\.status) == [.inProgress, .inReview, .todo])
        #expect(groups[0].issues.map(\.issue.id) == [progress.id])
        #expect(groups[1].issues.map(\.issue.id) == [review.id])
        #expect(groups[2].issues.map(\.issue.id) == [todoUrgent.id, todoLowNew.id, todoLowOld.id, todoNone.id])
        #expect(groups[2].issues[0].areaKey == "SISU")

        let backlog = try store.myIssues(tab: .backlog)
        #expect(backlog.map(\.status) == [.backlog])
        #expect(backlog[0].issues.map(\.issue.title) == ["backlog"])

        let all = try store.myIssues(tab: .all)
        #expect(all.map(\.status) == [.inProgress, .inReview, .todo, .backlog, .done])
        #expect(all.flatMap(\.issues).count == 8)

        let other = try store.createArea(name: "Muu", key: "MUU", by: .sami)
        _ = try store.createIssue(areaId: other.id, title: "muu", status: .todo, by: .sami)
        #expect(try store.areaIssues(areaId: area.id, tab: .active).flatMap(\.issues).count == 6)
        #expect(try store.areaIssues(areaId: other.id, tab: .active).flatMap(\.issues).map(\.issue.title) == ["muu"])
        #expect(try store.myIssues(tab: .active).flatMap(\.issues).count == 7)
    }

    @Test func nodesCarryProjectCycleAndLabels() throws {
        let (store, area) = try makeStore()
        let project = try store.createProject(areaId: area.id, name: "Peli", by: .sami)
        let cycle = try store.createCycle(name: "Build A", startsOn: "2026-11-02", endsOn: "2026-11-15")
        let label = try store.createLabel(name: "Bugi")
        _ = try store.createIssue(areaId: area.id, title: "x", status: .todo, projectId: project.id,
                                  cycleId: cycle.id, labelIds: [label.id], by: .sami)
        let node = try #require(try store.myIssues(tab: .active).first?.issues.first)
        #expect(node.projectName == "Peli")
        #expect(node.cycleName == "Build A")
        #expect(node.labels.map(\.name) == ["Bugi"])
    }

    @Test func childrenNestUnderParent() throws {
        let (store, area) = try makeStore()
        let parent = try store.createIssue(areaId: area.id, title: "yläissue", status: .todo, by: .sami)
        let childA = try store.createIssue(areaId: area.id, title: "lapsi A", status: .inProgress,
                                           parentId: parent.id, by: .sami)
        let childB = try store.createIssue(areaId: area.id, title: "lapsi B", status: .todo, priority: .urgent,
                                           parentId: parent.id, by: .sami)
        let grandchild = try store.createIssue(areaId: area.id, title: "lapsenlapsi", status: .todo,
                                               parentId: childB.id, by: .sami)
        // Lapsi, jonka yläissue ei ole listalla, näkyy ylimmällä tasolla.
        let hiddenParent = try store.createIssue(areaId: area.id, title: "backlog-yläissue", by: .sami)
        let orphan = try store.createIssue(areaId: area.id, title: "orpo", status: .todo,
                                           parentId: hiddenParent.id, by: .sami)

        let groups = try store.myIssues(tab: .active)
        let topIds = groups.flatMap(\.issues).map(\.issue.id)
        #expect(Set(topIds) == [parent.id, orphan.id])
        let parentNode = try #require(groups.flatMap(\.issues).first { $0.issue.id == parent.id })
        // Lapset: tila (In Progress ennen Todoa), sitten prioriteetti.
        #expect(parentNode.children.map(\.issue.id) == [childA.id, childB.id])
        #expect(parentNode.children[1].children.map(\.issue.id) == [grandchild.id])
    }

    // MARK: - Projektit

    @Test func progressIgnoresCanceled() throws {
        let (store, area) = try makeStore()
        let project = try store.createProject(areaId: area.id, name: "Peli", status: .inProgress, by: .sami)
        for status: IssueStatus in [.done, .done, .todo, .canceled] {
            _ = try store.createIssue(areaId: area.id, title: "x", status: status, projectId: project.id, by: .sami)
        }
        let archived = try store.createIssue(areaId: area.id, title: "a", status: .done, projectId: project.id,
                                             by: .sami)
        try store.archiveIssue(archived.id, by: .sami)
        let other = try store.createArea(name: "Muu", key: "MUU", by: .sami)
        _ = try store.createProject(areaId: other.id, name: "Toinen", by: .sami)

        let rows = try store.projectRows(areaId: area.id)
        #expect(rows.count == 1)
        #expect(rows[0].project.id == project.id)
        #expect(rows[0].areaName == "Sisu")
        #expect(rows[0].done == 2)
        #expect(rows[0].total == 3)
        #expect(try store.projectRows(areaId: nil).map(\.project.name) == ["Peli", "Toinen"])
        #expect(try store.projectRows(areaId: nil)[1].total == 0)
    }

    @Test func shapingListsOnlyShapingAndShaped() throws {
        let (store, area) = try makeStore()
        let shaping = try store.createProject(areaId: area.id, name: "Muotoilussa", status: .shaping, by: .sami)
        _ = try store.createProject(areaId: area.id, name: "Muotoiltu", status: .shaped, by: .sami)
        _ = try store.createProject(areaId: area.id, name: "Käynnissä", status: .inProgress, by: .sami)
        _ = try store.createProject(areaId: area.id, name: "Backlog", by: .sami)
        try store.saveBrief(projectId: shaping.id, markdown: "## Ongelma\nSiilit karkaavat\n\n## Scope\nAitaus\n",
                            by: .sami)

        let rows = try store.shapingRows()
        #expect(Set(rows.map(\.project.name)) == ["Muotoilussa", "Muotoiltu"])
        let row = try #require(rows.first { $0.project.id == shaping.id })
        #expect(row.areaName == "Sisu")
        #expect(row.readiness.0 == 2)
        #expect(row.readiness.1 == 7)
    }

    // MARK: - Inbox

    @Test func inboxShowsOnlyClaudeAndCountsUnread() throws {
        let (store, area) = try makeStore() // alueen luonti: Sami
        let since = Date().addingTimeInterval(-60)
        _ = try store.createIssue(areaId: area.id, title: "c1", by: .claude)
        _ = try store.createIssue(areaId: area.id, title: "s1", by: .sami)
        let c2 = try store.createIssue(areaId: area.id, title: "c2", by: .claude)
        try store.addComment(issueId: c2.id, projectId: nil, body: "Valmista", by: .claude)

        let items = try store.inbox(since: since)
        #expect(items.count == 3)
        #expect(items.allSatisfy { $0.actor == .claude })
        #expect(items.first?.entityType == "comment")
        #expect(items.map(\.createdAt) == items.map(\.createdAt).sorted(by: >))
        #expect(try store.unreadInboxCount() == 3)

        try store.markInboxRead()
        #expect(try store.unreadInboxCount() == 0)
        #expect(try store.inbox(since: since).count == 3)
        #expect(try store.inbox(since: since).allSatisfy { $0.readAt != nil })
        #expect(try store.inbox(since: Date().addingTimeInterval(60)).isEmpty)
    }

    // MARK: - Haku

    @Test func searchIsCaseInsensitiveWithFinnishLetters() throws {
        let (store, area) = try makeStore()
        let issue = try store.createIssue(areaId: area.id, title: "Pääsiäinen video", by: .sami)
        _ = try store.createIssue(areaId: area.id, title: "Joulu", by: .sami)
        for query in ["pääsiäinen", "PÄÄSIÄINEN", "Pääsiäinen"] {
            let hits = try store.search(query)
            #expect(hits.map(\.id) == [issue.id], "haku: \(query)")
            #expect(hits.first?.kind == .issue)
            #expect(hits.first?.title == "Pääsiäinen video")
            #expect(hits.first?.subtitle == "SISU-1")
        }
    }

    @Test func searchFindsEmoji() throws {
        let (store, area) = try makeStore()
        let issue = try store.createIssue(areaId: area.id, title: "Eläin", description: "Siili 🦔 karkasi", by: .sami)
        let project = try store.createProject(areaId: area.id, name: "🦔 Siilipeli", by: .sami)
        let hits = try store.search("🦔")
        #expect(Set(hits.map(\.id)) == [issue.id, project.id])
        #expect(hits.first { $0.id == project.id }?.kind == .project)
    }

    @Test func searchCoversBriefsSkipsArchivedAndHonorsLimit() throws {
        let (store, area) = try makeStore()
        let project = try store.createProject(areaId: area.id, name: "Peli", by: .sami)
        try store.saveBrief(projectId: project.id, markdown: "## Ongelma\nKarhut syövät hunajan\n", by: .sami)
        let archived = try store.createIssue(areaId: area.id, title: "karhu arkistossa", by: .sami)
        try store.archiveIssue(archived.id, by: .sami)
        #expect(try store.search("hunaja").map(\.id) == [project.id])
        #expect(try store.search("karhu").map(\.id) == [project.id])
        #expect(try store.search("   ").isEmpty)
        for n in 0..<30 { _ = try store.createIssue(areaId: area.id, title: "Siili \(n)", by: .sami) }
        #expect(try store.search("siili").count == 20)
        #expect(try store.search("siili", limit: 5).count == 5)
    }

    // MARK: - Alueen yleiskatsaus

    @Test func overviewIsBounded() throws {
        let (store, area) = try makeStore()
        let active = try store.createProject(areaId: area.id, name: "Käynnissä", status: .inProgress, by: .sami)
        _ = try store.createProject(areaId: area.id, name: "Backlogissa", by: .sami)
        var last: Line4rCore.Issue?
        for n in 0..<40 {
            last = try store.createIssue(areaId: area.id, title: "aktiivinen \(n)", status: .todo, by: .sami)
        }
        _ = try store.createIssue(areaId: area.id, title: "backlog", by: .sami)
        for n in 0..<7 {
            try store.addComment(issueId: last!.id, projectId: nil, body: "päätös \(n)", kind: .decision, by: .claude)
        }
        try store.addComment(issueId: nil, projectId: active.id, body: "projektipäätös", kind: .decision, by: .sami)
        try store.addComment(issueId: last!.id, projectId: nil, body: "pelkkä kommentti", by: .sami)
        let other = try store.createArea(name: "Muu", key: "MUU", by: .sami)
        let otherIssue = try store.createIssue(areaId: other.id, title: "muu", status: .todo, by: .sami)
        try store.addComment(issueId: otherIssue.id, projectId: nil, body: "muun päätös", kind: .decision, by: .sami)

        let overview = try store.areaOverview(areaId: area.id)
        #expect(overview.activeProjects.map(\.project.name) == ["Käynnissä"])
        #expect(overview.activeIssues.count == 15)
        #expect(overview.activeIssues.allSatisfy { $0.issue.status == .todo })
        #expect(overview.recentDecisions.count == 5)
        #expect(overview.recentDecisions.first?.body == "projektipäätös")
        #expect(overview.recentDecisions.allSatisfy { $0.kind == .decision })
    }
}
