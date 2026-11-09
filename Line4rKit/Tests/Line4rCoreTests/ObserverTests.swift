import Foundation
import Testing
@testable import Line4rCore

/// Laskee `onChange`-kutsut säieturvallisesti.
private final class Counter: @unchecked Sendable {
    private let lock = NSLock()
    private var value = 0
    func increment() { lock.withLock { value += 1 } }
    var count: Int { lock.withLock { value } }
}

/// Odottaa enintään `timeout` sekuntia, että `condition` toteutuu.
private func waitUntil(timeout: Double, _ condition: () -> Bool) async throws -> Bool {
    let deadline = Date().addingTimeInterval(timeout)
    while Date() < deadline {
        if condition() { return true }
        try await Task.sleep(for: .milliseconds(20))
    }
    return condition()
}

private func uniqueNotificationName() -> String { "com.line4r.test.\(UUID().uuidString)" }

@Suite struct ObserverTests {
    @Test func writeFromOtherConnectionTriggersOnChange() async throws {
        let path = tempDBPath()
        let name = uniqueNotificationName()
        let storeA = try Store(path: path, notificationName: name)
        let storeB = try Store(path: path, notificationName: name)
        let counter = Counter()
        let observer = ChangeObserver(store: storeA) { counter.increment() }
        defer { observer.stop() }

        let start = Date()
        _ = try storeB.createArea(name: "Sisu", key: "SISU", by: .claude)
        #expect(try await waitUntil(timeout: 1) { counter.count > 0 })
        #expect(Date().timeIntervalSince(start) < 1)
    }

    @Test func dataVersionPollingCatchesMissedNotification() async throws {
        let path = tempDBPath()
        let storeA = try Store(path: path, notificationName: uniqueNotificationName())
        let storeB = try Store(path: path, notificationName: uniqueNotificationName())
        let counter = Counter()
        // Kuunnellaan nimeä, jota kukaan ei postaa: vain data_version-varapolku voi havaita muutoksen.
        let observer = ChangeObserver(store: storeA, notificationName: uniqueNotificationName(),
                                      pollInterval: 0.2) { counter.increment() }
        defer { observer.stop() }

        _ = try storeB.createArea(name: "Ihmi", key: "IHM", by: .claude)
        #expect(try await waitUntil(timeout: 2) { counter.count > 0 })
    }

    @Test func burstOfWritesIsCoalescedIntoOneCall() async throws {
        let path = tempDBPath()
        let name = uniqueNotificationName()
        let storeA = try Store(path: path, notificationName: name)
        let storeB = try Store(path: path, notificationName: name)
        let counter = Counter()
        let observer = ChangeObserver(store: storeA) { counter.increment() }
        defer { observer.stop() }

        // Yksi uloin write-transaktio: notifikaatio postataan kerran, joten tulos on deterministinen.
        try storeB.write { _ in
            for i in 0..<10 {
                _ = try storeB.createArea(name: "Alue \(i)", key: "A\(i)", by: .claude)
            }
        }
        #expect(try await waitUntil(timeout: 1) { counter.count > 0 })
        try await Task.sleep(for: .milliseconds(400))
        // Kymmenen kirjoitusta kootaan yhteen kutsuun.
        #expect(counter.count == 1)
    }

    @Test func stopEndsCallbacks() async throws {
        let path = tempDBPath()
        let storeA = try Store(path: path, notificationName: uniqueNotificationName())
        let storeB = try Store(path: path, notificationName: uniqueNotificationName())
        let counter = Counter()
        let observer = ChangeObserver(store: storeA, notificationName: uniqueNotificationName(),
                                      pollInterval: 0.1) { counter.increment() }
        observer.stop()

        _ = try storeB.createArea(name: "Sisu", key: "SISU", by: .claude)
        try await Task.sleep(for: .milliseconds(500))
        #expect(counter.count == 0)
    }

    @Test(.timeLimit(.minutes(1))) func stopFromCallbackDoesNotDeadlock() async throws {
        let path = tempDBPath()
        let name = uniqueNotificationName()
        let storeA = try Store(path: path, notificationName: name)
        let storeB = try Store(path: path, notificationName: name)
        let counter = Counter()
        let box = ObserverBox()
        box.observer = ChangeObserver(store: storeA) {
            box.observer?.stop()
            counter.increment()
        }
        // Ei `defer { stop() }`: rikkinäisellä toteutuksella jono on lukossa ja se jumittaisi koko ajon.

        _ = try storeB.createArea(name: "Sisu", key: "SISU", by: .claude)
        #expect(try await waitUntil(timeout: 2) { counter.count > 0 })
        // stop() callbackista lopetti kuuntelun: uusi kirjoitus ei enää kutsu.
        _ = try storeB.createArea(name: "Ihmi", key: "IHM", by: .claude)
        try await Task.sleep(for: .milliseconds(400))
        #expect(counter.count == 1)
    }
}

private final class ObserverBox: @unchecked Sendable {
    var observer: ChangeObserver?
}
