#if DEBUG
import Foundation

/// Selbsttests des Pakets „Bedeutungssuche“, Teil 2: Qualität (nur Messung), Leistung mit 10.000 Karten, große Texte, Migration einer
/// Kopie der geöffneten Bibliothek. Messwerte stehen als „SELBSTTEST Messung Semantik: …“ im Log (dev-run.sh gibt sie aus).
extension Selbsttests {
    static func gruppeSemantikMessung() {
        semantikRegistriere("Semantik/Qualität (Messung): MRR FTS-UND, FTS-ODER, nur Bedeutung, Hybrid über 28 erfundene Karten und 45 Anfragen") {
            guard await semantikEinbettung.modell() != nil else { return ueberspringe("kein Sprachmodell") }
            return await semantikBibliothek("qualitaet", an: true) { a, d, ids, _ in await semantikQualitaet(a, d, ids) }
        }
        semantikRegistriere("Semantik/Leistung: 10.000 Karten – Abgleichseiten, Laden, Suche unter 50 ms, Pflege blockiert die Ablage nie lange") {
            await semantikLeistung()
        }
        semantikRegistriere("Semantik/Große Texte (Messung): Abgleichseite und Einzelkarte mit 2, 8 und 20 MB Volltext") {
            await semantikGrosseTexte()
        }
        semantikRegistriere("Semantik/Migration: Kopie der geöffneten Bibliothek – Abgleich, Einbettung, Integrität, Zahlen und Volltext unverändert, Original ohne Tabelle vektor", beideModi: true) {
            await semantikMigration()
        }
    }

    // MARK: Qualität

    private static func semantikQualitaet(_ a: Ablage, _ d: Bedeutungssuche, _ ids: [String: Int]) async -> String? {
        var f: [String] = []
        await d.starteSemantikPflege(pause: .zero)
        await d.warteAufPflege()
        let kennung = Dictionary(uniqueKeysWithValues: ids.map { ($0.value, $0.key) })    // Karten-ID → „D01“
        let verfahren = ["FTS-UND", "FTS-ODER", "nur Bedeutung", "Hybrid"]
        var summe: [String: [String: Double]] = [:], anzahl: [String: Int] = [:]           // Typ → Verfahren → Summe der Kehrwerte der Ränge
        for q in SemantikTestdaten.anfragen where q.typ != "N" {
            let relevant = Set(q.relevant)
            func kehrwert(_ liste: [Int]) -> Double { liste.firstIndex { relevant.contains(kennung[$0] ?? "") }.map { 1 / Double($0 + 1) } ?? 0 }
            let und = await a.semantikTestUnd(q.text)
            let gewoehnlich = await a.suche(q.text) ?? []
            if Set(und) != gewoehnlich { f.append("UND-Nachbau weicht von Ablage.suche ab („\(q.text)“)") }
            let oder = await a.semantikRanglisteOder(q.text)
            let bedeutung = (await d.aehnliche(zu: q.text, k: 50) ?? []).map { $0.id }
            let hybrid = (await d.suche(q.text, limit: 50) ?? []).map { $0.eintragID }
            for (name, liste) in zip(verfahren, [und, oder, bedeutung, hybrid]) {
                summe[q.typ, default: [:]][name, default: 0] += kehrwert(liste)
                summe["alle", default: [:]][name, default: 0] += kehrwert(liste)
            }
            anzahl[q.typ, default: 0] += 1
            anzahl["alle", default: 0] += 1
        }
        func zeile(_ typ: String) -> String {
            verfahren.map { String(format: "%@ %.2f", $0, (summe[typ]?[$0] ?? 0) / Double(max(anzahl[typ] ?? 1, 1))) }.joined(separator: " | ")
        }
        semantikMessung("Qualität, MRR über \(anzahl["alle"] ?? 0) Anfragen an 28 erfundene Karten: \(zeile("alle"))   (Recherche: 0.18 | 0.42 | 0.74 | 0.75)")
        for typ in ["P", "W", "E", "M"] { semantikMessung("Qualität Typ \(typ) (\(anzahl[typ] ?? 0) Anfragen): \(zeile(typ))") }
        // Nur eine Beziehung wird erzwungen, kein Mindestwert (der hängt vom Modell auf diesem Mac ab): Der Hybrid darf nicht schlechter sein als die heutige Suche.
        let (und, hybrid) = (summe["alle"]?["FTS-UND"] ?? 0, summe["alle"]?["Hybrid"] ?? 0)
        if hybrid < und { f.append("Hybrid (\(hybrid / Double(max(anzahl["alle"] ?? 1, 1)))) schlechter als FTS-UND") }
        return f.isEmpty ? nil : f.joined(separator: "; ")
    }

