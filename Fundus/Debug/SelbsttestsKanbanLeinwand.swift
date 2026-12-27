#if DEBUG
import AppKit
import SwiftUI

/// Selbsttests des Strangs „Board auf der Leinwand“. Alles auf einer freien Stelle weit neben den Demo-Karten; Testboard und
/// Testobjekte werden wieder entfernt.
extension Selbsttests {
    static func gruppeKanbanLeinwand() {
        leinwandBoardRechnung()
        leinwandBoardGesten()
        leinwandBoardBestand()
        leinwandBoardWiderrufen()
        leinwandBoardAusschluesse()
    }

    @MainActor private static func lbWarte(_ s: Double) async { try? await Task.sleep(nanoseconds: UInt64(s * 1e9)) }

    @MainActor private static func lbEintrag(_ id: Int) -> Eintrag? { kontext.app.eintraege.first { $0.id == id } }

    /// Testboard „Offen: Zugprobe · In Arbeit: Ziel“ (plus Fertig-Spalte).
    @MainActor private static func lbBoard() -> (board: String, probe: String, ziel: String, spalten: [String]) {
        let k = kontext.app.kanban
        let id = k.neuesBoard(.einfach, name: "Leinwandprobe")
        var probe = "", ziel = "", spalten: [String] = []
        k.aendere(board: id) { b in
            b.neueKarte("Ziel", in: b.spalten[1].id)
            b.neueKarte("Zugprobe", in: b.spalten[0].id)
            probe = b.spalten[0].karten[0].id
            ziel = b.spalten[1].karten[0].id
            spalten = b.spalten.map(\.id)
        }
        return (id, probe, ziel, spalten)
    }

    @MainActor private static func lbKarten(_ board: String, _ spalte: Int) -> [String] {
        kontext.app.kanban.boards.first { $0.id == board }?.spalten[spalte].karten.map(\.id) ?? []
    }

    /// Legt das Board in den Ausschnitt und wartet auf die Karte (nil = kam nicht).
    @MainActor private static func lbLege(_ board: String) async -> Int? {
        let app = kontext.app
        let vorher = Set(app.eintraege.map(\.id))
        app.legeBoardAufLeinwand(board)
        for _ in 0..<40 {
            await lbWarte(0.05)
            if let neu = app.eintraege.first(where: { !vorher.contains($0.id) }) { return neu.id }
        }
        return nil
    }

    @MainActor private static func lbRaeumeAuf(_ objekte: [Int], _ boards: [String]) async {
        let app = kontext.app
        for id in objekte { if let e = lbEintrag(id) { app.entferne(e) } }
        for b in boards { app.kanban.loesche(board: b) }
        app.auswahl = nil; app.markierung = []
        await app.kanban.fertigGespeichert()
        await lbWarte(0.4)
    }

    // MARK: Gesten

