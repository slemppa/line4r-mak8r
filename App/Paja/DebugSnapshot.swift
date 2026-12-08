import AppKit
import PajaCore
import SwiftUI

/// Kehitystyökalu: jos `PAJA_SNAPSHOT=/polku/kuva.png` on asetettu, sovellus piirtää ikkunansa
/// PNG-kuvaksi kahden sekunnin kuluttua ja sulkeutuu. Ei vaadi näytön tallennuslupaa, joten
/// ulkoasun voi tarkistaa skriptistä. `PAJA_APPEARANCE=dark|light` pakottaa teeman ja
/// `PAJA_SELECTION` (esim. `cycles`, `area-issues:SISU`) valitsee näkymän, `PAJA_OPEN_ISSUE` avaa issuen
/// ja `PAJA_PALETTE` ⌘K-paletin. Sivupalkki, sisältö ja Asetukset kuvataan lisäksi omiin tiedostoihinsa. `PAJA_OPEN_PROJECT=<nimi>` avaa projektin ja `PAJA_OPEN_DOC=<otsikko>`
/// sen dokumentin kerran ennen kuvaa (ei jokaisella latauksella, jotta Takaisin toimii). `PAJA_KEYS` lähettää näppäinpainalluksia ennen kuvaa (ks. `type`).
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
            // `PAJA_OPEN_ISSUE=SISU-3` avaa issuenäkymän, `PAJA_PALETTE=<haku>` ⌘K-paletin.
            if let identifier = env["PAJA_OPEN_ISSUE"], !identifier.isEmpty,
               case .success(let issue) = await model.store.loadInBackground({ try $0.issue(identifier: identifier) }) {
                model.open(.issue(issue.id), backTitle: model.selectionTitle)
            }
            if let name = env["PAJA_OPEN_PROJECT"], !name.isEmpty {
                await openProject(named: name, doc: env["PAJA_OPEN_DOC"], model: model)
            }
            if env["PAJA_PALETTE"] != nil { model.isPaletteOpen = true }
            if let keys = env["PAJA_KEYS"], !keys.isEmpty {
                try? await Task.sleep(for: .seconds(1))
                await type(keys)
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
            // Asetukset-ikkunan Tietoja-välilehti (`-settings.png`).
            let settings = NSHostingView(rootView: SettingsView())
            let settingsWindow = NSWindow(contentRect: NSRect(x: -8000, y: 0, width: 420, height: 200),
                                          styleMask: [.borderless], backing: .buffered, defer: false)
            settingsWindow.contentView = settings
            settingsWindow.setContentSize(settings.fittingSize)
            settingsWindow.orderFrontRegardless()
            try? await Task.sleep(for: .milliseconds(500))
            write(settings, to: path.replacingOccurrences(of: ".png", with: "-settings.png"))
            // Auki oleva sheet estäisi lopetuksen.
            model.sheet = nil
            try? await Task.sleep(for: .milliseconds(300))
            exit(0)
        }
    }

    /// `PAJA_KEYS`: välilyönnein erotetut painallukset, jotka lähetetään ikkunalle sovelluksen
    /// sisällä (ei vaadi Accessibility-lupaa). Esim. `j j s 2`, `c text:Otsikko cmd-enter`, `esc`.
    private static func type(_ script: String) async {
        guard let window = NSApp.windows.first(where: { $0.isVisible && $0.contentView != nil }) else { return }
        window.makeKeyAndOrderFront(nil)
        /// Avoin sheet on oma ikkunansa; taustalla käynnistetyssä sovelluksessa se ei tule avaimeksi itsestään.
        func target() -> NSWindow {
            if let sheet = window.attachedSheet {
                if !sheet.isKeyWindow { sheet.makeKey() }
                return sheet
            }
            return NSApp.keyWindow ?? window
        }
        func send(_ chars: String, code: UInt16, flags: NSEvent.ModifierFlags = []) async {
            for kind in [NSEvent.EventType.keyDown, .keyUp] {
                let target = target()
                if let event = NSEvent.keyEvent(with: kind, location: .zero, modifierFlags: flags,
                                                timestamp: ProcessInfo.processInfo.systemUptime,
                                                windowNumber: target.windowNumber, context: nil, characters: chars,
                                                charactersIgnoringModifiers: chars, isARepeat: false, keyCode: code) {
                    // Komentonäppäimet ovat näppäinoikopolkuja: ne käsitellään kuten AppKit käsittelee
                    // oikean painalluksen (ikkunan performKeyEquivalent), muut jonon kautta.
                    if flags.contains(.command) {
                        if kind == .keyDown, !target.performKeyEquivalent(with: event) { NSApp.sendEvent(event) }
                    } else {
                        NSApp.postEvent(event, atStart: false)
                    }
                }
            }
            try? await Task.sleep(for: .milliseconds(350))
        }
        let codes: [Character: UInt16] = ["a": 0, "s": 1, "d": 2, "f": 3, "h": 4, "g": 5, "z": 6, "x": 7, "c": 8,
                                          "v": 9, "b": 11, "q": 12, "w": 13, "e": 14, "r": 15, "y": 16, "t": 17,
                                          "1": 18, "2": 19, "3": 20, "4": 21, "6": 22, "5": 23, "9": 25, "7": 26,
                                          "8": 28, "0": 29, "o": 31, "u": 32, "i": 34, "p": 35, "l": 37, "j": 38,
                                          "k": 40, "n": 45, "m": 46, " ": 49]
        for token in script.split(separator: " ") {
            switch token {
            case "enter": await send("\r", code: 36)
            case "cmd-enter": await send("\r", code: 36, flags: .command)
            case "esc": await send("\u{1b}", code: 53)
            case "tab": await send("\t", code: 48)
            case "wait": try? await Task.sleep(for: .seconds(1))
            case "cmd-k": await send("k", code: 40, flags: .command)
            default:
                if token.hasPrefix("text:") {
                    // Teksti syötetään suoraan aktiiviseen tekstikenttään; `_` = välilyönti.
                    let text = token.dropFirst(5).replacingOccurrences(of: "_", with: " ")
                    let responder = target().firstResponder
                    if let editor = responder as? NSTextView {
                        editor.insertText(text, replacementRange: editor.selectedRange())
                    } else {
                        FileHandle.standardError.write(Data("PAJA_KEYS: ei tekstikenttää (\(String(describing: responder)))\n".utf8))
                    }
                    try? await Task.sleep(for: .milliseconds(350))
                } else if let char = token.first, token.count == 1 {
                    await send(String(char), code: codes[Character(char.lowercased())] ?? 0)
                }
            }
        }
        try? await Task.sleep(for: .milliseconds(500))
    }

    private static func openProject(named name: String, doc title: String?, model: AppModel) async {
        let result = await model.store.loadInBackground { store -> ProjectDetail? in
            guard let row = try store.projectRows(areaId: nil).first(where: { $0.project.name == name }) else {
                return nil
            }
            return try store.projectDetail(id: row.id)
        }
        guard case .success(let detail?) = result else { return }
        model.open(.project(detail.project.id), backTitle: model.selectionTitle)
        if let title, let doc = detail.docs.first(where: { $0.title == title }) {
            model.open(.doc(doc, crumbs: ["Paja", detail.area.name, detail.project.name]),
                       backTitle: detail.project.name)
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
