import Foundation
import PajaCore

struct ToolDefinition: Sendable {
    var name: String
    var description: String
    var inputSchema: JSONValue
}

/// MCP-työkalut. Kaikki kirjoitukset tehdään tekijällä `.claude`. Palautus on tiivis JSON-teksti;
/// virheet heitetään `StoreError`ina, jonka `description` näytetään Claudelle.
struct ToolRegistry: Sendable {
    let store: Store
    let definitions: [ToolDefinition] = ToolRegistry.allDefinitions

    /// Issue-listojen oletusraja ja yläraja.
    static let defaultLimit = 50
    static let maxLimit = 200

    init(store: Store) { self.store = store }

    func call(_ name: String, _ arguments: JSONValue) throws -> String {
        guard case .object(let values) = arguments.isNull ? .object([:]) : arguments else {
            throw StoreError.invalid("Työkalun \(name) parametrien pitää olla JSON-objekti")
        }
        let args = Args(values: values)
        let result: JSONValue = switch name {
        case "list_areas": try listAreas()
        case "get_area_overview": try areaOverview(args)
        case "create_area": try createArea(args)
        case "update_area": try updateArea(args)
        case "list_projects": try listProjects(args)
        case "get_project": try getProject(args)
        case "create_project": try createProject(args)
        case "update_project": try updateProject(args)
        case "save_brief": try saveBrief(args)
        case "list_issues": try listIssues(args)
        case "get_issue": try getIssue(args)
        case "create_issue": try createIssue(args)
        case "update_issue": try updateIssue(args)
        case "archive_issue": try archiveIssue(args)
        case "add_comment": try addComment(args)
        case "list_labels": try listLabels()
        case "create_label": try createLabel(args)
        case "list_cycles": try listCycles()
        case "create_cycle": try createCycle(args)
        case "search": try search(args)
        default: throw StoreError.invalid("Tuntematon työkalu: \(name)")
        }
        return result.serialized
    }

    // MARK: - Alueet

    private func listAreas() throws -> JSONValue {
        let rows = try store.read { db in
            try db.query("""
                SELECT a.key AS key, a.name AS name, a.icon AS icon,
                       (SELECT COUNT(*) FROM issues AS i WHERE i.areaId = a.id AND i.archivedAt IS NULL
                          AND i.status NOT IN ('done', 'canceled')) AS openIssues,
                       (SELECT COUNT(*) FROM projects AS p WHERE p.areaId = a.id AND p.archivedAt IS NULL
                          AND p.status = 'inProgress') AS activeProjects
                FROM areas AS a WHERE a.archivedAt IS NULL ORDER BY a.sortOrder, a.createdAt
                """)
        }
        return .array(rows.map { row in
            obj(["key": str(row["key"]), "name": str(row["name"]), "icon": .string(Self.icon(row["icon"])),
                 "openIssues": .int(row["openIssues"] ?? 0), "activeProjects": .int(row["activeProjects"] ?? 0)])
        })
    }

    private func areaOverview(_ args: Args) throws -> JSONValue {
        let area = try resolveArea(try args.required("area"))
        let overview = try store.areaOverview(areaId: area.id)
        let decisions = try overview.recentDecisions.map { comment -> JSONValue in
            obj(["body": .string(comment.body), "on": .string(try commentTarget(comment)),
                 "createdAt": .string(comment.createdAt)])
        }
        return obj([
            "area": .string(area.key), "name": .string(area.name),
            "activeProjects": .array(overview.activeProjects.map { row in
                obj(["id": .string(row.project.id), "name": .string(row.project.name),
                     "appetite": row.project.appetite.map(JSONValue.string), "progress": .string("\(row.done)/\(row.total)")])
            }),
            "activeIssues": .array(overview.activeIssues.map { compact($0.issue) }),
            "recentDecisions": .array(decisions),
        ])
    }

    private func createArea(_ args: Args) throws -> JSONValue {
        let area = try store.createArea(name: try args.required("name"), key: try args.required("key"),
                                        color: args.string("color") ?? "", icon: args.string("icon") ?? "",
                                        by: .claude)
        return areaJSON(area)
    }