    private static func leinwandBoardGesten() {
        registriere("Leinwand-Board/Gesten: Karte ziehen lässt das Objekt liegen, Kopf ziehen lässt die Karten stehen, Doppelklick öffnet (Zoom 1, 0,6, 0,25, 4)") {
            let app = kontext.app
            guard let fenster = app.fensterBezug.fenster, let inhalt = fenster.contentView else { return "kein Fenster" }
            NSApp.activate(ignoringOtherApps: true)
            fenster.makeKeyAndOrderFront(nil)
            let kamera = (app.zoom, app.schwenk)
            var f: [String] = [], ohneFokus = false

            @MainActor func maus(_ typ: NSEvent.EventType, _ p: CGPoint, klicks: Int = 1) {
                let ort = NSPoint(x: p.x, y: inhalt.bounds.height - p.y)
                NSEvent.mouseEvent(with: typ, location: ort, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                   windowNumber: fenster.windowNumber, context: nil, eventNumber: 0, clickCount: klicks,
                                   pressure: typ == .leftMouseUp ? 0 : 1).map { NSApp.postEvent($0, atStart: false) }
            }
            @MainActor func vorne() async {
                if !fenster.isKeyWindow { NSApp.activate(ignoringOtherApps: true); fenster.makeKeyAndOrderFront(nil); await lbWarte(0.5) }
                if !fenster.isKeyWindow { ohneFokus = true }
            }
            @MainActor func ziehe(_ von: CGPoint, _ nach: CGPoint) async {
                await vorne()
                maus(.leftMouseDown, von); await lbWarte(0.15)
                for i in 1...12 {
                    let t = CGFloat(i) / 12
                    maus(.leftMouseDragged, CGPoint(x: von.x + (nach.x - von.x) * t, y: von.y + (nach.y - von.y) * t))
                    await lbWarte(0.04)
                }
                maus(.leftMouseUp, nach); await lbWarte(0.6)
            }

            for zoom in [1.0, 0.6, 0.25, 4.0] {
                let z = "Zoom \(zoom): "
                let t = lbBoard()
                app.zoom = zoom; app.schwenk = CGSize(width: -30_000 * zoom, height: -30_000 * zoom)
                await lbWarte(0.3)
                guard let id = await lbLege(t.board), let e = lbEintrag(id) else { f.append(z + "kein Objekt"); await lbRaeumeAuf([], [t.board]); continue }
                app.auswahl = nil; app.markierung = []
                // Die Grenze der ersten beiden Spalten, etwas unter dem Kopf, in die Mitte holen (bei 400 % passt nicht alles ins Fenster).
                app.schwenk = CGSize(width: app.leinwandGroesse.width / 2 - (e.x + e.breite / 3) * zoom,
                                     height: app.leinwandGroesse.height / 2 - (e.y + 70) * zoom)
                await lbWarte(0.8)
                guard let g = BoardObjekt.lageImFenster[id] else { f.append(z + "keine Lage gemeldet"); await lbRaeumeAuf([id], [t.board]); continue }
                if abs(g.width - e.breite * zoom) > e.breite * zoom * 0.03 { f.append(z + "Objekt \(Int(g.width)) pt breit statt \(Int(e.breite * zoom))") }
                /// Punkt im Objekt (Leinwandmaß) → Fenster.
                @MainActor func punkt(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
                    let g = BoardObjekt.lageImFenster[id] ?? .zero, s = g.width / (lbEintrag(id)?.breite ?? 1)
                    return CGPoint(x: g.minX + x * s, y: g.minY + y * s)
                }
                @MainActor func mitte(_ karte: String) -> CGPoint? {
                    guard let b = app.kanban.boards.first(where: { $0.id == t.board }), let e = lbEintrag(id) else { return nil }
                    return BoardMass.lage(b, groesse: CGSize(width: e.breite, height: e.hoehe)).flatMap(\.karten)
                        .first { $0.karte.id == karte }.map { punkt($0.rahmen.midX, $0.rahmen.midY) }
                }
                let spalte = BoardMass.spaltenBreite(3, breite: e.breite)
                let zielUnten = punkt(BoardMass.rand + spalte * 1.5 + BoardMass.luecke, e.hoehe - 30)

                // 1) Karte in die Nachbarspalte, ans Ende
                guard let von = mitte(t.probe) else { f.append(z + "Karte nicht in der Lage"); await lbRaeumeAuf([id], [t.board]); continue }
                await ziehe(von, zielUnten)
                if lbKarten(t.board, 1) != [t.ziel, t.probe] { f.append(z + "Karte nicht ans Ende der Nachbarspalte gezogen") }
                if let n = lbEintrag(id), n.x != e.x || n.y != e.y { f.append(z + "Objekt beim Kartenzug verschoben (\(Int(n.x - e.x)), \(Int(n.y - e.y)))") }

                // 2) vor die andere Karte
                if let von2 = mitte(t.probe), let davor = mitte(t.ziel) {
                    await ziehe(von2, CGPoint(x: davor.x, y: davor.y - 6 * zoom))
                    if lbKarten(t.board, 1) != [t.probe, t.ziel] { f.append(z + "Karte nicht vor die andere gezogen") }
                }

                // 3) Kopf: das ganze Objekt, die Karten bleiben
                app.auswahl = nil; app.markierung = []
                let boardVorher = app.kanban.boards.first { $0.id == t.board }
                if let e1 = lbEintrag(id) {
                    let start = punkt(BoardMass.rand + spalte + 20, BoardMass.kopf / 2)
                    await ziehe(start, CGPoint(x: start.x + 90, y: start.y + 60))
                    if let e2 = lbEintrag(id) {
                        let dx = (e2.x - e1.x) * zoom, dy = (e2.y - e1.y) * zoom   // Andocken darf ein paar Punkte nachhelfen
                        if abs(dx - 90) > 14 || abs(dy - 60) > 14 { f.append(z + "Kopfzug bewegt das Objekt um \(Int(dx))/\(Int(dy)) statt 90/60") }
                    }
                    if app.kanban.boards.first(where: { $0.id == t.board }) != boardVorher { f.append(z + "Kopfzug ändert das Board") }
                }

                // 4) Einfacher Klick auf eine Karte wählt das Objekt, Doppelklick öffnet die Karte im Board
                if zoom == 1 {
                    app.auswahl = nil; app.markierung = []
                    await lbWarte(0.6)
                    if let p = mitte(t.ziel) {
                        await vorne()
                        maus(.leftMouseDown, p); await lbWarte(0.05); maus(.leftMouseUp, p); await lbWarte(1.0)
                        if app.auswahl != .karte(id) { f.append(z + "Klick auf eine Karte wählt das Objekt nicht") }
                        if app.kanbanAktiv { f.append(z + "einfacher Klick öffnet schon das Board") }
                        for klicks in [1, 2] {
                            maus(.leftMouseDown, p, klicks: klicks); await lbWarte(0.04)
                            maus(.leftMouseUp, p, klicks: klicks); await lbWarte(0.06)
                        }
                        await lbWarte(1.0)
                        if app.aktivesKanban != t.board || app.kanban.offeneKarte != t.ziel {
                            f.append(z + "Doppelklick auf eine Karte: Board \(app.aktivesKanban == t.board), Karte \(app.kanban.offeneKarte == t.ziel)")
                        }
                        app.verlasseKanban()
                        await lbWarte(0.8)
                    }
                    // Doppelklick auf den Kopf und „Board öffnen“ (rechts im Kopf) zeigen das Board
                    for (name, x, klickfolge) in [("Doppelklick auf den Kopf", BoardMass.rand + spalte + 20, [1, 2]),
                                                  ("„Board öffnen“", e.breite - 50, [1])] {
                        app.auswahl = nil; app.markierung = []
                        await lbWarte(0.6)
                        let k = punkt(x, BoardMass.kopf / 2)
                        await vorne()
                        for klicks in klickfolge {
                            maus(.leftMouseDown, k, klicks: klicks); await lbWarte(0.04)
                            maus(.leftMouseUp, k, klicks: klicks); await lbWarte(0.06)
                        }
                        await lbWarte(1.0)
                        if app.aktivesKanban != t.board { f.append(z + "\(name) öffnet das Board nicht") }
                        app.verlasseKanban()
                        await lbWarte(0.8)
                    }
                    // Verbinden: Ein Klick auf eine Karte wählt das Objekt als Ende, Ziehen verschiebt dort keine Karte
                    app.auswahl = nil; app.markierung = []
                    app.verbindungModusUmschalten()
                    await lbWarte(0.4)
                    let stand = app.kanban.boards.first { $0.id == t.board }
                    if let p = mitte(t.ziel) {
                        await vorne()
                        maus(.leftMouseDown, p); await lbWarte(0.05); maus(.leftMouseUp, p); await lbWarte(1.0)
                        if app.verbindeVon != .karte(id) { f.append(z + "Verbinden: Klick auf eine Karte nimmt das Objekt nicht") }
                    }
                    if app.kanban.boards.first(where: { $0.id == t.board }) != stand { f.append(z + "Verbinden ändert das Board") }
                    app.verbindungAbbrechen()
                }
                await lbRaeumeAuf([id], [t.board])
            }
            app.zoom = kamera.0; app.schwenk = kamera.1
            if !f.isEmpty && ohneFokus { f.append("Testfenster war nicht im Vordergrund (Mac gerade in Benutzung?) – bitte erneut starten") }
            return f.isEmpty ? nil : f.joined(separator: "; ")
        }
    }

