import Foundation
import SQLite3

/// SQLiten arvo sidottavaksi tai luettavaksi.
public enum SQLValue: Sendable, Hashable {
    case null
    case int(Int)
    case double(Double)
    case text(String)

    /// Valinnainen teksti: `nil` → NULL.
    public static func text(_ value: String?) -> SQLValue { value.map(SQLValue.text) ?? .null }
    /// Valinnainen kokonaisluku: `nil` → NULL.
    public static func int(_ value: Int?) -> SQLValue { value.map(SQLValue.int) ?? .null }
    public static func bool(_ value: Bool) -> SQLValue { .int(value ? 1 : 0) }
}

extension SQLValue: ExpressibleByStringLiteral, ExpressibleByIntegerLiteral, ExpressibleByNilLiteral {
    public init(stringLiteral value: String) { self = .text(value) }
    public init(integerLiteral value: Int) { self = .int(value) }
    public init(nilLiteral: ()) { self = .null }
}

/// SQLite-virhe, jossa on SQLiten oma viesti ja koodi.
public struct SQLiteError: Error, CustomStringConvertible, Sendable {
    public let code: Int32
    public let message: String
    public var description: String { "SQLite-virhe \(code): \(message)" }
}

/// Yksi tulosrivi. Sarakkeisiin viitataan nimellä.
public struct Row: Sendable {
    public let values: [String: SQLValue]

    public subscript(_ column: String) -> SQLValue? { values[column] }

    public subscript(_ column: String) -> String? {
        switch values[column] {
        case .text(let s): s
        case .int(let i): String(i)
        case .double(let d): String(d)
        default: nil
        }
    }

    public subscript(_ column: String) -> Int? {
        switch values[column] {
        case .int(let i): i
        case .double(let d): Int(d)
        case .text(let s): Int(s)
        default: nil
        }
    }

    public subscript(_ column: String) -> Double? {
        switch values[column] {
        case .double(let d): d
        case .int(let i): Double(i)
        case .text(let s): Double(s)
        default: nil
        }
    }

    /// NULL ja puuttuva sarake tulkitaan arvoksi `false`.
    public subscript(_ column: String) -> Bool {
        switch values[column] {
        case .int(let i): i != 0
        case .double(let d): d != 0
        case .text(let s): s == "1" || s.lowercased() == "true"
        default: false
        }
    }
}

private let SQLITE_TRANSIENT = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

/// Ohut kääre yhden SQLite-yhteyden ympärille. Ei säieturvallinen sellaisenaan:
/// `Store` sarjoittaa kaiken käytön.
public final class Connection {
    let handle: OpaquePointer

    init(path: String) throws {
        var db: OpaquePointer?
        let flags = SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE | SQLITE_OPEN_FULLMUTEX
        let rc = sqlite3_open_v2(path, &db, flags, nil)
        guard rc == SQLITE_OK, let db else {
            let message = db.map { String(cString: sqlite3_errmsg($0)) } ?? "couldn’t open the connection"
            if let db { sqlite3_close_v2(db) }
            throw SQLiteError(code: rc, message: message)
        }
        handle = db
    }

    deinit { sqlite3_close_v2(handle) }

    public var lastInsertRowID: Int { Int(sqlite3_last_insert_rowid(handle)) }

    /// Edellisen lauseen muuttamien rivien määrä.
    public var changes: Int { Int(sqlite3_changes(handle)) }

    func setBusyTimeout(_ ms: Int32) { sqlite3_busy_timeout(handle, ms) }

    /// Ajaa yhden lauseen. Parametrien määrä tarkistetaan aina, ja useampi lause heittää
    /// virheen — monilauseisille skripteille (migraatiot) on `executeScript(_:)`.
    public func execute(_ sql: String, _ args: [SQLValue] = []) throws {
        let stmt = try prepare(sql, args)
        defer { sqlite3_finalize(stmt) }
        while true {
            let rc = sqlite3_step(stmt)
            if rc == SQLITE_DONE { return }
            if rc != SQLITE_ROW { throw error(rc) }
        }
    }

    /// Ajaa useita puolipisteellä erotettuja lauseita ilman parametreja (esim. migraatiot).
    public func executeScript(_ sql: String) throws {
        var err: UnsafeMutablePointer<CChar>?
        let rc = sqlite3_exec(handle, sql, nil, nil, &err)
        if rc != SQLITE_OK {
            let message = err.map { String(cString: $0) } ?? lastErrorMessage
            sqlite3_free(err)
            throw SQLiteError(code: rc, message: message)
        }
    }

