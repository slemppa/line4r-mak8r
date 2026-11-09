import Foundation
import Testing
@testable import Line4rCore

@Suite struct AreasTests {
    @Test func areaKeyIsUppercasedAndUnique() throws {
        let store = try Store(path: tempDBPath())
        let area = try store.createArea(name: "Sisu the Hedgehog", key: "sisu", color: "#f80", icon: "🦔", by: .sami)
        #expect(area.key == "SISU")
        #expect(try store.areas().map(\.key) == ["SISU"])
        #expect {
            _ = try store.createArea(name: "Toinen", key: "SISU", color: "", icon: "", by: .sami)
        } throws: { error in
            guard case StoreError.invalid = error else { return false }
            return true
        }
    }

    @Test func invalidKeyIsRejected() throws {
        let store = try Store(path: tempDBPath())
        #expect(throws: StoreError.self) {
            _ = try store.createArea(name: "X", key: "a", color: "", icon: "", by: .sami)
        }
        #expect(throws: StoreError.self) {
            _ = try store.createArea(name: "X", key: "LIIANPITKA", color: "", icon: "", by: .sami)
        }
    }

    @Test func updateAreaChangesFieldsAndLogsActivity() throws {
        let store = try Store(path: tempDBPath())
        let area = try store.createArea(name: "Ihmi", key: "IHM", color: "", icon: "", by: .sami)
        try store.updateArea(area.id, name: "Ihmi app", key: nil, color: "#00f", icon: nil, by: .claude)
        let updated = try #require(try store.areas().first)
        #expect(updated.name == "Ihmi app")
        #expect(updated.color == "#00f")
        #expect(updated.key == "IHM")
        let rows = try store.read { db in
            try db.query("SELECT actor, summary FROM activity WHERE entityId = ? ORDER BY createdAt", [.text(area.id)])
        }
        #expect(rows.count == 2)
        #expect(rows.last?["actor"] as String? == "claude")
    }
}
