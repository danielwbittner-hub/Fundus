#if DEBUG
import AppKit

/// Selbsttests: Karten und Boards kopieren, Übersicht als Text, „Auf Board setzen“ von der Leinwand.
extension Selbsttests {

    static func gruppeKanbanAktionen() {
        aktionenKopieren()
        aktionenText()
        aktionenAufBoard()
        aktionenMenues()
    }

    private static func vorlage() -> KanbanBoard {
        var b = KanbanVorlage.einfach.board(name: "Vorlage")
        b.labels = [KanbanLabel(name: "Druck", farbe: 3), KanbanLabel(name: "Web", farbe: 1)]
        for t in ["Zweite", "Erste"] { b.neueKarte(t, in: b.spalten[0].id) }
        b.neueKarte("Fertige", in: b.spalten[2].id)
        b.neueKarte("Archivierte", in: b.spalten[1].id)
        let erste = b.spalten[0].karten[0].id, web = b.labels[1].id
        b.aendere(karte: erste) {
            $0.labels = [web]; $0.faellig = "2027-03-05"; $0.notiz = "Intern\n- [x] a\n- [ ] b"
            $0.verweise = [KanbanVerweis(pfad: "/tmp/geheim/a.pdf", istOrdner: false)]
        }
        b.aendere(karte: b.spalten[2].karten[0].id) { $0.faellig = "2027-01-01" }
        b.aendere(karte: b.spalten[1].karten[0].id) { $0.archiviert = true }
        b.verweise = [KanbanVerweis(pfad: "/tmp/geheim/Projekt", istOrdner: true)]
        return b
    }

    private static func kennungen(_ b: KanbanBoard) -> Set<String> {
        Set([b.id] + b.labels.map(\.id) + b.spalten.map(\.id) + b.spalten.flatMap { $0.karten.map(\.id) } + b.alleVerweise.map(\.id))
    }

    private static func aktionenKopieren() {
        registriere("Kanban/Aktionen: Kopien von Board und Karte haben überall neue Kennungen und lassen das Original in Ruhe") {
            await basisTestordner("kanban-kopie") { ordner in
                guard let a = try? testAblage(ordner.appendingPathComponent("Fundus.db")) else { return "Testbibliothek nicht angelegt" }
                var f: [String] = []
                var b = vorlage()
                b.erstellt = 1000
                var k = b.kopie(name: "Vorlage Kopie")
                if !kennungen(b).isDisjoint(with: kennungen(k)) { f.append("Kopie teilt Kennungen mit dem Original") }
                if kennungen(k).count != kennungen(b).count { f.append("Kopie ist unvollständig: \(kennungen(k).count) statt \(kennungen(b).count)") }
                func labelNamen(_ x: KanbanBoard) -> [[String]] {
                    x.spalten.flatMap { $0.karten.map { c in x.labels.filter { c.labels.contains($0.id) }.map(\.name) } }
                }
                if labelNamen(k) != labelNamen(b) { f.append("Labels der Kopie: \(labelNamen(k))") }
                if k.spalten.map(\.erledigt) != b.spalten.map(\.erledigt) { f.append("Fertig-Spalte verloren") }
                if await !a.speichereKanban(b) { return "Speichern gescheitert" }
                if await !a.speichereKanban(k) { return "Speichern der Kopie gescheitert" }
                if await a.ladeKanban() != [b, k] { f.append("nach dem Speichern der Kopie weicht das Laden ab") }
                k.loese(verweis: k.verweise[0].id)
                k.entferne(label: k.labels[0].id)
                if await !a.speichereKanban(k) { return "Speichern nach Änderung gescheitert" }
                if await a.ladeKanban() != [b, k] { f.append("Änderung an der Kopie trifft das Original") }

                let vorher = b
                let erste = b.spalten[0].karten[0].id
                b.dupliziere(karte: erste)
                let karten = b.spalten[0].karten
                if karten.count != 3 || karten[0].id != erste || karten[1].titel != "Erste Kopie" { f.append("Karte nicht direkt darunter: \(karten.map(\.titel))") }
                else if karten[1].id == karten[0].id || karten[1].verweise.first?.id == karten[0].verweise.first?.id
                            || karten[1].labels != karten[0].labels || karten[1].faellig != karten[0].faellig { f.append("Kartenkopie weicht ab oder teilt Kennungen") }
                if await !a.speichereKanban(b) { return "Speichern der Kartenkopie gescheitert" }
                if await a.ladeKanban() != [b, k] { f.append("Kartenkopie überlebt das Laden nicht") }
                var ohne = b
                ohne.entferne(karte: karten[1].id)
                if ohne != vorher { f.append("Kartenkopie hat mehr geändert als sich selbst") }
                await a.schliesse()
                return f.isEmpty ? nil : f.joined(separator: "; ")
            }
        }
    }