    /// Onko yhteys autocommit-tilassa eli ei avointa transaktiota.
    public var isAutocommit: Bool { sqlite3_get_autocommit(handle) != 0 }

    /// Ajaa kyselyn ja palauttaa kaikki rivit.
    public func query(_ sql: String, _ args: [SQLValue] = []) throws -> [Row] {
        let stmt = try prepare(sql, args)
        defer { sqlite3_finalize(stmt) }
        let count = sqlite3_column_count(stmt)
        let names = (0..<count).map { String(cString: sqlite3_column_name(stmt, $0)) }
        if Set(names).count != names.count {
            let duplicates = Set(names.filter { name in names.count(where: { $0 == name }) > 1 })
            throw SQLiteError(code: SQLITE_MISUSE,
                              message: "the query has a duplicate column name (\(duplicates.sorted().joined(separator: ", "))): \(sql)")
        }
        var rows: [Row] = []
        while true {
            let rc = sqlite3_step(stmt)
            if rc == SQLITE_DONE { break }
            guard rc == SQLITE_ROW else { throw error(rc) }
            var values: [String: SQLValue] = [:]
            values.reserveCapacity(Int(count))
            for i in 0..<count {
                values[names[Int(i)]] = column(stmt, i)
            }
            rows.append(Row(values: values))
        }
        return rows
    }

    // MARK: - Sisäiset

    private var lastErrorMessage: String { String(cString: sqlite3_errmsg(handle)) }

    private func error(_ rc: Int32) -> SQLiteError { SQLiteError(code: rc, message: lastErrorMessage) }

    private func prepare(_ sql: String, _ args: [SQLValue]) throws -> OpaquePointer {
        var stmt: OpaquePointer?
        var trailing = ""
        let rc = sql.withCString { cSQL in
            var tail: UnsafePointer<CChar>?
            let rc = sqlite3_prepare_v2(handle, cSQL, -1, &stmt, &tail)
            if let tail { trailing = String(cString: tail) }
            return rc
        }
        guard rc == SQLITE_OK else { throw error(rc) }
        guard let stmt else {
            throw SQLiteError(code: SQLITE_MISUSE, message: "empty SQL statement: \(sql)")
        }
        guard trailing.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            sqlite3_finalize(stmt)
            throw SQLiteError(code: SQLITE_MISUSE,
                              message: "multiple statements; use executeScript(_:): \(sql)")
        }
        let expected = Int(sqlite3_bind_parameter_count(stmt))
        guard expected == args.count else {
            sqlite3_finalize(stmt)
            throw SQLiteError(code: SQLITE_RANGE,
                              message: "got \(args.count) parameters, expected \(expected): \(sql)")
        }
        for (offset, value) in args.enumerated() {
            let index = Int32(offset + 1)
            let bindRC: Int32 = switch value {
            case .null: sqlite3_bind_null(stmt, index)
            case .int(let i): sqlite3_bind_int64(stmt, index, Int64(i))
            case .double(let d): sqlite3_bind_double(stmt, index, d)
            case .text(let s): sqlite3_bind_text(stmt, index, s, -1, SQLITE_TRANSIENT)
            }
            if bindRC != SQLITE_OK {
                sqlite3_finalize(stmt)
                throw error(bindRC)
            }
        }
        return stmt
    }

    private func column(_ stmt: OpaquePointer, _ i: Int32) -> SQLValue {
        switch sqlite3_column_type(stmt, i) {
        case SQLITE_INTEGER: .int(Int(sqlite3_column_int64(stmt, i)))
        case SQLITE_FLOAT: .double(sqlite3_column_double(stmt, i))
        case SQLITE_TEXT:
            // sqlite3_column_text voi palauttaa nil (esim. muistin loppuessa).
            if let text = sqlite3_column_text(stmt, i) { .text(String(cString: text)) } else { .null }
        case SQLITE_BLOB:
            // Skeemassa ei ole BLOB-sarakkeita; luetaan varmuuden vuoksi UTF-8-tekstinä.
            if let bytes = sqlite3_column_blob(stmt, i) {
                .text(String(decoding: Data(bytes: bytes, count: Int(sqlite3_column_bytes(stmt, i))), as: UTF8.self))
            } else { .null }
        default: .null
        }
    }
}
