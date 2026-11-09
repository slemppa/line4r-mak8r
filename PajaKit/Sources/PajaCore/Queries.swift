import Foundation

// MARK: - Mallit

/// Issue-listan välilehti.
public enum IssueTab: String, Sendable, Hashable, CaseIterable {
    /// Todo, In Progress ja In Review.
    case active
    case backlog
    /// Kaikki arkistoimattomat.
    case all

    public var title: String {
        switch self {
        case .active: "Aktiiviset"
        case .backlog: "Backlog"
        case .all: "Kaikki"
        }
    }

    /// Tilat näyttöjärjestyksessä.
    public var statuses: [IssueStatus] {
        switch self {
        case .active: [.inProgress, .inReview, .todo]
        case .backlog: [.backlog]
        case .all: [.inProgress, .inReview, .todo, .backlog, .done, .canceled]
        }
    }
}

/// Issue näyttöä varten: alueen tunnus, projektin ja cyclen nimet, labelit ja alaissuet.
public struct IssueNode: Identifiable, Hashable, Sendable {
    public var issue: Issue
    public var areaKey: String
    public var projectName: String?
    public var cycleName: String?
    public var labels: [Label]
    public var children: [IssueNode]

    public var id: String { issue.id }
}

/// Yhden tilan issuet.
public struct IssueGroup: Identifiable, Hashable, Sendable {
    public var status: IssueStatus
    public var issues: [IssueNode]

    public var id: IssueStatus { status }
}

public struct ProjectRow: Identifiable, Hashable, Sendable {
    public var project: Project
    public var areaName: String
    /// Valmiit (arkistoimattomat) issuet.
    public var done: Int
    /// Arkistoimattomat issuet ilman peruttuja.
    public var total: Int

    public var id: String { project.id }
}

public struct ShapingRow: Identifiable, Sendable {
    public var project: Project
    public var areaName: String
    /// Täytetyt vakio-osiot / kaikki vakio-osiot.
    public var readiness: (Int, Int)

    public var id: String { project.id }
}

/// Aktiviteettirivi (Inbox).
public struct ActivityItem: Identifiable, Hashable, Sendable {
    public var id: String
    public var actor: Actor
    public var entityType: String
    public var entityId: String
    public var summary: String
    public var createdAt: String
    public var readAt: String?
}

public struct SearchHit: Identifiable, Hashable, Sendable {
    public enum Kind: String, Sendable, Hashable {
        case issue, project
    }

    public var kind: Kind
    public var id: String
    public var title: String
    /// Issuelle tunniste (esim. "SISU-12"), projektille alueen nimi.
    public var subtitle: String
}

public struct AreaOverview: Sendable, Hashable {
    /// Käynnissä olevat projektit.
    public var activeProjects: [ProjectRow]
    /// Aktiiviset issuet (ilman alaissuepuuta), enintään 15.
    public var activeIssues: [IssueNode]
    /// Viimeisimmät päätökset uusin ensin, enintään 5.
    public var recentDecisions: [Comment]
}

extension ActivityItem {
    init(row: Row) {
        id = row["id"] ?? ""
        actor = (row["actor"] as String?).flatMap(Actor.init(rawValue:)) ?? .sami
        entityType = row["entityType"] ?? ""
        entityId = row["entityId"] ?? ""
        summary = row["summary"] ?? ""
        createdAt = row["createdAt"] ?? ""
        readAt = row["readAt"]
    }
}

// MARK: - Issue-listat

extension Store {
    /// Kaikkien alueiden issuet välilehden mukaan, ryhmiteltynä tilan mukaan.
    public func myIssues(tab: IssueTab) throws -> [IssueGroup] {
        try read { db in try Store.issueGroups(db, areaId: nil, tab: tab) }
    }

