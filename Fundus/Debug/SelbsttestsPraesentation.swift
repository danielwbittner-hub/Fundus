#if DEBUG
import CoreGraphics
import Foundation

extension Selbsttests {
    static func gruppePraesentation() {
        praesentationLayouts()
        praesentationNummern()
        praesentationZufall()
        praesentationKamera()
        praesentationKameraZufall()
        praesentationUebergang()
        praesentationUebergangZufall()
        praesentationLenkung()
        praesentationAblage()
        praesentationBibliothek()
        praesentationLeistung()
    }

    // MARK: Hilfen

    /// Ein Bereich mit Standardgröße einer Folie (1280 × 800); `reihe` = `reihenfolge` (Standard: die ID).
    nonisolated private static func prR(_ id: Int, _ name: String, _ x: Double, _ y: Double, _ b: Double = 1280, _ h: Double = 800, reihe: Int? = nil) -> Rahmen {
        Rahmen(id: id, name: name, x: x, y: y, breite: b, hoehe: h, farbe: 0, reihenfolge: reihe ?? id)
    }

    /// IDs der Folien in ihrer Reihenfolge; 0 = Ersatzfolie „ganze Leinwand“.
    nonisolated private static func prIDs(_ rahmen: [Rahmen], gesamt: CGRect? = nil) -> [Int] {
        Praesentation.folgen(rahmen: rahmen, gesamt: gesamt).map { $0.rahmenID ?? 0 }
    }

    nonisolated private static func prMische<T>(_ a: [T], _ z: inout SammlungTestZufall) -> [T] {
        var r = a
        for i in stride(from: r.count - 1, to: 0, by: -1) { r.swapAt(i, z.bis(i + 1)) }
        return r
    }

    nonisolated private static func prNahe(_ a: Double, _ b: Double, _ eps: Double = 1e-9) -> Bool { abs(a - b) <= eps * max(1, abs(a), abs(b)) }

    // MARK: Folienfolge: Layouts

    private typealias PrLayout = (titel: String, rahmen: [Rahmen], soll: [Int])

    nonisolated private static func prRaster(_ spalten: Int, _ zeilen: Int, _ ruettel: [Double]) -> [Rahmen] {
        (0..<(spalten * zeilen)).map { i in prR(i + 1, "", Double(i % spalten) * 1400, Double(i / spalten) * 900 + ruettel[i % ruettel.count]) }
    }

    nonisolated private static var prLayouts: [PrLayout] {
        let kleinesRaster = [0.0, 30, -25, 10, -40, 20]
        let grossesRaster = [0.0, 20, -35, 45, -10, 60, -60, 5, 25, -15, 40, -50]
        return [
            ("Raster 3×2", prRaster(3, 2, [0]), [1, 2, 3, 4, 5, 6]),
            ("Raster 3×2 mit Rütteln bis 40 pt", prRaster(3, 2, kleinesRaster), [1, 2, 3, 4, 5, 6]),
            ("Raster 4×3 mit Rütteln bis 60 pt", prRaster(4, 3, grossesRaster), Array(1...12)),
            ("eine Zeile", (0..<5).map { prR($0 + 1, "", Double($0) * 1400, 0) }, [1, 2, 3, 4, 5]),
            ("eine Spalte", (0..<5).map { prR($0 + 1, "", 0, Double($0) * 900) }, [1, 2, 3, 4, 5]),
            ("Treppe nach rechts unten (Stufe 300)", (0..<4).map { prR($0 + 1, "", Double($0) * 1000, Double($0) * 300) }, [1, 2, 3, 4]),
            ("Treppe nach links unten (Stufe 300): von oben nach unten", (0..<4).map { prR($0 + 1, "", 3000 - Double($0) * 1000, Double($0) * 300) }, [1, 2, 3, 4]),
            ("flaches Gefälle nach rechts (Stufe 100)", (0..<4).map { prR($0 + 1, "", Double($0) * 1400, Double($0) * 100) }, [1, 2, 3, 4]),
            // Stufe 100 überdeckt noch 87 %, 75 % und 62 %: die ersten drei sind EINE Zeile (links nach rechts), der vierte beginnt die nächste.
            ("flaches Gefälle nach links (Stufe 100): Zeile von links nach rechts", (0..<4).map { prR($0 + 1, "", 4200 - Double($0) * 1400, Double($0) * 100) }, [3, 2, 1, 4]),
            ("Magazin: hoher Bereich links, drei Bereiche rechts", [prR(1, "", 0, 0, 1000, 2000), prR(2, "", 1100, 0, 1000, 600),
                                                                 prR(3, "", 1100, 700, 1000, 600), prR(4, "", 1100, 1400, 1000, 600)], [1, 2, 3, 4]),
            // Ein hohes Band als Anker (mehr als 3-mal so hoch wie die anderen) zieht nichts in seine Zeile: Die Spalte daneben bleibt von oben nach
            // unten geordnet, auch wenn ihre Linkskanten wackeln (B steht 5 pt links von A), und ein Raster daneben wird zeilenweise gelesen.
            ("hohes Band links, Spalte mit wackelnden Linkskanten rechts", [prR(1, "Agenda", 0, 0, 300, 2000), prR(2, "", 400, 0, 300, 500), prR(3, "", 395, 600, 300, 500),
                                                                           prR(4, "", 402, 1200, 300, 500)], [1, 2, 3, 4]),
            ("hohes Band links neben 3×3-Raster: Raster zeilenweise", [prR(1, "Kapitel", 0, 0, 200, 3300)]
                + (0..<9).map { prR($0 + 2, "", 300 + Double($0 % 3) * 900, Double($0 / 3) * 1100, 800, 1000) }, Array(1...10)),
            ("gemischte Höhen, mittig ausgerichtet", [prR(2, "", 1400, 0), prR(1, "", 0, 250, 1280, 300)], [1, 2]),
            ("breiter Titelbereich über einer Zeile", [prR(1, "", 0, -400, 4000, 300), prR(2, "", 0, 0), prR(3, "", 1400, 0), prR(4, "", 2800, 0)], [1, 2, 3, 4]),
            ("teilweise überlappend: alle bleiben", [prR(1, "", 0, 0), prR(2, "", 1000, 100), prR(3, "", 500, 700)], [1, 2, 3]),
            ("verschachtelt: nur der äußere", [prR(1, "", 0, 0, 4000, 1000), prR(2, "", 100, 100), prR(3, "", 1500, 100), prR(4, "", 200, 200, 400, 300)], [1]),
            ("Kette mit gemeinsamen Kanten: nur der äußere", [prR(1, "", 0, 0, 2000, 1000), prR(2, "", 0, 0, 1000, 1000), prR(3, "", 0, 0, 500, 500)], [1]),
            ("gleiche Rechtecke: der mit kleinerer reihenfolge bleibt", [prR(5, "", 0, 0, reihe: 7), prR(6, "", 0, 0, reihe: 3), prR(7, "", 2000, 0)], [6, 7]),
            ("gleiche Rechtecke, einer nummeriert: der nummerierte bleibt", [prR(5, "1 A", 0, 0, reihe: 7), prR(6, "B", 0, 0, reihe: 3)], [5]),
            ("gleiche Rechtecke, beide nummeriert: beide bleiben", [prR(5, "1 A", 0, 0), prR(6, "2 B", 0, 0)], [5, 6]),
            ("innerer Bereich mit Nummer bleibt eine Folie, der äußere steht vorn", [prR(1, "Kampagne", 0, 0, 4000, 1000), prR(2, "2 Entwurf", 1500, 100),
                                                                                 prR(3, "1 Idee", 100, 100), prR(4, "Notiz", 150, 150, 300, 200)], [1, 3, 2]),
            ("0,5 pt über den Rand: gilt als enthalten", [prR(1, "", 0, 0, 1000, 800), prR(2, "", -0.5, 0, 500, 400)], [1]),
            ("5 pt über den Rand: beide bleiben", [prR(1, "", 0, 0, 1000, 800), prR(2, "", -5, 0, 500, 400)], [2, 1]),
            ("Einzelbereich", [prR(9, "Alles", 40, 50, 500, 300)], [9]),
            ("doppelte ID zählt einmal", [prR(1, "", 0, 0), prR(1, "", 5000, 0)], [1]),
            ("NaN, unendlich, zu klein: ignoriert", [prR(1, "", .nan, 0), prR(2, "", 0, 0, .infinity, 800), prR(3, "", 0, 0, 1280, 0.5), prR(4, "", 0, 0, 1, 800), prR(5, "", 100, 100)], [5]),
        ]
    }

