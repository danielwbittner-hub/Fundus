#if DEBUG
import AppKit

/// Selbsttests des Strangs „Ordner und Dateien“. Alle Ordner und Dateien sind ausgedacht und liegen im Testordner.
extension Selbsttests {

    static func gruppeKanbanOrdner() {
        kanbanOrdnerVerknuepfen()
        kanbanOrdnerNachsehen()
        kanbanOrdnerNeuUndProjekt()
        kanbanOrdnerAblegen()
        kanbanOrdnerNotizfeld()
    }

    // MARK: Helfer

    /// Ordner (mit Unterordnern) und Dateien anlegen; ein Name mit „/“ am Ende ist ein Ordner.
    private static func lege(_ namen: [String], in wurzel: URL) {
        let fm = FileManager.default
        for n in namen {
            let url = wurzel.appendingPathComponent(n)
            try? fm.createDirectory(at: n.hasSuffix("/") ? url : url.deletingLastPathComponent(), withIntermediateDirectories: true)
            if !n.hasSuffix("/") { try? Data("ausgedacht \(n)".utf8).write(to: url) }
        }
    }

    /// Namen, Inhalte und Änderungszeiten: Verknüpfen darf daran nichts ändern.
    private static func abbild(_ wurzel: URL) -> [String] {
        let fm = FileManager.default
        return (fm.subpaths(atPath: wurzel.path) ?? []).sorted().map { p in
            let voll = wurzel.appendingPathComponent(p).path
            let zeit = (try? fm.attributesOfItem(atPath: voll))?[.modificationDate] as? Date
            return "\(p)|\(zeit?.timeIntervalSince1970 ?? 0)|\(fm.contents(atPath: voll)?.base64EncodedString() ?? "")"
        }
    }

    private static func warteAufStand(_ m: KanbanModell) async {
        for _ in 0..<200 where m.siehtNach { try? await Task.sleep(nanoseconds: 20_000_000) }
    }

    /// Zweimal: Eine schon laufende Prüfung (von der Ansicht) kann noch den Stand von vorher liefern.
    private static func siehNach(_ m: KanbanModell) async {
        await warteAufStand(m)
        m.sehNach(m.board?.alleVerweise ?? [])
        await warteAufStand(m)
    }

    private static func raeumeAb(_ app: AppModell, _ boards: [String]) async {
        app.verlasseKanban()
        boards.forEach { app.kanban.loesche(board: $0) }
        await app.kanban.fertigGespeichert()
    }

    // MARK: Tests

