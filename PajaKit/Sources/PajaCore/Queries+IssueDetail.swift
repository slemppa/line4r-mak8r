import Foundation

/// Issuenäkymän data yhdellä lukukerralla, ominaisuusvalikoiden vaihtoehdot mukaan lukien.
public struct IssueDetail: Sendable, Hashable {
    /// Issue labeleineen sekä projektin ja cyclen nimineen.
    public var node: IssueNode
    public var area: Area
    public var parent: Issue?
    /// Suorat arkistoimattomat alaissuet näyttöjärjestyksessä (tila, sitten prioriteetti).
    public var children: [IssueNode]
    /// Arkistoimattomat kommentit vanhimmasta uusimpaan.
    public var comments: [Comment]
    /// Alueen arkistoimattomat projektit (projektivalikko).
    public var projects: [Project]
    /// Kaikki cyclet alkupäivän mukaan (cyclevalikko).
    public var cycles: [Cycle]
    /// Kaikki labelit nimen mukaan.
    public var labels: [Label]
}

/// Mihin aktiviteettirivi (Inbox) vie.
public enum ActivityTarget: Sendable, Hashable {
    case issue(String)
    case project(String)
}

extension Store {
    /// Hakee issuen, sen alueen, yläissuen, alaissuet, kommentit ja valikoiden vaihtoehdot
    /// samassa lukutransaktiossa.
    public func issueDetail(id: String) throws -> IssueDetail {
        try read { db in
            let issue = try Store.fetchIssue(db, id: id)
            let area = try Store.fetchArea(db, id: issue.areaId)
            let parent = try issue.parentId.map { try Store.fetchIssue(db, id: $0) }
            let labels = try db.query("SELECT * FROM labels ORDER BY name COLLATE NOCASE").map(Label.init(row:))
            let labelsById = Dictionary(uniqueKeysWithValues: labels.map { ($0.id, $0) })
            let projects = try db.query(
                "SELECT * FROM projects WHERE archivedAt IS NULL AND areaId = ? ORDER BY sortOrder, createdAt",
                [.text(issue.areaId)]).map(Project.init(row:))
            let cycles = try db.query("SELECT * FROM cycles ORDER BY startsOn, createdAt").map(Cycle.init(row:))
            // Projektin nimi haetaan erikseen, koska issue voi viitata arkistoituun projektiin.
            let projectName: String? = try issue.projectId.flatMap {
                try db.query("SELECT name FROM projects WHERE id = ?", [.text($0)]).first?["name"]
            }
            let node = IssueNode(
                issue: issue, areaKey: issue.areaKey, projectName: projectName,
                cycleName: issue.cycleId.flatMap { id in cycles.first { $0.id == id }?.name },
                labels: issue.labelIds.compactMap { labelsById[$0] }
                    .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending },
                children: [])
            let children = try Store.issueNodes(db, areaId: issue.areaId, statuses: IssueTab.all.statuses)
                .filter { $0.issue.parentId == id }
            let comments = try db.query(
                "SELECT * FROM comments WHERE issueId = ? AND archivedAt IS NULL ORDER BY createdAt, rowid",
                [.text(id)]).map(Comment.init(row:))
            return IssueDetail(node: node, area: area, parent: parent, children: children, comments: comments,
                               projects: projects, cycles: cycles, labels: labels)
        }
    }

    /// Aktiviteettirivin kohde: issue tai projekti. Kommentista palautetaan kommentoitu kohde.
    /// `nil`, jos kohdetta ei voi avata (esim. alue tai cycle).
    public func activityTarget(_ item: ActivityItem) throws -> ActivityTarget? {
        switch item.entityType {
        case "issue": return .issue(item.entityId)
        case "project": return .project(item.entityId)
        case "comment":
            return try read { db in
                guard let row = try db.query("SELECT issueId, projectId FROM comments WHERE id = ?",
                                             [.text(item.entityId)]).first else { return nil }
                if let issueId: String = row["issueId"] { return .issue(issueId) }
                if let projectId: String = row["projectId"] { return .project(projectId) }
                return nil
            }
        default: return nil
        }
    }
}