    private static func praesentationLayouts() {
        registriere("Praesentation/Folgen: Layouts (Raster, Treppe, überlappend, verschachtelt …), auch bei vertauschter Eingabe") {
            var z = SammlungTestZufall(42)
            var fehler: [String] = []
            for l in prLayouts {
                let eingaben = [l.rahmen, Array(l.rahmen.reversed())] + (0..<8).map { _ in prMische(l.rahmen, &z) }
                for e in eingaben where prIDs(e) != l.soll { fehler.append("\(l.titel): \(prIDs(e)) statt \(l.soll)"); break }
            }
            return fehler.isEmpty ? nil : fehler.joined(separator: "; ")
        }

        registriere("Praesentation/Folgen: leer, ohne Bereiche (ganze Leinwand), unbrauchbar") {
            let inhalt = CGRect(x: -20, y: 40, width: 900, height: 500)
            let ganz = Praesentation.folgen(rahmen: [], gesamt: inhalt)
            var fehler: [String] = []
            if !Praesentation.folgen(rahmen: []).isEmpty { fehler.append("leere Leinwand ergibt Folien") }
            if ganz.count != 1 || ganz[0].rahmenID != nil || ganz[0].rechteck != inhalt || ganz[0].nummer != 1
                || ganz[0].titel != Praesentation.ganzeLeinwandTitel || ganz[0].anzeigetitel != Praesentation.ganzeLeinwandTitel { fehler.append("ganze Leinwand: \(ganz)") }
            if prIDs([], gesamt: CGRect(x: 0, y: 0, width: 1, height: 500)) != [] { fehler.append("zu schmaler Inhalt") }
            if prIDs([], gesamt: CGRect(x: 0, y: 0, width: Double.nan, height: 500)) != [] { fehler.append("NaN-Inhalt") }
            if prIDs([], gesamt: .null) != [] || prIDs([], gesamt: .infinite) != [] { fehler.append("null/unendlich") }
            // Nur unbrauchbare Bereiche zählen wie „keine Bereiche“.
            if prIDs([prR(1, "", 0, 0, 1, 800)], gesamt: inhalt) != [0] { fehler.append("nur unbrauchbare Bereiche mit Inhalt: Ersatzfolie fehlt") }
            if prIDs([prR(1, "", 0, 0, 1, 800)]) != [] { fehler.append("nur unbrauchbare Bereiche ohne Inhalt") }
            // Mit Bereichen zählt der Inhalt nicht.
            if prIDs([prR(3, "", 0, 0)], gesamt: inhalt) != [3] { fehler.append("Bereiche und Inhalt") }
            // Negative Maße werden in Normalform gebracht.
            let neg = Praesentation.folgen(rahmen: [Rahmen(id: 1, name: "", x: 1280, y: 800, breite: -1280, hoehe: -800, farbe: 0, reihenfolge: 0)])
            if neg.first?.rechteck != CGRect(x: 0, y: 0, width: 1280, height: 800) { fehler.append("negative Maße: \(neg.map { $0.rechteck })") }
            return fehler.isEmpty ? nil : fehler.joined(separator: "; ")
        }
    }

    // MARK: Folienfolge: Nummerierung und Titel

    private static func praesentationNummern() {
        registriere("Praesentation/Nummerierung: Formate, Ablehnungen, Kapitelnummern") {
            let ja: [(String, [Int], String)] = [
                ("1 Einleitung", [1], "Einleitung"), ("02 – Ziele", [2], "Ziele"), ("3. Ergebnis", [3], "Ergebnis"), ("4) Fazit", [4], "Fazit"),
                ("5: Ausblick", [5], "Ausblick"), ("6-Danke", [6], "Danke"), ("7_Quellen", [7], "Quellen"), ("#8 Acht", [8], "Acht"),
                ("  9   Neun  ", [9], "Neun"), ("10", [10], ""), ("1.2 Unterpunkt", [1, 2], "Unterpunkt"), ("1.2.3 Tief", [1, 2, 3], "Tief"),
                ("1.Kapitel", [1], "Kapitel"), ("3.", [3], ""), ("0 Intro", [0], "Intro"), ("007 Bond", [7], "Bond"), ("999 Max", [999], "Max"),
                ("1 – 2 Teile", [1], "2 Teile"), ("1.5 Mio. Umsatz", [1, 5], "Mio. Umsatz"), ("12.03. Kick-off", [12, 3], "Kick-off"),
                ("4 — Em-Strich", [4], "Em-Strich"), ("8 · Punkt", [8], "Punkt"), ("2\u{00A0}Geschütztes Leerzeichen", [2], "Geschütztes Leerzeichen"),
                ("3\nZweite Zeile", [3], "Zweite Zeile"),
                ("5: ausblick", [5], "ausblick"), ("5 - Punkte-Plan", [5], "Punkte-Plan"), ("02-Ziele", [2], "Ziele"), ("6-Über uns", [6], "Über uns"),
                ("5:Ausblick", [5], "Ausblick"), ("12.03.-Kick-off", [12, 3], "Kick-off"),
            ]
            let nein = ["3D-Modell", "2x4", "50% Rabatt", "2024 Rückblick", "1000 Dank", "12.03.2024 Termin", "Bereich 3", "", "   ", "Folie", "-5 Grad",
                        "(1) Start", "1/3 Seite", "1a Abschnitt", "\u{0663} arabisch", "3½ Stunden", "1×1", "I. Einleitung", "# Titel", "1,5 Mio",
                        // Strich oder Doppelpunkt ohne Leerraum: Zahlwort, Verhältnis, Spanne, Uhrzeit statt Nummerierung
                        "5-Punkte-Plan", "24-Stunden-Betrieb", "3-Sterne-Hotel", "12–Monats–Plan", "3-teilig", "16:9", "4:3 Format", "50-50", "9-5", "1-1 Gespräch",
                        "1-3 Seiten", "12:30 Uhr Kaffee"]
            var fehler: [String] = []
            for (text, nummer, rest) in ja {
                guard let n = Praesentation.nummerierung(text) else { fehler.append("„\(text)“ nicht erkannt"); continue }
                if n.nummer != nummer || n.rest != rest { fehler.append("„\(text)“: \(n.nummer) / „\(n.rest)“ statt \(nummer) / „\(rest)“") }
            }
            for text in nein where Praesentation.nummerierung(text) != nil { fehler.append("„\(text)“ fälschlich als Nummerierung") }
            return fehler.isEmpty ? nil : fehler.joined(separator: "; ")
        }

        registriere("Praesentation/Folgen: Nummern ordnen die nummerierten Plätze neu, alle anderen bleiben stehen") {
            func reihe(_ namen: [String]) -> [Rahmen] { namen.enumerated().map { prR($0.offset + 1, $0.element, Double($0.offset) * 1400, 0) } }
            let faelle: [(String, [Rahmen], [Int])] = [
                ("Titel vorn, Ende hinten, dazwischen vertauscht", reihe(["Titel", "2 B", "1 A", "Ende"]), [1, 3, 2, 4]),
                ("zehn nach neun (Zahl, nicht Text)", reihe(["10 Zehn", "9 Neun", "1 Eins", "2 Zwei"]), [3, 4, 2, 1]),
                ("gleiche Nummer: Leserichtung entscheidet", reihe(["2 C", "1 A", "1 B"]), [2, 3, 1]),
                ("Kapitelnummern 1 < 1.2 < 1.10 < 2", reihe(["1.10 x", "1.2 y", "1 z", "2 w"]), [3, 2, 1, 4]),
                ("eine einzige Nummer bleibt am Platz", reihe(["A", "B", "3 C", "D"]), [1, 2, 3, 4]),
                ("Jahreszahl ist keine Nummer", reihe(["2024 Rückblick", "2023 Rückblick", "A"]), [1, 2, 3]),
                ("Nummern ohne Lücken sind nicht nötig", reihe(["30 c", "x", "10 a", "20 b"]), [3, 2, 4, 1]),
                ("Nummer 0 kommt vor 1", reihe(["1 a", "0 b"]), [2, 1]),
            ]
            var fehler: [String] = []
            for (titel, rahmen, soll) in faelle where prIDs(rahmen) != soll { fehler.append("\(titel): \(prIDs(rahmen)) statt \(soll)") }
            return fehler.isEmpty ? nil : fehler.joined(separator: "; ")
        }

        registriere("Praesentation/Folgen: Titel („Folie n“, Leerraum, Nummer abgezogen), Nummern der Folie, Rechtecke") {
            let rahmen = [prR(1, "", 0, 0), prR(2, "  \n\t ", 1400, 0), prR(3, "3", 2800, 0), prR(4, "A   B\nC", 4200, 0),
                          prR(5, "02 – Ziele", 5600, 0), prR(6, "Bereich 3", 7000, 0, 640, 400)]
            let f = Praesentation.folgen(rahmen: rahmen)
            var fehler: [String] = []
            // „3“ und „02 – Ziele“ sind nummeriert und tauschen ihre Plätze (2 vor 3); die anderen bleiben stehen.
            let titel = f.map { $0.titel }, anzeige = f.map { $0.anzeigetitel }
            if f.map({ $0.rahmenID }) != [1, 2, 5, 4, 3, 6] { fehler.append("Reihenfolge: \(f.map { $0.rahmenID ?? 0 })") }
            if titel != ["Folie 1", "Folie 2", "02 – Ziele", "A B C", "3", "Bereich 3"] { fehler.append("Titel: \(titel)") }
            if anzeige != ["Folie 1", "Folie 2", "Ziele", "A B C", "Folie 5", "Bereich 3"] { fehler.append("Anzeigetitel: \(anzeige)") }
            if f.map({ $0.nummer }) != Array(1...6) { fehler.append("Nummern: \(f.map { $0.nummer })") }
            if f.last?.rechteck != CGRect(x: 7000, y: 0, width: 640, height: 400) { fehler.append("Rechteck: \(String(describing: f.last?.rechteck))") }
            if f.map({ $0.id }) != [1, 2, 5, 4, 3, 6] { fehler.append("id: \(f.map { $0.id })") }
            return fehler.isEmpty ? nil : fehler.joined(separator: "; ")
        }
    }

