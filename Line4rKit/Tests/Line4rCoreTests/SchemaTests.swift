import Foundation
import Testing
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
}
