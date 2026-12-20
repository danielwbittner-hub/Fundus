#if DEBUG
import Foundation

/// Selbsttests des Pakets „Tag-Vorschläge, Kurzbeschreibungen, Farben“ (Logik-Strang Z, Paket 4), Gruppe „Tags“; angemeldet in
/// `gruppenLogikZ()`. Beschreibung: SelbsttestsTagsBeschreibung.swift, Bildanalyse und Migration: SelbsttestsTagsBild.swift. Die Schalter
/// werden nie dauerhaft eingeschaltet: Die Tests benutzen flüchtige UserDefaults-Suiten (absoluter Pfad im Testordner) und eigene
/// Bibliotheken in `basisTestordner`; die Bibliothek des Laufs wird nur gelesen. Die KI wird nie wirklich gefragt (Ersatz-Erzeuger).
extension Selbsttests {
    static func gruppeTags() {
        tagsRegistriere("Tags/Folgefehler: Ablage.setzeTags tauscht nur den Tag-Präfix im Volltext – OCR-Text bleibt, neue Tags sind findbar, alte nicht", beideModi: true) {
            await tagsFolgefehlerPruefung()
        }
        tagsRegistriere("Tags/Regeln: Token ist ein Wort, Bereinigung (Dedupe, vergebene, abgelehnte), Schlüsselwörter, Farbnamen-Regeln") {
            tagsRegelPruefung()
        }
        tagsRegistriere("Tags/Speicher: Tabellen erst bei Gebrauch, Cascade, Ablehnung bleibt (auch andere Schreibweise, Neuanalyse), Stand, Undo, fehlende Karte", beideModi: true) {
            await tagsBibliothek("speicher", text: nil) { u in await tagsSpeicherPruefung(u) }
        }
        tagsRegistriere("Tags/Aus (Standard): keine Tabelle, jeder Einstiegspunkt ohne Wirkung, Schalter im echten Standard aus, Volltextsuche unverändert") {
            await tagsBibliothek("aus", text: nil) { u in await tagsAusPruefung(u) }
        }
        tagsRegistriere("Tags/Pflege (Text): Warteschlange, Weblink/defekt/ohne Volltext ausgelassen, zweiter Lauf ohne Arbeit, Schalter aus stoppt, Fortschritt, aktualisiere", beideModi: true) {
            await tagsBibliothek("pflege") { u in await tagsPflegePruefung(u) }
        }
        tagsRegistriere("Tags/Übernehmen und Verwerfen: Tag wird echt (Volltext, Duplikate), Ablehnung bleibt nach Neuberechnung, Alles löschen", beideModi: true) {
            await tagsBibliothek("uebernehmen") { u in await tagsUebernehmenPruefung(u) }
        }
        tagsRegistriere("Tags/Ähnliche Karten (Stufe C): Tags der Nachbarn nach Feature-Print-Abstand, Revision, Schalter, Ablehnung") {
            await tagsBibliothek("aehnlich", text: nil, bild: true) { u in await tagsAehnlichPruefung(u) }
        }
        tagsRegistriere("Tags/Leistung: 4.000 Karten – Warteschlange, Zähler, Ähnlichkeitssuche und Löschen in Seiten bleiben kurz; Textanalyse 4 KB und 30.000 Zeichen") {
            await tagsBibliothek("leistung", text: nil) { u in await tagsLeistungPruefung(u) }
        }
    }

    // MARK: Bausteine

    /// Wie `registriere`, meldet aber die Dauer des Tests (das Gesamtbudget der Selbsttests ist begrenzt: `--lebensdauer`, Standard 180 s).
    /// `beideModi`: der Test läuft zusätzlich im DELETE-Modus (`registriereBeideModi`, nur für Tests mit Bibliothek über `testAblage`).
    static func tagsRegistriere(_ name: String, beideModi: Bool = false, _ lauf: @escaping () async -> String?) {
        let gemessen: () async -> String? = {
            let start = DispatchTime.now().uptimeNanoseconds
            let ergebnis = await lauf()
            tagsMessung(String(format: "Dauer %.1f s – %@", Double(DispatchTime.now().uptimeNanoseconds - start) / 1e9, String(name.prefix(48))))
            return ergebnis
        }
        if beideModi { registriereBeideModi(name, gemessen) } else { registriere(name, gemessen) }
    }

    /// Meldet Messwerte im Log des Selbsttests (Zeilen mit „SELBSTTEST“ gibt dev-run.sh aus).
    static func tagsMessung(_ text: String) {
        FileHandle.standardError.write(Data(("SELBSTTEST Messung Tags: " + text + "\n").utf8))
    }

    /// Alles, was ein Test der Tag-Vorschläge braucht.
    struct TagsUmgebung {
        let a: Ablage
        let d: Tagassistent
        let ordner: URL
        let sicht: Datenbank              // eigene Verbindung auf dieselbe Datei (nur lesen, außer Testvorbereitung)
        let einstellungen: UserDefaults   // die flüchtigen Schalter dieses Tests
    }

    /// Frische Bibliothek in `basisTestordner` und ein `Tagassistent` mit flüchtigen Einstellungen: Ein Schalter, der nil ist, wurde nie gesetzt
    /// (= Standard). Vorschauordner ist `<Ordner>/.vorschau`. Die Hintergrundanalyse wird danach beendet. Nie `.standard`.
    static func tagsBibliothek(_ name: String, text: Bool? = true, bild: Bool? = nil, ki: Bool? = nil,
                               kiErzeuger: (@Sendable (String) async -> String?)? = nil, kiZustand: (@Sendable () -> TagKI.Zustand)? = nil,
                               pausenGrund: @escaping @Sendable () -> String? = { nil },
                               _ arbeit: (TagsUmgebung) async -> String?) async -> String? {
        await basisTestordner("tags-" + name) { ordner in
            let url = ordner.appendingPathComponent("Fundus.db")
            guard let a = try? testAblage(url), let sicht = try? Datenbank(pfad: url.path) else { return "Testbibliothek nicht angelegt" }
            // Absoluter Pfad als Suite-Name: Die Plist-Datei verschwindet mit dem Testordner (nichts bleibt in ~/Library/Preferences).
            let suite = ordner.appendingPathComponent("tags-einstellungen").path
            guard let einstellungen = UserDefaults(suiteName: suite) else { return "Einstellungen nicht angelegt" }
            defer { einstellungen.removePersistentDomain(forName: suite) }
            if let text { einstellungen.set(text, forKey: Tagassistent.schluesselText) }
            if let bild { einstellungen.set(bild, forKey: Tagassistent.schluesselBild) }
            if let ki { einstellungen.set(ki, forKey: Tagassistent.schluesselKI) }
            var zustandHolen = kiZustand      // mit Ersatz-Erzeuger gilt das Modell als bereit, sonst fragte der Test das echte System
            if zustandHolen == nil && kiErzeuger != nil { zustandHolen = { .bereit } }
            let d = Tagassistent(ablage: a, einstellungen: einstellungen, vorschauOrdner: ordner.appendingPathComponent(".vorschau", isDirectory: true),
                                 kiBeschreibung: kiErzeuger, kiZustand: zustandHolen, pausenGrund: pausenGrund, pausenIntervall: .milliseconds(5))
            let meldung = await arbeit(TagsUmgebung(a: a, d: d, ordner: ordner, sicht: sicht, einstellungen: einstellungen))
            await d.stoppeTagPflege()
            return meldung
        }
    }

