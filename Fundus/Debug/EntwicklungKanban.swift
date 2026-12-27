#if DEBUG
import AppKit

/// `-FundusKanban board|karte|leinwand|ziehen`: zwei ausgedachte Boards anlegen; `board` zeigt das erste, `karte` öffnet darin eine Karte,
/// `leinwand` bleibt auf der Leinwand (nur die Reiter kommen dazu), `ziehen` hält eine Karte mitten im Zug fest. Die Demo-Bibliothek selbst bleibt ohne Boards.
extension Entwicklung {
    static func szenarioKanban(_ app: AppModell, _ wert: String) async {
        // Je Strang eigene Werte: „ordner…“, „uebersicht…“, „platz…“ (siehe EntwicklungKanban<Strang>.swift).
        let strang = ["ordner", "uebersicht", "platz"].first(where: wert.hasPrefix)
        guard strang != nil || ["board", "karte", "leinwand", "ziehen"].contains(wert) else {
            return warne("-FundusKanban „\(wert)“: board|karte|leinwand|ziehen|ordner…|uebersicht…|platz…")
        }
        let tag = { (n: Int) in KanbanFaellig.tag(Date().addingTimeInterval(Double(n) * 86400)) }
        let id = app.kanban.neuesBoard(.kunde, name: "Herbst-Kampagne")
        app.kanban.betrete(id)
        var offen: String?
        app.kanban.aendere { b in
            let kunde = KanbanLabel(name: "Kunde", farbe: 4), druck = KanbanLabel(name: "Druck", farbe: 3), web = KanbanLabel(name: "Web", farbe: 1)
            b.labels = [kunde, druck, web]
            func karte(_ s: Int, _ titel: String, _ labels: [KanbanLabel] = [], faellig: Int? = nil, notiz: String = "") {
                var k = KanbanKarte(titel: titel)
                k.labels = Set(labels.map(\.id)); k.faellig = faellig.map(tag); k.notiz = notiz
                b.spalten[s].karten.append(k)
                if !notiz.isEmpty, offen == nil { offen = k.id }
            }
            karte(0, "Messestand: Rückwand gestalten", [druck], faellig: 12)
            karte(0, "Social-Reihe Herbstmode", [web])
            karte(0, "Folie fürs Schaufenster anfragen", faellig: 6)
            karte(1, "Plakat A3 – Variante B", [druck], faellig: 2,
                  notiz: "Hintergrund dunkler, Logo größer.\n- [x] Schrift getauscht\n- [ ] Druckdaten prüfen\n- [ ] Proof bestellen")
            karte(1, "Banner fürs Web", [web])
            karte(1, "Logo: Symbol vergrößern")
            karte(2, "Konzept v3 – Freigabe einholen", [kunde], faellig: -2)
            karte(2, "Angebot Modehaus nachfassen", [kunde], faellig: 4)
            karte(3, "Briefing abgelegt", faellig: -20)
            karte(3, "Motive gesichtet")
            karte(3, "Moodboard abgestimmt", [kunde])
        }
        app.kanban.betrete(nil)
        app.kanban.neuesBoard(.einfach, name: "Büro")
        if wert != "leinwand", strang != "platz" { app.zeigeKanban(id) }
        if wert == "karte" { app.kanban.offeneKarte = offen }
        await app.kanban.fertigGespeichert()
        await pause(1)
        if wert == "ziehen" { await haengeKarteAnDenZeiger(app) }
        switch strang {
        case "ordner": await szenarioKanbanOrdner(app, wert)
        case "uebersicht": await szenarioKanbanUebersicht(app, wert)
        case "platz": await szenarioKanbanLeinwand(app, wert)
        default: break
        }
    }

    /// Maus drücken und ziehen, ohne loszulassen: die Karte „Plakat A3“ hängt über „Beim Kunden“.
    private static func haengeKarteAnDenZeiger(_ app: AppModell) async {
        NSApp.activate(ignoringOtherApps: true)
        await pause(0.5)
        guard let fenster = app.fensterBezug.fenster, let inhalt = fenster.contentView, let board = app.kanban.board,
              let ursprung = app.kanban.rahmen["board"]?.origin, let von = app.kanban.rahmen[board.spalten[1].karten[0].id],
              let ziel = app.kanban.rahmen["s" + board.spalten[2].id] else { return warne("-FundusKanban ziehen: keine Lage gemeldet") }
        let start = CGPoint(x: von.midX, y: von.midY), ende = CGPoint(x: ziel.midX + 20, y: ziel.minY + 190)
        for i in 0...12 {
            let t = CGFloat(i) / 12
            let p = CGPoint(x: start.x + (ende.x - start.x) * t, y: start.y + (ende.y - start.y) * t)
            NSEvent.mouseEvent(with: i == 0 ? .leftMouseDown : .leftMouseDragged,
                               location: NSPoint(x: ursprung.x + p.x, y: inhalt.bounds.height - (ursprung.y + p.y)), modifierFlags: [],
                               timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: fenster.windowNumber, context: nil,
                               eventNumber: 0, clickCount: 1, pressure: 1).map { NSApp.postEvent($0, atStart: false) }
            await pause(0.05)
        }
        await pause(0.8)
    }
}
#endif
