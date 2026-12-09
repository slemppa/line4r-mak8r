import Foundation

/// Projektin briefin jäsennys. Osiot tunnistetaan `## `-otsikoista; vertailu tehdään
/// trimmattuna ja kirjainkoosta välittämättä. Vanhat suomenkieliset otsikot (esim. "Ongelma")
/// tunnistetaan samoiksi osioiksi kuin englanninkieliset. Tuntemattomat otsikot ja niiden sisältö ohitetaan.
public enum Brief {
    /// Vakio-osiot tässä järjestyksessä (sama lista kuin `Project.briefSections`).
    public static var sections: [String] { Project.briefSections }

    /// Briefin tiivistelmän enimmäispituus merkkeinä.
    public static let summaryLimit = 600

    /// Vakio-osion nimi (englanniksi) → sisältö (trimmattu). Mukana vain tunnetut osiot, jotka briefissä esiintyvät.
    /// Jos sama osio esiintyy useasti, sisällöt yhdistetään tyhjällä rivillä.
    public static func parse(_ md: String) -> [String: String] {
        let names = sections.map { ($0.lowercased(), $0) }
            + Project.legacyBriefSections.map { ($0.key.lowercased(), $0.value) }
        let canonical = Dictionary(names, uniquingKeysWith: { a, _ in a })
        var lines: [String: [String]] = [:]
        var order: [String] = []
        var current: String?   // nil = ei tunnetun osion sisällä
        var inFence = false

        // `\r\n` on Swiftissä yksi Character, joten pelkkä "\n"-split ei katkaisisi CRLF-rivejä.
        for rawLine in md.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline) {
            let line = String(rawLine)
            if line.trimmingCharacters(in: .whitespaces).hasPrefix("```") { inFence.toggle() }
            if !inFence, line.hasPrefix("## ") {
                let title = line.dropFirst(3).trimmingCharacters(in: .whitespaces).lowercased()
                current = canonical[title]
                if let current {
                    if lines[current] == nil { order.append(current); lines[current] = [] }
                    else { lines[current]?.append("") }
                }
                continue
            }
            if let current { lines[current]?.append(line) }
        }

        var result: [String: String] = [:]
        for name in order {
            result[name] = (lines[name] ?? []).joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return result
    }

    /// Montako seitsemästä vakio-osiosta on täytetty (pelkkä whitespace ei lasketa).
    public static func readiness(_ md: String) -> (filled: Int, total: Int) {
        let parsed = parse(md)
        let filled = sections.filter { !(parsed[$0] ?? "").isEmpty }.count
        return (filled, sections.count)
    }

    /// Lyhyt tiivistelmä: Problem- ja Done when -osiot, enintään 600 merkkiä.
    /// Tyhjät osiot jätetään pois; tyhjä brief antaa tyhjän merkkijonon.
    public static func summary(_ md: String) -> String {
        let parsed = parse(md)
        let parts = ["Problem", "Done when"].compactMap { name -> String? in
            guard let text = parsed[name], !text.isEmpty else { return nil }
            return "\(name): \(text)"
        }
        let full = parts.joined(separator: "\n\n")
        guard full.count > summaryLimit else { return full }
        let cut = full.prefix(summaryLimit - 1).trimmingCharacters(in: .whitespacesAndNewlines)
        return cut + "…"
    }
}