    /// `PRAGMA integrity_check` auf einer FRISCHEN Verbindung (nil = in Ordnung). Eine länger offene Verbindung meldet nach Schreibzugriffen einer
    /// anderen fälschlich „fts5: checksum mismatch“ (zwischengespeicherter FTS5-Zustand; nach jeder Suche wieder ok).
    static func tagsIntegritaet(_ ordner: URL) -> String? {
        guard let frisch = try? Datenbank(pfad: ordner.appendingPathComponent("Fundus.db").path) else { return "integrity_check: Verbindung nicht geöffnet" }
        let pruefung = frisch.lies("PRAGMA integrity_check") { $0.text(0) }
        return pruefung == ["ok"] ? nil : "integrity_check: " + String(pruefung.joined(separator: " / ").prefix(300))
    }

    static func tagsZahl(_ sicht: Datenbank, _ sql: String) -> Int { sicht.lies(sql) { $0.ganz(0) }.first ?? -1 }
    static func tagsTabelleDa(_ sicht: Datenbank, _ name: String) -> Bool { tagsZahl(sicht, "SELECT COUNT(*) FROM sqlite_master WHERE type='table' AND name='\(name)'") == 1 }
    static let tagsTabellen = ["tag_vorschlag", "tag_beschreibung", "tag_analysestand", "tag_bildvektor"]

    /// Sammelt Werte, die von einem Hintergrund-Executor gemeldet werden; eine Klasse für alle Tests: `SyncTestSammler`.
    typealias TagsSammler<T> = SyncTestSammler<T>

    /// Reicht einen Wert in einen `@Sendable`-Rückruf (nur Tests; UserDefaults ist thread-sicher).
    final class TagsKasten<T>: @unchecked Sendable {
        let wert: T
        init(_ w: T) { wert = w }
    }

    /// Erfundene Texte (Namen, Orte, Zahlen sind frei erfunden).
    enum TagsTestdaten {
        static let angebot = "Angebot Corporate Design\n\nDas Angebot für die Bäckerei Müller in Ottweiler umfasst ein neues Logo, eine Farbpalette und die Gestaltung der Brötchentüten. Die Bäckerei erhält das Angebot am Dienstag."
        static let styleguide = "Styleguide Marke Rösterei Bergmann\nLogo: Das Logo besteht aus einer Wortmarke und einem Bildzeichen. Rund um das Logo gilt eine Schutzzone von der halben Logohöhe. Farben: Hauptfarbe ist ein warmes Braun, ergänzt durch Cremeweiß und ein sattes Orange als Akzent. Typografie: Für Überschriften verwenden wir die Schrift Space Grotesk, für Fließtext die Source Serif."
        static let protokoll = "Protokoll Kick-off Website-Relaunch Landkreis Neunkirchen\nBesprochen wurden die Ziele des Relaunchs: Barrierefreiheit, mobile Nutzung und eine klare Navigation. Die bisherige Seite enthält über 600 Unterseiten, von denen etwa ein Drittel veraltet ist. Als nächster Schritt erstellt die Redaktion eine Inhaltsübersicht. Die Gestaltung liefert bis Ende des Monats erste Wireframes."
        static let presse = "Pressemitteilung\nNeue Ausstellung im Saarlandmuseum eröffnet\nDas Saarlandmuseum zeigt ab Samstag die Ausstellung mit Fotografien aus fünf Jahrzehnten. Die Direktorin würdigte bei der Eröffnung die Arbeit der beteiligten Künstlerinnen und Künstler. Zu sehen sind rund 120 Arbeiten, darunter Porträts, Landschaften und Architekturaufnahmen."
        static let alle = [angebot, styleguide, protokoll, presse]
    }

    // MARK: Folgefehler (setzeTags und der Volltext)

    private static func tagsFolgefehlerPruefung() async -> String? {
        await basisTestordner("tags-praefix") { ordner in
            let url = ordner.appendingPathComponent("Fundus.db")
            guard let a = try? testAblage(url), let sicht = try? Datenbank(pfad: url.path) else { return "Testbibliothek nicht angelegt" }
            var f: [String] = []
            func volltext(_ id: Int) -> (name: String, inhalt: String)? {
                sicht.lies("SELECT name,inhalt FROM volltext WHERE rowid=?", [.ganz(id)]) { ($0.text(0), $0.text(1)) }.first.map { (name: $0.0, inhalt: $0.1) }
            }
            func spalte(_ id: Int, _ name: String) -> String? { sicht.lies("SELECT \(name) FROM eintrag WHERE id=?", [.ganz(id)]) { $0.text(0) }.first }
            func findet(_ wort: String, _ id: Int) async -> Bool { (await a.suche(wort))?.contains(id) == true }
            // Anfangs-Tags absichtlich mit zerlegtem Umlaut (u + U+0308): Der Tausch ist byte-genau, nicht Unicode-äquivalent.
            let ocr = "Scan Rechnung Zebrastreifen Wortlaut aus der Texterkennung"
            let id = await a.semantikTestKarte(name: "scan.png", endung: "png", tags: "alpha Mu\u{0308}ller", text: ocr)
            if volltext(id)?.inhalt != "alpha Mu\u{0308}ller\n" + ocr { f.append("Ausgangslage: Volltext ≠ Tags + Text") }
            sicht.schreibe("UPDATE eintrag SET indiziert=0 WHERE id=?", [.ganz(id)])   // soll der Tausch nicht anfassen
            // 1. Tags ändern: Präfix neu, OCR-Text bleibt, Name bleibt
            if await a.setzeTags(id, "gamma Köln") != true { f.append("setzeTags meldet: Volltext passt nicht") }
            if volltext(id)?.inhalt != "gamma Köln\n" + ocr || volltext(id)?.name != "scan.png" { f.append("Volltext nach dem Tausch: \(String(describing: volltext(id)))") }
            if spalte(id, "tags") != "gamma Köln" { f.append("Spalte tags nicht gesetzt") }
            if spalte(id, "indiziert") != "0" { f.append("indiziert wurde angefasst") }
            let (oc, neu, alt) = (await findet("Zebrastreifen", id), await findet("Köln", id), await findet("alpha", id))
            if !oc || !neu || alt { f.append("Suche: OCR-Wort \(oc), neues Tag \(neu), altes Tag \(alt) (erwartet true, true, false)") }
            if !(await a.globalSuche("gamma")).contains(where: { $0.id == id }) { f.append("globalSuche findet das neue Tag nicht") }
            // 2. Alle Tags entfernen: nur der Text bleibt
            if await a.setzeTags(id, "") != true || volltext(id)?.inhalt != ocr { f.append("Tags leeren: \(String(describing: volltext(id)?.inhalt))") }
            let (altesTag, ocrWort) = (await findet("gamma", id), await findet("Zebrastreifen", id))
            if altesTag || !ocrWort { f.append("nach dem Leeren: altes Tag findbar oder OCR-Wort weg") }
            // 3. Von leer auf Tags: Präfix wird vorangestellt, wie `anreichern` es täte
            if await a.setzeTags(id, "delta") != true || volltext(id)?.inhalt != "delta\n" + ocr { f.append("leer → Tags: \(String(describing: volltext(id)?.inhalt))") }
            // 4. Gleiche Tags noch einmal: nichts ändert sich
            if await a.setzeTags(id, "delta") != true || volltext(id)?.inhalt != "delta\n" + ocr { f.append("gleiche Tags: Volltext verändert") }
            // 5. Nicht passender Präfix (hier: Volltext ohne die Tags, wie nach einem Undo): bleibt unberührt, Aufrufer erfährt es
            await a.setzeInhalt(id, name: "scan.png", inhalt: "Anderer Text ohne Tags")
            if await a.setzeTags(id, "epsilon") != false || volltext(id)?.inhalt != "Anderer Text ohne Tags" { f.append("unsynchroner Präfix: \(String(describing: volltext(id)?.inhalt))") }
            if spalte(id, "tags") != "epsilon" { f.append("unsynchroner Präfix: Spalte tags nicht gesetzt") }
            // 6. Karte ohne Volltextzeile (noch nicht indiziert) und unbekannte Karte: false, keine Zeile entsteht
            guard let w = await a.fuegeWeblink(adresse: "https://beispiel.invalid", titel: "Beispiel", x: 0, y: 0) else { return "Weblink nicht angelegt" }
            if await a.setzeTags(w.id, "web") != false || volltext(w.id) != nil || spalte(w.id, "tags") != "web" { f.append("Karte ohne Volltext: Zeile entstanden oder Tags nicht gesetzt") }
            if await a.setzeTags(99_999, "x") != false || volltext(99_999) != nil { f.append("unbekannte Karte: Zeile entstanden") }
            // 7. Das Geschriebene ist kein Müll: Integrität der Datenbank
            if let meldung = tagsIntegritaet(ordner) { f.append(meldung) }
            return f.isEmpty ? nil : f.joined(separator: "; ")
        }
    }

