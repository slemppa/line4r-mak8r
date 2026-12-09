import Foundation

/// Kuka muutoksen teki.
public enum Actor: String, Sendable, Hashable, CaseIterable, Codable {
    case sami, claude
}

public enum ProjectStatus: String, Sendable, Hashable, CaseIterable, Codable {
    case backlog, shaping, shaped, inProgress, done, canceled

    public var title: String {
        switch self {
        case .backlog: "Backlog"
        case .shaping: "Shaping"
        case .shaped: "Shaped"
        case .inProgress: "In Progress"
        case .done: "Done"
        case .canceled: "Canceled"
        }
    }
}

public enum IssueStatus: String, Sendable, Hashable, CaseIterable, Codable {
    case backlog, todo, inProgress, inReview, done, canceled

    public var title: String {
        switch self {
        case .backlog: "Backlog"
        case .todo: "Todo"
        case .inProgress: "In Progress"
        case .inReview: "In Review"
        case .done: "Done"
        case .canceled: "Canceled"
        }
    }
}

/// 0 = ei prioriteettia, 1 = urgent … 4 = low.
public enum Priority: Int, Sendable, Hashable, CaseIterable, Codable {
    case none = 0, urgent = 1, high = 2, medium = 3, low = 4

    public var title: String {
        switch self {
        case .none: "No priority"
        case .urgent: "Urgent"
        case .high: "High"
        case .medium: "Medium"
        case .low: "Low"
        }
    }
}

public enum StoreError: Error, CustomStringConvertible, Equatable, Sendable {
    /// Koko käyttäjälle näytettävä viesti, esim. "Issueta SISU-999 ei löydy".
    case notFound(String)
    /// Virheellinen syöte; koko viesti.
    case invalid(String)

    public var description: String {
        switch self {
        case .notFound(let message), .invalid(let message): message
        }
    }
}

public struct Area: Identifiable, Hashable, Sendable {
    public var id: String
    public var key: String
    public var name: String
    public var color: String
    public var icon: String
    public var sortOrder: Int
    public var issueCounter: Int
    public var createdAt: String
    public var updatedAt: String
    public var archivedAt: String?
}

public struct Project: Identifiable, Hashable, Sendable {
    public var id: String
    public var areaId: String
    public var name: String
    public var status: ProjectStatus
    public var appetite: String?
    public var targetDate: String?
    public var brief: String
    public var sortOrder: Int
    public var createdAt: String
    public var updatedAt: String
    public var archivedAt: String?

    /// Briefin vakio-osiot tässä järjestyksessä.
    public static let briefSections = [
        "Problem", "Appetite", "Scope", "Out of scope", "Done when", "Dependencies", "Open questions",
    ]

    /// Vanhojen briefien suomenkieliset otsikot → vakio-osio. Jäsennys hyväksyy molemmat,
    /// joten ennen englanninkielistä pohjaa kirjoitetut briefit toimivat ilman datamigraatiota.
    public static let legacyBriefSections = [
        "Ongelma": "Problem", "Ei scopessa": "Out of scope", "Valmis kun": "Done when",
        "Riippuvuudet": "Dependencies", "Avoimet kysymykset": "Open questions",
    ]

    /// Uuden projektin brief: seitsemän tyhjää `## Osio` -otsikkoa (englanniksi).
    public static var briefTemplate: String {
        briefSections.map { "## \($0)\n" }.joined(separator: "\n")
    }
}

public struct Issue: Identifiable, Hashable, Sendable {
    public var id: String
    public var areaId: String
    public var areaKey: String
    public var number: Int
    public var title: String
    public var description: String
    public var status: IssueStatus
    public var priority: Priority
    public var projectId: String?
    public var cycleId: String?
    public var parentId: String?
    public var labelIds: [String]
    public var dueDate: String?
    public var sortOrder: Int
    public var createdAt: String
    public var updatedAt: String
    public var completedAt: String?
    public var archivedAt: String?

    public var identifier: String { "\(areaKey)-\(number)" }
}

/// Issuen osittainen päivitys. `nil` = ei muutosta. Valinnaisille kentille
/// `.some(nil)` tyhjentää arvon.
public struct IssuePatch: Sendable, Hashable {
    public var title: String?
    public var description: String?
    public var status: IssueStatus?
    public var priority: Priority?
    public var projectId: String??
    public var cycleId: String??
    public var parentId: String??
    public var labelIds: [String]?
    public var dueDate: String??
    public var sortOrder: Int?

    public init() {}
}

/// Projektin osittainen päivitys. `nil` = ei muutosta; `.some(nil)` tyhjentää.
public struct ProjectPatch: Sendable, Hashable {
    public var name: String?
    public var status: ProjectStatus?
    public var appetite: String??
    public var targetDate: String??
    public var sortOrder: Int?

    public init() {}
}

// MARK: - Rivimuunnokset

extension Area {
    init(row: Row) {
        id = row["id"] ?? ""
        key = row["key"] ?? ""
        name = row["name"] ?? ""
        color = row["color"] ?? ""
        icon = row["icon"] ?? ""
        sortOrder = row["sortOrder"] ?? 0
        issueCounter = row["issueCounter"] ?? 0
        createdAt = row["createdAt"] ?? ""
        updatedAt = row["updatedAt"] ?? ""
        archivedAt = row["archivedAt"]
    }
}

extension Project {
    init(row: Row) {
        id = row["id"] ?? ""
        areaId = row["areaId"] ?? ""
        name = row["name"] ?? ""
        status = (row["status"] as String?).flatMap(ProjectStatus.init(rawValue:)) ?? .backlog
        appetite = row["appetite"]
        targetDate = row["targetDate"]
        brief = row["brief"] ?? ""
        sortOrder = row["sortOrder"] ?? 0
        createdAt = row["createdAt"] ?? ""
        updatedAt = row["updatedAt"] ?? ""
        archivedAt = row["archivedAt"]
    }
}

extension Issue {
    /// Odottaa sarakkeet `Store.issueSelect`-kyselystä.
    init(row: Row) {
        id = row["id"] ?? ""
        areaId = row["areaId"] ?? ""
        areaKey = row["areaKey"] ?? ""
        number = row["number"] ?? 0
        title = row["title"] ?? ""
        description = row["description"] ?? ""
        status = (row["status"] as String?).flatMap(IssueStatus.init(rawValue:)) ?? .backlog
        priority = (row["priority"] as Int?).flatMap(Priority.init(rawValue:)) ?? .none
        projectId = row["projectId"]
        cycleId = row["cycleId"]
        parentId = row["parentId"]
        labelIds = ((row["labelIds"] as String?) ?? "").split(separator: ",").map(String.init).sorted()
        dueDate = row["dueDate"]
        sortOrder = row["sortOrder"] ?? 0
        createdAt = row["createdAt"] ?? ""
        updatedAt = row["updatedAt"] ?? ""
        completedAt = row["completedAt"]
        archivedAt = row["archivedAt"]
    }
}

// MARK: - Aktiviteetti

extension Connection {
    /// Kirjaa aktiviteettirivin. Kutsutaan kirjoitustransaktion sisältä.
    func logActivity(_ actor: Actor, _ entityType: String, _ entityId: String, _ summary: String) throws {
        try execute(
            "INSERT INTO activity (id, actor, entityType, entityId, summary, createdAt) VALUES (?, ?, ?, ?, ?, ?)",
            [.text(Store.newID()), .text(actor.rawValue), .text(entityType), .text(entityId), .text(summary),
             .text(Store.now())])
    }
}
