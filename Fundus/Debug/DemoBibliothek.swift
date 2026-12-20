#if DEBUG
import Foundation

/// Synthetische Demo-Bibliothek einer fiktiven Agentur – nur für Testläufe (Debug). Doku: Werkzeuge/LIESMICH.md
/// Aufbau über die ECHTEN `Ablage`-Funktionen (kein rohes SQL), Indizierung wie bei einem Drop
/// (Vorschaubild + Volltext). Alles ist fiktiv, ohne Netz und ohne Zufall: gleiche Reihenfolge = gleiche IDs.
/// Neue Objekte nur ANHÄNGEN (am Ende der jeweiligen Funktion), sonst verschieben sich alle späteren IDs.
enum DemoBibliothek {
    enum Fehler: Error {
        case fremdeBibliothek(String)
        case unvollstaendig([String])
    }

    static let markerName = ".fundus-demo"

    /// Legt die Demo in `ort` an, wenn dort noch keine `Fundus.db` liegt.
    /// Harte Regel: Liegt dort schon eine `Fundus.db` OHNE Marker, wird nichts geschrieben (Fehler).
    @MainActor
    static func erzeugeFallsNoetig(in ort: URL) async throws {
        let fm = FileManager.default
        let dbURL = ort.appendingPathComponent("Fundus.db")
        let marker = ort.appendingPathComponent(markerName)
        if fm.fileExists(atPath: dbURL.path) {
            if fm.fileExists(atPath: marker.path) { return }
            throw Fehler.fremdeBibliothek(ort.path)
        }
        try fm.createDirectory(at: ort, withIntermediateDirectories: true)
        try Data("{}".utf8).write(to: marker)   // ab hier gehört der Ordner der Demo
        let bau = Bau(ort: ort, ablage: try Ablage(dbURL: dbURL))
        try await bau.erzeuge().write(to: marker)   // Marker enthält die erwarteten Zahlen (Selbsttest)
    }

    /// Erwartete Zahlen aus dem Marker (nil = keine Demo-Bibliothek).
    static func erwarteteZahlen(in ort: URL) -> [String: Int]? {
        guard let d = try? Data(contentsOf: ort.appendingPathComponent(markerName)),
              let z = (try? JSONSerialization.jsonObject(with: d)) as? [String: Int], !z.isEmpty else { return nil }
        return z
    }
}

@MainActor
private final class Bau {
    let ort: URL
    let ablage: Ablage
    var dateien: URL { ort.appendingPathComponent("Beispieldateien") }
    var probleme: [String] = []
    var kartenID: [String: Int] = [:]      // Dateiname bzw. Kurzname → ID der Karte auf der Pinnwand
    var offen: [Eintrag] = []              // noch zu indizieren
    var volltext: [Int: String] = [:]      // Karten-ID → indizierter Text (für Duplikate)

    init(ort: URL, ablage: Ablage) { self.ort = ort; self.ablage = ablage }

    func erzeuge() async throws -> Data {
        let t0 = Date()
        func marke(_ was: String) { Entwicklung.logge(String(format: "Demo: %@ nach %.1f s", was, Date().timeIntervalSince(t0))) }
        try DemoDateien.erzeuge(in: dateien)
        marke("Dateien gezeichnet")
        await pinnwand()
        await kampagneObjekte()
        marke("Objekte angelegt")
        await indiziere()
        marke("indiziert")
        await kampagneKarten()
        await defekteKarteMarkieren()
        await streueDatenUndSammlungen()
        _ = await ablage.neuesBoard(name: "Neue Leinwand")
        await kameras()
        await ablage.checkpoint()
        guard probleme.isEmpty else { throw DemoBibliothek.Fehler.unvollstaendig(probleme) }
        let zahlen = await zaehle()
        Entwicklung.logge("Demo-Bibliothek erzeugt: \(zahlen)")
        return try JSONSerialization.data(withJSONObject: zahlen, options: [.sortedKeys])
    }

    // MARK: Board 1 „Pinnwand"

