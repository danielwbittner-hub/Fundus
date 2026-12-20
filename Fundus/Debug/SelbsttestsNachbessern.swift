#if DEBUG
import SwiftUI
import AppKit
import ImageIO
import UniformTypeIdentifiers

/// Selbsttests der Nachbesserung nach der Design-Prüfung (Runde 2): Vorschau-Matte (Erkennung am Bild, Töne), Maße der
/// Schnellleiste, natürliche Höhe und Mindestmaße der Notizen, Farbnamen, Abstand unter der Kopfleiste.
/// Angemeldet in `gruppenDesign()` (SelbsttestsDesign.swift).
extension Selbsttests {
    private typealias NbRGB = (r: Double, g: Double, b: Double)

    nonisolated private static func nbRGB(_ c: Color, dunkel: Bool) -> NbRGB {
        var umgebung = EnvironmentValues()
        umgebung.colorScheme = dunkel ? .dark : .light
        let r = c.resolve(in: umgebung)
        return (Double(r.red), Double(r.green), Double(r.blue))
    }

    nonisolated private static func nbKontrast(_ a: NbRGB, _ b: NbRGB) -> Double {
        func l(_ v: Double) -> Double { v <= 0.03928 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4) }
        func y(_ c: NbRGB) -> Double { 0.2126 * l(c.r) + 0.7152 * l(c.g) + 0.0722 * l(c.b) }
        return (max(y(a), y(b)) + 0.05) / (min(y(a), y(b)) + 0.05)
    }

    /// Weißes Bild n × n (vormultipliziert, immer mit Alpha-Kanal – wie die QuickLook-Vorschauen); die ersten `durchsichtig` Punkte
    /// (Zeile für Zeile, oben beginnend) sind ganz durchsichtig.
    nonisolated private static func nbBild(_ n: Int, durchsichtig: Int) -> CGImage? {
        guard let ctx = CGContext(data: nil, width: n, height: n, bitsPerComponent: 8, bytesPerRow: n * 4, space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
              let p = ctx.data?.assumingMemoryBound(to: UInt8.self) else { return nil }
        for i in 0..<(n * n) {
            let a: UInt8 = i < durchsichtig ? 0 : 255
            p[i * 4] = a; p[i * 4 + 1] = a; p[i * 4 + 2] = a; p[i * 4 + 3] = a
        }
        return ctx.makeImage()
    }

    static func gruppeNachbessern() {
        registriere("Nachbessern: Vorschau-Matte erkennt Durchsichtigkeit an den Bildpunkten (Bild und Datei)") {
            var fehler: [String] = []
            // Schwelle bei 1 % einer 32 × 32-Probe (10,24 Punkte): 0 und 5 deckend, 11 und mehr durchsichtig
            for (durchsichtig, soll) in [(0, false), (5, false), (11, true), (256, true), (1024, true)] {
                guard let b = nbBild(32, durchsichtig: durchsichtig) else { fehler.append("Bild \(durchsichtig) nicht erzeugt"); continue }
                if VorschauMatte.hatTransparenz(b) != soll { fehler.append("\(durchsichtig) von 1024 Punkten durchsichtig: erwartet \(soll)") }
            }
            // Der echte Weg: PNG-Datei → ImageIO-Miniatur → Probe (oberes Viertel durchsichtig bzw. ganz deckend)
            let ordner = URL(fileURLWithPath: NSHomeDirectory() + "/Library/Caches/Fundus-Dev/selbsttest-matte-\(UUID().uuidString)", isDirectory: true)
            defer { try? FileManager.default.removeItem(at: ordner) }
            do { try FileManager.default.createDirectory(at: ordner, withIntermediateDirectories: true) } catch { return "Ordner: \(error)" }
            for (name, durchsichtig, soll) in [("logo.png", 64 * 16, true), ("seite.png", 0, false)] {
                guard let b = nbBild(64, durchsichtig: durchsichtig) else { fehler.append("\(name) nicht erzeugt"); continue }
                let url = ordner.appendingPathComponent(name)
                guard let ziel = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil) else { fehler.append("\(name) nicht schreibbar"); continue }
                CGImageDestinationAddImage(ziel, b, nil)
                guard CGImageDestinationFinalize(ziel) else { fehler.append("\(name) nicht geschrieben"); continue }
                let ist = await VorschauMatte.hatTransparenz(url)
                if ist != soll { fehler.append("\(name): erwartet \(soll), erkannt \(ist)") }
            }
            if await VorschauMatte.hatTransparenz(ordner.appendingPathComponent("fehlt.png")) { fehler.append("fehlende Datei gilt als durchsichtig") }
            return fehler.isEmpty ? nil : fehler.joined(separator: "; ")
        }

        registriere("Nachbessern: Matten-Töne – deckend ruhig im Dunkeln, die Seite hebt sich in beiden Modi ab") {
            var fehler: [String] = []
            let weiss: NbRGB = (1, 1, 1)
            let flaecheDunkel = nbRGB(Design.flaeche, dunkel: true)
            // Dunkel: nur eine Stufe über der Kartenfläche (nicht die lauteste Fläche), die weiße Seite trägt klar
            let deckendDunkel = nbRGB(Design.vorschauGrundDeckend, dunkel: true)
            let ruhe = nbKontrast(deckendDunkel, flaecheDunkel)
            if ruhe < 1.1 || ruhe > 1.6 { fehler.append(String(format: "deckende Matte dunkel zur Kartenfläche %.2f:1 (soll 1,1 bis 1,6)", ruhe)) }
            let seiteDunkel = nbKontrast(weiss, deckendDunkel)
            if seiteDunkel < 8 { fehler.append(String(format: "weiße Seite auf deckender Matte dunkel %.2f:1 < 8", seiteDunkel)) }
            // Hell: die Seite (weiß) hebt sich von beiden Mattentönen ab, die Matte von der Kartenfläche
            for (name, matte) in [("deckend", Design.vorschauGrundDeckend), ("durchsichtig", Design.vorschauGrund)] {
                let k = nbKontrast(weiss, nbRGB(matte, dunkel: false))
                if k < 1.1 { fehler.append(String(format: "weiße Seite auf %@ hell %.2f:1 < 1,1", name, k)) }
                let g = nbKontrast(nbRGB(matte, dunkel: false), nbRGB(Design.flaeche, dunkel: false))
                if g < 1.1 { fehler.append(String(format: "Matte %@ hell zur Kartenfläche %.2f:1 < 1,1", name, g)) }
            }
            // Mit Durchsichtigkeit (Logo) bleibt das mittlere Grau: heller als die deckende Matte
            if nbKontrast(nbRGB(Design.vorschauGrund, dunkel: true), flaecheDunkel) <= ruhe { fehler.append("Logo-Matte dunkel nicht heller als die deckende") }
            return fehler.isEmpty ? nil : fehler.joined(separator: "; ")
        }

        registriere("Nachbessern: Schnellleiste passt in jede Kartenbreite und jeden Zoom, Zusatzknöpfe fallen zuerst weg") {
            var fehler: [String] = []
            for zoom in [0.33, 0.5, 0.75, 1.0, 1.5, 2.0, 4.0] {
                for breite in [120.0, 160.0, 240.0, 400.0, 900.0] {
                    for volle in [1, 3, 5] {
                        let m = Schnellleiste.mass(volle: volle, kartenbreite: breite, zoom: zoom)
                        let platz = breite - Schnellleiste.randLinks - Schnellleiste.randRechts   // dieselben Ränder wie die View
                        let wunsch = min(1 / zoom, 3)
                        let name = "Zoom \(zoom), Karte \(Int(breite)), \(volle) Knöpfe"
                        if m.knoepfe > volle || m.knoepfe < min(volle, Schnellleiste.kurz) { fehler.append("\(name): \(m.knoepfe) Knöpfe") }
                        if Schnellleiste.breite(knoepfe: m.knoepfe) * m.skala > platz + 1e-9 { fehler.append("\(name): breiter als die Karte") }
                        if m.skala > wunsch + 1e-9 { fehler.append("\(name): größer als die Gegenskala") }
                        // passt die volle Leiste in Wunschgröße, bleibt sie ganz – und in Wunschgröße
                        if Schnellleiste.breite(knoepfe: volle) * wunsch <= platz, m.knoepfe != volle || m.skala != wunsch { fehler.append("\(name): volle Leiste verkleinert") }
                        // bleibt es bei kurzer Leiste, verlieren Finder und Vorschau ihren Platz vor jeder Verkleinerung
                        if m.knoepfe < volle, m.skala < wunsch - 1e-9, Schnellleiste.breite(knoepfe: Schnellleiste.kurz) * wunsch <= platz { fehler.append("\(name): verkleinert statt gekürzt") }
                        // selbst die kleinste Karte (120) bekommt die Leiste mindestens halb so groß wie gewünscht (Skala in Kartenpunkten)
                        if m.skala < min(wunsch, 0.5) - 1e-9 { fehler.append("\(name): Skala \(m.skala) zu klein") }
                    }
                }
            }
            return fehler.isEmpty ? nil : fehler.prefix(6).joined(separator: "; ")
        }

        registriere("Nachbessern: Notiz zeigt jede Zeile in natürlicher Höhe, Mindestmaße je Stil") {
            var fehler: [String] = []
            @MainActor func hoehe(_ zeilen: Int) -> CGFloat {
                let text = (1...zeilen).map { "Zeile \($0) mit etwas Text" }.joined(separator: "\n")
                let v = NotizInhalt(text: text, font: .system(size: 14), farbe: .black, toggle: { _ in })
                    .padding(9).frame(width: 240).fixedSize(horizontal: false, vertical: true)
                return NSHostingView(rootView: v).fittingSize.height
            }
            let (h2, h12) = (hoehe(2), hoehe(12))
            // vorher drückte der Platz des Blatts die Zeilen zusammen („…“): die Höhe wuchs nicht mit dem Text
            if h12 < 12 * 14 || h12 < h2 * 3 { fehler.append(String(format: "Höhe 2 Zeilen %.0f, 12 Zeilen %.0f", h2, h12)) }
            let app = kontext.app
            for (stil, soll) in [(2, (240.0, 70.0)), (1, (200.0, 54.0)), (3, (180.0, 46.0)), (0, (0.0, 0.0))] {
                let m = app.notizMinimum(stil)
                if m.breite != soll.0 || m.hoehe != soll.1 { fehler.append("Stil \(stil): \(m.breite)×\(m.hoehe)") }
            }
            return fehler.isEmpty ? nil : fehler.joined(separator: "; ")
        }

        registriere("Nachbessern: Farbnamen gehören zu ihren Paletten; Abstand unter der Kopfleiste gleich dem darüber") {
            var fehler: [String] = []
            if Design.objektNamen.count != Design.objektFarben.count { fehler.append("objektNamen \(Design.objektNamen.count) ≠ objektFarben \(Design.objektFarben.count)") }
            if Design.textNamen.count != Design.textPastell.count { fehler.append("textNamen \(Design.textNamen.count) ≠ textPastell \(Design.textPastell.count)") }
            if Set(Design.objektNamen).count != Design.objektNamen.count || Set(Design.textNamen).count != Design.textNamen.count { fehler.append("doppelte Farbnamen") }
            if Chrome.kontextAbstand != Chrome.kopfOben { fehler.append("kontextAbstand \(Chrome.kontextAbstand) ≠ kopfOben \(Chrome.kopfOben)") }
            return fehler.isEmpty ? nil : fehler.joined(separator: "; ")
        }
    }
}
#endif