    // MARK: Leistung

    private static func semantikPerzentil(_ werte: [Double], _ p: Double) -> Double {
        let s = werte.sorted()
        return s.isEmpty ? 0 : s[min(s.count - 1, Int(Double(s.count) * p))]
    }

    private static func semantikLeistung() async -> String? {
        let modell = await semantikEinbettung.modell()
        let kennung = modell?.kennung ?? "nlctx-test-r1-d512-k1", dim = modell?.dim ?? 512
        return await basisTestordner("sem-gross") { ordner in
            await semantikMitEinstellungen(an: true, in: ordner) { einstellungen in
                let url = ordner.appendingPathComponent("Fundus.db")
                guard let a = try? testAblage(url), let sicht = try? Datenbank(pfad: url.path) else { return "Testbibliothek nicht angelegt" }
                let n = 10_000
                var f: [String] = []
                var t0 = DispatchTime.now().uptimeNanoseconds
                await a.semantikTestFuelle(anzahl: n, modell: kennung, dim: dim)
                let mb = Double((try? FileManager.default.attributesOfItem(atPath: url.path)[.size] as? Int) ?? 0) / 1_048_576
                semantikMessung("Leistung: \(n) Karten (je ≈ 2 KB Volltext, Zufallsvektor dim \(dim)) in \(Int(semantikMs(t0))) ms angelegt, Hauptdatei \(Int(mb)) MB (ohne WAL)")
                // 1) Abgleich in Seiten. Gemessen wird in der Ablage selbst (so lange ist der Actor belegt, ohne Wege zwischen den Threads) und gesamt.
                var seiten: [Double] = [], offen = 0, ab = 0
                t0 = DispatchTime.now().uptimeNanoseconds
                while true {
                    let seite = await a.semantikTestSeite(ab: ab, seite: Semantik.seitenGroesse)
                    seiten.append(seite.ms)
                    guard let letzte = seite.zeilen.last else { break }
                    ab = letzte.id
                    for z in seite.zeilen where Semantik.pruefe(z, modell: kennung).bedarf != .aktuell { offen += 1 }
                }
                semantikMessung(String(format: "Leistung: Abgleich %d Karten in %d Seiten à %d: gesamt %.0f ms (mit Hash und Entscheidung), Belegung der Ablage je Seite Median %.2f / 95 %% %.2f / größte %.2f ms",
                                       n, seiten.count - 1, Semantik.seitenGroesse, semantikMs(t0), semantikPerzentil(seiten, 0.5), semantikPerzentil(seiten, 0.95), seiten.max() ?? 0))
                if offen != 0 { f.append("Abgleich fand \(offen) veraltete Karten in der frisch gefüllten Bibliothek") }
                // Richtwert 20 ms (ein Bild), gemessen etwa 0,1 ms; die Grenze ist 5-fach großzügig, weil die Maschine geteilt ist (gemessen: 7-fach langsamer bei parallelen Builds).
                if (seiten.max() ?? 0) >= 100 { f.append("eine Abgleichseite belegte die Ablage \(Int(seiten.max() ?? 0)) ms (Grenze 100, Richtwert 20)") }
                ab = 0
                // 2) Alle Vektoren laden und die Matrix mit Schwerpunkt bauen
                var ladeZeiten: [Double] = [], zeilen: [(id: Int, daten: Data)] = []
                t0 = DispatchTime.now().uptimeNanoseconds
                while true {
                    let t = DispatchTime.now().uptimeNanoseconds
                    let seite = await a.semantikLadeSeite(modell: kennung, ab: ab, seite: 1000)
                    ladeZeiten.append(semantikMs(t))
                    guard let letzte = seite.last else { break }
                    ab = letzte.id
                    zeilen += seite
                }
                let ids = zeilen.map { $0.id }, matrix = zeilen.flatMap { Semantik.vektor($0.daten, dim: dim) ?? [] }
                let index = SemantikIndex(ids: ids, matrix: matrix, dim: dim)
                let ladeGesamt = semantikMs(t0)
                var rang: [Double] = []
                let probe = semantikZufallsvektor(dim)
                for _ in 0..<15 { let t = DispatchTime.now().uptimeNanoseconds; _ = index.beste(probe, k: Semantik.listenLaenge); rang.append(semantikMs(t)) }
                semantikMessung(String(format: "Leistung: Vektoren laden + Matrix + Schwerpunkt %.0f ms (je Seite à 1000 größter %.1f ms) | Ranking über %d Zeilen (zentriert, Top-%d) Median %.1f ms, größter %.1f ms",
                                       ladeGesamt, ladeZeiten.max() ?? 0, index.ids.count, Semantik.listenLaenge, semantikPerzentil(rang, 0.5), rang.max() ?? 0))
                if index.ids.count != n { f.append("geladen: \(index.ids.count) von \(n) Vektoren") }
                guard modell != nil else {
                    semantikMessung("Leistung: Teile mit Sprachmodell übersprungen (kein Modell auf diesem Mac)")
                    return f.isEmpty ? nil : f.joined(separator: "; ")
                }
                // 3) Pflege über die ganze Bibliothek (alles aktuell) und 40 veraltete Karten, während andere Zugriffe auf die Ablage laufen
                sicht.exec("UPDATE vektor SET quellhash='alt' WHERE eintrag_id <= 40")
                let dienst = Bedeutungssuche(ablage: a, einbettung: semantikEinbettung, einstellungen: einstellungen)
                let wachposten = Task.detached(priority: .userInitiated) { () -> [Double] in
                    var zeiten: [Double] = []
                    while !Task.isCancelled {
                        let t = DispatchTime.now().uptimeNanoseconds
                        _ = await a.alleBoards()
                        zeiten.append(Double(DispatchTime.now().uptimeNanoseconds - t) / 1e6)
                        try? await Task.sleep(for: .milliseconds(2))
                    }
                    return zeiten
                }
                t0 = DispatchTime.now().uptimeNanoseconds
                await dienst.starteSemantikPflege(pause: .milliseconds(1))
                await dienst.warteAufPflege()
                let pflegeDauer = semantikMs(t0)
                wachposten.cancel()
                let wartezeiten = await wachposten.value
                semantikMessung(String(format: "Leistung: Pflege über %d Karten (40 davon neu eingebettet) %.0f ms; währenddessen %d andere Ablage-Aufrufe: Median %.2f / 99 %% %.2f / größter %.2f ms",
                                       n, pflegeDauer, wartezeiten.count, semantikPerzentil(wartezeiten, 0.5), semantikPerzentil(wartezeiten, 0.99), wartezeiten.max() ?? 0))
                if wartezeiten.count < 20 { f.append("Testvoraussetzung: nur \(wartezeiten.count) Zugriffe während der Pflege gemessen") }
                // Erzwungen wird das 99-%-Quantil (Pflege schreibt 40 Vektoren unter ≈ 860 Messungen): eine systematisch lange Belegung fiele auf, ein einzelner Ausreißer des Systems nicht.
                if semantikPerzentil(wartezeiten, 0.99) >= 20 { f.append("die Pflege hielt die Ablage am Stück bis zu \(Int(semantikPerzentil(wartezeiten, 0.99))) ms (99 %, Grenze 20)") }
                let nachPflege = await semantikAbgleich(a, modell: kennung)
                if nachPflege[.neu] != nil || (nachPflege[.aktuell] ?? []).count != n { f.append("nach der Pflege nicht alles aktuell: \(nachPflege.mapValues { $0.count })") }
                if semantikGespeichert(sicht, 1, dim: dim) == nil || semantikGespeichert(sicht, 40, dim: dim) == nil { f.append("neu eingebettete Karten ohne Vektor") }
                // 4) Suche: Gesamtweg (Anfrage einbetten, Matrix, ODER-Volltext, Fusion, Prüfung auf gelöschte Karten), kalt und warm
                let fragen = SemantikTestdaten.anfragen.filter { $0.typ != "N" }.prefix(10).map { $0.text }
                var kalt = 0.0
                if let erste = fragen.first {
                    t0 = DispatchTime.now().uptimeNanoseconds
                    let r = await dienst.suche(erste, limit: 8)
                    kalt = semantikMs(t0)
                    if r?.count != 8 { f.append("kalte Suche lieferte \(r?.count ?? -1) Treffer") }
                }
                var warm: [Double] = [], einbetten: [Double] = [], woerter: [Double] = []
                for _ in 0..<3 {
                    for q in fragen {
                        var t = DispatchTime.now().uptimeNanoseconds
                        _ = await dienst.suche(q, limit: 8)
                        warm.append(semantikMs(t))
                        t = DispatchTime.now().uptimeNanoseconds
                        _ = await semantikEinbettung.vektor(q)
                        einbetten.append(semantikMs(t))
                        t = DispatchTime.now().uptimeNanoseconds
                        _ = await a.semantikRanglisteOder(q)
                        woerter.append(semantikMs(t))
                    }
                }
                semantikMessung(String(format: "Leistung: Suche über %d Karten – kalt (mit Laden der Matrix) %.0f ms | warm Median %.1f / 95 %% %.1f / größter %.1f ms; davon Anfrage einbetten Median %.1f ms, ODER-Volltext Median %.1f / größter %.1f ms",
                                       n, kalt, semantikPerzentil(warm, 0.5), semantikPerzentil(warm, 0.95), warm.max() ?? 0,
                                       semantikPerzentil(einbetten, 0.5), semantikPerzentil(woerter, 0.5), woerter.max() ?? 0))
                // Die Anfrage einbettet das Sprachmodell (läuft teils auf der ANE: auf einer belasteten Maschine 5-fach langsamer, gemessen). Die 50 ms
                // gelten deshalb für den eigenen Anteil (Matrix, ODER-Volltext, Fusion, Prüfung); das Modell hat nur eine großzügige Obergrenze.
                let eigenerAnteil = semantikPerzentil(warm, 0.5) - semantikPerzentil(einbetten, 0.5)
                if eigenerAnteil >= 50 { f.append("warme Suche ohne Einbetten im Median \(Int(eigenerAnteil)) ms (Grenze 50)") }
                if semantikPerzentil(einbetten, 0.5) >= 500 { f.append("Anfrage einbetten im Median \(Int(semantikPerzentil(einbetten, 0.5))) ms (Grenze 500)") }
                // 5) Alles löschen in Seiten à 500: je Aufruf an die Ablage
                var loeschZeiten: [Double] = []
                t0 = DispatchTime.now().uptimeNanoseconds
                while true {
                    let t = DispatchTime.now().uptimeNanoseconds
                    let k = await a.semantikLoescheSeite(500)
                    loeschZeiten.append(semantikMs(t))
                    if k == 0 { break }
                }
                semantikMessung(String(format: "Leistung: alle %d Vektoren löschen in %d Seiten à 500: gesamt %.0f ms, je Ablage-Aufruf Median %.1f / größter %.1f ms",
                                       n, loeschZeiten.count - 1, semantikMs(t0), semantikPerzentil(loeschZeiten, 0.5), loeschZeiten.max() ?? 0))
                if (loeschZeiten.max() ?? 0) >= 100 { f.append("Löschseite belegte die Ablage \(Int(loeschZeiten.max() ?? 0)) ms (Grenze 100, Richtwert 20)") }
                let uebrig = await a.semantikAnzahl()
                if uebrig != 0 { f.append("nach dem Löschen noch \(uebrig) Vektoren") }
                return f.isEmpty ? nil : f.joined(separator: "; ")
            }
        }
    }