    private func updateArea(_ args: Args) throws -> JSONValue {
        let area = try resolveArea(try args.required("area"))
        let updated = try store.updateArea(area.id, name: args.string("name"), key: args.string("key"),
                                           color: args.string("color"), icon: args.string("icon"), by: .claude)
        return areaJSON(updated)
    }

    /// Alueen oletusikoni (SF Symbol), jos ikonia ei ole asetettu.
    static let defaultAreaIcon = "square.grid.2x2"

    private static func icon(_ value: String?) -> String {
        guard let value, !value.trimmingCharacters(in: .whitespaces).isEmpty else { return defaultAreaIcon }
        return value
    }

    private func areaJSON(_ area: Area) -> JSONValue {
        obj(["key": .string(area.key), "name": .string(area.name), "icon": .string(Self.icon(area.icon))])
    }

    // MARK: - Projektit

    private func listProjects(_ args: Args) throws -> JSONValue {
        let area = try args.string("area").map(resolveArea)
        let status = try args.string("status").map(parseProjectStatus)
        let keys = try areaKeys()
        let rows = try store.projectRows(areaId: area?.id).filter { status == nil || $0.project.status == status }
        return .array(rows.map { row in
            obj(["id": .string(row.project.id), "name": .string(row.project.name),
                 "area": str(keys[row.project.areaId]), "status": .string(row.project.status.rawValue),
                 "appetite": row.project.appetite.map(JSONValue.string),
                 "progress": .string("\(row.done)/\(row.total)")])
        })
    }

    private func getProject(_ args: Args) throws -> JSONValue {
        let project = try resolveProject(try args.required("project"), area: try args.string("area").map(resolveArea))
        let area = try store.area(id: project.areaId)
        let issues = try store.issues(projectId: project.id).sorted(by: Self.issueOrder)
        let readiness = Brief.readiness(project.brief)
        let decisions = try store.read { db in
            try db.query("""
                SELECT c.body AS body, c.author AS author, c.createdAt AS createdAt,
                       a.key AS areaKey, i.number AS number
                FROM comments AS c
                LEFT JOIN issues AS i ON i.id = c.issueId
                LEFT JOIN areas AS a ON a.id = i.areaId
                WHERE c.kind = 'decision' AND c.archivedAt IS NULL AND (c.projectId = ? OR i.projectId = ?)
                ORDER BY c.createdAt DESC, c.rowid DESC LIMIT 5
                """, [.text(project.id), .text(project.id)])
        }
        return obj([
            "id": .string(project.id), "name": .string(project.name), "area": .string(area.key),
            "status": .string(project.status.rawValue), "appetite": project.appetite.map(JSONValue.string),
            "targetDate": project.targetDate.map(JSONValue.string),
            "readiness": .string("\(readiness.filled)/\(readiness.total)"),
            "brief": .string(project.brief),
            "issues": .array(issues.map(compact)),
            "decisions": .array(decisions.map { row in
                let on: JSONValue? = (row["areaKey"] as String?).flatMap { key in
                    (row["number"] as Int?).map { .string("\(key)-\($0)") }
                }
                return obj(["body": str(row["body"]), "author": str(row["author"]),
                            "createdAt": str(row["createdAt"]), "on": on])
            }),
        ])
    }

    private func createProject(_ args: Args) throws -> JSONValue {
        let area = try resolveArea(try args.required("area"))
        let project = try store.createProject(
            areaId: area.id, name: try args.required("name"),
            status: try args.string("status").map(parseProjectStatus) ?? .backlog,
            appetite: args.string("appetite"), targetDate: try args.string("targetDate").map(validatedDay),
            brief: args.string("brief"), by: .claude)
        return projectJSON(project, areaKey: area.key)
    }

    private func updateProject(_ args: Args) throws -> JSONValue {
        let project = try resolveProject(try args.required("project"), area: try args.string("area").map(resolveArea))
        var patch = ProjectPatch()
        patch.name = args.string("name")
        patch.status = try args.string("status").map(parseProjectStatus)
        patch.appetite = args.optional("appetite")
        patch.targetDate = try args.optional("targetDate").map { try $0.map(validatedDay) }
        let updated = try store.updateProject(project.id, patch: patch, by: .claude)
        return projectJSON(updated, areaKey: try store.area(id: updated.areaId).key)
    }