    // MARK: Regeln (rein, ohne Datenbank)

    private static func tagsRegelPruefung() -> String? {
        var f: [String] = []
        for roh in ["Corporate Design", "#Plakat", "Müller & Söhne", "Sonnen\u{00AD}untergang", "Rot\nBlau"] {
            guard let t = TagKandidaten.token(roh), Eintrag.zerlegeTags(t) == [t] else { f.append("„\(roh)“ ergibt kein einzelnes Tag"); continue }
        }
        if TagKandidaten.token("x") != nil || TagKandidaten.token("123") != nil { f.append("zu kurze/zahlenlose Tags müssen entfallen") }
        let k = { (t: String, s: Double, q: String) in TagKandidaten.Kandidat(tag: t, score: s, quelle: q) }
        let b = TagKandidaten.bereinige([k("logo", 0.5, "text"), k("Logo", 0.9, "bild"), k("Strand", 0.4, "bild"), k("Rot", 0.3, "farbe")],
                                        vorhanden: ["strand"], abgelehnt: ["ROT"])
        if b.map({ $0.tag }) != ["Logo"] { f.append("Bereinigung: erwartet [Logo], bekam \(b.map { $0.tag })") }
        let viele = (0..<20).map { k("Wort\($0)", Double($0) / 20, "text") }
        if TagKandidaten.bereinige(viele, vorhanden: [], maximal: 5).count != 5 { f.append("maximal wird nicht eingehalten") }
        let w = Set(TagSchluesselwoerter.extrahiere(text: TagsTestdaten.angebot, haeufigkeit: .init()).map { $0.wort.lowercased() })
        if !(w.contains("bäckerei") && w.contains("farbpalette")) || w.contains("das") || w.contains("für") { f.append("Schlüsselwörter: \(w.sorted())") }
        if !TagSchluesselwoerter.extrahiere(text: "", haeufigkeit: .init()).isEmpty { f.append("leerer Text ergibt Schlüsselwörter") }
        if !TagSchluesselwoerter.extrahiere(text: "ÜBERSCHRIFT IN GROSSBUCHSTABEN ÜBER DEM GANZEN TEXT HINWEG", haeufigkeit: .init()).isEmpty { f.append("Versalien ergeben Schlüsselwörter") }
        for (r, g, bl, soll) in [(220.0, 30.0, 30.0, "rot"), (30.0, 160.0, 60.0, "grün"), (30.0, 80.0, 200.0, "blau"), (255.0, 215.0, 0.0, "gelb"),
                                 (10.0, 10.0, 10.0, "schwarz"), (250.0, 250.0, 250.0, "weiß")] {
            let ist = TagFarben.farbname(r: r, g: g, b: bl)
            if ist != soll { f.append("Farbname (\(r),\(g),\(bl)) → \(ist), erwartet \(soll)") }
        }
        // Farben als Tags: bunt ab 12 % (höchstens zwei), neutral nur bei ≥ 70 % und nichts Buntem
        func tags(_ l: [(String, Double)]) -> [String] { TagKandidaten.aus(farben: l.map { TagFarben.Farbe(name: $0.0, anteil: $0.1) }).map { $0.tag } }
        if tags([("rot", 0.5), ("blau", 0.3), ("grün", 0.15)]) != ["rot", "blau"] { f.append("Farb-Tags: höchstens zwei bunte, größte zuerst") }
        if tags([("weiß", 0.79), ("grün", 0.2)]) != ["grün"] { f.append("Farb-Tags: Weiß neben Grün muss entfallen") }
        if tags([("weiß", 0.5), ("grau", 0.3)]) != [] || tags([("weiß", 0.8)]) != ["weiß"] { f.append("Farb-Tags: neutral nur bei ≥ 70 %") }
        if tags([("rot", 0.05)]) != [] { f.append("Farb-Tags: unter 12 % kein Tag") }
        return f.isEmpty ? nil : f.joined(separator: "; ")
    }

    // MARK: Speicher

