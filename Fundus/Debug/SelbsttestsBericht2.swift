#if DEBUG
import Foundation
import AppKit

/// Selbsttests zu den Korrekturen und Funktionen nach 1.5. Angemeldet in `gruppenIntegration()`.
extension Selbsttests {
    /// Wartet bis zu 10 s, bis `fertig` gilt.
    static func warteBis(_ fertig: () async -> Bool) async -> Bool {
        for _ in 0..<100 {
            if await fertig() { return true }
            try? await Task.sleep(nanoseconds: 100_000_000)
        }
        return false
    }

    static func gruppeVorschauTeilen() {
        registriere("Vorschau: geteilte Datei bleibt, solange eine Karte sie braucht (Karte, Auswahl, Leinwand)") {
            await basisTestordner("vorschauteilen") { ordner in
                let app = kontext.app, fm = FileManager.default
                guard let vo = app.vorschauOrdner else { return "kein Vorschau-Ordner" }
                let vorher = app.aktivBoard
                app.neueLeinwand()
                guard await warteBis({ app.aktivBoard != vorher && app.eintraege.isEmpty }) else { return "keine neue Leinwand" }
                let test = app.aktivBoard
                let namen = ["a.txt", "b.txt", "c.txt"]
                for n in namen { try? Data(n.utf8).write(to: ordner.appendingPathComponent(n)) }
                app.importiere(namen.map { ordner.appendingPathComponent($0) }, an: [])
                guard await warteBis({ app.eintraege.count == 3 && app.eintraege.allSatisfy { $0.vorschau != nil } }) else { return "Karten ohne Vorschau" }
                var f: [String] = []
                func da(_ name: String) -> Bool { fm.fileExists(atPath: vo.appendingPathComponent(name).path) }
                @MainActor func kopie(_ name: String) async -> (original: Eintrag, kopie: Eintrag)? {
                    guard let o = app.eintraege.first(where: { $0.name == name }) else { return nil }
                    app.dupliziereKarteAnOrt(o.id)
                    guard await warteBis({ app.eintraege.filter { $0.name == name }.count == 2 }),
                          let k = app.eintraege.first(where: { $0.name == name && $0.id != o.id }) else { return nil }
                    return (o, k)
                }
                guard let a = await kopie("a.txt"), let b = await kopie("b.txt"), let va = a.original.vorschau, let vb = b.original.vorschau,
                      let vc = app.eintraege.first(where: { $0.name == "c.txt" })?.vorschau else { return "Kopien fehlen" }

                app.entferne(a.original)
                try? await Task.sleep(nanoseconds: 700_000_000)
                if !da(va) { f.append("Einzeln löschen: Vorschau der Kopie weg") }
                app.entferne(a.kopie)
                if await !warteBis({ !da(va) }) { f.append("letzte Karte gelöscht: Vorschau blieb liegen") }

                app.markierung = [.karte(b.original.id)]
                app.entferneMarkierung()
                try? await Task.sleep(nanoseconds: 700_000_000)
                if !da(vb) { f.append("Auswahl löschen: Vorschau der Kopie weg") }

                let boards = app.boards.count
                app.dupliziereLeinwand(test)
                guard await warteBis({ app.boards.count == boards + 1 && app.aktivBoard != test && app.eintraege.count == 2 }) else { return "Leinwand nicht dupliziert" }
                let zweite = app.aktivBoard
                app.loescheLeinwand(test)
                guard await warteBis({ app.boards.count == boards }) else { return "Leinwand nicht gelöscht" }
                try? await Task.sleep(nanoseconds: 700_000_000)
                if !da(vb) || !da(vc) { f.append("Leinwand löschen: Vorschauen der Kopie weg") }
                app.loescheLeinwand(zweite)
                if await !warteBis({ !da(vb) && !da(vc) }) { f.append("beide Leinwände weg: Vorschauen blieben liegen") }
                app.wechsleBoard(vorher)
                _ = await warteBis({ !app.eintraege.isEmpty })
                return f.isEmpty ? nil : f.joined(separator: "; ")
            }
        }
    }

