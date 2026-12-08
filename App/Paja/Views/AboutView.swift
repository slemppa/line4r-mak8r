import AppKit
import SwiftUI

/// Asetukset-ikkuna (⌘,): Tietoja-välilehti, jossa Mak8r-lukitusmerkki ja linkki talon sivulle.
struct SettingsView: View {
    var body: some View {
        TabView {
            AboutPane()
                .tabItem { Label("About", systemImage: "info.circle") }
        }
        .tint(Theme.accent)
        .font(Theme.rowFont)
        .frame(width: 420)
    }
}

/// Sovelluksen ikoni, lukitusmerkki "Paja · Mak8r", versio ja `Mak8r-tuote`-linkki.
private struct AboutPane: View {
    private var version: String {
        let info = Bundle.main.infoDictionary
        let short = info?["CFBundleShortVersionString"] as? String ?? "–"
        let build = info?["CFBundleVersion"] as? String
        return build.map { "\(short) (\($0))" } ?? short
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Mak8rBrand.Space.s4) {
            HStack(spacing: Mak8rBrand.Space.s4) {
                Image(nsImage: NSApp.applicationIconImage)
                    .resizable()
                    .frame(width: 64, height: 64)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: Mak8rBrand.Space.s1) {
                    Mak8rLockup(product: "Paja")
                    Text("Version \(version)")
                        .font(Mak8rBrand.mono(11.5))
                        .foregroundStyle(Mak8rBrand.muted)
                        .textSelection(.enabled)
                }
            }
            Rectangle().fill(Mak8rBrand.line).frame(height: 1)
            Mak8rProductLink()
        }
        .padding(Mak8rBrand.Space.s5)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Mak8rBrand.surface)
    }
}

/// Lukitusmerkki "Tuote · Mak8r": tuotteen nimi musteella ja talon nimi pienempänä,
/// 8 korostusvärillä (vrt. mak8r-brand/logo/lockup-paja.svg).
struct Mak8rLockup: View {
    var product: String

    var body: some View {
        HStack(alignment: .lastTextBaseline, spacing: Mak8rBrand.Space.s2) {
            Text(product)
                .font(Mak8rBrand.sans(28, weight: .semibold))
                .kerning(-0.025 * 28)
                .foregroundStyle(Mak8rBrand.ink)
            Text("Mak\(Text("8").foregroundStyle(Theme.accent))r")
                .font(Mak8rBrand.sans(13, weight: .medium))
                .foregroundStyle(Mak8rBrand.muted)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(product) · Mak8r")
    }
}

/// `Mak8r-tuote`-linkki osoitteeseen https://mak8r.fi: korostusväri, alleviivaus vain hoverissa.
struct Mak8rProductLink: View {
    @State private var isHovered = false

    var body: some View {
        Link("A Mak8r product", destination: URL(string: "https://mak8r.fi")!)
            .font(Theme.rowFont)
            .foregroundStyle(Theme.accent)
            .underline(isHovered)
            .onHover { isHovered = $0 }
    }
}
