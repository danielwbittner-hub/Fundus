#if DEBUG
import AppKit

/// Selbsttests des Strangs „Seitenleiste, Fällig, Suche“.
extension Selbsttests {
    static func gruppeKanbanUebersicht() {
        registriere("Kanban/Übersicht: Fällig – bis heute+7 einschließlich, ohne archivierte und Fertig-Spalten, nach Datum") {
            func karte(_ titel: String, _ faellig: String?, archiviert: Bool = false) -> KanbanKarte {
                var k = KanbanKarte(titel: titel)
                k.faellig = faellig; k.archiviert = archiviert
                return k
            }
            let a = KanbanBoard(name: "A", spalten: [
                KanbanSpalte(name: "Offen", karten: [karte("grenze", "2027-03-17"), karte("drueber", "2027-03-18"), karte("heute", "2027-03-10"),
                                                     karte("ohne", nil), karte("kaputt", "morgen"), karte("archiv", "2027-03-10", archiviert: true),
                                                     karte("alt", "2026-01-01")]),
                KanbanSpalte(name: "Erledigt", erledigt: true, karten: [karte("fertig", "2027-03-09")]),
            ])
            let b = KanbanBoard(name: "B", spalten: [KanbanSpalte(name: "Offen", karten: [karte("gestern", "2027-03-09"), karte("Andere", "2027-03-10")])])
            let heute = KanbanFaellig.datum("2027-03-10")!
            var f: [String] = []
            let liste = [a, b].faelligeKarten(heute: heute)
            if liste.map(\.karte.titel) != ["alt", "gestern", "Andere", "heute", "grenze"] { f.append("Liste: \(liste.map(\.karte.titel))") }
            if liste.first(where: { $0.karte.titel == "gestern" })?.board != b.id { f.append("falsches Board") }
            for (tag, stand, soll) in [("2027-03-09", "2027-03-10", "09.03."), ("2026-12-23", "2027-01-02", "23.12.26"), ("2027-01-03", "2026-12-27", "03.01.")] {
                let ist = KanbanFaellig.tagMonat(tag, heute: KanbanFaellig.datum(stand)!)
                if ist != soll { f.append("Datum \(tag) am \(stand): \(ist)") }
            }
            let bis = KanbanFaellig.horizont(heute: KanbanFaellig.datum("2026-12-27")!)
            if bis != "2027-01-03" { f.append("Horizont \(bis)") }
            return f.isEmpty ? nil : f.joined(separator: "; ")
        }

        registriere("Kanban/Übersicht: Suche – Titel, Notiz, Label, Dateiname; jedes Wort; Titel zuerst; nichts Archiviertes") {
            let druck = KanbanLabel(name: "Druck", farbe: 3)
            var andere = KanbanKarte(titel: "Anderes")
            andere.notiz = "Plakat erwähnt"
            var plakat = KanbanKarte(titel: "Plakat: Rückwand")
            plakat.notiz = "Hintergrund dunkler"; plakat.labels = [druck.id]
            plakat.verweise = [KanbanVerweis(pfad: "/tmp/x/Herbstmotiv.jpg", istOrdner: false)]
            var alt = KanbanKarte(titel: "Plakat alt")
            alt.archiviert = true
            let boards = [KanbanBoard(name: "B", spalten: [KanbanSpalte(name: "S", karten: [andere, plakat, alt])], labels: [druck])]
            var f: [String] = []
            for (text, soll) in [("plakat", [plakat.id, andere.id]), ("dunkler", [plakat.id]), ("DRUCK", [plakat.id]), ("herbstmotiv", [plakat.id]),
                                 ("ruckwand", [plakat.id]), ("plakat dunkler", [plakat.id]), ("plakat nirgends", []), ("   ", [])] {
                let ist = boards.sucheKarten(text).map(\.id)
                if ist != soll { f.append("„\(text)“: \(ist.count) Treffer oder falsche Reihenfolge") }
            }
            let viele = KanbanBoard(name: "V", spalten: [KanbanSpalte(name: "S", karten: (1...35).map { KanbanKarte(titel: "x \($0)") })])
            if [viele].sucheKarten("x").count != 30 { f.append("keine Grenze bei 30") }
            return f.isEmpty ? nil : f.joined(separator: "; ")
        }

        registriere("Kanban/Übersicht: Schnellsuche – alle Abschnitte in einer Reihe, im Board stehen die Board-Karten vorn") {
            func treffer(_ id: Int) -> GlobalTreffer {
                GlobalTreffer(id: id, boardID: 1, boardName: "L", name: "n\(id)", pfad: "", kategorie: .pdf, tags: "")
            }
            let brett = [KanbanBoard(name: "A", spalten: [KanbanSpalte(name: "S", karten: [KanbanKarte(id: "x", titel: "q")])])].sucheKarten("q")
            let sammlung = [SammlungsTreffer(quelle: .vorlage("pdfs"), name: "PDFs", symbol: "")]
            var f: [String] = []
            for (imBoard, titel, ids) in [
                (false, ["Karten", "Board-Karten", "Sammlungen", "Ähnliche Bedeutung"], ["k1", "k2", "bx", "svpdfs", "a5"]),
                (true, ["Board-Karten", "Karten", "Sammlungen", "Ähnliche Bedeutung"], ["bx", "k1", "k2", "svpdfs", "a5"]),
            ] {
                let a = Schnellsuche.abschnitte(imBoard: imBoard, karten: [treffer(1), treffer(2)], boardKarten: brett, sammlungen: sammlung,
                                                aehnliche: [treffer(5)])
                if a.map(\.titel) != titel { f.append("Abschnitte \(a.map(\.titel))") }
                if a.flatMap(\.ziele).map(\.id) != ids { f.append("Reihe \(a.flatMap(\.ziele).map(\.id))") }
            }
            let nur = Schnellsuche.abschnitte(imBoard: false, karten: [], boardKarten: brett, sammlungen: [], aehnliche: [])
            if nur.map(\.titel) != ["Board-Karten"] { f.append("leere Abschnitte stehen in der Liste") }
            return f.isEmpty ? nil : f.joined(separator: "; ")
        }

        registriere("Kanban/Übersicht: Verknüpfte Ordner – jeder Pfad einmal, ohne Dateien und Archiv; das Finder-Ziel folgt dem Lesezeichen") {
            await basisTestordner("kanban-ordner") { ordner in
                func v(_ name: String, istOrdner: Bool = true) -> KanbanVerweis {
                    KanbanVerweis(pfad: ordner.appendingPathComponent(name).path, istOrdner: istOrdner)
                }
                var eins = KanbanKarte(titel: "1"), zwei = KanbanKarte(titel: "2"), weg = KanbanKarte(titel: "3")
                eins.verweise = [v("Motive"), v("a.pdf", istOrdner: false)]
                zwei.verweise = [v("Motive")]
                weg.verweise = [v("Weg")]; weg.archiviert = true
                var board = KanbanBoard(name: "B", spalten: [KanbanSpalte(name: "S", karten: [eins, zwei, weg])])
                board.verweise = [v("Projekt")]
                var f: [String] = []
                let gruppen = KanbanSeitenleiste.ordner(board)
                if gruppen.compactMap(\.first?.name) != ["Projekt", "Motive"] || gruppen.map(\.count) != [1, 2] {
                    f.append("Ordner: \(gruppen.compactMap(\.first?.name)) \(gruppen.map(\.count))")
                }
                let alt = ordner.appendingPathComponent("alt"), neu = ordner.appendingPathComponent("neu")
                try? FileManager.default.createDirectory(at: alt, withIntermediateDirectories: true)
                let zeichen = Lesezeichen.erzeuge(alt)
                try? FileManager.default.moveItem(at: alt, to: neu)
                var verschoben = v("alt")
                verschoben.lesezeichen = zeichen
                if KanbanSeitenleiste.ort(verschoben)?.lastPathComponent != "neu" { f.append("verschobener Ordner nicht gefunden") }
                if KanbanSeitenleiste.ort(v("nichtda")) != nil { f.append("fehlender Ordner hat ein Ziel") }
                return f.isEmpty ? nil : f.joined(separator: "; ")
            }
        }

        registriere("Kanban/Übersicht: Ablegen auf der Seitenleiste verschiebt nichts, auch wenn darunter Spalten weggerollt sind") {
            let app = kontext.app
            guard let fenster = app.fensterBezug.fenster, let inhalt = fenster.contentView else { return "kein Fenster" }
            @MainActor func warte(_ s: Double) async { try? await Task.sleep(nanoseconds: UInt64(s * 1e9)) }
            NSApp.activate(ignoringOtherApps: true)
            fenster.makeKeyAndOrderFront(nil)
            let gemerkt = UserDefaults.standard.object(forKey: "seitenleisteOffen")
            UserDefaults.standard.set(true, forKey: "seitenleisteOffen")
            let id = app.kanban.neuesBoard(.einfach, name: "Probe breit")
            app.kanban.aendere(board: id) { b in
                b.spalten = (1...9).map { KanbanSpalte(name: "S\($0)", karten: $0 == 1 ? [] : [KanbanKarte(titel: "K\($0)")]) }
            }
            app.zeigeKanban(id); await warte(1)

            @MainActor func rolle(_ v: NSView) -> NSScrollView? {
                if let s = v as? NSScrollView, s.frame.height > 300, (s.documentView?.frame.width ?? 0) > s.contentView.bounds.width + 50 { return s }
                for u in v.subviews { if let s = rolle(u) { return s } }
                return nil
            }
            var fehler: String?
            let spalten = app.kanban.board?.spalten ?? []
            let platz = KanbanSeitenleiste.platz(app)
            if let sicht = rolle(inhalt), let breite = app.kanban.rahmen["s" + (spalten.first?.id ?? "")]?.width {
                // Die erste Spalte ganz unter die Seitenleiste rollen.
                sicht.contentView.scroll(to: NSPoint(x: breite + Chrome.rand, y: sicht.contentView.bounds.minY))
                sicht.reflectScrolledClipView(sicht.contentView)
                await warte(1)
                let links = app.kanban.rahmen["s" + spalten[0].id]?.minX ?? 0
                if links > platz - 50 {
                    fehler = "Rollen kam nicht an (erste Spalte bei \(Int(links))) – der Test sagt nichts aus"
                } else if let von = spalten[1].karten.first.flatMap({ app.kanban.rahmen[$0.id] }), let ursprung = app.kanban.rahmen["board"]?.origin {
                    let start = CGPoint(x: von.midX, y: von.midY), ziel = CGPoint(x: platz - 40, y: von.midY + 80)
                    var weg: [(NSEvent.EventType, CGPoint)] = [(.leftMouseDown, start)]
                    for i in 1...8 {
                        let t = CGFloat(i) / 8
                        weg.append((.leftMouseDragged, CGPoint(x: start.x + (ziel.x - start.x) * t, y: start.y + (ziel.y - start.y) * t)))
                    }
                    weg.append((.leftMouseUp, ziel))
                    for (typ, p) in weg {
                        NSEvent.mouseEvent(with: typ, location: NSPoint(x: ursprung.x + p.x, y: inhalt.bounds.height - (ursprung.y + p.y)),
                                           modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                           windowNumber: fenster.windowNumber, context: nil, eventNumber: 0, clickCount: 1,
                                           pressure: typ == .leftMouseUp ? 0 : 1).map { NSApp.postEvent($0, atStart: false) }
                        await warte(0.08)
                    }
                    await warte(0.6)
                    let jetzt = app.kanban.boards.first { $0.id == id }?.spalten.map { $0.karten.map(\.titel) }
                    if jetzt != spalten.map({ $0.karten.map(\.titel) }) { fehler = "Karte wurde in eine verdeckte Spalte gelegt" }
                } else {
                    fehler = "keine Lage gemeldet"
                }
            } else {
                fehler = "kein waagerecht rollbarer Bereich gefunden"
            }

            app.verlasseKanban()
            app.kanban.loesche(board: id)
            await app.kanban.fertigGespeichert()
            if let gemerkt { UserDefaults.standard.set(gemerkt, forKey: "seitenleisteOffen") }
            else { UserDefaults.standard.removeObject(forKey: "seitenleisteOffen") }
            return fehler
        }

        registriere("Kanban/Übersicht: ⌘K, Pfeile und Eingabetaste öffnen die richtige Karte; die Leinwand bleibt unverändert; Einklappen rückt die Spalten") {
            let app = kontext.app
            guard let fenster = app.fensterBezug.fenster, let inhalt = fenster.contentView else { return "kein Fenster" }
            @MainActor func warte(_ s: Double) async { try? await Task.sleep(nanoseconds: UInt64(s * 1e9)) }
            NSApp.activate(ignoringOtherApps: true)
            fenster.makeKeyAndOrderFront(nil)
            app.verlasseKanban(); app.auswahl = nil
            let gemerkt = UserDefaults.standard.object(forKey: "seitenleisteOffen")
            UserDefaults.standard.set(true, forKey: "seitenleisteOffen")
            let a = app.kanban.neuesBoard(.einfach, name: "Probe Alpha"), b = app.kanban.neuesBoard(.einfach, name: "Probe Beta")
            let eins = KanbanKarte(titel: "Zyxwort eins"), zwei = KanbanKarte(titel: "Zyxwort zwei"), drei = KanbanKarte(titel: "Zyxwort drei")
            let plakat = KanbanKarte(titel: "Plakat Probe")
            var alte = KanbanKarte(titel: "Ganz alt")
            alte.faellig = "2000-01-01"   // steht damit unter „Fällig“ ganz oben
            app.kanban.aendere(board: a) { $0.spalten[0].karten = [eins]; $0.spalten[1].karten = [plakat] }
            app.kanban.aendere(board: b) { $0.spalten[0].karten = [alte]; $0.spalten[1].karten = [zwei, drei] }
            let karten = app.eintraege, notizen = app.notizen, zaehler = zaehlen(kontext.db), suchtext = app.suchtext
            let leinwand = app.aktivBoard, zoom = app.zoom, schwenk = app.schwenk
            var f: [String] = []

            @MainActor func taste(_ code: UInt16, _ zeichen: String, _ tasten: NSEvent.ModifierFlags = []) async {
                NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: tasten, timestamp: ProcessInfo.processInfo.systemUptime,
                                 windowNumber: fenster.windowNumber, context: nil, characters: zeichen, charactersIgnoringModifiers: zeichen,
                                 isARepeat: false, keyCode: code).map { NSApp.postEvent($0, atStart: false) }
                await warte(0.3)
            }
            @MainActor func suche(runter: Int, soll board: String, _ karte: KanbanKarte, _ schritt: String) async {
                await taste(40, "k", .command)
                if !app.zeigePalette { f.append("\(schritt): ⌘K öffnet die Schnellsuche nicht"); return }
                await warte(0.5)
                app.paletteText = "zyxwort"
                await warte(1)
                for _ in 0..<runter { await taste(125, "\u{F701}") }
                await taste(36, "\r")
                await warte(0.5)
                if app.zeigePalette || app.aktivesKanban != board || app.kanban.offeneKarte != karte.id {
                    let offen = [eins, zwei, drei].first { $0.id == app.kanban.offeneKarte }?.titel ?? "keine"
                    f.append("\(schritt): offen ist „\(offen)“, Schnellsuche \(app.zeigePalette ? "noch da" : "zu")")
                }
                app.zeigePalette = false
                await warte(0.5)
            }

            app.zeigeKanban(a); await warte(0.8)
            await suche(runter: 1, soll: b, zwei, "im Board, ein Pfeil")
            await suche(runter: 2, soll: b, drei, "im selben Board, zwei Pfeile")
            await suche(runter: 0, soll: a, eins, "ins andere Board, nur Eingabetaste")
            app.verlasseKanban(); await warte(0.8)
            await suche(runter: 0, soll: a, eins, "von der Leinwand aus")

            // Ab hier echte Klicks in die Seitenleiste.
            app.zeigeKanban(a); await warte(1)
            @MainActor func klick(_ p: CGPoint) async {
                guard let ursprung = app.kanban.rahmen["board"]?.origin else { return }
                let ort = NSPoint(x: ursprung.x + p.x, y: inhalt.bounds.height - (ursprung.y + p.y))
                for typ in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
                    NSEvent.mouseEvent(with: typ, location: ort, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                       windowNumber: fenster.windowNumber, context: nil, eventNumber: 0, clickCount: 1,
                                       pressure: typ == .leftMouseUp ? 0 : 1).map { NSApp.postEvent($0, atStart: false) }
                    await warte(0.1)
                }
                await warte(0.4)
            }
            if !fenster.isKeyWindow { NSApp.activate(ignoringOtherApps: true); fenster.makeKeyAndOrderFront(nil); await warte(0.5) }
            app.kanban.offeneKarte = nil; await warte(0.5)
            // „Fällig“: von oben nach unten klicken (Zeilenhöhen hängen an der Schrift), bis eine Karte aufgeht – das muss die älteste sein.
            for y in stride(from: Chrome.kontextOben + 40, to: Chrome.kontextOben + 400, by: 12) where app.kanban.offeneKarte == nil {
                await klick(CGPoint(x: Chrome.rand + 40, y: y))
            }
            if app.aktivesKanban != b || app.kanban.offeneKarte != alte.id { f.append("Klick auf die erste „Fällig“-Zeile führt nicht zu ihrer Karte") }
            app.zeigeKanban(a); await warte(1)
            let spalte = "s" + (app.kanban.board?.spalten.first?.id ?? "")
            let offenX = app.kanban.rahmen[spalte]?.minX ?? -1
            await klick(CGPoint(x: Chrome.rand + Chrome.seitenleisteBreite - Design.abstand.s - 12, y: Chrome.kontextOben + Design.abstand.s + 12))
            let zuX = app.kanban.rahmen[spalte]?.minX ?? -1
            if abs(offenX - zuX - (Chrome.seitenleisteBreite - Chrome.griffBreite)) > 1 {
                f.append("Einklappen: Spalte bei \(Int(zuX)) statt \(Int(offenX - Chrome.seitenleisteBreite + Chrome.griffBreite))")
            }
            await klick(CGPoint(x: Chrome.rand + Chrome.griffBreite / 2, y: Chrome.kontextOben + Chrome.griffHoehe / 2))
            if abs((app.kanban.rahmen[spalte]?.minX ?? -1) - offenX) > 1 { f.append("Aufklappen: Spalte steht nicht wie vorher") }

