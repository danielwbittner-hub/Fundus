#if DEBUG
import Foundation
import AppKit

/// Selbsttests zur Abdeckung von „Widerrufen/Wiederholen“ (Paket U8, Übersicht: docs/UNDO-AUDIT.md). Jede Aktion läuft denselben Zyklus:
/// Ausgangsstand lesen → Aktion → (Speicher UND Datenbank ändern sich) → Widerrufen = Ausgangsstand → Wiederholen = Stand nach der Aktion
/// → Widerrufen. „Stand“ heißt: alle fünf Listen der Leinwand im Speicher und aus der Datenbank (`ladeBoard`), dazu `erstellt`,
/// `datei_geaendert` und `indiziert` je Karte. Dazu: keine verwaisten Zeilen (Fremdschlüssel, Volltext, Verbindungen, Vektoren,
/// Tag-Tabellen), Vektoren folgen Tags/Kommentar/Löschen, Sammlungen zählen nach dem Schritt neu. Angemeldet in `gruppenIntegration()`.
/// Alles läuft nur auf der Demo-Bibliothek (nicht mit `--bibliothek-kopie`) und stellt sie wieder her; die Bedeutungssuche läuft mit einer
/// flüchtigen Suite im Testordner und wird nie dauerhaft eingeschaltet.
extension Selbsttests {
    // MARK: Messen

    private struct UndoStand: Equatable {
        var speicher: Schnappschuss
        var datenbank: Schnappschuss
        var zeilen: [String]   // erstellt · datei_geaendert · indiziert je Karte: stehen nicht im Modell, gehören aber zum Stand
        var abgeglichen: Bool { speicher == datenbank }
        /// Ohne das, was beim Wiederholen neu berechnet wird (Vorschaudatei, `indiziert`): eine ⌥-Kopie teilt die Vorschau des Originals und
        /// bekommt beim Wiederholen eine eigene.
        var grob: UndoStand {
            var s = self
            for i in s.speicher.eintraege.indices { s.speicher.eintraege[i].vorschau = nil }
            for i in s.datenbank.eintraege.indices { s.datenbank.eintraege[i].vorschau = nil }
            s.zeilen = s.zeilen.map { String($0.split(separator: ",").dropLast().joined(separator: ",")) }
            return s
        }
    }

    private static func undoNormal(_ e: [Eintrag], _ o: [Ordner], _ n: [Notiz], _ v: [Verbindung], _ r: [Rahmen]) -> Schnappschuss {
        Schnappschuss(eintraege: e.sorted { $0.id < $1.id }, ordner: o.sorted { $0.id < $1.id }, notizen: n.sorted { $0.id < $1.id },
                      verbindungen: v.sorted { $0.id < $1.id }, rahmen: r.sorted { $0.id < $1.id })
    }

    private static func undoStand() async -> UndoStand? {
        let app = kontext.app
        guard let a = app.ablage else { return nil }
        let board = app.aktivBoard
        let b = await a.ladeBoard(board)
        let zeilen = kontext.db.lies("SELECT id,erstellt,datei_geaendert,indiziert FROM eintrag WHERE board_id=? ORDER BY id", [.ganz(board)]) {
            "\($0.ganz(0)): erstellt \($0.komma(1)), geändert \($0.komma(2)), indiziert \($0.ganz(3))"
        }
        return UndoStand(speicher: undoNormal(app.eintraege, app.ordnerListe, app.notizen, app.verbindungen, app.rahmenListe),
                         datenbank: undoNormal(b.eintraege, b.ordner, b.notizen, b.verbindungen, b.rahmen), zeilen: zeilen)
    }

    /// Wartet, bis der Stand ruhig ist (mehrmals gleich gelesen, Speicher = Datenbank) und – falls gegeben – `ziel` erreicht bzw. der Speicher
    /// von `nicht` verschieden ist. nil = nach `sekunden` nicht eingetreten (ein Zeitablauf ist hier ein Fehler, keine Warnung).
    private static func undoRuhe(ziel: UndoStand? = nil, nicht: UndoStand? = nil, grob: Bool = false, lesungen: Int = 3, sekunden: Double = 12) async -> UndoStand? {
        var vorige: UndoStand?
        var gleich = 0
        let ende = Date().addingTimeInterval(sekunden)
        while Date() < ende {
            if let s = await undoStand(), s.abgeglichen, ziel.map({ grob ? s.grob == $0.grob : s == $0 }) ?? true, nicht.map({ s.speicher != $0.speicher }) ?? true {
                gleich = s == vorige ? gleich + 1 : 1
                vorige = s
                if gleich >= lesungen { return s }
            } else { vorige = nil; gleich = 0 }
            await Entwicklung.pause(0.1)
        }
        return nil
    }