    private static func tagsSpeicherPruefung(_ u: TagsUmgebung) async -> String? {
        var f: [String] = []
        let (a, sicht) = (u.a, u.sicht)
        let k1 = await a.semantikTestKarte(name: "Karte1.pdf", tags: "Alt", text: TagsTestdaten.angebot)
        let k2 = await a.semantikTestKarte(name: "Karte2.pdf", text: TagsTestdaten.styleguide)
        // Lesen legt nie Tabellen an
        _ = await (a.tagsVorschlaege(k1), a.tagsAbgelehnt(k1), a.tagsBeschreibung(k1), a.tagsZaehle(stufe: "text", signatur: "x"), a.tagsVektor(k1), a.tagsAehnliche(zu: k1, revision: 2))
        _ = await a.tagsLoescheSeite(10, behalteAblehnungen: false)
        if tagsTabellen.contains(where: { tagsTabelleDa(sicht, $0) }) { f.append("Lesen/Löschen hat Tabellen angelegt") }
        // Schreiben legt alle vier Tabellen an und ersetzt die Vorschläge der Quelle
        let kand = { (t: String, s: Double, q: String) in TagKandidaten.Kandidat(tag: t, score: s, quelle: q) }
        var erg = TagAnalyse.Ergebnis()
        erg.vorschlaege["text"] = [kand("Logo", 0.9, "text"), kand("Angebot", 0.7, "text")]
        erg.beschreibung = ("Ein Angebot für ein Logo.", "extraktiv")
        let ok = await a.tagsSpeichereErgebnis(k1, stufe: "text", signatur: TagAnalyse.signaturText, texthash: "h1", ergebnis: erg)
        if !ok || !tagsTabellen.allSatisfy({ tagsTabelleDa(sicht, $0) }) { f.append("Schreiben: ok \(ok), Tabellen \(tagsTabellen.map { tagsTabelleDa(sicht, $0) })") }
        let v1 = (await a.tagsVorschlaege(k1)).map { $0.tag }
        if v1 != ["Logo", "Angebot"] { f.append("Vorschläge nach dem Speichern: \(v1)") }
        // Ablehnen (andere Schreibweise): weg und bleibt weg, auch bei Neuanalyse und aus anderer Quelle
        await a.tagsLehneAb(k1, tag: "logo")
        let (v2, abg) = ((await a.tagsVorschlaege(k1)).map { $0.tag }, await a.tagsAbgelehnt(k1))
        if v2 != ["Angebot"] || abg != ["logo"] { f.append("nach dem Ablehnen: \(v2), abgelehnt \(abg)") }
        erg.vorschlaege["text"] = [kand("Logo", 0.95, "text"), kand("Plakat", 0.5, "text")]
        await a.tagsSpeichereErgebnis(k1, stufe: "text", signatur: TagAnalyse.signaturText, texthash: "h2", ergebnis: erg)
        let v3 = (await a.tagsVorschlaege(k1)).map { $0.tag }
        if v3 != ["Plakat"] { f.append("Neuanalyse: erwartet [Plakat], bekam \(v3)") }
        var bildErg = TagAnalyse.Ergebnis()
        bildErg.vorschlaege["bild"] = [kand("LOGO", 0.99, "bild"), kand("Strand", 0.6, "bild")]
        await a.tagsSpeichereErgebnis(k1, stufe: "bild", signatur: TagAnalyse.signaturBild, ergebnis: bildErg)
        let v4 = Set((await a.tagsVorschlaege(k1)).map { $0.tag })
        if v4 != ["Plakat", "Strand"] { f.append("andere Quelle: abgelehntes Logo kam zurück oder fehlt etwas: \(v4.sorted())") }
        // Ablehnung eines Tags, das gar nicht vorgeschlagen war
        await a.tagsLehneAb(k1, tag: "Fremd")
        erg.vorschlaege["text"] = [kand("fremd", 0.8, "text")]
        await a.tagsSpeichereErgebnis(k1, stufe: "text", signatur: TagAnalyse.signaturText, texthash: "h3", ergebnis: erg)
        if (await a.tagsVorschlaege(k1)).contains(where: { $0.tag.lowercased() == "fremd" }) { f.append("vorab Abgelehntes wurde vorgeschlagen") }
        // Analysestand: aktuell, andere Version, geänderte Datei
        func offen(_ signatur: String) async -> [Int] { (await a.tagsOffene(stufe: "text", signatur: signatur, limit: 50, ohne: [])).map { $0.id } }
        let (o1, o2) = (await offen(TagAnalyse.signaturText), await offen("text-v2"))
        if o1 != [k2] || o2 != [k1, k2] { f.append("Warteschlange: aktuell \(o1), andere Version \(o2)") }
        sicht.schreibe("UPDATE eintrag SET datei_geaendert=123 WHERE id=?", [.ganz(k1)])
        let o3 = await offen(TagAnalyse.signaturText)
        if o3 != [k1, k2] { f.append("Warteschlange nach Dateiänderung: \(o3)") }
        let (ak, ve) = (await a.tagsIstAktuell(k1, stufe: "text", signatur: TagAnalyse.signaturText), await a.tagsIstAktuell(k2, stufe: "text", signatur: TagAnalyse.signaturText))
        if ak || ve { f.append("tagsIstAktuell: geänderte Datei \(ak), nie analysiert \(ve)") }
        // Vektor: Rundlauf als BLOB (768 × Float32 = 3072 Byte), mit Revision
        let vektor = (0..<768).map { Float($0) / 768 }
        var vErg = TagAnalyse.Ergebnis(); vErg.vektor = vektor
        await a.tagsSpeichereErgebnis(k1, stufe: "bild", signatur: TagAnalyse.signaturBild, ergebnis: vErg)
        let roh = sicht.lies("SELECT length(vektor), typeof(vektor), revision FROM tag_bildvektor WHERE eintrag_id=?", [.ganz(k1)]) { ($0.ganz(0), $0.text(1), $0.ganz(2)) }.first
        let zurueck = await a.tagsVektor(k1)
        if roh?.0 != 3072 || roh?.1 != "blob" || roh?.2 != TagAnalyse.vektorRevision || zurueck?.vektor != vektor || zurueck?.revision != TagAnalyse.vektorRevision {
            f.append("Vektor-BLOB: \(String(describing: roh)), Rundlauf gleich: \(zurueck?.vektor == vektor)")
        }
        // Cascade: Karte löschen räumt alle vier Tabellen auf; Undo (gleiche ID) → Karte steht wieder in der Warteschlange, ohne Altlasten
        func zeilen(_ id: Int) -> Int { tagsTabellen.reduce(0) { $0 + tagsZahl(sicht, "SELECT COUNT(*) FROM \($1) WHERE eintrag_id=\(id)") } }
        let vorLoeschen = zeilen(k1)
        await a.entferne(k1)
        let nachLoeschen = zeilen(k1)
        if vorLoeschen < 6 || nachLoeschen != 0 { f.append("Cascade: \(vorLoeschen) Zeilen davor, \(nachLoeschen) danach") }
        await a.semantikTestKarte(id: k1, name: "Karte1.pdf", tags: "Alt", text: TagsTestdaten.angebot)
        let (nachUndo, wieder) = (zeilen(k1), await offen(TagAnalyse.signaturText))
        if nachUndo != 0 || !wieder.contains(k1) { f.append("Undo der Löschung: \(nachUndo) Altzeilen, Warteschlange \(wieder)") }
        // Karte, die es nicht gibt: nichts geschrieben, kein Fehler
        let fehlt = await a.tagsSpeichereErgebnis(99_999, stufe: "text", signatur: "x", ergebnis: erg)
        let fehltAb = await a.tagsLehneAb(99_999, tag: "x")
        if fehlt || fehltAb || tagsZahl(sicht, "SELECT COUNT(*) FROM tag_vorschlag WHERE eintrag_id=99999") != 0 { f.append("fehlende Karte: geschrieben") }
        if let meldung = tagsIntegritaet(u.ordner) { f.append(meldung) }
        return f.isEmpty ? nil : f.joined(separator: "; ")
    }

