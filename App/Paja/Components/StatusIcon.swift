import PajaCore
import SwiftUI

/// Issuen tilaikoni Linearin tapaan, piirretty Canvasilla:
/// backlog katkoviivaympyrä, todo tyhjä ympyrä, inProgress puolikas, inReview kolme neljännestä,
/// done täytetty ympyrä ja ✓, canceled ympyrä ja ✕.
struct StatusIcon: View {
    var status: IssueStatus
    var size: CGFloat = 13

    var body: some View {
        Canvas { context, canvasSize in
            StatusIcon.draw(status, in: &context, size: canvasSize, color: Theme.color(status))
        }
        .frame(width: size, height: size)
        .accessibilityLabel(status.title)
    }

    static func draw(_ status: IssueStatus, in context: inout GraphicsContext, size: CGSize, color: Color) {
        let side = min(size.width, size.height)
        let line = max(1.5, side * 0.115)
        let outer = CGRect(x: (size.width - side) / 2, y: (size.height - side) / 2, width: side, height: side)
        let ring = outer.insetBy(dx: line / 2, dy: line / 2)
        let center = CGPoint(x: outer.midX, y: outer.midY)

        switch status {
        case .backlog:
            context.stroke(Path(ellipseIn: ring), with: .color(color),
                           style: StrokeStyle(lineWidth: line, dash: [side * 0.16, side * 0.13]))
        case .todo:
            context.stroke(Path(ellipseIn: ring), with: .color(color), lineWidth: line)
        case .inProgress, .inReview:
            context.stroke(Path(ellipseIn: ring), with: .color(color), lineWidth: line)
            let fraction = status == .inProgress ? 0.5 : 0.75
            let radius = side / 2 - line * 2
            var pie = Path()
            pie.move(to: center)
            pie.addArc(center: center, radius: radius, startAngle: .degrees(-90),
                       endAngle: .degrees(-90 + 360 * fraction), clockwise: false)
            pie.closeSubpath()
            context.fill(pie, with: .color(color))
        case .done, .canceled:
            context.fill(Path(ellipseIn: outer), with: .color(color))
            var mark = Path()
            let s = side
            if status == .done {
                mark.move(to: CGPoint(x: outer.minX + s * 0.29, y: outer.minY + s * 0.52))
                mark.addLine(to: CGPoint(x: outer.minX + s * 0.44, y: outer.minY + s * 0.66))
                mark.addLine(to: CGPoint(x: outer.minX + s * 0.71, y: outer.minY + s * 0.37))
            } else {
                let a = s * 0.33, b = s * 0.67
                mark.move(to: CGPoint(x: outer.minX + a, y: outer.minY + a))
                mark.addLine(to: CGPoint(x: outer.minX + b, y: outer.minY + b))
                mark.move(to: CGPoint(x: outer.minX + b, y: outer.minY + a))
                mark.addLine(to: CGPoint(x: outer.minX + a, y: outer.minY + b))
            }
            context.stroke(mark, with: .color(Theme.panelBackground),
                           style: StrokeStyle(lineWidth: max(1.4, s * 0.11), lineCap: .round, lineJoin: .round))
        }
    }
}

#Preview("Tilat") {
    HStack(spacing: 14) {
        ForEach(IssueStatus.allCases, id: \.self) { status in
            VStack(spacing: 6) {
                StatusIcon(status: status)
                StatusIcon(status: status, size: 26)
                Text(status.title).font(.caption2).foregroundStyle(.secondary)
            }
        }
    }
    .padding(20)
    .background(Theme.panelBackground)
}
