#if DEBUG
import AppKit

/// Selbsttests der Kanban-Boards: Speicher, Verschieben, Widerrufen. Die Schutz-Tests der Leinwand stehen in `gruppeKanbanApp()`.
extension Selbsttests {

    private static func probeBoard() -> KanbanBoard {
        var b = KanbanVorlage.kunde.board(name: "Probe ä ß")
        b.labels = [KanbanLabel(name: "Druck", farbe: 3), KanbanLabel(name: "Web", farbe: 1)]
        let offen = b.spalten[0].id, arbeit = b.spalten[1].id
        for titel in ["C", "B", "A"] { b.neueKarte(titel, in: offen) }
        b.neueKarte("D", in: arbeit)
        let labels = Set(b.labels.map(\.id)), erste = b.spalten[0].karten[0].id, zweite = b.spalten[0].karten[1].id
        b.aendere(karte: erste) { $0.notiz = "Zeile\n- [x] fertig\n- [ ] offen"; $0.faellig = "2027-03-05"; $0.labels = labels }
        b.aendere(karte: zweite) { $0.archiviert = true }
        // Verknüpfungen: am Board, an der ersten Karte und an D (die unten verschoben wird).
        b.verweise = [KanbanVerweis(pfad: "/tmp/Projekt ü", lesezeichen: "QUJD", istOrdner: true)]
        b.aendere(karte: erste) { $0.verweise = [KanbanVerweis(pfad: "/tmp/a.pdf", istOrdner: false),
                                                 KanbanVerweis(pfad: "/tmp/Motive", istOrdner: true)] }
        b.aendere(karte: b.spalten[1].karten[0].id) { $0.verweise = [KanbanVerweis(pfad: "/tmp/d.jpg", istOrdner: false)] }
        return b
    }