    /// Välilehden issueiden määrä (sama kuin `myIssues`/`areaIssues`-puun solmujen määrä) yhdellä
    /// COUNT-kyselyllä. Sivupalkin lukumäärää varten, ettei koko puuta rakenneta.
    public func issueCount(areaId: String? = nil, tab: IssueTab) throws -> Int {
        let statuses = tab.statuses
        var sql = "SELECT COUNT(*) AS n FROM issues WHERE archivedAt IS NULL AND status IN ("
            + statuses.map { _ in "?" }.joined(separator: ", ") + ")"
        var args: [SQLValue] = statuses.map { .text($0.rawValue) }
        if let areaId { sql += " AND areaId = ?"; args.append(.text(areaId)) }
        return try read { db in try db.query(sql, args).first?["n"] ?? 0 }
    }

    /// Yhden alueen issuet välilehden mukaan.
    public func areaIssues(areaId: String, tab: IssueTab) throws -> [IssueGroup] {
        try read { db in try Store.issueGroups(db, areaId: areaId, tab: tab) }
    }

    /// Prioriteetti nousevasti (0 = ei prioriteettia viimeisenä), sitten `updatedAt` laskevasti.
    static func displayOrder(_ a: Issue, _ b: Issue) -> Bool {
        let pa = a.priority == .none ? Int.max : a.priority.rawValue
        let pb = b.priority == .none ? Int.max : b.priority.rawValue
        if pa != pb { return pa < pb }
        if a.updatedAt != b.updatedAt { return a.updatedAt > b.updatedAt }
        return a.number > b.number
    }

    /// Hakee issuet tiloilla ja rakentaa niistä solmut. Kolme apukyselyä koko listalle,
    /// ei yhtään per rivi.
    static func issueNodes(_ db: Connection, areaId: String?, statuses: [IssueStatus],
                           limit: Int? = nil) throws -> [IssueNode] {
        guard !statuses.isEmpty else { return [] }
        var sql = issueSelect + " WHERE i.archivedAt IS NULL AND i.status IN ("
            + statuses.map { _ in "?" }.joined(separator: ", ") + ")"
        var args: [SQLValue] = statuses.map { .text($0.rawValue) }
        if let areaId { sql += " AND i.areaId = ?"; args.append(.text(areaId)) }
        var issues = try db.query(sql, args).map(Issue.init(row:))
        // Tilan järjestys `statuses`-listan mukaan, sitten näyttöjärjestys.
        let rank = Dictionary(uniqueKeysWithValues: statuses.enumerated().map { ($1, $0) })
        issues.sort { a, b in
            let ra = rank[a.status] ?? 0, rb = rank[b.status] ?? 0
            return ra != rb ? ra < rb : displayOrder(a, b)
        }
        if let limit { issues = Array(issues.prefix(limit)) }

        let projectNames = try names(db, "SELECT id, name FROM projects")
        let cycleNames = try names(db, "SELECT id, name FROM cycles")
        let labels = Dictionary(uniqueKeysWithValues: try db.query("SELECT * FROM labels").map {
            let label = Label(row: $0)
            return (label.id, label)
        })
        return issues.map { issue in
            IssueNode(issue: issue, areaKey: issue.areaKey,
                      projectName: issue.projectId.flatMap { projectNames[$0] },
                      cycleName: issue.cycleId.flatMap { cycleNames[$0] },
                      labels: issue.labelIds.compactMap { labels[$0] }
                          .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending },
                      children: [])
        }
    }

    private static func names(_ db: Connection, _ sql: String) throws -> [String: String] {
        var result: [String: String] = [:]
        for row in try db.query(sql) {
            if let id: String = row["id"], let name: String = row["name"] { result[id] = name }
        }
        return result
    }

    /// Solmut ryhmiin. Issue, jonka yläissue on samalla listalla, sijoitetaan sen alle;
    /// muuten se näkyy oman tilansa ryhmässä ylimmällä tasolla.
    static func issueGroups(_ db: Connection, areaId: String?, tab: IssueTab) throws -> [IssueGroup] {
        let nodes = try issueNodes(db, areaId: areaId, statuses: tab.statuses)
        let present = Set(nodes.map(\.issue.id))
        var childrenOf: [String: [IssueNode]] = [:]
        var roots: [IssueNode] = []
        for node in nodes { // jo näyttöjärjestyksessä
            if let parent = node.issue.parentId, present.contains(parent) {
                childrenOf[parent, default: []].append(node)
            } else {
                roots.append(node)
            }
        }
        // Kehää ei voi syntyä (validateRelations estää), mutta varmistetaan silti, ettei
        // rekursio jää silmukkaan.
        func attach(_ node: IssueNode, visited: Set<String>) -> IssueNode {
            var node = node
            let visited = visited.union([node.issue.id])
            node.children = (childrenOf[node.issue.id] ?? [])
                .filter { !visited.contains($0.issue.id) }
                .map { attach($0, visited: visited) }
            return node
        }
        let tree = roots.map { attach($0, visited: []) }
        return tab.statuses.compactMap { status in
            let issues = tree.filter { $0.issue.status == status }
            return issues.isEmpty ? nil : IssueGroup(status: status, issues: issues)
        }
    }
}