    // MARK: Große Texte

    /// Folge pseudozufälliger Wörter aus einem Wortschatz von 4000 Wörtern (festes Startzahl, reproduzierbar).
    private static func semantikGrosserText(megabyte: Int) -> String {
        var zustand: UInt64 = 0x9E37_79B9_7F4A_7C15
        func naechste() -> Int { zustand = zustand &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407; return Int(truncatingIfNeeded: zustand >> 33) }
        let silben = ["ka", "lu", "mo", "ri", "sen", "tal", "bre", "fo", "gi", "han", "wel", "dor", "ste", "pu", "ne", "vi"]
        let wortschatz: [[UInt8]] = (0..<4000).map { _ in
            var w = ""
            for _ in 0..<(2 + naechste() % 3) { w += silben[naechste() % silben.count] }
            return Array((w + " ").utf8)
        }
        var bytes: [UInt8] = []
        bytes.reserveCapacity((megabyte << 20) + 64)
        while bytes.count < megabyte << 20 { bytes.append(contentsOf: wortschatz[naechste() % wortschatz.count]) }
        return String(decoding: bytes, as: UTF8.self)
    }

    private static func semantikGrosseTexte() async -> String? {
        await basisTestordner("sem-text") { ordner in
            guard let a = try? testAblage(ordner.appendingPathComponent("Fundus.db")) else { return "Testbibliothek nicht angelegt" }
            var f: [String] = []
            for k in SemantikTestdaten.karten.prefix(10) { await a.semantikTestKarte(name: k.name, tags: k.tags, kommentar: k.kommentar, text: k.text) }
            var grosse: [(mb: Int, id: Int)] = []
            for mb in [2, 8, 20] {
                let text = semantikGrosserText(megabyte: mb)
                let t = DispatchTime.now().uptimeNanoseconds
                grosse.append((mb, await a.semantikTestKarte(name: "Gross \(mb) MB.txt", endung: "txt", tags: "Bericht", text: text)))
                semantikMessung("Große Texte: \(mb) MB Volltext eingetragen in \(Int(semantikMs(t))) ms")
            }
            for g in grosse {
                var zeiten: [Double] = []
                for _ in 0..<3 {
                    let t = DispatchTime.now().uptimeNanoseconds
                    let karte = await a.semantikKarte(g.id)
                    zeiten.append(semantikMs(t))
                    if karte?.inhalt.count != 2000 { f.append("\(g.mb) MB: Abgleichstext \(karte?.inhalt.count ?? -1) Zeichen statt 2000") }
                }
                let seite = await a.semantikTestSeite(ab: g.id - 1, seite: Semantik.seitenGroesse)
                let seitenZeit = seite.ms
                semantikMessung(String(format: "Große Texte: %d MB – Einzelkarte Median %.1f ms, Abgleichseite ab dieser Karte (Belegung der Ablage) %.1f ms (%d Karten)", g.mb, semantikPerzentil(zeiten, 0.5), seitenZeit, seite.zeilen.count))
                if seitenZeit >= 100 { f.append("\(g.mb) MB Volltext: Abgleichseite belegt die Ablage \(Int(seitenZeit)) ms (Grenze 100, Richtwert 20)") }
            }
            return f.isEmpty ? nil : f.joined(separator: "; ")
        }
    }

