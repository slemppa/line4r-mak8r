import AppKit
import Line4rCore
import SwiftUI

/// Värit, fontit ja mitat. Vaalea ja tumma tila tulevat järjestelmän semanttisista väreistä;
/// omat värit ovat vain tunnistevärejä (aksentti, tilat), jotka toimivat kummassakin.
enum Theme {
    // MARK: Typografia

    /// Listarivien fontti.
    static let rowFont = Font.system(size: 13)
    /// Toissijainen pieni teksti (tunnisteet, päivämäärät, lukumäärät).
    static let smallFont = Font.system(size: 11.5)
    /// Paneelin otsikkopalkin fontti.
    static let headerFont = Font.system(size: 13, weight: .medium)

    // MARK: Mitat

    static let rowHeight: CGFloat = 32
    static let headerHeight: CGFloat = 42
    static let panelRadius: CGFloat = 10
    /// Sisältöpaneelin etäisyys ikkunan reunoista.
    static let panelInset: CGFloat = 8
    static let horizontalPadding: CGFloat = 14

    // MARK: Värit

    /// Linearin indigo.
    static let accent = Color(red: 0x5E / 255, green: 0x6A / 255, blue: 0xD2 / 255)
    /// Ikkunan tausta paneelin ympärillä (malli: #f3f3f4; tummassa hieman paneelia tummempi).
    static let windowBackground = adaptive(light: 0xF3F3F4, dark: 0x161618)
    /// Sisältöpaneelin tausta (malli: #fcfcfc; tummassa taustaa vaaleampi, jotta paneeli erottuu).
    static let panelBackground = adaptive(light: 0xFCFCFC, dark: 0x202023)
    /// Paneelin ohut reunus.
    static let panelBorder = Color(nsColor: .separatorColor)
    /// Ryhmäotsikon ja hover-rivin tausta.
    static let groupBackground = Color(nsColor: .quaternarySystemFill)

    static func color(_ status: IssueStatus) -> Color {
        switch status {
        case .backlog, .todo, .canceled: Color(nsColor: .tertiaryLabelColor)
        case .inProgress: Color(red: 0xF2 / 255, green: 0xC9 / 255, blue: 0x4C / 255)
        case .inReview: Color(red: 0x4C / 255, green: 0xB7 / 255, blue: 0x82 / 255)
        case .done: accent
        }
    }

    static func color(_ status: ProjectStatus) -> Color {
        switch status {
        case .backlog, .canceled: Color(nsColor: .tertiaryLabelColor)
        case .shaping: Color(red: 0x8B / 255, green: 0x5C / 255, blue: 0xF6 / 255)
        case .shaped: accent
        case .inProgress: Color(red: 0xF2 / 255, green: 0xC9 / 255, blue: 0x4C / 255)
        case .done: Color(red: 0x4C / 255, green: 0xB7 / 255, blue: 0x82 / 255)
        }
    }

    // MARK: Ikonit

    /// Alueen oletusikoni, kun `icon` on tyhjä tai ei ole kelvollinen SF Symbol.
    static let defaultAreaSymbol = "square.grid.2x2"

    /// Alueen `icon`-kenttä on SF Symbol -nimi (esim. `pawprint`). Emojeja ei näytetä.
    static func areaSymbol(_ icon: String) -> String {
        let name = icon.trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty, NSImage(systemSymbolName: name, accessibilityDescription: nil) != nil else {
            return defaultAreaSymbol
        }
        return name
    }

    /// Vaalean ja tumman tilan mukaan vaihtuva väri.
    static func adaptive(light: UInt32, dark: UInt32) -> Color {
        func ns(_ v: UInt32) -> NSColor {
            NSColor(srgbRed: CGFloat((v >> 16) & 0xFF) / 255, green: CGFloat((v >> 8) & 0xFF) / 255,
                    blue: CGFloat(v & 0xFF) / 255, alpha: 1)
        }
        return Color(nsColor: NSColor(name: nil) { appearance in
            appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? ns(dark) : ns(light)
        })
    }

    /// `#rrggbb` tai `rrggbb` → väri; muuten `nil`.
    static func color(hex: String) -> Color? {
        var text = hex.trimmingCharacters(in: .whitespaces)
        if text.hasPrefix("#") { text.removeFirst() }
        guard text.count == 6, let value = UInt32(text, radix: 16) else { return nil }
        return Color(red: Double((value >> 16) & 0xFF) / 255,
                     green: Double((value >> 8) & 0xFF) / 255,
                     blue: Double(value & 0xFF) / 255)
    }
}

// MARK: - Sisältöpaneeli

/// Pyöristetty paneeli ikkunan taustaa vasten (säde 10, ohut reunus, pehmeä varjo).
struct ContentPanel<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Theme.panelRadius, style: .continuous)
        content
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .background(Theme.panelBackground, in: shape)
            .clipShape(shape)
            .overlay(shape.strokeBorder(Theme.panelBorder, lineWidth: 0.5))
            .shadow(color: .black.opacity(0.05), radius: 1, y: 1)
            .padding(.vertical, Theme.panelInset)
            .padding(.trailing, Theme.panelInset)
    }
}

/// Paneelin otsikkopalkki: "Paja › Otsikko" ja oikealla toiminnot.
struct PanelHeader<Trailing: View>: View {
    var crumbs: [String]
    var title: String
    @ViewBuilder var trailing: Trailing

    var body: some View {
        HStack(spacing: 7) {
            ForEach(crumbs, id: \.self) { crumb in
                Text(crumb).foregroundStyle(.secondary)
                Image(systemName: "chevron.right")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(.tertiary)
            }
            Text(title).font(Theme.headerFont)
            Spacer(minLength: 0)
            trailing
        }
        .font(Theme.rowFont)
        .lineLimit(1)
        .padding(.horizontal, Theme.horizontalPadding)
        .frame(height: Theme.headerHeight)
    }
}

extension PanelHeader where Trailing == EmptyView {
    init(crumbs: [String], title: String) {
        self.init(crumbs: crumbs, title: title) { EmptyView() }
    }
}
