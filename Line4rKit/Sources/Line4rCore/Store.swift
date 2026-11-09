import Foundation
import notify

/// Pääsy Line4r-tietokantaan. Yksi yhteys per Store; kaikki käyttö sarjoitetaan lukolla,
/// joten Storea voi kutsua mistä tahansa säikeestä.
public final class Store: @unchecked Sendable {
    /// Darwin-notifikaatio, joka postataan jokaisen onnistuneen kirjoituksen jälkeen.
    public static let changeNotification = "com.line4r.db.changed"

    public let path: String
    /// Tämän Storen postaama notifikaatio (testit käyttävät omaa nimeä).
    public let notificationName: String
    private let connection: Connection
    private let lock = NSRecursiveLock()

    public init(path: String, notificationName: String = Store.changeNotification) throws {
        self.path = path
        self.notificationName = notificationName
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
    ///
    /// Sisäkkäin toisen `write`n sisällä ajetaan `SAVEPOINT`issa: sisemmän virhe peruu vain sen
    /// omat muutokset, ja ilmoitus postataan vasta uloimman COMMITin jälkeen. `read`in sisällä
    /// `write` heittää `StoreError.invalid`, koska lukutransaktio ei saa kirjoittaa.
    public func write<T>(_ body: (Connection) throws -> T) throws -> T {
        try transaction(write: true, body)
    }

    /// Ajaa `body`:n lukutransaktiossa, joten se näkee yhtenäisen tilannekuvan.
    /// Sisäkkäin `body` ajetaan suoraan ulomman transaktion sisällä.
    public func read<T>(_ body: (Connection) throws -> T) throws -> T {
        try transaction(write: false, body)
    }

    // MARK: - Transaktiot

    /// Sisäkkäisten `read`/`write`-kutsujen syvyys. Vain lukon sisällä.
    private var depth = 0
    /// Onko uloimmassa transaktiossa kirjoitettu (eli postataanko COMMITin jälkeen). Vain lukon sisällä.
    private var wroteInTransaction = false
    /// Onko uloin transaktio `write` (`BEGIN IMMEDIATE`). Vain lukon sisällä.
    private var outerIsWrite = false

    private func transaction<T>(write: Bool, _ body: (Connection) throws -> T) throws -> T {
        var shouldNotify = false
        let value: T = try lock.withLock {
            if depth == 0 {
                precondition(connection.isAutocommit, "yhteydellä on avoin transaktio Storen ulkopuolelta")
                try connection.execute(write ? "BEGIN IMMEDIATE" : "BEGIN DEFERRED")
                depth = 1
                wroteInTransaction = write
                outerIsWrite = write
                defer { depth = 0; wroteInTransaction = false; outerIsWrite = false }
                do {
                    let value = try body(connection)
                    try connection.execute("COMMIT")
                    shouldNotify = wroteInTransaction
                    return value
                } catch {
                    try? connection.execute("ROLLBACK")
                    throw error
                }
            }

            if write && !outerIsWrite {
                throw StoreError.invalid("Kirjoitus lukutransaktion (Store.read) sisällä ei ole sallittu")
            }
            depth += 1
            defer { depth -= 1 }
            guard write else { return try body(connection) }

            let savepoint = "line4r_sp\(depth)"
            try connection.execute("SAVEPOINT \(savepoint)")
            do {
                let value = try body(connection)
                try connection.execute("RELEASE \(savepoint)")
                wroteInTransaction = true
                return value
            } catch {
                try? connection.execute("ROLLBACK TO \(savepoint)")
                try? connection.execute("RELEASE \(savepoint)")
                throw error
            }
        }
        if shouldNotify { notify_post(notificationName) }
        return value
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