    static func gruppeOfficeText() {
        registriere("Office-Text: PPTX ohne Notizen, getrennte Läufe in Word, Zellen und Absätze getrennt") {
            await basisTestordner("office") { ordner in
                let fm = FileManager.default
                func datei(_ name: String, _ inhalt: [String: String]) -> URL? {
                    let quelle = ordner.appendingPathComponent(name + ".d")
                    for (pfad, xml) in inhalt {
                        let u = quelle.appendingPathComponent(pfad)
                        try? fm.createDirectory(at: u.deletingLastPathComponent(), withIntermediateDirectories: true)
                        try? Data(xml.utf8).write(to: u)
                    }
                    let ziel = ordner.appendingPathComponent(name)
                    let p = Process()
                    p.executableURL = URL(fileURLWithPath: "/usr/bin/zip")
                    p.arguments = ["-q", "-r", ziel.path, "."]
                    p.currentDirectoryURL = quelle
                    return Prozesslauf.fuehre(p, frist: 20) ? ziel : nil
                }
                func text(_ u: URL) -> String { Textextraktion.text(fuer: u, kategorie: .office, idmlQuelle: nil, ocr: false) }
                let lauf = { (t: String) in "<w:r><w:rPr><w:b/></w:rPr><w:t xml:space=\"preserve\">\(t)</w:t></w:r>" }
                guard let docx = datei("a.docx", ["word/document.xml":
                        "<w:document><w:body><w:p>\(lauf("Rech"))\(lauf("nung"))<w:r><w:tab/></w:r>\(lauf("Müller &amp; Sohn"))</w:p><w:p><w:r><w:drawing><wp:posOffset>12345</wp:posOffset></w:drawing></w:r>\(lauf("Zweiter"))</w:p></w:body></w:document>"]),
                      let pptx = datei("b.pptx", ["ppt/slides/slide1.xml": "<p:sld><a:p><a:r><a:t>Folien</a:t></a:r><a:r><a:t>titel</a:t></a:r></a:p></p:sld>"]),
                      let xlsx = datei("c.xlsx", ["xl/sharedStrings.xml": "<sst><si><t>Netto</t></si><si><r><t>Brut</t></r><r><t>to</t></r></si></sst>"])
                else { return "Testdateien nicht angelegt" }
                var f: [String] = []
                let w = text(docx), p = text(pptx), x = text(xlsx)
                if !w.contains("Rechnung Müller & Sohn") || !w.contains("Zweiter") || w.contains("12345") { f.append("Word: „\(w)“") }
                if !p.contains("Folientitel") { f.append("PowerPoint: „\(p)“") }
                if !x.contains("Netto Brutto") { f.append("Excel: „\(x)“") }
                return f.isEmpty ? nil : f.joined(separator: "; ")
            }
        }
    }

    static func gruppeReparatur() {
        registriere("Reparatur: eindeutiger Fund wird verknüpft (⌘Z zurück), mehrdeutiger nicht") {
            await basisTestordner("reparatur") { ordner in
                let app = kontext.app, fm = FileManager.default
                func p(_ n: String) -> URL { ordner.appendingPathComponent(n) }
                func schreib(_ n: String, _ text: String) {
                    try? fm.createDirectory(at: p(n).deletingLastPathComponent(), withIntermediateDirectories: true)
                    try? Data(text.utf8).write(to: p(n))
                }
                let vorher = app.aktivBoard
                app.neueLeinwand()
                guard await warteBis({ app.aktivBoard != vorher && app.eintraege.isEmpty }) else { return "keine neue Leinwand" }
                let test = app.aktivBoard
                schreib("alt/Logo.txt", "eins"); schreib("alt/Plan.txt", "plan")
                app.importiere([p("alt/Logo.txt"), p("alt/Plan.txt")], an: [])
                guard await warteBis({ app.eintraege.count == 2 && app.eintraege.allSatisfy { $0.lesezeichen != nil } }) else { return "Karten fehlen" }
                // Zwei gleich große „Logo.txt“ an neuen Orten (mehrdeutig), „Plan.txt“ zweimal, aber nur eine in passender Größe.
                schreib("neu/a/Logo.txt", "zwei"); schreib("neu/b/Logo.txt", "drei")
                schreib("neu/a/Plan.txt", "ganz anderer, längerer Inhalt"); schreib("neu/b/Plan.txt", "PLAN")
                try? fm.removeItem(at: p("alt"))
                for e in app.eintraege { await app.ablage?.setzeLesezeichen(e.id, nil); await app.ablage?.setzeZustand(e.id, "defekt") }
                app.wechsleBoard(vorher)
                _ = await warteBis({ !app.eintraege.contains { $0.name == "Plan.txt" } })
                app.wechsleBoard(test)
                guard await warteBis({ app.eintraege.count == 2 && app.eintraege.allSatisfy(\.defekt) }) else { return "Karten nicht defekt" }
                var f: [String] = []
                @MainActor func pfad(_ name: String) -> String { app.eintraege.first { $0.name == name }?.pfad ?? "" }
                app.repariereAlle(inOrdner: p("neu"))
                if await !warteBis({ pfad("Plan.txt").hasSuffix("neu/b/Plan.txt") }) { f.append("Plan nicht über die Größe gefunden: \(pfad("Plan.txt"))") }
                if pfad("Logo.txt").contains("/neu/") { f.append("mehrdeutiges Logo trotzdem verknüpft: \(pfad("Logo.txt"))") }
                if app.reparaturMeldung?.hasPrefix("1 von 2") != true { f.append("Meldung: \(app.reparaturMeldung ?? "–")") }
                try? await Task.sleep(nanoseconds: 500_000_000)
                app.rueckgaengig()
                if await !warteBis({ pfad("Plan.txt").hasSuffix("alt/Plan.txt") && app.eintraege.first { $0.name == "Plan.txt" }?.zustand == "defekt" }) {
                    f.append("Widerrufen: \(pfad("Plan.txt"))")
                }
                app.wiederherstellen()
                if await !warteBis({ pfad("Plan.txt").hasSuffix("neu/b/Plan.txt") }) { f.append("Wiederholen: \(pfad("Plan.txt"))") }
                try? await Task.sleep(nanoseconds: 700_000_000)
                app.loescheLeinwand(test)
                _ = await warteBis({ !app.boards.contains { $0.id == test } })
                app.wechsleBoard(vorher)
                _ = await warteBis({ !app.eintraege.isEmpty })
                return f.isEmpty ? nil : f.joined(separator: "; ")
            }
        }
    }

