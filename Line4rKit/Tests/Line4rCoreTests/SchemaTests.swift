import Foundation
import Testing
import notify
import Synchronization
@testable import Line4rCore

func tempDBPath(_ name: String = #function) -> String {
    let dir = FileManager.default.temporaryDirectory
        .appendingPathComponent("line4r-tests-\(UUID().uuidString)", isDirectory: true)
    return dir.appendingPathComponent("line4r.sqlite").path
}

@Suite struct SchemaTests {
    @Test func opensFreshDatabaseAndCreatesTables() throws {
        let store = try Store(path: tempDBPath())
        let names = try store.read { db in
            try db.query("SELECT name FROM sqlite_master WHERE type = 'table'", [])
                .compactMap { $0["name"] as String? }
        }
        for table in ["areas", "projects", "issues", "issue_labels", "labels",
                      "comments", "cycles", "docs", "activity", "meta"] {
            #expect(names.contains(table), "taulu \(table) puuttuu")
        }
    }

    @Test func usesWALMode() throws {
        let store = try Store(path: tempDBPath())
        let mode = try store.read { db in
            try db.query("PRAGMA journal_mode", []).first?["journal_mode"] as String?
        }
        #expect(mode == "wal")
    }

    @Test func migrationIsIdempotent() throws {
        let path = tempDBPath()
        _ = try Store(path: path)
        let store = try Store(path: path)
        let version = try store.read { db in
            try db.query("PRAGMA user_version", []).first?["user_version"] as Int?
        }
        #expect(version == 1)
    }

    @Test func concurrentWritersWait() async throws {
        let path = tempDBPath()
        let a = try Store(path: path)
        let b = try Store(path: path)
        try a.write { db in try db.execute("CREATE TABLE t (n INTEGER, who TEXT)") }

        func hammer(_ store: Store, _ who: String) -> Task<Void, Error> {
            Task.detached {
                for i in 0..<100 {
                    try store.write { db in
                        try db.execute("INSERT INTO t (n, who) VALUES (?, ?)", [.int(i), .text(who)])
                    }
                }
            }
        }
        let ta = hammer(a, "a")
        let tb = hammer(b, "b")
        try await ta.value
        try await tb.value

        let count = try a.read { db in
            try db.query("SELECT COUNT(*) AS c FROM t", []).first?["c"] as Int?
        }
        #expect(count == 200)
    }

    // MARK: - Sisäkkäiset transaktiot

    private func storeWithTable() throws -> Store {
        let store = try Store(path: tempDBPath())
        try store.write { db in try db.execute("CREATE TABLE t (n INTEGER)") }
        return store
    }

    private func values(_ store: Store) throws -> [Int] {
        try store.read { db in
            try db.query("SELECT n FROM t ORDER BY n", []).compactMap { $0["n"] as Int? }
        }
    }

    @Test func nestedReadInsideWriteWorks() throws {
        let store = try storeWithTable()
        let seen = try store.write { db in
            try db.execute("INSERT INTO t (n) VALUES (?)", [1])
            let inner = try store.read { db in
                try db.query("SELECT COUNT(*) AS c FROM t", []).first?["c"] as Int?
            }
            let innerRead = try store.read { _ in try store.read { db in
                try db.query("SELECT COUNT(*) AS c FROM t", []).first?["c"] as Int?
            } }
            return [inner, innerRead]
        }
        #expect(seen == [1, 1])
        #expect(try values(store) == [1])
    }

    @Test func nestedWriteRollsBackOnlyInner() throws {
        struct Boom: Error {}
        let store = try storeWithTable()
        try store.write { db in
            try db.execute("INSERT INTO t (n) VALUES (?)", [1])
            #expect(throws: Boom.self) {
                try store.write { db in
                    try db.execute("INSERT INTO t (n) VALUES (?)", [2])
                    throw Boom()
                }
            }
            try store.write { db in try db.execute("INSERT INTO t (n) VALUES (?)", [3]) }
        }
        #expect(try values(store) == [1, 3])
    }

    @Test func writeInsideReadThrows() throws {
        let store = try storeWithTable()
        #expect(throws: StoreError.self) {
            try store.read { _ in
                try store.write { db in try db.execute("INSERT INTO t (n) VALUES (?)", [1]) }
            }
        }
        #expect(try values(store) == [])
        // Store on edelleen käyttökelpoinen.
        try store.write { db in try db.execute("INSERT INTO t (n) VALUES (?)", [2]) }
        #expect(try values(store) == [2])
    }

    @Test func notifyOnlyAfterOuterCommit() async throws {
        let name = "com.line4r.test.\(UUID().uuidString)"
        let store = try Store(path: tempDBPath(), notificationName: name)
        let counter = Mutex(0)
        let queue = DispatchQueue(label: "notify-test")
        var token: Int32 = 0
        let status = notify_register_dispatch(name, &token, queue) { _ in
            counter.withLock { $0 += 1 }
        }
        #expect(status == NOTIFY_STATUS_OK)
        defer { notify_cancel(token) }

        try store.write { db in
            try db.execute("CREATE TABLE t (n INTEGER)")
            try store.write { db in try db.execute("INSERT INTO t (n) VALUES (1)") }
            try store.write { db in try db.execute("INSERT INTO t (n) VALUES (2)") }
        }
        _ = try store.read { db in try db.query("SELECT * FROM t", []) }

        // Toimitus on asynkroninen: odota ensimmäistä ja vielä hetki mahdollisia ylimääräisiä.
        for _ in 0..<100 where counter.withLock({ $0 }) == 0 {
            try await Task.sleep(for: .milliseconds(10))
        }
        try await Task.sleep(for: .milliseconds(200))
        #expect(counter.withLock { $0 } == 1, "vain uloin commit postaa, read ei postaa")
    }

    // MARK: - Connection

    @Test func executeWithMissingParameterThrows() throws {
        let store = try storeWithTable()
        #expect(throws: SQLiteError.self) {
            try store.write { db in try db.execute("INSERT INTO t (n) VALUES (?)") }
        }
        #expect(try values(store) == [])
    }

    @Test func executeRejectsMultipleStatements() throws {
        let store = try storeWithTable()
        #expect(throws: SQLiteError.self) {
            try store.write { db in
                try db.execute("INSERT INTO t (n) VALUES (1); INSERT INTO t (n) VALUES (2)")
            }
        }
        #expect(try values(store) == [])
    }

    @Test func executeScriptRunsMultipleStatements() throws {
        let store = try storeWithTable()
        try store.write { db in
            try db.executeScript("INSERT INTO t (n) VALUES (1); INSERT INTO t (n) VALUES (2);")
        }
        #expect(try values(store) == [1, 2])
    }

    @Test func duplicateColumnNamesThrow() throws {
        let store = try storeWithTable()
        #expect(throws: SQLiteError.self) {
            try store.read { db in try db.query("SELECT 1 AS a, 2 AS a", []) }
        }
    }
}