    private func pinnwand() async {
        let b = 1
        await text(b, "Herbst-Kampagne 2026", 0, 0, 600, 64, stil: 2)
        await text(b, "Launch · KW 44", 0, 70, 420, 40, stil: 1, farbe: 1)

        // Obere Reihe: Quellen (Weblinks) und die zugeklappte Mappe „Recherche"
        await weblink("Referenzen Herbstmode", "https://referenzen-herbstmode.example/lookbook-2026",
                      "Inspiration für Bildsprache und Farben.", 660, 0, farbhex: "#FF8A3D")
        await weblink("Kundenportal – Freigaben", "https://portal.modehaus-fernblick.example/freigaben",
                      "Zugang liegt beim Projektleiter.", 900, 0)
        let recherche = await mappe(b, "Recherche", 1160, 30, 420, 340, farbe: 3, symbol: "lightbulb.fill", eingeklappt: true)
        await karte("Notizen_Kickoff.txt", 1190, 90, groesse: (150, 165), tags: "kunde", ordner: recherche)
        await karte("Texte_Webseite.md", 1360, 90, groesse: (150, 165), tags: "web", ordner: recherche)
        await weblink("Altes Wiki (nicht mehr erreichbar)", "https://wiki.atelier-kranich.invalid/herbst", "", 1190, 280, ordner: recherche)

        // Bereiche
        await bereich(b, "Entwürfe", 0, 160, 800, 330, farbe: 1, reihenfolge: 0)
        await bereich(b, "Freigabe", 860, 160, 800, 330, farbe: 2, reihenfolge: 1)
        await bereich(b, "Material", 0, 550, 1660, 600, farbe: 3, reihenfolge: 2)

        // Entwürfe: die Versionsreihe
        await karte("Konzept_v1.pdf", 60, 230, tags: "entwurf kunde", alterTage: 9)
        await karte("Konzept_v2.pdf", 305, 230, tags: "entwurf kunde", kommentar: "Kernbotschaft ergänzt.", alterTage: 3)
        await karte("Konzept_v3.pdf", 550, 230, tags: "entwurf kunde", kommentar: "Kunde mag Variante B beim Plakat.", farbhex: "#E0A431", alterTage: 1)

        // Freigabe
        await karte("Konzept_final.pdf", 920, 230, tags: "freigabe kunde", kommentar: "Mit Frau Brandt abgestimmt, wartet auf Freigabe.",
                    farbe: 2, symbol: "checkmark.circle.fill")
        await karte("Plakat_A3.pdf", 1165, 230, tags: "print freigabe", kommentar: "Druckdaten erst nach Freigabe.",
                    farbe: 3, symbol: "printer.fill")
        await text(b, "Freigabe bis Fr. beim Kunden einholen", 1430, 235, 190, 150, farbe: 3, zettel: true, symbol: "clock.fill")

        // Material: lose Karten links, Mappe „Bildmaterial" rechts
        await karte("Briefing_Kunde.pdf", 60, 610, tags: "kunde", farbe: 1, symbol: "person.fill", alterTage: 20)
        await karte("Altes_Angebot_2024.pdf", 305, 610, tags: "kunde", alterMonate: 14)
        await karte("Layout_Variante_B.pdf", 550, 610, tags: "entwurf print", kommentar: "Datei wurde verschoben, Pfad prüfen.")
        await karte("Angebot_Modehaus.pdf", 60, 860, tags: "kunde print")
        await text(b, "Schrift prüfen: Lora für Headlines, Inter für Fließtext?", 305, 870, 200, 140, farbe: 4, zettel: true)
        await text(b, "- [x] Konzept v3 intern abgenommen\n- [x] Motive gesichtet\n- [ ] Plakat A3: Logo korrigieren\n- [ ] Angebot versenden",
                   550, 860, 220, 190, farbe: 2, zettel: true)

        let bild = await mappe(b, "Bildmaterial", 860, 610, 760, 440, farbe: 1, symbol: "camera.fill")
        let k = (150.0, 165.0)
        await karte("Foto_Schaufenster.jpg", 890, 670, groesse: k, tags: "print", ordner: bild)
        await karte("Moodboard.png", 1065, 670, groesse: k, tags: "entwurf", ordner: bild)
        await karte("Herbstmotiv.jpg", 1240, 670, groesse: k, tags: "print web", kommentar: "Hauptmotiv, Lizenz geklärt.", symbol: "star.fill", ordner: bild)
        await karte("Logo_Entwurf.png", 1415, 670, groesse: k, tags: "entwurf web", kommentar: "Kunde will das Symbol größer.", ordner: bild)
        await karte("titel_final.tif", 890, 855, groesse: k, tags: "web", ordner: bild)
        await karte("banner_web.png", 1065, 855, groesse: k, tags: "web", ordner: bild)
        await karte("Motive_Herbst", 1240, 855, groesse: k, tags: "print", ordner: bild)

        await verbinde(b, "Konzept_v3.pdf", "Konzept_final.pdf", "Basis für")
        await verbinde(b, "Plakat_A3.pdf", "Konzept_final.pdf", "gehört zu")
        await verbinde(b, "Kundenportal", "Konzept_final.pdf", "Feedback")
        await verbinde(b, "Briefing_Kunde.pdf", "Konzept_v1.pdf", "Basis für")
        await verbinde(b, "Herbstmotiv.jpg", "Plakat_A3.pdf", "Motiv für")
    }

