import Foundation

extension Store {
    /// Luo projektin. Ilman `brief`-arvoa brief on seitsemän osion pohja.
    @discardableResult
    public func createProject(areaId: String, name: String, status: ProjectStatus = .backlog,
                              appetite: String? = nil, targetDate: String? = nil, brief: String? = nil,
                              by actor: Actor) throws -> Project {
        let name = try Store.nonEmpty(name, "Project name")
        return try write { db in
            let area = try Store.fetchArea(db, id: areaId)
            let id = Store.newID(), now = Store.now()
            let order: Int = try db.query("SELECT COALESCE(MAX(sortOrder), -1) + 1 AS n FROM projects WHERE areaId = ?",
                                          [.text(areaId)]).first?["n"] ?? 0
            try db.execute("""
                INSERT INTO projects (id, areaId, name, status, appetite, targetDate, brief, sortOrder, createdAt, updatedAt)
                VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                """, [.text(id), .text(areaId), .text(name), .text(status.rawValue), .text(appetite), .text(targetDate),
                      .text(brief ?? Project.briefTemplate), .int(order), .text(now), .text(now)])
            try db.logActivity(actor, "project", id, "created project \(name) in area \(area.key)")
            return try Store.fetchProject(db, id: id)
        }
    }

    @discardableResult
    public func updateProject(_ id: String, patch: ProjectPatch, by actor: Actor) throws -> Project {
        let newName = try patch.name.map { try Store.nonEmpty($0, "Project name") }
        return try write { db in
            var project = try Store.fetchProject(db, id: id)
            var changes: [String] = []
            if let newName, newName != project.name {
                changes.append("name: \(project.name) → \(newName)")
                project.name = newName
            }
            if let status = patch.status, status != project.status {
                changes.append("status: \(project.status.title) → \(status.title)")
                project.status = status
            }
            if let appetite = patch.appetite, appetite != project.appetite {
                changes.append("appetite: \(appetite ?? "–")")
                project.appetite = appetite
            }
            if let target = patch.targetDate, target != project.targetDate {
                changes.append("target date: \(target ?? "–")")
                project.targetDate = target
            }
            if let order = patch.sortOrder, order != project.sortOrder {
                changes.append("order")
                project.sortOrder = order
            }
            guard !changes.isEmpty else { return project }
            project.updatedAt = Store.now()
            try db.execute("""
                UPDATE projects SET name = ?, status = ?, appetite = ?, targetDate = ?, sortOrder = ?, updatedAt = ?
                WHERE id = ?
                """, [.text(project.name), .text(project.status.rawValue), .text(project.appetite),
                      .text(project.targetDate), .int(project.sortOrder), .text(project.updatedAt), .text(id)])
            try db.logActivity(actor, "project", id, changes.joined(separator: ", "))
            return project
        }
    }

    /// Korvaa projektin briefin.
    public func saveBrief(projectId: String, markdown: String, by actor: Actor) throws {
        try write { db in
            let project = try Store.fetchProject(db, id: projectId)
            try db.execute("UPDATE projects SET brief = ?, updatedAt = ? WHERE id = ?",
                           [.text(markdown), .text(Store.now()), .text(projectId)])
            try db.logActivity(actor, "brief", projectId, "updated the brief of project \(project.name)")
        }
    }

    /// Arkistoimattomat projektit; `areaId == nil` = kaikki alueet.
    public func projects(areaId: String?) throws -> [Project] {
        try read { db in
            let rows = if let areaId {
                try db.query("SELECT * FROM projects WHERE archivedAt IS NULL AND areaId = ? ORDER BY sortOrder, createdAt",
                             [.text(areaId)])
            } else {
                try db.query("SELECT * FROM projects WHERE archivedAt IS NULL ORDER BY sortOrder, createdAt")
            }
            return rows.map(Project.init(row:))
        }
    }

    public func project(id: String) throws -> Project {
        try read { db in try Store.fetchProject(db, id: id) }
    }

    static func fetchProject(_ db: Connection, id: String) throws -> Project {
        guard let row = try db.query("SELECT * FROM projects WHERE id = ?", [.text(id)]).first else {
            throw StoreError.notFound("Project \(id) not found")
        }
        return Project(row: row)
    }
}