    private func saveBrief(_ args: Args) throws -> JSONValue {
        let project = try resolveProject(try args.required("project"), area: try args.string("area").map(resolveArea))
        guard let markdown = args.string("markdown") else { throw StoreError.invalid("Parametri markdown puuttuu") }
        try store.saveBrief(projectId: project.id, markdown: markdown, by: .claude)
        let readiness = Brief.readiness(markdown)
        return obj(["project": .string(project.name), "readiness": .string("\(readiness.filled)/\(readiness.total)")])
    }

    private func projectJSON(_ project: Project, areaKey: String) -> JSONValue {
        obj(["id": .string(project.id), "name": .string(project.name), "area": .string(areaKey),
             "status": .string(project.status.rawValue), "appetite": project.appetite.map(JSONValue.string),
             "targetDate": project.targetDate.map(JSONValue.string)])
    }

    // MARK: - Issuet

    private func listIssues(_ args: Args) throws -> JSONValue {
        let area = try args.string("area").map(resolveArea)
        let project = try args.string("project").map { try resolveProject($0, area: area) }
        let status = try args.string("status").map(parseIssueStatus)
        let cycle = try args.string("cycle").map(resolveCycle)
        let limit = min(max(args.int("limit") ?? Self.defaultLimit, 1), Self.maxLimit)
        let issues = try store.issues(areaId: area?.id, projectId: project?.id)
            .filter { (status == nil || $0.status == status) && (cycle == nil || $0.cycleId == cycle?.id) }
            .sorted(by: Self.issueOrder)
        return .array(issues.prefix(limit).map(compact))
    }

    private func getIssue(_ args: Args) throws -> JSONValue {
        let issue = try store.issue(identifier: try args.required("id"))
        let project = try issue.projectId.map { try store.project(id: $0) }
        let cycleName = issue.cycleId.flatMap { id in (try? store.cycles())?.first { $0.id == id }?.name }
        let parent = try issue.parentId.map { try store.issue(id: $0).identifier }
        let labelNames = issue.labelIds.isEmpty ? [] : try store.labels()
            .filter { issue.labelIds.contains($0.id) }.map(\.name)
        let children = try store.read { db in
            try db.query("""
                SELECT a.key AS areaKey, i.number AS number, i.title AS title, i.status AS status, i.priority AS priority
                FROM issues AS i JOIN areas AS a ON a.id = i.areaId
                WHERE i.parentId = ? AND i.archivedAt IS NULL ORDER BY i.number
                """, [.text(issue.id)])
        }
        let comments = try store.comments(issueId: issue.id)
        let summary = project.map { Brief.summary($0.brief) } ?? ""
        return obj([
            "id": .string(issue.identifier), "title": .string(issue.title),
            "status": .string(issue.status.rawValue), "priority": .int(issue.priority.rawValue),
            "description": nonEmpty(issue.description),
            "project": project.map { .string($0.name) }, "cycle": cycleName.map(JSONValue.string),
            "parent": parent.map(JSONValue.string),
            "labels": labelNames.isEmpty ? nil : .array(labelNames.map(JSONValue.string)),
            "dueDate": issue.dueDate.map(JSONValue.string),
            "subIssues": children.isEmpty ? nil : .array(children.map { row in
                obj(["id": .string("\(row["areaKey"] ?? "")-\(row["number"] ?? 0)"), "title": str(row["title"]),
                     "status": str(row["status"]), "priority": .int(row["priority"] ?? 0)])
            }),
            "comments": comments.isEmpty ? nil : .array(comments.map { comment in
                obj(["author": .string(comment.author.rawValue), "kind": .string(comment.kind.rawValue),
                     "body": .string(comment.body), "createdAt": .string(comment.createdAt)])
            }),
            "brief": summary.isEmpty ? nil : .string(summary),
        ])
    }

