import Foundation

// MARK: - Mallit

public enum CommentKind: String, Sendable, Hashable, CaseIterable, Codable {
    /// Tavallinen kommentti.
    case note
    /// Tehty päätös.
    case decision
    /// Session yhteenveto: mitä tehtiin.
    case progress

    public var title: String {
        switch self {
        case .note: "Kommentti"
        case .decision: "Päätös"
        case .progress: "Edistyminen"
        }
    }
}

public struct Comment: Identifiable, Hashable, Sendable {
    public var id: String
    public var issueId: String?
    public var projectId: String?
    public var body: String
    public var kind: CommentKind
    public var author: Actor
    public var createdAt: String
    public var updatedAt: String
    public var archivedAt: String?
}

public struct Label: Identifiable, Hashable, Sendable {
    public var id: String
    public var name: String
    public var color: String
    public var createdAt: String
}

public struct Cycle: Identifiable, Hashable, Sendable {
    public var id: String
    public var name: String
    /// `YYYY-MM-DD`, mukaan lukien.
    public var startsOn: String
    /// `YYYY-MM-DD`, mukaan lukien.
    public var endsOn: String
    public var createdAt: String
}

public struct Doc: Identifiable, Hashable, Sendable {
    public var id: String
    public var areaId: String?
    public var projectId: String?
    public var title: String
    public var body: String
    public var createdAt: String
    public var updatedAt: String
    public var archivedAt: String?
}

extension Comment {
    init(row: Row) {
        id = row["id"] ?? ""
        issueId = row["issueId"]
        projectId = row["projectId"]
        body = row["body"] ?? ""
        kind = (row["kind"] as String?).flatMap(CommentKind.init(rawValue:)) ?? .note
        author = (row["author"] as String?).flatMap(Actor.init(rawValue:)) ?? .sami
        createdAt = row["createdAt"] ?? ""
        updatedAt = row["updatedAt"] ?? ""
        archivedAt = row["archivedAt"]
    }
}

extension Label {
    init(row: Row) {
        id = row["id"] ?? ""
        name = row["name"] ?? ""
        color = row["color"] ?? ""
        createdAt = row["createdAt"] ?? ""
    }
}

extension Cycle {
    init(row: Row) {
        id = row["id"] ?? ""
        name = row["name"] ?? ""
        startsOn = row["startsOn"] ?? ""
        endsOn = row["endsOn"] ?? ""
        createdAt = row["createdAt"] ?? ""
    }
}

extension Doc {
    init(row: Row) {
        id = row["id"] ?? ""
        areaId = row["areaId"]
        projectId = row["projectId"]
        title = row["title"] ?? ""
        body = row["body"] ?? ""
        createdAt = row["createdAt"] ?? ""
        updatedAt = row["updatedAt"] ?? ""
        archivedAt = row["archivedAt"]
    }
}

// MARK: - Kommentit

extension Store {
    /// Lisää kommentin issueen tai projektiin. Täsmälleen toinen id:istä on annettava.
    @discardableResult
    public func addComment(issueId: String?, projectId: String?, body: String, kind: CommentKind = .note,
                           by actor: Actor) throws -> Comment {
        guard (issueId == nil) != (projectId == nil) else {
            throw StoreError.invalid("Kommentti liitetään joko issueen tai projektiin, ei molempiin eikä kumpaankaan")
        }
        let body = try Store.nonEmpty(body, "Kommentti")
        return try write { db in
            let target: String
            if let issueId {
                let issue = try Store.fetchIssue(db, id: issueId)
                guard issue.archivedAt == nil else {
                    throw StoreError.invalid("Issue \(issue.identifier) on arkistoitu, eikä sitä voi kommentoida")
                }
                target = issue.identifier
            } else {
                target = "projektia " + (try Store.fetchProject(db, id: projectId!).name)
            }
            let id = Store.newID(), now = Store.now()
            try db.execute("""
                INSERT INTO comments (id, issueId, projectId, body, kind, author, createdAt, updatedAt)
                VALUES (?, ?, ?, ?, ?, ?, ?, ?)
                """, [.text(id), .text(issueId), .text(projectId), .text(body), .text(kind.rawValue),
                      .text(actor.rawValue), .text(now), .text(now)])
            let label = kind == .note ? "" : " (\(kind.title.lowercased()))"
            try db.logActivity(actor, "comment", id, "kommentoi \(target)\(label): \(Store.snippet(body))")
            return try Store.fetchComment(db, id: id)
        }
    }

    /// Issuen arkistoimattomat kommentit vanhimmasta uusimpaan, valinnaisesti lajin mukaan.
    public func comments(issueId: String, kind: CommentKind? = nil) throws -> [Comment] {
        try comments(column: "issueId", id: issueId, kind: kind)
    }

