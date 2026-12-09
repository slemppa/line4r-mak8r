import Foundation

/// Muutoslokin rivit näyttöä varten englanniksi.
///
/// Uudet rivit kirjoitetaan englanniksi. Vanhat suomenkieliset rivit jäävät kantaan ennalleen,
/// ja ne käännetään vasta näyttöhetkellä tunnettujen muotojen perusteella (rivin tyyppi
/// `entityType` kertoo, mikä muoto on kyseessä). Tuntematon muoto näytetään sellaisenaan, joten
/// kääntäminen ei voi hukata tietoa. Englanninkieliset rivit eivät osu yhteenkään sääntöön.
public enum ActivitySummary {
    public static func english(_ summary: String, entityType: String) -> String {
        switch entityType {
        case "issue": issue(summary)
        case "project": project(summary)
        case "area": replacingPrefix("loi alueen ", with: "created area ", in: summary) ?? segments(summary)
        case "brief": brief(summary)
        case "comment": comment(summary)
        case "label": replacingPrefix("loi labelin ", with: "created label ", in: summary) ?? summary
        case "cycle": replacingPrefix("loi cyclen ", with: "created cycle ", in: summary) ?? summary
        case "doc": doc(summary)
        default: summary
        }
    }

    // MARK: - Tyypit

    private static func issue(_ s: String) -> String {
        if let created = replacingPrefix("loi issuen ", with: "created issue ", in: s) { return created }
        if let archived = replacingPrefix("arkistoi issuen ", with: "archived issue ", in: s) { return archived }
        // Vanhan Node-version (Line4r) rivit, jotka tuotiin kerran.
        if let rest = s.dropPrefix("muutti tilan: ") {
            return "changed status: " + rest.split(separator: " → ", omittingEmptySubsequences: false)
                .map { legacyStatus[String($0)] ?? String($0) }.joined(separator: " → ")
        }
        if let rest = s.dropPrefix("muutti prioriteetin: ") { return "changed priority: " + (legacyPriority[rest] ?? rest) }
        if let moved = replacingPrefix("siirsi projektiin ", with: "moved to project ", in: s) { return moved }
        if s == "muutos" { return "change" }
        // Päivitys: "SISU-12: tila: Todo → Done, labelit muutettu".
        if let match = s.wholeMatch(of: /([A-Z][A-Z0-9]*-\d+): (.*)/) {
            return "\(match.1): " + segments(String(match.2))
        }
        return s
    }

    private static func project(_ s: String) -> String {
        if let match = s.wholeMatch(of: /loi projektin (.+) alueeseen ([A-Z][A-Z0-9]*)/) {
            return "created project \(match.1) in area \(match.2)"
        }
        return segments(s)
    }

    private static func brief(_ s: String) -> String {
        if let match = s.wholeMatch(of: /päivitti projektin (.+) briefin/) { return "updated the brief of project \(match.1)" }
        return s
    }

    private static func comment(_ s: String) -> String {
        guard let head = replacingPrefix("kommentoi projektia ", with: "commented on project ", in: s)
            ?? replacingPrefix("kommentoi ", with: "commented on ", in: s) else { return s }
        for (fi, en) in [(" (päätös): ", " (decision): "), (" (edistyminen): ", " (progress): ")] {
            if let range = head.range(of: fi) { return head.replacingCharacters(in: range, with: en) }
        }
        return head
    }

    private static func doc(_ s: String) -> String {
        guard let translated = replacingPrefix("päivitti dokumentin ", with: "updated document ", in: s)
            ?? replacingPrefix("loi dokumentin ", with: "created document ", in: s) else { return s }
        return translated.hasSuffix(" (nimetön)") ? String(translated.dropLast(" (nimetön)".count)) + " (untitled)" : translated
    }

    // MARK: - Muutoslistat

    /// Pilkulla erotettu muutoslista, esim. "tila: Todo → Done, järjestys". Vain tunnetulla avaimella
    /// alkavat osat käännetään; muut (esim. otsikon jatko, jossa on pilkku) jäävät ennalleen.
    static func segments(_ s: String) -> String {
        s.components(separatedBy: ", ").map { part in
            if let exact = exactSegments[part] { return exact }
            for (fi, en) in keyedSegments {
                if let rest = part.dropPrefix(fi) {
                    return en + (en == "priority: " ? rest.replacingOccurrences(of: "Ei prioriteettia", with: "No priority") : rest)
                }
            }
            return part
        }.joined(separator: ", ")
    }

    private static let exactSegments = [
        "kuvaus muutettu": "description changed", "labelit muutettu": "labels changed",
        "järjestys": "order", "väri": "color",
    ]
    private static let keyedSegments: [(String, String)] = [
        ("otsikko: ", "title: "), ("tila: ", "status: "), ("prioriteetti: ", "priority: "),
        ("projekti: ", "project: "), ("yläissue: ", "parent: "), ("eräpäivä: ", "due date: "),
        ("tavoitepäivä: ", "target date: "), ("nimi: ", "name: "), ("tunnus: ", "key: "), ("ikoni: ", "icon: "),
    ]
    private static let legacyStatus = [
        "Tehtävä": "Todo", "Työn alla": "In Progress", "Tarkistuksessa": "In Review",
        "Valmis": "Done", "Peruttu": "Canceled",
    ]
    private static let legacyPriority = [
        "Ei prioriteettia": "No priority", "Kiireellinen": "Urgent", "Korkea": "High",
        "Keskitaso": "Medium", "Matala": "Low",
    ]

    private static func replacingPrefix(_ prefix: String, with replacement: String, in s: String) -> String? {
        s.dropPrefix(prefix).map { replacement + $0 }
    }
}

extension ActivityItem {
    /// Rivi englanniksi näyttöä varten; ks. `ActivitySummary`.
    public var displaySummary: String { ActivitySummary.english(summary, entityType: entityType) }
}

private extension String {
    func dropPrefix(_ prefix: String) -> String? {
        hasPrefix(prefix) ? String(dropFirst(prefix.count)) : nil
    }
}
