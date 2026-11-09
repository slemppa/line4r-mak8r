import PajaCore
import SwiftUI

/// Prioriteetti Linearin tapaan: urgent on oranssi neliö ja huutomerkki, high/medium/low
/// kolme pylvästä (täytettyjä 3/2/1) ja "ei prioriteettia" kolme vaakaviivaa.
struct PriorityIcon: View {
    var priority: Priority
    var size: CGFloat = 14

    static let urgentColor = Color(red: 0xF2 / 255, green: 0x99 / 255, blue: 0x4A / 255)

    var body: some View {
        Canvas { context, canvasSize in
            PriorityIcon.draw(priority, in: &context, size: canvasSize)
        }
        .frame(width: size, height: size)
        .accessibilityLabel(priority.title)
    }

    private static func draw(_ priority: Priority, in context: inout GraphicsContext, size: CGSize) {
        let s = min(size.width, size.height)
        let origin = CGPoint(x: (size.width - s) / 2, y: (size.height - s) / 2)
        let on = Color(nsColor: .secondaryLabelColor)
        let off = Color(nsColor: .quaternaryLabelColor)

        switch priority {
        case .urgent:
            let box = CGRect(x: origin.x + s * 0.04, y: origin.y + s * 0.04, width: s * 0.92, height: s * 0.92)
            context.fill(Path(roundedRect: box, cornerRadius: s * 0.24, style: .continuous), with: .color(urgentColor))
            let bar = CGRect(x: box.midX - s * 0.065, y: box.minY + s * 0.2, width: s * 0.13, height: s * 0.36)
            context.fill(Path(roundedRect: bar, cornerRadius: s * 0.065), with: .color(.white))
            let dot = CGRect(x: box.midX - s * 0.075, y: box.minY + s * 0.64, width: s * 0.15, height: s * 0.15)
            context.fill(Path(ellipseIn: dot), with: .color(.white))
        case .high, .medium, .low:
            let filled = priority == .high ? 3 : priority == .medium ? 2 : 1
            let width = s * 0.2, gap = s * 0.12
            let total = width * 3 + gap * 2
            let base = origin.y + s * 0.88
            for index in 0..<3 {
                let height = s * (0.36 + 0.24 * CGFloat(index))
                let rect = CGRect(x: origin.x + (s - total) / 2 + CGFloat(index) * (width + gap),
                                  y: base - height, width: width, height: height)
                context.fill(Path(roundedRect: rect, cornerRadius: s * 0.06),
                             with: .color(index < filled ? on : off))
            }
        case .none:
            let width = s * 0.18, gap = s * 0.11
            let total = width * 3 + gap * 2
            for index in 0..<3 {
                let rect = CGRect(x: origin.x + (s - total) / 2 + CGFloat(index) * (width + gap),
                                  y: origin.y + s * 0.45, width: width, height: s * 0.12)
                context.fill(Path(roundedRect: rect, cornerRadius: s * 0.06), with: .color(off))
            }
        }
    }
}

#Preview("Prioriteetit") {
    HStack(spacing: 14) {
        ForEach(Priority.allCases, id: \.self) { priority in
            VStack(spacing: 6) {
                PriorityIcon(priority: priority)
                PriorityIcon(priority: priority, size: 28)
                Text(priority.title).font(.caption2).foregroundStyle(.secondary)
            }
        }
    }
    .padding(20)
    .background(Theme.panelBackground)
}