    // MARK: Aus (Standard)

    /// Treffer der gewöhnlichen Suche für ein paar Wörter – muss vor und nach jeder Arbeit dieses Pakets gleich sein.
    static func tagsSuchstand(_ a: Ablage) async -> [String] {
        var r: [String] = []
        for q in ["Angebot", "Bäckerei", "Logo", "Styleguide", "zzzunbekannt"] { r.append(q + "=" + ((await a.suche(q)) ?? []).sorted().map(String.init).joined(separator: ",")) }
        return r
    }

    private static func tagsAusPruefung(_ u: TagsUmgebung) async -> String? {
        var f: [String] = []
        let (a, d, sicht) = (u.a, u.d, u.sicht)
        let id = await a.semantikTestKarte(name: "Karte.pdf", tags: "Kunde", text: TagsTestdaten.angebot)
        let vorher = await tagsSuchstand(a)
        if d.irgendeineStufeAktiv { f.append("Stufe ohne Zutun an") }
        for s in Tagassistent.Stufe.allCases where UserDefaults.standard.bool(forKey: s.schluessel) { f.append("Standard-Einstellungen: Stufe \(s.rawValue) steht an") }
        await d.starteTagPflege(pause: .zero)
        let laeuftAus = await d.laeuft
        await d.warteAufPflege()
        await d.aktualisiere(karte: id)
        let (v, b, ue, vw, ak, fo) = (await d.vorschlaege(fuer: id), await d.beschreibung(fuer: id), await d.uebernehme(karte: id, tag: "Neu"),
                                      await d.verwirf(karte: id, tag: "Neu"), await d.aehnlicheKarten(zu: id), await d.fortschritt())
        if laeuftAus || !v.isEmpty || b != nil || ue != nil || vw || !ak.isEmpty { f.append("Funktion ohne Schalter hat gewirkt: läuft \(laeuftAus), Vorschläge \(v.count), Beschreibung \(b != nil), übernommen \(ue != nil), verworfen \(vw)") }
        if fo.laeuft || fo.text != .init(erledigt: 0, gesamt: 0) || fo.bild != fo.text || fo.ki != fo.text { f.append("Fortschritt ohne Schalter: \(fo)") }
        if tagsTabellen.contains(where: { tagsTabelleDa(sicht, $0) }) { f.append("Tabelle angelegt, obwohl alles aus ist") }
        if await a.tagsVon(id) != "Kunde" { f.append("Tags der Karte verändert") }
        if await tagsSuchstand(a) != vorher { f.append("Volltextsuche hat sich verändert") }
        // löschen und neu berechnen ohne Schalter: auch das legt nichts an
        await d.loescheAlles(); await d.berechneNeu()
        let laeuftNoch = await d.laeuft
        if tagsTabellen.contains(where: { tagsTabelleDa(sicht, $0) }) || laeuftNoch { f.append("loescheAlles/berechneNeu ohne Schalter hat gewirkt") }
        return f.isEmpty ? nil : f.joined(separator: "; ")
    }

    // MARK: Pflege (Text)