    // MARK: Rechnung

    private static func leinwandBoardRechnung() {
        registriere("Leinwand-Board/Rechnung: Lage in den Grenzen, „+ n weitere“, Ziel unter der letzten sichtbaren Karte, Pille") {
            var f: [String] = []
            var b = KanbanVorlage.einfach.board(name: "Rechnung")
            for i in (1...20).reversed() { b.neueKarte("Karte \(i)", in: b.spalten[0].id) }
            b.neueKarte("Allein", in: b.spalten[1].id)
            let g = CGSize(width: 560, height: 260)
            let lage = BoardMass.lage(b, groesse: g)
            let voll = lage[0]
            if voll.karten.isEmpty || voll.verdeckt.isEmpty || voll.karten.count + voll.verdeckt.count != 20 {
                f.append("volle Spalte: \(voll.karten.count) sichtbar, \(voll.verdeckt.count) verdeckt")
            }
            for s in lage {
                if !CGRect(origin: .zero, size: g).contains(s.rahmen) { f.append("Spalte außerhalb: \(s.rahmen)") }
                for k in s.karten where k.rahmen.maxY > s.rahmen.maxY - (s.verdeckt.isEmpty ? 0 : BoardMass.mehrZeile) { f.append("Karte ragt heraus") }
            }
            let probe = lage[1].karten.first?.karte.id ?? ""
            let unten = BoardMass.ziel(CGPoint(x: voll.rahmen.midX, y: voll.rahmen.maxY - 2), karte: probe, board: b, groesse: g)
            if unten != KanbanZiel(spalte: voll.spalte.id, vor: voll.verdeckt.first?.id) { f.append("Ziel unten ist nicht „vor der ersten verdeckten“") }
            if BoardMass.ziel(CGPoint(x: 100, y: 900), karte: probe, board: b, groesse: g) != nil { f.append("Ziel weit außerhalb ist nicht nil") }
            if !BoardMass.istPille(spalten: 3, groesse: CGSize(width: 170, height: 40)) { f.append("170 × 40 ist keine Pille") }
            if BoardMass.istPille(spalten: 3, groesse: BoardMass.startgroesse(b)) { f.append("Startgröße ist eine Pille") }
            return f.isEmpty ? nil : f.joined(separator: "; ")
        }
    }

