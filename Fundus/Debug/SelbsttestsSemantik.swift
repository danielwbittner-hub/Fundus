#if DEBUG
import Foundation
import Accelerate

/// Selbsttests des Pakets „Bedeutungssuche“ (Logik-Strang Z, Paket 3); angemeldet in `gruppenLogikZ()`. Messungen, Leistung und
/// Migration: SelbsttestsSemantikMessung.swift. Das Opt-in wird nie dauerhaft eingeschaltet: Die Tests benutzen flüchtige
/// UserDefaults-Suiten und eigene Bibliotheken in `basisTestordner`. Tests, die das Sprachmodell brauchen, melden „übersprungen“,
/// wenn dieser Mac keines hat.
extension Selbsttests {
    /// Das Modell teilen sich alle Tests wie die App: genau eine Instanz (gleichzeitiger Zugriff mehrerer Instanzen ist ungeprüft).
    static let semantikEinbettung = SemantikEinbettung.geteilt   // wie in der App: eine Instanz, die alle Tests teilen

    /// Wie `registriere`, meldet aber die Dauer des Tests (das Gesamtbudget der Selbsttests ist begrenzt: `--lebensdauer`, Standard 180 s).
    /// `beideModi`: der Test läuft zusätzlich im DELETE-Modus (`registriereBeideModi`, nur für Tests mit Bibliothek über `testAblage`).
    static func semantikRegistriere(_ name: String, beideModi: Bool = false, _ lauf: @escaping () async -> String?) {
        let gemessen: () async -> String? = {
            let start = DispatchTime.now().uptimeNanoseconds
            let ergebnis = await lauf()
            semantikMessung(String(format: "Dauer %.1f s – %@", semantikMs(start) / 1000, String(name.prefix(48))))
            return ergebnis
        }
        if beideModi { registriereBeideModi(name, gemessen) } else { registriere(name, gemessen) }
    }

    static func gruppeSemantik() {
        semantikRegistriere("Semantik/Rechnen: Float↔Data, Kosinus roh und zentriert, Top-k, RRF, Texte, Hash, Entscheidung, FTS-ODER, Drosselung") {
            semantikRechenpruefung()
        }
        semantikRegistriere("Semantik/Einbettung: deterministisch, L2-normiert, leere Texte → nil, 1-MB-Text, gleichzeitige Aufrufe über den Actor") {
            guard let m = await semantikEinbettung.modell() else { return ueberspringe("kein Sprachmodell") }
            return await semantikEinbettungPruefung(semantikEinbettung, m)
        }
        semantikRegistriere("Semantik/Speicher: Tabelle erst bei Gebrauch, BLOB, Kaskade, fehlende Karte, Abgleich (fehlt, veraltet, anderes Modell, Undo), Seiten", beideModi: true) {
            await semantikBibliothek("speicher") { a, _, ids, sicht in await semantikSpeicherPruefung(a, ids, sicht) }
        }
        semantikRegistriere("Semantik/Aus (Standard): kein Modell geladen, keine Tabelle, jede Funktion ohne Wirkung, Volltextsuche unverändert") {
            await semantikBibliothek("aus", an: nil, einbettung: SemantikEinbettung()) { a, d, ids, sicht in await semantikAusPruefung(a, d, ids, sicht) }
        }
        semantikRegistriere("Semantik/Rückfall: ohne Modell (Hebräisch) tut jede Funktion nichts, Volltextsuche unverändert") {
            let ohne = SemantikEinbettung(sprache: .hebrew)
            if await ohne.modell() != nil { return ueberspringe("dieser Mac hat ein Hebräisch-Modell") }
            return await semantikBibliothek("rueckfall", an: true, einbettung: ohne) { a, d, ids, sicht in await semantikRueckfallPruefung(a, d, ids, sicht) }
        }
        semantikRegistriere("Semantik/Pflege: Abgleich, Einbettung, Zähler, Fortschritt, Müllkarten ohne Vektor, zweiter Lauf ohne Arbeit, Volltextsuche unverändert", beideModi: true) {
            guard let m = await semantikEinbettung.modell() else { return ueberspringe("kein Sprachmodell") }
            return await semantikBibliothek("pflege", an: true, muell: true) { a, d, ids, sicht in await semantikPflegePruefung(a, d, ids, sicht, m) }
        }
        semantikRegistriere("Semantik/Pflege: Drosselung (Mindestdauer), Abbruch, Fortsetzung ohne Doppelarbeit, Ausschalten beendet und entlädt") {
            guard let m = await semantikEinbettung.modell() else { return ueberspringe("kein Sprachmodell") }
            return await semantikBibliothek("drossel", an: true) { a, d, ids, sicht in await semantikDrosselPruefung(a, d, ids, sicht, m) }
        }
        semantikRegistriere("Semantik/Suche: Hybrid = Handrechnung (RRF), Rang statt Prozent, Limit, ausser, gelöschte Karten, Cache", beideModi: true) {
            guard let m = await semantikEinbettung.modell() else { return ueberspringe("kein Sprachmodell") }
            return await semantikBibliothek("suche", an: true) { a, d, ids, sicht in await semantikSuchePruefung(a, d, ids, sicht, m) }
        }
        semantikRegistriere("Semantik/Index: Suchen während der Pflege lesen die Matrix höchstens einmal je Frist neu, nach dem Ende der Pflege ist sie vollständig, Eingriffe des Nutzers gelten sofort") {
            guard await semantikEinbettung.modell() != nil else { return ueberspringe("kein Sprachmodell") }
            return await semantikBibliothek("indexfrist", an: true) { a, d, ids, _ in await semantikIndexFristPruefung(a, d, ids) }
        }
        semantikRegistriere("Semantik/Selbstheilung: Kommentar bit-genau, später Text, Duplikat, Undo der Löschung, Modellwechsel, alles löschen, neu aufbauen", beideModi: true) {
            guard let m = await semantikEinbettung.modell() else { return ueberspringe("kein Sprachmodell") }
            return await semantikBibliothek("heilung", an: true, muell: true) { a, d, ids, sicht in await semantikHeilungPruefung(a, d, ids, sicht, m) }
        }
    }

    // MARK: Bausteine

    /// Frische Bibliothek mit den 28 erfundenen Karten (`muell`: dazu 5 Karten ohne verwertbaren Text) und einer Bedeutungssuche mit
    /// flüchtigen Einstellungen (`an`: nil = Schalter nie gesetzt = Standard). Die Pflege wird danach beendet.
    static func semantikBibliothek(_ name: String, an: Bool? = true, muell: Bool = false, einbettung: SemantikEinbettung? = nil,
                                   _ arbeit: (_ a: Ablage, _ d: Bedeutungssuche, _ ids: [String: Int], _ sicht: Datenbank) async -> String?) async -> String? {
        await basisTestordner("sem-" + name) { ordner in
            let url = ordner.appendingPathComponent("Fundus.db")
            guard let a = try? testAblage(url), let sicht = try? Datenbank(pfad: url.path) else { return "Testbibliothek nicht angelegt" }
            var ids: [String: Int] = [:]
            for k in SemantikTestdaten.karten { ids[k.kennung] = await a.semantikTestKarte(name: k.name, tags: k.tags, kommentar: k.kommentar, text: k.text) }
            if muell {
                for (j, n) in semantikMuellNamen.enumerated() { ids["M\(j)"] = await a.semantikTestKarte(name: n, endung: (n as NSString).pathExtension, text: "") }
            }
            return await semantikMitEinstellungen(an: an, in: ordner) { einstellungen in
                let dienst = Bedeutungssuche(ablage: a, einbettung: einbettung ?? semantikEinbettung, einstellungen: einstellungen)
                let meldung = await arbeit(a, dienst, ids, sicht)
                await dienst.stoppeSemantikPflege()
                return meldung
            }
        }
    }