    static func gruppeDienst() {
        registriere("Dienst „An Fundus senden“: nichts geht verloren, auch wenn die Leinwand erst später bereit ist") {
            let app = kontext.app
            let vorher = app.aktivBoard
            app.neueLeinwand()
            guard await warteBis({ app.aktivBoard != vorher && app.eintraege.isEmpty && app.notizen.isEmpty }) else { return "keine neue Leinwand" }
            let test = app.aktivBoard
            app.neuerRahmen()
            guard await warteBis({ !app.rahmenListe.isEmpty }) else { return "kein Bereich für die Präsentation" }
            app.startePraesentation()
            guard await warteBis({ app.praesentation != nil }) else { return "Präsentation startet nicht" }
            let pb = NSPasteboard.withUniqueName()
            pb.clearContents()
            pb.setString("Gesendet, während nichts gehen darf", forType: .string)
            app.empfangeVonDienst(pb)
            pb.clearContents()   // die sendende App verwendet ihre Ablage weiter
            try? await Task.sleep(nanoseconds: 700_000_000)
            var f: [String] = []
            if !app.notizen.isEmpty { f.append("während der Präsentation abgelegt") }
            app.beendePraesentation()
            if await !warteBis({ app.notizen.first?.text == "Gesendet, während nichts gehen darf" }) { f.append("nach der Präsentation nicht abgelegt") }
            pb.releaseGlobally()
            try? await Task.sleep(nanoseconds: 700_000_000)
            app.loescheLeinwand(test)
            _ = await warteBis({ !app.boards.contains { $0.id == test } })
            app.wechsleBoard(vorher)
            _ = await warteBis({ !app.eintraege.isEmpty })
            return f.isEmpty ? nil : f.joined(separator: "; ")
        }
    }