    private static func aktionenText() {
        registriere("Kanban/Aktionen: Übersicht als Text ohne Pfade, Notizen und Archiviertes") {
            let heute = KanbanFaellig.datum("2027-03-01")!
            let text = vorlage().uebersicht(heute: heute)
            let soll = """
            Vorlage – Stand 01.03.2027

            Offen (2)
            – Erste (fällig 5. März, 1 von 2 Punkten)
            – Zweite

            Erledigt (1)
            – Fertige
            """
            return text == soll ? nil : "Text:\n\(text)"
        }
        registriere("Kanban/Aktionen: Kalenderdatei mit den offenen Terminen, ganztägig und maskiert") {
            var b = vorlage()
            var f: [String] = []
            b.aendere(karte: b.spalten[0].karten[1].id) { $0.titel = "Plakat; A3, final\\neu\nZeile 2"; $0.faellig = "2027-12-31" }
            guard let text = b.kalender(jetzt: KanbanFaellig.datum("2027-03-01")!) else { return "keine Datei" }
            let zeilen = text.components(separatedBy: "\r\n")
            if zeilen.first != "BEGIN:VCALENDAR" || zeilen.dropLast().last != "END:VCALENDAR" { f.append("Rahmen fehlt") }
            if zeilen.filter({ $0 == "BEGIN:VEVENT" }).count != 2 { f.append("Termine: \(zeilen.filter { $0 == "BEGIN:VEVENT" }.count) statt 2 (Fertig und Archiv zählen nicht)") }
            for soll in ["DTSTART;VALUE=DATE:20270305", "DTEND;VALUE=DATE:20270306", "DTSTART;VALUE=DATE:20271231", "DTEND;VALUE=DATE:20280101",
                         "SUMMARY:Plakat\\; A3\\, final\\\\neu\\nZeile 2", "DESCRIPTION:Vorlage · Offen", "UID:\(b.spalten[0].karten[0].id)@fundus"]
            where !zeilen.contains(soll) { f.append("fehlt: \(soll)") }
            if text.contains("/tmp") || text.contains("Intern") { f.append("Pfad oder Notiz im Kalender") }
            if KanbanVorlage.einfach.board(name: "x").kalender() != nil { f.append("leeres Board ergibt eine Datei") }
            return f.isEmpty ? nil : f.joined(separator: "; ")
        }
        registriere("Kanban/Aktionen: Aus Zettel und Textfeld werden Titel und Notiz") {
            var f: [String] = []
            func pruefe(_ text: String, _ titel: String, _ notiz: String) {
                let k = KanbanKarte.ausText(text)
                if k.titel != titel || k.notiz != notiz { f.append("„\(text.prefix(30))“ → „\(k.titel)“ / „\(k.notiz.prefix(40))“") }
            }
            pruefe("  Nur eine Zeile\n", "Nur eine Zeile", "")
            pruefe("**Druckerei**\n\n- [ ] anrufen\n- [x] Muster", "Druckerei", "- [ ] anrufen\n- [x] Muster")
            pruefe("- [ ] a\n- [ ] b", "Liste", "- [ ] a\n- [ ] b")
            pruefe("Maße 5*3 cm", "Maße 5*3 cm", "")
            pruefe("Kopf\r\nRumpf\r\nEnde", "Kopf", "Rumpf\nEnde")
            pruefe("**\nx", "Notiz", "**\nx")
            let lang = String(repeating: "wort ", count: 30).trimmingCharacters(in: .whitespaces)
            pruefe(lang, String(lang.prefix(80)) + " …", lang)
            if KanbanFaellig.tag(in: 7, ab: KanbanFaellig.datum("2027-02-25")!) != "2027-03-04" { f.append("in einer Woche falsch") }
            return f.isEmpty ? nil : f.joined(separator: "; ")
        }
    }