    /// Flüchtige UserDefaults-Suite (`an`: nil = Schalter nie gesetzt = Standard); danach entfernt. Nie `.standard`. Der Name ist ein
    /// absoluter Pfad im Testordner: Die Plist-Datei verschwindet mit dem Ordner (eine Suite mit bloßem Namen ließe in
    /// ~/Library/Preferences je Aufruf eine leere Datei zurück, auch nach `removePersistentDomain`).
    static func semantikMitEinstellungen(an: Bool?, in ordner: URL, _ arbeit: (UserDefaults) async -> String?) async -> String? {
        let suite = ordner.appendingPathComponent("einstellungen").path
        guard let einstellungen = UserDefaults(suiteName: suite) else { return "Einstellungen nicht angelegt" }
        defer { einstellungen.removePersistentDomain(forName: suite) }
        if let an { einstellungen.set(an, forKey: Bedeutungssuche.schluesselAktiv) }
        return await arbeit(einstellungen)
    }

    static let semantikMuellNamen = ["IMG_0231.jpg", "DSC00123.jpg", "Screenshot 2024-05-12 um 10.31.22.png", "scan0012.pdf", "Unbenannt 3.docx"]

    /// Alle Karten wie die Pflege prüfen, aber ohne etwas zu schreiben: Karten-IDs je Bedarf. Absichtlich krumme Seitengröße.
    static func semantikAbgleich(_ a: Ablage, modell: String) async -> [Semantik.Bedarf: [Int]] {
        var r: [Semantik.Bedarf: [Int]] = [:], ab = 0
        while true {
            let seite = await a.semantikSeite(ab: ab, seite: 7)
            guard let letzte = seite.last else { return r }
            ab = letzte.id
            for z in seite { r[Semantik.pruefe(z, modell: modell).bedarf, default: []].append(z.id) }
        }
    }

    /// Schreibt Zufallsvektoren mit richtigem Hash für alle Karten, die einen brauchen (ersetzt das Modell in Tests ohne Modell).
    static func semantikFuelleMitZufall(_ a: Ablage, modell: String, dim: Int) async {
        var ab = 0
        while true {
            let seite = await a.semantikSeite(ab: ab, seite: 50)
            guard let letzte = seite.last else { return }
            ab = letzte.id
            for z in seite {
                let p = Semantik.pruefe(z, modell: modell)
                if p.bedarf == .neu { await a.semantikSetzeVektor(z.id, modell: modell, vektor: semantikZufallsvektor(dim), quellhash: p.hash) }
            }
        }
    }

    static func semantikZufallsvektor(_ dim: Int) -> [Float] {
        Semantik.normiert((0..<dim).map { _ in Double.random(in: -1...1) }) ?? []
    }

    static func semantikTabelleDa(_ sicht: Datenbank) -> Bool {
        !sicht.lies("SELECT 1 FROM sqlite_master WHERE type='table' AND name='vektor'") { $0.ganz(0) }.isEmpty
    }

    /// Gespeicherter Vektor einer Karte, wie die Datenbank ihn hält.
    static func semantikGespeichert(_ sicht: Datenbank, _ id: Int, dim: Int) -> [Float]? {
        sicht.lies("SELECT daten FROM vektor WHERE eintrag_id=?", [.ganz(id)]) { $0.daten(0) }.first.flatMap { Semantik.vektor($0, dim: dim) }
    }

    /// Treffer der gewöhnlichen Suche für ein paar Wörter – muss vor und nach jeder Arbeit der Bedeutungssuche gleich sein.
    static func semantikVolltextStand(_ a: Ablage) async -> [String] {
        var r: [String] = []
        for q in ["Angebot", "Sommerfest Buffet", "Rechnung Schreiner", "Wärme", "zzzunbekannt"] {
            r.append(q + "=" + ((await a.suche(q)) ?? []).sorted().map(String.init).joined(separator: ","))
            r.append(q + "#" + (await a.globalSuche(q)).map { String($0.id) }.sorted().joined(separator: ","))
        }
        return r
    }

    static func semantikMs(_ von: UInt64) -> Double { Double(DispatchTime.now().uptimeNanoseconds - von) / 1e6 }

    /// Meldet Messwerte im Log des Selbsttests (Zeilen mit „SELBSTTEST“ gibt dev-run.sh aus).
    static func semantikMessung(_ text: String) {
        FileHandle.standardError.write(Data(("SELBSTTEST Messung Semantik: " + text + "\n").utf8))
    }

    // MARK: Reine Funktionen