    // MARK: Folienfolge: Zufallslayouts

    nonisolated private static func prZufallLayout(_ z: inout SammlungTestZufall) -> [Rahmen] {
        let namen = ["", "A", "1 Eins", "2 Zwei", "10 Zehn", "Folie x", "3. Drei", "  ", "1.2 Teil", "4) Vier"]
        let groessen: [(Double, Double)] = [(1280, 800), (640, 400), (2600, 1700), (300, 200), (1280, 800)]
        return (0..<(1 + z.bis(14))).map { i in
            let g = z.wahl(groessen)
            let ruettel = z.ja(50) ? 0.0 : Double(z.bis(31) - 15) * 10
            return prR(i + 1, z.wahl(namen), Double(z.bis(5)) * 700 + ruettel, Double(z.bis(4)) * 500 + ruettel, g.0, g.1, reihe: z.bis(10))
        }
    }

    private static func praesentationZufall() {
        registriere("Praesentation/Folgen: 300 Zufallslayouts – unabhängig von der Eingabereihenfolge, Folgen sind in sich stimmig") {
            var z = SammlungTestZufall(2027)
            var fehler: [String] = []
            for lauf in 0..<300 where fehler.count < 5 {
                let rahmen = prZufallLayout(&z)
                let folge = Praesentation.folgen(rahmen: rahmen)
                for _ in 0..<4 where Praesentation.folgen(rahmen: prMische(rahmen, &z)) != folge { fehler.append("Lauf \(lauf): Ergebnis hängt von der Eingabereihenfolge ab"); break }
                let ids = folge.compactMap { $0.rahmenID }
                if ids.count != Set(ids).count || folge.count != ids.count { fehler.append("Lauf \(lauf): doppelte oder fehlende IDs") }
                if folge.isEmpty || folge.count > rahmen.count { fehler.append("Lauf \(lauf): \(folge.count) Folien aus \(rahmen.count) Bereichen") }
                if folge.map({ $0.nummer }) != Array(1...max(1, folge.count)) { fehler.append("Lauf \(lauf): Nummern \(folge.map { $0.nummer })") }
                if folge.contains(where: { $0.titel.isEmpty || $0.anzeigetitel.isEmpty }) { fehler.append("Lauf \(lauf): leerer Titel") }
                for f in folge {
                    guard let r = rahmen.first(where: { $0.id == f.rahmenID }), f.rechteck == CGRect(x: r.x, y: r.y, width: r.breite, height: r.hoehe) else { fehler.append("Lauf \(lauf): Rechteck von \(f.id) weicht ab"); break }
                }
                // Jeder fehlende Bereich liegt (bis auf 1 pt) in einem anderen und trägt keine Nummer.
                for r in rahmen where !ids.contains(r.id) {
                    let rect = CGRect(x: r.x, y: r.y, width: r.breite, height: r.hoehe)
                    let innen = rahmen.contains { o in o.id != r.id && CGRect(x: o.x, y: o.y, width: o.breite, height: o.hoehe).insetBy(dx: -1, dy: -1).contains(rect) }
                    if Praesentation.nummerierung(r.name) != nil || !innen { fehler.append("Lauf \(lauf): Bereich \(r.id) fehlt ohne Grund") }
                }
            }
            return fehler.isEmpty ? nil : fehler.joined(separator: "; ")
        }
    }

    // MARK: Kamera: Einpassen