    // MARK: Board 2 „Kampagne" (drei Bereiche wie Folien)

    private func kampagneObjekte() async {
        let b = await ablage.neuesBoard(name: "Kampagne")
        for (i, name, farbe) in [(0, "1 Idee", 1), (1, "2 Entwurf", 0), (2, "3 Freigabe", 2)] {
            await bereich(b, name, Double(i) * 1400, 0, 1280, 800, farbe: farbe, reihenfolge: i)
        }
        await text(b, "Idee: Wärme in Schichten", 60, 90, 760, 48, stil: 1)
        await text(b, "Kernbotschaft: Der Herbst fühlt sich warm an – nicht grau.", 830, 200, 280, 170, farbe: 3, zettel: true, groesse: 18)
        await text(b, "Zielgruppe: 30 bis 55 Jahre, stadtnah, qualitätsbewusst.", 60, 560, 700, 70)
        await text(b, "Entwurf: drei Motive im Vergleich", 1460, 90, 800, 48, stil: 1)
        await text(b, "Variante B beim Plakat liegt vorn – der Kunde mag die ruhige Typografie.", 1460, 560, 800, 70)
        await text(b, "Freigabe: alles bereit", 2860, 90, 700, 48, stil: 1)
        await text(b, "Freigabe bis Fr. beim Kunden einholen", 3440, 200, 260, 150, farbe: 3, zettel: true, groesse: 18)
        await text(b, "- [x] Konzept final\n- [x] Plakat A3\n- [ ] Freigabe Frau Brandt\n- [ ] Druckdaten senden", 3440, 380, 260, 200,
                   farbe: 2, zettel: true)
    }

    /// Karten der Kampagne = Duplikate der Pinnwand-Karten (wie „Duplizieren" in der App: gleiche Vorschau, gleicher Volltext).
    private func kampagneKarten() async {
        let b = 2
        let frisch = Dictionary(uniqueKeysWithValues: await ablage.eintraege(board: 1).map { ($0.name, $0) })
        let plan: [(String, Double, Double, Double, Double)] = [
            ("Moodboard.png", 60, 190, 330, 290), ("Herbstmotiv.jpg", 430, 190, 330, 290),
            ("Konzept_v3.pdf", 1460, 190, 240, 290), ("Plakat_A3.pdf", 1740, 190, 240, 290), ("banner_web.png", 2020, 190, 330, 180),
            ("Konzept_final.pdf", 2860, 190, 240, 290), ("Angebot_Modehaus.pdf", 3140, 190, 240, 290)
        ]
        for (name, x, y, w, h) in plan {
            guard let e = frisch[name], let neu = await ablage.dupliziereEintrag(e, board: b, x: x, y: y) else {
                probleme.append("Duplikat \(name)"); continue
            }
            await ablage.setzeKarteOrdner(neu, ordnerID: nil)
            await ablage.setzeGroesse(neu, breite: w, hoehe: h)
            await ablage.setzeInhalt(neu, name: e.name, inhalt: volltext[e.id] ?? "")   // setzt zugleich indiziert=1
        }
    }

