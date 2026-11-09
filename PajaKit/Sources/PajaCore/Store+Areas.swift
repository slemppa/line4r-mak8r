import Foundation

extension Store {
    /// Luo alueen. Avain muutetaan isoiksi kirjaimiksi; 2–5 merkkiä, alkaa kirjaimella.
    @discardableResult
    public func createArea(name: String, key: String, color: String = "", icon: String = "",
                           by actor: Actor) throws -> Area {
        let key = try Store.validatedAreaKey(key)
        let name = try Store.nonEmpty(name, "Alueen nimi")
        return try write { db in
            try Store.ensureKeyFree(db, key, except: nil)
            let id = Store.newID(), now = Store.now()
            let order: Int = try db.query("SELECT COALESCE(MAX(sortOrder), -1) + 1 AS n FROM areas").first?["n"] ?? 0
            try db.execute("""
                INSERT INTO areas (id, key, name, color, icon, sortOrder, issueCounter, createdAt, updatedAt)
                VALUES (?, ?, ?, ?, ?, ?, 0, ?, ?)
                """, [.text(id), .text(key), .text(name), .text(color), .text(icon), .int(order), .text(now), .text(now)])
            try db.logActivity(actor, "area", id, "loi alueen \(key): \(name)")
            return try Store.fetchArea(db, id: id)
        }
    }

    /// Päivittää annetut kentät (`nil` = ei muutosta).
    @discardableResult
    public func updateArea(_ id: String, name: String? = nil, key: String? = nil, color: String? = nil,
                           icon: String? = nil, by actor: Actor) throws -> Area {
        let newKey = try key.map(Store.validatedAreaKey)
        let newName = try name.map { try Store.nonEmpty($0, "Alueen nimi") }
        return try write { db in
            var area = try Store.fetchArea(db, id: id)
            var changes: [String] = []
            if let newKey, newKey != area.key {
                try Store.ensureKeyFree(db, newKey, except: id)
                changes.append("tunnus: \(area.key) → \(newKey)")
                area.key = newKey
            }
            if let newName, newName != area.name {
                changes.append("nimi: \(area.name) → \(newName)")
                area.name = newName
            }
            if let color, color != area.color { changes.append("väri"); area.color = color }
            if let icon, icon != area.icon { changes.append("ikoni: \(icon)"); area.icon = icon }
            guard !changes.isEmpty else { return area }
            area.updatedAt = Store.now()
            try db.execute("UPDATE areas SET key = ?, name = ?, color = ?, icon = ?, updatedAt = ? WHERE id = ?",
                           [.text(area.key), .text(area.name), .text(area.color), .text(area.icon),
                            .text(area.updatedAt), .text(id)])
            try db.logActivity(actor, "area", id, changes.joined(separator: ", "))
            return area
        }
    }

    /// Arkistoimattomat alueet järjestyksessä.
    public func areas() throws -> [Area] {
        try read { db in
            try db.query("SELECT * FROM areas WHERE archivedAt IS NULL ORDER BY sortOrder, createdAt").map(Area.init(row:))
        }
    }

    /// Alue id:n perusteella (myös arkistoitu).
    public func area(id: String) throws -> Area {
        try read { db in try Store.fetchArea(db, id: id) }
    }

    /// Alue avaimen perusteella, kirjainkoosta välittämättä.
    public func area(key: String) throws -> Area {
        try read { db in
            guard let row = try db.query("SELECT * FROM areas WHERE key = ?", [.text(key.uppercased())]).first else {
                throw StoreError.notFound("Aluetta \(key.uppercased()) ei löydy")
            }
            return Area(row: row)
        }
    }

    // MARK: - Sisäiset

    static func fetchArea(_ db: Connection, id: String) throws -> Area {
        guard let row = try db.query("SELECT * FROM areas WHERE id = ?", [.text(id)]).first else {
            throw StoreError.notFound("Aluetta \(id) ei löydy")
        }
        return Area(row: row)
    }

    static func validatedAreaKey(_ raw: String) throws -> String {
        let key = raw.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        guard key.wholeMatch(of: /[A-Z][A-Z0-9]{1,4}/) != nil else {
            throw StoreError.invalid("Alueen tunnuksen pitää olla 2–5 merkkiä (A–Z, 0–9) ja alkaa kirjaimella: \(raw)")
        }
        return key
    }

    static func ensureKeyFree(_ db: Connection, _ key: String, except id: String?) throws {
        let rows = try db.query("SELECT id FROM areas WHERE key = ?", [.text(key)])
        if rows.contains(where: { ($0["id"] as String?) != id }) {
            throw StoreError.invalid("Alue tunnuksella \(key) on jo olemassa")
        }
    }

    static func nonEmpty(_ value: String, _ what: String) throws -> String {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw StoreError.invalid("\(what) ei voi olla tyhjä") }
        return trimmed
    }
}