    private static func praesentationKamera() {
        registriere("Praesentation/Kamera: Einpassen (von Hand gerechnet: Seitenverhältnisse, Rand, Zoomgrenzen, Versatz, ungültige Eingaben)") {
            let vp = CGRect(x: 0, y: 0, width: 1440, height: 900)
            let folie = CGRect(x: 0, y: 0, width: 1280, height: 800), klein = CGRect(x: 0, y: 0, width: 100, height: 100)
            // (Titel, Rechteck, Viewport, Rand, soll Zoom, soll Schwenk)
            let faelle: [(String, CGRect, CGRect, Double, Double, CGSize)] = [
                ("5 % Rand: 810 von 800 begrenzt", folie, vp, 0.05, 1.0125, CGSize(width: 72, height: 45)),
                ("ohne Rand: 1,125 füllt genau", folie, vp, 0, 1.125, CGSize(width: 0, height: 0)),
                ("Viewport mit Ursprung, Rechteck versetzt", CGRect(x: 500, y: 200, width: 1280, height: 800), CGRect(x: 100, y: 50, width: 1440, height: 900), 0,
                 1.125, CGSize(width: -462.5, height: -175)),
                ("Hochformat-Viewport: Breite begrenzt, senkrecht mittig", folie, CGRect(x: 0, y: 0, width: 600, height: 1000), 0, 0.46875, CGSize(width: 0, height: 312.5)),
                ("sehr breiter Viewport: Höhe begrenzt", folie, CGRect(x: 0, y: 0, width: 3000, height: 300), 0, 0.375, CGSize(width: 1260, height: 0)),
                ("Hochformat-Folie im Querformat", CGRect(x: 0, y: 0, width: 400, height: 1000), vp, 0, 0.9, CGSize(width: 720 - 200 * 0.9, height: 0)),
                ("winziges Rechteck: Höchstzoom 4", CGRect(x: 0, y: 0, width: 10, height: 10), vp, 0.05, 4, CGSize(width: 700, height: 430)),
                ("riesiges Rechteck: Mindestzoom 0,25, mittig", CGRect(x: 0, y: 0, width: 20000, height: 10000), vp, 0, 0.25, CGSize(width: -1780, height: -800)),
                ("Rand über 0,45 gilt als 0,45", folie, vp, 0.9, 0.25, CGSize(width: 720 - 640 * 0.25, height: 450 - 400 * 0.25)),
                ("negativer Rand gilt als 0", folie, vp, -1, 1.125, CGSize(width: 0, height: 0)),
                // Beim großen Rechteck greift der Mindestzoom schon vor 0,45; erst ein kleines zeigt, wo die Klemme sitzt (0,45 · 900 = 405 pt Rand).
                ("kleines Rechteck, Rand 0,45 genau", klein, vp, 0.45, 0.9, CGSize(width: 720 - 50 * 0.9, height: 450 - 50 * 0.9)),
                ("kleines Rechteck, Rand 0,5 gilt als 0,45", klein, vp, 0.5, 0.9, CGSize(width: 720 - 50 * 0.9, height: 450 - 50 * 0.9)),
                ("kleines Rechteck, Rand 0,9 gilt als 0,45", klein, vp, 0.9, 0.9, CGSize(width: 720 - 50 * 0.9, height: 450 - 50 * 0.9)),
                ("kleines Rechteck, Rand 1 gilt als 0,45", klein, vp, 1, 0.9, CGSize(width: 720 - 50 * 0.9, height: 450 - 50 * 0.9)),
                ("kleines Rechteck, negativer Rand gilt als 0 (Höchstzoom 4)", klein, vp, -1, 4, CGSize(width: 720 - 50 * 4, height: 450 - 50 * 4)),
                ("Rechteck in Normalform (negative Maße)", CGRect(x: 1280, y: 800, width: -1280, height: -800), vp, 0, 1.125, CGSize(width: 0, height: 0)),
            ]
            var fehler: [String] = []
            for (titel, rect, viewport, rand, zoom, schwenk) in faelle {
                guard let k = Praesentation.Kamera.einpassen(rect, in: viewport, rand: rand) else { fehler.append("\(titel): nil"); continue }
                if !prNahe(k.zoom, zoom) || !prNahe(k.schwenk.width, schwenk.width) || !prNahe(k.schwenk.height, schwenk.height) {
                    fehler.append("\(titel): Zoom \(k.zoom) Schwenk \(k.schwenk) statt \(zoom) \(schwenk)")
                }
            }
            // NaN als Rand = Standardrand; eigene Zoomgrenzen.
            if Praesentation.Kamera.einpassen(folie, in: vp, rand: .nan) != Praesentation.Kamera.einpassen(folie, in: vp, rand: Praesentation.standardRand) { fehler.append("Rand NaN") }
            if Praesentation.Kamera.einpassen(folie, in: vp, rand: 0, minZoom: 0.1, maxZoom: 1)?.zoom != 1 { fehler.append("eigener Höchstzoom") }
            if !prNahe(Praesentation.Kamera.einpassen(CGRect(x: 0, y: 0, width: 20000, height: 10000), in: vp, rand: 0, minZoom: 0.05, maxZoom: 4)?.zoom ?? 0, 0.072) { fehler.append("eigener Mindestzoom") }
            if Praesentation.Kamera.einpassen(CGRect(x: 0, y: 0, width: 20000, height: 10000), in: vp, rand: 0, minZoom: 0.5, maxZoom: 4)?.zoom != 0.5 { fehler.append("eigener Mindestzoom greift") }
            // nil wie bei AppModell.einpassen: Viewport ≤ 20 pt, Rechteck ≤ 1 pt, nicht endlich.
            let ungueltig: [(String, CGRect, CGRect)] = [
                ("Viewport 20 breit", folie, CGRect(x: 0, y: 0, width: 20, height: 900)), ("Viewport 20 hoch", folie, CGRect(x: 0, y: 0, width: 1440, height: 20)),
                ("Viewport leer", folie, .zero), ("Viewport NaN", folie, CGRect(x: 0, y: 0, width: Double.nan, height: 900)),
                ("Viewport unendlich", folie, CGRect(x: 0, y: 0, width: Double.infinity, height: 900)), ("Rechteck 1 breit", CGRect(x: 0, y: 0, width: 1, height: 800), vp),
                ("Rechteck 1 hoch", CGRect(x: 0, y: 0, width: 1280, height: 1), vp), ("Rechteck NaN", CGRect(x: Double.nan, y: 0, width: 100, height: 100), vp),
                ("Rechteck unendlich", CGRect(x: 0, y: 0, width: Double.infinity, height: 100), vp), ("Rechteck null", .null, vp),
            ]
            for (titel, rect, viewport) in ungueltig where Praesentation.Kamera.einpassen(rect, in: viewport) != nil { fehler.append("\(titel): hätte nil liefern müssen") }
            if Praesentation.Kamera.einpassen(folie, in: CGRect(x: 0, y: 0, width: 21, height: 21)) == nil { fehler.append("Viewport 21 × 21 ist brauchbar") }
            // Mitte und Ausschnitt sind die Umkehrung des Einpassens.
            if let k = Praesentation.Kamera.einpassen(CGRect(x: 500, y: 200, width: 1280, height: 800), in: CGRect(x: 100, y: 50, width: 1440, height: 900), rand: 0) {
                let m = k.mitte(in: CGRect(x: 100, y: 50, width: 1440, height: 900)), s = k.sichtbar(in: CGRect(x: 100, y: 50, width: 1440, height: 900))
                if !prNahe(m.x, 1140) || !prNahe(m.y, 600) { fehler.append("Mitte \(m)") }
                if !prNahe(s.minX, 500) || !prNahe(s.minY, 200) || !prNahe(s.width, 1280) || !prNahe(s.height, 800) { fehler.append("Ausschnitt \(s)") }
            }
            return fehler.isEmpty ? nil : fehler.joined(separator: "; ")
        }
    }

    private static func praesentationKameraZufall() {
        registriere("Praesentation/Kamera: 2000 Zufallsfälle – Rechteck mittig, Rand eingehalten, eine Achse genau, Zoomgrenzen") {
            var z = SammlungTestZufall(77)
            var fehler: [String] = []
            for lauf in 0..<2000 where fehler.count < 5 {
                let vp = CGRect(x: Double(z.bis(200)), y: Double(z.bis(100)), width: 300 + Double(z.bis(2700)), height: 200 + Double(z.bis(1500)))
                let rect = CGRect(x: Double(z.bis(4000)) - 2000, y: Double(z.bis(4000)) - 2000, width: 20 + Double(z.bis(6000)), height: 20 + Double(z.bis(4000)))
                let rand = Double(z.bis(46)) / 100
                guard let k = Praesentation.Kamera.einpassen(rect, in: vp, rand: rand) else { fehler.append("Lauf \(lauf): nil"); continue }
                let m = rand * min(vp.width, vp.height)
                let roh = min((vp.width - 2 * m) / rect.width, (vp.height - 2 * m) / rect.height)
                if k.zoom < Praesentation.minZoom || k.zoom > Praesentation.maxZoom { fehler.append("Lauf \(lauf): Zoom \(k.zoom) außerhalb") }
                if !prNahe(k.zoom, min(max(roh, 0.25), 4)) { fehler.append("Lauf \(lauf): Zoom \(k.zoom) statt \(min(max(roh, 0.25), 4))") }
                // Bild des Rechtecks auf dem Bildschirm
                let bild = CGRect(x: rect.minX * k.zoom + k.schwenk.width, y: rect.minY * k.zoom + k.schwenk.height, width: rect.width * k.zoom, height: rect.height * k.zoom)
                if !prNahe(bild.midX, vp.midX, 1e-9) || !prNahe(bild.midY, vp.midY, 1e-9) { fehler.append("Lauf \(lauf): nicht mittig") }
                if k.zoom == roh {      // nicht begrenzt: Rand mindestens m, in einer Achse genau m
                    let links = bild.minX - vp.minX, oben = bild.minY - vp.minY
                    if links < m - 1e-6 || oben < m - 1e-6 { fehler.append("Lauf \(lauf): Rand unterschritten (\(links), \(oben) < \(m))") }
                    if abs(links - m) > 1e-6 && abs(oben - m) > 1e-6 { fehler.append("Lauf \(lauf): keine Achse füllt aus") }
                } else if k.zoom == Praesentation.maxZoom, bild.width > vp.width - 2 * m + 1e-6 || bild.height > vp.height - 2 * m + 1e-6 {
                    fehler.append("Lauf \(lauf): Höchstzoom, aber zu groß")
                }
                let s = k.sichtbar(in: vp)
                if k.zoom == roh, !s.insetBy(dx: -1e-6, dy: -1e-6).contains(rect) { fehler.append("Lauf \(lauf): Rechteck nicht im sichtbaren Ausschnitt") }
            }
            return fehler.isEmpty ? nil : fehler.joined(separator: "; ")
        }
    }