    private func createIssue(_ args: Args) throws -> JSONValue {
        let area = try resolveArea(try args.required("area"))
        let issue = try store.createIssue(
            areaId: area.id, title: try args.required("title"), description: args.string("description") ?? "",
            status: try args.string("status").map(parseIssueStatus) ?? .backlog,
            priority: try args.value("priority").map(parsePriority) ?? .none,
            projectId: try args.string("project").map { try resolveProject($0, area: area).id },
            cycleId: try args.string("cycle").map { try resolveCycle($0).id },
            parentId: try args.string("parent").map { try store.issue(identifier: $0).id },
            labelIds: try args.stringArray("labels").map(resolveLabels) ?? [],
            dueDate: try args.string("dueDate").map(validatedDay), by: .claude)
        return compact(issue)
    }

    private func updateIssue(_ args: Args) throws -> JSONValue {
        let issue = try store.issue(identifier: try args.required("id"))
        let area = try store.area(id: issue.areaId)
        var patch = IssuePatch()
        patch.title = args.string("title")
        patch.description = args.string("description")
        patch.status = try args.string("status").map(parseIssueStatus)
        patch.priority = try args.value("priority").map(parsePriority)
        patch.projectId = try args.optional("project").map { try $0.map { try resolveProject($0, area: area).id } }
        patch.cycleId = try args.optional("cycle").map { try $0.map { try resolveCycle($0).id } }
        patch.parentId = try args.optional("parent").map { try $0.map { try store.issue(identifier: $0).id } }
        patch.labelIds = try args.stringArray("labels").map(resolveLabels)
        patch.dueDate = try args.optional("dueDate").map { try $0.map(validatedDay) }
        return compact(try store.updateIssue(issue.id, patch: patch, by: .claude))
    }

    private func archiveIssue(_ args: Args) throws -> JSONValue {
        let issue = try store.issue(identifier: try args.required("id"))
        try store.archiveIssue(issue.id, by: .claude)
        return obj(["id": .string(issue.identifier), "archived": true])
    }

    // MARK: - Kommentit, labelit, cyclet, haku

    private func addComment(_ args: Args) throws -> JSONValue {
        let kind: CommentKind = try args.string("kind").map { raw in
            guard let kind = CommentKind(rawValue: raw.lowercased()) else {
                throw StoreError.invalid("Tuntematon kommentin laji: \(raw) (sallitut: note, decision, progress)")
            }
            return kind
        } ?? .note
        let body = try args.required("body")
        let issueRef = args.string("issue"), projectRef = args.string("project")
        guard (issueRef == nil) != (projectRef == nil) else {
            throw StoreError.invalid("Anna joko issue tai project, ei molempia eikä kumpaakaan")
        }
        let comment: Comment
        if let issueRef {
            let issue = try store.issue(identifier: issueRef)
            comment = try store.addComment(issueId: issue.id, projectId: nil, body: body, kind: kind, by: .claude)
        } else {
            let project = try resolveProject(projectRef!, area: try args.string("area").map(resolveArea))
            comment = try store.addComment(issueId: nil, projectId: project.id, body: body, kind: kind, by: .claude)
        }
        return obj(["id": .string(comment.id), "kind": .string(comment.kind.rawValue),
                    "on": .string(try commentTarget(comment))])
    }

    private func listLabels() throws -> JSONValue {
        .array(try store.labels().map { obj(["name": .string($0.name), "color": nonEmpty($0.color)]) })
    }

    private func createLabel(_ args: Args) throws -> JSONValue {
        let label = try store.createLabel(name: try args.required("name"), color: args.string("color") ?? "",
                                          by: .claude)
        return obj(["name": .string(label.name), "color": nonEmpty(label.color)])
    }

    private func listCycles() throws -> JSONValue {
        let current = try store.currentCycle()?.id
        return .array(try store.cycles().map { cycle in
            obj(["name": .string(cycle.name), "startsOn": .string(cycle.startsOn), "endsOn": .string(cycle.endsOn),
                 "current": cycle.id == current ? true : nil])
        })
    }

    private func createCycle(_ args: Args) throws -> JSONValue {
        let cycle = try store.createCycle(name: try args.required("name"), startsOn: try args.required("startsOn"),
                                          endsOn: try args.required("endsOn"), by: .claude)
        return obj(["name": .string(cycle.name), "startsOn": .string(cycle.startsOn), "endsOn": .string(cycle.endsOn)])
    }

