import SwiftUI

/// Pieni pilleri issuerivin oikeassa reunassa: SF Symbol tai värillinen piste ja teksti.
struct Chip: View {
    var text: String
    var systemImage: String?
    /// Labelin väripiste (käytetään ikonin sijaan).
    var dot: Color?
    /// Ikonin väri; oletuksena toissijainen.
    var tint: Color?

    var body: some View {
        HStack(spacing: 5) {
            if let dot {
                Circle().fill(dot).frame(width: 7, height: 7)
            } else if let systemImage {
                Image(systemName: systemImage)
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(tint.map(AnyShapeStyle.init) ?? AnyShapeStyle(.secondary))
            }
            Text(text)
                .lineLimit(1)
        }
        .font(Theme.smallFont)
        .foregroundStyle(.secondary)
        .padding(.horizontal, 8)
        .frame(height: 20)
        .background(Theme.chipBackground, in: Capsule())
        .overlay(Capsule().strokeBorder(Theme.chipBorder, lineWidth: 0.5))
        .fixedSize()
    }
}

extension Theme {
    /// Pillerin tausta (malli: valkoinen vaaleassa, paneelia vaaleampi tummassa).
    static let chipBackground = adaptive(light: 0xFFFFFF, dark: 0x2A2A2E)
    /// Pillerin reunus (malli: #dcdce0).
    static let chipBorder = adaptive(light: 0xDCDCE0, dark: 0x3A3A40)
    /// Valitun välilehtipillerin tausta (malli: #ececef).
    static let selectedPillBackground = adaptive(light: 0xECECEF, dark: 0x34343A)
    /// Rivin hover-tausta (malli: #f2f2f4).
    static let hoverBackground = adaptive(light: 0xF2F2F4, dark: 0x29292D)
    /// Ryhmäotsikon tausta (malli: #f2f2f3).
    static let groupHeaderBackground = adaptive(light: 0xF2F2F3, dark: 0x27272B)
    /// Alaissuepuun viivat (malli: #d6d6db).
    static let treeLine = adaptive(light: 0xD6D6DB, dark: 0x3C3C42)
}

#Preview {
    HStack {
        Chip(text: "Sisu the Hedgehog", systemImage: "pawprint", tint: .orange)
        Chip(text: "Build A", systemImage: "arrow.trianglehead.2.clockwise.rotate.90")
        Chip(text: "Design", dot: .pink)
        Chip(text: "14.11.", systemImage: "calendar")
    }
    .padding(20)
    .background(Theme.panelBackground)
}