    // MARK: Übergang

    nonisolated private static func prKamera(_ z: inout SammlungTestZufall) -> Praesentation.Kamera {
        let u = Double(z.bis(10_001)) / 10_000
        return Praesentation.Kamera(zoom: exp(log(0.25) + u * log(16)), schwenk: CGSize(width: Double(z.bis(6000)) - 3000, height: Double(z.bis(6000)) - 3000))
    }

    nonisolated private static func prViewport(_ z: inout SammlungTestZufall) -> CGRect {
        CGRect(x: z.ja(50) ? 0 : Double(z.bis(120)), y: z.ja(50) ? 0 : Double(z.bis(120)), width: 400 + Double(z.bis(2200)), height: 300 + Double(z.bis(1300)))
    }

    private static func praesentationUebergang() {
        registriere("Praesentation/Uebergang: Endpunkte exakt, Zeit geklemmt, Zoom logarithmisch und monoton, Easing, gleicher Zoom = gleichmäßig") {
            let vp = CGRect(x: 0, y: 0, width: 1440, height: 900)
            let a = Praesentation.Kamera(zoom: 0.5, schwenk: CGSize(width: 100, height: -50))
            let b = Praesentation.Kamera(zoom: 2, schwenk: CGSize(width: -3000, height: 800))
            let u = Praesentation.Uebergang(von: a, nach: b, viewport: vp)
            var fehler: [String] = []
            if u.dauer < Praesentation.minDauer || u.dauer > Praesentation.maxDauer { fehler.append("Dauer \(u.dauer)") }
            if u.kamera(bei: 0) != a || u.kamera(bei: 1) != b { fehler.append("Endpunkte nicht exakt") }
            for (t, soll) in [(-5.0, a), (-0.0001, a), (1.0001, b), (7, b), (.infinity, b), (-.infinity, a), (.nan, b)] where u.kamera(bei: t) != soll { fehler.append("t = \(t) nicht geklemmt") }
            // Zoom: Mitte = geometrisches Mittel, monoton, nie außerhalb.
            if !prNahe(u.kamera(bei: 0.5).zoom, 1, 1e-12) { fehler.append("Zoom bei ½: \(u.kamera(bei: 0.5).zoom) statt 1 = √(0,5·2)") }
            let zooms = (0...200).map { u.kamera(bei: Double($0) / 200).zoom }
            if zip(zooms, zooms.dropFirst()).contains(where: { $1 < $0 }) || zooms.contains(where: { $0 < 0.5 || $0 > 2 }) { fehler.append("Zoom nicht monoton oder außerhalb") }
            // Zoomfaktor je gleichem Zeitschritt im Easing-freien Sinn: ln z ist eine Funktion des Easings allein.
            for t in [0.1, 0.25, 0.4, 0.7, 0.9] where !prNahe(log(u.kamera(bei: t).zoom / 0.5), log(4) * Praesentation.sanft(t), 1e-12) { fehler.append("Zoom nicht logarithmisch bei t = \(t)") }
            // Zoom nach unten ebenso (Gegenrichtung).
            let r = Praesentation.Uebergang(von: b, nach: a, viewport: vp)
            if !prNahe(r.kamera(bei: 0.5).zoom, 1, 1e-12) || r.dauer != u.dauer { fehler.append("Rückweg: Zoom \(r.kamera(bei: 0.5).zoom) Dauer \(r.dauer) / \(u.dauer)") }
            // Gleicher Zoom: Die Mitte läuft mit dem Easing gleichmäßig von A nach B.
            let p = Praesentation.Kamera(zoom: 1.5, schwenk: CGSize(width: 0, height: 0)), q = Praesentation.Kamera(zoom: 1.5, schwenk: CGSize(width: -2400, height: -900))
            let s = Praesentation.Uebergang(von: p, nach: q, viewport: vp)
            for t in [0.1, 0.3, 0.5, 0.8] {
                let e = Praesentation.sanft(t), k = s.kamera(bei: t)
                if k.zoom != 1.5 || !prNahe(k.schwenk.width, -2400 * e, 1e-12) || !prNahe(k.schwenk.height, -900 * e, 1e-12) { fehler.append("Schwenken bei t = \(t): \(k)") }
            }
            // Nur zoomen (gleiche Mitte): Die Mitte bleibt stehen.
            let m = CGPoint(x: 777, y: -333)
            let z1 = Praesentation.Kamera(zoom: 0.4, schwenk: CGSize(width: vp.midX - m.x * 0.4, height: vp.midY - m.y * 0.4))
            let z2 = Praesentation.Kamera(zoom: 3.1, schwenk: CGSize(width: vp.midX - m.x * 3.1, height: vp.midY - m.y * 3.1))
            let zu = Praesentation.Uebergang(von: z1, nach: z2, viewport: vp)
            for t in stride(from: 0.0, through: 1.0, by: 0.125) {
                let c = zu.kamera(bei: t).mitte(in: vp)
                if !prNahe(c.x, m.x, 1e-9) || !prNahe(c.y, m.y, 1e-9) { fehler.append("Mitte wandert beim reinen Zoomen: \(c)"); break }
            }
            // Easing.
            let e = (0...100).map { Praesentation.sanft(Double($0) / 100) }
            if Praesentation.sanft(0) != 0 || Praesentation.sanft(1) != 1 || Praesentation.sanft(0.5) != 0.5 { fehler.append("Easing: Endpunkte oder Mitte") }
            if zip(e, e.dropFirst()).contains(where: { $1 <= $0 }) { fehler.append("Easing nicht streng monoton") }
            if (0...100).contains(where: { !prNahe(Praesentation.sanft(Double($0) / 100) + Praesentation.sanft(1 - Double($0) / 100), 1, 1e-12) }) { fehler.append("Easing nicht symmetrisch") }
            if Praesentation.sanft(0.001) > 1e-5 || Praesentation.sanft(0.999) < 1 - 1e-5 { fehler.append("Easing: Steigung an den Enden nicht 0") }
            if Praesentation.sanft(-3) != 0 || Praesentation.sanft(9) != 1 || Praesentation.sanft(.nan) != 1 { fehler.append("Easing: Klemmung") }
            return fehler.isEmpty ? nil : fehler.joined(separator: "; ")
        }

        registriere("Praesentation/Uebergang: Dauer (0 ohne Bewegung, begrenzt, mit der Weite wachsend), reduzierte Bewegung = harter Schnitt") {
            let vp = CGRect(x: 0, y: 0, width: 1440, height: 900)
            let a = Praesentation.Kamera(zoom: 1, schwenk: .zero)
            func nach(_ dx: Double, zoom: Double = 1) -> Praesentation.Kamera { Praesentation.Kamera(zoom: zoom, schwenk: CGSize(width: -dx, height: 0)) }
            var fehler: [String] = []
            if Praesentation.Uebergang(von: a, nach: a, viewport: vp).dauer != 0 { fehler.append("gleiche Kameras: Dauer \(Praesentation.Uebergang(von: a, nach: a, viewport: vp).dauer)") }
            if Praesentation.Uebergang(von: a, nach: nach(1), viewport: vp).dauer != 0 { fehler.append("1 pt Weg hat Dauer") }
            let weiten = [10.0, 100, 500, 1000, 3000, 20_000, 5_000_000]
            let dauern = weiten.map { Praesentation.Uebergang(von: a, nach: nach($0), viewport: vp).dauer }
            if zip(dauern, dauern.dropFirst()).contains(where: { $1 < $0 }) { fehler.append("Dauer nicht monoton: \(dauern)") }
            if dauern.contains(where: { $0 < Praesentation.minDauer || $0 > Praesentation.maxDauer }) { fehler.append("Dauer außerhalb der Grenzen: \(dauern)") }
            if dauern.last != Praesentation.maxDauer || dauern.first.map({ $0 <= 0.5 }) != true { fehler.append("Dauer: erste/letzte \(dauern)") }
            // Reiner Zoom zählt auch; die Weite ist symmetrisch.
            let zoomDauer = Praesentation.Uebergang(von: a, nach: nach(0, zoom: 4), viewport: vp).dauer
            if zoomDauer <= 0 || zoomDauer > Praesentation.maxDauer { fehler.append("reiner Zoom: Dauer \(zoomDauer)") }
            let k1 = Praesentation.Kamera(zoom: 0.7, schwenk: CGSize(width: 40, height: 90)), k2 = Praesentation.Kamera(zoom: 1.9, schwenk: CGSize(width: -900, height: 300))
            if !prNahe(Praesentation.distanz(von: k1, nach: k2, viewport: vp), Praesentation.distanz(von: k2, nach: k1, viewport: vp)) { fehler.append("Weite nicht symmetrisch") }
            if Praesentation.dauer(distanz: .nan) != 0 || Praesentation.dauer(distanz: -1) != 0 || Praesentation.dauer(distanz: 0.001) != 0 { fehler.append("Dauer bei NaN/negativ/Grenzwert") }
            if Praesentation.dauer(distanz: 0.0011) < Praesentation.minDauer { fehler.append("Dauer knapp über der Grenze") }
            // Reduzierte Bewegung: Dauer 0, jede Zeit liefert das Ziel.
            let hart = Praesentation.Uebergang(von: a, nach: nach(3000, zoom: 2), viewport: vp, reduziert: true)
            if hart.dauer != 0 { fehler.append("reduziert: Dauer \(hart.dauer)") }
            for t in [-1.0, 0, 0.3, 0.5, 1, 5, .nan] where hart.kamera(bei: t) != hart.nach { fehler.append("reduziert: t = \(t) liefert nicht das Ziel") }
            if hart.kamera(nachSekunden: 0) != hart.nach || hart.kamera(nachSekunden: 0.4) != hart.nach { fehler.append("reduziert: Sekunden") }
            // Sekunden.
            let weich = Praesentation.Uebergang(von: a, nach: nach(3000, zoom: 2), viewport: vp)
            if weich.kamera(nachSekunden: 0) != a || weich.kamera(nachSekunden: weich.dauer) != weich.nach || weich.kamera(nachSekunden: 99) != weich.nach
                || weich.kamera(nachSekunden: weich.dauer / 2) != weich.kamera(bei: 0.5) || weich.kamera(nachSekunden: -1) != a { fehler.append("Sekunden") }
            // Unbrauchbare Kameras: kein Absturz, kein NaN, das Ziel.
            let kaputt = [Praesentation.Kamera(zoom: 0, schwenk: .zero), Praesentation.Kamera(zoom: .nan, schwenk: .zero), Praesentation.Kamera(zoom: -1, schwenk: .zero), Praesentation.Kamera(zoom: .infinity, schwenk: .zero)]
            for k in kaputt {
                let u1 = Praesentation.Uebergang(von: k, nach: a, viewport: vp), u2 = Praesentation.Uebergang(von: a, nach: k, viewport: vp)
                if u1.kamera(bei: 0.5) != a || u2.dauer != 0 || u2.kamera(bei: 0.5).zoom.isNaN != k.zoom.isNaN { fehler.append("unbrauchbarer Zoom \(k.zoom)") }
            }
            return fehler.isEmpty ? nil : fehler.joined(separator: "; ")
        }
    }