    private static func tagsPflegePruefung(_ u: TagsUmgebung) async -> String? {
        var f: [String] = []
        let (a, d, sicht) = (u.a, u.d, u.sicht)
        var ids: [Int] = []
        for i in 0..<6 { ids.append(await a.semantikTestKarte(name: "Dok\(i).pdf", tags: i == 0 ? "Logo" : "", text: TagsTestdaten.alle[i % 4] + " Nr \(i)")) }
        // nicht analysierbar: Weblink (auch mit Volltext), defekte Karte, Karte ohne Volltext
        guard let web = await a.fuegeWeblink(adresse: "https://beispiel.invalid", titel: "Beispiel Seite", x: 0, y: 0) else { return "Weblink nicht angelegt" }
        await a.setzeInhalt(web.id, name: "Beispiel Seite", inhalt: "https://beispiel.invalid Beispiel Seite")
        let defekt = await a.semantikTestKarte(name: "Weg.pdf", text: TagsTestdaten.angebot)
        await a.setzeZustand(defekt, "defekt")
        let ohneText = await a.semantikTestKarte(name: "Leer.pdf", text: TagsTestdaten.angebot)
        sicht.schreibe("DELETE FROM volltext WHERE rowid=?", [.ganz(ohneText)])
        func abzug() -> [String] {
            sicht.lies("SELECT e.id, e.tags, e.indiziert, v.name, v.inhalt FROM eintrag e LEFT JOIN volltext v ON v.rowid=e.id ORDER BY e.id") {
                "\($0.ganz(0))|\($0.text(1))|\($0.ganz(2))|\($0.textOpt(3) ?? "-")|\($0.textOpt(4) ?? "-")"
            }
        }
        let vorher = abzug()
        let melder = TagsSammler<TagFortschritt>()
        await d.beobachteFortschritt { melder.add($0) }
        let t0 = DispatchTime.now().uptimeNanoseconds
        await d.starteTagPflege(pause: .zero)
        await d.warteAufPflege()
        tagsMessung(String(format: "Textstufe: 6 Karten in %.0f ms (%.0f ms je Karte, mit Aufbau der Häufigkeitstabelle)", semantikMs(t0), semantikMs(t0) / 6))
        let analysiert = sicht.lies("SELECT eintrag_id FROM tag_analysestand WHERE quelle='text' ORDER BY eintrag_id") { $0.ganz(0) }
        if analysiert != ids { f.append("analysiert: \(analysiert), erwartet \(ids)") }
        let bearbeitet1 = await d.bearbeitet
        if bearbeitet1["text"] != 6 { f.append("bearbeitet: \(bearbeitet1)") }
        if abzug() != vorher { f.append("die Analyse hat Tags, Volltext oder indiziert verändert") }
        // Vorschläge und Beschreibung
        let v0 = (await d.vorschlaege(fuer: ids[0])).map { $0.tag.lowercased() }
        if !v0.contains("bäckerei") || v0.contains("logo") { f.append("Vorschläge der Angebotskarte: \(v0) (Bäckerei erwartet, das vergebene Tag Logo nicht)") }
        let b0 = await d.beschreibung(fuer: ids[0])
        if b0 == nil || b0?.ki != false || b0?.kennzeichnung != nil || (b0?.text.count ?? 999) > 240 { f.append("Beschreibung der Angebotskarte: \(String(describing: b0))") }
        let v0klein = (await d.vorschlaege(fuer: ids[0], maximal: 2)).count
        if v0klein != 2 { f.append("maximal = 2 ergab \(v0klein)") }
        let vWeb = await d.vorschlaege(fuer: web.id), bWeb = await d.beschreibung(fuer: web.id)
        if !vWeb.isEmpty || bWeb != nil { f.append("Weblink wurde analysiert") }
        // Fortschritt
        let alle = melder.alle
        if alle.count < 2 || alle.last?.laeuft != false || alle.last?.text != .init(erledigt: 6, gesamt: 6) || !alle.contains(where: { $0.laeuft }) { f.append("Fortschritt: \(alle.map { "\($0.laeuft ? "l" : "x"):\($0.text.erledigt)/\($0.text.gesamt)" })") }
        // zweiter Lauf ohne Arbeit
        let berechnet1 = sicht.lies("SELECT eintrag_id, berechnet FROM tag_analysestand WHERE quelle='text' ORDER BY eintrag_id") { ($0.ganz(0), $0.komma(1)) }
        await d.starteTagPflege(pause: .zero)
        await d.warteAufPflege()
        let berechnet2 = sicht.lies("SELECT eintrag_id, berechnet FROM tag_analysestand WHERE quelle='text' ORDER BY eintrag_id") { ($0.ganz(0), $0.komma(1)) }
        let bearbeitet2 = await d.bearbeitet["text"]
        if berechnet1.map({ $0.1 }) != berechnet2.map({ $0.1 }) || bearbeitet2 != 6 { f.append("zweiter Lauf hat Arbeit gefunden") }
        // Schalter aus während der Arbeit: nach der dritten fertigen Karte ist Schluss; Einschalten macht ohne Doppelarbeit weiter
        await d.loescheAlles()
        let fertig = TagsSammler<Int>()
        let schalter = TagsKasten(u.einstellungen)
        await d.beobachteKarten(takt: .zero) { ids in ids.sorted().forEach { fertig.add($0) }; if fertig.alle.count == 3 { schalter.wert.set(false, forKey: Tagassistent.schluesselText) } }
        await d.starteTagPflege(pause: .zero)
        await d.warteAufPflege()
        let nachAus = sicht.lies("SELECT eintrag_id, berechnet FROM tag_analysestand WHERE quelle='text' ORDER BY eintrag_id") { ($0.ganz(0), $0.komma(1)) }
        if nachAus.count != 3 || fertig.alle.count != 3 { f.append("Schalter aus: \(nachAus.count) Karten analysiert, \(fertig.alle.count) gemeldet (erwartet 3)") }
        if await d.laeuft { f.append("Analyse läuft nach dem Ausschalten weiter") }
        await d.beobachteKarten(nil)
        await d.setzeAktiv(.text, true)
        await d.warteAufPflege()
        let nachAn = sicht.lies("SELECT eintrag_id, berechnet FROM tag_analysestand WHERE quelle='text' ORDER BY eintrag_id") { ($0.ganz(0), $0.komma(1)) }
        let unveraendert = nachAus.allSatisfy { alt in nachAn.contains { $0.0 == alt.0 && $0.1 == alt.1 } }
        if nachAn.count != 6 || !unveraendert { f.append("nach dem Einschalten: \(nachAn.count) von 6, bereits analysierte Karten neu gerechnet: \(!unveraendert)") }
        // aktualisiere: neuer Text → nur diese Karte wird neu gerechnet; ohne Änderung tut es nichts
        let vorUpdate = sicht.lies("SELECT berechnet FROM tag_analysestand WHERE quelle='text' AND eintrag_id=?", [.ganz(ids[1])]) { $0.komma(0) }.first
        await a.setzeInhalt(ids[1], name: "Dok1.pdf", inhalt: TagsTestdaten.presse + " Neuer Text mit Ausstellung")
        await d.aktualisiere(karte: ids[1])
        let nachUpdate = sicht.lies("SELECT berechnet FROM tag_analysestand WHERE quelle='text' AND eintrag_id=?", [.ganz(ids[1])]) { $0.komma(0) }.first
        let v1 = (await d.vorschlaege(fuer: ids[1])).map { $0.tag.lowercased() }
        if nachUpdate == vorUpdate || !(v1.contains("ausstellung") || v1.contains("saarlandmuseum")) { f.append("aktualisiere: neu gerechnet \(nachUpdate != vorUpdate), Vorschläge \(v1)") }
        await d.aktualisiere(karte: ids[1])
        let nochmal = sicht.lies("SELECT berechnet FROM tag_analysestand WHERE quelle='text' AND eintrag_id=?", [.ganz(ids[1])]) { $0.komma(0) }.first
        if nochmal != nachUpdate { f.append("aktualisiere ohne Änderung hat neu gerechnet") }
        // ausgeschaltet: nichts ist mehr zu sehen, die Daten bleiben aber
        await d.setzeAktiv(.text, false)
        let (unsichtbar, bleibt) = (await d.vorschlaege(fuer: ids[0]), tagsZahl(sicht, "SELECT COUNT(*) FROM tag_vorschlag"))
        if !unsichtbar.isEmpty || bleibt == 0 { f.append("nach dem Ausschalten: \(unsichtbar.count) sichtbar, \(bleibt) gespeichert") }
        if let meldung = tagsIntegritaet(u.ordner) { f.append(meldung) }
        return f.isEmpty ? nil : f.joined(separator: "; ")
    }

    // MARK: Übernehmen und Verwerfen