    // MARK: Bestand (Laden, Öffnen, Löschen, doppelt)

    private static func leinwandBoardBestand() {
        registriere("Leinwand-Board/Bestand: Laden mit umgeschriebener Kategorie, keine Datei, Öffnen, zweimal ablegen, Gesundheits-Check, Löschen lässt das Board") {
            let app = kontext.app
            guard let ablage = app.ablage else { return "keine Ablage" }
            let t = lbBoard()
            var f: [String] = []
            app.gesundheit = nil
            app.starteGesundheitsCheck()
            for _ in 0..<100 { if app.gesundheit?.linksGeprueft == true { break }; await lbWarte(0.05) }
            let vorher = app.gesundheit
            guard let a = await lbLege(t.board), let b = await lbLege(t.board), let e = lbEintrag(a) else {
                await lbRaeumeAuf([], [t.board]); return "Board ließ sich nicht zweimal ablegen"
            }
            await lbWarte(0.3)
            if e.kanbanID != t.board || e.istDatei || e.istOrdnerRef || e.istWeblink { f.append("Eintrag: falsche Art oder Kennung") }

            app.gesundheit = nil
            app.starteGesundheitsCheck()
            for _ in 0..<100 { if app.gesundheit?.linksGeprueft == true { break }; await lbWarte(0.05) }
            if let g = app.gesundheit, let v = vorher {
                if g.fehlende.map(\.id) != v.fehlende.map(\.id) { f.append("Gesundheits-Check meldet Board-Objekte als fehlend") }
                if g.dubletten.map({ $0.map(\.id) }) != v.dubletten.map({ $0.map(\.id) }) { f.append("Gesundheits-Check meldet Dubletten") }
                if g.ohneLesezeichen != v.ohneLesezeichen { f.append("Gesundheits-Check will Board-Objekte absichern") }
            } else { f.append("Gesundheits-Check kam nicht") }
            app.gesundheit = nil

            // Eine ältere Fassung kennt „kanban“ nicht: Kategorie umgeschrieben, als defekt markiert
            kontext.db.schreibe("UPDATE eintrag SET kategorie='sonstiges', zustand='defekt' WHERE id=?", [.ganz(a)])
            let geladen = await ablage.ladeBoard(app.aktivBoard).eintraege.first { $0.id == a }
            if geladen?.kategorie != .kanban || geladen?.zustand != "ok" || geladen?.istDatei != false {
                f.append("Laden nach Umschreiben: \(geladen?.kategorie.rawValue ?? "fehlt"), \(geladen?.zustand ?? "-")")
            }
            Ablage.repariereBoardKarten(kontext.db)   // läuft beim Öffnen der Sammlung: auch die SQL-Filter sehen wieder ein Board
            let roh = kontext.db.lies("SELECT kategorie || ' ' || zustand FROM eintrag WHERE id=?", [.ganz(a)], { $0.text(0) }).first
            if roh != "kanban ok" { f.append("Reparatur beim Öffnen: \(roh ?? "-")") }

            app.oeffne(e)
            if app.aktivesKanban != t.board { f.append("Öffnen zeigt das Board nicht") }
            app.verlasseKanban()
            if lbEintrag(a)?.defekt == true { f.append("Öffnen markiert das Objekt als defekt") }

            app.entferne(e)
            await lbWarte(0.3)
            if !app.kanban.boards.contains(where: { $0.id == t.board }) || lbKarten(t.board, 0) != [t.probe] { f.append("Objekt löschen ändert das Board") }
            app.rueckgaengig()
            await lbWarte(0.5)
            if lbEintrag(a)?.kanbanID != t.board { f.append("Widerrufen bringt das Objekt nicht zurück") }

            // Board gelöscht: das Objekt bleibt (Platzhalter), Öffnen tut nichts
            app.kanban.loesche(board: t.board)
            await lbWarte(0.3)
            if let n = lbEintrag(b) { app.oeffne(n) } else { f.append("Objekt verschwindet mit dem Board") }
            if app.kanbanAktiv || lbEintrag(b)?.defekt == true { f.append("Öffnen ohne Board: Ansicht gewechselt oder defekt") }
            app.verlasseKanban()
            await lbRaeumeAuf([a, b], [])
            return f.isEmpty ? nil : f.joined(separator: "; ")
        }
    }