    private func search(_ args: Args) throws -> JSONValue {
        let limit = min(max(args.int("limit") ?? 20, 1), Self.defaultLimit)
        return .array(try store.search(try args.required("query"), limit: limit).map { hit in
            switch hit.kind {
            case .issue: obj(["kind": "issue", "id": .string(hit.subtitle), "title": .string(hit.title)])
            case .project: obj(["kind": "project", "id": .string(hit.id), "title": .string(hit.title),
                                "area": .string(hit.subtitle)])
            }
        })
    }

    // MARK: - Viittausten ratkaisu

    /// Alue avaimella tai nimellä (kirjainkoosta välittämättä).
    private func resolveArea(_ ref: String) throws -> Area {
        let trimmed = ref.trimmingCharacters(in: .whitespacesAndNewlines)
        do {
            return try store.area(key: trimmed)
        } catch let error as StoreError {
            if let match = try store.areas().first(where: { Self.same($0.name, trimmed) || $0.id == trimmed }) {
                return match
            }
            throw error
        }
    }

    /// Projekti id:llä tai nimellä (valinnaisesti alueen sisällä).
    private func resolveProject(_ ref: String, area: Area?) throws -> Project {
        let trimmed = ref.trimmingCharacters(in: .whitespacesAndNewlines)
        if let project = try? store.project(id: trimmed), area == nil || project.areaId == area?.id {
            return project
        }
        let matches = try store.projects(areaId: area?.id).filter { Self.same($0.name, trimmed) }
        guard let first = matches.first else {
            let scope = area.map { " alueelta \($0.key)" } ?? ""
            throw StoreError.notFound("Projektia \(trimmed)\(scope) ei löydy")
        }
        guard matches.count == 1 else {
            throw StoreError.invalid("Nimellä \(trimmed) löytyy useita projekteja; anna myös area tai projektin id")
        }
        return first
    }

    private func resolveCycle(_ ref: String) throws -> Cycle {
        let trimmed = ref.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let cycle = try store.cycles().first(where: { $0.id == trimmed || Self.same($0.name, trimmed) }) else {
            throw StoreError.notFound("Cycleä \(trimmed) ei löydy")
        }
        return cycle
    }

    private func resolveLabels(_ refs: [String]) throws -> [String] {
        let labels = try store.labels()
        return try refs.map { ref in
            let trimmed = ref.trimmingCharacters(in: .whitespacesAndNewlines)
            guard let label = labels.first(where: { $0.id == trimmed || Self.same($0.name, trimmed) }) else {
                throw StoreError.notFound("Labelia \(trimmed) ei löydy")
            }
            return label.id
        }
    }

    private func commentTarget(_ comment: Comment) throws -> String {
        if let issueId = comment.issueId { return try store.issue(id: issueId).identifier }
        if let projectId = comment.projectId { return try store.project(id: projectId).name }
        return ""
    }

    private func areaKeys() throws -> [String: String] {
        Dictionary(try store.read { db in try db.query("SELECT id, key FROM areas") }.compactMap { row in
            (row["id"] as String?).flatMap { id in (row["key"] as String?).map { (id, $0) } }
        }, uniquingKeysWith: { a, _ in a })
    }

    // MARK: - Arvojen jäsennys

