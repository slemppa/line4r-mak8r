import Foundation

/// Mitä tuonnissa tehtiin.
public struct ImportReport: Sendable, Hashable {
    /// `true`, jos mitään ei tuotu: tuonti on jo tehty tai tiedostoa ei ole.
    public var skipped = false
    public var areas = 0
    public var issues = 0
    public var labels = 0
    public var comments = 0
    public var docs = 0
    public var activity = 0

    public init() {}
}

/// Kertaluonteinen tuonti Node-version `data.json`-tiedostosta.
///
/// Vanha `project` tuodaan alueeksi ja issueiden `projectId` muutetaan `areaId`:ksi. Docit liitetään
/// alueeseen, kommentit tuodaan tekijällä `sami` ja lajilla `note`. Id:t säilyvät. Tuonti ajetaan vain,
/// jos `meta.legacyImported` puuttuu; onnistunut tuonti asettaa sen samassa transaktiossa.
/// Alkuperäistä tiedostoa ei muuteta.
public enum LegacyImport {
    static let metaKey = "legacyImported"

    /// Node-version datan oletuspolku: `~/Library/Application Support/Line4r/data.json`.
    /// Vanha nimi säilyy, koska tiedosto on Node-version kirjoittama eikä se ole uuden kannan vieressä.
    public static let defaultLegacyPath: String = {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support")
        return base.appendingPathComponent("Line4r/data.json").path
    }()

    /// Tuodaanko vanha data tähän kantaan: vain oletuskantaan. `PAJA_DB`:llä avatut kehitys- ja
    /// testikannat eivät saa oikeaa dataa.
    public static func appliesTo(databasePath: String, defaultPath: String = Store.defaultPath()) -> Bool {
        URL(fileURLWithPath: databasePath).standardizedFileURL.path
            == URL(fileURLWithPath: defaultPath).standardizedFileURL.path
    }

    public static func run(jsonPath: String, into store: Store) throws -> ImportReport {
        var report = ImportReport()
        if try store.read({ db in try !db.query("SELECT 1 AS x FROM meta WHERE key = ?", [.text(metaKey)]).isEmpty }) {
            report.skipped = true
            return report
        }
        guard FileManager.default.fileExists(atPath: jsonPath) else {
            report.skipped = true
            return report
        }
        let data = try Data(contentsOf: URL(fileURLWithPath: jsonPath))
        guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw StoreError.invalid("data.json is not a JSON object: \(jsonPath)")
        }