    private static func kanbanOrdnerVerknuepfen() {
        registriere("Kanban/Ordner: Verknüpfen an Karte, Board und als neue Karten ist je ein Widerrufen-Schritt; Dateien bleiben unverändert") {
            await basisTestordner("kanban-ordner") { wurzel in
                let app = kontext.app
                lege(["Fernblick ä/Motive/a.txt", "Fernblick ä/Motive/b.txt", "Fernblick ä/Plakat.pdf", "Fernblick ä/Brief.rtfd/TXT.rtf"], in: wurzel)
                let bildDaten = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 8, pixelsHigh: 8, bitsPerSample: 8, samplesPerPixel: 4,
                                                 hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)?
                    .representation(using: .png, properties: [:])
                try? bildDaten?.write(to: wurzel.appendingPathComponent("Fernblick ä/bild.png"))
                let projekt = wurzel.appendingPathComponent("Fernblick ä")
                let motive = projekt.appendingPathComponent("Motive"), pdf = projekt.appendingPathComponent("Plakat.pdf")
                let paket = projekt.appendingPathComponent("Brief.rtfd"), bild = projekt.appendingPathComponent("bild.png")
                let vorher = abbild(wurzel)
                var f: [String] = []

                app.neuesKanban(.einfach)
                guard let id = app.aktivesKanban else { return "Board nicht gezeigt" }
                let m = app.kanban
                m.neueKarte("Karte", in: m.board!.spalten[0].id)
                let karte = m.board!.spalten[0].karten[0].id
                let verweise = { m.board?.karte(karte)?.verweise ?? [] }

                await app.kanbanVerknuepfe([motive, pdf, paket], board: id, an: .karte(karte))
                if verweise().map(\.name) != ["Motive", "Plakat.pdf", "Brief.rtfd"] { f.append("an der Karte: \(verweise().map(\.name))") }
                if verweise().map(\.istOrdner) != [true, false, false] { f.append("Ordner/Datei falsch erkannt (Paket ist eine Datei)") }
                if verweise().contains(where: { $0.lesezeichen == nil }) { f.append("Lesezeichen fehlt") }
                await app.kanbanVerknuepfe([motive, pdf], board: id, an: .karte(karte))
                if verweise().count != 3 { f.append("doppelt verknüpft") }
                app.rueckgaengig()   // das zweite Mal war kein Schritt: dies nimmt die drei zurück, die Karte bleibt
                if m.board?.karte(karte) == nil || !verweise().isEmpty { f.append("Widerrufen der Verknüpfung") }
                app.wiederherstellen()
                if verweise().count != 3 { f.append("Wiederholen") }

                await app.kanbanVerknuepfe([projekt], board: id, an: .board)
                if m.board?.verweise.map(\.name) != ["Fernblick ä"] { f.append("Projektordner am Board") }
                app.rueckgaengig()
                if m.board?.verweise.isEmpty != true { f.append("Widerrufen am Board") }
                app.wiederherstellen()

                m.filterText = "passt nirgends"
                await app.kanbanVerknuepfe([motive, pdf], board: id, an: .spalte(m.board!.spalten[1].id))
                let neu = m.board!.spalten[1].karten
                if neu.map(\.titel) != ["Motive", "Plakat"] || neu.map(\.verweise.count) != [1, 1] { f.append("neue Karten: \(neu.map(\.titel))") }
                if !m.filterText.isEmpty { f.append("Filter versteckt die neuen Karten") }
                app.rueckgaengig()
                if !m.board!.spalten[1].karten.isEmpty { f.append("zwei abgelegte Ziele sind nicht EIN Schritt") }

                let davor = m.board
                await app.kanbanVerknuepfe([wurzel.appendingPathComponent("gibt-es-nicht")], board: id, an: .board)
                if m.board != davor { f.append("fehlendes Ziel verknüpft") }
                await siehNach(m)
                if await KanbanMiniatur.lade(bild, schluessel: "probe|\(bild.path)") == nil { f.append("kein Vorschaubild") }

                await m.fertigGespeichert()
                let zeilen = kontext.db.lies("SELECT COUNT(*) FROM kanban_verweis WHERE board_id=?", [.text(id)]) { $0.ganz(0) }.first
                if zeilen != 4 { f.append("in der Datei \(zeilen ?? -1) statt 4 Verknüpfungen") }
                await raeumeAb(app, [id])
                if abbild(wurzel) != vorher { f.append("verknüpfte Dateien wurden verändert") }
                return f.isEmpty ? nil : f.joined(separator: "; ")
            }
        }
    }

    private static func kanbanOrdnerNachsehen() {
        registriere("Kanban/Ordner: Nachsehen zählt, folgt Umbenennen und Verschieben, meldet Fehlendes – Board und Widerrufen bleiben") {
            await basisTestordner("kanban-nachsehen") { wurzel in
                let app = kontext.app, fm = FileManager.default
                lege(["Alt/a.txt", "Alt/b.txt", "Alt/c.txt", "Alt/d.txt", "Alt/.versteckt", "Alt/Unter/", "Datei.txt", "Weg/x.txt"], in: wurzel)
                let alt = wurzel.appendingPathComponent("Alt"), datei = wurzel.appendingPathComponent("Datei.txt"), weg = wurzel.appendingPathComponent("Weg")
                var f: [String] = []
                app.neuesKanban(.einfach)
                guard let id = app.aktivesKanban else { return "Board nicht gezeigt" }
                let m = app.kanban
                await app.kanbanVerknuepfe([alt, datei, weg], board: id, an: .board)
                app.verlasseKanban(); app.zeigeKanban(id)   // Widerrufen-Stapel beginnt neu
                let board = m.board
                guard let v = board?.verweise, v.count == 3 else { return "nicht verknüpft" }
                @MainActor func stand(_ i: Int) -> KanbanVerweisStand { m.verweisStand[v[i].id] ?? KanbanVerweisStand(fehlt: true) }

                await siehNach(m)
                if stand(0).fehlt || stand(0).anzahl != 5 { f.append("Anzahl \(stand(0).anzahl ?? -1) statt 5 (ohne versteckte)") }
                if stand(0).inhalt.map(\.name) != ["Unter", "a.txt", "b.txt"] { f.append("erste drei: \(stand(0).inhalt.map(\.name))") }
                if stand(0).inhalt.last?.groesse != Int64("ausgedacht Alt/b.txt".utf8.count) { f.append("Größe im Ordner") }
                if stand(1).groesse != Int64("ausgedacht Datei.txt".utf8.count) { f.append("Dateigröße") }

                try? fm.moveItem(at: alt, to: wurzel.appendingPathComponent("Neu"))
                try? fm.moveItem(at: datei, to: wurzel.appendingPathComponent("Neu/Umzug.txt"))
                try? fm.removeItem(at: weg)
                await siehNach(m)
                if stand(0).fehlt || m.ort(v[0]).lastPathComponent != "Neu" { f.append("umbenannten Ordner nicht gefunden") }
                if stand(1).fehlt || m.ort(v[1]).lastPathComponent != "Umzug.txt" { f.append("verschobene Datei nicht gefunden") }
                if !stand(2).fehlt { f.append("gelöschter Ordner gilt nicht als fehlend") }
                lege(["Weg"], in: wurzel)   // eine DATEI am Ort des Ordners ist nicht der Ordner
                await siehNach(m)
                if !stand(2).fehlt { f.append("Datei am alten Ordner-Ort gilt als Ordner") }
                if m.board != board || m.kannUndo { f.append("Nachsehen hat das Board oder das Widerrufen verändert") }

                await raeumeAb(app, [id])
                return f.isEmpty ? nil : f.joined(separator: "; ")
            }
        }
    }

    private static func kanbanOrdnerNeuUndProjekt() {
        registriere("Kanban/Ordner: Neu verknüpfen und Lösen sind widerrufbar; Board mit Projektordner heißt wie er; Fortschritt zählt richtig") {
            await basisTestordner("kanban-neu") { wurzel in
                let app = kontext.app
                lege(["Projekt Herbst/a.txt", "Ersatz/", "lose.txt"], in: wurzel)
                let projekt = wurzel.appendingPathComponent("Projekt Herbst"), ersatz = wurzel.appendingPathComponent("Ersatz")
                var f: [String] = []

                let boards = app.kanban.boards.count
                await app.boardMitProjektordner(wurzel.appendingPathComponent("lose.txt"))
                if app.kanban.boards.count != boards { f.append("Datei statt Ordner legt ein Board an") }
                await app.boardMitProjektordner(projekt)
                let m = app.kanban
                guard let id = app.aktivesKanban, let b = m.board, let alt = b.verweise.first else { return "Board mit Projektordner fehlt" }
                if b.name != "Projekt Herbst" || b.spalten.map(\.name) != ["Offen", "In Arbeit", "Erledigt"] { f.append("Name oder Vorlage: \(b.name)") }
                if b.verweise.count != 1 || !alt.istOrdner || m.kannUndo { f.append("Ordner am neuen Board (ohne Widerrufen-Schritt)") }

                await app.ersetzeKanbanVerweis(alt.id, durch: ersatz, board: id)
                if m.board?.verweise.map(\.name) != ["Ersatz"] || m.board?.verweise.first?.id == alt.id { f.append("Neu verknüpfen") }
                app.rueckgaengig()
                if m.board?.verweise != [alt] { f.append("Widerrufen nach Neu verknüpfen") }
                m.aendere { $0.loese(verweis: alt.id) }
                if m.board?.verweise.isEmpty != true { f.append("Lösen") }
                app.rueckgaengig()
                if m.board?.verweise != [alt] { f.append("Widerrufen nach Lösen") }

                var p = KanbanVorlage.einfach.board(name: "p")
                p.neueKarte("offen", in: p.spalten[0].id); p.neueKarte("Arbeit", in: p.spalten[1].id)
                p.neueKarte("fertig", in: p.spalten[2].id); p.neueKarte("Archiv", in: p.spalten[2].id)
                p.aendere(karte: p.spalten[2].karten[0].id) { $0.archiviert = true }
                if p.fortschritt != (1, 3) { f.append("Fortschritt \(p.fortschritt)") }

                await raeumeAb(app, [id])
                return f.isEmpty ? nil : f.joined(separator: "; ")
            }
        }
    }

    /// Ein nachgestellter Zug: Er geht durch das echte Ablegeziel von SwiftUI, kommt aber nicht aus dem Finder.
    private static func kanbanOrdnerAblegen() {
        registriere("Kanban/Ordner: Ablegen im Fenster (nachgestellter Zug) trifft Karte bzw. freie Spaltenfläche und hebt sie hervor") {
            await basisTestordner("kanban-ablegen") { wurzel in
                let app = kontext.app
                lege(["Messestand/a.txt"], in: wurzel)
                let ordner = wurzel.appendingPathComponent("Messestand")
                @MainActor func warte(_ s: Double) async { try? await Task.sleep(nanoseconds: UInt64(s * 1e9)) }
                for _ in 0..<30 where app.fensterBezug.fenster == nil { await warte(0.1) }
                guard let fenster = app.fensterBezug.fenster, let inhalt = fenster.contentView else { return "kein Fenster" }
                app.neuesKanban(.einfach)
                guard let id = app.aktivesKanban else { return "Board nicht gezeigt" }
                let m = app.kanban
                m.neueKarte("Ziel", in: m.board!.spalten[0].id)
                await warte(1)
                let karte = m.board!.spalten[0].karten[0].id, spalte = m.board!.spalten[1].id
                var f: [String] = []

                let ablage = NSPasteboard(name: NSPasteboard.Name("fundus-selbsttest-\(UUID().uuidString)"))
                defer { ablage.releaseGlobally() }
                ablage.clearContents()
                ablage.writeObjects([ordner as NSURL])
                // SwiftUI legt je `onDrop` eine eigene Ansicht an; AppKit nimmt die innerste unter dem Zeiger.
                @MainActor func sucheZiele(_ v: NSView) -> [NSView] { (v.registeredDraggedTypes.isEmpty ? [] : [v]) + v.subviews.flatMap(sucheZiele) }
                @MainActor func zielUnter(_ ort: NSPoint) -> NSView? {
                    sucheZiele(fenster.contentView?.superview ?? inhalt).filter { $0.convert($0.bounds, to: nil).contains(ort) }
                        .min { $0.bounds.width * $0.bounds.height < $1.bounds.width * $1.bounds.height }
                }

                /// `p` im Koordinatenraum des Boards; true = abgelegt.
                @MainActor func zug(_ p: CGPoint, erwartet: KanbanAblage?) async {
                    guard let ursprung = m.rahmen["board"]?.origin else { return f.append("keine Lage gemeldet") }
                    let ort = NSPoint(x: ursprung.x + p.x, y: inhalt.bounds.height - (ursprung.y + p.y))
                    let info = ZugAttrappe(ablage: ablage, fenster: fenster, ort: ort)
                    guard let ziel = zielUnter(ort) else { return f.append("kein Ablegeziel bei \(String(describing: erwartet))") }
                    _ = ziel.draggingEntered(info); await warte(0.2)
                    let angenommen = ziel.draggingUpdated(info); await warte(0.4)
                    if m.ablageZiel != erwartet { f.append("Hervorhebung: \(String(describing: m.ablageZiel)) statt \(String(describing: erwartet))") }
                    // Wie AppKit: Nimmt das Ziel nichts an, wird nie abgelegt.
                    if !angenommen.isEmpty, ziel.prepareForDragOperation(info), ziel.performDragOperation(info) { ziel.concludeDragOperation(info) }
                    else {
                        ziel.draggingExited(info)
                        if erwartet != nil { f.append("Ablegen abgelehnt bei \(String(describing: erwartet))") }
                    }
                    await warte(1)
                }

                guard let k = m.rahmen[karte], let s = m.rahmen["s" + spalte] else { return "keine Lage gemeldet" }
                await zug(CGPoint(x: k.midX, y: k.midY), erwartet: .karte(karte))
                if m.board?.karte(karte)?.verweise.map(\.name) != ["Messestand"] { f.append("nicht an der Karte") }
                await zug(CGPoint(x: s.midX, y: s.midY), erwartet: .spalte(spalte))
                if m.board?.spalten[1].karten.map(\.titel) != ["Messestand"] { f.append("keine neue Karte in der Spalte") }
                // Daneben gezogen (Kopfzeile, Lücke zwischen zwei Spalten, freie Fläche rechts): Dort liegt nur die verdeckte
                // Leinwand darunter, und die nimmt bei offenem Board nichts an.
                guard let s0 = m.rahmen["s" + m.board!.spalten[0].id], let s2 = m.rahmen["s" + m.board!.spalten[2].id]
                else { return "keine Lage gemeldet" }
                let vorher = m.board
                for p in [CGPoint(x: 40, y: 12), CGPoint(x: (s0.maxX + s.minX) / 2, y: s.midY), CGPoint(x: s2.maxX + 80, y: s2.midY)] {
                    await zug(p, erwartet: nil)
                }
                if m.board != vorher { f.append("Ablegen neben Karten und Spalten ändert das Board") }

                // Mehrere auf einmal: das asynchrone Laden hält die Reihenfolge, alles zusammen ist EIN Schritt.
                let namen = ["eins", "zwei", "drei", "vier"]
                lege(namen.map { $0 + ".txt" }, in: wurzel)
                let dritte = m.board!.spalten[2].id
                app.kanbanNimm(namen.map { NSItemProvider(object: wurzel.appendingPathComponent($0 + ".txt") as NSURL) }, an: .spalte(dritte))
                for _ in 0..<100 where m.board!.spalten[2].karten.isEmpty { await warte(0.05) }
                if m.board!.spalten[2].karten.map(\.titel) != namen { f.append("mehrere abgelegt: \(m.board!.spalten[2].karten.map(\.titel))") }
                app.rueckgaengig()
                if m.board != vorher { f.append("mehrere abgelegte Dateien sind nicht EIN Schritt") }
                if m.ablageZiel != nil { f.append("Hervorhebung bleibt stehen") }
                if !app.eintraege.allSatisfy({ !$0.pfad.hasPrefix(wurzel.path) }) { f.append("die Leinwand hat die Datei mit angenommen") }

                await raeumeAb(app, [id])
                return f.isEmpty ? nil : f.joined(separator: "; ")
            }
        }
    }
}