    private static func same(_ a: String, _ b: String) -> Bool {
        a.compare(b, options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive]) == .orderedSame
    }

    private static func normalized(_ raw: String) -> String {
        raw.lowercased().filter { !" _-".contains($0) }
    }

    private func parseIssueStatus(_ raw: String) throws -> IssueStatus {
        guard let status = IssueStatus.allCases.first(where: { Self.normalized($0.rawValue) == Self.normalized(raw) })
        else {
            throw StoreError.invalid("Tuntematon issuen tila: \(raw) (sallitut: "
                + IssueStatus.allCases.map(\.rawValue).joined(separator: ", ") + ")")
        }
        return status
    }

    private func parseProjectStatus(_ raw: String) throws -> ProjectStatus {
        guard let status = ProjectStatus.allCases.first(where: { Self.normalized($0.rawValue) == Self.normalized(raw) })
        else {
            throw StoreError.invalid("Tuntematon projektin tila: \(raw) (sallitut: "
                + ProjectStatus.allCases.map(\.rawValue).joined(separator: ", ") + ")")
        }
        return status
    }

    private func parsePriority(_ value: JSONValue) throws -> Priority {
        if let number = value.intValue, let priority = Priority(rawValue: number) { return priority }
        let names: [String: Priority] = ["none": .none, "ei": .none, "urgent": .urgent, "high": .high,
                                         "medium": .medium, "low": .low]
        if let raw = value.stringValue, let priority = names[raw.lowercased()] { return priority }
        throw StoreError.invalid("Tuntematon prioriteetti: \(value.serialized) (0 = ei, 1 = urgent, 2 = high, "
            + "3 = medium, 4 = low)")
    }

    private func validatedDay(_ raw: String) throws -> String {
        let day = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard day.wholeMatch(of: /\d{4}-\d{2}-\d{2}/) != nil else {
            throw StoreError.invalid("Päivämäärän pitää olla muotoa YYYY-MM-DD: \(raw)")
        }
        return day
    }

    /// Tila-järjestys, sitten prioriteetti (ei prioriteettia viimeisenä), sitten uusin muutos.
    private static func issueOrder(_ a: Issue, _ b: Issue) -> Bool {
        let statuses = IssueStatus.allCases
        let sa = statuses.firstIndex(of: a.status) ?? 0, sb = statuses.firstIndex(of: b.status) ?? 0
        if sa != sb { return sa < sb }
        let pa = a.priority == .none ? Int.max : a.priority.rawValue
        let pb = b.priority == .none ? Int.max : b.priority.rawValue
        if pa != pb { return pa < pb }
        if a.updatedAt != b.updatedAt { return a.updatedAt > b.updatedAt }
        return a.number < b.number
    }

    // MARK: - JSON-apurit

    private func compact(_ issue: Issue) -> JSONValue {
        ["id": .string(issue.identifier), "title": .string(issue.title),
         "status": .string(issue.status.rawValue), "priority": .int(issue.priority.rawValue)]
    }

    /// Objekti ilman `nil`-kenttiä.
    private func obj(_ fields: [String: JSONValue?]) -> JSONValue {
        .object(fields.compactMapValues { $0 })
    }

    private func str(_ value: String?) -> JSONValue { .string(value ?? "") }
    private func nonEmpty(_ value: String?) -> JSONValue? {
        guard let value, !value.isEmpty else { return nil }
        return .string(value)
    }
}

// MARK: - Parametrit

private struct Args {
    let values: [String: JSONValue]

    /// Ei-tyhjä merkkijono (luvut muutetaan tekstiksi); puuttuva tai `null` → `nil`.
    func string(_ key: String) -> String? {
        switch values[key] {
        case .string(let s): s
        case .int(let i): String(i)
        default: nil
        }
    }

    func required(_ key: String) throws -> String {
        guard let value = string(key), !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw StoreError.invalid("Parametri \(key) puuttuu")
        }
        return value
    }

    func int(_ key: String) -> Int? { values[key]?.intValue }

    /// Arvo, jos annettu eikä `null`.
    func value(_ key: String) -> JSONValue? {
        guard let value = values[key], !value.isNull else { return nil }
        return value
    }

    /// Päivityskenttä: puuttuu → `nil` (ei muutosta), `null` tai tyhjä → `.some(nil)` (tyhjennä).
    func optional(_ key: String) -> String?? {
        guard let value = values[key] else { return nil }
        if value.isNull { return .some(nil) }
        guard let text = string(key), !text.isEmpty else { return .some(nil) }
        return .some(text)
    }

    /// Merkkijonolista; yksittäinen merkkijono kelpaa myös.
    func stringArray(_ key: String) throws -> [String]? {
        switch values[key] {
        case nil, .null?: return nil
        case .string(let s)?: return [s]
        case .array(let items)?:
            return try items.map {
                guard let s = $0.stringValue else { throw StoreError.invalid("Parametrin \(key) pitää olla tekstilista") }
                return s
            }
        default: throw StoreError.invalid("Parametrin \(key) pitää olla tekstilista")
        }
    }
}