    // MARK: Migration

    /// Arbeitet an einer KOPIE der Bibliothek des Laufs (`VACUUM INTO`), nie an der Bibliothek selbst und nie über `kontext.app`.
    /// Gemeldet werden nur Zahlen, keine Inhalte. Ist es keine Demo-Bibliothek (Kopie einer echten), wird nur abgeglichen, nie eingebettet.
    private static func semantikMigration() async -> String? {
        var f: [String] = []
        let tabelleDa = semantikTabelleDa(kontext.db)
        if tabelleDa && !UserDefaults.standard.bool(forKey: Bedeutungssuche.schluesselAktiv) {
            f.append("Bibliothek des Laufs hat eine Tabelle vektor, obwohl die Funktion aus ist")
        }
        let meldung = await basisTestordner("sem-kopie") { ordner in
            await semantikMitEinstellungen(an: true, in: ordner) { einstellungen in
                let ziel = ordner.appendingPathComponent("Fundus.db")
                guard kontext.db.exec("VACUUM INTO '\(ziel.path.replacingOccurrences(of: "'", with: "''"))'") else { return "Kopie nicht angelegt" }
                guard let a = try? testAblage(ziel), let sicht = try? Datenbank(pfad: ziel.path) else { return "Kopie nicht geöffnet" }
                var g: [String] = []
                let vorher = zaehlen(sicht), version = sicht.lies("PRAGMA user_version") { $0.ganz(0) }.first
                let volltextVorher = await semantikVolltextStand(a)
                if semantikTabelleDa(sicht) { g.append("Kopie hatte schon eine Tabelle vektor") }
                let dienst = Bedeutungssuche(ablage: a, einbettung: semantikEinbettung, einstellungen: einstellungen)
                // Eine echte Bibliothek (Kopie) wird nur abgeglichen und geprüft, nie eingebettet; das Einbetten übt die Demo-Bibliothek.
                let echt = DemoBibliothek.erwarteteZahlen(in: kontext.ort) == nil
                let modell = echt ? nil : await semantikEinbettung.modell()
                let stand = await semantikAbgleich(a, modell: modell?.kennung ?? "nlctx-test-r1-d512-k1")
                let offen = stand[.neu]?.count ?? 0, ohneText = stand[.keiner]?.count ?? 0
                var geschrieben = 0
                if modell != nil {
                    await dienst.starteSemantikPflege(pause: .zero)
                    if offen <= 60 {
                        await dienst.warteAufPflege()
                    } else {
                        var gewartet = 0
                        while await a.semantikAnzahl() < 40, gewartet < 600 { try? await Task.sleep(for: .milliseconds(100)); gewartet += 1 }
                        await dienst.stoppeSemantikPflege()
                    }
                    geschrieben = await a.semantikAnzahl()
                    if geschrieben > offen || (offen > 0 && geschrieben == 0) { g.append("Pflege schrieb \(geschrieben) Vektoren bei \(offen) offenen Karten") }
                    let uebrig = (await semantikAbgleich(a, modell: modell?.kennung ?? "")).mapValues { $0.count }[.neu] ?? 0
                    if offen <= 60, uebrig > 2 { g.append("nach der Pflege sind noch \(uebrig) Karten offen") }
                    let treffer = await dienst.suche("Rechnung Angebot Projekt Konzept", limit: 8) ?? []
                    let vorhanden = await a.semantikVorhandene(treffer.map { $0.eintragID })
                    if vorhanden.count != treffer.count { g.append("Treffer verweisen auf fehlende Karten") }
                }
                if zaehlen(sicht) != vorher { g.append("Zahlen der Kopie haben sich geändert: \(zaehlen(sicht)) statt \(vorher)") }
                if sicht.lies("PRAGMA user_version", [], { $0.ganz(0) }).first != version { g.append("user_version hat sich geändert") }
                let pruefung = sicht.lies("PRAGMA integrity_check") { $0.text(0) }
                if pruefung != ["ok"] { g.append("integrity_check der Kopie: \(pruefung.joined(separator: "; "))") }
                if await semantikVolltextStand(a) != volltextVorher { g.append("Volltextsuche hat sich verändert") }
                semantikMessung("Migration (Kopie der Bibliothek des Laufs): \(vorher["eintraege"] ?? 0) Karten, davon \(offen + (stand[.aktuell]?.count ?? 0)) mit verwertbarem Text, \(ohneText) ohne; \(echt ? "echte Bibliothek: nur Abgleich" : modell == nil ? "Sprachmodell fehlt" : "Sprachmodell da"), Vektoren geschrieben \(geschrieben); Tabelle vektor in der Kopie \(semantikTabelleDa(sicht) ? "angelegt" : "nicht angelegt"); integrity_check \(pruefung == ["ok"] ? "ok" : "FEHLER")")
                return g.isEmpty ? nil : g.joined(separator: "; ")
            }
        }
        if let meldung { f.append(meldung) }
        return f.isEmpty ? nil : f.joined(separator: "; ")
    }
}

/// Nur für die Selbsttests der Bedeutungssuche.
extension Ablage {
    /// Die gewöhnliche UND-Suche (wie `suche`), aber nach bm25 geordnet – damit sich die Güte mit einer Rangliste vergleichen lässt.
    func semantikTestUnd(_ text: String) -> [Int] {
        let tokens = text.components(separatedBy: CharacterSet.alphanumerics.inverted).filter { !$0.isEmpty }.map { "\"\($0)\"*" }
        guard !tokens.isEmpty else { return [] }
        return db.lies("SELECT rowid FROM volltext WHERE volltext MATCH ? ORDER BY bm25(volltext) LIMIT 50", [.text(tokens.joined(separator: " "))]) { $0.ganz(0) }
    }

