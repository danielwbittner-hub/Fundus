#if DEBUG
import SwiftUI
import AppKit

/// Selbsttests der Leinwand-Objekte: Andocken der Verbindungen an die sichtbare Kante, Maße der eingeklappten Mappe,
/// Export in Hell und Dunkel (Grundfarbe, Inhalt, optional als PNG neben der Ergebnis-Datei zum Ansehen) und Lesbarkeit der
/// Symbol-Abzeichen. Angemeldet in `gruppenDesign()` (SelbsttestsDesign.swift).
extension Selbsttests {
    private typealias Pixel = (r: Double, g: Double, b: Double)

    nonisolated private static func objAufgeloest(_ c: Color, dunkel: Bool) -> Pixel {
        var umgebung = EnvironmentValues()
        umgebung.colorScheme = dunkel ? .dark : .light
        let r = c.resolve(in: umgebung)
        return (Double(r.red), Double(r.green), Double(r.blue))
    }

    nonisolated private static func objLeuchtdichte(_ c: Pixel) -> Double {
        func l(_ v: Double) -> Double { v <= 0.03928 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4) }
        return 0.2126 * l(c.r) + 0.7152 * l(c.g) + 0.0722 * l(c.b)
    }

    nonisolated private static func objKontrast(_ a: Pixel, _ b: Pixel) -> Double {
        let (x, y) = (objLeuchtdichte(a), objLeuchtdichte(b))
        return (max(x, y) + 0.05) / (min(x, y) + 0.05)
    }

    /// Liegt `p` auf einer Kante von `r`? `.seitlich`: links/rechts (Tangente waagerecht), `.oben`: oben/unten (Tangente senkrecht).
    private enum Kante { case seitlich, oben }
    private static func kante(_ p: CGPoint, in r: CGRect) -> Kante? {
        let toleranz = 0.01
        if (abs(p.x - r.minX) < toleranz || abs(p.x - r.maxX) < toleranz) && p.y >= r.minY - toleranz && p.y <= r.maxY + toleranz { return .seitlich }
        if (abs(p.y - r.minY) < toleranz || abs(p.y - r.maxY) < toleranz) && p.x >= r.minX - toleranz && p.x <= r.maxX + toleranz { return .oben }
        return nil
    }

    static func gruppeObjekte() {
        registriere("Objekte: Verbindungen docken rechtwinklig an der sichtbaren Kante an") {
            let app = kontext.app
            guard !app.verbindungen.isEmpty else { return uebersprungen("keine Verbindungen auf dieser Leinwand") }
            var fehler: [String] = []
            for v in app.verbindungen {
                guard let g = app.linienGeometrie(v), let a = app.rechteck(v.von), let b = app.rechteck(v.nach) else { continue }
                guard let ka = kante(g.p0, in: a) else { fehler.append("Start liegt nicht auf der Kante von \(v.von)"); continue }
                guard let kb = kante(g.p3, in: b) else { fehler.append("Ziel liegt nicht auf der Kante von \(v.nach)"); continue }
                // Kontrollpunkte laufen senkrecht aus der Kante: Pfeilspitze und Start treffen rechtwinklig
                let startSenkrecht = ka == .seitlich ? g.c1.y == g.p0.y : g.c1.x == g.p0.x
                let zielSenkrecht = kb == .seitlich ? g.c2.y == g.p3.y : g.c2.x == g.p3.x
                if !startSenkrecht || !zielSenkrecht { fehler.append("Verbindung \(v.id): Kontrollpunkte nicht senkrecht zur Kante") }
            }
            return fehler.isEmpty ? nil : fehler.joined(separator: "; ")
        }

        registriere("Objekte: Rechteck der eingeklappten Mappe folgt der Kapsel, ausgeklappt dem Rahmen") {
            let app = kontext.app
            guard !app.ordnerListe.isEmpty else { return uebersprungen("keine Mappen auf dieser Leinwand") }
            var fehler: [String] = []
            for o in app.ordnerListe {
                guard let r = app.rechteck(.ordner(o.id)) else { fehler.append("Mappe \(o.id) ohne Rechteck"); continue }
                if o.eingeklappt {
                    let soll = OrdnerKapsel.breite(name: o.name, symbol: !o.symbol.isEmpty, zaehler: app.mitgliederZahl(o.id),
                                                   schriftgroesse: app.szOrdnerTitel)
                    if r.width != soll || r.height != OrdnerKapsel.hoehe { fehler.append("eingeklappt \(o.id): \(r.size) statt \(soll)×\(OrdnerKapsel.hoehe)") }
                    if soll < 90 || soll > 320 { fehler.append("Kapselbreite \(soll) unplausibel") }
                } else if r != CGRect(x: o.x, y: o.y, width: o.breite, height: o.hoehe) {
                    fehler.append("ausgeklappt \(o.id): \(r)")
                }
                if let z = app.zentrum(.ordner(o.id)), abs(z.x - r.midX) > 0.01 || abs(z.y - r.midY) > 0.01 { fehler.append("Zentrum \(o.id) nicht in der Mitte") }
            }
            return fehler.isEmpty ? nil : fehler.joined(separator: "; ")
        }

        registriere("Objekte: Export zeichnet Karten im neuen Stil, hell wie dunkel, mit passender Grundfarbe") {
            let app = kontext.app
            guard let inhalt = app.inhaltRechteck() else { return uebersprungen("leere Leinwand") }
            // Auf eine handliche Größe begrenzt (große echte Leinwände): die linke obere Ecke bleibt leerer Rand
            let voll = inhalt.insetBy(dx: -48, dy: -48)
            let rect = CGRect(origin: voll.origin, size: CGSize(width: min(voll.width, 2400), height: min(voll.height, 1600)))
            // Bilder zum Ansehen nur aus der synthetischen Demo-Bibliothek – nie aus einer Kopie echter Daten
            let jsonPfad = DemoBibliothek.erwarteteZahlen(in: kontext.ort) != nil ? (UserDefaults.standard.string(forKey: "FundusSelbsttest") ?? "") : ""
            @MainActor func ablegen(_ daten: Data, _ name: String) {
                let png = jsonPfad.replacingOccurrences(of: ".json", with: "-export-\(name).png")
                if !jsonPfad.isEmpty, Entwicklung.istErlaubtesSchreibziel(png, endung: ".png") { try? daten.write(to: URL(fileURLWithPath: png)) }
            }
            var fehler: [String] = []

            /// Ecke = Leinwandfarbe, ein Teil der Stichproben weicht davon ab (Inhalt vorhanden); liefert die mittlere Helligkeit.
            @MainActor func pruefe(_ rep: NSBitmapImageRep, _ name: String, dunkel: Bool?) -> Double? {
                guard let farben = rep.converting(to: .sRGB, renderingIntent: .default) else { fehler.append("\(name): keine sRGB-Umwandlung"); return nil }
                let breite = farben.pixelsWide, hoehe = farben.pixelsHigh
                guard breite > 100, hoehe > 100 else { fehler.append("\(name): \(breite)×\(hoehe) px zu klein"); return nil }
                func pixel(_ x: Int, _ y: Int) -> Pixel {
                    let c = farben.colorAt(x: x, y: y) ?? .black
                    return (Double(c.redComponent), Double(c.greenComponent), Double(c.blueComponent))
                }
                let ecke = pixel(2, 2)
                if let dunkel {
                    let soll = objAufgeloest(Design.leinwand, dunkel: dunkel)
                    let abstand = max(abs(ecke.r - soll.r), abs(ecke.g - soll.g), abs(ecke.b - soll.b))
                    if abstand > 0.02 { fehler.append("\(name): Ecke weicht von der Leinwandfarbe ab (\(abstand))") }
                }
                var abweichend = 0, summe = 0.0, proben = 0
                for sy in stride(from: 4, to: hoehe - 4, by: max(1, hoehe / 60)) {
                    for sx in stride(from: 4, to: breite - 4, by: max(1, breite / 90)) {
                        let p = pixel(sx, sy)
                        proben += 1
                        summe += objLeuchtdichte(p)
                        if max(abs(p.r - ecke.r), abs(p.g - ecke.g), abs(p.b - ecke.b)) > 0.05 { abweichend += 1 }
                    }
                }
                if Double(abweichend) / Double(max(1, proben)) < 0.03 { fehler.append("\(name): kaum Inhalt (\(abweichend)/\(proben))") }
                return summe / Double(max(1, proben))
            }

            var mittlereHelligkeit: [Double] = []
            for (name, schema) in [("hell", ColorScheme.light), ("dunkel", .dark)] {
                guard let daten = LeinwandExport.bild(app, rect: rect, skala: 1, schema: schema), let rep = NSBitmapImageRep(data: daten) else {
                    fehler.append("\(name): kein Bild"); continue
                }
                ablegen(daten, name)
                if let h = pruefe(rep, name, dunkel: schema == .dark) { mittlereHelligkeit.append(h) }
            }
            if mittlereHelligkeit.count == 2, mittlereHelligkeit[0] <= mittlereHelligkeit[1] { fehler.append("heller Export ist nicht heller als der dunkle") }

            // PDF: gültige Daten, Seite 1 gerastert – dieselben Prüfungen wie beim Bild (Standard: hell)
            if let pdf = LeinwandExport.pdf(app, rect: rect), pdf.count > 2000, pdf.prefix(4) == Data("%PDF".utf8), let seite = NSPDFImageRep(data: pdf) {
                let groesse = seite.size
                if let flaeche = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(groesse.width), pixelsHigh: Int(groesse.height), bitsPerSample: 8,
                                                  samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0),
                   let ctx = NSGraphicsContext(bitmapImageRep: flaeche) {
                    NSGraphicsContext.saveGraphicsState()
                    NSGraphicsContext.current = ctx
                    NSColor.white.setFill()
                    NSRect(origin: .zero, size: groesse).fill()
                    seite.draw(in: NSRect(origin: .zero, size: groesse))
                    NSGraphicsContext.restoreGraphicsState()
                    if let png = flaeche.representation(using: .png, properties: [:]) { ablegen(png, "pdf") }
                    // gleiche mittlere Helligkeit wie das helle Bild (der PDF-Zeichner stellte durchsichtige Verläufe einmal schwarz dar)
                    if let h = pruefe(flaeche, "PDF", dunkel: false), let bild = mittlereHelligkeit.first, abs(h - bild) > 0.015 {
                        fehler.append("PDF weicht vom Bild ab (Helligkeit \(String(format: "%.3f", h)) statt \(String(format: "%.3f", bild)))")
                    }
                } else { fehler.append("PDF: Seite nicht rasterbar") }
            } else { fehler.append("PDF-Export liefert keine gültigen Daten") }
            return fehler.isEmpty ? nil : fehler.joined(separator: "; ")
        }

        registriere("Objekte: Symbol-Abzeichen wählt auf jeder Objektfarbe eine lesbare Glyphenfarbe (Hell und Dunkel)") {
            var fehler: [String] = []
            for dunkel in [false, true] {
                for i in 0..<Design.objektFarben.count {
                    let fuellung = Design.objektFarbe(i)
                    let glyphe = SymbolAbzeichen.glyphenfarbe(auf: fuellung, schema: dunkel ? .dark : .light)
                    let k = objKontrast(objAufgeloest(glyphe, dunkel: dunkel), objAufgeloest(fuellung, dunkel: dunkel))
                    if k < 3 { fehler.append("\(dunkel ? "dunkel" : "hell") \(Design.objektNamen[i]): \(String(format: "%.2f", k)):1") }   // Symbole ≥ 3:1
                }
            }
            return fehler.isEmpty ? nil : fehler.joined(separator: ", ")
        }

        // Regression: Karten blieben bei reinen Kamerabewegungen stehen (Regel: `KameraLeser`). Zwei Schritte, weil der erste
        // nach einer Änderung an `app` auch mit dem Fehler noch gezeichnet wurde.
        registriere("Objekte: reine Kamerabewegung zeichnet die Leinwand neu") {
            let app = kontext.app
            guard let e = app.eintraege.first(where: { !app.istVerborgen($0) }) else { return uebersprungen("keine Karte auf dieser Leinwand") }
            guard let ansicht = Entwicklung.hauptFenster()?.contentView else { return "kein Hauptfenster" }
            let zoom = app.zoom, schwenk = app.schwenk
            defer { app.zoom = zoom; app.schwenk = schwenk }
            // Nur die Mitte: Mini-Karte, Zoomzahl und die übrigen Paneele folgen der Kamera auch so.
            let g = ansicht.bounds
            let mitte = g.insetBy(dx: g.width * 0.35, dy: g.height * 0.35)
            @MainActor func bild(verschoben dx: Double) async -> Data? {
                app.zoom = 1
                app.schwenk = CGSize(width: app.leinwandGroesse.width / 2 - (e.x + e.breite / 2) + dx,
                                     height: app.leinwandGroesse.height / 2 - (e.y + e.hoehe / 2))
                try? await Task.sleep(nanoseconds: 300_000_000)
                guard let rep = ansicht.bitmapImageRepForCachingDisplay(in: mitte) else { return nil }
                ansicht.cacheDisplay(in: mitte, to: rep)
                return rep.tiffRepresentation
            }
            guard let a = await bild(verschoben: 0), let b = await bild(verschoben: 60) else { return "Fenster ließ sich nicht zeichnen" }
            return a != b ? nil : "Bildmitte nach dem Schwenk unverändert"
        }

        // Regression zur `ObjektEbene`: Sie wird nur bei neuem Ausschnitt oder Zoom ausgewertet. Nach einem Sprung aus dem Leeren und beim
        // Zoomen muss das Bild sofort dasselbe zeigen wie nach einer erzwungenen Neuberechnung.
        registriere("Objekte: nach Sprung und Herauszoomen sind alle Karten da") {
            let app = kontext.app
            guard let e = app.eintraege.first(where: { !app.istVerborgen($0) }) else { return uebersprungen("keine Karte auf dieser Leinwand") }
            guard let ansicht = Entwicklung.hauptFenster()?.contentView else { return "kein Hauptfenster" }
            let zoom = app.zoom, schwenk = app.schwenk
            defer { app.zoom = zoom; app.schwenk = schwenk }
            let g = ansicht.bounds
            let mitte = g.insetBy(dx: g.width * 0.35, dy: g.height * 0.35)
            @MainActor func bild(zoom z: Double, weg: Double = 0) async -> Data? {
                app.zoom = z
                app.schwenk = CGSize(width: app.leinwandGroesse.width / 2 - (e.x + e.breite / 2) * z + weg,
                                     height: app.leinwandGroesse.height / 2 - (e.y + e.hoehe / 2) * z + weg)
                try? await Task.sleep(nanoseconds: 700_000_000)
                guard let rep = ansicht.bitmapImageRepForCachingDisplay(in: mitte) else { return nil }
                ansicht.cacheDisplay(in: mitte, to: rep)
                return rep.tiffRepresentation
            }
            var f: [String] = []
            for (name, vonZoom, ziel) in [("Sprung aus dem Leeren", 1.2, 1.2), ("Herauszoomen", 4.0, 0.25), ("Hineinzoomen", 0.25, 1.5)] {
                guard let leer = await bild(zoom: vonZoom, weg: 9000), let neu = await bild(zoom: ziel) else { return "Fenster ließ sich nicht zeichnen" }
                _ = await bild(zoom: ziel * 1.05)   // anderer Zoom: die Ebene wird sicher neu berechnet
                guard let richtig = await bild(zoom: ziel) else { return "Fenster ließ sich nicht zeichnen" }
                if neu == leer { f.append("\(name): Bild unverändert leer") }
                if neu != richtig { f.append("\(name): das Bild zeigte nicht den richtigen Stand") }
            }
            return f.isEmpty ? nil : f.joined(separator: "; ")
        }
    }
}
#endif