        return try store.write { db in
            // Toinen prosessi on voinut tuoda välissä.
            if try !db.query("SELECT 1 AS x FROM meta WHERE key = ?", [.text(metaKey)]).isEmpty {
                report.skipped = true
                return report
            }
            let now = Store.now()

            // Alueet (vanhat projektit). Vanha id → alueen id kannassa.
            var areaIds: [String: String] = [:]
            for (index, p) in objects(root["projects"]).enumerated() {
                guard let oldId = string(p["id"]) else { continue }
                let key = (string(p["key"]) ?? "").trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
                if let existing = try db.query("SELECT id FROM areas WHERE id = ? OR key = ?",
                                               [.text(oldId), .text(key)]).first?["id"] as String? {
                    areaIds[oldId] = existing
                    try db.execute("UPDATE areas SET issueCounter = MAX(issueCounter, ?) WHERE id = ?",
                                   [.int(int(p["issueCounter"]) ?? 0), .text(existing)])
                    continue
                }
                let validKey = try Store.validatedAreaKey(key)
                let name = nonEmpty(string(p["name"])) ?? validKey
                try db.execute("""
                    INSERT INTO areas (id, key, name, color, icon, sortOrder, issueCounter, createdAt, updatedAt)
                    VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)
                    """, [.text(oldId), .text(validKey), .text(name), .text(string(p["color"]) ?? ""),
                          .text(symbolName(forLegacyIcon: string(p["icon"]))), .int(int(p["order"]) ?? index),
                          .int(int(p["issueCounter"]) ?? 0),
                          .text(string(p["createdAt"]) ?? now), .text(string(p["updatedAt"]) ?? now)])
                areaIds[oldId] = oldId
                report.areas += 1
            }

            // Labelit. Saman niminen olemassa oleva label otetaan käyttöön.
            var labelIds: [String: String] = [:]
            for l in objects(root["labels"]) {
                guard let oldId = string(l["id"]), let name = nonEmpty(string(l["name"])) else { continue }
                if let existing = try db.query("SELECT id FROM labels WHERE id = ? OR name = ?",
                                               [.text(oldId), .text(name)]).first?["id"] as String? {
                    labelIds[oldId] = existing
                    continue
                }
                try db.execute("INSERT INTO labels (id, name, color, createdAt) VALUES (?, ?, ?, ?)",
                               [.text(oldId), .text(name), .text(string(l["color"]) ?? ""),
                                .text(string(l["createdAt"]) ?? now)])
                labelIds[oldId] = oldId
                report.labels += 1
            }

            // Issuet. parentId asetetaan vasta, kun kaikki issuet ovat kannassa.
            var importedIssues: Set<String> = []
            var parents: [(child: String, parent: String)] = []
            for (index, i) in objects(root["issues"]).enumerated() {
                guard let id = string(i["id"]), let oldArea = string(i["projectId"] ?? i["areaId"]),
                      let areaId = areaIds[oldArea]
                else { continue }
                if try !db.query("SELECT 1 AS x FROM issues WHERE id = ?", [.text(id)]).isEmpty { continue }
                var number = int(i["number"]) ?? 0
                let taken = try number <= 0 || !db.query("SELECT 1 AS x FROM issues WHERE areaId = ? AND number = ?",
                                                         [.text(areaId), .int(number)]).isEmpty
                if taken {
                    number = try db.query("UPDATE areas SET issueCounter = issueCounter + 1 WHERE id = ? RETURNING issueCounter AS n",
                                          [.text(areaId)]).first?["n"] ?? 1
                } else {
                    try db.execute("UPDATE areas SET issueCounter = MAX(issueCounter, ?) WHERE id = ?",
                                   [.int(number), .text(areaId)])
                }
                let status = issueStatus(string(i["status"]))
                let priority = Priority(rawValue: int(i["priority"]) ?? 0) ?? .none
                let createdAt = string(i["createdAt"]) ?? now
                let completedAt = string(i["completedAt"]) ?? (status == .done ? string(i["updatedAt"]) ?? now : nil)
                try db.execute("""
                    INSERT INTO issues (id, areaId, number, title, description, status, priority, dueDate,
                                        sortOrder, createdAt, updatedAt, completedAt)
                    VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                    """, [.text(id), .text(areaId), .int(number), .text(nonEmpty(string(i["title"])) ?? "(untitled)"),
                          .text(string(i["description"]) ?? ""), .text(status.rawValue), .int(priority.rawValue),
                          .text(string(i["dueDate"])), .int(int(i["order"]) ?? index), .text(createdAt),
                          .text(string(i["updatedAt"]) ?? createdAt), .text(completedAt)])
                for oldLabel in (i["labelIds"] as? [Any] ?? []).compactMap(string) {
                    guard let labelId = labelIds[oldLabel] else { continue }
                    try db.execute("INSERT OR IGNORE INTO issue_labels (issueId, labelId) VALUES (?, ?)",
                                   [.text(id), .text(labelId)])
                }
                if let parent = string(i["parentId"]) { parents.append((id, parent)) }
                importedIssues.insert(id)
                report.issues += 1
            }
            for (child, parent) in parents {
                try db.execute("UPDATE issues SET parentId = ? WHERE id = ? AND EXISTS (SELECT 1 FROM issues WHERE id = ?)",
                               [.text(parent), .text(child), .text(parent)])
            }

            // Kommentit: tekijä sami, laji note. Orvot (issue puuttuu) ohitetaan.
            for c in objects(root["comments"]) {
                guard let id = string(c["id"]), let issueId = string(c["issueId"]),
                      let body = nonEmpty(string(c["body"])),
                      try !db.query("SELECT 1 AS x FROM issues WHERE id = ?", [.text(issueId)]).isEmpty,
                      try db.query("SELECT 1 AS x FROM comments WHERE id = ?", [.text(id)]).isEmpty
                else { continue }
                let createdAt = string(c["createdAt"]) ?? now
                try db.execute("""
                    INSERT INTO comments (id, issueId, body, kind, author, createdAt, updatedAt)
                    VALUES (?, ?, ?, 'note', 'sami', ?, ?)
                    """, [.text(id), .text(issueId), .text(body), .text(createdAt),
                          .text(string(c["updatedAt"]) ?? createdAt)])
                report.comments += 1
            }

            // Docit liitetään alueeseen.
            for d in objects(root["docs"]) {
                guard let id = string(d["id"]),
                      try db.query("SELECT 1 AS x FROM docs WHERE id = ?", [.text(id)]).isEmpty
                else { continue }
                let areaId = string(d["projectId"] ?? d["areaId"]).flatMap { areaIds[$0] }
                let createdAt = string(d["createdAt"]) ?? now
                try db.execute("""
                    INSERT INTO docs (id, areaId, title, body, createdAt, updatedAt) VALUES (?, ?, ?, ?, ?, ?)
                    """, [.text(id), .text(areaId), .text(string(d["title"]) ?? ""), .text(string(d["body"]) ?? ""),
                          .text(createdAt), .text(string(d["updatedAt"]) ?? createdAt)])
                report.docs += 1
            }

            // Aktiviteetti: vanhassa datassa ei ole tekijää, joten sami. readAt asetetaan,
            // jotta vanha historia ei ilmesty Inboxiin lukemattomana.
            for a in objects(root["activity"]) {
                guard let id = string(a["id"]), let issueId = string(a["issueId"]),
                      importedIssues.contains(issueId),
                      try db.query("SELECT 1 AS x FROM activity WHERE id = ?", [.text(id)]).isEmpty
                else { continue }
                let createdAt = string(a["createdAt"]) ?? now
                try db.execute("""
                    INSERT INTO activity (id, actor, entityType, entityId, summary, createdAt, readAt)
                    VALUES (?, 'sami', 'issue', ?, ?, ?, ?)
                    """, [.text(id), .text(issueId), .text(nonEmpty(string(a["text"])) ?? "change"),
                          .text(createdAt), .text(now)])
                report.activity += 1
            }

            try db.execute("INSERT INTO meta (key, value) VALUES (?, ?)", [.text(metaKey), .text(now)])
            return report
        }
    }

    // MARK: - Ikonit

    static let fallbackSymbol = "square.grid.2x2"

    /// Vanhan version emoji-ikonit vastaavina SF Symbol -niminä.
    private static let emojiSymbols: [String: String] = [
        "🧠": "brain.head.profile",
        "🧭": "map",
        "🦔": "pawprint",
        "▶": "play.rectangle",
    ]

    /// Muuntaa vanhan ikonin SF Symbol -nimeksi. Paja ei käytä emojeja: tunnetut emojit
    /// muunnetaan, muut ei-ASCII-ikonit ja tyhjä korvataan oletussymbolilla, ASCII-nimi säilyy.
    static func symbolName(forLegacyIcon raw: String?) -> String {
        let icon = (raw ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        // Variaatiovalitsin (U+FE0F) erottaa emojiesityksen, esim. "▶️" → "▶".
        let base = String(String.UnicodeScalarView(icon.unicodeScalars.filter { $0.value != 0xFE0F }))
        if let symbol = emojiSymbols[base] { return symbol }
        if !icon.isEmpty, icon.unicodeScalars.allSatisfy(\.isASCII) { return icon }
        return fallbackSymbol
    }

    // MARK: - Väljä lukeminen

    private static func objects(_ value: Any?) -> [[String: Any]] {
        (value as? [Any] ?? []).compactMap { $0 as? [String: Any] }
    }

    private static func string(_ value: Any?) -> String? {
        switch value {
        case let s as String: s
        case let n as NSNumber: n.stringValue
        default: nil
        }
    }

    private static func int(_ value: Any?) -> Int? {
        switch value {
        case let n as NSNumber: n.intValue
        case let s as String: Int(s)
        default: nil
        }
    }

    private static func nonEmpty(_ value: String?) -> String? {
        guard let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty else { return nil }
        return trimmed
    }

    /// Node-version tilat (`in_progress`, `in_review`) ja uudet nimet; tuntematon → backlog.
    private static func issueStatus(_ raw: String?) -> IssueStatus {
        switch raw {
        case "in_progress": .inProgress
        case "in_review": .inReview
        case let raw?: IssueStatus(rawValue: raw) ?? .backlog
        case nil: .backlog
        }
    }
}
