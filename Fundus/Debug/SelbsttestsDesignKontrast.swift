#if DEBUG
import SwiftUI
import CoreText
import AppKit

/// Selbsttests des Designsystems: dynamische Farben folgen Hell/Dunkel, WCAG-Kontrast der Tokens (Text ≥ 4.5:1, Symbole ≥ 3:1),
/// Zuordnung gespeicherter Hex-Werte zur Palette. Die Werte werden aus den echten `Color`-Tokens aufgelöst
/// (`Color.resolve(in:)` mit Hell/Dunkel-Umgebung), nicht aus einer zweiten Tabelle.
/// Angemeldet in `gruppenDesign()` (SelbsttestsDesign.swift).
extension Selbsttests {
    private typealias RGB = (r: Double, g: Double, b: Double)

    nonisolated private static func aufgeloest(_ c: Color, dunkel: Bool, ueber hinten: RGB = (0, 0, 0)) -> RGB {
        var umgebung = EnvironmentValues()
        umgebung.colorScheme = dunkel ? .dark : .light
        let r = c.resolve(in: umgebung)
        let a = Double(r.opacity)
        return (Double(r.red) * a + hinten.r * (1 - a), Double(r.green) * a + hinten.g * (1 - a), Double(r.blue) * a + hinten.b * (1 - a))
    }