    // MARK: Widerrufen

    private static func leinwandBoardWiderrufen() {
        registriere("Leinwand-Board/Widerrufen: Kartenzug in der richtigen Reihenfolge mit Leinwand-Schritten, ohne spätere Board-Änderungen") {
            let app = kontext.app
            let t = lbBoard()
            guard let id = await lbLege(t.board), let e = lbEintrag(id) else { await lbRaeumeAuf([], [t.board]); return "kein Objekt" }
            var f: [String] = []
            @MainActor func schiebe(_ x: Double) async {
                app.beginneAktion(); app.verschiebe(id, x: x, y: e.y); app.sichereKarte(id)
                await lbWarte(0.3)
            }
            @MainActor func pruefe(_ wo: String, _ x: Double, _ spalte0: [String], _ spalte1: [String]) {
                let ist = lbEintrag(id)?.x ?? .nan
                if ist != x || lbKarten(t.board, 0) != spalte0 || lbKarten(t.board, 1) != spalte1 {
                    f.append("\(wo): x \(Int(ist - e.x)) statt \(Int(x - e.x)), Spalten \(lbKarten(t.board, 0).count)/\(lbKarten(t.board, 1).count)")
                }
            }
            await schiebe(e.x + 50)
            app.verschiebeBoardKarte(board: t.board, karte: t.probe, nach: KanbanZiel(spalte: t.spalten[1], vor: nil))
            app.kanban.aendere(board: t.board) { $0.neueKarte("Später", in: $0.spalten[2].id) }   // wie aus der Board-Ansicht
            let spaeter = lbKarten(t.board, 2)
            await schiebe(e.x + 100)
            // Ein Zug ohne Änderung ist kein Schritt
            app.verschiebeBoardKarte(board: t.board, karte: t.probe, nach: KanbanZiel(spalte: t.spalten[1], vor: nil))
            for (wo, x, s0, s1, vor) in [("Widerrufen 1", e.x + 50, [], [t.ziel, t.probe], false),
                                         ("Widerrufen 2", e.x + 50, [t.probe], [t.ziel], false),
                                         ("Widerrufen 3", e.x, [t.probe], [t.ziel], false),
                                         ("Wiederholen 1", e.x + 50, [t.probe], [t.ziel], true),
                                         ("Wiederholen 2", e.x + 50, [], [t.ziel, t.probe], true),
                                         ("Wiederholen 3", e.x + 100, [], [t.ziel, t.probe], true)] as [(String, Double, [String], [String], Bool)] {
                if vor { app.wiederherstellen() } else { app.rueckgaengig() }
                await lbWarte(0.4)
                pruefe(wo, x, s0, s1)
            }
            if lbKarten(t.board, 2) != spaeter || spaeter.isEmpty { f.append("Widerrufen verliert die spätere Board-Änderung") }

            // Karte inzwischen gelöscht: Der Zug fällt weg, ⌘Z nimmt den Schritt davor
            app.verschiebeBoardKarte(board: t.board, karte: t.probe, nach: KanbanZiel(spalte: t.spalten[0], vor: nil))
            app.kanban.aendere(board: t.board) { $0.entferne(karte: t.probe) }
            app.rueckgaengig()
            await lbWarte(0.4)
            if lbEintrag(id)?.x != e.x + 50 { f.append("Zug ohne Karte: ⌘Z wirkt scheinbar nicht") }

            // Später in der Board-Ansicht weiterbewegt: ⌘Z/⇧⌘Z lassen diesen Zug stehen
            app.verschiebeBoardKarte(board: t.board, karte: t.ziel, nach: KanbanZiel(spalte: t.spalten[0], vor: nil))
            app.kanban.aendere(board: t.board) { $0.verschiebe(karte: t.ziel, nach: t.spalten[2], vor: nil) }
            app.rueckgaengig(); app.wiederherstellen()
            await lbWarte(0.4)
            if !lbKarten(t.board, 2).contains(t.ziel) { f.append("⌘Z/⇧⌘Z überschreibt den späteren Zug aus der Board-Ansicht") }
            await lbRaeumeAuf([id], [t.board])
            return f.isEmpty ? nil : f.joined(separator: "; ")
        }
    }