// MARK: - Projektit ja Shaping

extension Store {
    /// Arkistoimattomat projektit edistymisineen; `areaId == nil` = kaikki alueet.
    /// Järjestys: alueen järjestys, sitten projektin järjestys.
    public func projectRows(areaId: String?) throws -> [ProjectRow] {
        try read { db in try Store.projectRows(db, areaId: areaId, statuses: nil) }
    }

    /// Shaping- ja Shaped-tilan projektit briefin valmiuden kanssa.
    public func shapingRows() throws -> [ShapingRow] {
        try read { db in
            try Store.projectRows(db, areaId: nil, statuses: [.shaping, .shaped]).map {
                let readiness = Brief.readiness($0.project.brief)
                return ShapingRow(project: $0.project, areaName: $0.areaName,
                                  readiness: (readiness.filled, readiness.total))
            }
        }
    }

    static func projectRows(_ db: Connection, areaId: String?, statuses: [ProjectStatus]?) throws -> [ProjectRow] {
        var sql = """
            SELECT p.id AS id, p.areaId AS areaId, p.name AS name, p.status AS status, p.appetite AS appetite,
                   p.targetDate AS targetDate, p.brief AS brief, p.sortOrder AS sortOrder,
                   p.createdAt AS createdAt, p.updatedAt AS updatedAt, p.archivedAt AS archivedAt,
                   a.name AS areaName,
                   (SELECT COUNT(*) FROM issues AS i
                     WHERE i.projectId = p.id AND i.archivedAt IS NULL AND i.status = 'done') AS doneCount,
                   (SELECT COUNT(*) FROM issues AS i
                     WHERE i.projectId = p.id AND i.archivedAt IS NULL AND i.status <> 'canceled') AS totalCount
            FROM projects AS p JOIN areas AS a ON a.id = p.areaId
            WHERE p.archivedAt IS NULL
            """
        var args: [SQLValue] = []
        if let areaId { sql += " AND p.areaId = ?"; args.append(.text(areaId)) }
        if let statuses {
            sql += " AND p.status IN (" + statuses.map { _ in "?" }.joined(separator: ", ") + ")"
            args += statuses.map { .text($0.rawValue) }
        }
        sql += " ORDER BY a.sortOrder, p.sortOrder, p.createdAt"
        return try db.query(sql, args).map {
            ProjectRow(project: Project(row: $0), areaName: $0["areaName"] ?? "",
                       done: $0["doneCount"] ?? 0, total: $0["totalCount"] ?? 0)
        }
    }
}

// MARK: - Inbox

extension Store {
    /// Clauden tekemät muutokset hetkestä `since` alkaen, uusin ensin.
    public func inbox(since: Date) throws -> [ActivityItem] {
        try read { db in
            try db.query("""
                SELECT * FROM activity WHERE actor = 'claude' AND createdAt >= ?
                ORDER BY createdAt DESC, rowid DESC
                """, [.text(Store.isoString(since))]).map(ActivityItem.init(row:))
        }
    }

    /// Lukemattomien Clauden muutosten määrä.
    public func unreadInboxCount() throws -> Int {
        try read { db in
            try db.query("SELECT COUNT(*) AS n FROM activity WHERE actor = 'claude' AND readAt IS NULL")
                .first?["n"] ?? 0
        }
    }