    private static func tagsUebernehmenPruefung(_ u: TagsUmgebung) async -> String? {
        var f: [String] = []
        let (a, d, sicht) = (u.a, u.d, u.sicht)
        let id = await a.semantikTestKarte(name: "Angebot.pdf", tags: "Kunde", text: TagsTestdaten.angebot)
        let id2 = await a.semantikTestKarte(name: "Styleguide.pdf", text: TagsTestdaten.styleguide)
        let id3 = await a.semantikTestKarte(name: "Presse.pdf", tags: "Alt", text: TagsTestdaten.presse)
        await d.starteTagPflege(pause: .zero)
        await d.warteAufPflege()
        let v = await d.vorschlaege(fuer: id)
        guard v.count >= 3 else { return "zu wenige Vorschläge: \(v.map { $0.tag })" }
        let (erstes, zweites) = (v[0].tag, v[1].tag)
        func volltext(_ i: Int) -> String? { sicht.lies("SELECT inhalt FROM volltext WHERE rowid=?", [.ganz(i)]) { $0.text(0) }.first }
        // Übernehmen: echtes Tag (Normalisierung, Volltext-Präfix, auffindbar); der Vorschlag verschwindet
        let ue = await d.uebernehme(karte: id, tag: erstes)
        if ue?.tags != "Kunde \(erstes)" || ue?.volltextAktuell != true { f.append("übernommen: \(String(describing: ue))") }
        if await a.tagsVon(id) != "Kunde \(erstes)" || volltext(id)?.hasPrefix("Kunde \(erstes)\n") != true { f.append("Tags/Volltext nach dem Übernehmen: \(String(describing: volltext(id)?.prefix(40)))") }
        if (await a.suche(erstes))?.contains(id) != true { f.append("übernommenes Tag nicht auffindbar") }
        let v2 = (await d.vorschlaege(fuer: id)).map { $0.tag }
        if v2.contains(erstes) { f.append("übernommenes Tag wird weiter vorgeschlagen") }
        let ue2 = await d.uebernehme(karte: id, tag: erstes.uppercased())
        if ue2?.tags != "Kunde \(erstes)" { f.append("zweites Übernehmen (andere Schreibweise): \(String(describing: ue2?.tags))") }
        // Verwerfen: weg, auch in anderer Schreibweise
        let vw = await d.verwirf(karte: id, tag: zweites.lowercased())
        let nachVerwerfen = await d.vorschlaege(fuer: id)
        if !vw || nachVerwerfen.contains(where: { $0.tag == zweites }) { f.append("verworfenes Tag wird weiter vorgeschlagen") }
        // Neu berechnen: Abgelehntes bleibt weg, Übernommenes wird nicht als Vorschlag zurückgebracht, der Rest kommt wieder
        await d.berechneNeu(pause: .zero)
        await d.warteAufPflege()
        let v3 = (await d.vorschlaege(fuer: id)).map { $0.tag.lowercased() }
        if v3.contains(zweites.lowercased()) || v3.contains(erstes.lowercased()) || v3.count < 2 { f.append("nach Neuberechnung: \(v3)") }
        // Alles löschen (auch die Ablehnungen): leer, echte Tags bleiben, danach darf es wiederkommen
        await d.loescheAlles()
        let rest = tagsTabellen.reduce(0) { $0 + tagsZahl(sicht, "SELECT COUNT(*) FROM \($1)") }
        let (tagsDanach, laeuftNoch) = (await a.tagsVon(id), await d.laeuft)
        if rest != 0 || tagsDanach != "Kunde \(erstes)" || laeuftNoch { f.append("loescheAlles: \(rest) Zeilen übrig, Tags \(String(describing: tagsDanach))") }
        await d.starteTagPflege(pause: .zero)
        await d.warteAufPflege()
        let v4 = (await d.vorschlaege(fuer: id)).map { $0.tag.lowercased() }
        if !v4.contains(zweites.lowercased()) { f.append("nach „alles löschen“ kam das einst verworfene Tag nicht wieder") }
        // Karte ohne passenden Volltext (nach Undo ohne Tag-Präfix): Tag ist gesetzt, der Volltext aber nicht aktuell – ehrlich gemeldet
        await a.setzeInhalt(id3, name: "Presse.pdf", inhalt: "Text ohne die Tags davor")
        let ue3 = await d.uebernehme(karte: id3, tag: "Neu")
        if ue3?.tags != "Alt Neu" || ue3?.volltextAktuell != false || volltext(id3) != "Text ohne die Tags davor" { f.append("unsynchroner Volltext: \(String(describing: ue3)), Volltext unverändert: \(volltext(id3) == "Text ohne die Tags davor")") }
        // Karte ohne Tags: Präfix wird vorangestellt
        let ue4 = await d.uebernehme(karte: id2, tag: "Marke")
        if ue4?.tags != "Marke" || volltext(id2)?.hasPrefix("Marke\n") != true { f.append("Karte ohne Tags: \(String(describing: ue4)), Volltext beginnt mit \(String(describing: volltext(id2)?.prefix(12)))") }
        // unbekannte Karte
        let weg = await d.uebernehme(karte: 99_999, tag: "x"), wegV = await d.verwirf(karte: 99_999, tag: "x")
        if weg != nil || wegV { f.append("unbekannte Karte: übernommen \(weg != nil), verworfen \(wegV)") }
        return f.isEmpty ? nil : f.joined(separator: "; ")
    }

    // MARK: Ähnliche Karten (Stufe C, ohne Vision)

    /// Deterministischer Vektor aus 768 Werten, L2-normiert; mit `basis` + wenig Rauschen = „fast dasselbe Bild“.
    private static func tagsTestvektor(_ seed: UInt64, basis: [Float]? = nil, rauschen: Float = 0) -> [Float] {
        var z = seed
        func zufall() -> Float {
            z = z &* 6364136223846793005 &+ 1442695040888963407
            return Float(Int64(z >> 11) % 2001) / 1000 - 1
        }
        var v = (0..<768).map { i -> Float in basis.map { $0[i] + rauschen * zufall() } ?? zufall() }
        let n = v.reduce(0) { $0 + $1 * $1 }.squareRoot()
        v = v.map { $0 / n }
        return v
    }

    private static func tagsAehnlichPruefung(_ u: TagsUmgebung) async -> String? {
        var f: [String] = []
        let (a, d, sicht) = (u.a, u.d, u.sicht)
        let basis = tagsTestvektor(1)
        let karten: [(name: String, tags: String, vektor: [Float])] = [
            ("A.jpg", "", basis), ("B.jpg", "Strand Urlaub", tagsTestvektor(2, basis: basis, rauschen: 0.005)), ("C.jpg", "Büro", tagsTestvektor(3)),
            ("D.jpg", "Falsch", basis),
        ]
        var ids: [Int] = []
        for k in karten {
            let id = await a.semantikTestKarte(name: k.name, endung: "jpg", tags: k.tags, text: "")
            ids.append(id)
            var erg = TagAnalyse.Ergebnis(); erg.vektor = k.vektor
            await a.tagsSpeichereErgebnis(id, stufe: "bild", signatur: TagAnalyse.signaturBild, ergebnis: erg)
        }
        let (idA, idB, idC, idD) = (ids[0], ids[1], ids[2], ids[3])
        sicht.schreibe("UPDATE tag_bildvektor SET revision=1 WHERE eintrag_id=?", [.ganz(idD)])   // fremde Revision: nicht vergleichbar
        let roh = await a.tagsAehnliche(zu: idA, revision: TagAnalyse.vektorRevision, maximal: 8, hoechstens: 5)
        if roh.map({ $0.id }) != [idB, idC] || roh[0].distanz > 0.2 || roh[1].distanz < 1 { f.append("Abstände: \(roh.map { "\($0.id):\($0.distanz)" }) (erwartet B nah, C fern, D ausgelassen)") }
        let (nah, kein) = (await d.aehnlicheKarten(zu: idA), await d.aehnlicheKarten(zu: idD))
        if nah != [idB] || !kein.isEmpty { f.append("aehnlicheKarten: \(nah) / \(kein)") }
        let v = await d.vorschlaege(fuer: idA)
        if v.map({ $0.tag }) != ["Strand", "Urlaub"] || v.contains(where: { $0.quelle != "aehnlich" }) { f.append("Tags ähnlicher Karten: \(v.map { "\($0.tag)(\($0.quelle))" })") }
        // vergebenes Tag (andere Schreibweise) und abgelehntes entfallen
        await a.setzeTags(idA, "strand")
        let vw = await d.verwirf(karte: idA, tag: "urlaub")
        let v2 = await d.vorschlaege(fuer: idA)
        if !vw || !v2.isEmpty { f.append("nach Vergeben/Verwerfen: \(v2.map { $0.tag })") }
        // Bildstufe aus (und sonst nichts an): nichts mehr zu sehen
        await d.setzeAktiv(.bild, false)
        let (aus, ausK) = (await d.vorschlaege(fuer: idA), await d.aehnlicheKarten(zu: idA))
        if !aus.isEmpty || !ausK.isEmpty { f.append("Bildstufe aus: weiter sichtbar") }
        return f.isEmpty ? nil : f.joined(separator: "; ")
    }