    private static func semantikRechenpruefung() -> String? {
        // 1) Float ↔ Data, auch bei versetztem Ausschnitt; falsche Länge → nil
        let v: [Float] = (0..<8).map { Float($0) * 0.25 - 1 }
        guard Semantik.vektor(Semantik.daten(v), dim: 8) == v else { return "Float↔Data: Rundlauf" }
        guard Semantik.vektor((Data([0xFF]) + Semantik.daten(v)).dropFirst(), dim: 8) == v else { return "Float↔Data: versetzter Ausschnitt" }
        guard Semantik.vektor(Semantik.daten(v), dim: 7) == nil, Semantik.vektor(Semantik.daten(v), dim: 0) == nil else { return "Float↔Data: falsche Länge muss nil liefern" }
        // 2) Kosinus roh und zentriert gegen eine naive Rechnung in Double
        let n = 200, dim = 32
        func zufall() -> [Float] { Semantik.normiert((0..<dim).map { _ in Double.random(in: -1...1) + 0.3 })! }   // +0,3: gemeinsamer Anteil wie bei echten Vektoren
        let zeilen = (0..<n).map { _ in zufall() }, q = zufall()
        let matrix = zeilen.flatMap { $0 }
        let mu = Semantik.mittel(matrix: matrix, dim: dim)
        func naiv(_ a: [Float], _ b: [Float], _ m: [Float]?) -> Float {
            var x = a.map { Double($0) }, y = b.map { Double($0) }
            if let m { for i in 0..<dim { x[i] -= Double(m[i]); y[i] -= Double(m[i]) } }
            var xy = 0.0, xx = 0.0, yy = 0.0
            for i in 0..<dim { xy += x[i] * y[i]; xx += x[i] * x[i]; yy += y[i] * y[i] }
            return Float(xy / (xx.squareRoot() * yy.squareRoot()))
        }
        for zentriert in [false, true] {
            let s = Semantik.aehnlichkeiten(matrix: matrix, dim: dim, anfrage: q, mittel: zentriert ? mu : nil)
            for i in 0..<n where abs(s[i] - naiv(zeilen[i], q, zentriert ? mu : nil)) > 1e-4 { return "Kosinus \(zentriert ? "zentriert" : "roh"): Zeile \(i) weicht ab" }
        }
        guard Semantik.mittel(matrix: [1, 2, 3, 4], dim: 2) == [2, 3] else { return "Schwerpunkt" }
        let index = SemantikIndex(ids: zeilen.indices.map { $0 + 100 }, matrix: matrix, dim: dim)
        guard index.beste(q, k: 5).map({ $0.id }) == Semantik.beste(Semantik.aehnlichkeiten(matrix: matrix, dim: dim, anfrage: q, mittel: mu), k: 5).map({ $0.index + 100 }),
              index.beste([1, 0], k: 5).isEmpty, SemantikIndex.leer.beste(q, k: 5).isEmpty else { return "SemantikIndex.beste" }
        // 2b) Kein NaN: ein Index mit einer Karte und einer mit lauter gleichen Vektoren (Radikand durch Rundung leicht negativ), beschädigte Bytes
        for (titel, dichte) in [("eine Karte", 1), ("fünf gleiche Karten", 5)] {
            let matrix1 = (0..<dichte).flatMap { _ in zeilen[0] }
            for z in [false, true] {
                let w = Semantik.aehnlichkeiten(matrix: matrix1, dim: dim, anfrage: q, mittel: z ? Semantik.mittel(matrix: matrix1, dim: dim) : nil)
                if w.contains(where: { !$0.isFinite }) { return "Kosinus \(z ? "zentriert" : "roh") bei \(titel): NaN/unendlich \(w)" }
            }
        }
        var kaputt = v; kaputt[3] = .nan
        guard Semantik.vektor(Semantik.daten(kaputt), dim: 8) == nil else { return "NaN-Vektor muss nil liefern" }
        kaputt[3] = .infinity
        guard Semantik.vektor(Semantik.daten(kaputt), dim: 8) == nil else { return "unendlicher Vektor muss nil liefern" }
        // 3) Top-k gegen vollständige Sortierung
        let werte = (0..<500).map { _ in Float.random(in: -1...1) }
        let soll = werte.enumerated().sorted { $0.element > $1.element }.prefix(7).map { $0.offset }
        guard Semantik.beste(werte, k: 7).map({ $0.index }) == soll else { return "Top-k weicht von sorted() ab" }
        guard Semantik.beste([0.5], k: 7).count == 1, Semantik.beste([], k: 7).isEmpty else { return "Top-k: kleine Eingaben" }
        // 4) RRF von Hand: 1: 1/61+1/62, 3: 1/63+1/61, 2: 1/62, 4: 1/63
        guard Semantik.rrf([[1, 2, 3], [3, 1, 4]]) == [1, 3, 2, 4] else { return "RRF-Reihenfolge" }
        guard Semantik.rrf([[5], [3]]) == [3, 5], Semantik.rrf([]).isEmpty else { return "RRF: gleiche Werte nach ID, leere Eingabe" }
        // 5) Einbettungstexte: Tag-Zeile nicht doppelt, Leerraum zusammengefasst, nur die echte Endung weg
        let t = Semantik.einbettungsTexte(name: "Angebot Modehaus.pdf", endung: "pdf", tags: "Angebot Kunde", kommentar: "", inhalt: "Angebot Kunde\nSehr geehrte  Frau\n\nLindner")
        guard t.kopf == "Angebot Modehaus. Angebot Kunde", t.voll == "Angebot Modehaus. Angebot Kunde. Sehr geehrte Frau Lindner" else { return "Einbettungstexte: „\(t.kopf)“ / „\(t.voll)“" }
        let leer = Semantik.einbettungsTexte(name: "Notiz.txt", endung: "txt", tags: "", kommentar: "", inhalt: "")
        guard leer.kopf == "Notiz", leer.voll == "Notiz" else { return "Einbettungstexte ohne Inhalt: „\(leer.voll)“" }
        for (name, endung, soll) in [("Version 2.0 final", "", "Version 2.0 final"), ("Version 2.0 final.pdf", "pdf", "Version 2.0 final"), ("dwbkd.de", "", "dwbkd.de"),
                                     ("Plan.PDF", "pdf", "Plan"), (".pdf", "pdf", ".pdf"), ("Bericht.pdf", "docx", "Bericht.pdf")] {
            guard Semantik.ohneEndung(name, endung) == soll else { return "ohneEndung(„\(name)“, „\(endung)“) = „\(Semantik.ohneEndung(name, endung))“ statt „\(soll)“" }
        }
        let riesig = Semantik.einbettungsTexte(name: String(repeating: "N", count: 500), endung: "", tags: String(repeating: "T", count: 500),
                                               kommentar: String(repeating: "K", count: 500), inhalt: String(repeating: "wort ", count: 5000))
        guard riesig.voll.count <= 3 * Semantik.feldGrenze + 6 + Semantik.textBudget else { return "Einbettungstexte: Budget überschritten (\(riesig.voll.count))" }
        for (muell, endung) in [("IMG_0231.jpg", "jpg"), ("Screenshot 2024-05-12 um 10.31.22.png", "png"), ("Unbenannt 3.docx", "docx"), ("20240312_153012.jpg", "jpg")] {
            guard !Semantik.einbettbar(Semantik.einbettungsTexte(name: muell, endung: endung, tags: "", kommentar: "", inhalt: "")) else { return "einbettbar: \(muell) darf keinen Vektor bekommen" }
        }
        guard Semantik.einbettbar(t), Semantik.einbettbar(Semantik.einbettungsTexte(name: "IMG_0231.jpg", endung: "jpg", tags: "Rechnung Schreiner", kommentar: "Tischlerei Weber", inhalt: "")) else { return "einbettbar: echte Karten" }
        // 6) Hash und Mittel
        guard Semantik.quellHash("abc") == "ba7816bf8f01cfea" else { return "quellHash ist nicht SHA-256" }
        guard let m = Semantik.mittelNormiert([[1, 0], [0, 1]]), abs(m[0] - 0.70710677) < 1e-6, abs(m[1] - 0.70710677) < 1e-6, Semantik.mittelNormiert([]) == nil,
              Semantik.normiert([0, 0]) == nil else { return "mittelNormiert/normiert" }
        // 7) Entscheidung je Karte
        let roh = Semantik.Kartenzeile(id: 1, name: "Angebot Modehaus.pdf", endung: "pdf", tags: "Angebot Kunde", kommentar: "", inhalt: "Angebot Kunde\nSehr geehrte Frau Lindner, vielen Dank", modell: nil, quellhash: nil)
        let p = Semantik.pruefe(roh, modell: "M1")
        guard p.bedarf == .neu, p.hash == Semantik.quellHash(p.texte.voll) else { return "pruefe: Karte ohne Vektor" }
        func mit(_ modell: String?, _ hash: String?) -> Semantik.Kartenzeile {
            Semantik.Kartenzeile(id: 1, name: roh.name, endung: "pdf", tags: roh.tags, kommentar: roh.kommentar, inhalt: roh.inhalt, modell: modell, quellhash: hash)
        }
        guard Semantik.pruefe(mit("M1", p.hash), modell: "M1").bedarf == .aktuell, Semantik.pruefe(mit("M1", p.hash), modell: "M2").bedarf == .neu,
              Semantik.pruefe(mit("M1", "x"), modell: "M1").bedarf == .neu else { return "pruefe: aktuell, anderes Modell, anderer Hash" }
        let muell = Semantik.Kartenzeile(id: 2, name: "IMG_0231.jpg", endung: "jpg", tags: "", kommentar: "", inhalt: "", modell: nil, quellhash: nil)
        let alt = Semantik.Kartenzeile(id: 2, name: "IMG_0231.jpg", endung: "jpg", tags: "", kommentar: "", inhalt: "", modell: "M1", quellhash: "x")
        guard Semantik.pruefe(muell, modell: "M1").bedarf == .keiner, Semantik.pruefe(alt, modell: "M1").bedarf == .entfernen else { return "pruefe: Karte ohne Text" }
        // 8) FTS-ODER-Anfrage: Kurz- und Stoppwörter weg, höchstens 6 Begriffe (die längsten), kein Einschleusen von Operatoren
        guard Semantik.ftsOder("Preisangebot für das Kleidergeschäft") == "\"Preisangebot\"* OR \"Kleidergeschäft\"*", Semantik.ftsOder("für das") == nil else { return "ftsOder" }
        guard Semantik.ftsOder((1...40).map { "wort\($0)" }.joined(separator: " "))?.components(separatedBy: " OR ").count == Semantik.maxOderBegriffe else { return "ftsOder: höchstens \(Semantik.maxOderBegriffe) Begriffe" }
        guard Semantik.ftsOder("aaa bbbb ccccc dddddd eeeeeee ffffffff gggggggg hhh") == "\"bbbb\"* OR \"ccccc\"* OR \"dddddd\"* OR \"eeeeeee\"* OR \"ffffffff\"* OR \"gggggggg\"*" else { return "ftsOder: die längsten Begriffe bleiben, in der Reihenfolge der Anfrage" }
        guard Semantik.ftsOder("\"; DROP TABLE x; -- NEAR(a b)") == "\"DROP\"* OR \"TABLE\"* OR \"NEAR\"*" else { return "ftsOder: Sonderzeichen: \(Semantik.ftsOder("\"; DROP TABLE x; -- NEAR(a b)") ?? "nil")" }
        // 9) Drosselung: ×4 im Energiesparmodus, ×8 ab „serious“, beides multipliziert sich
        let faelle: [(Bool, ProcessInfo.ThermalState, Int)] = [(false, .nominal, 1), (false, .fair, 1), (true, .nominal, 4), (true, .fair, 4), (false, .serious, 8), (false, .critical, 8), (true, .serious, 32)]
        for (spar, thermisch, erwartet) in faelle where Semantik.pausenFaktor(energiesparmodus: spar, thermisch: thermisch) != erwartet { return "pausenFaktor(\(spar), \(thermisch.rawValue)) ≠ \(erwartet)" }
        return nil
    }

    // MARK: Einbettung

    private static func semantikEinbettungPruefung(_ emb: SemantikEinbettung, _ m: SemantikModell) async -> String? {
        var f: [String] = []
        if !m.kennung.hasPrefix("nlctx-") || !m.kennung.hasSuffix("-d\(m.dim)-k\(Semantik.rezept)") || m.dim <= 0 { f.append("Modellkennung „\(m.kennung)“") }
        let v1 = await emb.vektor("Angebot Modehaus Lindner"), v2 = await emb.vektor("Angebot Modehaus Lindner")
        if v1 == nil || v1 != v2 { f.append("Vektor nicht deterministisch") }
        if let v = v1 {
            var q: Float = 0
            vDSP_svesq(v, 1, &q, vDSP_Length(v.count))
            if abs(q - 1) > 1e-4 || v.count != m.dim { f.append("Norm \(q), Dimension \(v.count) statt \(m.dim)") }
        }
        for leer in ["", "   ", "\n\t "] {
            let r = await emb.vektor(leer)
            if r != nil { f.append("leerer Text \(leer.debugDescription) lieferte einen Vektor") }
        }
        let leereKarte = await emb.kartenVektor(Semantik.Texte(kopf: "", voll: ""))
        if leereKarte != nil { f.append("leere Karte lieferte einen Vektor") }
        let kopf = Semantik.Texte(kopf: "Angebot Modehaus", voll: "Angebot Modehaus. Neugestaltung des Auftritts")
        let teile = [await emb.vektor(kopf.kopf), await emb.vektor(kopf.voll)].compactMap { $0 }
        let karte = await emb.kartenVektor(kopf)
        if teile.count != 2 || karte != Semantik.mittelNormiert(teile) { f.append("Kartenvektor ist nicht das normierte Mittel aus Kopf und Gesamttext") }
        let start = DispatchTime.now().uptimeNanoseconds
        let riesig = await emb.vektor(String(repeating: "Angebot für das Modehaus. ", count: 40_000))   // ≈ 1 MB
        let dauer = semantikMs(start)
        if riesig == nil || dauer > 2000 { f.append("1-MB-Text: Vektor \(riesig == nil ? "fehlt" : "da") nach \(Int(dauer)) ms") }
        // Der Actor serialisiert gleichzeitige Aufrufe (ohne ihn stürzte die gemeinsame Instanz ab).
        let texte = (0..<30).map { "Probe \($0): Protokoll der Sitzung \($0 % 7) des Gemeinderats" }
        let parallel = await withTaskGroup(of: (Int, [Float]?).self) { gruppe -> [[Float]?] in
            for (i, t) in texte.enumerated() { gruppe.addTask { (i, await emb.vektor(t)) } }
            var r = [[Float]?](repeating: nil, count: texte.count)
            for await (i, v) in gruppe { r[i] = v }
            return r
        }
        var gleich = 0
        for (i, t) in texte.enumerated() {
            let einzeln = await emb.vektor(t)
            if einzeln != nil && einzeln == parallel[i] { gleich += 1 }
        }
        if gleich != texte.count { f.append("gleichzeitige Aufrufe: nur \(gleich) von \(texte.count) gleich der Einzelabfrage") }
        return f.isEmpty ? nil : f.joined(separator: "; ")
    }

    // MARK: Speicher (Zufallsvektoren, kein Modell nötig)

    private static func semantikSpeicherPruefung(_ a: Ablage, _ ids: [String: Int], _ sicht: Datenbank) async -> String? {
        var f: [String] = []
        let modell = "nlctx-test-r1-d512-k1", dim = 512, n = ids.count
        // Lesen ohne Tabelle: nichts, und die Tabelle entsteht dabei nicht
        let ohneTabelle = (await a.semantikAnzahl(), await a.semantikAnzahl(modell: modell), await a.semantikLadeSeite(modell: modell, ab: 0, seite: 10).count,
                           await a.semantikVorhandene([ids["D01"]!, 9999]), await a.semantikLoescheSeite(10), await a.semantikIndizierteKarten(),
                           await a.semantikRanglisteOder("Angebot Kunde").isEmpty)
        if ohneTabelle.0 != 0 || ohneTabelle.1 != 0 || ohneTabelle.2 != 0 || ohneTabelle.3 != [ids["D01"]!] || ohneTabelle.4 != 0 || ohneTabelle.5 != n || ohneTabelle.6 {
            f.append("Lesen ohne Tabelle: \(ohneTabelle)")
        }
        if semantikTabelleDa(sicht) { f.append("Tabelle entstand schon beim Lesen") }
        // Der Abgleich legt sie an; alle Karten brauchen einen Vektor
        var stand = await semantikAbgleich(a, modell: modell)
        if !semantikTabelleDa(sicht) { f.append("Tabelle nach dem Abgleich nicht da") }
        if (stand[.neu] ?? []).count != n { f.append("Start: \((stand[.neu] ?? []).count) von \(n) Karten ohne Vektor erkannt") }
        await semantikFuelleMitZufall(a, modell: modell, dim: dim)
        stand = await semantikAbgleich(a, modell: modell)
        if (stand[.aktuell] ?? []).count != n || stand[.neu] != nil { f.append("danach nicht alles aktuell: \(stand.mapValues { $0.count })") }
        let (zeilen, eigene, fremde) = (await a.semantikAnzahl(), await a.semantikAnzahl(modell: modell), await a.semantikAnzahl(modell: "anderes"))
        if zeilen != n || eigene != n || fremde != 0 { f.append("Vektorzeilen insgesamt/eigenes Modell/anderes: \(zeilen)/\(eigene)/\(fremde)") }
        // BLOB-Rundlauf über SQL: Länge, Typ, Bit für Bit
        let id1 = ids["D01"]!, v = semantikZufallsvektor(dim)
        await a.semantikSetzeVektor(id1, modell: modell, vektor: v, quellhash: "h1")
        let roh = sicht.lies("SELECT typeof(daten), length(daten), dim, modell, quellhash FROM vektor WHERE eintrag_id=?", [.ganz(id1)]) { ($0.text(0), $0.ganz(1), $0.ganz(2), $0.text(3), $0.text(4)) }.first
        if roh?.0 != "blob" || roh?.1 != dim * 4 || roh?.2 != dim || roh?.3 != modell || roh?.4 != "h1" { f.append("Zeile in der Datenbank: \(String(describing: roh))") }
        if semantikGespeichert(sicht, id1, dim: dim) != v { f.append("Vektor nach dem Rundlauf nicht bit-gleich") }
        stand = await semantikAbgleich(a, modell: modell)
        if stand[.neu] != [id1] { f.append("anderer Hash → genau diese Karte veraltet, war: \(stand[.neu] ?? [])") }
        await semantikFuelleMitZufall(a, modell: modell, dim: dim)
        // Kommentar geändert → genau diese Karte; anderes Modell → alle
        let id5 = ids["D05"]!
        await a.setzeKommentar(id5, "neuer Kommentar")
        stand = await semantikAbgleich(a, modell: modell)
        if stand[.neu] != [id5] || (stand[.aktuell] ?? []).count != n - 1 { f.append("Kommentar geändert: \(stand.mapValues { $0 })") }
        await semantikFuelleMitZufall(a, modell: modell, dim: dim)
        if (await semantikAbgleich(a, modell: "nlctx-anderes-r2-d768"))[.neu]?.count != n { f.append("anderes Modell → nicht alle veraltet") }
        // Schreiben für eine fehlende Karte tut nichts (kein Fremdschlüsselfehler)
        await a.semantikSetzeVektor(9999, modell: "x", vektor: [1, 0], quellhash: "x")
        if await a.semantikAnzahl() != n { f.append("Vektor für nicht vorhandene Karte wurde gespeichert") }
        // Kaskade: Karte löschen → Vektor weg; Undo (Karte mit gleicher ID wieder da) → Vektor fehlt, wird nachgeholt
        let id3 = ids["D03"]!, d3 = SemantikTestdaten.karten[2]
        await a.entferne(id3)
        if await a.semantikAnzahl() != n - 1 || semantikGespeichert(sicht, id3, dim: dim) != nil { f.append("Karte gelöscht, Vektor blieb") }
        await a.semantikTestKarte(id: id3, name: d3.name, tags: d3.tags, kommentar: d3.kommentar, text: d3.text)
        stand = await semantikAbgleich(a, modell: modell)
        if stand[.neu] != [id3] { f.append("Undo der Löschung: \(stand[.neu] ?? []) statt [\(id3)]") }
        await semantikFuelleMitZufall(a, modell: modell, dim: dim)
        // Karte verliert ihren Text: Vektor wird entfernt (.entfernen), danach nie wieder veraltet (.keiner)
        let id7 = ids["D07"]!
        await a.aktualisiereWeblink(id7, adresse: "/test/x", titel: "IMG_0231.pdf", kommentar: "")
        await a.setzeTags(id7, "")
        await a.setzeInhalt(id7, name: "IMG_0231.pdf", inhalt: "")
        stand = await semantikAbgleich(a, modell: modell)
        if stand[.entfernen] != [id7] { f.append("Karte ohne Text: \(stand.mapValues { $0 })") }
        await a.semantikLoescheVektor(id7)
        stand = await semantikAbgleich(a, modell: modell)
        if stand[.entfernen] != nil || stand[.keiner] != [id7] || (stand[.aktuell] ?? []).count != n - 1 { f.append("Karte ohne Text danach: \(stand.mapValues { $0 })") }
        // Seiten laden: aufsteigend, vollständig, Zeilen anderer Modelle fehlen
        await a.semantikSetzeVektor(ids["D10"]!, modell: "anderes", vektor: semantikZufallsvektor(dim), quellhash: "x")
        var gelesen: [Int] = [], ab = 0
        while true {
            let seite = await a.semantikLadeSeite(modell: modell, ab: ab, seite: 10)
            guard let letzte = seite.last else { break }
            if seite.count > 10 { f.append("Seite zu groß") }
            gelesen += seite.map { $0.id }
            ab = letzte.id
            if seite.contains(where: { Semantik.vektor($0.daten, dim: dim) == nil }) { f.append("Seite mit unlesbarem Vektor") }
        }
        if gelesen != gelesen.sorted() || Set(gelesen).count != gelesen.count || gelesen.contains(ids["D10"]!) || gelesen.count != n - 2 { f.append("Seitenweise Laden: \(gelesen.count) Zeilen (soll \(n - 2)), aufsteigend \(gelesen == gelesen.sorted())") }
        // Seitenweise löschen
        var geloescht: [Int] = []
        while true {
            let k = await a.semantikLoescheSeite(10)
            if k == 0 { break }
            geloescht.append(k)
        }
        let uebrig = await a.semantikAnzahl()
        if geloescht.reduce(0, +) != n - 1 || geloescht.dropLast().contains(where: { $0 != 10 }) || uebrig != 0 { f.append("Seitenweise löschen: \(geloescht), übrig \(uebrig)") }
        return f.isEmpty ? nil : f.joined(separator: "; ")
    }

    // MARK: Aus, Rückfall

    /// Was bei ausgeschaltetem Opt-in oder fehlendem Modell gilt: kein Modell geladen (nur Aus), keine Tabelle, nichts gerechnet, nichts gefunden.
    private static func semantikAusPruefung(_ a: Ablage, _ d: Bedeutungssuche, _ ids: [String: Int], _ sicht: Datenbank) async -> String? {
        var f: [String] = []
        let vorher = await semantikVolltextStand(a)
        if d.aktiviert { f.append("Standard ist nicht aus") }
        await d.starteSemantikPflege(pause: .zero)
        await d.warteAufPflege()
        await d.aktualisiere(karte: ids["D01"]!)
        await d.stoppeSemantikPflege()
        await d.loescheAlles()
        await d.invalidiere()
        if await d.laeuft { f.append("Pflege läuft trotz Aus") }
        let (hybrid, aehnlich) = (await d.suche("Angebot Modehaus"), await d.aehnliche(zu: "Angebot Modehaus"))
        if hybrid != nil || aehnlich != nil { f.append("Suche liefert etwas trotz Aus") }
        let z = await d.zaehler()
        if z.erfasst != 0 || z.gesamt != ids.count { f.append("Zähler \(z) (Karten \(ids.count))") }
        let verfuegbar = await d.verfuegbar()   // Aus: prüft nur die Sprachdaten
        let sollVerfuegbar = await d.einbettung.assetsVorhanden()
        if verfuegbar != sollVerfuegbar { f.append("verfuegbar() bei Aus \(verfuegbar), Sprachdaten da: \(sollVerfuegbar)") }
        if await d.einbettung.istGeladen { f.append("Modell wurde trotz Aus geladen (auch durch verfuegbar())") }
        if semantikTabelleDa(sicht) { f.append("Tabelle „vektor“ angelegt, obwohl die Funktion aus ist") }
        if await semantikVolltextStand(a) != vorher { f.append("Volltextsuche hat sich verändert") }
        if (vorher.filter { $0.hasPrefix("Angebot=") }.first ?? "Angebot=") == "Angebot=" { f.append("Testvoraussetzung: Volltextsuche findet nichts") }
        return f.isEmpty ? nil : f.joined(separator: "; ")
    }

    private static func semantikRueckfallPruefung(_ a: Ablage, _ d: Bedeutungssuche, _ ids: [String: Int], _ sicht: Datenbank) async -> String? {
        var f: [String] = []
        let vorher = await semantikVolltextStand(a)
        if !d.aktiviert { f.append("Schalter nicht an (Testvoraussetzung)") }
        if await d.verfuegbar() { f.append("verfuegbar() ohne Modell") }
        await d.starteSemantikPflege(pause: .zero)
        await d.warteAufPflege()
        await d.aktualisiere(karte: ids["D01"]!)
        let (hybrid, aehnlich) = (await d.suche("Angebot Modehaus"), await d.aehnliche(zu: "Angebot Modehaus"))
        if hybrid != nil || aehnlich != nil { f.append("Suche liefert etwas ohne Modell") }
        let z = await d.zaehler()
        if z.erfasst != 0 || z.gesamt != ids.count { f.append("Zähler \(z)") }
        if semantikTabelleDa(sicht) { f.append("Tabelle ohne Modell angelegt") }
        if await semantikVolltextStand(a) != vorher { f.append("Volltextsuche hat sich verändert") }
        if (await a.globalSuche("Angebot")).isEmpty { f.append("globalSuche findet nichts mehr") }
        return f.isEmpty ? nil : f.joined(separator: "; ")
    }

    // MARK: Pflege

    private static func semantikPflegePruefung(_ a: Ablage, _ d: Bedeutungssuche, _ ids: [String: Int], _ sicht: Datenbank, _ m: SemantikModell) async -> String? {
        var f: [String] = []
        let n = SemantikTestdaten.karten.count, alle = ids.count
        let vorher = await semantikVolltextStand(a)
        // Vor der ersten Pflege: noch keine Vektoren → keine Bedeutungssuche (nil), alles andere wie gewohnt
        if await d.suche("Angebot Modehaus") != nil { f.append("Suche ohne Vektoren liefert etwas") }
        let vor = await d.zaehler()
        if vor.erfasst != 0 || vor.gesamt != alle { f.append("Zähler vorher \(vor), Karten \(alle)") }
        let sammler = SemantikSammler()
        await d.beobachteFortschritt { sammler.add($0) }
        await d.starteSemantikPflege(pause: .zero)
        await d.starteSemantikPflege(pause: .zero)   // zweiter Start während des Laufs: ohne Wirkung
        await d.warteAufPflege()
        if await d.laeuft { f.append("läuft nach warteAufPflege noch") }
        let stand = await semantikAbgleich(a, modell: m.kennung)
        if (stand[.aktuell] ?? []).count != n || (stand[.keiner] ?? []).count != 5 || stand[.neu] != nil || stand[.entfernen] != nil { f.append("Stand nach der Pflege: \(stand.mapValues { $0.count })") }
        for j in 0..<5 where semantikGespeichert(sicht, ids["M\(j)"]!, dim: m.dim) != nil { f.append("Müllkarte \(semantikMuellNamen[j]) hat einen Vektor") }
        for (kennung, id) in ids where kennung.hasPrefix("D") {
            guard let v = semantikGespeichert(sicht, id, dim: m.dim) else { f.append("Karte \(kennung) ohne Vektor"); continue }
            var q: Float = 0
            vDSP_svesq(v, 1, &q, vDSP_Length(v.count))
            if abs(q - 1) > 1e-3 { f.append("Karte \(kennung): Norm \(q)") }
        }
        let z = await d.zaehler()
        if z.erfasst != n || z.gesamt != n { f.append("Zähler nachher \(z) statt (\(n), \(n))") }
        let ereignisse = sammler.alle
        if ereignisse.first?.laeuft != true || ereignisse.first?.gesamt != n { f.append("erste Meldung: \(String(describing: ereignisse.first))") }
        if let l = ereignisse.last, l.laeuft || l.erfasst != n || l.gesamt != n { f.append("letzte Meldung: \(l)") }
        if zip(ereignisse, ereignisse.dropFirst()).contains(where: { $0.erfasst > $1.erfasst }) { f.append("Fortschritt geht zurück") }
        // Zweiter Lauf ohne Arbeit: nichts wird neu geschrieben (stand-Werte unverändert)
        let stempel = sicht.lies("SELECT eintrag_id, stand FROM vektor ORDER BY eintrag_id") { ($0.ganz(0), $0.komma(1)) }
        await d.starteSemantikPflege(pause: .zero)
        await d.warteAufPflege()
        let stempel2 = sicht.lies("SELECT eintrag_id, stand FROM vektor ORDER BY eintrag_id") { ($0.ganz(0), $0.komma(1)) }
        if stempel.count != n || stempel.map({ $0.0 }) != stempel2.map({ $0.0 }) || stempel.map({ $0.1 }) != stempel2.map({ $0.1 }) { f.append("zweiter Lauf hat Vektoren neu geschrieben") }
        if await d.suche("Angebot Modehaus") == nil { f.append("Suche nach der Pflege liefert nil") }
        if await semantikVolltextStand(a) != vorher { f.append("Volltextsuche hat sich durch die Vektoren verändert") }
        return f.isEmpty ? nil : f.joined(separator: "; ")
    }

    private static func semantikDrosselPruefung(_ a: Ablage, _ d: Bedeutungssuche, _ ids: [String: Int], _ sicht: Datenbank, _ m: SemantikModell) async -> String? {
        var f: [String] = []
        let n = ids.count
        // Mindestdauer: je eingebetteter Karte mindestens die Pause (bei Energiesparmodus oder Hitze länger)
        let pause = 15, start = DispatchTime.now().uptimeNanoseconds
        await d.starteSemantikPflege(pause: .milliseconds(pause))
        await d.warteAufPflege()
        let dauer = semantikMs(start)
        if await a.semantikAnzahl() != n { f.append("nicht alle Karten erfasst") }
        if dauer < Double(n * pause) * 0.9 { f.append("Pflege dauerte \(Int(dauer)) ms, Mindestdauer bei \(pause) ms Pause je Karte: \(n * pause) ms") }
        // Abbruch: nach der ersten Karte anhalten; Halt dauert höchstens eine Karte; später weitermachen ohne Doppelarbeit
        await d.loescheAlles()
        await d.starteSemantikPflege(pause: .milliseconds(300))
        var gewartet = 0
        while await a.semantikAnzahl() == 0, gewartet < 100 { try? await Task.sleep(for: .milliseconds(50)); gewartet += 1 }
        let halt = DispatchTime.now().uptimeNanoseconds
        await d.stoppeSemantikPflege()
        let haltDauer = semantikMs(halt)
        let teil = await a.semantikAnzahl()
        if haltDauer > 1000 { f.append("Abbruch dauerte \(Int(haltDauer)) ms") }
        let laeuftNoch = await d.laeuft
        if laeuftNoch || teil == 0 || teil >= n { f.append("nach dem Abbruch: läuft \(laeuftNoch), \(teil) von \(n) Vektoren") }
        let erster = sicht.lies("SELECT eintrag_id, stand FROM vektor ORDER BY eintrag_id LIMIT 1") { ($0.ganz(0), $0.komma(1)) }.first
        await d.starteSemantikPflege(pause: .zero)
        await d.warteAufPflege()
        let nachher = sicht.lies("SELECT stand FROM vektor WHERE eintrag_id=?", [.ganz(erster?.0 ?? -1)]) { $0.komma(0) }.first
        let fertig = await a.semantikAnzahl()
        if fertig != n || nachher != erster?.1 { f.append("Fortsetzung: \(fertig) von \(n), erster Vektor neu geschrieben: \(nachher != erster?.1)") }
        // Ausschalten mitten in der Pflege beendet sie, gibt das Modell frei und lässt die Vektoren stehen
        await d.loescheAlles()
        await d.setzeAktiviert(true)
        let startet = await d.laeuft
        if !startet { f.append("setzeAktiviert(true) startet die Pflege nicht") }
        await d.setzeAktiviert(false)
        let (laeuftAus, geladenAus) = (await d.laeuft, await d.einbettung.istGeladen)
        if laeuftAus || d.aktiviert || geladenAus { f.append("nach setzeAktiviert(false): läuft \(laeuftAus), aktiviert \(d.aktiviert), Modell geladen \(geladenAus)") }
        let rest = await a.semantikAnzahl()
        await d.starteSemantikPflege(pause: .zero)
        await d.warteAufPflege()
        let (laeuftWieder, restNachher) = (await d.laeuft, await a.semantikAnzahl())
        if laeuftWieder || rest != restNachher { f.append("Pflege ließ sich bei Aus trotzdem starten") }
        let ausSuche = await d.suche("Angebot Modehaus")
        if ausSuche != nil { f.append("Suche bei Aus liefert etwas") }
        // Schnell aus und wieder an, während die Pflege läuft (je nach Reihenfolge der beiden Aufrufe endet die Funktion an oder aus):
        // An: Die abgebrochene, noch endende Pflege darf das Starten nicht verhindern. Aus: nichts läuft, kein Modell im Speicher.
        await d.loescheAlles()
        await d.setzeAktiviert(true)
        async let aus: Void = d.setzeAktiviert(false)
        async let wieder: Void = d.setzeAktiviert(true)
        _ = await (aus, wieder)
        await d.warteAufPflege()
        let (an, erfasst, laeuftNoch2, geladen2) = (d.aktiviert, await a.semantikAnzahl(), await d.laeuft, await d.einbettung.istGeladen)
        if an && erfasst != n { f.append("schnell aus/an: Funktion an, aber nur \(erfasst) von \(n) Karten erfasst (Pflege nicht neu gestartet)") }
        if !an && (laeuftNoch2 || geladen2) { f.append("schnell aus/an: Funktion aus, aber läuft \(laeuftNoch2), Modell geladen \(geladen2)") }
        await d.setzeAktiviert(false)
        return f.isEmpty ? nil : f.joined(separator: "; ")
    }

    // MARK: Suche

    private static func semantikSuchePruefung(_ a: Ablage, _ d: Bedeutungssuche, _ ids: [String: Int], _ sicht: Datenbank, _ m: SemantikModell) async -> String? {
        var f: [String] = []
        await d.starteSemantikPflege(pause: .zero)
        await d.warteAufPflege()
        let text = "Angebot Website Relaunch Firmenseite"   // Wörter der Karte UND Umschreibung: beide Ranglisten tragen bei
        guard let treffer = await d.suche(text, limit: 8) else { return "Suche liefert nil trotz Vektoren" }
        let fremd = Set(ids.values)
        if treffer.count != 8 || treffer.map({ $0.rang }) != Array(1...8) || Set(treffer.map { $0.eintragID }).count != 8 || !Set(treffer.map { $0.eintragID }).isSubset(of: fremd) {
            f.append("Treffer: \(treffer)")
        }
        // Handrechnung: RRF aus Bedeutungs- und ODER-Volltext-Rangliste – für die Anfrage mit Wortbezug und für eine reine Umschreibung (ODER-Liste leer)
        for anfrage in [text, "Preisangebot Kleidergeschäft"] {
            let (hybrid, naechste, volltext) = (await d.suche(anfrage, limit: 8) ?? [], await d.aehnliche(zu: anfrage) ?? [], await a.semantikRanglisteOder(anfrage))
            let erwartet = Array(Semantik.rrf([naechste.map { $0.id }, volltext]).prefix(8))
            if hybrid.map({ $0.eintragID }) != erwartet || hybrid.count != 8 { f.append("Hybrid weicht von der Handrechnung ab („\(anfrage)“): \(hybrid.map { $0.eintragID }) statt \(erwartet)") }
            if anfrage == text && volltext.isEmpty { f.append("ODER-Volltext fand nichts (Testvoraussetzung)") }
        }
        let bedeutung = (await d.aehnliche(zu: text) ?? []).map { $0.id }
        let woerter = await a.semantikRanglisteOder(text)
        let soll = Array(Semantik.rrf([bedeutung, woerter]).prefix(8))
        // ausser, limit, leere Anfrage
        let ausser = Set(soll.prefix(3))
        let ohne = await d.suche(text, limit: 8, ausser: ausser) ?? []
        let sollOhne = Array(Semantik.rrf([bedeutung, woerter]).filter { !ausser.contains($0) }.prefix(8))
        if ohne.map({ $0.eintragID }) != sollOhne || ohne.map({ $0.rang }) != Array(1...8) { f.append("ausser: \(ohne.map { $0.eintragID }) statt \(sollOhne)") }
        let (drei, null) = (await d.suche(text, limit: 3), await d.suche(text, limit: 0))
        if drei?.count != 3 || null?.isEmpty != true { f.append("limit") }
        let (leer1, leer2, leer3) = (await d.suche("   "), await d.suche(""), await d.aehnliche(zu: "\n"))
        if leer1 != nil || leer2 != nil || leer3 != nil { f.append("leere Anfrage soll nil liefern") }
        // Cache: einmal gebaut, bei Wiederholung nicht neu; eigene Schreibvorgänge verwerfen ihn
        let ladungen = await d.indexLadungen
        _ = await d.suche("Gebäck mit Obst zum Kaffee")
        _ = await d.suche("Wer vertritt wen im Sommer?")
        let ladungenNachher = await d.indexLadungen
        if ladungenNachher != ladungen || ladungen != 1 { f.append("Matrix \(ladungen) → \(ladungenNachher) Mal gebaut, soll einmal") }
        await d.aktualisiere(karte: ids["D02"]!)   // unverändert: nichts zu tun, Cache bleibt
        _ = await d.suche(text)
        let ladungenOhneAenderung = await d.indexLadungen
        if ladungenOhneAenderung != ladungen { f.append("aktualisiere ohne Änderung hat den Cache verworfen") }
        await a.setzeKommentar(ids["D02"]!, "ganz neuer Kommentar zur Prüfung des Caches")
        await d.aktualisiere(karte: ids["D02"]!)
        _ = await d.suche(text)
        let ladungenMitAenderung = await d.indexLadungen
        if ladungenMitAenderung != ladungen + 1 { f.append("Änderung hat den Cache nicht neu aufgebaut (\(ladungenMitAenderung) statt \(ladungen + 1))") }
        // Gleichzeitige Suchen bei kalter, leerer Matrix (nach Aus und An): alle warten auf EINE Ladung, keine sieht den leeren Altstand
        await d.setzeAktiviert(false)
        await d.setzeAktiviert(true)
        await d.warteAufPflege()
        let vorLadung = await d.indexLadungen
        async let g1 = d.suche("Angebot Modehaus")      // je ein eigener `async let`: ein Tupel würde nacheinander laufen
        async let g2 = d.suche("Rezept Obstkuchen")
        async let g3 = d.suche("Kündigungsfrist Vertrag")
        async let g4 = d.suche(text)
        let gleichzeitig = await [g1, g2, g3, g4]
        let nachLadung = await d.indexLadungen
        if gleichzeitig.contains(where: { $0 == nil }) || nachLadung != vorLadung + 1 {
            f.append("gleichzeitige Suchen: \(gleichzeitig.map { $0 == nil ? "nil" : "ok" }), \(nachLadung - vorLadung) Ladungen statt 1")
        }
        // Gelöschte Karte: Löschen und Undo erfährt die Matrix nicht, das Ergebnis darf sie trotzdem nie enthalten
        guard let erste = treffer.first?.eintragID else { return "keine Treffer" }
        await a.entferne(erste)
        let nach = await d.suche(text, limit: 28) ?? []
        if nach.contains(where: { $0.eintragID == erste }) || nach.isEmpty { f.append("gelöschte Karte \(erste) taucht im Ergebnis auf") }
        // Treffer für die Schnellsuche in Reihenfolge der IDs
        let reihe = Array(nach.prefix(5).map { $0.eintragID })
        let (karten, weg) = (await a.semantikTreffer(reihe), await a.semantikTreffer([erste, 99999]))
        if karten.map({ $0.id }) != reihe || !weg.isEmpty { f.append("semantikTreffer: \(karten.map { $0.id }) statt \(reihe), gelöschte/unbekannte \(weg.count)") }
        return f.isEmpty ? nil : f.joined(separator: "; ")
    }

    // MARK: Matrix-Cache während der Pflege

    private static func semantikIndexFristPruefung(_ a: Ablage, _ d: Bedeutungssuche, _ ids: [String: Int]) async -> String? {
        var f: [String] = []
        let n = SemantikTestdaten.karten.count
        let vorher = await d.indexLadungen
        await d.starteSemantikPflege(pause: .milliseconds(30))
        var suchen = 0
        while await d.laeuft, suchen < 400 {      // alle 40 ms eine Suche, solange die Pflege schreibt (ohne Frist: bei jeder Karte ein Neuaufbau)
            _ = await d.suche("Angebot Website Relaunch")
            suchen += 1
            try? await Task.sleep(for: .milliseconds(40))
        }
        await d.warteAufPflege()
        let waehrend = await d.indexLadungen - vorher
        if suchen < 5 { f.append("nur \(suchen) Suchen während der Pflege (Testvoraussetzung)") }
        // Erlaubt: der erste Aufbau und einer unmittelbar am Ende der Pflege (der alles Erfasste nachzieht); ohne Frist wären es etwa eine je Karte.
        if waehrend > 2 { f.append("\(waehrend) Neuaufbauten der Matrix in \(suchen) Suchen während der Pflege (höchstens 2 erwartet)") }
        // Nach dem Ende der Pflege ist der Index vollständig, gleich ob der Aufbau am Ende oder erst jetzt geschieht.
        let treffer = await d.aehnliche(zu: "Angebot Website Relaunch", k: n) ?? []
        if treffer.count != n { f.append("nach der Pflege \(treffer.count) von \(n) Karten im Index") }
        // Ein Eingriff des Nutzers (Kommentar ändern, aktualisieren) gilt sofort, nicht erst nach der Frist.
        let vorNutzer = await d.indexLadungen
        await a.setzeKommentar(ids["D02"]!, "Kommentar des Nutzers für die Fristprüfung")
        await d.aktualisiere(karte: ids["D02"]!)
        _ = await d.suche("Angebot Website Relaunch")
        if await d.indexLadungen != vorNutzer + 1 { f.append("Eingriff des Nutzers: Matrix nicht sofort neu gebaut") }
        return f.isEmpty ? nil : f.joined(separator: "; ")
    }

    // MARK: Selbstheilung

    private static func semantikHeilungPruefung(_ a: Ablage, _ d: Bedeutungssuche, _ ids: [String: Int], _ sicht: Datenbank, _ m: SemantikModell) async -> String? {
        var f: [String] = []
        let n = SemantikTestdaten.karten.count
        await d.starteSemantikPflege(pause: .zero)
        await d.warteAufPflege()
        func rang(_ id: Int, _ l: [(id: Int, wert: Float)]?) -> Int { (l ?? []).firstIndex { $0.id == id }.map { $0 + 1 } ?? 99 }
        // Kommentar ändern → genau diese Karte veraltet → aktualisiere erneuert sie, bit-genau wie eine frische Einbettung
        let id7 = ids["D07"]!
        let davor = rang(id7, await d.aehnliche(zu: "Social Media Budget", k: 28))
        await a.setzeKommentar(id7, "Wichtig: Budget für Social Media prüfen")
        if (await semantikAbgleich(a, modell: m.kennung))[.neu] != [id7] { f.append("Kommentar geändert: Karte \(id7) nicht als einzige veraltet") }
        await d.aktualisiere(karte: id7)
        if (await semantikAbgleich(a, modell: m.kennung))[.neu] != nil { f.append("aktualisiere hat die Karte nicht erneuert") }
        let danach = rang(id7, await d.aehnliche(zu: "Social Media Budget", k: 28))
        if danach > davor { f.append("Rang der Karte für ihren neuen Kommentar sank (\(davor) → \(danach))") }
        if let z = await a.semantikKarte(id7), let frisch = await semantikEinbettung.kartenVektor(Semantik.pruefe(z, modell: m.kennung).texte) {
            if semantikGespeichert(sicht, id7, dim: m.dim) != frisch { f.append("gespeicherter Vektor ≠ frische Einbettung des neuen Textes") }
        } else { f.append("Karte nicht lesbar") }
        // Müllkarte bekommt nachträglich Text (OCR) → aktualisiere nimmt sie auf, über die Bedeutung auffindbar
        let muell = ids["M0"]!
        await a.setzeInhalt(muell, name: "IMG_0231.jpg", inhalt: "Rechnung Tischlerei Weber Schreinerarbeiten Küche Euro")
        if (await semantikAbgleich(a, modell: m.kennung))[.neu] != [muell] { f.append("Müllkarte mit späterem Text nicht als veraltet erkannt") }
        await d.aktualisiere(karte: muell)
        let gefunden = await d.aehnliche(zu: "Rechnung vom Schreiner", k: n + 1)
        let mitMuell = await a.semantikAnzahl()
        if rang(muell, gefunden) > 10 || mitMuell != n + 1 { f.append("Müllkarte mit Text: Rang \(rang(muell, gefunden)), \(mitMuell) Vektoren") }
        // Duplikat: trägt den kopierten Volltext, aber keinen Vektor (und indiziert = 0) → die Pflege holt ihn nach, mit gleichem Vektor wie das Original
        let id1 = ids["D01"]!
        guard let original = await a.eintraege().first(where: { $0.id == id1 }), let kopie = await a.dupliziereEintrag(original, board: 1, x: 5, y: 5) else { return "Duplikat nicht angelegt" }
        if (await semantikAbgleich(a, modell: m.kennung))[.neu] != [kopie] { f.append("Duplikat nicht als offen erkannt") }
        await d.starteSemantikPflege(pause: .zero)
        await d.warteAufPflege()
        if semantikGespeichert(sicht, kopie, dim: m.dim) == nil || semantikGespeichert(sicht, kopie, dim: m.dim) != semantikGespeichert(sicht, id1, dim: m.dim) { f.append("Duplikat: Vektor fehlt oder weicht vom Original ab") }
        // Undo einer Löschung: Karte weg (Vektor per Kaskade), mit gleicher ID wieder da → die Pflege holt den Vektor nach
        let id3 = ids["D03"]!, d3 = SemantikTestdaten.karten[2]
        await a.entferne(id3)
        if semantikGespeichert(sicht, id3, dim: m.dim) != nil { f.append("Kaskade: Vektor der gelöschten Karte blieb") }
        await a.semantikTestKarte(id: id3, name: d3.name, tags: d3.tags, kommentar: d3.kommentar, text: d3.text)
        await d.invalidiere()
        await d.starteSemantikPflege(pause: .zero)
        await d.warteAufPflege()
        if semantikGespeichert(sicht, id3, dim: m.dim) == nil { f.append("Undo der Löschung: Vektor nicht nachgeholt") }
        // Modellwechsel: alles unter anderer Kennung → alles veraltet, die Pflege ersetzt (keine doppelten Zeilen)
        let vorherAnzahl = await a.semantikAnzahl()
        sicht.exec("UPDATE vektor SET modell='nlctx-anderes-r2-d768'")
        await d.invalidiere()
        let (fremdSuche, fremdZaehler) = (await d.suche("Angebot Modehaus"), await d.zaehler())
        if fremdSuche != nil || fremdZaehler.erfasst != 0 { f.append("Vektoren fremden Modells zählen oder werden benutzt") }
        await d.starteSemantikPflege(pause: .zero)
        await d.warteAufPflege()
        let (ersetzt, insgesamt) = (await a.semantikAnzahl(modell: m.kennung), await a.semantikAnzahl())
        if ersetzt != vorherAnzahl || insgesamt != vorherAnzahl { f.append("Modellwechsel: \(ersetzt) von \(vorherAnzahl) ersetzt, insgesamt \(insgesamt)") }
        // Alles löschen, neu aufbauen
        await d.loescheAlles()
        let (rest, restZaehler, restSuche) = (await a.semantikAnzahl(), await d.zaehler(), await d.suche("Angebot Modehaus"))
        if rest != 0 || restZaehler.erfasst != 0 || restSuche != nil { f.append("loescheAlles hat nicht alles gelöscht") }
        await d.berechneNeu(pause: .zero)
        await d.warteAufPflege()
        let (neu, neuSuche) = (await a.semantikAnzahl(), await d.suche("Angebot Modehaus"))
        if neu != vorherAnzahl || neuSuche == nil { f.append("berechneNeu: \(neu) von \(vorherAnzahl)") }
        return f.isEmpty ? nil : f.joined(separator: "; ")
    }
}

