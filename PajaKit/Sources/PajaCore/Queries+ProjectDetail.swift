import Foundation

/// Projektinäkymän data yhdellä lukukerralla.
public struct ProjectDetail: Sendable, Hashable {
    public var project: Project
    public var area: Area
    /// Projektin arkistoimattomat issuet tilan mukaan ryhmiteltynä (kaikki tilat), alaissuet yläissuen alla.
    public var issueGroups: [IssueGroup]
    /// Valmiit issuet.
    public var done: Int
    /// Issuet ilman peruttuja.
    public var total: Int
    /// Päätöskommentit, uusin ensin.
    public var decisions: [Comment]
    /// Projektin dokumentit, uusin muutos ensin.
    public var docs: [Doc]
}

extension Store {
    /// Hakee projektin, sen alueen, issuet, päätökset ja dokumentit samassa lukutransaktiossa.
    public func projectDetail(id: String) throws -> ProjectDetail {
        try read { db in
            let project = try Store.fetchProject(db, id: id)
            guard let areaRow = try db.query("SELECT * FROM areas WHERE id = ?", [.text(project.areaId)]).first else {
                throw StoreError.notFound("Projektin \(project.name) aluetta ei löydy")
            }
            let statuses = IssueTab.all.statuses
            let nodes = try Store.issueNodes(db, areaId: project.areaId, statuses: statuses)
                .filter { $0.issue.projectId == id }
            let groups = Store.tree(nodes, statuses: statuses)
            let all = nodes.map(\.issue.status)
            let decisions = try db.query(
                "SELECT * FROM comments WHERE projectId = ? AND kind = ? AND archivedAt IS NULL"
                    + " ORDER BY createdAt DESC, rowid DESC",
                [.text(id), .text(CommentKind.decision.rawValue)]).map(Comment.init(row:))
            let docs = try db.query(
                "SELECT * FROM docs WHERE projectId = ? AND archivedAt IS NULL ORDER BY updatedAt DESC, rowid DESC",
                [.text(id)]).map(Doc.init(row:))
            return ProjectDetail(project: project, area: Area(row: areaRow), issueGroups: groups,
                                 done: all.filter { $0 == .done }.count,
                                 total: all.filter { $0 != .canceled }.count,
                                 decisions: decisions, docs: docs)
        }
    }

    /// Näyttöjärjestyksessä olevat solmut puuksi ja tilaryhmiin. Issue, jonka yläissue on
    /// samalla listalla, sijoitetaan sen alle.
    static func tree(_ nodes: [IssueNode], statuses: [IssueStatus]) -> [IssueGroup] {
        let present = Set(nodes.map(\.issue.id))
        var childrenOf: [String: [IssueNode]] = [:]
        var roots: [IssueNode] = []
        for node in nodes {
            if let parent = node.issue.parentId, present.contains(parent) {
                childrenOf[parent, default: []].append(node)
            } else {
                roots.append(node)
            }
        }
        func attach(_ node: IssueNode, visited: Set<String>) -> IssueNode {
            var node = node
            let visited = visited.union([node.issue.id])
            node.children = (childrenOf[node.issue.id] ?? [])
                .filter { !visited.contains($0.issue.id) }
                .map { attach($0, visited: visited) }
            return node
        }
        let tree = roots.map { attach($0, visited: []) }
        return statuses.compactMap { status in
            let issues = tree.filter { $0.issue.status == status }
            return issues.isEmpty ? nil : IssueGroup(status: status, issues: issues)
        }
    }
}