    static func gruppeNeueFunktionen() {
        registriere("Neu nach 1.5: Kommentar wird gefunden, ⌘K findet Notizen, Schlagworte und Wiedervorlage für mehrere Karten") {
            await basisTestordner("neu") { ordner in
                let app = kontext.app
                let vorher = app.aktivBoard
                app.neueLeinwand()
                guard await warteBis({ app.aktivBoard != vorher && app.eintraege.isEmpty && app.notizen.isEmpty }) else { return "keine neue Leinwand" }
                let test = app.aktivBoard
                var f: [String] = []
                let dateien = ["zzeins", "zzzwei"].map { ordner.appendingPathComponent($0 + ".txt") }
                for d in dateien { try? Data("Inhalt, siehe zzeins".utf8).write(to: d) }
                app.importiere(dateien, an: [])
                guard await warteBis({ app.eintraege.count == 2 }), let ablage = app.ablage else { return "Karten fehlen" }
                let ids = app.eintraege.map(\.id)

                // Kommentar: gefunden (Leinwandfilter und ⌘K), auch zusammen mit einem Wort aus der Datei und mit anderem Akzent.
                app.setzeKartenKommentar(ids[0], "Für Zzfrühjahr vorgemerkt")
                try? await Task.sleep(nanoseconds: 800_000_000)
                let gefunden = await ablage.suche("zzfruh inhalt")
                if gefunden?.contains(ids[0]) != true || gefunden?.contains(ids[1]) == true { f.append("Kommentarsuche: \(gefunden ?? [])") }
                if await !ablage.globalSuche("Zzfrühjahr").contains(where: { $0.id == ids[0] }) { f.append("⌘K findet den Kommentar nicht") }

                // Beide Karten passen zu „zzeins“: die mit dem Wort im Namen steht oben, auch wenn die andere neuer ist.
                let rang = await ablage.globalSuche("zzeins").map(\.name)
                if rang != ["zzeins.txt", "zzzwei.txt"] { f.append("⌘K-Reihenfolge: \(rang)") }

                // Schlagworte und Wiedervorlage für beide, je ein Widerrufen-Schritt.
                app.fuegeTags(["zzalpha", "zzbeta"], an: ids)
                if !app.eintraege.allSatisfy({ $0.tagListe == ["zzalpha", "zzbeta"] }) { f.append("Schlagworte: \(app.eintraege.map(\.tags))") }
                app.rueckgaengig()
                if await !warteBis({ app.eintraege.allSatisfy { $0.tags.isEmpty } }) { f.append("ein Widerrufen nimmt nicht alle Schlagworte zurück") }
                app.setzeWiedervorlage(ids, "2099-03-05")
                let alle = app.alleWiedervorlagen().filter { ids.contains($0.id) }, faellig = app.faelligeWiedervorlagen().filter { ids.contains($0.id) }
                if alle.count != 2 || !faellig.isEmpty { f.append("Wiedervorlagen: \(alle.count) gesamt, \(faellig.count) fällig") }
                app.rueckgaengig()
                if await !warteBis({ app.eintraege.allSatisfy { $0.wiedervorlage == nil } }) { f.append("ein Widerrufen nimmt nicht alle Daten zurück") }

                // Notiz: ⌘K findet sie über Leinwände hinweg und springt hin.
                let pb = NSPasteboard.withUniqueName()
                pb.setString("Einkauf\n- Übergrößen Zzzettel", forType: .string)
                app.empfangeVonDienst(pb)
                pb.releaseGlobally()
                guard await warteBis({ app.notizen.count == 1 }) else { return "Notiz fehlt" }
                try? await Task.sleep(nanoseconds: 700_000_000)
                guard let n = await ablage.notizSuche("ZZZETTEL übergrößen").first else { return "⌘K findet die Notiz nicht" }
                if n.titel != "Einkauf" || n.fundzeile("zzzettel") != "Übergrößen Zzzettel" { f.append("Treffer: „\(n.titel)“ / „\(n.fundzeile("zzzettel"))“") }
                app.wechsleBoard(vorher)
                _ = await warteBis({ !app.eintraege.isEmpty })
                app.springeZu(n)
                if await !warteBis({ app.aktivBoard == test && app.auswahl == .notiz(n.id) }) { f.append("Sprung zur Notiz: \(String(describing: app.auswahl))") }

                app.loescheLeinwand(test)
                _ = await warteBis({ !app.boards.contains { $0.id == test } })
                app.wechsleBoard(vorher)
                _ = await warteBis({ !app.eintraege.isEmpty })
                return f.isEmpty ? nil : f.joined(separator: "; ")
            }
        }
    }

