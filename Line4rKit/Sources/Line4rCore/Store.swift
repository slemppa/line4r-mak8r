import Foundation
import notify

/// Pääsy Line4r-tietokantaan. Yksi yhteys per Store; kaikki käyttö sarjoitetaan lukolla,
/// joten Storea voi kutsua mistä tahansa säikeestä.
public final class Store: @unchecked Sendable {
    /// Darwin-notifikaatio, joka postataan jokaisen onnistuneen kirjoituksen jälkeen.
    public static let changeNotification = "com.line4r.db.changed"

    public let path: String
    private let connection: Connection
    private let lock = NSRecursiveLock()

    public init(path: String) throws {
        self.path = path
        if path != ":memory:" && !path.hasPrefix("file:") {
            let dir = URL(fileURLWithPath: path).deletingLastPathComponent()
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        }
        connection = try Connection(path: path)
        connection.setBusyTimeout(5000)
        try connection.execute("PRAGMA journal_mode=WAL")
        try connection.execute("PRAGMA foreign_keys=ON")
        try connection.execute("PRAGMA synchronous=NORMAL")
        try Schema.migrate(connection)
    }

    /// `~/Library/Application Support/Line4r/line4r.sqlite`
    public static func defaultPath() -> String {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support")
        return base.appendingPathComponent("Line4r/line4r.sqlite").path
    }

    /// Ajaa `body`:n `BEGIN IMMEDIATE … COMMIT` -transaktiossa ja postaa onnistuneen
    /// commitin jälkeen muutosilmoituksen. Virhe peruu transaktion.
    public func write<T>(_ body: (Connection) throws -> T) throws -> T {
        let result: T = try lock.withLock {
            try connection.execute("BEGIN IMMEDIATE")
            do {
                let value = try body(connection)
                try connection.execute("COMMIT")
                return value
            } catch {
                try? connection.execute("ROLLBACK")
                throw error
            }
        }
        notify_post(Store.changeNotification)
        return result
    }

    /// Ajaa `body`:n lukutransaktiossa, joten se näkee yhtenäisen tilannekuvan.
    public func read<T>(_ body: (Connection) throws -> T) throws -> T {
        try lock.withLock {
            try connection.execute("BEGIN DEFERRED")
            do {
                let value = try body(connection)
                try connection.execute("COMMIT")
                return value
            } catch {
                try? connection.execute("ROLLBACK")
                throw error
            }
        }
    }

    // MARK: - Apurit kirjoituspoluille

    /// Uusi tunniste: 16 heksamerkkiä, kuten Node-versiossa.
    public static func newID() -> String {
        var generator = SystemRandomNumberGenerator()
        return (0..<8).map { _ in String(format: "%02x", UInt8.random(in: 0...255, using: &generator)) }.joined()
    }

    /// Nykyhetki ISO8601-tekstinä millisekunteineen (esim. `2026-11-09T10:15:30.123Z`).
    public static func now() -> String { isoString(Date()) }

    public static func isoString(_ date: Date) -> String {
        date.formatted(.iso8601.year().month().day().timeZone(separator: .omitted)
            .time(includingFractionalSeconds: true).timeSeparator(.colon).dateSeparator(.dash))
    }
}