    private static func aktionenAufBoard() {
        registriere("Kanban/Aktionen: „Auf Board setzen“ mit Datei, Ordner, Link, Zettel und fehlender Datei; ein ⌘Z nimmt alles zurück") {
            await basisTestordner("kanban-aufboard") { ordner in
                let app = kontext.app, m = app.kanban
                guard let datei = app.eintraege.first(where: { $0.istDatei && FileManager.default.fileExists(atPath: $0.pfad) })
                else { return uebersprungen("braucht eine Dateikarte der Demo") }
                let karten = app.eintraege, zettel = app.notizen, markierung = app.markierung, zaehler = zaehlen(kontext.db)
                func eintrag(_ id: Int, _ pfad: String, _ name: String, _ art: Kategorie, y: Double, lz: String? = nil) -> Eintrag {
                    var e = Eintrag(id: id, pfad: pfad, name: name, endung: "", kategorie: art, groesse: 0,
                                    x: 0, y: y, breite: 10, hoehe: 10, zustand: "ok")
                    e.lesezeichen = lz
                    return e
                }
                var bild = datei
                bild.y = -50_000
                bild.ordnerID = nil   // in einer eingeklappten Mappe zählte sie nicht mit
                let projekt = eintrag(-11, ordner.path, ordner.lastPathComponent, .ordnerExtern, y: -40_000)
                let link = eintrag(-12, "https://example.org/seite", "Beispielseite", .weblink, y: -30_000)
                let weg = eintrag(-13, ordner.appendingPathComponent("weg.pdf").path, "weg.pdf", datei.kategorie, y: -20_000, lz: "QUJD")
                let board = eintrag(-14, Eintrag.kanbanPraefix + "x", "Board-Objekt", .kanban, y: -10_000)
                let notiz = Notiz(id: -15, text: "Rückruf\nbis Freitag", x: 0, y: -60_000, breite: 10, hoehe: 10, groesse: 13,
                                  farbe: 0, stil: 0, zettel: true)
                app.eintraege = karten.map { $0.id == bild.id ? bild : $0 } + [projekt, link, weg, board]
                app.notizen = zettel + [notiz]
                app.markierung = [.karte(bild.id), .karte(-11), .karte(-12), .karte(-13), .karte(-14), .notiz(-15)]

                var f: [String] = []
                let alle = app.fuerBoard(.karte(-11))
                if Set(alle) != app.markierung { f.append("Mehrfachauswahl kommt nicht ganz mit") }
                if app.fuerBoard(.karte(-99)) != [.karte(-99)] { f.append("Nicht Ausgewähltes zieht die Auswahl mit") }

                let id = m.neuesBoard(.einfach, name: "Aufnahme")
                await app.setzeAufBoard(alle, board: id)
                app.eintraege = karten; app.notizen = zettel; app.markierung = markierung

                let name = (datei.pfad as NSString).lastPathComponent
                let titel = ["Rückruf", (name as NSString).deletingPathExtension, ordner.lastPathComponent, "Beispielseite", "weg"]
                if app.aktivesKanban != id { f.append("Board nicht gezeigt") }
                let oben = m.board?.spalten.first?.karten ?? []
                if oben.map(\.titel) != titel { f.append("Karten: \(oben.map(\.titel)) statt \(titel)") }
                if oben.count == 5 {
                    if oben[0].notiz != "bis Freitag" { f.append("Notiz: \(oben[0].notiz)") }
                    if oben[1].verweise.first?.pfad != datei.url.standardizedFileURL.path || oben[1].verweise.first?.istOrdner != false { f.append("Datei falsch verknüpft") }
                    if oben[2].verweise.first?.istOrdner != true { f.append("Ordner nicht als Ordner verknüpft") }
                    if oben[3].notiz != "https://example.org/seite" || !oben[3].verweise.isEmpty { f.append("Link: \(oben[3].notiz)") }
                    if oben[4].verweise.first?.lesezeichen != "QUJD" { f.append("fehlende Datei verliert ihr Lesezeichen") }
                }
                if zaehlen(kontext.db) != zaehler { f.append("Leinwand in der Bibliothek verändert") }
                app.rueckgaengig()
                if m.board?.spalten.first?.karten.isEmpty != true { f.append("ein ⌘Z nimmt nicht alle Karten zurück") }
                app.wiederherstellen()
                if m.board?.spalten.first?.karten.map(\.titel) != titel { f.append("Wiederholen bringt sie nicht zurück") }

                let ablage = NSPasteboard(name: NSPasteboard.Name("de.dwbkd.fundus.dev.selbsttest"))
                app.kopiereUebersicht(id, in: ablage)
                let text = ablage.string(forType: .string) ?? ""
                if !text.hasPrefix("Aufnahme – Stand") || !text.contains("– Beispielseite") || text.contains("/Users/") { f.append("Kopierter Text: \(text.prefix(120))") }
                ablage.releaseGlobally()
                app.exportMeldung = nil

                app.dupliziereKanban(id)
                let doppel = app.aktivesKanban ?? ""
                if doppel == id || m.board?.name != "Aufnahme Kopie" || m.board?.spalten.first?.karten.map(\.titel) != titel { f.append("Board nicht dupliziert") }
                await m.fertigGespeichert()
                app.verlasseKanban()

                // Mappe bringt ihren Inhalt mit; ein bloß unsichtbar mitmarkierter Zettel bleibt liegen.
                let mappen = app.ordnerListe
                var drin = notiz; drin.id = -16; drin.text = "In der Mappe"; drin.ordnerID = -30
                var versteckt = notiz; versteckt.id = -17; versteckt.text = "Versteckt"; versteckt.ordnerID = -31
                app.ordnerListe = mappen + [Ordner(id: -30, name: "A", x: 0, y: 0, breite: 10, hoehe: 10, eingeklappt: true, farbe: 0),
                                            Ordner(id: -31, name: "B", x: 0, y: 0, breite: 10, hoehe: 10, eingeklappt: true, farbe: 0)]
                app.notizen = zettel + [drin, versteckt]
                await app.setzeAufBoard([.ordner(-30), .notiz(-17)], board: id)
                let mitMappe = m.board?.spalten.first?.karten.first?.titel, anzahl = m.board?.spalten.first?.karten.count
                app.verlasseKanban()
                var leer = notiz; leer.id = -18; leer.text = "  \n "
                app.notizen = zettel + [leer]
                let boardsVorher = m.boards.count
                await app.setzeAufBoard([.notiz(-18)], board: nil)
                if m.boards.count != boardsVorher || app.kanbanAktiv { f.append("leerer Zettel legt trotzdem ein Board an") }
                app.notizen = zettel; app.ordnerListe = mappen
                if mitMappe != "In der Mappe" || anzahl != titel.count + 1 { f.append("Mappe: \(mitMappe ?? "-"), \(anzahl ?? -1) Karten") }

                m.loesche(board: id)
                if doppel != id { m.loesche(board: doppel) }
                await m.fertigGespeichert()
                return f.isEmpty ? nil : f.joined(separator: "; ")
            }
        }
    }