    static func gruppeKleines() {
        registriere("Titel aus dem Netz: Zeichencodes werden in einem Durchgang aufgelöst") {
            let ist = WebErfassung.entschluessle("A &#8211; B &amp;#8211; &auml;&#x2019; &unbekannt; R&D")
            return ist == "A – B &#8211; ä’ &unbekannt; R&D" ? nil : "„\(ist)“"
        }

        registriere("Mehreres ablegen: Raster ohne Überlappung; ⌘A markiert alles, bei Textsuche nur die Treffer") {
            await basisTestordner("raster") { ordner in
                let app = kontext.app
                let vorher = app.aktivBoard
                app.neueLeinwand()
                guard await warteBis({ app.aktivBoard != vorher && app.eintraege.isEmpty && app.notizen.isEmpty }) else { return "keine neue Leinwand" }
                var f: [String] = []
                let punkte = app.ablagePunkte(5, ab: CGPoint(x: 100, y: 100))
                for (i, a) in punkte.enumerated() {
                    for b in punkte.dropFirst(i + 1) where abs(a.x - b.x) < 190 && abs(a.y - b.y) < 210 { f.append("Überlappung bei \(a) und \(b)") }
                }
                let dateien = ["zzraster", "zzandere", "zzdritte"].map { ordner.appendingPathComponent($0 + ".txt") }
                for d in dateien { try? Data("Inhalt".utf8).write(to: d) }
                app.importiere(dateien, an: app.ablagePunkte(3, ab: CGPoint(x: 100, y: 100)))
                app.neuerZettel()
                guard await warteBis({ app.eintraege.count == 3 && app.notizen.count == 1 }) else { return "Karten oder Zettel fehlen" }
                // ⌘A als echter Tastendruck durch den Tasten-Monitor; der neue Zettel darf dafür nicht mehr die Tastatur haben.
                guard let fenster = app.fensterBezug.fenster else { return "kein Fenster" }
                fenster.makeFirstResponder(nil)
                app.markierung = []; app.auswahl = nil
                NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: .command, timestamp: ProcessInfo.processInfo.systemUptime,
                                 windowNumber: fenster.windowNumber, context: nil, characters: "a", charactersIgnoringModifiers: "a",
                                 isARepeat: false, keyCode: 0).map { NSApp.postEvent($0, atStart: false) }
                if await !warteBis({ app.markierung.count == 4 }) { f.append("⌘A: \(app.markierung.count) statt 4") }
                app.suchtext = "zzraster"
                if await !warteBis({ app.trefferIDs?.count == 1 }) { f.append("Textsuche: \(app.trefferIDs ?? [])") }
                app.markiereAlles()
                if app.markierung.count != 1 || app.markierung.contains(where: { if case .karte = $0 { return false }; return true }) {
                    f.append("⌘A bei Textsuche: \(app.markierung)")
                }
                app.suchtext = ""
                // Der Weg hinter „Dateien hinzufügen …“ (ohne den Dialog): mittig im Ausschnitt, markiert, mit einem ⌘Z wieder weg.
                let weitere = ["zzmitteeins", "zzmittezwei"].map { ordner.appendingPathComponent($0 + ".txt") }
                for d in weitere { try? Data("Inhalt".utf8).write(to: d) }
                app.importiereMittig(weitere)
                if await !warteBis({ app.eintraege.count == 5 && app.markierung.count == 2 }) {
                    f.append("Dateien hinzufügen: \(app.eintraege.count) Karten, \(app.markierung.count) markiert")
                }
                let neue = app.eintraege.filter { app.markierung.contains(.karte($0.id)) }
                let mx = neue.map { $0.x + $0.breite / 2 }.reduce(0, +) / Double(max(1, neue.count))
                let my = neue.map { $0.y + $0.hoehe / 2 }.reduce(0, +) / Double(max(1, neue.count))
                let soll = CGPoint(x: (app.leinwandGroesse.width / 2 - app.schwenk.width) / app.zoom,
                                   y: (app.leinwandGroesse.height / 2 - app.schwenk.height) / app.zoom)
                if abs(mx - soll.x) > 30 || abs(my - soll.y) > 30 { f.append("Dateien hinzufügen: Mitte \(mx)/\(my) statt \(soll)") }
                app.rueckgaengig()
                if await !warteBis({ app.eintraege.count == 3 }) { f.append("⌘Z nach Dateien hinzufügen: \(app.eintraege.count) Karten") }
                // Das Raster neben einer offenen Mappe: Ragte eine Zelle hinein, wird gestapelt statt verteilt.
                app.neuerOrdner()
                guard await warteBis({ app.ordnerListe.count == 1 }), let o = app.ordnerListe.first else { return "keine Mappe" }
                let neben = app.ablagePunkte(4, ab: CGPoint(x: o.x - 222, y: o.y + 10))
                if neben.last != CGPoint(x: o.x - 222 + 78, y: o.y + 10 + 78) { f.append("neben der Mappe nicht gestapelt: \(neben)") }
                return f.isEmpty ? nil : f.joined(separator: "; ")
            }
        }

        registriere("Sicherung/Paket: gescheiterte Kopien werden gemeldet, eingefügte Bilder auch regulär gesichert") {
            await basisTestordner("kopien") { ordner in
                let fm = FileManager.default
                func neu(_ n: String) -> URL {
                    let u = ordner.appendingPathComponent(n, isDirectory: true)
                    try? fm.createDirectory(at: u, withIntermediateDirectories: true)
                    return u
                }
                let lib = neu("lib"), ziel = neu("ziel"), zwischen = neu("zwischen"), erfasst = neu("lib/.erfasst")
                guard (try? Ablage(dbURL: lib.appendingPathComponent("Fundus.db"))) != nil else { return "keine Bibliothek" }
                let gut = erfasst.appendingPathComponent("gut.png"), zu = erfasst.appendingPathComponent("zu.png")
                try? Data("gut".utf8).write(to: gut); try? Data("zu".utf8).write(to: zu)
                try? fm.setAttributes([.posixPermissions: 0o000], ofItemAtPath: zu.path)
                defer { try? fm.setAttributes([.posixPermissions: 0o644], ofItemAtPath: zu.path) }
                var f: [String] = []
                let r = Sicherung.sichere(quelle: lib, ziel: ziel, gross: false, vorschau: nil, erfasst: erfasst, zwischenordner: zwischen)
                let spiegel = ziel.appendingPathComponent("Fundus-Sicherung/erfasst")
                if !r.ok || !r.warnung || !fm.fileExists(atPath: spiegel.appendingPathComponent("gut.png").path) { f.append("Sicherung: \(r)") }

                let karte = Eintrag(id: 1, pfad: zu.path, name: "zu.png", endung: "png", kategorie: .bild, groesse: 2,
                                    x: 0, y: 0, breite: 10, hoehe: 10, vorschau: nil, idmlQuelle: nil, zustand: "ok", ordnerID: nil)
                let p = Paket.exportiere(eintraege: [karte], boardName: "T", ziel: neu("paket"))
                let manifest = p.ordner.flatMap { try? String(contentsOf: $0.appendingPathComponent("Manifest.md"), encoding: .utf8) } ?? ""
                if !p.meldung.contains("unvollständig") || !manifest.contains("(nicht kopiert)") { f.append("Paket: \(p.meldung)") }
                return f.isEmpty ? nil : f.joined(separator: "; ")
            }
        }

