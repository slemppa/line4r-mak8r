import Foundation
import Synchronization

/// Päivämäärät näyttöä varten. Ainoa paikka, jossa aikaleimoja jäsennetään ja muotoillaan.
///
/// Tietokannassa aikaleimat ovat ISO8601-muotoisia (UTC) ja päivät `YYYY-MM-DD`-muotoisia.
/// Lyhyt muoto on suomalainen: "29.11." tänä vuonna, muuten "29.11.2027".
public enum DisplayDate {
    /// Jäsennetyt aikaleimat. Sama aikaleima jäsennetään vain kerran, vaikka rivi piirretään usein.
    private static let cache = Mutex<[String: Date]>([:])
    private static let cacheLimit = 10_000

    /// ISO8601-aikaleima (sekunnin murto-osilla tai ilman) → `Date`.
    public static func date(_ iso: String) -> Date? {
        if let cached = cache.withLock({ $0[iso] }) { return cached }
        let parsed = (try? Date(iso, strategy: Date.ISO8601FormatStyle(includingFractionalSeconds: true)))
            ?? (try? Date(iso, strategy: .iso8601))
        if let parsed {
            cache.withLock { values in
                if values.count >= cacheLimit { values.removeAll(keepingCapacity: true) }
                values[iso] = parsed
            }
        }
        return parsed
    }

    /// Paikallinen päivä `YYYY-MM-DD`.
    public static func day(_ date: Date, calendar: Calendar = .current) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }

    /// Tämä päivä paikallisesti `YYYY-MM-DD`.
    public static func today(calendar: Calendar = .current) -> String {
        day(Date(), calendar: calendar)
    }

    /// `YYYY-MM-DD` tai ISO8601-aikaleima → paikallinen `YYYY-MM-DD`. Pelkkä päivä palautetaan sellaisenaan.
    public static func localDay(_ text: String, calendar: Calendar = .current) -> String? {
        if text.count == 10 { return text }
        guard let date = date(text) else { return text.count >= 10 ? String(text.prefix(10)) : nil }
        return day(date, calendar: calendar)
    }

    /// Lyhyt muoto: "29.11." tänä vuonna, muuten "29.11.2027". Aikaleima muutetaan ensin
    /// paikalliseksi päiväksi. Tyhjä tai kelvoton → `nil`.
    public static func short(_ text: String?, today: Date = Date(), calendar: Calendar = .current) -> String? {
        guard let text, let day = localDay(text, calendar: calendar) else { return nil }
        let parts = day.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        let year = calendar.component(.year, from: today)
        return parts[0] == year ? "\(parts[2]).\(parts[1])." : "\(parts[2]).\(parts[1]).\(parts[0])"
    }
}
