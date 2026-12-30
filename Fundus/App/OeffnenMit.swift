import AppKit
import UniformTypeIdentifiers

/// Menü „Öffnen mit“ am Mauszeiger: die Programme, die macOS für die Datei kennt, dazu „Andere …“. Erst beim Klick ermittelt,
/// nicht bei jedem Zeichnen einer Karte.
@MainActor
final class OeffnenMit: NSObject {
    private static let ziel = OeffnenMit()
    private var datei: URL?

    static func zeige(_ datei: URL) {
        ziel.datei = datei
        let menue = NSMenu()
        let ws = NSWorkspace.shared
        let standard = ws.urlForApplication(toOpen: datei)
        func name(_ app: URL) -> String { FileManager.default.displayName(atPath: app.path) }
        func eintrag(_ app: URL, _ titel: String) {
            let item = NSMenuItem(title: titel, action: #selector(oeffne(_:)), keyEquivalent: "")
            item.target = ziel
            item.representedObject = app
            let bild = ws.icon(forFile: app.path)
            bild.size = NSSize(width: 16, height: 16)
            item.image = bild
            menue.addItem(item)
        }
        if let standard {
            eintrag(standard, name(standard) + " (Standard)")
            menue.addItem(.separator())
        }
        var gezeigt = Set(standard.map { [name($0)] } ?? [])   // dasselbe Programm liegt oft mehrfach herum
        for app in ws.urlsForApplications(toOpen: datei).sorted(by: { name($0).localizedStandardCompare(name($1)) == .orderedAscending })
        where gezeigt.insert(name(app)).inserted {
            eintrag(app, name(app))
        }
        if menue.items.last?.isSeparatorItem == false { menue.addItem(.separator()) }
        let andere = NSMenuItem(title: "Andere …", action: #selector(waehle), keyEquivalent: "")
        andere.target = ziel
        menue.addItem(andere)
        menue.popUp(positioning: nil, at: NSEvent.mouseLocation, in: nil)
    }

    @objc private func oeffne(_ item: NSMenuItem) {
        guard let app = item.representedObject as? URL else { return }
        oeffne(mit: app)
    }

    @objc private func waehle() {
        let panel = NSOpenPanel()
        panel.directoryURL = URL(fileURLWithPath: "/Applications", isDirectory: true)
        panel.allowedContentTypes = [.application]
        panel.prompt = "Öffnen"
        if panel.runModal() == .OK, let app = panel.url { oeffne(mit: app) }
    }

    private func oeffne(mit app: URL) {
        guard let datei else { return }
        NSWorkspace.shared.open([datei], withApplicationAt: app, configuration: NSWorkspace.OpenConfiguration()) { _, fehler in
            guard fehler != nil else { return }
            DispatchQueue.main.async { AppModell.shared?.exportMeldung = "Die Datei ließ sich damit nicht öffnen." }
        }
    }
}
