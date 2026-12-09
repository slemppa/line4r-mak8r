import Foundation

extension Store {
    /// Issue-kyselyn sarakkeet. Kaikki aliasoitu, koska JOIN tuo saman nimisiä sarakkeita.
    static let issueSelect = """
        SELECT i.id AS id, i.areaId AS areaId, a.key AS areaKey, i.number AS number, i.title AS title,
               i.description AS description, i.status AS status, i.priority AS priority,
               i.projectId AS projectId, i.cycleId AS cycleId, i.parentId AS parentId, i.dueDate AS dueDate,
               i.sortOrder AS sortOrder, i.createdAt AS createdAt, i.updatedAt AS updatedAt,
               i.completedAt AS completedAt, i.archivedAt AS archivedAt,
               (SELECT group_concat(il.labelId) FROM issue_labels AS il WHERE il.issueId = i.id) AS labelIds
        FROM issues AS i JOIN areas AS a ON a.id = i.areaId
        """

    /// Luo issuen. Numero otetaan alueen laskurista samassa `BEGIN IMMEDIATE` -transaktiossa.
    @discardableResult
    public func createIssue(areaId: String, title: String, description: String = "",
                            status: IssueStatus = .backlog, priority: Priority = .none,
                            projectId: String? = nil, cycleId: String? = nil, parentId: String? = nil,
                            labelIds: [String] = [], dueDate: String? = nil, by actor: Actor) throws -> Issue {
        let title = try Store.nonEmpty(title, "Issue title")
        return try write { db in
            let area = try Store.fetchArea(db, id: areaId)
            try Store.validateRelations(db, areaId: areaId, issueId: nil, projectId: projectId,
                                        cycleId: cycleId, parentId: parentId, labelIds: labelIds)
            guard let number: Int = try db.query(
                "UPDATE areas SET issueCounter = issueCounter + 1 WHERE id = ? RETURNING issueCounter AS n",
                [.text(areaId)]).first?["n"]
            else { throw StoreError.notFound("Area \(areaId) not found") }
            let id = Store.newID(), now = Store.now()
            try db.execute("""
                INSERT INTO issues (id, areaId, number, title, description, status, priority, projectId, cycleId,
                                    parentId, dueDate, createdAt, updatedAt, completedAt)
                VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                """, [.text(id), .text(areaId), .int(number), .text(title), .text(description), .text(status.rawValue),
                      .int(priority.rawValue), .text(projectId), .text(cycleId), .text(parentId), .text(dueDate),
                      .text(now), .text(now), .text(status == .done ? now : nil)])
            try Store.setLabels(db, issueId: id, labelIds: labelIds)
            try db.logActivity(actor, "issue", id, "created issue \(area.key)-\(number): \(title)")
            return try Store.fetchIssue(db, id: id)
        }
    }

    @discardableResult
    public func updateIssue(_ id: String, patch: IssuePatch, by actor: Actor) throws -> Issue {
        let newTitle = try patch.title.map { try Store.nonEmpty($0, "Issue title") }
        return try write { db in
            var issue = try Store.fetchIssue(db, id: id)
            // Validoidaan vain muuttuvat viittaukset: jo olemassa oleva (vaikka arkistoitu) projekti
            // tai yläissue ei estä muita muokkauksia.
            let newProjectId = (patch.projectId ?? nil).flatMap { $0 == issue.projectId ? nil : $0 }
            let newParentId = (patch.parentId ?? nil).flatMap { $0 == issue.parentId ? nil : $0 }
            try Store.validateRelations(db, areaId: issue.areaId, issueId: id,
                                        projectId: newProjectId, cycleId: patch.cycleId ?? nil,
                                        parentId: newParentId, labelIds: patch.labelIds ?? [])
            var changes: [String] = []
            let now = Store.now()
            if let newTitle, newTitle != issue.title {
                changes.append("title: \(newTitle)")
                issue.title = newTitle
            }
            if let description = patch.description, description != issue.description {
                changes.append("description changed")
                issue.description = description
            }
            if let status = patch.status, status != issue.status {
                changes.append("status: \(issue.status.title) → \(status.title)")
                issue.status = status
                issue.completedAt = status == .done ? now : nil
            }
            if let priority = patch.priority, priority != issue.priority {
                changes.append("priority: \(issue.priority.title) → \(priority.title)")
                issue.priority = priority
            }
            if let projectId = patch.projectId, projectId != issue.projectId {
                let name = try projectId.map { try Store.fetchProject(db, id: $0).name } ?? "–"
                changes.append("project: \(name)")
                issue.projectId = projectId
            }
            if let cycleId = patch.cycleId, cycleId != issue.cycleId {
                let name: String? = try cycleId.flatMap {
                    try db.query("SELECT name FROM cycles WHERE id = ?", [.text($0)]).first?["name"]
                }
                changes.append("cycle: \(name ?? "–")")
                issue.cycleId = cycleId
            }
            if let parentId = patch.parentId, parentId != issue.parentId {
                let parent = try parentId.map { try Store.fetchIssue(db, id: $0).identifier } ?? "–"
                changes.append("parent: \(parent)")
                issue.parentId = parentId
            }
            if let labelIds = patch.labelIds, labelIds.sorted() != issue.labelIds {
                changes.append("labels changed")
                issue.labelIds = labelIds.sorted()
                try Store.setLabels(db, issueId: id, labelIds: labelIds)
            }
            if let dueDate = patch.dueDate, dueDate != issue.dueDate {
                changes.append("due date: \(issue.dueDate ?? "–") → \(dueDate ?? "–")")
                issue.dueDate = dueDate
            }
            if let order = patch.sortOrder, order != issue.sortOrder {
                changes.append("order")
                issue.sortOrder = order
            }
            guard !changes.isEmpty else { return issue }
            issue.updatedAt = now
            try db.execute("""
                UPDATE issues SET title = ?, description = ?, status = ?, priority = ?, projectId = ?, cycleId = ?,
                                  parentId = ?, dueDate = ?, sortOrder = ?, completedAt = ?, updatedAt = ?
                WHERE id = ?
                """, [.text(issue.title), .text(issue.description), .text(issue.status.rawValue),
                      .int(issue.priority.rawValue), .text(issue.projectId), .text(issue.cycleId),
                      .text(issue.parentId), .text(issue.dueDate), .int(issue.sortOrder), .text(issue.completedAt),
                      .text(now), .text(id)])
            try db.logActivity(actor, "issue", id, "\(issue.identifier): " + changes.joined(separator: ", "))
            return issue
        }
    }

