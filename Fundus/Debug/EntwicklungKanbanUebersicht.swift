#if DEBUG
import AppKit

/// Vorschau-Szenarien des Strangs „Seitenleiste, Fällig, Suche“ (`-FundusKanban uebersicht…`), nach den Demo-Boards aus `EntwicklungKanban`:
/// `uebersicht` (Board mit gefüllter Seitenleiste), `uebersicht-karte` (dazu eine Karte offen), `uebersicht-suche` (Schnellsuche im
/// Board), `uebersicht-suche-leinwand` (Schnellsuche auf der Leinwand).
extension Entwicklung {
    static func szenarioKanbanUebersicht(_ app: AppModell, _ wert: String) async {
        guard ["uebersicht", "uebersicht-karte", "uebersicht-suche", "uebersicht-suche-leinwand"].contains(wert) else {
            return warne("-FundusKanban „\(wert)“: uebersicht|uebersicht-karte|uebersicht-suche|uebersicht-suche-leinwand")
        }
        uebersichtsDaten(app)
        await app.kanban.fertigGespeichert()
        if wert == "uebersicht-karte" {
            app.kanban.offeneKarte = app.kanban.board?.spalten[1].karten.first?.id
        }
        if wert.hasPrefix("uebersicht-suche") {
            if wert == "uebersicht-suche-leinwand" { app.verlasseKanban() }
            app.oeffnePalette()
            await pause(0.5)
            app.paletteText = wert == "uebersicht-suche" ? "Plakat" : "Moodboard"   // auf der Leinwand: wenige Treffer, beide Abschnitte im Bild
            if !(await warte("Treffer der Schnellsuche", 5) { !app.paletteTreffer.isEmpty }) { return }
        }
        await pause(1)
    }

    /// Fälliges, ein drittes Board und verknüpfte Ordner (einer fehlt) zu den beiden Demo-Boards. Der Stand der Ordner steht hier von
    /// Hand – sonst sähe man Anzahl und „fehlt“ erst mit dem Ordner-Strang; die Ordner gibt es wirklich (im Lauf-Ordner).
    private static func uebersichtsDaten(_ app: AppModell) {
        guard let ort = app.dbOrt?.appendingPathComponent("Beispieldateien/Kanban"), let buero = app.kanban.boards.last?.id else {
            return warne("-FundusKanban uebersicht: keine Bibliothek oder Boards")
        }
        let fm = FileManager.default
        func ordner(_ name: String, _ anzahl: Int?) -> KanbanVerweis {
            let url = ort.appendingPathComponent(name)
            if let anzahl {
                try? fm.createDirectory(at: url, withIntermediateDirectories: true)
                for i in 1...anzahl { fm.createFile(atPath: url.appendingPathComponent("Datei_\(i).txt").path, contents: Data()) }
            }
            return KanbanVerweis(pfad: url.path, istOrdner: true)
        }
        let projekt = ordner("Fernblick_Herbst", 34), motive = ordner("Motive_Herbst", 5), stand = ordner("Messestand_2027", 8)
        let fehlt = ordner("Angebote_2026", nil)
        var motiveNochmal = motive
        motiveNochmal.id = KanbanBoard.neueID()
        let datei = KanbanVerweis(pfad: ort.appendingPathComponent("Plakat_A3.pdf").path, istOrdner: false)
        app.kanban.aendere { b in
            b.verweise = [projekt]
            func haenge(_ titel: String, _ v: [KanbanVerweis]) {
                guard let k = b.spalten.flatMap(\.karten).first(where: { $0.titel.hasPrefix(titel) }) else { return warne("Karte „\(titel)“ fehlt") }
                b.aendere(karte: k.id) { $0.verweise = v }
            }
            haenge("Messestand", [stand])
            haenge("Plakat A3", [motive, datei])
            haenge("Angebot Modehaus", [fehlt])
            haenge("Motive gesichtet", [motiveNochmal])
        }
        func karte(_ titel: String, _ tage: Int) -> KanbanKarte {
            var k = KanbanKarte(titel: titel)
            k.faellig = KanbanFaellig.tag(Calendar.current.date(byAdding: .day, value: tage, to: Date()) ?? Date())
            return k
        }
        app.kanban.aendere(board: buero) { b in
            b.spalten[0].karten = [karte("Jahresordner 2027 anlegen", 3), karte("Rechnungen Dezember schreiben", 4)]
        }
        let messe = app.kanban.neuesBoard(.einfach, name: "Messe 2027")
        app.kanban.aendere(board: messe) { b in
            b.spalten[0].karten = [karte("Standfläche buchen", 20), karte("Hotel reservieren", 40)]
        }
        for v in [projekt, motive, motiveNochmal, stand] {
            app.kanban.verweisStand[v.id] = KanbanVerweisStand(anzahl: (try? fm.contentsOfDirectory(atPath: v.pfad))?.count)
        }
        app.kanban.verweisStand[fehlt.id] = KanbanVerweisStand(fehlt: true)
    }
}
#endif