    /// Merkitsee kaikki Clauden muutokset luetuiksi. Ei kirjaa aktiviteettia.
    public func markInboxRead() throws {
        try write { db in
            try db.execute("UPDATE activity SET readAt = ? WHERE actor = 'claude' AND readAt IS NULL",
                           [.text(Store.now())])
        }
    }
}

// MARK: - Haku

extension Store {
    /// Hakee issueiden otsikoista ja kuvauksista sekä projektien nimistä ja briefeistä.
    /// Vertailu tehdään Swiftissä (`localizedStandardContains`), koska SQLiten `LIKE`
    /// ei käsittele ääkkösten kirjainkokoa. Otsikko-osumat ennen tekstiosumia; issuet ennen projekteja.
    public func search(_ text: String, limit: Int = 20) throws -> [SearchHit] {
        let needle = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !needle.isEmpty, limit > 0 else { return [] }
        return try read { db in
            var titleHits: [SearchHit] = []
            var bodyHits: [SearchHit] = []
            let issueRows = try db.query("""
                SELECT i.id AS id, a.key AS areaKey, i.number AS number, i.title AS title,
                       i.description AS description
                FROM issues AS i JOIN areas AS a ON a.id = i.areaId
                WHERE i.archivedAt IS NULL
                ORDER BY i.updatedAt DESC
                """)
            for row in issueRows {
                let title: String = row["title"] ?? ""
                let key: String = row["areaKey"] ?? ""
                let number: Int = row["number"] ?? 0
                let hit = SearchHit(kind: .issue, id: row["id"] ?? "", title: title, subtitle: "\(key)-\(number)")
                if title.localizedStandardContains(needle) {
                    titleHits.append(hit)
                } else if ((row["description"] as String?) ?? "").localizedStandardContains(needle) {
                    bodyHits.append(hit)
                }
            }
            let projectRows = try db.query("""
                SELECT p.id AS id, p.name AS name, p.brief AS brief, a.name AS areaName
                FROM projects AS p JOIN areas AS a ON a.id = p.areaId
                WHERE p.archivedAt IS NULL
                ORDER BY p.updatedAt DESC
                """)
            for row in projectRows {
                let name: String = row["name"] ?? ""
                let hit = SearchHit(kind: .project, id: row["id"] ?? "", title: name, subtitle: row["areaName"] ?? "")
                if name.localizedStandardContains(needle) {
                    titleHits.append(hit)
                } else if ((row["brief"] as String?) ?? "").localizedStandardContains(needle) {
                    bodyHits.append(hit)
                }
            }
            return Array((titleHits + bodyHits).prefix(limit))
        }
    }
}

// MARK: - Alueen yleiskatsaus

extension Store {
    public static let overviewIssueLimit = 15
    public static let overviewDecisionLimit = 5

    /// Käynnissä olevat projektit, aktiiviset issuet (enintään 15) ja viimeisimmät päätökset (enintään 5).
    public func areaOverview(areaId: String) throws -> AreaOverview {
        try read { db in
            _ = try Store.fetchArea(db, id: areaId)
            let projects = try Store.projectRows(db, areaId: areaId, statuses: [.inProgress])
            let issues = try Store.issueNodes(db, areaId: areaId, statuses: IssueTab.active.statuses,
                                              limit: Store.overviewIssueLimit)
            let decisions = try db.query("""
                SELECT c.* FROM comments AS c
                LEFT JOIN issues AS i ON i.id = c.issueId
                LEFT JOIN projects AS p ON p.id = c.projectId
                WHERE c.kind = 'decision' AND c.archivedAt IS NULL
                  AND (i.areaId = ? OR p.areaId = ?)
                ORDER BY c.createdAt DESC, c.rowid DESC
                LIMIT ?
                """, [.text(areaId), .text(areaId), .int(Store.overviewDecisionLimit)]).map(Comment.init(row:))
            return AreaOverview(activeProjects: projects, activeIssues: issues, recentDecisions: decisions)
        }
    }
}
