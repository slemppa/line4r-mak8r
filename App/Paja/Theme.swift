import AppKit
import PajaCore
import SwiftUI

/// Värit, fontit ja mitat. Kromi (taustat, reunat, korostus, fontit) tulee Mak8r-brändin tokeneista
/// (`Mak8rBrand`, korostusväri `.paja`), joissa on vaalea ja tumma sävy. Tilojen värit ovat datavärejä.
enum Theme {
    // MARK: Typografia

    /// Listarivien fontti.
    static let rowFont = Mak8rBrand.sans(13)
    /// Toissijainen pieni teksti (tunnisteet, päivämäärät, lukumäärät).
    static let smallFont = Mak8rBrand.sans(11.5)
    /// Otsikkopalkin, ryhmäotsikoiden ja rivien nimien fontti (13 pt medium).
    static let headerFont = Mak8rBrand.sans(13, weight: .medium)
    /// Osion otsikko (13 pt semibold).
    static let sectionFont = Mak8rBrand.sans(13, weight: .semibold)

    // MARK: Mitat

    /// Issue-, dokumentti- ja Inbox-rivit.
    static let rowHeight: CGFloat = 36
    /// Ryhmäotsikko (tila, Shaping-ryhmä).
    static let groupHeaderHeight: CGFloat = 32
    /// Projektirivit (Projects-taulukko, Shaping).
    static let projectRowHeight: CGFloat = 44
    static let headerHeight: CGFloat = 42
    static let panelRadius: CGFloat = 10
    /// Sisältöpaneelin etäisyys ikkunan reunoista.
    static let panelInset: CGFloat = 8
    static let horizontalPadding: CGFloat = 14

    // MARK: Värit

    /// Pajan korostusväri (ahjo): linkit, aktiivinen tila, valinnat ja fokus.
    static let accent = Mak8rBrand.accent(.paja)
    /// Valitun rivin tausta.
    static let accentTint = Mak8rBrand.accentTint(.paja)
    /// Ikkunan tausta paneelin ympärillä.
    static let windowBackground = Mak8rBrand.alt
    /// Sisältöpaneelin tausta.
    static let panelBackground = Mak8rBrand.surface
    /// Paneelin ohut reunus.
    static let panelBorder = Mak8rBrand.line
    /// Ryhmäotsikon ja hover-rivin tausta.
    static let groupBackground = Mak8rBrand.alt

    // MARK: Datavärit

    // Tilojen värit ovat dataa, eivät kromia: ne erottavat tilat toisistaan ikoneissa ja renkaissa,
    // eivätkä käytä korostusväriä, joka on varattu linkeille, valinnoille ja fokukselle (BRAND.md §3).
    // Sama tila on aina samaa väriä issueissa ja projekteissa.

    /// Työn alla (keltainen).
    static let dataInProgress = Color(red: 0xF2 / 255, green: 0xC9 / 255, blue: 0x4C / 255)
    /// Katselmoitavana / projekti valmis (vihreä).
    static let dataReview = Color(red: 0x4C / 255, green: 0xB7 / 255, blue: 0x82 / 255)
    /// Shaping (violetti).
    static let dataShaping = Color(red: 0x8B / 255, green: 0x5C / 255, blue: 0xF6 / 255)
    /// Issue valmis ja projekti shapattu, eli "valmis seuraavaan vaiheeseen" (indigo).
    static let dataDone = Color(red: 0x5E / 255, green: 0x6A / 255, blue: 0xD2 / 255)

    static func color(_ status: IssueStatus) -> Color {
        switch status {
        case .backlog, .todo, .canceled: Color(nsColor: .tertiaryLabelColor)
        case .inProgress: dataInProgress
        case .inReview: dataReview
        case .done: dataDone
        }
    }

    static func color(_ status: ProjectStatus) -> Color {
        switch status {
        case .backlog, .canceled: Color(nsColor: .tertiaryLabelColor)
        case .shaping: dataShaping
        case .shaped: dataDone
        case .inProgress: dataInProgress
        case .done: dataReview
        }
    }

    // MARK: Ikonit

    /// Alueen oletusikoni, kun `icon` on tyhjä tai ei ole kelvollinen SF Symbol.
    static let defaultAreaSymbol = "square.grid.2x2"