    private static func praesentationUebergangZufall() {
        registriere("Praesentation/Uebergang: 400 Zufallspaare – jeder Leinwandpunkt läuft auf dem Bildschirm geradlinig, die Mitte auf der Geraden, nie Überschwingen") {
            var z = SammlungTestZufall(9)
            var fehler: [String] = []
            for lauf in 0..<400 where fehler.count < 5 {
                let vp = prViewport(&z)
                let a = prKamera(&z), b = z.ja(15) ? Praesentation.Kamera(zoom: a.zoom, schwenk: prKamera(&z).schwenk) : prKamera(&z)
                let u = Praesentation.Uebergang(von: a, nach: b, viewport: vp)
                let zeiten = (0...40).map { Double($0) / 40 }
                let ks = zeiten.map { u.kamera(bei: $0) }
                // Zoom monoton zwischen den Enden.
                let lo = min(a.zoom, b.zoom) * (1 - 1e-12), hi = max(a.zoom, b.zoom) * (1 + 1e-12)
                if ks.contains(where: { $0.zoom < lo || $0.zoom > hi }) { fehler.append("Lauf \(lauf): Zoom überschwingt") }
                if a.zoom != b.zoom, zip(ks, ks.dropFirst()).contains(where: { b.zoom > a.zoom ? $1.zoom < $0.zoom : $1.zoom > $0.zoom }) { fehler.append("Lauf \(lauf): Zoom nicht monoton") }
                // Bildschirmbahn mehrerer Leinwandpunkte
                for _ in 0..<5 {
                    let p = CGPoint(x: Double(z.bis(8000)) - 4000, y: Double(z.bis(8000)) - 4000)
                    let bahn = ks.map { CGPoint(x: p.x * $0.zoom + $0.schwenk.width, y: p.y * $0.zoom + $0.schwenk.height) }
                    let d = CGPoint(x: bahn[40].x - bahn[0].x, y: bahn[40].y - bahn[0].y)
                    let laenge = hypot(d.x, d.y)
                    guard laenge > 1e-3 else { continue }
                    var letzte = -1e-9
                    for q in bahn {
                        let v = CGPoint(x: q.x - bahn[0].x, y: q.y - bahn[0].y)
                        let abstand = abs(v.x * d.y - v.y * d.x) / laenge
                        let lauf2 = (v.x * d.x + v.y * d.y) / (laenge * laenge)
                        if abstand > 1e-6 * max(1, laenge / 1000) { fehler.append("Lauf \(lauf): Punkt weicht \(abstand) pt von der Geraden ab"); break }
                        if lauf2 < letzte - 1e-9 || lauf2 < -1e-9 || lauf2 > 1 + 1e-9 { fehler.append("Lauf \(lauf): Punkt läuft zurück oder über das Ziel (\(lauf2))"); break }
                        letzte = lauf2
                    }
                }
                // Mitte des Viewports auf der Strecke zwischen den Mitten
                let c0 = a.mitte(in: vp), c1 = b.mitte(in: vp), dc = CGPoint(x: c1.x - c0.x, y: c1.y - c0.y), l = hypot(dc.x, dc.y)
                if l > 1e-3 {
                    for k in ks {
                        let c = k.mitte(in: vp), v = CGPoint(x: c.x - c0.x, y: c.y - c0.y)
                        let abstand = abs(v.x * dc.y - v.y * dc.x) / l, anteil = (v.x * dc.x + v.y * dc.y) / (l * l)
                        if abstand > 1e-6 * max(1, l / 1000) || anteil < -1e-9 || anteil > 1 + 1e-9 { fehler.append("Lauf \(lauf): Mitte neben der Strecke (\(abstand), \(anteil))"); break }
                    }
                }
                // Keine Sprünge: Zwischen zwei Zeitpunkten (1/40) ändert sich der Zoom um höchstens 1,5/40 des Gesamtwegs in ln.
                let lnWeg = abs(log(b.zoom / a.zoom))
                if zip(ks, ks.dropFirst()).contains(where: { abs(log($1.zoom / $0.zoom)) > lnWeg * 1.5 / 40 + 1e-9 }) { fehler.append("Lauf \(lauf): Zoomsprung") }
                if ks.contains(where: { !$0.zoom.isFinite || !$0.schwenk.width.isFinite || !$0.schwenk.height.isFinite }) { fehler.append("Lauf \(lauf): nicht endlich") }
            }
            return fehler.isEmpty ? nil : fehler.joined(separator: "; ")
        }
    }