    /// Kurzer Text, was an zwei Ständen verschieden ist (IDs und das erste abweichende Objekt).
    private static func undoUnterschied(_ a: UndoStand?, _ b: UndoStand?) -> String {
        guard let a, let b else { return "Stand nicht lesbar" }
        var t: [String] = []
        func teil<T: Identifiable & Equatable>(_ n: String, _ x: [T], _ y: [T]) where T.ID == Int {
            let xs = Dictionary(x.map { ($0.id, $0) }, uniquingKeysWith: { p, _ in p }), ys = Dictionary(y.map { ($0.id, $0) }, uniquingKeysWith: { p, _ in p })
            let nurX = xs.keys.filter { ys[$0] == nil }.sorted(), nurY = ys.keys.filter { xs[$0] == nil }.sorted()
            let anders = xs.keys.filter { id in ys[id].map { $0 != xs[id]! } ?? false }.sorted()
            if !nurX.isEmpty { t.append("\(n) nur links \(nurX)") }
            if !nurY.isEmpty { t.append("\(n) nur rechts \(nurY)") }
            if let id = anders.first {
                let felder = zip(Mirror(reflecting: xs[id]!).children, Mirror(reflecting: ys[id]!).children)
                    .filter { String(describing: $0.value) != String(describing: $1.value) }
                    .map { "\($0.label ?? "?"): \(String(describing: $0.value).prefix(60)) ≠ \(String(describing: $1.value).prefix(60))" }
                t.append("\(n) anders \(anders), \(felder.joined(separator: ", "))")
            }
        }
        func stand(_ w: String, _ x: Schnappschuss, _ y: Schnappschuss) {
            teil("\(w) Karten", x.eintraege, y.eintraege); teil("\(w) Mappen", x.ordner, y.ordner); teil("\(w) Textfelder", x.notizen, y.notizen)
            teil("\(w) Verbindungen", x.verbindungen, y.verbindungen); teil("\(w) Bereiche", x.rahmen, y.rahmen)
        }
        stand("Speicher", a.speicher, b.speicher)
        stand("Datenbank", a.datenbank, b.datenbank)
        if !a.abgeglichen { stand("links Speicher≠Datenbank:", a.speicher, a.datenbank) }
        if a.zeilen != b.zeilen { t.append("Zeiten/Index: " + Set(a.zeilen).symmetricDifference(Set(b.zeilen)).sorted().prefix(4).joined(separator: " | ")) }
        return t.isEmpty ? "kein Unterschied gefunden" : t.joined(separator: "; ")
    }

    /// Verwaiste Zeilen: Fremdschlüssel, Volltext ohne Karte, Verbindungen ohne Ende, abgeleitete Tabellen ohne Karte.
    private static func undoWaisen() -> [String] {
        let db = kontext.db
        func n(_ sql: String) -> Int { db.lies(sql) { $0.ganz(0) }.first ?? 0 }
        var f: [String] = []
        let fk = db.lies("PRAGMA foreign_key_check") { $0.text(0) }
        if !fk.isEmpty { f.append("foreign_key_check: \(fk.count) Verstöße (\(Set(fk).sorted().joined(separator: ",")))") }
        let vt = n("SELECT COUNT(*) FROM volltext WHERE rowid NOT IN (SELECT id FROM eintrag)")
        if vt > 0 { f.append("\(vt) Volltext-Zeilen ohne Karte") }
        func ende(_ s: String) -> String {
            "(\(s)_art=0 AND \(s)_id NOT IN (SELECT id FROM eintrag)) OR (\(s)_art=1 AND \(s)_id NOT IN (SELECT id FROM notiz)) OR (\(s)_art=2 AND \(s)_id NOT IN (SELECT id FROM ordner))"
        }
        let vb = n("SELECT COUNT(*) FROM verbindung WHERE \(ende("a")) OR \(ende("b"))")
        if vb > 0 { f.append("\(vb) Verbindungen ohne Ende") }
        for t in ["vektor", "tag_vorschlag", "tag_beschreibung", "tag_analysestand", "tag_bildvektor"]
        where n("SELECT COUNT(*) FROM sqlite_master WHERE type='table' AND name='\(t)'") > 0 {
            let w = n("SELECT COUNT(*) FROM \(t) WHERE eintrag_id NOT IN (SELECT id FROM eintrag)")
            if w > 0 { f.append("\(w) Zeilen in \(t) ohne Karte") }
        }
        return f
    }

    // MARK: Rahmen eines Tests

    /// Nur Demo (schreibt), Leinwand 1 offen; stellt Auswahl, Kamera und Modi wieder her und prüft am Ende, dass der Stand der Demo wieder der
    /// Anfangsstand ist und nichts verwaist.
    private static func imUndoLabor(_ lauf: () async -> String?) async -> String? {
        let app = kontext.app
        guard DemoBibliothek.erwarteteZahlen(in: kontext.ort) != nil else { return ueberspringe("nur auf der Demo-Bibliothek (der Test schreibt)") }
        guard app.ablage != nil, app.praesentation == nil, app.aktivBoard == 1, app.eintraege.count >= 15 else { return "Ausgangslage: Demo-Leinwand 1 nicht offen" }
        let (auswahl, markierung, zoom, schwenk, rahmen) = (app.auswahl, app.markierung, app.zoom, app.schwenk, app.aktiverRahmen)
        defer {
            app.verbindungAbbrechen(); app.auswahl = auswahl; app.markierung = markierung
            app.zoom = zoom; app.schwenk = schwenk; app.aktiverRahmen = rahmen
        }
        guard let start = await undoRuhe() else { return "Ausgangsstand wird nicht ruhig: " + undoUnterschied(await undoStand(), await undoStand()) }
        if let meldung = await lauf() { return meldung }
        guard await undoRuhe(ziel: start) != nil else { return "Demo nicht wiederhergestellt: " + undoUnterschied(await undoStand(), start) }
        let waisen = undoWaisen()
        return waisen.isEmpty ? nil : "Verwaiste Zeilen: " + waisen.joined(separator: "; ")
    }