extension Selbsttests {
    /// Ohne eigenes Feld schriebe AppKit beim Ablegen den Pfad in die Notiz.
    fileprivate static func kanbanOrdnerNotizfeld() {
        registriere("Kanban/Ordner: Datei auf das Notizfeld wird verknüpft statt als Pfad eingefügt; jede Karte schreibt in ihr Feld") {
            await basisTestordner("notizfeld") { wurzel in
                let app = kontext.app, m = app.kanban
                @MainActor func warte(_ s: Double) async { try? await Task.sleep(nanoseconds: UInt64(s * 1e9)) }
                @MainActor func felder(_ v: NSView) -> [NotizTextView] {
                    ((v as? NotizTextView).map { [$0] } ?? []) + v.subviews.flatMap(felder)
                }
                let datei = wurzel.appendingPathComponent("Skizze.txt")
                try? Data("ausgedacht".utf8).write(to: datei)
                app.neuesKanban(.einfach)
                guard let id = app.aktivesKanban, let fenster = app.fensterBezug.fenster, let inhalt = fenster.contentView else { return "kein Board oder Fenster" }
                NSApp.activate(ignoringOtherApps: true)   // Tippen und Widerrufen brauchen das Fenster vorne (wie „Kanban/Ziehen“)
                fenster.makeKeyAndOrderFront(nil)
                m.neueKarte("Eins", in: m.board!.spalten[0].id)
                m.neueKarte("Zwei", in: m.board!.spalten[0].id)
                let karten = m.board!.spalten[0].karten.map(\.id)
                m.offeneKarte = karten[0]
                await warte(1)
                var f: [String] = []
                guard let feld = felder(inhalt).first else { app.verlasseKanban(); m.loesche(board: id); return "kein Notizfeld" }
                let ablage = NSPasteboard(name: NSPasteboard.Name("fundus-selbsttest-\(UUID().uuidString)"))
                defer { ablage.releaseGlobally() }
                ablage.clearContents()
                ablage.writeObjects([datei as NSURL])
                let zug = ZugAttrappe(ablage: ablage, fenster: fenster,
                                      ort: feld.convert(NSPoint(x: feld.visibleRect.midX, y: feld.visibleRect.midY), to: nil))
                if feld.registeredDraggedTypes.isEmpty { f.append("Feld nimmt keine Züge an") }
                _ = feld.draggingEntered(zug)
                if feld.prepareForDragOperation(zug), feld.performDragOperation(zug) { feld.concludeDragOperation(zug) }
                for _ in 0..<40 where m.board?.karte(karten[0])?.verweise.isEmpty != false { await warte(0.1) }
                if m.board?.karte(karten[0])?.verweise.map(\.name) != ["Skizze.txt"] { f.append("nicht verknüpft") }
                if m.board?.karte(karten[0])?.notiz != "" { f.append("Pfad in der Notiz: \(m.board?.karte(karten[0])?.notiz ?? "?")") }

                m.offeneKarte = karten[1]
                await warte(1)
                if let zweites = felder(inhalt).first { zweites.insertText("Hallo", replacementRange: NSRange(location: 0, length: 0)) }
                await warte(0.3)
                if m.board?.karte(karten[1])?.notiz != "Hallo" || m.board?.karte(karten[0])?.notiz != "" {
                    f.append("Text landet in der falschen Karte: „\(m.board?.karte(karten[0])?.notiz ?? "?")“ / „\(m.board?.karte(karten[1])?.notiz ?? "?")“")
                }

                // Langer Text in fester Höhe: Das Feld wächst mit, das Ende ist erreichbar.
                let lang = (1...40).map { "Zeile \($0)" }.joined(separator: "\n")
                m.aendere(board: id) { $0.aendere(karte: karten[1]) { $0.notiz = lang } }
                await warte(0.5)
                if let feld2 = felder(inhalt).first, let rahmen = feld2.enclosingScrollView {
                    if feld2.accessibilityLabel() != "Notiz" { f.append("VoiceOver: Feld heißt „\(feld2.accessibilityLabel() ?? "")“") }
                    if feld2.frame.height <= rahmen.contentSize.height + 20 { f.append("langer Text: Feld \(Int(feld2.frame.height)) statt größer als \(Int(rahmen.contentSize.height))") }
                    feld2.scrollRangeToVisible(NSRange(location: (feld2.string as NSString).length, length: 0))
                    await warte(0.3)
                    if feld2.visibleRect.maxY < feld2.bounds.maxY - 12 { f.append("Ende nicht erreichbar: sichtbar bis \(Int(feld2.visibleRect.maxY)) von \(Int(feld2.bounds.maxY))") }

                    // ⌘Z nach einer Änderung von außen (Checkliste, Widerrufen des Boards): nichts Verstümmeltes
                    fenster.makeFirstResponder(feld2)
                    m.aendere(board: id) { $0.aendere(karte: karten[1]) { $0.notiz = "kurz" } }
                    await warte(0.3)
                    feld2.insertText(" getippt", replacementRange: NSRange(location: 4, length: 0))
                    await warte(0.3)
                    m.aendere(board: id) { $0.aendere(karte: karten[1]) { $0.notiz = "von außen" } }
                    await warte(0.3)
                    fenster.makeFirstResponder(feld2)
                    _ = feld2.tryToPerform(Selector(("undo:")), with: nil)   // der Weg von ⌘Z
                    await warte(0.3)
                    if m.board?.karte(karten[1])?.notiz != "von außen" || feld2.string != "von außen" {
                        f.append("⌘Z nach Änderung von außen: „\(feld2.string)“ / „\(m.board?.karte(karten[1])?.notiz ?? "?")“")
                    }
                    // ⌘Z im Feld der einen Karte nimmt nichts aus der anderen zurück
                    feld2.insertText("!", replacementRange: NSRange(location: (feld2.string as NSString).length, length: 0))
                    feld2.breakUndoCoalescing()
                    await warte(0.3)
                } else { f.append("kein Feld für die zweite Karte") }
                m.offeneKarte = karten[0]
                await warte(1)
                if let feld1 = felder(inhalt).first {
                    let vorher = [m.board?.karte(karten[0])?.notiz, m.board?.karte(karten[1])?.notiz]
                    fenster.makeFirstResponder(feld1)
                    _ = feld1.tryToPerform(Selector(("undo:")), with: nil)   // der Weg von ⌘Z
                    await warte(0.3)
                    let nachher = [m.board?.karte(karten[0])?.notiz, m.board?.karte(karten[1])?.notiz]
                    if nachher != vorher { f.append("⌘Z über Karten hinweg: \(vorher) → \(nachher)") }
                    // und das eigene Tippen lässt sich zurücknehmen
                    feld1.insertText("neu", replacementRange: NSRange(location: 0, length: 0))
                    feld1.breakUndoCoalescing()
                    await warte(0.3)
                    let tastatur = fenster.isKeyWindow
                    _ = feld1.tryToPerform(Selector(("undo:")), with: nil)   // der Weg von ⌘Z
                    await warte(0.3)
                    // Ohne Tastaturfokus meldet AppKit ein Widerrufen nicht an den Delegaten (Testfenster hinter anderen Apps): Dann zählt nur das Feld.
                    let stand = tastatur ? m.board?.karte(karten[0])?.notiz : feld1.string
                    if stand != "" { f.append("eigenes Tippen nicht widerrufbar: „\(stand ?? "?")“") }
                }

                app.verlasseKanban()
                m.loesche(board: id)
                await m.fertigGespeichert()
                return f.isEmpty ? nil : f.joined(separator: "; ")
            }
        }
    }
}