    // MARK: Lenkung

    nonisolated private static func prFolien(_ n: Int) -> [Praesentation.Folie] {
        (1...n).map { Praesentation.Folie(nummer: $0, rahmenID: 100 + $0, titel: "F\($0)", anzeigetitel: "F\($0)", rechteck: CGRect(x: 0, y: 0, width: 10, height: 10)) }
    }

    private static func praesentationLenkung() {
        registriere("Praesentation/Lenkung: weiter, zurück, Sprung (1-basiert, geklemmt), Enden, Fortschritt „3 / 12“, leere und einzelne Folge, Start bei Bereich") {
            var l = Praesentation.Lenkung(folien: prFolien(12))
            var fehler: [String] = []
            if l.fortschritt != "1 / 12" || !l.istErste || l.istLetzte || l.anzahl != 12 || l.aktuell?.nummer != 1 { fehler.append("Start: \(l.fortschritt)") }
            if l.vorherige() || l.fortschritt != "1 / 12" { fehler.append("vorherige() an der ersten Folie") }
            for i in 2...12 where !l.naechste() || l.fortschritt != "\(i) / 12" || l.aktuell?.nummer != i { fehler.append("weiter bis \(i): \(l.fortschritt)"); break }
            if l.naechste() || l.fortschritt != "12 / 12" || !l.istLetzte || l.istErste { fehler.append("naechste() an der letzten Folie: \(l.fortschritt)") }
            if !l.vorherige() || l.fortschritt != "11 / 12" || l.istLetzte { fehler.append("zurück vom Ende: \(l.fortschritt)") }
            // Sprung: 1-basiert, geklemmt, true nur bei Wechsel
            if !l.springe(zu: 3) || l.fortschritt != "3 / 12" { fehler.append("springe(zu: 3): \(l.fortschritt)") }
            if l.springe(zu: 3) { fehler.append("springe auf dieselbe Folie meldet Wechsel") }
            if !l.springe(zu: 99) || l.fortschritt != "12 / 12" { fehler.append("springe(zu: 99): \(l.fortschritt)") }
            if !l.springe(zu: 0) || l.fortschritt != "1 / 12" { fehler.append("springe(zu: 0): \(l.fortschritt)") }
            if l.springe(zu: -7) || l.springe(zu: Int.min) || l.fortschritt != "1 / 12" { fehler.append("springe(zu: negativ): \(l.fortschritt)") }
            if !l.springe(zu: Int.max) || l.fortschritt != "12 / 12" { fehler.append("springe(zu: Int.max): \(l.fortschritt)") }
            // leer
            var leer = Praesentation.Lenkung(folien: [])
            if leer.naechste() || leer.vorherige() || leer.springe(zu: 1) || leer.fortschritt != "0 / 0" || leer.aktuell != nil || !leer.istErste || !leer.istLetzte || leer.anzahl != 0 { fehler.append("leere Folge: \(leer.fortschritt)") }
            // eine Folie
            var eins = Praesentation.Lenkung(folien: prFolien(1))
            if eins.naechste() || eins.vorherige() || eins.springe(zu: 5) || eins.fortschritt != "1 / 1" || !eins.istErste || !eins.istLetzte { fehler.append("einzelne Folie: \(eins.fortschritt)") }
            // Start bei einem Bereich
            let f = prFolien(5)
            if Praesentation.Lenkung(folien: f, beginnBei: 104).fortschritt != "4 / 5" { fehler.append("beginnBei vorhanden") }
            if Praesentation.Lenkung(folien: f, beginnBei: 999).fortschritt != "1 / 5" || Praesentation.Lenkung(folien: f, beginnBei: nil).fortschritt != "1 / 5" { fehler.append("beginnBei unbekannt/nil") }
            if Praesentation.Lenkung(folien: [Praesentation.Folie(nummer: 1, rahmenID: nil, titel: "", anzeigetitel: "", rechteck: .zero)], beginnBei: 0).fortschritt != "1 / 1" { fehler.append("Ersatzfolie") }
            return fehler.isEmpty ? nil : fehler.joined(separator: "; ")
        }

        registriere("Praesentation/Lenkung: Tasten (Pfeile, Leertaste, Esc, B, Rückschritt …) und Modifikatoren") {
            typealias B = Praesentation.Befehl
            let faelle: [(UInt16, String, Bool, B?)] = [
                (124, "", false, .weiter), (125, "", false, .weiter), (121, "", false, .weiter), (36, "", false, .weiter), (76, "", false, .weiter), (49, " ", false, .weiter),
                (123, "", false, .zurueck), (126, "", false, .zurueck), (116, "", false, .zurueck), (51, "", false, .zurueck), (49, " ", true, .zurueck),
                (115, "", false, .erste), (119, "", false, .letzte), (53, "", false, .beenden),
                (11, "b", false, .schwarz), (11, "B", true, .schwarz), (47, ".", false, .schwarz),
                (0, "a", false, nil), (13, "w", false, nil), (48, "\t", false, nil), (122, "", false, nil), (114, "", false, nil),
            ]
            var fehler: [String] = []
            for (taste, zeichen, umschalt, soll) in faelle where Praesentation.befehl(taste: taste, zeichen: zeichen, umschalt: umschalt) != soll {
                fehler.append("Taste \(taste) „\(zeichen)“ ⇧\(umschalt): \(String(describing: Praesentation.befehl(taste: taste, zeichen: zeichen, umschalt: umschalt)))")
            }
            // ⌘, ⌃, ⌥ gehören nie der Präsentation (⌘W, ⌘Q …).
            for (taste, zeichen, umschalt, _) in faelle where Praesentation.befehl(taste: taste, zeichen: zeichen, umschalt: umschalt, andereModifikatoren: true) != nil { fehler.append("Taste \(taste) mit ⌘ ist ein Befehl") }
            return fehler.isEmpty ? nil : fehler.joined(separator: "; ")
        }
    }

    // MARK: Zusammenspiel mit der Ablage

