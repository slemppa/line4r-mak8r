import PajaCore
import SwiftUI

/// Inbox: Clauden tekemät muutokset uusin ensin. Avaaminen merkitsee ne luetuiksi; tällä
/// käynnillä lukemattomina tulleet näytetään silti korostettuina.
struct InboxView: View {
    /// Kuinka kauas taaksepäin näytetään.
    static let window: TimeInterval = 30 * 24 * 3600

    @Environment(AppModel.self) private var model
    @State private var items: [ActivityItem]?
    @State private var error: String?
    /// Tällä käynnillä lukemattomina nähdyt.
    @State private var unseen: Set<String> = []

    var body: some View {
        VStack(spacing: 0) {
            TitlebarClearance()
            content
        }
        .task(id: model.revision) { await load() }
    }

    @ViewBuilder private var content: some View {
        if let items {
            if items.isEmpty {
                EmptyListView(title: "Ei Clauden muutoksia viimeisen 30 päivän ajalta", systemImage: "tray")
            } else {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(InboxDay.group(items)) { day in
                            Text(day.title)
                                .font(Theme.smallFont.weight(.medium))
                                .foregroundStyle(.secondary)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.horizontal, 12)
                                .padding(.top, 14)
                                .padding(.bottom, 4)
                            ForEach(day.items) { item in
                                InboxRow(item: item, isUnread: unseen.contains(item.id)) { open(item) }
                            }
                        }
                    }
                    .padding(.horizontal, 8)
                    .padding(.bottom, 12)
                }
                .scrollContentBackground(.hidden)
            }
        } else if let error {
            EmptyListView(title: "Lataus epäonnistui: \(error)", systemImage: "exclamationmark.triangle")
        } else {
            Color.clear
        }
    }

    private func load() async {
        let since = Date().addingTimeInterval(-InboxView.window)
        let result = await model.store.loadInBackground { try $0.inbox(since: since) }
        guard !Task.isCancelled else { return }
        switch result {
        case .success(let value):
            let unread = value.filter { $0.readAt == nil }.map(\.id)
            unseen.formUnion(unread)
            items = value; error = nil
            // Auki olevaan Inboxiin tulleet uudet muutokset luetaan heti.
            if !unread.isEmpty || model.unreadInbox > 0 { model.markInboxRead() }
        case .failure(let failure):
            error = "\(failure)"
        }
    }

    private func open(_ item: ActivityItem) {
        Task {
            switch await model.store.loadInBackground({ try $0.activityTarget(item) }) {
            case .success(.issue(let id)): model.open(.issue(id), backTitle: "Inbox")
            case .success(.project(let id)): model.open(.project(id), backTitle: "Inbox")
            case .success(nil): break
            case .failure(let failure): model.actionError = "\(failure)"
            }
        }
    }
}

/// Saman päivän rivit.
private struct InboxDay: Identifiable {
    var id: String
    var title: String
    var items: [ActivityItem]

    static func group(_ items: [ActivityItem]) -> [InboxDay] {
        var days: [InboxDay] = []
        for item in items {
            let key = InboxDay.localDay(item.createdAt)
            if days.last?.id == key {
                days[days.count - 1].items.append(item)
            } else {
                days.append(InboxDay(id: key, title: InboxDay.title(key), items: [item]))
            }
        }
        return days
    }

    /// ISO-aikaleima → paikallinen `YYYY-MM-DD`.
    static func localDay(_ iso: String) -> String {
        guard let date = InboxDay.date(iso) else { return String(iso.prefix(10)) }
        let c = Calendar.current.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }

    static func date(_ iso: String) -> Date? {
        (try? Date(iso, strategy: Date.ISO8601FormatStyle(includingFractionalSeconds: true)))
            ?? (try? Date(iso, strategy: .iso8601))
    }

    static func title(_ day: String) -> String {
        if day == IssueRow.today { return "Tänään" }
        let yesterday = Calendar.current.date(byAdding: .day, value: -1, to: Date()) ?? Date()
        let c = Calendar.current.dateComponents([.year, .month, .day], from: yesterday)
        if day == String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0) { return "Eilen" }
        return ShortDate.format(day) ?? day
    }
}

/// Rivi: lukemattoman piste, kohteen ikoni, Claude-merkki, yhteenveto ja kellonaika.
private struct InboxRow: View {
    var item: ActivityItem
    var isUnread: Bool
    var open: () -> Void

    @State private var isHovered = false

    var body: some View {
        Button(action: open) {
            HStack(spacing: 10) {
                Circle()
                    .fill(isUnread ? Theme.accent : .clear)
                    .frame(width: 6, height: 6)
                Image(systemName: symbol)
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .frame(width: 16)
                AuthorBadge(author: item.actor)
                    .font(Theme.smallFont.weight(.medium))
                Text(item.summary)
                    .font(Theme.rowFont)
                    .fontWeight(isUnread ? .medium : .regular)
                    .lineLimit(1)
                    .truncationMode(.tail)
                Spacer(minLength: 8)
                Text(time)
                    .font(Theme.smallFont.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 12)
            .frame(height: IssueRow.height)
            .background(isHovered ? Theme.hoverBackground : .clear,
                        in: RoundedRectangle(cornerRadius: 6, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            var transaction = Transaction()
            transaction.disablesAnimations = true
            withTransaction(transaction) { isHovered = hovering }
        }
        .help(item.summary)
    }

    private var symbol: String {
        switch item.entityType {
        case "issue": "circle.dashed"
        case "project": "cube"
        case "comment": "text.bubble"
        case "doc": "doc.text"
        case "cycle": "arrow.trianglehead.2.clockwise.rotate.90"
        case "area": "square.grid.2x2"
        default: "circle"
        }
    }

    private var time: String {
        guard let date = InboxDay.date(item.createdAt) else { return "" }
        let c = Calendar.current.dateComponents([.hour, .minute], from: date)
        return String(format: "klo %d.%02d", c.hour ?? 0, c.minute ?? 0)
    }
}