    /// Hakee issuen tunnisteella, esim. "SISU-12" tai "sisu-12". Arkistoitu issue löytyy
    /// vain, kun `includeArchived` on tosi.
    public func issue(identifier: String, includeArchived: Bool = false) throws -> Issue {
        let normalized = identifier.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        let notFound = StoreError.notFound("Issue \(normalized) not found")
        guard let dash = normalized.lastIndex(of: "-"),
              let number = Int(normalized[normalized.index(after: dash)...]) else { throw notFound }
        let key = String(normalized[..<dash])
        return try read { db in
            let archived = includeArchived ? "" : " AND i.archivedAt IS NULL"
            guard let row = try db.query(Store.issueSelect + " WHERE a.key = ? AND i.number = ?" + archived,
                                         [.text(key), .int(number)]).first else { throw notFound }
            return Issue(row: row)
        }
    }

    /// Issue sisäisellä id:llä (myös arkistoitu).
    public func issue(id: String) throws -> Issue {
        try read { db in try Store.fetchIssue(db, id: id) }
    }

    /// Arkistoimattomat issuet, valinnaisesti alueen tai projektin mukaan rajattuna.
    public func issues(areaId: String? = nil, projectId: String? = nil) throws -> [Issue] {
        var sql = Store.issueSelect + " WHERE i.archivedAt IS NULL"
        var args: [SQLValue] = []
        if let areaId { sql += " AND i.areaId = ?"; args.append(.text(areaId)) }
        if let projectId { sql += " AND i.projectId = ?"; args.append(.text(projectId)) }
        sql += " ORDER BY a.sortOrder, i.number"
        return try read { db in try db.query(sql, args).map(Issue.init(row:)) }
    }

    /// Arkistoi issuen (pysyvää poistoa ei ole).
    public func archiveIssue(_ id: String, by actor: Actor) throws {
        try write { db in
            let issue = try Store.fetchIssue(db, id: id)
            guard issue.archivedAt == nil else { return }
            let now = Store.now()
            try db.execute("UPDATE issues SET archivedAt = ?, updatedAt = ? WHERE id = ?",
                           [.text(now), .text(now), .text(id)])
            try db.logActivity(actor, "issue", id, "archived issue \(issue.identifier)")
        }
    }

    // MARK: - Sisäiset

    static func fetchIssue(_ db: Connection, id: String) throws -> Issue {
        guard let row = try db.query(issueSelect + " WHERE i.id = ?", [.text(id)]).first else {
            throw StoreError.notFound("Issue \(id) not found")
        }
        return Issue(row: row)
    }

    static func setLabels(_ db: Connection, issueId: String, labelIds: [String]) throws {
        try db.execute("DELETE FROM issue_labels WHERE issueId = ?", [.text(issueId)])
        for labelId in Set(labelIds) {
            try db.execute("INSERT INTO issue_labels (issueId, labelId) VALUES (?, ?)", [.text(issueId), .text(labelId)])
        }
    }

    /// Tarkistaa, että viitatut kohteet ovat olemassa, projekti/yläissue ovat samalla alueella
    /// eivätkä ole arkistoituja.
    static func validateRelations(_ db: Connection, areaId: String, issueId: String?, projectId: String?,
                                  cycleId: String?, parentId: String?, labelIds: [String]) throws {
        if let projectId {
            let project = try fetchProject(db, id: projectId)
            guard project.archivedAt == nil else {
                throw StoreError.invalid("Project \(project.name) is archived")
            }
            guard project.areaId == areaId else {
                throw StoreError.invalid("Project \(project.name) belongs to a different area than the issue")
            }
        }
        if let cycleId, try db.query("SELECT 1 AS x FROM cycles WHERE id = ?", [.text(cycleId)]).isEmpty {
            throw StoreError.notFound("Cycle \(cycleId) not found")
        }
        if let parentId {
            guard parentId != issueId else { throw StoreError.invalid("An issue can’t be its own parent") }
            let parent = try fetchIssue(db, id: parentId)
            guard parent.archivedAt == nil else {
                throw StoreError.invalid("Parent issue \(parent.identifier) is archived")
            }
            guard parent.areaId == areaId else {
                throw StoreError.invalid("Parent issue \(parent.identifier) belongs to a different area")
            }
            // Estä kehä: yläissuen esivanhemmissa ei saa olla tätä issueta.
            if let issueId {
                var cursor = parent.parentId
                while let current = cursor {
                    if current == issueId { throw StoreError.invalid("That parent would create a cycle") }
                    cursor = try db.query("SELECT parentId FROM issues WHERE id = ?", [.text(current)]).first?["parentId"]
                }
            }
        }
        for labelId in labelIds where try db.query("SELECT 1 AS x FROM labels WHERE id = ?", [.text(labelId)]).isEmpty {
            throw StoreError.notFound("Label \(labelId) not found")
        }
    }
}