    /// Projektin arkistoimattomat kommentit vanhimmasta uusimpaan, valinnaisesti lajin mukaan.
    public func comments(projectId: String, kind: CommentKind? = nil) throws -> [Comment] {
        try comments(column: "projectId", id: projectId, kind: kind)
    }

    private func comments(column: String, id: String, kind: CommentKind?) throws -> [Comment] {
        var sql = "SELECT * FROM comments WHERE \(column) = ? AND archivedAt IS NULL"
        var args: [SQLValue] = [.text(id)]
        if let kind { sql += " AND kind = ?"; args.append(.text(kind.rawValue)) }
        sql += " ORDER BY createdAt, rowid"
        return try read { db in try db.query(sql, args).map(Comment.init(row:)) }
    }

    static func fetchComment(_ db: Connection, id: String) throws -> Comment {
        guard let row = try db.query("SELECT * FROM comments WHERE id = ?", [.text(id)]).first else {
            throw StoreError.notFound("Kommenttia \(id) ei löydy")
        }
        return Comment(row: row)
    }

    /// Aktiviteettiin menevä lyhennelmä: ensimmäinen rivi, enintään 80 merkkiä.
    static func snippet(_ text: String, limit: Int = 80) -> String {
        let firstLine = text.split(separator: "\n", omittingEmptySubsequences: true).first.map(String.init) ?? ""
        return firstLine.count > limit ? String(firstLine.prefix(limit - 1)) + "…" : firstLine
    }
}

// MARK: - Labelit

extension Store {
    /// Luo labelin. Nimi on uniikki kirjainkoosta välittämättä.
    @discardableResult
    public func createLabel(name: String, color: String = "", by actor: Actor = .sami) throws -> Label {
        let name = try Store.nonEmpty(name, "Labelin nimi")
        return try write { db in
            if let existing: String = try db.query("SELECT name FROM labels WHERE name = ? COLLATE NOCASE",
                                                   [.text(name)]).first?["name"] {
                throw StoreError.invalid("Label \(existing) on jo olemassa")
            }
            let id = Store.newID()
            try db.execute("INSERT INTO labels (id, name, color, createdAt) VALUES (?, ?, ?, ?)",
                           [.text(id), .text(name), .text(color), .text(Store.now())])
            try db.logActivity(actor, "label", id, "loi labelin \(name)")
            return try Store.fetchLabel(db, id: id)
        }
    }

    /// Kaikki labelit nimen mukaan.
    public func labels() throws -> [Label] {
        try read { db in
            try db.query("SELECT * FROM labels ORDER BY name COLLATE NOCASE").map(Label.init(row:))
        }
    }

    static func fetchLabel(_ db: Connection, id: String) throws -> Label {
        guard let row = try db.query("SELECT * FROM labels WHERE id = ?", [.text(id)]).first else {
            throw StoreError.notFound("Labelia \(id) ei löydy")
        }
        return Label(row: row)
    }
}

// MARK: - Cyclet

extension Store {
    /// Luo cyclen. Päivät muodossa `YYYY-MM-DD`, molemmat mukaan lukien.
    @discardableResult
    public func createCycle(name: String, startsOn: String, endsOn: String, by actor: Actor = .sami) throws -> Cycle {
        let name = try Store.nonEmpty(name, "Cyclen nimi")
        let start = try Store.validatedDay(startsOn, "Alkupäivä")
        let end = try Store.validatedDay(endsOn, "Loppupäivä")
        guard start <= end else {
            throw StoreError.invalid("Cyclen loppupäivä \(end) on ennen alkupäivää \(start)")
        }
        return try write { db in
            let id = Store.newID()
            try db.execute("INSERT INTO cycles (id, name, startsOn, endsOn, createdAt) VALUES (?, ?, ?, ?, ?)",
                           [.text(id), .text(name), .text(start), .text(end), .text(Store.now())])
            try db.logActivity(actor, "cycle", id, "loi cyclen \(name) (\(start) – \(end))")
            guard let row = try db.query("SELECT * FROM cycles WHERE id = ?", [.text(id)]).first else {
                throw StoreError.notFound("Cycleä \(id) ei löydy")
            }
            return Cycle(row: row)
        }
    }

    /// Kaikki cyclet alkupäivän mukaan.
    public func cycles() throws -> [Cycle] {
        try read { db in
            try db.query("SELECT * FROM cycles ORDER BY startsOn, createdAt").map(Cycle.init(row:))
        }
    }

