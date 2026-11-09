import PajaCore
import SwiftUI

/// Projektin etenemisrengas: valmiit / kaikki (peruttuja ei lasketa). Täysi rengas on vihreä.
struct ProgressRing: View {
    var done: Int
    var total: Int
    var size: CGFloat = 14
    var lineWidth: CGFloat = 2

    private var fraction: Double { total > 0 ? min(1, Double(done) / Double(total)) : 0 }

    var body: some View {
        ZStack {
            Circle()
                .stroke(Color(nsColor: .quaternaryLabelColor), lineWidth: lineWidth)
            Circle()
                .trim(from: 0, to: fraction)
                .stroke(fraction >= 1 ? Theme.color(ProjectStatus.done) : Theme.accent,
                        style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
        }
        .frame(width: size, height: size)
        .accessibilityElement()
        .accessibilityLabel("\(done)/\(total) valmiina")
    }
}

/// Projektin tilaikoni: Backlog katkoviivaympyrä, Shaping violetti katkoviiva, Shaped
/// aksenttirengas, In Progress täytetty, Done vihreä ✓ ja Canceled harmaa ✕.
struct ProjectStatusIcon: View {
    var status: ProjectStatus
    var size: CGFloat = 12

    var body: some View {
        let color = Theme.color(status)
        let line = max(1.25, size * 0.12)
        ZStack {
            switch status {
            case .backlog:
                Circle().strokeBorder(color, style: StrokeStyle(lineWidth: line, dash: [size * 0.16, size * 0.12]))
            case .shaping:
                Circle().strokeBorder(color, style: StrokeStyle(lineWidth: line, dash: [size * 0.16, size * 0.12]))
                Circle().fill(color).padding(size * 0.3)
            case .shaped:
                Circle().strokeBorder(color, lineWidth: line * 1.3)
            case .inProgress:
                Circle().strokeBorder(color, lineWidth: line)
                Circle().fill(color).padding(size * 0.22)
            case .done, .canceled:
                Circle().fill(color)
                Image(systemName: status == .done ? "checkmark" : "xmark")
                    .font(.system(size: size * 0.5, weight: .bold))
                    .foregroundStyle(.white)
            }
        }
        .frame(width: size, height: size)
        .accessibilityLabel(status.title)
    }
}

/// Päivämäärät suomalaisittain lyhyesti: "29.11." tänä vuonna, muuten "29.11.2027".
/// Hyväksyy sekä `YYYY-MM-DD` että ISO8601-aikaleiman.
enum ShortDate {
    static func format(_ text: String?, today: Date = Date()) -> String? {
        guard let text, text.count >= 10 else { return nil }
        let parts = text.prefix(10).split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        let year = Calendar.current.component(.year, from: today)
        return parts[0] == year ? "\(parts[2]).\(parts[1])." : "\(parts[2]).\(parts[1]).\(parts[0])"
    }
}

/// Otsikkopalkin ja vieritettävän sisällön väli. Ilman sitä ScrollView alkaisi ikkunan
/// otsikkopalkin alueelta (paneelin reunus 8 + otsikko 42 < 52 pt), jolloin AppKit venyttää
/// sen koko paneelin päälle scroll edge -efektiä varten ja otsikko ja paneelin tausta peittyvät.
struct TitlebarClearance: View {
    var body: some View { Color.clear.frame(height: 4) }
}

extension Store {
    /// Ajaa kyselyn taustasäikeessä; näkymät eivät koskaan kysy tietokannalta pääsäikeessä.
    func loadInBackground<T: Sendable>(_ query: @escaping @Sendable (Store) throws -> T) async -> Result<T, any Error> {
        let store = self
        return await Task.detached(priority: .userInitiated) { Result { try query(store) } }.value
    }
}

#Preview {
    HStack(spacing: 16) {
        ProgressRing(done: 0, total: 8)
        ProgressRing(done: 3, total: 8)
        ProgressRing(done: 8, total: 8)
        ForEach(ProjectStatus.allCases, id: \.self) { ProjectStatusIcon(status: $0) }
    }
    .padding(20)
}