    // MARK: Ausschlüsse (Indizierung, Exporte)

    private static func leinwandBoardAusschluesse() {
        registriere("Leinwand-Board/Ausschlüsse: nur der Name im Suchindex; nicht in Spotlight, Schlagwort-Analyse, Paket und HTML-Export") {
            let app = kontext.app
            guard let ablage = app.ablage, let datei = app.eintraege.first(where: { $0.istDatei && FileManager.default.fileExists(atPath: $0.pfad) })
            else { return "keine Ablage oder keine Datei" }
            let t = lbBoard()
            guard let id = await lbLege(t.board), let e = lbEintrag(id) else { await lbRaeumeAuf([], [t.board]); return "kein Objekt" }
            var f: [String] = []
            app.verbindungModusUmschalten()
            app.objektGetippt(.karte(datei.id)); app.objektGetippt(.karte(id))
            app.verbindungAbbrechen()
            await lbWarte(0.5)
            if !app.verbindungen.contains(where: { $0.betrifft(.karte(id)) }) { f.append("keine Verbindung zum Board-Objekt") }

            if kontext.db.lies("SELECT indiziert FROM eintrag WHERE id=?", [.ganz(id)], { $0.ganz(0) }).first != 1 { f.append("nicht als indiziert vermerkt") }
            if await ablage.suche("Leinwandprobe")?.contains(id) != true { f.append("Suche findet den Namen nicht") }
            if Ablage.spotlightZeilen(in: kontext.db).contains(where: { $0.art == .karte && $0.id == id }) { f.append("geht an Spotlight") }
            if await ablage.spotlightKarten(ids: [id]).isEmpty == false { f.append("geht an Kurzbefehle") }
            if await ablage.semantikKarte(id) != nil { f.append("geht in die Bedeutungssuche") }
            if await ablage.tagsAuftrag(id, stufe: "text") != nil { f.append("geht in die Schlagwort-Analyse") }

            let paket = await basisTestordner("leinwand-paket") { ordner -> String? in
                let erg = Paket.exportiere(eintraege: [datei, e], boardName: "Probe", ziel: ordner)
                guard let o = erg.ordner, let json = try? String(contentsOf: o.appendingPathComponent("Manifest.json"), encoding: .utf8),
                      let md = try? String(contentsOf: o.appendingPathComponent("Manifest.md"), encoding: .utf8) else { return "Paket nicht erstellt" }
                if json.contains("fundus-board") || md.contains("fundus-board") || json.contains("Leinwandprobe") { return "Board-Objekt steht im Paket" }
                return md.contains("1 Objekte") ? nil : "Paket zählt falsch"
            }
            if let paket { f.append(paket) }

            let (quellen, _) = await app.htmlExportQuellen(.aktuell)
            let inhalt = quellen.first?.inhalt
            if inhalt?.eintraege.contains(where: \.istKanban) != false { f.append("HTML-Export: Board-Objekt in den Quellen") }
            if inhalt?.verbindungen.contains(where: { $0.betrifft(.karte(id)) }) != false { f.append("HTML-Export: Verbindung ins Leere") }
            let html = await basisTestordner("leinwand-html") { ordner -> String? in
                guard let erg = try? await HTMLExport.exportiere(quellen, nach: ordner, name: "Probe"),
                      let text = try? String(contentsOf: erg.index, encoding: .utf8) else { return "HTML-Export warf einen Fehler" }
                return text.contains("fundus-board") || text.contains("Leinwandprobe") ? "Board-Objekt steht im HTML" : nil
            }
            if let html { f.append(html) }
            if let r = app.inhaltRechteck(), LeinwandExport.bild(app, rect: r, skala: 0.25) == nil { f.append("Bild-Export der Leinwand schlägt fehl") }

            app.benenneKanban(t.board, "Umbenanntprobe")
            if app.eintraege.first(where: { $0.id == id })?.name != "Umbenanntprobe" { f.append("Objekt auf der Leinwand behält den alten Namen") }
            await app.kanban.fertigGespeichert()
            if await ablage.suche("Umbenanntprobe")?.contains(id) != true { f.append("Suche findet den neuen Board-Namen nicht") }
            if await ablage.suche("Leinwandprobe")?.contains(id) == true { f.append("Suche findet noch den alten Board-Namen") }

            app.entferne(e)
            await lbRaeumeAuf([], [t.board])
            return f.isEmpty ? nil : f.joined(separator: "; ")
        }
    }
}
#endif