            app.verlasseKanban()
            await warte(0.5)
            if app.eintraege != karten || app.notizen != notizen || zaehlen(kontext.db) != zaehler || app.suchtext != suchtext
                || app.aktivBoard != leinwand || app.zoom != zoom || app.schwenk != schwenk || app.auswahl != nil {
                f.append("Leinwand verändert")
            }

            // Über die Abschnittsgrenze: hinter den Board-Karten führt der nächste Pfeil zum ersten Leinwand-Treffer.
            app.zeigeKanban(a); await warte(0.8)
            await taste(40, "k", .command)
            await warte(0.5)
            app.paletteText = "plakat"
            await warte(1)
            if let erster = app.paletteTreffer.first {
                for _ in 0..<app.kanban.boards.sucheKarten("plakat").count { await taste(125, "\u{F701}") }
                await taste(36, "\r")
                await warte(1)
                if app.kanbanAktiv || app.auswahl != .karte(erster.id) { f.append("Pfeil über die Abschnittsgrenze öffnet nicht den ersten Leinwand-Treffer") }
            } else {
                f.append("keine Leinwand-Treffer für „plakat“")
            }
            app.zeigePalette = false
            app.verlasseKanban()
            if app.aktivBoard != leinwand { app.wechsleBoard(leinwand); await warte(1) }
            app.zoom = zoom; app.schwenk = schwenk; app.sichereKamera(); app.auswahl = nil
            if !f.isEmpty && !fenster.isKeyWindow { f.append("Testfenster war nicht im Vordergrund – bitte erneut starten") }

            app.kanban.loesche(board: a); app.kanban.loesche(board: b)
            await app.kanban.fertigGespeichert()
            if let gemerkt { UserDefaults.standard.set(gemerkt, forKey: "seitenleisteOffen") }
            else { UserDefaults.standard.removeObject(forKey: "seitenleisteOffen") }
            app.objectWillChange.send()
            return f.isEmpty ? nil : f.joined(separator: "; ")
        }
    }
}
#endif