    // MARK: Leistung

    private static func tagsLeistungPruefung(_ u: TagsUmgebung) async -> String? {
        var f: [String] = []
        let (a, sicht) = (u.a, u.sicht)
        let anzahl = 4_000, offen = 8
        await a.tagsSchemaSicher()
        let vektoren = (0..<50).map { TagBildanalyse.blob(tagsTestvektor(UInt64($0 + 1))) }
        let jetzt = Date().timeIntervalSince1970
        sicht.inTransaktion {
            for i in 1...anzahl {
                // jede 50. Karte trägt das echte Tag „Strand“ und denselben Vektor wie Karte 4000 (Abstand 0)
                sicht.schreibe("INSERT INTO eintrag(id,board_id,pfad,name,endung,kategorie,kommentar,tags,vorschau,indiziert) VALUES(?,1,?,?,'jpg','bild','',?,?,1)",
                               [.ganz(i), .text("/test/\(i).jpg"), .text("Foto \(i).jpg"), .text(i % 50 == 0 && i != anzahl ? "Strand" : ""), .text("\(i).png")])
                sicht.schreibe("INSERT INTO volltext(rowid,name,inhalt) VALUES(?,?,?)", [.ganz(i), .text("Foto \(i).jpg"), .text(TagsTestdaten.alle[i % 4])])
                if i > offen {
                    sicht.schreibe("INSERT INTO tag_analysestand(eintrag_id,quelle,signatur,datei_geaendert,texthash,berechnet) VALUES(?,'text',?,0,'',?)",
                                   [.ganz(i), .text(TagAnalyse.signaturText), .komma(jetzt)])
                    sicht.schreibe("INSERT INTO tag_analysestand(eintrag_id,quelle,signatur,datei_geaendert,texthash,berechnet) VALUES(?,'bild',?,0,'',?)",
                                   [.ganz(i), .text(TagAnalyse.signaturBild), .komma(jetzt)])
                    sicht.schreibe("INSERT INTO tag_vorschlag(eintrag_id,tag,score,quelle,stand) VALUES(?,'Strand',0.9,'bild',?)", [.ganz(i), .komma(jetzt)])
                    sicht.schreibe("INSERT INTO tag_bildvektor(eintrag_id,revision,vektor) VALUES(?,?,?)", [.ganz(i), .ganz(TagAnalyse.vektorRevision), .daten(vektoren[i % 50])])
                }
            }
        }
        func zeit<T>(_ arbeit: () async -> T) async -> (T, Double) {
            let t0 = DispatchTime.now().uptimeNanoseconds
            let r = await arbeit()
            return (r, semantikMs(t0))
        }
        // Warteschlange: nur die offenen, ohne die ganze Bibliothek zu lesen
        let (warteschlange, msOffen) = await zeit { await a.tagsOffene(stufe: "text", signatur: TagAnalyse.signaturText, limit: 20, ohne: []) }
        if warteschlange.map({ $0.id }) != Array(1...offen) { f.append("Warteschlange: \(warteschlange.map { $0.id })") }
        let (zaehler, msZaehle) = await zeit { await a.tagsZaehle(stufe: "bild", signatur: TagAnalyse.signaturBild) }
        if zaehler.moeglich != anzahl || zaehler.erledigt != anzahl - offen { f.append("Zähler: \(zaehler)") }
        // Ähnlichkeit: alle Vektoren lesen und vergleichen (Brute Force)
        let (aehnlich, msAehnlich) = await zeit { await a.tagsAehnliche(zu: anzahl, revision: TagAnalyse.vektorRevision, maximal: 8, hoechstens: 0.55) }
        if aehnlich.count > 8 || aehnlich.contains(where: { $0.id == anzahl || $0.distanz > 0.55 }) { f.append("Ähnlichkeit: \(aehnlich.count) Treffer") }
        let (nachbarn, msNachbarn) = await zeit { await a.tagsNachbarTags(zu: anzahl, revision: TagAnalyse.vektorRevision) }
        // Karten mit demselben Vektor (Abstand 0) tragen „Strand“: Das echte Tag der Nachbarn muss als Vorschlag erscheinen
        if !nachbarn.contains(where: { $0.tag == "Strand" }) { f.append("Nachbar-Tags ohne „Strand“: \(nachbarn.map { $0.tag })") }
        if max(msAehnlich, msNachbarn) > 1500 { f.append(String(format: "Ähnlichkeitssuche zu langsam: %.0f ms", max(msAehnlich, msNachbarn))) }
        // Löschen in Seiten: jeder Aufruf kurz, am Ende nichts mehr da
        var seiten = 0, groessteSeite = 0.0, geloescht = 0
        while seiten < 200 {
            let (n, ms) = await zeit { await a.tagsLoescheSeite(500, behalteAblehnungen: false) }
            if n == 0 { break }
            seiten += 1; geloescht += n; groessteSeite = max(groessteSeite, ms)
        }
        let uebrig = tagsTabellen.reduce(0) { $0 + tagsZahl(sicht, "SELECT COUNT(*) FROM \($1)") }
        if uebrig != 0 || groessteSeite > 500 { f.append(String(format: "Löschen: %d Zeilen übrig, größte Seite %.0f ms", uebrig, groessteSeite)) }
        // Textanalyse: 4 KB und 30.000 Zeichen (Obergrenze der Facade)
        var text4k = "", text30k = ""
        while text4k.count < 4_000 { text4k += TagsTestdaten.alle[text4k.count % 4] + "\n" }
        while text30k.count < TagAnalyse.maxTextZeichen { text30k += TagsTestdaten.alle[text30k.count % 4] + "\n" }
        let (e4, ms4) = await zeit { await Task.detached { TagAnalyse.text(name: "a.pdf", text: text4k, haeufigkeit: .init()) }.value }
        let (e30, ms30) = await zeit { await Task.detached { TagAnalyse.text(name: "b.pdf", text: String(text30k.prefix(TagAnalyse.maxTextZeichen)), haeufigkeit: .init()) }.value }
        if (e4.vorschlaege["text"]?.isEmpty ?? true) || (e30.vorschlaege["text"]?.isEmpty ?? true) || ms30 > 5_000 { f.append(String(format: "Textanalyse: %.0f / %.0f ms", ms4, ms30)) }
        tagsMessung(String(format: "Leistung bei %d Karten: Warteschlange %.1f ms, Zähler %.1f ms, %d Vektoren vergleichen %.0f ms, Nachbar-Tags %.0f ms, Löschen in %d Seiten (%d Zeilen), größte Seite %.0f ms; Textanalyse 4 KB %.0f ms, 30.000 Zeichen %.0f ms",
                              anzahl, msOffen, msZaehle, anzahl - offen, msAehnlich, msNachbarn, seiten, geloescht, groessteSeite, ms4, ms30))
        if let m = tagsIntegritaet(u.ordner) { f.append(m) }
        return f.isEmpty ? nil : f.joined(separator: "; ")
    }
}
#endif
