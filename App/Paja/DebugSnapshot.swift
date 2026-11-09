import AppKit
import SwiftUI

/// Kehitystyökalu: jos `PAJA_SNAPSHOT=/polku/kuva.png` on asetettu, sovellus piirtää ikkunansa
/// PNG-kuvaksi kahden sekunnin kuluttua ja sulkeutuu. Ei vaadi näytön tallennuslupaa, joten
/// ulkoasun voi tarkistaa skriptistä. `PAJA_APPEARANCE=dark|light` pakottaa teeman.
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
            NSApp.terminate(nil)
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