    /// Cycle, jonka aikaväliin `today` (paikallinen päivä) osuu. Päällekkäisistä aikaisimmin alkanut.
    public func currentCycle(today: Date = Date()) throws -> Cycle? {
        let day = Store.dayString(today)
        return try read { db in
            try db.query("SELECT * FROM cycles WHERE startsOn <= ? AND endsOn >= ? ORDER BY startsOn LIMIT 1",
                         [.text(day), .text(day)]).first.map(Cycle.init(row:))
        }
    }

    /// Päivä `YYYY-MM-DD`-muodossa paikallisessa aikavyöhykkeessä.
    static func dayString(_ date: Date, calendar: Calendar = .current) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }

    static func validatedDay(_ raw: String, _ what: String) throws -> String {
        let day = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let invalid = StoreError.invalid("\(what) pitää antaa muodossa VVVV-KK-PP: \(raw)")
        guard let match = day.wholeMatch(of: /(\d{4})-(\d{2})-(\d{2})/),
              let y = Int(match.1), let m = Int(match.2), let d = Int(match.3) else { throw invalid }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        let components = DateComponents(year: y, month: m, day: d)
        guard components.isValidDate(in: calendar) else { throw invalid }
        return day
    }
}

// MARK: - Dokumentit

extension Store {
    /// Luo (`id == nil`) tai päivittää dokumentin. Uusi dokumentti tarvitsee alueen tai projektin;
    /// pelkällä projektilla alue täydennetään projektista. Päivityksessä `nil`-vanhemmat säilyvät;
    /// pelkkä `areaId` säilyttää projektin, jos alue ei muutu, ja muuten irrottaa dokumentin projektista.
    @discardableResult
    public func saveDoc(id: String?, areaId: String?, projectId: String?, title: String, body: String,
                        by actor: Actor) throws -> Doc {
        let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        return try write { db in
            let now = Store.now()
            var areaId = areaId
            if let projectId {
                let project = try Store.fetchProject(db, id: projectId)
                if let areaId, areaId != project.areaId {
                    throw StoreError.invalid("Projekti \(project.name) kuuluu eri alueeseen kuin dokumentti")
                }
                areaId = project.areaId
            } else if let areaId {
                _ = try Store.fetchArea(db, id: areaId)
            }

            if let id {
                var doc = try Store.fetchDoc(db, id: id)
                if projectId != nil {
                    doc.areaId = areaId
                    doc.projectId = projectId
                } else if let areaId, areaId != doc.areaId {
                    doc.areaId = areaId
                    doc.projectId = nil
                }
                doc.title = title
                doc.body = body
                doc.updatedAt = now
                try db.execute("UPDATE docs SET areaId = ?, projectId = ?, title = ?, body = ?, updatedAt = ? WHERE id = ?",
                               [.text(doc.areaId), .text(doc.projectId), .text(title), .text(body), .text(now),
                                .text(id)])
                try db.logActivity(actor, "doc", id, "päivitti dokumentin \(Store.docTitle(title))")
                return doc
            }

            guard areaId != nil else {
                throw StoreError.invalid("Dokumentti tarvitsee alueen tai projektin")
            }
            let newID = Store.newID()
            try db.execute("""
                INSERT INTO docs (id, areaId, projectId, title, body, createdAt, updatedAt)
                VALUES (?, ?, ?, ?, ?, ?, ?)
                """, [.text(newID), .text(areaId), .text(projectId), .text(title), .text(body), .text(now), .text(now)])
            try db.logActivity(actor, "doc", newID, "loi dokumentin \(Store.docTitle(title))")
            return try Store.fetchDoc(db, id: newID)
        }
    }

    /// Arkistoimattomat dokumentit, uusin muutos ensin. Alueen haku sisältää myös
    /// alueen projektien dokumentit; molemmat `nil` = kaikki.
    public func docs(areaId: String? = nil, projectId: String? = nil) throws -> [Doc] {
        var sql = "SELECT * FROM docs WHERE archivedAt IS NULL"
        var args: [SQLValue] = []
        if let areaId { sql += " AND areaId = ?"; args.append(.text(areaId)) }
        if let projectId { sql += " AND projectId = ?"; args.append(.text(projectId)) }
        sql += " ORDER BY updatedAt DESC, rowid DESC"
        return try read { db in try db.query(sql, args).map(Doc.init(row:)) }
    }

    public func doc(id: String) throws -> Doc {
        try read { db in try Store.fetchDoc(db, id: id) }
    }

    static func fetchDoc(_ db: Connection, id: String) throws -> Doc {
        guard let row = try db.query("SELECT * FROM docs WHERE id = ?", [.text(id)]).first else {
            throw StoreError.notFound("Dokumenttia \(id) ei löydy")
        }
        return Doc(row: row)
    }

    private static func docTitle(_ title: String) -> String { title.isEmpty ? "(nimetön)" : title }
}