// MARK: - Työkalumääritykset

extension ToolRegistry {
    private static func prop(_ type: String, _ description: String) -> JSONValue {
        ["type": .string(type), "description": .string(description)]
    }

    /// Kenttä, joka hyväksyy useamman tyypin (esim. teksti tai `null`). JSON Schema ilmaistaan
    /// `anyOf`-listana, koska kaikki asiakkaat eivät hyväksy `type`-listaa.
    private static func prop(anyOf types: [String], _ description: String) -> JSONValue {
        ["anyOf": .array(types.map { ["type": .string($0)] }), "description": .string(description)]
    }

    private static func listProp(of itemType: String, _ description: String) -> JSONValue {
        ["type": "array", "items": ["type": .string(itemType)], "description": .string(description)]
    }

    private static func tool(_ name: String, _ description: String, _ properties: [String: JSONValue] = [:],
                             required: [String] = []) -> ToolDefinition {
        var schema: [String: JSONValue] = ["type": "object", "properties": .object(properties)]
        if !required.isEmpty { schema["required"] = .array(required.map(JSONValue.string)) }
        return ToolDefinition(name: name, description: description, inputSchema: .object(schema))
    }

    private static let text = "string"

    private static func nullableText(_ description: String) -> JSONValue {
        prop(anyOf: ["string", "null"], description)
    }

    private static let areaRef = prop(text, "Alueen avain (esim. SISU) tai nimi")
    private static let projectRef = prop(text, "Projektin id tai nimi")
    private static let areaScope = prop(text, "Alue, jonka sisältä projektia haetaan nimellä (avain tai nimi)")
    private static let issueRef = prop(text, "Issuen tunniste, esim. SISU-12")
    private static let issueStatus = prop(text, "Issuen tila: backlog, todo, inProgress, inReview, done, canceled")
    private static let projectStatus = prop(text, "Projektin tila: backlog, shaping, shaped, inProgress, done, canceled")
    private static let priority = prop(anyOf: ["integer", "string"], "Prioriteetti: 0 = ei, 1 = urgent, 2 = high, 3 = medium, 4 = low")
    private static let day = prop(text, "Päivä muodossa YYYY-MM-DD")
    private static let labels = listProp(of: "string", "Labelien nimet")