    nonisolated private static func leuchtdichte(_ c: RGB) -> Double {
        func l(_ v: Double) -> Double { v <= 0.03928 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4) }
        return 0.2126 * l(c.r) + 0.7152 * l(c.g) + 0.0722 * l(c.b)
    }

    nonisolated private static func kontrast(_ a: RGB, _ b: RGB) -> Double {
        let (x, y) = (leuchtdichte(a), leuchtdichte(b))
        return (max(x, y) + 0.05) / (min(x, y) + 0.05)
    }

    nonisolated private static func hex(_ c: RGB) -> String {
        String(format: "#%02X%02X%02X", Int((c.r * 255).rounded()), Int((c.g * 255).rounded()), Int((c.b * 255).rounded()))
    }

    nonisolated private static func hexUnter(_ aussehen: NSAppearance.Name, _ c: Color) -> String {
        var ist = ""
        NSAppearance(named: aussehen)?.performAsCurrentDrawingAppearance { ist = c.hexString }
        return ist
    }

    static func gruppeDesignKontrast() {
        registriere("Design: Farben folgen Hell/Dunkel (Umgebung und Erscheinungsbild)") {
            var fehler: [String] = []
            for (name, farbe, hell, dunkel) in [("leinwand", Design.leinwand, "#F6F5F2", "#161618"),
                                                ("flaeche", Design.flaeche, "#FFFFFF", "#1E1E21"),
                                                ("text.primaer", Design.text.primaer, "#1B1A18", "#F1F0ED"),
                                                ("akzent", Design.akzent, "#5156E0", "#8F92FF")] {
                // SwiftUI-Auflösung nach Umgebung (so zeichnen auch erzwungene `.environment(\.colorScheme, …)`-Bereiche)
                if hex(aufgeloest(farbe, dunkel: false)) != hell { fehler.append("\(name) hell: \(hex(aufgeloest(farbe, dunkel: false)))") }
                if hex(aufgeloest(farbe, dunkel: true)) != dunkel { fehler.append("\(name) dunkel: \(hex(aufgeloest(farbe, dunkel: true)))") }
                // AppKit-Auflösung nach Fenster-Erscheinungsbild (`hexString` des Farbwählers, `NSColor(Color)` im Texteditor)
                for (aussehen, soll) in [(NSAppearance.Name.aqua, hell), (.darkAqua, dunkel)] {
                    var ist = ""
                    NSAppearance(named: aussehen)?.performAsCurrentDrawingAppearance { ist = farbe.hexString }
                    if ist != soll { fehler.append("\(name) hexString unter \(aussehen.rawValue): \(ist)") }
                }
            }
            return fehler.isEmpty ? nil : fehler.joined(separator: ", ")
        }

        registriere("Design: Gestaltung im laufenden Betrieb umschalten – Fenstergrund folgt, Tasten wirken weiter") {
            let app = kontext.app
            @MainActor func warte(_ s: Double) async { try? await Task.sleep(nanoseconds: UInt64(s * 1e9)) }
            let gemerkt = UserDefaults.standard.object(forKey: "gestaltung"), vorher = app.gestaltung, suchtext = app.suchtext
            var fehler: [String] = []
            app.verlasseKanban(); app.zeigePalette = false
            // Ein Zettel in Bearbeitung: Der Neuaufbau darf das Getippte nicht verwerfen.
            app.neuerZettel(); await warte(1.5)
            guard case let .notiz(zettel)? = app.auswahl, let feld = app.fensterBezug.fenster?.firstResponder as? NSTextView else { return "kein Zettel in Bearbeitung" }
            feld.insertText("bleibt", replacementRange: NSRange(location: 0, length: 0)); await warte(0.3)
            for stil in [Gestaltung.schlicht, .standard] {
                app.gestaltung = stil
                await warte(1.2)
                guard let w = app.fensterBezug.fenster, w.isVisible else { fehler.append("\(stil.titel): Fenster weg"); continue }
                if w.backgroundColor != Design.leinwandNS { fehler.append("\(stil.titel): Fenstergrund nicht nachgezogen") }
                let text = app.notizen.first { $0.id == zettel }?.text ?? "–"
                if text != "bleibt" { fehler.append("\(stil.titel): getippter Text weg („\(text)“)") }
                // Esc hebt den Filter der Leinwand auf: kommt nur an, wenn die Tastenwacht des neu aufgebauten Fensters hängt.
                app.suchtext = "probe"
                NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                 windowNumber: w.windowNumber, context: nil, characters: "\u{1b}", charactersIgnoringModifiers: "\u{1b}",
                                 isARepeat: false, keyCode: 53).map { NSApp.postEvent($0, atStart: false) }
                await warte(0.5)
                if !app.suchtext.isEmpty { fehler.append("\(stil.titel): Esc kommt nicht an (Tastenwacht fehlt)") }
            }
            app.loescheNotiz(zettel)
            app.suchtext = suchtext; app.gestaltung = vorher
            if let gemerkt { UserDefaults.standard.set(gemerkt, forKey: "gestaltung") } else { UserDefaults.standard.removeObject(forKey: "gestaltung") }
            return fehler.isEmpty ? nil : fehler.joined(separator: "; ")
        }

        registriere("Design: Gestaltung „Schlicht“ – Farben der Website, eckig, Space Grotesk aus dem App-Bündel") {
            let zuvor = Design.stil
            defer { Design.stil = zuvor }
            var fehler: [String] = []
            Design.stil = .schlicht
            for (name, farbe, hell, dunkel) in [("leinwand", Design.leinwand, "#F5F4F0", "#272627"), ("akzent", Design.akzent, "#231F20", "#ECEBE7")] {
                for (aussehen, soll) in [(NSAppearance.Name.aqua, hell), (.darkAqua, dunkel)] where hexUnter(aussehen, farbe) != soll {
                    fehler.append("\(name) unter \(aussehen.rawValue): \(hexUnter(aussehen, farbe))")
                }
            }
            let r = CGRect(x: 0, y: 0, width: 40, height: 20)
            if Design.radius.karte != 0 || Kapsel().path(in: r).contains(CGPoint(x: 1, y: 1)) == false { fehler.append("nicht eckig") }
            if Design.schriftDatei == nil { fehler.append("SpaceGrotesk.ttf fehlt im App-Bündel") }
            let schnitte = (Design.schriftDatei.flatMap { CTFontManagerCreateFontDescriptorsFromURL($0 as CFURL) as? [CTFontDescriptor] } ?? [])
                .compactMap { CTFontDescriptorCopyAttribute($0, kCTFontNameAttribute) as? String }
            for s in ["Regular", "Medium", "Bold"] where !schnitte.contains("SpaceGrotesk-Light_\(s)") { fehler.append("Schnitt \(s) fehlt in der Schriftdatei des Bündels") }
            if Design.nsFont(13, .medium).fontName != "SpaceGrotesk-Light_Medium" { fehler.append("Schrift: \(Design.nsFont(13, .medium).fontName)") }
            Design.stil = .standard
            if Design.radius.karte != 14 || Kapsel().path(in: r).contains(CGPoint(x: 1, y: 1)) { fehler.append("„Standard“ nicht mehr rund") }
            if Design.nsFont(13) != NSFont.systemFont(ofSize: 13) { fehler.append("„Standard“ nutzt nicht die Systemschrift") }
            return fehler.isEmpty ? nil : fehler.joined(separator: ", ")
        }

        registriere("Design: Kontrast Text, Akzent, Status, Objekt- und Textfarben (Hell und Dunkel)") {
            var fehler: [String] = []
            var geprueft = 0
            let zuvor = Design.stil
            defer { Design.stil = zuvor }
            func pruefe(_ name: String, _ vorn: Color, _ grund: Color, mind: Double, dunkel: Bool, grundUeber: RGB? = nil) {
                let g = aufgeloest(grund, dunkel: dunkel, ueber: grundUeber ?? (0, 0, 0))
                let k = kontrast(aufgeloest(vorn, dunkel: dunkel, ueber: g), g)
                geprueft += 1
                if k < mind { fehler.append(String(format: "%@ %@ %@ %.2f < %.1f", Design.stil.titel, dunkel ? "dunkel" : "hell", name, k, mind)) }
            }
            for (stil, dunkel) in Gestaltung.allCases.flatMap({ s in [(s, false), (s, true)] }) {
                Design.stil = stil
                let flaechen: [(String, Color)] = [("leinwand", Design.leinwand), ("flaeche", Design.flaeche), ("erhoeht", Design.erhoeht)]
                for (fn, f) in flaechen {
                    pruefe("text.primaer/\(fn)", Design.text.primaer, f, mind: 4.5, dunkel: dunkel)
                    pruefe("text.sekundaer/\(fn)", Design.text.sekundaer, f, mind: 4.5, dunkel: dunkel)
                    pruefe("text.tertiaer/\(fn)", Design.text.tertiaer, f, mind: 3.0, dunkel: dunkel)
                    pruefe("akzent/\(fn)", Design.akzent, f, mind: 4.5, dunkel: dunkel)
                    pruefe("fokus (Ring)/\(fn)", Design.fokus, f, mind: 3.0, dunkel: dunkel)
                    for (sn, s) in [("ok", Design.status.ok), ("warnung", Design.status.warnung), ("fehler", Design.status.fehler)] {
                        pruefe("status.\(sn)/\(fn)", s, f, mind: 4.5, dunkel: dunkel)
                        // Chip: Status-Text auf dem 12-%-Tint über der Fläche
                        pruefe("status.\(sn) auf Tint/\(fn)", s, s.opacity(0.12), mind: 4.5, dunkel: dunkel,
                               grundUeber: aufgeloest(f, dunkel: dunkel))
                    }
                    // Akzent-Tint (aktiver Reiter, Chip) über der Fläche; neutraler Chip
                    pruefe("akzent auf akzentTint/\(fn)", Design.akzent, Design.akzentTint, mind: 4.5, dunkel: dunkel,
                           grundUeber: aufgeloest(f, dunkel: dunkel))
                    pruefe("text.sekundaer auf Chip/\(fn)", Design.text.sekundaer, Design.hoverFlaeche, mind: 4.5, dunkel: dunkel,
                           grundUeber: aufgeloest(f, dunkel: dunkel))
                }
                pruefe("weiß auf akzentFuellung", Design.text.aufFuellung, Design.akzentFuellung, mind: 4.5, dunkel: dunkel)
                // Dunkle Logos auf transparentem Grund liegen auf der Vorschau-Matte (dunkel: mittleres Grau) – die Zettel-Tinte steht
                // stellvertretend für „dunkle Tinte“.
                pruefe("zettelTinte auf vorschauGrund", Design.zettelTinte, Design.vorschauGrund, mind: 4.5, dunkel: dunkel)
                // Defekt-Chip auf dem Paneelgrund des hellen Material-Fallbacks: gemessen #EEEEEC bis #F1F1EF (Leinwand-Tönung über dem
                // Material, `PaneelStil.tint`); geprüft mit #E4E4E2 – so dunkel wird er höchstens über einer dunklen Karte dahinter.
                // Der Dunkel-Fall liegt mit 5 bis 7:1 weit darüber und steckt in den Tokenflächen oben.
                if !dunkel {
                    pruefe("status.warnung auf Tint/Material-Fallback", Design.status.warnung, Design.status.warnung.opacity(0.12),
                           mind: 4.5, dunkel: dunkel, grundUeber: (228 / 255, 228 / 255, 226 / 255))
                }
                pruefe("linie (Verbindungen)/leinwand", Design.linie, Design.leinwand, mind: 3.0, dunkel: dunkel)
                // Symbol-Knopf im Inspektor und gewählte Zelle im Symbolwähler: Glyphe auf Objektfarbe bzw. Akzent (Textfelder)
                let schema: ColorScheme = dunkel ? .dark : .light
                pruefe("Symbol-Glyphe auf akzent", SymbolAbzeichen.glyphenfarbe(auf: Design.akzent, schema: schema), Design.akzent, mind: 3.0, dunkel: dunkel)
                for i in 0..<Design.objektFarben.count {
                    pruefe("Symbol-Glyphe auf objektFarbe \(i)", SymbolAbzeichen.glyphenfarbe(auf: Design.objektFarbe(i), schema: schema),
                           Design.objektFarbe(i), mind: 3.0, dunkel: dunkel)
                    pruefe("objektFarbe \(i) als Symbol", Design.objektFarbe(i), Design.leinwand, mind: 3.0, dunkel: dunkel)
                    // Zettel: dunkle Tinte auf dem Pastell jeder Palettenfarbe
                    pruefe("zettelTinte auf pastell(objektFarbe \(i))", Design.zettelTinte, Design.pastell(Design.objektFarbe(i)), mind: 4.5, dunkel: dunkel)
                }
                for i in 0..<Design.textPastell.count {
                    pruefe("textPastell \(i)/leinwand", Design.textPastellFarbe(i), Design.leinwand, mind: 4.5, dunkel: dunkel)
                }
                // Knöpfe der Sheets (der primäre dunkelt bei Hover/Druck nur ab – sein Kontrast steigt): sekundärer und leiser Knopf
                // sowie Tastenkappe tragen auf `druckFlaeche` immer `text.primaer`; der Gefahr-Knopf trägt den Fehlerton auf seiner
                // kräftigsten Tönung (`FundusKnopfStil.gefahrTint`). Geprüft über jedem Sheet-Grund.
                let kraeftigsterTint = FundusKnopfStil.gefahrTint(hover: true, gedrueckt: true)
                for (gn, g) in [("erhoeht", Design.erhoeht), ("flaeche", Design.flaeche), ("leinwand", Design.leinwand)] {
                    let grund = aufgeloest(g, dunkel: dunkel)
                    pruefe("text.primaer auf druckFlaeche/\(gn)", Design.text.primaer, Design.druckFlaeche, mind: 4.5, dunkel: dunkel, grundUeber: grund)
                    pruefe("status.fehler auf Knopf-Tint \(Int(kraeftigsterTint * 100)) %/\(gn)", Design.status.fehler,
                           Design.status.fehler.opacity(kraeftigsterTint), mind: 4.5, dunkel: dunkel, grundUeber: grund)
                }
            }
            return fehler.isEmpty ? nil : "\(fehler.count) von \(geprueft): " + fehler.joined(separator: "; ")
        }

        registriere("Design: Farbwähler markiert den gespeicherten Palettenton (neue und alte Hex-Werte, Hell und Dunkel)") {
            // Der Inspektor markiert einen Kreis, wenn `kreis.hexString == aktuell.hexString` (beide in derselben Erscheinung);
            // gespeichert wird `hexString` der gerade aktiven Erscheinung oder – in Altdaten – der Neon-Ton.
            let altObjekt = [(0.54, 0.42, 1.0), (0.18, 0.90, 0.94), (0.30, 0.85, 0.52), (1.00, 0.74, 0.24), (0.88, 0.29, 0.94)]
            let altText = [(0.96, 0.97, 0.99), (0.62, 0.90, 0.95), (0.70, 0.93, 0.78), (0.99, 0.90, 0.62), (0.99, 0.74, 0.83), (0.82, 0.76, 0.99)]
            func neon(_ t: (Double, Double, Double)) -> String { Color(red: t.0, green: t.1, blue: t.2).hexString }
            var fehler: [String] = []
            let aussehen: [NSAppearance.Name] = [.aqua, .darkAqua]
            if hexUnter(.aqua, Design.objektFarbe(0)) == hexUnter(.darkAqua, Design.objektFarbe(0)) { fehler.append("Hell und Dunkel unterscheiden sich nicht") }
            for jetzt in aussehen {
                for i in 0..<Design.objektFarben.count {
                    var gespeichert = aussehen.map { hexUnter($0, Design.objektFarbe(i)) }   // so schreibt der Farbwähler
                    if i < altObjekt.count { gespeichert.append(neon(altObjekt[i])) }
                    for h in gespeichert where hexUnter(jetzt, Design.farbe(index: 0, hex: h)) != hexUnter(jetzt, Design.objektFarbe(i)) {
                        fehler.append("Objektfarbe \(i), gespeichert \(h), unter \(jetzt.rawValue)")
                    }
                }
                for i in 0..<Design.textPastell.count {
                    var gespeichert = aussehen.map { hexUnter($0, Design.textPastellFarbe(i)) }
                    gespeichert.append(neon(altText[i]))
                    for h in gespeichert where hexUnter(jetzt, Design.notizTextFarbe(farbe: 0, hex: h)) != hexUnter(jetzt, Design.textPastellFarbe(i)) {
                        fehler.append("Textfarbe \(i), gespeichert \(h), unter \(jetzt.rawValue)")
                    }
                }
            }
            return fehler.isEmpty ? nil : fehler.joined(separator: "; ")
        }

        registriere("Design: Palette (6 Töne, Reihenfolge), Hex-Zuordnung gespeicherter Werte, Raster, Typ-Badge") {
            var fehler: [String] = []
            if Design.objektFarben.count != 6 || Design.objektNamen.count != 6 || Design.textPastell.count != 6 {
                fehler.append("Paletten: \(Design.objektFarben.count)/\(Design.objektNamen.count)/\(Design.textPastell.count) statt 6")
            }
            // Index 3 muss Bernstein, Index 1 Petrol bleiben (der Code vergibt Farben nach Index): Farbton prüfen.
            for dunkel in [false, true] {
                let b = aufgeloest(Design.objektFarbe(3), dunkel: dunkel), p = aufgeloest(Design.objektFarbe(1), dunkel: dunkel)
                if !(b.r > b.g && b.g > b.b) { fehler.append("Index 3 ist nicht bernsteinfarben (\(dunkel ? "dunkel" : "hell"))") }
                if !(p.r < p.g && p.r < p.b) { fehler.append("Index 1 ist nicht petrolfarben (\(dunkel ? "dunkel" : "hell"))") }
            }
            // Gespeicherte Hex-Werte (der Farbwähler speichert Hex statt Index) → dynamischer Palettenton
            let alt = Color(red: 0.54, green: 0.42, blue: 1.0).hexString          // alte Neon-Violett-Palette
            if alt != "#8A6BFF" { fehler.append("alte Palette liefert \(alt)") }
            let faelle: [(String, Color, Color)] = [
                ("altes Violett → Index 0", Design.farbe(index: 5, hex: alt), Design.objektFarbe(0)),
                ("neue Dunkel-Variante von Index 2", Design.farbe(index: 0, hex: "#7ecb92"), Design.objektFarbe(2)),
                ("neue Hell-Variante von Index 3", Design.farbe(index: 0, hex: "B87510"), Design.objektFarbe(3)),
                ("altes Text-Cyan → Index 1", Design.notizTextFarbe(farbe: 0, hex: Color(red: 0.62, green: 0.90, blue: 0.95).hexString), Design.textPastellFarbe(1)),
                ("altes Text-Weiß → Standard", Design.notizTextFarbe(farbe: 3, hex: Color(red: 0.96, green: 0.97, blue: 0.99).hexString), Design.textPastellFarbe(0)),
                ("Link ohne Hex → Petrol (Index 1)", Design.linkFarbe(hex: nil), Design.objektFarbe(1)),
            ]
            for (name, ist, soll) in faelle {
                for dunkel in [false, true] where hex(aufgeloest(ist, dunkel: dunkel)) != hex(aufgeloest(soll, dunkel: dunkel)) {
                    fehler.append("\(name) (\(dunkel ? "dunkel" : "hell")): \(hex(aufgeloest(ist, dunkel: dunkel)))")
                }
            }
            let fremd = Design.farbe(index: 0, hex: "#123456")
            if hex(aufgeloest(fremd, dunkel: false)) != "#123456" || hex(aufgeloest(fremd, dunkel: true)) != "#123456" {
                fehler.append("eigener Hex-Wert #123456 wurde verändert")
            }
            // Raster-Stil: Rohwerte sind gespeichert („rasterStil“), unbekannte fallen auf den Standard zurück
            if RasterStil(rawValue: "linien") != .linien || RasterStil(rawValue: "unsinn") != nil || RasterStil.allCases.count != 3 {
                fehler.append("RasterStil-Rohwerte")
            }
            // Typ-Badge: jede Kategorie hat einen Kurznamen und ein Symbol
            for k in [Kategorie.pdf, .bild, .vektor, .indesign, .idml, .text, .office, .sonstiges, .ordnerExtern, .weblink]
            where k.kurzname.isEmpty || k.symbol.isEmpty { fehler.append("Kategorie \(k.rawValue) ohne Kurzname/Symbol") }
            return fehler.isEmpty ? nil : fehler.joined(separator: ", ")
        }
    }
}
#endif