    /// Eine Karte, deren Datei es nicht mehr gibt (Zustand „defekt" für den Gesundheits-Check).
    private func defekteKarteMarkieren() async {
        guard let id = kartenID["Layout_Variante_B.pdf"] else { return }
        try? FileManager.default.removeItem(at: dateien.appendingPathComponent("Layout_Variante_B.pdf"))
        await ablage.setzeZustand(id, "defekt")
    }

    /// Startansicht je Leinwand für ein 1440×900-Fenster: alles neben den Bedienleisten (links 210, oben 125, rechts 240 pt).
    private func kameras() async {
        for info in await ablage.alleBoards() {
            let inhalt = await ablage.ladeBoard(info.id)
            let zugeklappt = Set(inhalt.ordner.filter { $0.eingeklappt }.map { $0.id })
            var rects = inhalt.eintraege.filter { $0.ordnerID.map { !zugeklappt.contains($0) } ?? true }
                .map { CGRect(x: $0.x, y: $0.y, width: $0.breite, height: $0.hoehe) }
            rects += inhalt.notizen.map { CGRect(x: $0.x, y: $0.y, width: $0.breite, height: $0.hoehe) }
            rects += inhalt.ordner.map { CGRect(x: $0.x, y: $0.y, width: $0.breite, height: $0.eingeklappt ? 46 : $0.hoehe) }
            rects += inhalt.rahmen.map { CGRect(x: $0.x, y: $0.y, width: $0.breite, height: $0.hoehe) }
            guard let erste = rects.first else { continue }
            var alle = rects.dropFirst().reduce(erste) { $0.union($1) }
            // „Kampagne" ist wie eine Folienreihe gebaut: Startansicht = erste Folie, Überblick per -FundusEinpassen.
            if info.name == "Kampagne", let folie1 = inhalt.rahmen.first { alle = CGRect(x: folie1.x, y: folie1.y, width: folie1.breite, height: folie1.hoehe) }
            let frei = CGRect(x: 210, y: 125, width: 1440 - 210 - 240, height: 868 - 125 - 30)
            let z = min(frei.width / alle.width, frei.height / alle.height, 1)
            await ablage.setzeKamera(board: info.id, zoom: z, x: frei.midX - alle.midX * z, y: frei.midY - alle.midY * z)
        }
    }

    private func zaehle() async -> [String: Int] {
        var z = ["boards": 0, "eintraege": 0, "ordner": 0, "notizen": 0, "verbindungen": 0, "rahmen": 0, "defekt": 0]
        for info in await ablage.alleBoards() {
            let i = await ablage.ladeBoard(info.id)
            z["boards", default: 0] += 1
            z["eintraege", default: 0] += i.eintraege.count
            z["ordner", default: 0] += i.ordner.count
            z["notizen", default: 0] += i.notizen.count
            z["verbindungen", default: 0] += i.verbindungen.count
            z["rahmen", default: 0] += i.rahmen.count
            z["defekt", default: 0] += i.eintraege.filter { $0.defekt }.count
        }
        return z
    }

    // MARK: Indizieren (wie der Drop-Pfad der App, höchstens 3 Karten gleichzeitig)

    /// Spiegelt `AppModell.anreichern` – bei Änderungen dort bitte hier nachziehen.
    private nonisolated static func anreichern(_ e: Eintrag, _ ablage: Ablage, _ vorschau: URL) async -> String {
        let tagText = e.tags.isEmpty ? "" : e.tags + "\n"
        let text: String
        switch e.kategorie {
        case .weblink:
            text = "\(tagText)\(e.name)\n\(e.pfad)\n\(e.kommentar)"
        case .ordnerExtern:
            text = tagText + OrdnerInhalt.indexText(e.url)
        default:
            if let name = await Vorschau.erzeuge(fuer: e.url, id: e.id, ordner: vorschau) { await ablage.setzeVorschau(e.id, name) }
            text = tagText + Textextraktion.text(fuer: e.url, kategorie: e.kategorie, idmlQuelle: e.idmlQuelle, ocr: true)
        }
        await ablage.setzeInhalt(e.id, name: e.name, inhalt: text)
        return text
    }