    /// Ein Zyklus: Aktion → Widerrufen = vorher → Wiederholen = nachher → Widerrufen = vorher. `nachlauf`: Sekunden, die Hintergrundarbeit
    /// (Vorschau, Lesezeichen, Index) nach der Aktion noch braucht, bevor „nachher“ gemessen wird.
    private static func undoZyklus(_ name: String, nachlauf: Double = 0, grob: Bool = false, _ aktion: () async -> Void) async -> String? {
        guard let vorher = await undoRuhe() else { return "\(name): Ausgangsstand nicht ruhig" }
        guard let fehler = await undoZyklusLauf(name, vorher, nachlauf, grob, aktion) else { return nil }
        // Fehlgeschlagen: bis zu drei Schritte zurück, damit die übrigen Fälle (und die Demo) nicht im Zwischenstand weiterlaufen.
        for _ in 0..<3 where kontext.app.kannUndo {
            if await undoRuhe(ziel: vorher, sekunden: 3) != nil { break }
            kontext.app.rueckgaengig()
        }
        return fehler
    }

    private static func undoZyklusLauf(_ name: String, _ vorher: UndoStand, _ nachlauf: Double, _ grob: Bool, _ aktion: () async -> Void) async -> String? {
        let app = kontext.app
        await aktion()
        if nachlauf > 0 { await Entwicklung.pause(nachlauf) }
        guard let nachher = await undoRuhe(nicht: vorher) else {
            return "\(name): Aktion ändert Speicher und Datenbank nicht gemeinsam (\(undoUnterschied(await undoStand(), vorher)))"
        }
        guard app.kannUndo else { return "\(name): kein Widerrufen-Schritt" }
        app.rueckgaengig()
        guard await undoRuhe(ziel: vorher) != nil else { return "\(name): Widerrufen stellt den Ausgangsstand nicht her: " + undoUnterschied(await undoStand(), vorher) }
        guard app.kannRedo else { return "\(name): kein Wiederholen-Schritt" }
        app.wiederherstellen()
        guard await undoRuhe(ziel: nachher, grob: grob) != nil else { return "\(name): Wiederholen stellt den Stand nach der Aktion nicht her: " + undoUnterschied(await undoStand(), nachher) }
        app.rueckgaengig()
        guard await undoRuhe(ziel: vorher) != nil else { return "\(name): zweites Widerrufen: " + undoUnterschied(await undoStand(), vorher) }
        return nil
    }

    private static func undoMelde(_ f: [String]) -> String? { f.isEmpty ? nil : f.joined(separator: "; ") }

    // MARK: Die Gruppe