    /// Das Kontextmenü bei `p` (Fensterkoordinaten, Ursprung oben links), so wie AppKit es für einen Rechtsklick holt – ohne es
    /// zu öffnen (ein offenes Menü hielte die Ereignisschleife fest). `wahl` („Menü ▸ Punkt“) löst den Eintrag aus.
    @MainActor private static func rechtsklick(_ fenster: NSWindow, _ p: CGPoint, wahl: String? = nil) async -> [String] {
        guard let inhalt = fenster.contentView else { return [] }
        let ort = NSPoint(x: p.x, y: inhalt.bounds.height - p.y)
        guard let ereignis = NSEvent.mouseEvent(with: .rightMouseDown, location: ort, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                                windowNumber: fenster.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)
        else { return [] }
        var ansicht = inhalt.hitTest(ort), menue: NSMenu?
        while let a = ansicht, menue == nil { menue = a.menu(for: ereignis); ansicht = a.superview }
        var titel: [String] = [], treffer: (NSMenu, Int)?
        func lies(_ m: NSMenu, _ vor: String) {
            m.delegate?.menuNeedsUpdate?(m)
            for (i, e) in m.items.enumerated() where !e.isSeparatorItem {
                titel.append(vor + e.title)
                if vor + e.title == wahl { treffer = (m, i) }
                if let u = e.submenu { lies(u, vor + e.title + " ▸ ") }
            }
        }
        if let menue { lies(menue, "") }
        if let (m, i) = treffer { m.performActionForItem(at: i); try? await Task.sleep(nanoseconds: 900_000_000) }
        return titel
    }

