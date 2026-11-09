import AppKit
import PajaCore
import SwiftUI

/// Kehitystyökalu: jos `PAJA_SNAPSHOT=/polku/kuva.png` on asetettu, sovellus piirtää ikkunansa
/// PNG-kuvaksi kahden sekunnin kuluttua ja sulkeutuu. Ei vaadi näytön tallennuslupaa, joten
/// ulkoasun voi tarkistaa skriptistä. `PAJA_APPEARANCE=dark|light` pakottaa teeman ja
/// `PAJA_SELECTION` (esim. `cycles`, `area-issues:SISU`) valitsee näkymän.
@MainActor
enum DebugSnapshot {
    static func scheduleIfRequested(model: AppModel) {
        let env = ProcessInfo.processInfo.environment
        switch env["PAJA_APPEARANCE"] {
        case "dark": NSApp.appearance = NSAppearance(named: .darkAqua)
        case "light": NSApp.appearance = NSAppearance(named: .aqua)
        default: break
        }
        guard let path = env["PAJA_SNAPSHOT"], !path.isEmpty else { return }
        Task { @MainActor in
            // `PAJA_SELECTION=cycles|shaping|projects|inbox|area-issues:KEY|area-projects:KEY|area-docs:KEY`
            // valitsee kuvattavan näkymän, kun alueet on ladattu.
            if let selection = env["PAJA_SELECTION"], !selection.isEmpty {
                // Alueet latautuvat käynnistyksessä: odotetaan niitä enintään sekunti.
                for _ in 0..<20 where model.areas.isEmpty { try? await Task.sleep(for: .milliseconds(50)) }
                if let item = sidebarItem(selection, areas: model.areas) { model.selection = item }
            }
            try? await Task.sleep(for: .seconds(2))
            if let window = NSApp.windows.first(where: { $0.isVisible && $0.contentView != nil }),
               let view = window.contentView?.superview {
                write(view, to: path)
            }
            // Lasisivupalkki on oma kerroksensa, jota ikkunan kaappaus ei näe: piirretään se erikseen.
            let sidebar = NSHostingView(rootView: SidebarView().environment(model).frame(width: 240, height: 720))
            let offscreen = NSWindow(contentRect: NSRect(x: -4000, y: 0, width: 240, height: 720),
                                     styleMask: [.borderless], backing: .buffered, defer: false)
            offscreen.contentView = sidebar
            offscreen.orderFrontRegardless()
            try? await Task.sleep(for: .milliseconds(500))
            write(sidebar, to: path.replacingOccurrences(of: ".png", with: "-sidebar.png"))
            // Ikkunan kaappaus jättää ikkunaa korkeamman vieritettävän sisällön tyhjäksi: piirretään
            // sisältöpaneeli myös erikseen (`-detail.png`).
            let detail = NSHostingView(rootView: DetailView(item: model.selection).environment(model)
                .background(Theme.panelBackground).frame(width: 1000, height: 700))
            let detailWindow = NSWindow(contentRect: NSRect(x: -6000, y: 0, width: 1000, height: 700),
                                        styleMask: [.borderless], backing: .buffered, defer: false)
            detailWindow.contentView = detail
            detailWindow.orderFrontRegardless()
            try? await Task.sleep(for: .milliseconds(800))
            write(detail, to: path.replacingOccurrences(of: ".png", with: "-detail.png"))
            NSApp.terminate(nil)
        }
    }

    private static func sidebarItem(_ text: String, areas: [PajaCore.Area]) -> SidebarItem? {
        let parts = text.split(separator: ":", maxSplits: 1).map(String.init)
        let area = parts.count == 2 ? areas.first { $0.key.caseInsensitiveCompare(parts[1]) == .orderedSame } : nil
        switch parts[0] {
        case "inbox": return .inbox
        case "myIssues": return .myIssues
        case "projects": return .projects
        case "shaping": return .shaping
        case "cycles": return .cycles
        case "area-issues": return area.map { .areaIssues($0.id) }
        case "area-projects": return area.map { .areaProjects($0.id) }
        case "area-docs": return area.map { .areaDocs($0.id) }
        default: return nil
        }
    }

    /// Piirtää näkymän kerrospuun (myös läpikuultavat materiaalit, jotka `cacheDisplay` ohittaa).
    private static func write(_ view: NSView, to path: String) {
        let scale = view.window?.backingScaleFactor ?? 2
        let size = view.bounds.size
        guard let layer = view.layer,
              let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width * scale),
                                         pixelsHigh: Int(size.height * scale), bitsPerSample: 8,
                                         samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                         colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0),
              let context = NSGraphicsContext(bitmapImageRep: rep)
        else { return }
        let cg = context.cgContext
        cg.scaleBy(x: scale, y: scale)
        if view.isFlipped {
            cg.translateBy(x: 0, y: size.height)
            cg.scaleBy(x: 1, y: -1)
        }
        layer.render(in: cg)
        try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
    }
}