/// Stellt dem Ablegeziel einen Zug mit Datei-URLs vor, ohne Maus und ohne die Zwischenablagen des Systems.
private final class ZugAttrappe: NSObject, NSDraggingInfo {
    let draggingPasteboard: NSPasteboard
    let draggingDestinationWindow: NSWindow?
    let draggingLocation: NSPoint
    init(ablage: NSPasteboard, fenster: NSWindow, ort: NSPoint) {
        draggingPasteboard = ablage; draggingDestinationWindow = fenster; draggingLocation = ort
    }
    var draggingSourceOperationMask: NSDragOperation { [.copy, .link, .generic] }
    var draggedImageLocation: NSPoint { draggingLocation }
    var draggedImage: NSImage? { nil }
    var draggingSource: Any? { nil }
    var draggingSequenceNumber: Int { 1 }
    var draggingFormation: NSDraggingFormation = .default
    var animatesToDestination = false
    var numberOfValidItemsForDrop = 1
    var springLoadingHighlight: NSSpringLoadingHighlight { .none }
    func slideDraggedImage(to screenPoint: NSPoint) {}
    func enumerateDraggingItems(options enumOpts: NSDraggingItemEnumerationOptions, for view: NSView?, classes classArray: [AnyClass],
                                searchOptions: [NSPasteboard.ReadingOptionKey: Any],
                                using block: @escaping (NSDraggingItem, Int, UnsafeMutablePointer<ObjCBool>) -> Void) {}
    func resetSpringLoading() {}
}
#endif