    static func gruppeUndoUI() {
        registriere("Widerrufen/Anlegen: Textfeld (⌘V), Link, Mappe, Bereich, Datei (⌘V und Drop), ⌥-Kopie – Widerrufen und Wiederholen stellen Speicher und Datenbank her") {
            await imUndoLabor {
                let app = kontext.app
                var f: [String] = []
                @MainActor func z(_ name: String, nachlauf: Double = 0, grob: Bool = false, _ aktion: () async -> Void) async {
                    if let m = await undoZyklus(name, nachlauf: nachlauf, grob: grob, aktion) { f.append(m) }
                }
                let pb = NSPasteboard(name: NSPasteboard.Name("de.dwbkd.fundus.dev.undotest-\(UUID().uuidString.prefix(8))"))
                defer { pb.releaseGlobally() }
                await z("Text einfügen (⌘V)") {
                    pb.clearContents(); pb.setString("Undo-Test: eingefügter Text", forType: .string)
                    _ = app.verarbeitePasteboard(pb, an: CGPoint(x: 2600, y: 40))
                }
                await z("Link einfügen (⌘V mit Adresse)") {
                    pb.clearContents(); pb.setString("https://undo-test.example/seite", forType: .string)
                    _ = app.verarbeitePasteboard(pb, an: CGPoint(x: 2600, y: 200))
                }
                await z("Website-Link anlegen") { app.fuegeWeblink(adresse: "https://undo-test.example/zwei", titel: "Undo-Link", kommentar: "Kommentar") }
                await z("Mappe anlegen") { app.neuerOrdner() }
                let kamera = (app.zoom, app.schwenk)
                await z("Bereich anlegen") { app.neuerRahmen() }
                (app.zoom, app.schwenk) = kamera
                _ = await basisTestordner("undo-import") { ordner in
                    let datei = ordner.appendingPathComponent("undo-import-test.txt")
                    try? Data("Undo-Test Importdatei".utf8).write(to: datei)
                    await z("Datei per Drop", nachlauf: 1.5) { app.importiere([datei], an: [CGPoint(x: 2600, y: 400)]) }
                    await z("Datei per ⌘V", nachlauf: 1.5) {
                        pb.clearContents(); pb.writeObjects([datei as NSURL])
                        _ = app.verarbeitePasteboard(pb, an: CGPoint(x: 2600, y: 700))
                    }
                    return 0
                }
                guard let karte = app.eintraege.first(where: { $0.name == "Konzept_v1.pdf" }) else { return "Demo-Karte Konzept_v1.pdf fehlt" }
                await z("⌥-Kopie einer Karte", nachlauf: 1, grob: true) { app.beginneAktion(); app.dupliziereKarteAnOrt(karte.id) }
                guard let zettel = app.notizen.first(where: { $0.zettel }) else { return "Demo-Zettel fehlt" }
                await z("⌥-Kopie eines Textfelds") { app.beginneAktion(); app.dupliziereNotizAnOrt(zettel.id) }
                return undoMelde(f)
            }
        }

        registriere("Widerrufen/Ändern: Verschieben, Skalieren, in/aus Mappe ziehen, Farbe, Symbol, Stil, Umbenennen, Tags, Kommentar, Checkliste, Link bearbeiten") {
            await imUndoLabor {
                let app = kontext.app
                var f: [String] = []
                @MainActor func z(_ name: String, _ aktion: () async -> Void) async { if let m = await undoZyklus(name, aktion) { f.append(m) } }
                guard let k = app.eintraege.first(where: { $0.name == "Konzept_v1.pdf" }),
                      let k2 = app.eintraege.first(where: { $0.name == "Konzept_v2.pdf" }),
                      let rein = app.eintraege.first(where: { $0.name == "Altes_Angebot_2024.pdf" }),
                      let raus = app.eintraege.first(where: { $0.name == "Foto_Schaufenster.jpg" }),
                      let link = app.eintraege.first(where: { $0.istWeblink && !$0.defekt }),
                      let mappe = app.ordnerListe.first(where: { $0.name == "Bildmaterial" }),
                      let bereich = app.rahmenListe.first(where: { $0.name.hasPrefix("Entw") }),
                      let notiz = app.notizen.first(where: { !$0.zettel }),
                      let liste = app.notizen.first(where: { $0.text.contains("- [ ]") })
                else { return "Demo-Objekte fehlen" }
                if raus.ordnerID != mappe.id { return "Demo: Foto_Schaufenster.jpg liegt nicht in der Mappe Bildmaterial" }
                await z("Karte verschieben") { app.beginneAktion(); app.verschiebe(k.id, x: k.x + 120, y: k.y + 60); app.sichereKarte(k.id) }
                await z("Karte skalieren") { app.beginneAktion(); app.formeKarte(k.id, CGRect(x: k.x, y: k.y, width: k.breite + 40, height: k.hoehe + 30)); app.sichereKarteRahmen(k.id) }
                await z("Karte in eine Mappe ziehen") { app.beginneAktion(); app.verschiebe(rein.id, x: mappe.x + 40, y: mappe.y + 80); app.sichereKarte(rein.id) }
                await z("Karte aus der Mappe ziehen") { app.beginneAktion(); app.verschiebe(raus.id, x: 60, y: 1300); app.sichereKarte(raus.id) }
                await z("Karte: Farbe") { app.setzeKarteFarbhex(k.id, "#2A6F97") }
                await z("Karte: Symbol") { app.setzeKarteSymbol(k.id, "star.fill") }
                await z("Karte: Tags setzen") { app.setzeTags(k2.id, "undo-alpha undo-beta") }
                await z("Karte: Tag hinzufügen") { app.fuegeTag(k2.id, "undo-gamma") }
                await z("Karte: Tag entfernen") { app.entferneTag(k2.id, "kunde") }
                await z("Karte: Kommentar") { app.setzeKartenKommentar(k2.id, "Undo-Kommentar") }
                await z("Link bearbeiten") { app.bearbeiteWeblink(link.id, adresse: "https://undo-test.example/neu", titel: "Neuer Titel", kommentar: "Neuer Kommentar") }
                await z("Mappe verschieben") { app.beginneAktion(); app.verschiebeOrdner(mappe.id, dx: 40, dy: 30); app.sichereOrdner(mappe.id) }
                await z("Mappe skalieren") { app.beginneAktion(); app.formeOrdner(mappe.id, CGRect(x: mappe.x, y: mappe.y, width: mappe.breite + 60, height: mappe.hoehe + 40)); app.sichereOrdner(mappe.id) }
                await z("Mappe: umbenennen") { app.benenneOrdner(mappe.id, "Undo-Mappe") }
                await z("Mappe: Farbe") { app.setzeOrdnerFarbe(mappe.id, (mappe.farbe + 2) % Design.objektFarben.count) }
                await z("Mappe: eigene Farbe") { app.setzeOrdnerFarbhex(mappe.id, "#2A6F97") }
                await z("Mappe: Symbol") { app.setzeOrdnerSymbol(mappe.id, "star.fill") }
                await z("Mappe ein-/ausklappen") { app.klappeOrdner(mappe.id) }
                await z("Bereich: umbenennen") { app.benenneRahmen(bereich.id, "Undo-Bereich") }
                await z("Bereich: Farbe") { app.setzeRahmenFarbe(bereich.id, (bereich.farbe + 1) % Design.objektFarben.count) }
                await z("Bereich verschieben") { app.beginneAktion(); app.verschiebeRahmen(bereich.id, dx: 30, dy: 20); app.sichereRahmen(bereich.id) }
                await z("Bereich skalieren") { app.beginneAktion(); app.skaliereRahmen(bereich.id, breite: bereich.breite + 50, hoehe: bereich.hoehe + 40); app.sichereRahmen(bereich.id) }
                await z("Textfeld: Stil") { app.setzeNotizStil(notiz.id, (notiz.stil + 1) % 4) }
                await z("Textfeld: Symbol") { app.setzeNotizSymbol(notiz.id, "star.fill") }
                await z("Textfeld: eigene Farbe") { app.setzeNotizFarbhex(notiz.id, "#2A6F97") }
                await z("Textfeld: Größe (ohne Aufrufer in der Oberfläche)") { app.setzeNotizGroesse(notiz.id, notiz.groesse + 3) }
                await z("Textfeld: Farbe (ohne Aufrufer in der Oberfläche)") { app.setzeNotizFarbe(notiz.id, (notiz.farbe + 1) % Design.objektFarben.count) }
                await z("Textfeld verschieben") { app.beginneAktion(); app.verschiebeNotiz(notiz.id, x: notiz.x + 50, y: notiz.y + 40); app.sichereNotizRahmen(notiz.id) }
                await z("Checkliste abhaken") { app.toggleNotizCheckliste(liste.id, zeile: 2) }
                return undoMelde(f)
            }
        }

        registriere("Widerrufen/Verbindungen und Löschen: anlegen, beschriften, löschen; Karte, Textfeld, Mappe, Bereich, Mehrfachauswahl löschen – keine hängenden Zeilen") {
            await imUndoLabor {
                let app = kontext.app
                var f: [String] = []
                @MainActor func z(_ name: String, nachlauf: Double = 0, _ aktion: () async -> Void) async { if let m = await undoZyklus(name, nachlauf: nachlauf, aktion) { f.append(m) } }
                guard let a = app.eintraege.first(where: { $0.name == "Konzept_v1.pdf" }),
                      let b = app.eintraege.first(where: { $0.name == "Konzept_v2.pdf" }),
                      let c = app.eintraege.first(where: { $0.name == "Konzept_v3.pdf" }),
                      let mappe = app.ordnerListe.first(where: { $0.name == "Bildmaterial" }),
                      let bereich = app.rahmenListe.first(where: { $0.name.hasPrefix("Entw") }),
                      let notiz = app.notizen.first(where: { !$0.zettel })
                else { return "Demo-Objekte fehlen" }
                @MainActor func verbinde(_ x: Auswahl, _ y: Auswahl) {
                    app.verbindenModus = true
                    app.objektGetippt(x); app.objektGetippt(y)
                    app.verbindungAbbrechen()
                }
                guard let start = await undoRuhe() else { return "Ausgangsstand nicht ruhig" }
                await z("Verbindung anlegen") { verbinde(.karte(a.id), .karte(b.id)) }
                // Vorbereitung für die weiteren Fälle: je eine Verbindung, die der Test am Ende wieder wegnimmt (ein Schritt auf dem Stapel).
                verbinde(.karte(a.id), .karte(b.id))
                guard let vorbereitet = await undoRuhe(nicht: start), let v = vorbereitet.speicher.verbindungen.first(where: { x in !start.speicher.verbindungen.contains { $0.id == x.id } })
                else { return undoMelde(f + ["Vorbereitung: die Verbindung entsteht nicht"]) }
                await z("Verbindung beschriften") { app.setzeVerbindungLabel(v.id, "Undo-Label") }
                await z("Verbindung löschen") { app.loescheVerbindung(v.id) }
                await z("Karte mit Verbindung löschen (Verbindung kommt mit zurück)", nachlauf: 1) { app.entferne(a) }
                verbinde(.karte(c.id), .ordner(mappe.id))
                guard await undoRuhe(nicht: vorbereitet) != nil else { return undoMelde(f + ["Vorbereitung: die zweite Verbindung entsteht nicht"]) }
                await z("Mappe mit Verbindung löschen") { app.loescheOrdner(mappe.id) }
                await z("Karte löschen (Zeiten, Vorschau, Index)", nachlauf: 1) { app.entferne(c) }
                await z("Textfeld löschen") { app.loescheNotiz(notiz.id) }
                await z("Bereich löschen") { app.loescheRahmen(bereich.id) }
                await z("Mehrfachauswahl löschen (Karten, Textfeld, Mappe in einem Schritt)", nachlauf: 1) {
                    app.markierung = [.karte(b.id), .karte(c.id), .notiz(notiz.id), .ordner(mappe.id)]
                    app.entferneMarkierung()
                }
                app.rueckgaengig()   // die zweite Vorbereitung
                _ = await undoRuhe(nicht: nil, lesungen: 3)
                app.rueckgaengig()   // die erste
                return undoMelde(f)   // dass beide weg sind, prüft `imUndoLabor` (Stand = Anfangsstand)
            }
        }

        registriere("Widerrufen/Anordnen: Ausrichten, Verteilen, Raster, als Raster ordnen, in Mappe fassen") {
            await imUndoLabor {
                let app = kontext.app
                var f: [String] = []
                @MainActor func z(_ name: String, _ aktion: () async -> Void) async { if let m = await undoZyklus(name, aktion) { f.append(m) } }
                guard let a = app.eintraege.first(where: { $0.name == "Konzept_v1.pdf" }),
                      let b = app.eintraege.first(where: { $0.name == "Konzept_v3.pdf" }),
                      let c = app.eintraege.first(where: { $0.name == "Plakat_A3.pdf" })
                else { return "Demo-Karten fehlen" }
                @MainActor func markiere(_ ids: [Int]) { app.markierung = Set(ids.map { Auswahl.karte($0) }) }
                await z("Links ausrichten") { markiere([a.id, b.id, c.id]); app.richteAus(.links) }
                await z("Waagerecht verteilen") { markiere([a.id, b.id, c.id]); app.verteile(waagerecht: true) }
                await z("Am Raster einrasten") { markiere([a.id, b.id, c.id]); app.raste() }
                await z("Als Raster ordnen") { markiere([a.id, b.id, c.id]); app.ordneMarkierungAlsRaster() }
                await z("In Mappe fassen") { markiere([a.id, b.id]); app.markierungInMappe() }
                return undoMelde(f)
            }
        }

        registriere("Widerrufen/Bündelung: mehrere Tags auf einmal = ein Schritt; Textfeld-Bearbeitung = ein Schritt, nichts geändert = kein Schritt") {
            await imUndoLabor {
                let app = kontext.app
                var f: [String] = []
                guard let k = app.eintraege.first(where: { $0.name == "Konzept_v1.pdf" }),
                      let n = app.notizen.first(where: { !$0.zettel }),
                      let marke = app.eintraege.first(where: { $0.name == "Konzept_v3.pdf" })
                else { return "Demo-Objekte fehlen" }
                if let m = await undoZyklus("drei Tags in einem Schritt (Eingabefeld „a b c“)", { app.gebuendelt { for t in ["undo-a", "undo-b", "undo-c"] { app.fuegeTag(k.id, t) } } }) { f.append(m) }
                if let m = await undoZyklus("Textfeld-Bearbeitung: drei Eingaben, ein Schritt", {
                    for text in ["\(n.text) a", "\(n.text) ab", "\(n.text) abc"] { app.setzeNotizText(n.id, text) }
                    app.beendeNotizText()
                }) { f.append(m) }
                // Kein leerer Schritt: erst eine Markierung auf dem Stapel (Symbol), dann Text getippt und wieder zurückgenommen.
                guard let vorMarke = await undoRuhe() else { return "Ausgangsstand nicht ruhig" }
                app.setzeKarteSymbol(marke.id, "star.fill")
                guard let mitMarke = await undoRuhe(nicht: vorMarke) else { return "Markierungsschritt ändert nichts" }
                app.setzeNotizText(n.id, n.text + " x"); app.setzeNotizText(n.id, n.text); app.beendeNotizText()
                guard await undoRuhe(ziel: mitMarke) != nil else { return undoMelde(f + ["Text getippt und zurückgenommen ändert den Stand"]) }
                app.rueckgaengig()
                if await undoRuhe(ziel: vorMarke) == nil { f.append("zurückgenommene Texteingabe hinterließ einen leeren Schritt (Widerrufen stellte nicht den Stand vor dem Symbol her): " + undoUnterschied(await undoStand(), vorMarke)) }
                return undoMelde(f)
            }
        }

        registriere("Widerrufen/Leinwandwechsel: kein Widerrufen zwischen Wechsel und Laden (sonst Datenverlust auf der neuen Leinwand), Stapel endet beim Wechsel") {
            await imUndoLabor {
                let app = kontext.app
                guard let a = app.ablage, let k = app.eintraege.first(where: { $0.name == "Konzept_v1.pdf" }), app.boards.contains(where: { $0.id == 2 })
                else { return "Demo-Objekte fehlen" }
                let symbol0 = k.symbol
                let board2 = await a.ladeBoard(2)
                guard let vorher = await undoRuhe() else { return "Ausgangsstand nicht ruhig" }
                var f: [String] = []
                app.setzeKarteSymbol(k.id, "star.fill")
                guard await undoRuhe(nicht: vorher) != nil else { return "Symbol-Schritt ändert nichts" }
                app.wechsleBoard(2)
                app.rueckgaengig()   // im selben Augenblick: Leinwand 2 ist „aktiv“, ihr Inhalt noch nicht geladen
                app.wiederherstellen()
                guard await Entwicklung.warte("Leinwand 2", 8, leise: true, { app.aktivBoard == 2 && app.eintraege.map(\.id).sorted() == board2.eintraege.map(\.id).sorted() }) else {
                    return "Leinwand 2 nicht geladen"
                }
                let nach = await a.ladeBoard(2)
                if nach.eintraege != board2.eintraege || nach.notizen != board2.notizen || nach.ordner != board2.ordner || nach.rahmen != board2.rahmen || nach.verbindungen != board2.verbindungen {
                    f.append("Leinwand 2 wurde durch ein Widerrufen während des Wechsels verändert")
                }
                if app.kannUndo || app.kannRedo { f.append("Stapel nach dem Wechsel nicht leer") }
                app.wechsleBoard(1)
                guard await Entwicklung.warte("Leinwand 1", 8, leise: true, { app.aktivBoard == 1 && app.eintraege.map(\.id).sorted() == vorher.speicher.eintraege.map(\.id).sorted() }) else {
                    return undoMelde(f + ["Leinwand 1 nicht wieder geladen"])
                }
                if app.eintraege.first(where: { $0.id == k.id })?.symbol != "star.fill" { f.append("das Symbol von vor dem Wechsel ist weg (Widerrufen lief trotz Sperre?)") }
                app.setzeKarteSymbol(k.id, symbol0)   // Aufräumen: ein regulärer Schritt zurück
                if await undoRuhe(ziel: vorher) == nil { f.append("Aufräumen: " + undoUnterschied(await undoStand(), vorher)) }
                return undoMelde(f)
            }
        }

        registriere("Widerrufen/Fremdfelder: was die App selbst nachträgt (Vorschau, Lesezeichen, Zustand, Dateipfad) überlebt ein Widerrufen älterer Schritte") {
            await imUndoLabor {
                let app = kontext.app
                guard let a = app.ablage, let k = app.eintraege.first(where: { $0.name == "Konzept_v1.pdf" }), let vorschau0 = k.vorschau,
                      k.name == (k.pfad as NSString).lastPathComponent
                else { return "Demo-Karte mit Vorschau fehlt" }
                var f: [String] = []
                guard let vorher = await undoRuhe() else { return "Ausgangsstand nicht ruhig" }
                app.setzeKarteSymbol(k.id, "star.fill")   // Schritt A: davor kennt der Schnappschuss nur die alten Werte
                guard await undoRuhe(nicht: vorher) != nil else { return "Symbol-Schritt ändert nichts" }
                // Die App trägt nach (wie nach dem Import, der Heilung oder dem Neu-Verknüpfen), ohne dass es ein Schritt ist.
                let (lesezeichen, vorschau, zustand, pfad) = ("VW5kby1UZXN0", "undo-fremd.png", "defekt", k.pfad + "-neu.pdf")
                let name = (pfad as NSString).lastPathComponent
                guard let i = app.eintraege.firstIndex(where: { $0.id == k.id }) else { return "Karte fehlt" }
                app.eintraege[i].lesezeichen = lesezeichen; app.eintraege[i].vorschau = vorschau
                app.eintraege[i].zustand = zustand; app.eintraege[i].pfad = pfad; app.eintraege[i].name = name
                await a.aktualisierePfad(k.id, pfad: pfad)   // setzt auch Name und Zustand „ok“ – darum der Zustand danach
                await a.setzeLesezeichen(k.id, lesezeichen); await a.setzeVorschau(k.id, vorschau); await a.setzeZustand(k.id, zustand)
                guard await undoRuhe() != nil else { return "Nachtrag wird nicht ruhig: " + undoUnterschied(await undoStand(), await undoStand()) }
                app.rueckgaengig()
                guard let danach = await undoRuhe() else { return "nach dem Widerrufen nicht ruhig" }
                for (wo, liste) in [("Speicher", danach.speicher.eintraege), ("Datenbank", danach.datenbank.eintraege)] {
                    guard let x = liste.first(where: { $0.id == k.id }) else { f.append("\(wo): Karte fehlt"); continue }
                    if x.symbol != k.symbol { f.append("\(wo): Symbol nicht widerrufen (\(x.symbol))") }
                    if x.lesezeichen != lesezeichen { f.append("\(wo): Lesezeichen zurückgedreht") }
                    if x.vorschau != vorschau { f.append("\(wo): Vorschau zurückgedreht") }
                    if x.zustand != zustand { f.append("\(wo): Zustand zurückgedreht") }
                    if x.pfad != pfad || x.name != name { f.append("\(wo): Dateipfad/Name zurückgedreht") }
                }
                // Aufräumen: Felder wie vorher, in Speicher und Datenbank.
                if let j = app.eintraege.firstIndex(where: { $0.id == k.id }) {
                    app.eintraege[j].lesezeichen = k.lesezeichen; app.eintraege[j].vorschau = vorschau0
                    app.eintraege[j].zustand = k.zustand; app.eintraege[j].pfad = k.pfad; app.eintraege[j].name = k.name
                }
                await a.aktualisierePfad(k.id, pfad: k.pfad)
                await a.setzeLesezeichen(k.id, k.lesezeichen); await a.setzeVorschau(k.id, vorschau0); await a.setzeZustand(k.id, k.zustand)
                if await undoRuhe(ziel: vorher) == nil { f.append("Aufräumen: " + undoUnterschied(await undoStand(), vorher)) }
                return undoMelde(f)
            }
        }

        registriere("Widerrufen/Abgeleitetes: Volltext folgt Tags und Löschen, Sammlungen zählen nach dem Schritt neu, nichts verwaist") {
            await imUndoLabor {
                let app = kontext.app
                guard let a = app.ablage else { return "keine Bibliothek" }
                let db = kontext.db
                var f: [String] = []
                guard let ohne = app.eintraege.first(where: { $0.tags.isEmpty && !$0.defekt }),
                      let loesch = app.eintraege.first(where: { $0.name == "Konzept_v3.pdf" })
                else { return "Demo-Karten fehlen" }
                @MainActor func volltext(_ id: Int) -> Int { db.lies("SELECT COUNT(*) FROM volltext WHERE rowid=?", [.ganz(id)]) { $0.ganz(0) }.first ?? 0 }
                @MainActor func abwarten(_ was: String, _ bedingung: () async -> Bool) async -> Bool {
                    for _ in 0..<100 { if await bedingung() { return true }; await Entwicklung.pause(0.1) }
                    f.append("Zeit überschritten: \(was)"); return false
                }
                @MainActor func zaehler() async -> [String: Int] {
                    var z: [String: Int] = [:]
                    for v in SammlungVorlagen.alle { z[SammlungsQuelle.vorlage(v.schluessel).id] = await a.sammlungAnzahl(v.abfrage) }
                    return z
                }
                @MainActor func angezeigt(_ soll: [String: Int]) -> Bool { soll.allSatisfy { app.sam.zaehler[$0.key] == $0.value } }
                await app.sam.ladeListe()
                let start = await zaehler()
                let volltext0 = db.lies("SELECT COUNT(*) FROM volltext") { $0.ganz(0) }.first ?? 0
                guard let vorher = await undoRuhe() else { return "Ausgangsstand nicht ruhig" }

                // Tags: Volltext (Suche) und „Ohne Tags“ folgen jedem Schritt; die Seitenleiste zählt nach Widerrufen/Wiederholen neu.
                let ohneTags = SammlungsQuelle.vorlage(SammlungVorlagen.ohneTags.schluessel).id
                app.setzeTags(ohne.id, "zzundowort")
                _ = await abwarten("Tag im Volltext") { await a.suche("zzundowort")?.contains(ohne.id) == true }
                _ = await abwarten("„Ohne Tags“ zählt eine Karte weniger") { await zaehler()[ohneTags] == (start[ohneTags] ?? 0) - 1 }
                app.rueckgaengig()
                _ = await abwarten("Tag nach Widerrufen weg") { await a.suche("zzundowort")?.contains(ohne.id) != true }
                _ = await abwarten("Seitenleiste nach Widerrufen") { angezeigt(await zaehler()) }
                if await zaehler() != start { f.append("Sammlungen zählen nach dem Widerrufen anders als am Anfang") }
                app.wiederherstellen()
                _ = await abwarten("Tag nach Wiederholen im Volltext") { await a.suche("zzundowort")?.contains(ohne.id) == true }
                _ = await abwarten("Seitenleiste nach Wiederholen") { angezeigt(await zaehler()) }
                app.rueckgaengig()
                _ = await abwarten("Tag zuletzt weg") { await a.suche("zzundowort")?.contains(ohne.id) != true }

                // Löschen und Zurückholen: Volltext-Zeile weg und wieder da, Zeiten wiederhergestellt (Sammlungen nach Datum zählen gleich).
                let zeilen0 = volltext(loesch.id)
                app.entferne(loesch)
                _ = await abwarten("Volltext der gelöschten Karte weg") { volltext(loesch.id) == 0 }
                app.rueckgaengig()
                _ = await abwarten("Volltext der zurückgeholten Karte") { volltext(loesch.id) == zeilen0 }
                _ = await abwarten("Seitenleiste nach Zurückholen") { angezeigt(await zaehler()) }
                if await zaehler() != start { f.append("Sammlungen zählen nach Löschen und Zurückholen anders: \(await zaehler()) statt \(start)") }
                let volltext1 = db.lies("SELECT COUNT(*) FROM volltext") { $0.ganz(0) }.first ?? 0
                if volltext1 != volltext0 { f.append("Volltext hat \(volltext1) statt \(volltext0) Zeilen") }
                if await undoRuhe(ziel: vorher) == nil { f.append("Stand nicht wie am Anfang: " + undoUnterschied(await undoStand(), vorher)) }
                return undoMelde(f)
            }
        }

        registriere("Widerrufen/Bedeutungsvektoren: folgen Tags, Kommentar und Löschen auch nach Widerrufen und Wiederholen (flüchtige Suite, Standard bleibt AUS)") {
            await imUndoLabor {
                guard let modell = await semantikEinbettung.modell() else { return ueberspringe("kein Sprachmodell") }
                let app = kontext.app
                guard let a = app.ablage, let k = app.eintraege.first(where: { $0.name == "Konzept_v2.pdf" }) else { return "Demo-Karte fehlt" }
                let original = app.semantik
                return await basisTestordner("undo-vektor") { ordner in
                    await semantikMitEinstellungen(an: true, in: ordner) { einstellungen in
                        let dienst = Bedeutungssuche(ablage: a, einbettung: semantikEinbettung, einstellungen: einstellungen)
                        app.semantik = dienst
                        var f: [String] = []
                        @MainActor func aktuell() async -> Bool { await a.semantikKarte(k.id).map { Semantik.pruefe($0, modell: modell.kennung).bedarf == .aktuell } ?? false }
                        @MainActor func abwarten(_ was: String, _ bedingung: () async -> Bool) async -> Bool {
                            for _ in 0..<150 { if await bedingung() { return true }; await Entwicklung.pause(0.1) }
                            f.append("Vektor veraltet: \(was)"); return false
                        }
                        /// Erst warten, bis die Datenbank den Zielstand hat, DANN den Vektor prüfen (vorher passt er noch zum alten Text).
                        @MainActor func folgt(_ was: String, tags: String? = nil, kommentar: String? = nil) async {
                            _ = await abwarten(was + " (Datenbank)") {
                                guard let z = await a.semantikKarte(k.id) else { return false }
                                return (tags.map { z.tags == $0 } ?? true) && (kommentar.map { z.kommentar == $0 } ?? true)
                            }
                            _ = await abwarten(was) { await aktuell() }
                        }
                        await dienst.aktualisiere(karte: k.id)
                        guard await aktuell() else { app.semantik = original; await dienst.loescheAlles(); return ueberspringe("Karte \(k.name) lässt sich nicht einbetten") }
                        let (tags0, komm0) = (k.tags, k.kommentar)
                        app.setzeTags(k.id, "zzvektor zzwort"); await folgt("Tags gesetzt", tags: "zzvektor zzwort")
                        app.rueckgaengig(); await folgt("Tags widerrufen", tags: tags0)
                        app.wiederherstellen(); await folgt("Tags wiederholt", tags: "zzvektor zzwort")
                        app.rueckgaengig(); await folgt("Tags zuletzt widerrufen", tags: tags0)
                        app.setzeKartenKommentar(k.id, "zzvektorkommentar"); await folgt("Kommentar gesetzt", kommentar: "zzvektorkommentar")
                        app.rueckgaengig(); await folgt("Kommentar widerrufen", kommentar: komm0)
                        app.wiederherstellen(); await folgt("Kommentar wiederholt", kommentar: "zzvektorkommentar")
                        app.rueckgaengig(); await folgt("Kommentar zuletzt widerrufen", kommentar: komm0)
                        // Löschen: der Vektor geht mit der Karte (ON DELETE CASCADE), das Zurückholen berechnet ihn neu.
                        app.entferne(k)
                        _ = await abwarten("Vektor der gelöschten Karte weg") { await a.semantikVorhandene([k.id]).isEmpty }
                        app.rueckgaengig()
                        _ = await abwarten("Vektor der zurückgeholten Karte") { await aktuell() }
                        let waise = kontext.db.lies("SELECT COUNT(*) FROM vektor WHERE eintrag_id NOT IN (SELECT id FROM eintrag)") { $0.ganz(0) }.first ?? 0
                        if waise > 0 { f.append("\(waise) Vektoren ohne Karte") }
                        app.semantik = original
                        await dienst.stoppeSemantikPflege()
                        await dienst.loescheAlles()
                        return f.isEmpty ? nil : f.joined(separator: "; ")
                    }
                }
            }
        }
    }
}
#endif