    /// Tarkistetut ikonit: `NSImage`-haku tehdään kerran per nimi, ei jokaisella piirrolla.
    @MainActor private static var areaSymbols: [String: String] = [:]

    /// Alueen `icon`-kenttä on SF Symbol -nimi (esim. `pawprint`). Emojeja ei näytetä.
    @MainActor static func areaSymbol(_ icon: String) -> String {
        if let cached = areaSymbols[icon] { return cached }
        let name = icon.trimmingCharacters(in: .whitespaces)
        let symbol = !name.isEmpty && NSImage(systemSymbolName: name, accessibilityDescription: nil) != nil
            ? name : defaultAreaSymbol
        areaSymbols[icon] = symbol
        return symbol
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
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Theme.panelRadius, style: .continuous)
        content
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .background(Theme.panelBackground, in: shape)
            .clipShape(shape)
            .overlay(shape.strokeBorder(contrast == .increased ? Mak8rBrand.lineStrong : Theme.panelBorder,
                                       lineWidth: contrast == .increased ? 1 : 0.5))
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

// MARK: - Hover

/// Rivin hover- ja valintatausta. Korostus vaihtuu heti, ilman animaatiota, kaikissa listoissa samoin.
struct HoverRow: ViewModifier {
    var isSelected = false
    var hover: Color = Theme.hoverBackground
    var selection: Color = Theme.accentTint
    var cornerRadius: CGFloat = 6

    @State private var isHovered = false

    func body(content: Content) -> some View {
        content
            .background {
                let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                if isSelected {
                    shape.fill(selection)
                } else if isHovered {
                    shape.fill(hover)
                }
            }
            .onHover { hovering in
                var transaction = Transaction()
                transaction.disablesAnimations = true
                withTransaction(transaction) { isHovered = hovering }
            }
    }
}

extension View {
    /// Rivin hover-korostus (ks. `HoverRow`).
    func hoverRow(isSelected: Bool = false, hover: Color = Theme.hoverBackground,
                  selection: Color = Theme.accentTint, cornerRadius: CGFloat = 6) -> some View {
        modifier(HoverRow(isSelected: isSelected, hover: hover, selection: selection, cornerRadius: cornerRadius))
    }
}

// MARK: - Painikkeet

/// Ensisijainen painike: muste (ink) taustana ja onInk tekstinä, 500-paino, pyöristys md.
struct PrimaryButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(Mak8rBrand.sans(13, weight: .medium))
            .foregroundStyle(Mak8rBrand.onInk)
            .padding(.horizontal, 12)
            .padding(.vertical, 5)
            .background(Mak8rBrand.ink.opacity(configuration.isPressed ? 0.82 : 1),
                        in: RoundedRectangle(cornerRadius: Mak8rBrand.Radius.md, style: .continuous))
            .opacity(isEnabled ? 1 : 0.4)
            .contentShape(RoundedRectangle(cornerRadius: Mak8rBrand.Radius.md, style: .continuous))
    }
}

extension ButtonStyle where Self == PrimaryButtonStyle {
    /// Ensisijainen painike (ks. `PrimaryButtonStyle`).
    static var primary: PrimaryButtonStyle { PrimaryButtonStyle() }
}

/// Rivien ja listapainikkeiden painallus: korostus näkyy heti hiiren painalluksessa, ei vasta
/// vapautuksessa, ja katoaa ilman animaatiota. Ei muuta asettelua eikä fokusta.
struct RowButtonStyle: ButtonStyle {
    var cornerRadius: CGFloat = Mak8rBrand.Radius.sm

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .overlay {
                if configuration.isPressed {
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .fill(Theme.pressedOverlay)
                        .allowsHitTesting(false)
                }
            }
            .transaction { $0.disablesAnimations = true }
    }
}

extension ButtonStyle where Self == RowButtonStyle {
    /// Listarivin painike (ks. `RowButtonStyle`).
    static var row: RowButtonStyle { RowButtonStyle() }
}

extension Theme {
    /// Painetun rivin kerros hover- tai valintataustan päällä.
    static let pressedOverlay = Mak8rBrand.ink.opacity(0.06)
}