        registriere("Wiederherstellung: Stand der Sicherung zurück, bisheriger als Kopie; Unbrauchbares ändert nichts") {
            await basisTestordner("zurueck") { ordner in
                let fm = FileManager.default
                func neu(_ n: String) -> URL {
                    let u = ordner.appendingPathComponent(n, isDirectory: true)
                    try? fm.createDirectory(at: u, withIntermediateDirectories: true)
                    return u
                }
                let lib = neu("lib"), ziel = neu("ziel"), zwischen = neu("zwischen"), erfasst = neu("lib/.erfasst"), vorschau = neu("lib/.vorschau")
                let db = lib.appendingPathComponent("Fundus.db")
                func zahl(_ url: URL) -> Int { (try? Datenbank(pfad: url.path))?.lies("SELECT COUNT(*) FROM notiz", [], { $0.ganz(0) }).first ?? -1 }
                try? Data("bild".utf8).write(to: erfasst.appendingPathComponent("a.png"))
                try? Data("alt".utf8).write(to: vorschau.appendingPathComponent("1.png"))
                var a: Ablage? = try? Ablage(dbURL: db, journal: .wal)
                guard await a?.fuegeNotiz(board: 1, x: 0, y: 0) != nil else { return "keine Bibliothek" }
                let r = Sicherung.sichere(quelle: lib, ziel: ziel, gross: true, vorschau: vorschau, erfasst: erfasst, zwischenordner: zwischen)
                let wochen = ziel.appendingPathComponent("Fundus-Sicherung/woechentlich")
                guard r.ok, let stand = try? fm.contentsOfDirectory(atPath: wochen.path).first(where: { !$0.hasPrefix(".") }),
                      let q = Wiederherstellung.quelle(wochen.appendingPathComponent(stand)) else { return "keine Sicherung: \(r.meldung)" }
                _ = await a?.fuegeNotiz(board: 1, x: 10, y: 10)
                try? fm.removeItem(at: erfasst.appendingPathComponent("a.png"))
                try? Data("neu".utf8).write(to: vorschau.appendingPathComponent("1.png"))
                await a?.schliesse(); a = nil
                var f: [String] = []
                guard let erg = try? Wiederherstellung.spieleZurueck(q, in: lib) else { return "Zurückspielen warf" }
                if zahl(db) != 1 { f.append("Notizen nach dem Zurückspielen: \(zahl(db))") }
                if erg.sicherheit.map(zahl) != 2 { f.append("Sicherheitskopie: \(erg.sicherheit.map(zahl) ?? -1)") }
                if (try? Data(contentsOf: erfasst.appendingPathComponent("a.png"))) != Data("bild".utf8) { f.append("eingefügtes Bild fehlt") }
                if (try? Data(contentsOf: vorschau.appendingPathComponent("1.png"))) != Data("alt".utf8) { f.append("Vorschau nicht vom gesicherten Stand") }
                let kaputt = ordner.appendingPathComponent("Fundus-kaputt.db")
                try? Data("kein sqlite".utf8).write(to: kaputt)
                if let k = Wiederherstellung.quelle(kaputt), (try? Wiederherstellung.spieleZurueck(k, in: lib)) != nil { f.append("kaputte Datei angenommen") }
                if zahl(db) != 1 { f.append("kaputte Datei hat die Bibliothek verändert") }
                if fm.fileExists(atPath: db.path + ".neu") { f.append("Zwischendatei blieb liegen") }
                return f.isEmpty ? nil : f.joined(separator: "; ")
            }
        }

