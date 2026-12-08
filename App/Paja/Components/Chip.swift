import SwiftUI

/// Pieni pilleri issuerivin oikeassa reunassa: SF Symbol tai värillinen piste ja teksti.
struct Chip: View {
    var text: String
    var systemImage: String?
    /// Labelin väripiste (käytetään ikonin sijaan).
    var dot: Color?
    /// Ikonin väri; oletuksena toissijainen.
    var tint: Color?
    /// Saako teksti katketa, kun tilaa on vähemmän (taulukon solu). Oletuksena chip on aina koko levyinen.
    var truncates = false

    @Environment(\.colorSchemeContrast) private var contrast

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
                .truncationMode(.tail)
        }
        .font(Theme.smallFont)
        .foregroundStyle(.secondary)
        .padding(.horizontal, 8)
        .frame(height: 20)
        .background(Theme.chipBackground, in: Capsule())
        .overlay(Capsule().strokeBorder(contrast == .increased ? Mak8rBrand.lineStrong : Theme.chipBorder,
                                        lineWidth: contrast == .increased ? 1 : 0.5))
        .fixedSize(horizontal: !truncates, vertical: true)
        .help(truncates ? text : "")
    }
}

extension Theme {
    /// Pillerin tausta.
    static let chipBackground = Mak8rBrand.surface
    /// Pillerin reunus.
    static let chipBorder = Mak8rBrand.line
    /// Valitun välilehtipillerin tausta.
    static let selectedPillBackground = Mak8rBrand.line
    /// Rivin hover-tausta.
    static let hoverBackground = Mak8rBrand.alt
    /// Ryhmäotsikon tausta.
    static let groupHeaderBackground = Mak8rBrand.alt
    /// Alaissuepuun viivat.
    static let treeLine = Mak8rBrand.lineStrong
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