    private static func aktionenMenues() {
        registriere("Kanban/Aktionen: Die Einträge stehen in den echten Kontextmenüs und wirken (Karte, Zettel, Dateikarte)") {
            let app = kontext.app, m = app.kanban
            guard let fenster = app.fensterBezug.fenster else { return "kein Fenster" }
            @MainActor func warte(_ s: Double) async { try? await Task.sleep(nanoseconds: UInt64(s * 1e9)) }
            NSApp.activate(ignoringOtherApps: true); fenster.makeKeyAndOrderFront(nil)
            var f: [String] = []
            let kamera = (app.zoom, app.schwenk)

            // Karte im Board
            app.neuesKanban(.einfach)
            guard let board = app.aktivesKanban else { return "Board nicht gezeigt" }
            m.aendere { b in
                b.labels = [KanbanLabel(name: "Druck", farbe: 3)]
                b.neueKarte("Menüprobe", in: b.spalten[0].id)
            }
            let karte = m.board!.spalten[0].karten[0].id
            await warte(1)
            @MainActor func mitte() -> CGPoint? {
                guard let u = m.rahmen["board"]?.origin, let r = m.rahmen[karte] else { return nil }
                return CGPoint(x: u.x + r.midX, y: u.y + r.midY)
            }
            guard let p = mitte() else { return "keine Lage der Karte" }
            let titel = await rechtsklick(fenster, p, wahl: "Fällig ▸ Morgen")
            for soll in ["Duplizieren", "Fällig ▸ Heute", "Fällig ▸ In einer Woche", "Labels ▸ Druck"] where !titel.contains(soll) { f.append("Kartenmenü ohne „\(soll)“: \(titel)") }
            if m.board?.karte(karte)?.faellig != KanbanFaellig.tag(in: 1) { f.append("„Morgen“ setzt das Datum nicht") }
            if let p = mitte() { _ = await rechtsklick(fenster, p, wahl: "Labels ▸ Druck") }
            if m.board?.karte(karte)?.labels.count != 1 { f.append("Label lässt sich nicht setzen") }
            if let p = mitte() { _ = await rechtsklick(fenster, p, wahl: "Duplizieren") }
            if m.board?.spalten[0].karten.count != 2 { f.append("„Duplizieren“ legt keine zweite Karte an") }
            let name = m.board!.name
            app.verlasseKanban()

            // Zettel und Dateikarte auf der Leinwand (nur im Speicher, weit neben den Demo-Karten)
            let karten = app.eintraege, notizen = app.notizen
            app.zoom = 1
            app.schwenk = CGSize(width: -40_000, height: -40_000)
            // Weit rechts der Seitenleiste; das Board-Objekt dient nur dazu, die Lage der Leinwand im Fenster zu lernen.
            let zettel = Notiz(id: -21, text: "Zettelprobe", x: 40_500, y: 40_250, breite: 180, hoehe: 120, groesse: 13, farbe: 0, stil: 0, zettel: true)
            let datei = Eintrag(id: -22, pfad: "/tmp/fundus-menueprobe.pdf", name: "fundus-menueprobe.pdf", endung: "pdf",
                                kategorie: karten.first { $0.istDatei }?.kategorie ?? .pdf, groesse: 1, x: 40_720, y: 40_250,
                                breite: 180, hoehe: 200, zustand: "ok")
            let eich = Eintrag(id: -23, pfad: Eintrag.kanbanPraefix + board, name: name, endung: "", kategorie: .kanban, groesse: 0,
                               x: 40_500, y: 40_520, breite: 400, hoehe: 200, zustand: "ok")
            app.notizen = notizen + [zettel]
            app.eintraege = karten + [datei, eich]
            await warte(1)
            guard let g = BoardObjekt.lageImFenster[-23] else { app.notizen = notizen; app.eintraege = karten; return "keine Lage der Leinwand" }
            let ursprung = CGPoint(x: g.minX - 500, y: g.minY - 520)
            // Die Objekte stehen schon: Danach umbenannte und neue Boards müssen trotzdem im Menü auftauchen.
            _ = await rechtsklick(fenster, CGPoint(x: ursprung.x + 590, y: ursprung.y + 310))
            m.benenne(board: board, "Umbenannt")
            let nachgereicht = m.neuesBoard(.einfach, name: "Nachgereicht")
            await warte(0.5)
            let jetzt = await rechtsklick(fenster, CGPoint(x: ursprung.x + 590, y: ursprung.y + 310))
            if !jetzt.contains("Auf Board setzen ▸ Nachgereicht") || !jetzt.contains("Auf Board setzen ▸ Umbenannt") || jetzt.contains("Auf Board setzen ▸ \(name)") {
                f.append("Board-Liste im Menü veraltet: \(jetzt.filter { $0.hasPrefix("Auf Board") })")
            }
            m.loesche(board: nachgereicht)
            m.benenne(board: board, name)
            await warte(0.5)
            for (was, x, y) in [("Zettel", 590.0, 310.0), ("Dateikarte", 810.0, 350.0)] {
                let titel = await rechtsklick(fenster, CGPoint(x: ursprung.x + x, y: ursprung.y + y), wahl: "Auf Board setzen ▸ \(name)")
                if !titel.contains("Auf Board setzen ▸ Neues Board") { f.append("\(was): Menü ohne „Auf Board setzen“: \(titel.prefix(12))") }
                if app.aktivesKanban != board { f.append("\(was): Board nach der Wahl nicht gezeigt") }
                app.verlasseKanban()
                await warte(0.8)
            }
            let oben = m.boards.first { $0.id == board }?.spalten[0].karten.prefix(2).map(\.titel) ?? []
            if oben != ["fundus-menueprobe", "Zettelprobe"] { f.append("Karten aus dem Menü: \(oben)") }
            app.notizen = notizen; app.eintraege = karten
            (app.zoom, app.schwenk) = kamera
            m.loesche(board: board)
            await m.fertigGespeichert()
            return f.isEmpty ? nil : f.joined(separator: "; ")
        }
    }
}
#endif