    static let allDefinitions: [ToolDefinition] = [
        tool("list_areas", "Listaa alueet: avain, nimi, avoimet issuet ja käynnissä olevat projektit."),
        tool("get_area_overview",
             "Alueen tilannekuva: käynnissä olevat projektit, aktiiviset issuet ja viimeisimmät päätökset.",
             ["area": areaRef], required: ["area"]),
        tool("create_area", "Luo alueen. Avain on 2–5 merkkiä (A–Z, 0–9) ja toimii issuetunnisteiden etuliitteenä.",
             ["name": prop(text, "Alueen nimi"), "key": prop(text, "Alueen avain, esim. SISU"),
              "icon": prop(text, "Ikoni: SF Symbol -nimi, ei emojia (esim. brain.head.profile, map, pawprint)"), "color": prop(text, "Väri, esim. #5E6AD2")],
             required: ["name", "key"]),
        tool("update_area", "Päivittää alueen nimen, avaimen, ikonin tai värin. Vain annetut kentät muuttuvat.",
             ["area": areaRef, "name": prop(text, "Uusi nimi"), "key": prop(text, "Uusi avain"),
              "icon": prop(text, "Uusi ikoni: SF Symbol -nimi, ei emojia"), "color": prop(text, "Uusi väri")],
             required: ["area"]),
        tool("list_projects", "Listaa projektit tiiviisti (id, nimi, alue, tila, appetite, edistyminen).",
             ["area": areaRef, "status": projectStatus]),
        tool("get_project", "Projektin koko brief, issueiden tiivis lista ja viimeisimmät 5 päätöstä.",
             ["project": projectRef, "area": areaScope], required: ["project"]),
        tool("create_project",
             "Luo projektin alueeseen. Ilman briefiä projekti saa vakio-osiot (Ongelma, Appetite, Scope, Ei scopessa, "
                + "Valmis kun, Riippuvuudet, Avoimet kysymykset).",
             ["area": areaRef, "name": prop(text, "Projektin nimi"), "status": projectStatus,
              "appetite": prop(text, "Appetite, esim. 2 viikkoa"), "targetDate": day,
              "brief": prop(text, "Brief markdownina (## Osio -otsikot)")],
             required: ["area", "name"]),
        tool("update_project", "Päivittää projektin nimen, tilan, appetiten tai tavoitepäivän. null tyhjentää kentän.",
             ["project": projectRef, "area": areaScope, "name": prop(text, "Uusi nimi"), "status": projectStatus,
              "appetite": nullableText("Appetite tai null"), "targetDate": nullableText("YYYY-MM-DD tai null")],
             required: ["project"]),
        tool("save_brief", "Korvaa projektin briefin markdownilla. Käytä ## Osio -otsikoita.",
             ["project": projectRef, "area": areaScope, "markdown": prop(text, "Koko brief markdownina")],
             required: ["project", "markdown"]),
        tool("list_issues", "Listaa issuet tiiviisti (tunniste, otsikko, tila, prioriteetti). Arkistoidut eivät näy.",
             ["area": areaRef, "project": projectRef, "status": issueStatus,
              "cycle": prop(text, "Cyclen nimi"), "limit": prop("integer", "Enintään näin monta (oletus 50)")]),
        tool("get_issue",
             "Issuen kaikki tiedot yhdellä kutsulla: kuvaus, alaissuet, kommentit ja projektin briefin tiivistelmä.",
             ["id": issueRef], required: ["id"]),
        tool("create_issue", "Luo issuen alueeseen. Projekti, cycle ja labelit annetaan nimillä, yläissue tunnisteella.",
             ["area": areaRef, "title": prop(text, "Otsikko"), "description": prop(text, "Kuvaus markdownina"),
              "status": issueStatus, "priority": priority, "project": projectRef,
              "cycle": prop(text, "Cyclen nimi"), "parent": prop(text, "Yläissuen tunniste"),
              "labels": labels, "dueDate": day],
             required: ["area", "title"]),
        tool("update_issue", "Päivittää issuen. Vain annetut kentät muuttuvat; null tyhjentää projektin, cyclen, "
                + "yläissuen tai eräpäivän, ja labels korvaa koko labelilistan.",
             ["id": issueRef, "title": prop(text, "Uusi otsikko"), "description": prop(text, "Uusi kuvaus"),
              "status": issueStatus, "priority": priority, "project": nullableText("Projektin nimi/id tai null"),
              "cycle": nullableText("Cyclen nimi tai null"), "parent": nullableText("Yläissue tai null"),
              "labels": labels, "dueDate": nullableText("YYYY-MM-DD tai null")],
             required: ["id"]),
        tool("archive_issue", "Arkistoi issuen (poisto; palautettavissa sovelluksesta).",
             ["id": issueRef], required: ["id"]),
        tool("add_comment",
             "Lisää kommentin issueen tai projektiin. Laji: note (oletus), decision (päätös) tai progress (edistyminen).",
             ["issue": issueRef, "project": projectRef, "area": areaScope, "body": prop(text, "Kommentti markdownina"),
              "kind": prop(text, "note, decision tai progress")],
             required: ["body"]),
        tool("list_labels", "Listaa labelit."),
        tool("create_label", "Luo labelin.", ["name": prop(text, "Nimi"), "color": prop(text, "Väri")],
             required: ["name"]),
        tool("list_cycles", "Listaa cyclet (esim. Build A, Build B, Cooldown) ja merkitsee nykyisen."),
        tool("create_cycle", "Luo cyclen. Päivät mukaan lukien.",
             ["name": prop(text, "Nimi, esim. Build A"), "startsOn": day, "endsOn": day],
             required: ["name", "startsOn", "endsOn"]),
        tool("search", "Hakee tekstillä issueiden otsikoista ja kuvauksista sekä projektien nimistä ja briefeistä.",
             ["query": prop(text, "Hakuteksti"), "limit": prop("integer", "Enintään näin monta (oletus 20)")],
             required: ["query"]),
    ]
}