    /// Echte Tastendrücke durch den Tasten-Monitor der App; die Gegenprobe auf der Leinwand zeigt, dass der Test überhaupt trifft.
    private static func gruppeKanbanApp() {
        registriere("Kanban/Schutz: Im Board ändern Rücktaste und Widerrufen die Leinwand nicht; jeder Weg zu ihr verlässt das Board") {
            let app = kontext.app
            guard let karte = app.eintraege.first, let fenster = app.fensterBezug.fenster else { return "keine Karte oder kein Fenster" }
            @MainActor func warte() async { try? await Task.sleep(nanoseconds: 400_000_000) }
            @MainActor func ruecktaste() async {
                if let e = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                            windowNumber: fenster.windowNumber, context: nil, characters: "\u{7f}",
                                            charactersIgnoringModifiers: "\u{7f}", isARepeat: false, keyCode: 51) { NSApp.postEvent(e, atStart: false) }
                await warte()
            }
            var f: [String] = []
            let karten = app.eintraege, notizen = app.notizen, zaehler = zaehlen(kontext.db)

            NSApp.activate(ignoringOtherApps: true); fenster.makeKeyAndOrderFront(nil); await warte()   // der Tasten-Monitor hört nur auf das vordere Fenster
            app.auswahl = .karte(karte.id)
            await ruecktaste()
            if app.loeschKandidat == nil { f.append("Gegenprobe: die Rücktaste wirkt auf der Leinwand nicht" + (fenster.isKeyWindow ? "" : " (Testfenster ohne Tastaturfokus)")) }
            app.loeschKandidat = nil
            await warte()

            app.neuesKanban(.einfach)
            guard let board = app.aktivesKanban else { return "Board nicht gezeigt" }
            if app.auswahl != nil { f.append("Auswahl der Leinwand bleibt im Board stehen") }
            app.auswahl = .karte(karte.id)   // selbst wenn eine Auswahl stehen bliebe
            await ruecktaste()
            if app.loeschKandidat != nil || app.loeschMehrere { f.append("Rücktaste im Board will eine Leinwand-Karte löschen"); app.loeschKandidat = nil }
            app.auswahl = nil
            app.kanban.aendere { $0.neueKarte("Probe", in: $0.spalten[0].id) }
            app.rueckgaengig()
            if app.kanban.board?.spalten[0].karten.isEmpty != true { f.append("Widerrufen trifft nicht das Board") }
            if app.eintraege != karten || app.notizen != notizen || zaehlen(kontext.db) != zaehler { f.append("Leinwand verändert") }

            app.wechsleBoard(app.aktivBoard)
            if app.kanbanAktiv { f.append("der Reiter der zuletzt gezeigten Leinwand führt nicht zurück") }
            app.zeigeKanban(board)
            app.springeZu(karte: karte.id, board: app.aktivBoard)
            if app.kanbanAktiv { f.append("Sprung zu einer Karte bleibt im Board") }
            app.zeigeKanban(board)
            app.springeZuKarte(karte.id)   // „Auf der Leinwand zeigen“ (Gesundheits-Check, Reparatur)
            if app.kanbanAktiv { f.append("„Auf der Leinwand zeigen“ bleibt im Board") }
            app.zeigeKanban(board)
            app.kanban.filterText = "passt nirgends"
            app.kanban.neueKarte("Neu trotz Filter", in: app.kanban.board!.spalten[0].id)
            if app.kanban.board!.spalten[0].karten.first.map(app.kanban.passt) != true { f.append("neue Karte ist weggefiltert") }
            app.verlasseKanban()
            app.auswahl = nil
            app.kanban.loesche(board: board)
            await app.kanban.fertigGespeichert()
            return f.isEmpty ? nil : f.joined(separator: "; ")
        }
    }

    /// Klick und Ziehen mit echten Mausereignissen durchs Fenster: die Gesten der Ansicht, nicht nur das Modell.
    private static func gruppeKanbanZiehen() {
        registriere("Kanban/Ziehen: Klick öffnet die Karte; Ziehen bringt sie in die Nachbarspalte und an eine Stelle vor einer Karte") {
            let app = kontext.app
            guard let fenster = app.fensterBezug.fenster, let inhalt = fenster.contentView else { return "kein Fenster" }
            @MainActor func warte(_ s: Double) async { try? await Task.sleep(nanoseconds: UInt64(s * 1e9)) }
            NSApp.activate(ignoringOtherApps: true)
            fenster.makeKeyAndOrderFront(nil)
            app.neuesKanban(.einfach)
            guard let board = app.aktivesKanban else { return "Board nicht gezeigt" }
            app.kanban.aendere { b in
                b.neueKarte("Ziel", in: b.spalten[1].id)
                b.neueKarte("Zugprobe", in: b.spalten[0].id)
            }
            await warte(1)
            var f: [String] = []
            let spalten = app.kanban.board!.spalten
            let karte = spalten[0].karten[0].id, ziel = spalten[1].karten[0].id

            @MainActor func maus(_ typ: NSEvent.EventType, _ p: CGPoint) {
                guard let ursprung = app.kanban.rahmen["board"]?.origin else { return }
                let ort = NSPoint(x: ursprung.x + p.x, y: inhalt.bounds.height - (ursprung.y + p.y))
                NSEvent.mouseEvent(with: typ, location: ort, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                   windowNumber: fenster.windowNumber, context: nil, eventNumber: 0, clickCount: 1,
                                   pressure: typ == .leftMouseUp ? 0 : 1).map { NSApp.postEvent($0, atStart: false) }
            }
            var ohneFokus = false
            @MainActor func ziehe(von: CGPoint, nach: CGPoint) async {
                // Ein Fenster im Hintergrund nimmt keinen Zug an (macOS: der Klick holt es nur nach vorn).
                if !fenster.isKeyWindow { NSApp.activate(ignoringOtherApps: true); fenster.makeKeyAndOrderFront(nil); await warte(0.5) }
                if !fenster.isKeyWindow { ohneFokus = true }
                maus(.leftMouseDown, von); await warte(0.15)
                for i in 1...12 {
                    let t = CGFloat(i) / 12
                    maus(.leftMouseDragged, CGPoint(x: von.x + (nach.x - von.x) * t, y: von.y + (nach.y - von.y) * t))
                    await warte(0.04)
                }
                maus(.leftMouseUp, nach); await warte(0.6)
                if !fenster.isKeyWindow { ohneFokus = true }
            }
            @MainActor func mitte(_ id: String) -> CGPoint? { app.kanban.rahmen[id].map { CGPoint(x: $0.midX, y: $0.midY) } }

            guard let start = mitte(karte) else { return "keine Lage der Karte gemeldet" }
            maus(.leftMouseDown, start); await warte(0.1); maus(.leftMouseUp, start); await warte(0.6)
            if app.kanban.offeneKarte != karte { f.append("Klick öffnet die Karte nicht") }
            app.kanban.offeneKarte = nil
            await warte(0.8)

            guard let von = mitte(karte), let spalte = app.kanban.rahmen["s" + spalten[1].id] else { return "keine Lage gemeldet" }
            await ziehe(von: von, nach: CGPoint(x: spalte.midX, y: spalte.minY + 250))
            let nachher = app.kanban.board!.spalten[1].karten.map(\.id)
            if nachher != [ziel, karte] { f.append("Ziehen ans Ende der Nachbarspalte: \(nachher.count) Karten, falsche Reihenfolge oder gar nicht") }

            guard let von2 = mitte(karte), let vorZiel = app.kanban.rahmen[ziel] else { return "keine Lage gemeldet" }
            await ziehe(von: von2, nach: CGPoint(x: vorZiel.midX, y: vorZiel.minY + 3))
            if app.kanban.board!.spalten[1].karten.map(\.id) != [karte, ziel] {
                f.append("Ziehen vor eine Karte")
            } else {   // nach einem misslungenen Zug nähme Widerrufen die Testkarten selbst zurück
                app.rueckgaengig()
                if app.kanban.board!.spalten[1].karten.map(\.id) != [ziel, karte] { f.append("Widerrufen nach dem Ziehen") }
            }
            if !f.isEmpty && ohneFokus { f.append("Testfenster war nicht im Vordergrund (Mac gerade in Benutzung?) – bitte erneut starten") }

            app.verlasseKanban()
            app.kanban.loesche(board: board)
            await app.kanban.fertigGespeichert()
            return f.isEmpty ? nil : f.joined(separator: "; ")
        }
    }

    static func gruppeKanban() {
        gruppeKanbanApp()
        gruppeKanbanZiehen()
        gruppeKanbanOrdner()
        gruppeKanbanUebersicht()
        gruppeKanbanLeinwand()
        gruppeKanbanAktionen()   // Fundus/Debug/SelbsttestsKanbanAktionen.swift
        registriereBeideModi("Kanban/Speicher: Laden legt nichts an; Board kommt genau so zurück, auch nach Verschieben, Spalte löschen und Board löschen") {
            await basisTestordner("kanban-speicher") { ordner in
                let url = ordner.appendingPathComponent("Fundus.db")
                guard let a = try? testAblage(url), let zweit = try? Datenbank(pfad: url.path) else { return "Testbibliothek nicht angelegt" }
                func n(_ sql: String) -> Int { zweit.lies(sql) { $0.ganz(0) }.first ?? -1 }
                var f: [String] = []
                if await !a.ladeKanban().isEmpty { f.append("leere Bibliothek hat Boards") }
                if n("SELECT COUNT(*) FROM sqlite_master WHERE name LIKE 'kanban%'") != 0 { f.append("Laden hat Tabellen angelegt") }

                var b = probeBoard()
                if await !a.speichereKanban(b) { return "Speichern gescheitert" }
                if await a.ladeKanban() != [b] { f.append("Laden weicht vom Gespeicherten ab") }

                // Karte in eine andere Spalte, die alte Spalte fällt weg: die verschobene Karte darf die Kaskade nicht mitnehmen.
                let karte = b.spalten[1].karten[0].id
                b.verschiebe(karte: karte, nach: b.spalten[0].id, vor: b.spalten[0].karten[1].id)
                b.spalten.remove(at: 1)
                b.entferne(label: b.labels[0].id)
                if await !a.speichereKanban(b) { return "zweites Speichern gescheitert" }
                if await a.ladeKanban() != [b] { f.append("nach dem Umbau weicht das Laden ab") }
                if n("SELECT COUNT(*) FROM kanban_karte") != 4 { f.append("Karten in der Datei: \(n("SELECT COUNT(*) FROM kanban_karte")) statt 4") }
                if n("SELECT COUNT(*) FROM kanban_verweis") != 4 { f.append("Verknüpfungen in der Datei: \(n("SELECT COUNT(*) FROM kanban_verweis")) statt 4") }

                // Bibliothek aus der ersten Board-Version (ohne die Verknüpfungs-Tabelle): lädt, und das nächste Speichern legt sie an.
                zweit.exec("DROP TABLE kanban_verweis;")
                guard let alt = try? testAblage(url) else { return "erneutes Öffnen" }
                let ohne = await alt.ladeKanban()
                if ohne.first?.spalten.count != b.spalten.count || ohne.first?.verweise != [] { f.append("alte Bibliothek lädt nicht") }
                if await !alt.speichereKanban(b) { f.append("Speichern in alter Bibliothek gescheitert") }
                if await alt.ladeKanban() != [b] { f.append("Verknüpfungen nach dem Nachrüsten unvollständig") }

                // Verknüpfte Karte löschen: ihre Verknüpfungen gehen mit, die des Boards bleiben.
                b.entferne(karte: b.spalten[0].karten[0].id)
                if await !a.speichereKanban(b) { f.append("Speichern nach Kartenlöschen") }
                if await a.ladeKanban() != [b] { f.append("Laden nach Kartenlöschen weicht ab") }

                _ = await a.loescheKanban(b.id)
                for t in ["kanban_board", "kanban_spalte", "kanban_karte", "kanban_label", "kanban_karte_label", "kanban_verweis"] where n("SELECT COUNT(*) FROM \(t)") != 0 {
                    f.append("\(t) nach dem Löschen nicht leer")
                }
                if zweit.lies("PRAGMA integrity_check", [], { $0.text(0) }) != ["ok"] { f.append("integrity_check") }
                return f.isEmpty ? nil : f.joined(separator: "; ")
            }
        }

        registriere("Kanban/Löschen bei gesperrter Datenbank: Meldung, zweiter Versuch holt es nach") {
            let k = kontext.app.kanban
            let id = k.neuesBoard(.einfach, name: "Sperrprobe")
            await k.fertigGespeichert()
            guard let zweite = try? Datenbank(pfad: kontext.ort.appendingPathComponent("Fundus.db").path), zweite.exec("BEGIN IMMEDIATE;")
            else { return "Sperre nicht gesetzt" }
            var meldungen = 0
            let alt = k.melde
            k.melde = { _ in meldungen += 1 }
            k.loesche(board: id)
            await k.fertigGespeichert()
            zweite.exec("ROLLBACK;"); zweite.schliesse()
            await k.fertigGespeichert()   // der zweite Versuch
            k.melde = alt
            let zeilen = kontext.db.lies("SELECT COUNT(*) FROM kanban_board WHERE id=?", [.text(id)]) { $0.ganz(0) }.first ?? -1
            return meldungen == 1 && zeilen == 0 ? nil : "Meldungen \(meldungen), Zeilen \(zeilen)"
        }
        registriere("Kanban/Modell: Verschieben „vor Karte“ (auch mit archivierten dazwischen), Sortieren, Zähler, Fälligkeit, Checkliste") {
            var b = probeBoard()
            var f: [String] = []
            // Ziel eines Zugs: nie in einer weggerollten Spalte (außerhalb des sichtbaren Ausschnitts).
            let rahmen = ["s" + b.spalten[0].id: CGRect(x: 0, y: 0, width: 100, height: 400),
                          "sicht": CGRect(x: 50, y: 0, width: 200, height: 400)]
            if b.zugZiel(CGPoint(x: 70, y: 10), ohne: nil, rahmen: rahmen)?.spalte != b.spalten[0].id { f.append("Zugziel im Ausschnitt fehlt") }
            if b.zugZiel(CGPoint(x: 20, y: 10), ohne: nil, rahmen: rahmen) != nil { f.append("Zugziel in weggerollter Spalte") }
            let offen = b.spalten[0].id
            let titel = { (b: KanbanBoard) in b.spalten[0].karten.map(\.titel).joined() }
            if titel(b) != "ABC" { f.append("„+ Karte“ legt nicht oben ab: \(titel(b))") }
            b.verschiebe(karte: b.spalten[0].karten[2].id, nach: offen, vor: b.spalten[0].karten[0].id)   // C vor A, B ist archiviert
            if titel(b) != "CAB" { f.append("vor Karte: \(titel(b))") }
            b.verschiebe(karte: b.spalten[0].karten[0].id, nach: offen, vor: nil)
            if titel(b) != "ABC" { f.append("ans Ende: \(titel(b))") }
            b.verschiebe(karte: b.spalten[0].karten[0].id, nach: offen, vor: b.spalten[0].karten[0].id)
            if titel(b) != "ABC" { f.append("auf sich selbst: \(titel(b))") }
            b.sortiere(spalte: offen, nach: .nameAb)
            if titel(b) != "CBA" { f.append("Z–A: \(titel(b))") }
            b.sortiere(spalte: offen, nach: .faellig)
            if b.spalten[0].karten[0].faellig == nil { f.append("Fälligkeit: Karte ohne Datum steht vorn") }

            if b.offeneKarten != 3 { f.append("offen \(b.offeneKarten) statt 3 (archivierte zählt nicht)") }
            let heute = KanbanFaellig.datum("2027-03-10")!
            if b.ueberfaellige(heute: heute) != 1 { f.append("überfällig \(b.ueberfaellige(heute: heute))") }
            var fertig = b
            fertig.verschiebe(karte: fertig.spalten[0].karten[0].id, nach: fertig.spalten[3].id, vor: nil)
            if fertig.ueberfaellige(heute: heute) != 0 { f.append("in „Erledigt“ noch überfällig") }
            for (tag, soll) in [("2027-03-09", KanbanFaellig.ueberfaellig), ("2027-03-10", .bald), ("2027-03-13", .bald), ("2027-03-14", .spaeter)]
            where KanbanFaellig.status(tag, heute: heute) != soll { f.append("Status \(tag)") }
            if KanbanFaellig.status("morgen", heute: heute) != nil { f.append("Unsinn gilt als Datum") }
            let c = b.spalten[0].karten[0].checkliste
            if c != (1, 2) { f.append("Checkliste \(c.fertig)/\(c.gesamt)") }
            return f.isEmpty ? nil : f.joined(separator: "; ")
        }

        registriereBeideModi("Kanban/Widerrufen: dieselben IDs zurück, Tippen ist ein Schritt, Name bleibt, alles steht danach in der Datei") {
            await basisTestordner("kanban-undo") { ordner in
                guard let a = try? testAblage(ordner.appendingPathComponent("Fundus.db")) else { return "Testbibliothek nicht angelegt" }
                let m = KanbanModell()
                await m.oeffne(a)
                var f: [String] = []
                let id = m.neuesBoard(.einfach, name: "Alt")
                m.betrete(id)
                m.aendere { $0.neueKarte("Erste", in: $0.spalten[0].id) }
                let karte = m.board!.spalten[0].karten[0].id
                for titel in ["E", "Er", "Erg"] { m.aendere(textSchritt: karte + "/titel") { $0.aendere(karte: karte) { $0.titel = titel } } }
                m.benenne(board: id, "Neu")
                m.rueckgaengig()
                if m.board?.karte(karte)?.titel != "Erste" { f.append("Tippen ist nicht ein Schritt: \(m.board?.karte(karte)?.titel ?? "weg")") }
                if m.board?.name != "Neu" { f.append("Widerrufen dreht den Namen zurück") }
                m.rueckgaengig()
                if m.board?.karte(karte) != nil || m.kannUndo { f.append("Anlegen nicht widerrufen") }
                m.wiederholen(); m.wiederholen()
                if m.board?.karte(karte)?.titel != "Erg" { f.append("Wiederholen: \(m.board?.karte(karte)?.titel ?? "weg")") }
                m.aendere { $0.entferne(karte: karte) }
                m.rueckgaengig()
                if m.board?.karte(karte) == nil { f.append("gelöschte Karte kommt nicht mit derselben ID zurück") }
                let stand = m.boards
                await m.schliesse()   // wie beim Beenden: erst schreiben, dann loslassen
                if await a.ladeKanban() != stand { f.append("Datei weicht vom Stand beim Schließen ab") }
                return f.isEmpty ? nil : f.joined(separator: "; ")
            }
        }
    }
}
#endif