    private func indiziere() async {
        let vorschau = ort.appendingPathComponent(".vorschau", isDirectory: true)
        let ablage = self.ablage
        var ergebnis: [Int: String] = [:]
        await withTaskGroup(of: (Int, String).self) { gruppe in
            var laufend = 0
            for e in offen {
                if laufend >= 3, let (id, t) = await gruppe.next() { ergebnis[id] = t; laufend -= 1 }
                gruppe.addTask { (e.id, await Bau.anreichern(e, ablage, vorschau)) }
                laufend += 1
            }
            for await (id, t) in gruppe { ergebnis[id] = t }
        }
        volltext = ergebnis
        offen = []
    }

    // MARK: Gestreute Daten und Sammlungen (für Aktivität, Versionen und die Seitenleiste)

    /// Hinzufüge-Daten „vor 12 Tagen“, „vor einem Jahr“ … (die Änderungszeiten stehen schon an den Dateien). Keine neuen Karten: die
    /// Sollzahlen bleiben. Die Demo-Sammlungen legt erst ein Szenario an (`Entwicklung.legeDemoSammlungenAn`): Eine fertige Demo
    /// ohne gespeicherte Sammlungen ist die Voraussetzung des Migrationstests der Logik.
    private func streueDatenUndSammlungen() async {
        for (datei, tage) in [("Konzept_v1.pdf", 12), ("Konzept_v2.pdf", 5), ("Konzept_v3.pdf", 1), ("Briefing_Kunde.pdf", 20), ("Altes_Angebot_2024.pdf", 400)] {
            guard let id = kartenID[datei] else { probleme.append("Datum \(datei)"); continue }
            await ablage.demoSetzeErstellt(id, Date().addingTimeInterval(-Double(tage) * 86_400 - 3_600))
        }
    }

    // MARK: Bausteine