        registriere("Schreibfehler der offenen Bibliothek erscheint als Banner und kommt nach dem Wegklicken wieder") {
            let app = kontext.app
            guard let db = try? Datenbank(pfad: kontext.ort.appendingPathComponent("Fundus.db").path) else { return "keine Verbindung" }
            var f: [String] = []
            for runde in 1...2 {
                db.schreibe("INSERT INTO board(id,name) SELECT id,name FROM board LIMIT 1")   // doppelte Kennung: scheitert, ändert nichts
                if await !warteBis({ app.syncMeldungen.contains { $0.id == "schreibfehler" } }) { f.append("Runde \(runde): kein Banner") }
                if let m = app.syncMeldungen.first(where: { $0.id == "schreibfehler" }) { app.verbergeSyncMeldung(m) }
                if app.syncMeldungen.contains(where: { $0.id == "schreibfehler" }) { f.append("Runde \(runde): Banner bleibt") }
            }
            return f.isEmpty ? nil : f.joined(separator: "; ")
        }

        registriere("Kanban: Karte auf ein anderes Board verschieben (⌘Z, Wiederholen), Weblinks ablegen") {
            let app = kontext.app
            let a = app.kanban.neuesBoard(.einfach, name: "Zz Quelle"), b = app.kanban.neuesBoard(.einfach, name: "Zz Ziel")
            app.zeigeKanban(a)
            guard await warteBis({ app.aktivesKanban == a }), let ablage = app.ablage,
                  let spalte = app.kanban.board?.spalten.first?.id else { return "kein Board" }
            var f: [String] = []
            app.kanban.neueKarte("Zzumzug", in: spalte)
            guard let id = app.kanban.board?.spalten.first?.karten.first?.id else { return "keine Karte" }
            /// Wo die Karte steht – im Speicher und in der Bibliothek.
            @MainActor func pruefe(_ wann: String, auf soll: String) async {
                await app.kanban.fertigGespeichert()
                let im = app.kanban.boards.filter { $0.karte(id) != nil }.map(\.id)
                let gespeichert = await ablage.ladeKanban().filter { $0.karte(id) != nil }.map(\.id)
                if im != [soll] || gespeichert != [soll] { f.append("\(wann): \(im.count)× im Speicher, \(gespeichert.count)× gespeichert") }
            }
            app.kanban.verschiebe(karte: id, aufBoard: b)
            await pruefe("verschoben", auf: b)
            app.kanban.rueckgaengig()
            await pruefe("widerrufen", auf: a)
            app.kanban.wiederholen()
            await pruefe("wiederholt", auf: b)
            app.kanban.rueckgaengig()
            await pruefe("nochmal widerrufen", auf: a)

            let eins = URL(string: "https://www.example.invalid/eins")!, zwei = URL(string: "https://zwei.example.invalid/x")!
            app.kanbanNimmLinks([eins, zwei], board: a, an: .spalte(spalte))
            let oben = app.kanban.board?.spalten.first?.karten.prefix(2).map { $0.titel + " " + $0.notiz }
            if oben != ["example.invalid https://www.example.invalid/eins", "zwei.example.invalid https://zwei.example.invalid/x"] { f.append("Spalte: \(oben ?? [])") }
            app.kanbanNimmLinks([zwei, zwei], board: a, an: .karte(id))
            if app.kanban.board?.karte(id)?.notiz != zwei.absoluteString { f.append("Karte: „\(app.kanban.board?.karte(id)?.notiz ?? "–")“") }

            app.verlasseKanban()
            app.kanban.loesche(board: a); app.kanban.loesche(board: b)
            await app.kanban.fertigGespeichert()
            return f.isEmpty ? nil : f.joined(separator: "; ")
        }
    }

    static func gruppeMarkierungZiehen() {
        registriere("Leinwand/Markierung ziehen: Mappeninhalt zieht mit, alles in der Bibliothek, ein ⌘Z stellt alles her") {
            let app = kontext.app
            let vorher = app.aktivBoard
            app.neueLeinwand()
            guard await warteBis({ app.aktivBoard != vorher && app.eintraege.isEmpty && app.notizen.isEmpty }),
                  let ablage = app.ablage else { return "keine neue Leinwand" }
            let board = app.aktivBoard
            guard let mappe = await ablage.fuegeOrdner(board: board, x: 2000, y: 2000),
                  let drin = await ablage.fuegeNotiz(board: board, x: 2040, y: 2060, zettel: true),
                  let frei = await ablage.fuegeNotiz(board: board, x: 100, y: 100) else { return "Anlegen scheitert" }
            await ablage.setzeNotizOrdner(drin.id, ordnerID: mappe.id)
            app.wechsleBoard(vorher)
            guard await warteBis({ app.geladenesBoard == vorher }) else { return "Wechsel weg" }
            app.wechsleBoard(board)
            guard await warteBis({ app.geladenesBoard == board && app.notizen.count == 2 }) else { return "Wechsel zurück" }
            /// Lage und Mappe aller Objekte, aus dem Speicher bzw. aus der Bibliothek.
            func lage(_ n: [Notiz], _ o: [Ordner]) -> [String] {
                (n.map { "n\($0.id) \(Int($0.x))/\(Int($0.y)) \($0.ordnerID ?? 0)" } + o.map { "o\($0.id) \(Int($0.x))/\(Int($0.y))" }).sorted()
            }
            func gespeichert() async -> [String] {
                let b = await ablage.ladeBoard(board)
                return lage(b.notizen, b.ordner)
            }
            let anfang = lage(app.notizen, app.ordnerListe)
            var f: [String] = []
            app.markierung = [.notiz(frei.id), .ordner(mappe.id)]
            for i in 1...5 { app.ziehe(um: CGSize(width: i * 10, height: i * 6)) }
            if lage(app.notizen, app.ordnerListe) != anfang { f.append("Modell schon beim Ziehen geändert") }
            if !app.zugBeteiligt.contains(.notiz(drin.id)) { f.append("Mappeninhalt zieht nicht mit: \(app.zugBeteiligt)") }
            if app.zug.versatz != CGSize(width: 50, height: 30) { f.append("Versatz \(app.zug.versatz)") }
            if !app.beendeZug() || app.beendeZug() { f.append("Loslassen nicht genau einmal") }
            if !app.zugBeteiligt.isEmpty || app.zug.versatz != .zero { f.append("Zug nicht aufgeräumt") }
            let soll = ["n\(drin.id) 2090/2090 \(mappe.id)", "n\(frei.id) 150/130 0", "o\(mappe.id) 2050/2030"].sorted()
            if lage(app.notizen, app.ordnerListe) != soll { f.append("im Speicher: \(lage(app.notizen, app.ordnerListe))") }
            try? await Task.sleep(nanoseconds: 700_000_000)
            let db1 = await gespeichert()
            if db1 != soll { f.append("in der Bibliothek: \(db1)") }
            app.rueckgaengig()
            try? await Task.sleep(nanoseconds: 900_000_000)
            let db2 = await gespeichert()
            if lage(app.notizen, app.ordnerListe) != anfang || db2 != anfang { f.append("nach ⌘Z: \(db2) statt \(anfang)") }
            app.leereAuswahl()
            return f.isEmpty ? nil : f.joined(separator: "; ")
        }
    }

    /// Muss als LETZTE Gruppe laufen: Sie ersetzt die Datei der Bibliothek, `kontext.db` sieht danach den alten Stand.
    static func gruppeZurueckspielen() {
        registriere("Sicherung zurückspielen: die App schließt, ersetzt und öffnet wieder") {
            await basisTestordner("zurueck-app") { _ in
                let app = kontext.app
                let fm = FileManager.default
                let ziel = fm.temporaryDirectory.appendingPathComponent("fundus-zurueck-\(UUID().uuidString.prefix(8))", isDirectory: true)
                defer { try? fm.removeItem(at: ziel) }
                try? fm.createDirectory(at: ziel, withIntermediateDirectories: true)
                let zwischen = ziel.appendingPathComponent("zwischen", isDirectory: true)
                try? fm.createDirectory(at: zwischen, withIntermediateDirectories: true)
                guard let ort = app.dbOrt else { return "keine Bibliothek" }
                let karten = app.eintraege.count, notizen = app.notizen.count
                let r = Sicherung.sichere(quelle: ort, ziel: ziel, gross: false, vorschau: nil, erfasst: nil, zwischenordner: zwischen)
                let regulaer = ziel.appendingPathComponent("Fundus-Sicherung/regelmaessig")
                guard r.ok, let datei = try? fm.contentsOfDirectory(atPath: regulaer.path).first(where: { $0.hasSuffix(".db") }) else { return "keine Sicherung: \(r.meldung)" }
                let pb = NSPasteboard.withUniqueName()
                pb.setString("Nach der Sicherung entstanden", forType: .string)
                app.empfangeVonDienst(pb)
                pb.releaseGlobally()
                guard await warteBis({ app.notizen.count == notizen + 1 }) else { return "Notiz fehlt" }
                try? await Task.sleep(nanoseconds: 700_000_000)
                let erg = await app.spieleSicherungZurueck(regulaer.appendingPathComponent(datei))
                if !erg.ok { return "Zurückspielen: \(erg.text)" }
                if await !warteBis({ app.bereit && app.eintraege.count == karten && app.notizen.count == notizen }) {
                    return "danach: bereit \(app.bereit), \(app.eintraege.count)/\(karten) Karten, \(app.notizen.count)/\(notizen) Notizen"
                }
                return nil
            }
        }
    }
}
#endif