/// Sammelt die Fortschrittsmeldungen der Pflege (kommen von einem Hintergrund-Executor); eine Klasse für alle Tests: `SyncTestSammler`.
typealias SemantikSammler = SyncTestSammler<SemantikFortschritt>

/// Nur für die Selbsttests: Karten mit Volltext anlegen, wie die Indizierung sie hinterlässt.
extension Ablage {
    /// Legt eine Karte samt Volltext an (Tags + Zeilenumbruch + Text, wie `AppModell.anreichern`); `id` nil = neue ID. Gibt die ID zurück.
    @discardableResult
    func semantikTestKarte(id: Int? = nil, name: String, endung: String = "pdf", tags: String = "", kommentar: String = "", text: String) -> Int {
        var neu = 0
        db.inTransaktion {
            db.schreibe("INSERT INTO eintrag(id,board_id,pfad,name,endung,kategorie,kommentar,tags) VALUES(?,1,?,?,?,?,?,?)",
                        [id.map { Datenbank.Wert.ganz($0) } ?? .leer, .text("/test/" + name), .text(name), .text(endung),
                         .text(Kategorie.fuer(endung: endung).rawValue), .text(kommentar), .text(tags)])
            neu = db.letzteID
            setzeInhalt(neu, name: name, inhalt: (tags.isEmpty ? "" : tags + "\n") + text)
        }
        return neu
    }
}
#endif