    @discardableResult
    private func karte(_ datei: String, _ x: Double, _ y: Double, board: Int = 1, groesse: (Double, Double)? = nil,
                       tags: String = "", kommentar: String = "", farbe: Int = 0, farbhex: String? = nil, symbol: String = "",
                       ordner: Int? = nil, alterMonate: Int? = nil, alterTage: Int? = nil) async -> Int {
        let url = dateien.appendingPathComponent(datei)
        // VOR dem Einfügen: `fuegeEin` liest das Änderungsdatum. Es steht auch an der Datei selbst (die Leinwand trägt die Zeit beim
        // Öffnen aus der Datei nach – ein nur in der Datenbank gesetzter Wert würde dabei überschrieben).
        if let m = alterMonate {
            let alt = Calendar.current.date(byAdding: .month, value: -m, to: Date()) ?? Date()
            try? FileManager.default.setAttributes([.modificationDate: alt], ofItemAtPath: url.path)
        } else if let t = alterTage {
            try? FileManager.default.setAttributes([.modificationDate: Date().addingTimeInterval(-Double(t) * 86_400 - 3_600)], ofItemAtPath: url.path)
        }
        let istOrdner = (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true
        let neu = istOrdner ? await ablage.fuegeOrdnerReferenz(url: url, board: board, x: x, y: y)
                            : await ablage.fuegeEin(url: url, board: board, x: x, y: y)
        guard var e = neu else { probleme.append("Karte \(datei)"); return 0 }
        if let g = groesse { await ablage.setzeGroesse(e.id, breite: g.0, hoehe: g.1); e.breite = g.0; e.hoehe = g.1 }
        let t = e.tagsNormalisiert(tags)
        if !t.isEmpty { await ablage.setzeTags(e.id, t); e.tags = t }
        if !kommentar.isEmpty { await ablage.setzeKommentar(e.id, kommentar); e.kommentar = kommentar }
        if farbe != 0 { await ablage.setzeFarbe(e.id, farbe); e.farbe = farbe }
        if let h = farbhex { await ablage.setzeFarbhex(e.id, h); e.farbhex = h }
        if !symbol.isEmpty { await ablage.setzeSymbol(e.id, symbol); e.symbol = symbol }
        if let o = ordner { await ablage.setzeKarteOrdner(e.id, ordnerID: o); e.ordnerID = o }
        if let l = Lesezeichen.erzeuge(url) { await ablage.setzeLesezeichen(e.id, l); e.lesezeichen = l }
        offen.append(e)
        kartenID[datei] = e.id
        return e.id
    }

    private func weblink(_ titel: String, _ adresse: String, _ kommentar: String, _ x: Double, _ y: Double,
                         farbhex: String? = nil, ordner: Int? = nil) async {
        guard var e = await ablage.fuegeWeblink(adresse: adresse, titel: titel, kommentar: kommentar, board: 1, x: x, y: y) else {
            probleme.append("Weblink \(titel)"); return
        }
        if let h = farbhex { await ablage.setzeFarbhex(e.id, h); e.farbhex = h }
        if let o = ordner { await ablage.setzeKarteOrdner(e.id, ordnerID: o); e.ordnerID = o }
        offen.append(e)
        kartenID[titel.hasPrefix("Kundenportal") ? "Kundenportal" : titel] = e.id
    }

    private func text(_ board: Int, _ inhalt: String, _ x: Double, _ y: Double, _ breite: Double, _ hoehe: Double,
                      stil: Int = 0, farbe: Int = 0, zettel: Bool = false, groesse: Double? = nil, symbol: String = "") async {
        guard let n = await ablage.fuegeNotiz(board: board, x: x, y: y, zettel: zettel, farbe: farbe) else {
            probleme.append("Notiz \(inhalt.prefix(24))"); return
        }
        await ablage.setzeNotizText(n.id, inhalt)
        await ablage.setzeNotizRahmen(n.id, x: x, y: y, breite: breite, hoehe: hoehe)
        if stil != 0 { await ablage.setzeNotizStil(n.id, stil) }
        if let g = groesse { await ablage.setzeNotizGroesse(n.id, g) }
        if !symbol.isEmpty { await ablage.setzeNotizSymbol(n.id, symbol) }
    }

    private func bereich(_ board: Int, _ name: String, _ x: Double, _ y: Double, _ breite: Double, _ hoehe: Double,
                         farbe: Int, reihenfolge: Int) async {
        let r = await ablage.fuegeRahmen(board: board, name: name, x: x, y: y, breite: breite, hoehe: hoehe,
                                         farbe: farbe, reihenfolge: reihenfolge)
        if r == nil { probleme.append("Bereich \(name)") }
    }

    private func mappe(_ board: Int, _ name: String, _ x: Double, _ y: Double, _ breite: Double, _ hoehe: Double,
                       farbe: Int, symbol: String, eingeklappt: Bool = false) async -> Int {
        guard let o = await ablage.fuegeOrdner(board: board, x: x, y: y) else { probleme.append("Mappe \(name)"); return 0 }
        await ablage.benenneOrdner(o.id, name: name)
        await ablage.setzeOrdnerRahmen(o.id, x: x, y: y, breite: breite, hoehe: hoehe)
        await ablage.setzeOrdnerFarbe(o.id, farbe)
        await ablage.setzeOrdnerSymbol(o.id, symbol)
        if eingeklappt { await ablage.setzeOrdnerEingeklappt(o.id, true) }
        return o.id
    }

    /// Verbindung zwischen zwei Karten (über Datei-/Kurznamen aus `kartenID`).
    private func verbinde(_ board: Int, _ von: String, _ nach: String, _ label: String) async {
        guard let a = kartenID[von], let c = kartenID[nach],
              let v = await ablage.fuegeVerbindung(board: board, von: .karte(a), nach: .karte(c)) else {
            probleme.append("Verbindung \(von) → \(nach)"); return
        }
        await ablage.setzeVerbindungLabel(v.id, label)
    }
}
extension Ablage {
    /// Nur Demo: setzt das Hinzufüge-Datum einer Karte (die Demo streut Daten wie „vor einem Jahr“; `fuegeEin` setzt immer „jetzt“).
    func demoSetzeErstellt(_ id: Int, _ datum: Date) {
        db.schreibe("UPDATE eintrag SET erstellt=? WHERE id=?", [.komma(datum.timeIntervalSince1970), .ganz(id)])
    }
}
#endif