    /// Wie `semantikSeite`, dazu die Rechenzeit, die der Actor für den Aufruf brauchte (ohne Warten, ohne den Rückweg zum aufrufenden Thread
    /// und ohne die Dehnung der Wanduhr auf einer belasteten Maschine; siehe `Selbsttests.rechenzeitMs`).
    func semantikTestSeite(ab: Int, seite: Int) -> (zeilen: [Semantik.Kartenzeile], ms: Double) {
        let t = Selbsttests.rechenzeitMs()
        let zeilen = semantikSeite(ab: ab, seite: seite)
        return (zeilen, Selbsttests.rechenzeitMs() - t)
    }

    /// `anzahl` synthetische Karten (je ≈ 2 KB Volltext aus den erfundenen Texten) mit Zufallsvektor und richtigem Hash, in EINER Transaktion.
    func semantikTestFuelle(anzahl: Int, modell: String, dim: Int) {
        semantikSchemaSicher()
        let quellen = SemantikTestdaten.karten
        db.inTransaktion {
            for i in 1...anzahl {
                let k = quellen[i % quellen.count]
                let voll = (k.tags.isEmpty ? "" : k.tags + "\n") + String(repeating: k.text + " ", count: 6) + "Nr \(i)"
                db.schreibe("INSERT INTO eintrag(id,board_id,pfad,name,endung,kategorie,kommentar,tags,indiziert) VALUES(?,1,?,?,'pdf','pdf',?,?,1)",
                            [.ganz(i), .text("/test/\(i).pdf"), .text(k.name), .text(k.kommentar), .text(k.tags)])
                db.schreibe("INSERT INTO volltext(rowid,name,inhalt) VALUES(?,?,?)", [.ganz(i), .text(k.name), .text(voll)])
                let zeile = Semantik.Kartenzeile(id: i, name: k.name, endung: "pdf", tags: k.tags, kommentar: k.kommentar, inhalt: String(voll.prefix(2000)), modell: nil, quellhash: nil)
                let zufall = Semantik.normiert((0..<dim).map { _ in Double.random(in: -1...1) }) ?? []
                semantikSetzeVektor(i, modell: modell, vektor: zufall, quellhash: Semantik.pruefe(zeile, modell: modell).hash)
            }
        }
    }
}
#endif