    private static func praesentationAblage() {
        registriereBeideModi("Praesentation/Ablage: Bereiche aus der Datenbank → Folien, Kamera und Lenkung (Reihenfolge der Anlage spielt keine Rolle)") {
            await basisTestordner("praesentation") { ordner in
                guard let a = try? testAblage(ordner.appendingPathComponent("Fundus.db")) else { return "Ablage nicht geöffnet" }
                var fehler: [String] = []
                // Leinwand 1: drei Folien nebeneinander, in „falscher“ Reihenfolge angelegt.
                for (i, k) in [("3 Freigabe", 2800.0), ("1 Idee", 0.0), ("2 Entwurf", 1400.0)].enumerated() {
                    if await a.fuegeRahmen(board: 1, name: k.0, x: k.1, y: 0, breite: 1280, hoehe: 800, farbe: i, reihenfolge: i) == nil { fehler.append("Bereich \(k.0) nicht angelegt") }
                }
                // Leinwand 2: zwei Bereiche oben, ein breiter darunter; der untere zuerst angelegt.
                let zwei = await a.neuesBoard(name: "Zwei")
                for (i, k) in [("Material", 0.0, 550.0, 1660.0, 600.0), ("Freigabe", 860, 160, 800, 330), ("Entwürfe", 0, 160, 800, 330)].enumerated() {
                    if await a.fuegeRahmen(board: zwei, name: k.0, x: k.1, y: k.2, breite: k.3, hoehe: k.4, farbe: i, reihenfolge: i) == nil { fehler.append("Bereich \(k.0) nicht angelegt") }
                }
                let leer = await a.neuesBoard(name: "Leer")
                let eins = Praesentation.folgen(rahmen: await a.rahmen(board: 1))
                let zweite = Praesentation.folgen(rahmen: await a.rahmen(board: zwei))
                if eins.map({ $0.titel }) != ["1 Idee", "2 Entwurf", "3 Freigabe"] || eins.map({ $0.anzeigetitel }) != ["Idee", "Entwurf", "Freigabe"] { fehler.append("Leinwand 1: \(eins.map { $0.titel })") }
                if eins.map({ $0.rechteck.minX }) != [0, 1400, 2800] || eins.contains(where: { $0.rechteck.size != CGSize(width: 1280, height: 800) }) { fehler.append("Leinwand 1: Rechtecke") }
                if zweite.map({ $0.titel }) != ["Entwürfe", "Freigabe", "Material"] { fehler.append("Leinwand 2: \(zweite.map { $0.titel })") }
                if !Praesentation.folgen(rahmen: await a.rahmen(board: leer)).isEmpty { fehler.append("leere Leinwand ergibt Folien") }
                if Praesentation.folgen(rahmen: await a.rahmen(board: leer), gesamt: CGRect(x: 0, y: 0, width: 400, height: 300)).first?.rahmenID != nil { fehler.append("leere Leinwand mit Inhalt: keine Ersatzfolie") }
                // Kamera: jede Folie passt in einen 1440 × 900-Viewport, mit Rand, und der Weg durch die Lenkung endet bei „3 / 3“.
                let vp = CGRect(x: 0, y: 0, width: 1440, height: 900)
                var lenkung = Praesentation.Lenkung(folien: eins)
                var kameras: [Praesentation.Kamera] = []
                repeat {
                    guard let f = lenkung.aktuell, let k = Praesentation.Kamera.einpassen(f.rechteck, in: vp) else { fehler.append("keine Kamera für Folie \(lenkung.fortschritt)"); break }
                    if !k.sichtbar(in: vp).contains(f.rechteck) { fehler.append("Folie \(f.nummer) nicht ganz sichtbar") }
                    kameras.append(k)
                } while lenkung.naechste()
                if lenkung.fortschritt != "3 / 3" || kameras.count != 3 { fehler.append("Lenkung endet bei \(lenkung.fortschritt) nach \(kameras.count) Kameras") }
                if kameras.count == 3 {
                    let u = Praesentation.Uebergang(von: kameras[0], nach: kameras[1], viewport: vp)
                    if u.dauer <= 0 || u.kamera(bei: 1) != kameras[1] { fehler.append("Übergang zwischen den Folien: Dauer \(u.dauer)") }
                }
                return fehler.isEmpty ? nil : fehler.joined(separator: "; ")
            }
        }
    }

    // MARK: Bibliothek (auch die Kopie der echten: nur Zählungen, nie Titel)

    private static func praesentationBibliothek() {
        registriere("Praesentation/Bibliothek: Folienfolge jeder Leinwand stimmig (Zählungen); Demo: Titel der Folien") {
            let db = kontext.db
            let boards = db.lies("SELECT id,name FROM board ORDER BY id") { (id: $0.ganz(0), name: $0.text(1)) }
            let vp = CGRect(x: 0, y: 0, width: 1440, height: 900)
            let inhalt = CGRect(x: 0, y: 0, width: 1000, height: 700)
            var fehler: [String] = []
            var folien = 0, bereiche = 0, ohneBereiche = 0
            var demoTitel: [String: [String]] = [:]
            for b in boards {
                let rahmen: [Rahmen] = db.lies("SELECT id,name,x,y,breite,hoehe,farbe,reihenfolge FROM rahmen WHERE board_id=? ORDER BY reihenfolge, id", [.ganz(b.id)]) { z in
                    Rahmen(id: z.ganz(0), name: z.text(1), x: z.komma(2), y: z.komma(3), breite: z.komma(4), hoehe: z.komma(5), farbe: z.ganz(6), reihenfolge: z.ganz(7))
                }
                let folge = Praesentation.folgen(rahmen: rahmen, gesamt: inhalt)
                bereiche += rahmen.count; folien += folge.count; if rahmen.isEmpty { ohneBereiche += 1 }
                demoTitel[b.name] = folge.map { $0.titel }
                // Kein Titel in Meldungen: nur Leinwand-Nummer und Zahlen.
                if folge.isEmpty || folge.count > max(1, rahmen.count) { fehler.append("Leinwand \(b.id): \(folge.count) Folien aus \(rahmen.count) Bereichen") }
                if rahmen.isEmpty, folge.first?.rahmenID != nil || folge.count != 1 { fehler.append("Leinwand \(b.id): ohne Bereiche keine Ersatzfolie") }
                if folge.map({ $0.nummer }) != Array(1...max(1, folge.count)) { fehler.append("Leinwand \(b.id): Nummern") }
                if folge.contains(where: { Praesentation.Kamera.einpassen($0.rechteck, in: vp).map { !$0.zoom.isFinite || !$0.schwenk.width.isFinite || !$0.schwenk.height.isFinite } ?? true }) {
                    fehler.append("Leinwand \(b.id): Kamera nicht berechenbar")
                }
                var lenkung = Praesentation.Lenkung(folien: folge)
                while lenkung.naechste() {}
                if lenkung.fortschritt != "\(folge.count) / \(folge.count)" { fehler.append("Leinwand \(b.id): Lenkung endet bei \(lenkung.fortschritt)") }
            }
            // Demo-Bibliothek (ausgedacht): feste Titel. Eine echte Bibliothek (Kopie) kommt hier nie hin.
            if DemoBibliothek.erwarteteZahlen(in: kontext.ort) != nil {
                if demoTitel["Pinnwand"] != ["Entwürfe", "Freigabe", "Material"] { fehler.append("Demo „Pinnwand“: \(demoTitel["Pinnwand"] ?? [])") }
                if demoTitel["Kampagne"] != ["1 Idee", "2 Entwurf", "3 Freigabe"] { fehler.append("Demo „Kampagne“: \(demoTitel["Kampagne"] ?? [])") }
                if demoTitel["Neue Leinwand"] != [Praesentation.ganzeLeinwandTitel] { fehler.append("Demo „Neue Leinwand“: \(demoTitel["Neue Leinwand"] ?? [])") }
            }
            if !fehler.isEmpty { return fehler.joined(separator: "; ") }
            FileHandle.standardError.write(Data("PRAESENTATION-BIBLIOTHEK \(boards.count) Leinwände, \(bereiche) Bereiche, \(folien) Folien (\(ohneBereiche) ohne Bereiche)\n".utf8))
            return nil
        }
    }

    // MARK: Leistung

    private static func praesentationLeistung() {
        registriere("Praesentation/Leistung: 2000 Bereiche in unter 1 s (Rechenzeit, schnellster von 3 Läufen; Debug-Build)") {
            var z = SammlungTestZufall(5)
            let rahmen = (0..<2000).map { i in prR(i + 1, z.ja(30) ? "\(z.bis(50)) Titel" : "Bereich \(i)", Double(i % 50) * 1400 + Double(z.bis(80)), Double(i / 50) * 900 + Double(z.bis(80)),
                                                  z.ja(20) ? 300 : 1280, z.ja(20) ? 200 : 800, reihe: z.bis(100)) }
            var ms: [Double] = [], folgen = 0
            for _ in 0..<3 { let s = rechenzeitMs(); folgen = Praesentation.folgen(rahmen: rahmen).count; ms.append(rechenzeitMs() - s) }   // Rechenzeit statt Wanduhr
            let schnellster = ms.min() ?? 0
            FileHandle.standardError.write(Data("PRAESENTATION-MESSUNG (Debug) 2000 Bereiche: \(Int(schnellster.rounded())) ms, \(folgen) Folien\n".utf8))
            var fehler: [String] = []
            if schnellster > 1000 { fehler.append("Folgen: \(Int(schnellster)) ms (Grenze 1000 ms)") }
            if folgen < 1000 { fehler.append("nur \(folgen) Folien – Testdaten zu dünn") }
            return fehler.isEmpty ? nil : fehler.joined(separator: "; ")
        }
    }
}
#endif
