#if DEBUG
import AppKit

/// Vorschau-Szenarien des Strangs „Board auf der Leinwand“, nach den Demo-Boards aus `EntwicklungKanban`:
/// `platz` (Herbst-Kampagne groß, Büro als Pille, eine Verbindung), `platz-ziehen` (Karte mitten im Zug),
/// `platz-wahl` (Board-Wahl am Dock), `platz-export` (Bild-Export der Leinwand nach `/private/tmp/fundus-leinwand/export.png`; „Büro“ ist dabei gelöscht: Platzhalter).
extension Entwicklung {
    static func szenarioKanbanLeinwand(_ app: AppModell, _ wert: String) async {
        guard ["platz", "platz-ziehen", "platz-wahl", "platz-export"].contains(wert) else {
            return warne("-FundusKanban „\(wert)“: platz|platz-ziehen|platz-wahl|platz-export")
        }
        guard let herbst = app.kanban.boards.first(where: { $0.name == "Herbst-Kampagne" }),
              let buero = app.kanban.boards.first(where: { $0.name == "Büro" }) else { return warne("-FundusKanban platz: Boards fehlen") }
        app.kanban.aendere(board: buero.id) { b in
            for t in ["Rechnung schreiben", "Server-Backup prüfen", "Druckerei anrufen", "Ablage sortieren", "Termin Steuerbüro"] {
                b.neueKarte(t, in: b.spalten[0].id)
            }
        }
        // Freie Stelle rechts neben dem Inhalt der Demo-Leinwand
        let rechts = app.eintraege.map { $0.x + $0.breite }.max() ?? 0
        let datei = app.eintraege.filter(\.istDatei).max { $0.x + $0.breite < $1.x + $1.breite }
        let mitte = CGPoint(x: rechts + 500, y: (datei?.y ?? 100) + 150)
        func lege(_ b: KanbanBoard, um p: CGPoint) async -> Int? {
            let vorher = Set(app.eintraege.map(\.id))
            app.zoom = 1
            app.schwenk = CGSize(width: app.leinwandGroesse.width / 2 - p.x, height: app.leinwandGroesse.height / 2 - p.y)
            app.legeBoardAufLeinwand(b.id)
            await pause(0.6)
            return app.eintraege.first { !vorher.contains($0.id) }?.id
        }
        guard let gross = await lege(herbst, um: mitte), let klein = await lege(buero, um: CGPoint(x: mitte.x, y: mitte.y + 290)),
              let e = app.eintraege.first(where: { $0.id == gross })
        else { return warne("-FundusKanban platz: Board ließ sich nicht ablegen") }
        app.formeKarte(klein, CGRect(x: e.x, y: e.y + e.hoehe + 60, width: 170, height: 40))
        app.sichereKarteRahmen(klein)
        if let datei {
            app.verbindungModusUmschalten()
            app.objektGetippt(.karte(datei.id)); app.objektGetippt(.karte(gross))
            app.verbindungAbbrechen()
        }
        app.zoom = 0.75
        app.schwenk = CGSize(width: app.leinwandGroesse.width * 0.58 - (e.x + e.breite / 2) * 0.75,
                             height: app.leinwandGroesse.height * 0.5 - (e.y + e.hoehe / 2 + 40) * 0.75)
        app.einzelAuswahl(.karte(gross))
        await pause(1)
        if wert == "platz-wahl" { app.auswahl = nil; app.markierung = []; app.zeigeBoardWahl = true; await pause(1) }
        if wert == "platz-ziehen" { await haengeLeinwandKarte(app, objekt: gross, board: herbst) }
        if wert == "platz-export" { app.kanban.loesche(board: buero.id); await pause(0.8); exportiereProbe(app) }
    }

    /// Maus drücken und ziehen, ohne loszulassen: „Plakat A3“ hängt am Ende von „Beim Kunden“.
    private static func haengeLeinwandKarte(_ app: AppModell, objekt: Int, board: KanbanBoard) async {
        NSApp.activate(ignoringOtherApps: true)
        await pause(0.5)
        guard let fenster = app.fensterBezug.fenster, let inhalt = fenster.contentView, let g = BoardObjekt.lageImFenster[objekt],
              let e = app.eintraege.first(where: { $0.id == objekt }) else { return warne("-FundusKanban platz-ziehen: keine Lage") }
        let lage = BoardMass.lage(board, groesse: CGSize(width: e.breite, height: e.hoehe))
        guard lage.count > 2, let von = lage[1].karten.first?.rahmen, let letzte = lage[2].karten.last?.rahmen else {
            return warne("-FundusKanban platz-ziehen: Karten fehlen")
        }
        let s = g.width / e.breite
        let start = CGPoint(x: von.midX, y: von.midY), ende = CGPoint(x: letzte.midX + 30, y: letzte.maxY + 30)
        for i in 0...12 {
            let t = CGFloat(i) / 12
            let p = CGPoint(x: g.minX + (start.x + (ende.x - start.x) * t) * s, y: g.minY + (start.y + (ende.y - start.y) * t) * s)
            NSEvent.mouseEvent(with: i == 0 ? .leftMouseDown : .leftMouseDragged, location: NSPoint(x: p.x, y: inhalt.bounds.height - p.y),
                               modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: fenster.windowNumber,
                               context: nil, eventNumber: 0, clickCount: 1, pressure: 1).map { NSApp.postEvent($0, atStart: false) }
            await pause(0.05)
        }
        await pause(0.8)
    }

    private static func exportiereProbe(_ app: AppModell) {
        app.auswahl = nil; app.markierung = []
        guard let r = app.inhaltRechteck(), let d = LeinwandExport.bild(app, rect: r.insetBy(dx: -48, dy: -48), skala: 1, schema: .dark) else {
            return warne("-FundusKanban platz-export: Export fehlgeschlagen")
        }
        let ziel = URL(fileURLWithPath: "/private/tmp/fundus-leinwand/export.png")
        try? FileManager.default.createDirectory(at: ziel.deletingLastPathComponent(), withIntermediateDirectories: true)
        do { try d.write(to: ziel) } catch { warne("-FundusKanban platz-export: \(error.localizedDescription)") }
    }
}
#endif
